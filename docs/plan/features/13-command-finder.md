[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.13 Finding commands and folders

This area covers one search field for everything the app can do or open: type a few letters of a command, a folder or a setting and press Return, without knowing the menu or the shortcut. It works like Spotlight, but only for MacExplorer. Not included: searching files on the disk, which stays with the search (area 6), and calculations or web results.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| PAL-001 | One field for commands, folders and settings | P1 | full | ExplorerChromeUI |
| PAL-002 | Entries and where they come from | P1 | full | ExplorerModel |
| PAL-003 | Tolerant matching in both languages | P1 | full | ExplorerCore |
| PAL-004 | Running a command from the panel | P1 | full | ExplorerModel |
| PAL-005 | Folders, tabs, settings and typed paths | P1 | full | ExplorerCommands |
| PAL-006 | Recently and often used entries | P1 | full | ExplorerStores |
| PAL-007 | Keyboard and VoiceOver in the panel | P1 | full | ExplorerChromeUI |

#### 6.13.1 Specification

**PAL-001 · One field for commands, folders and settings** — `P1` · `full` · owner: ExplorerChromeUI(CommandFinderPanelController) with ExplorerCommands(CommandFinderCommands)
- Behaviour:
  - Go ▸ Find Command or Folder… (`⌥⌘P` in both presets) opens a panel in the upper part of the active window with one text field. The command can be put on another key in Settings ▸ Keyboard like every other command.
  - The panel lists what fits the typed text in groups: commands, folders, favorites, open tabs, workspaces, saved searches and settings. The group with the best match comes first. A line at the bottom names the keys that do something for the marked entry.
  - `⎋`, `⌘W`, the shortcut itself, a click outside and another window or app close the panel. The keyboard focus is then where it was before.
  - Without a window (all windows closed, the Dock menu) a window opens first.
- Mac implementation: `go.findCommandOrFolder`; `ChromeControlling.toggleCommandFinder(text:)`; a key-capable, non-activating child panel of the browser window on the popover material (opaque with Reduce Transparency and Increase Contrast).
- Notes: Mac extension; File Explorer has nothing comparable. Other apps call this a command palette. The panel does not search the disk: the last entry hands the text to the normal search.

**PAL-002 · Entries and where they come from** — `P1` · `full` · owner: ExplorerModel(CommandFinder) with ExplorerCore(CommandFinderCatalog)
- Behaviour:
  - Every command of the menu bar with its menu ("View ▸ Sort By"), its symbol, its current shortcut and a check mark when it is on. A short title gets its menu in front: "Sort By: Size".
  - The entries of menus that are filled when they open: templates of New ▸, apps of Open With ▸, columns to sort, group and show, kinds to filter, folder types, quick actions and custom actions.
  - Folders: the destinations of the Go menu, drives, cloud storage, tags, Quick access, frequent and recent folders. Favorite files, the open tabs of all windows, workspaces and saved searches.
  - Every setting of the Settings window, and the light or dark appearance, which macOS decides.
- Mac implementation: The commands and settings are prepared once for the language and the preset, in the background after launch. Pins, recent folders, favorites and saved searches are resolved off the main actor: the panel shows those of the last time at once and the current ones a moment later.
- Notes: Left out: the destinations of Move To and Copy To ("Downloads" is a folder to open, not a place to move something to), the numbered tab and workspace commands (listed by name) and the unnamed tag buttons.

**PAL-003 · Tolerant matching in both languages** — `P1` · `full` · owner: ExplorerCore(CommandFinderMatcher, CommandFinderRanking)
- Behaviour:
  - Upper and lower case and accents do not matter; "loeschen" finds "Löschen". Several words may come in any order.
  - From best to worst a word is found as a whole word, as the start of a word ("umben"), as initials ("nf", "nefo" → "New Folder") and inside a word. When little is found, one slip is forgiven: two swapped letters, one missing, extra or wrong letter ("downlaods", "nof").
  - An entry is found by its name in English and in German, whatever language the app shows, and by the words people know it by from Windows and Finder ("Recycle Bin", "Eigenschaften", "Unzip"). The place of an entry counts too, but least.
  - The matched letters of the name are bold.
- Mac implementation: Prepared texts (`CommandFinderText`) are folded once; matching a key press allocates nothing per entry.
- Notes: The words are a fixed list for the most used commands, not a dictionary.

**PAL-004 · Running a command from the panel** — `P1` · `full` · owner: ExplorerModel(CommandFinderModel)
- Behaviour:
  - A command runs exactly as if its menu item had been chosen, for the folder and the selection behind the panel. Commands that ask first still ask.
  - A command that is not available now is dimmed, comes after the available ones and shows the reason at the bottom of the panel. `↩` on it does nothing but say so.
  - A command that the menus leave out for the current folder or setting is not listed.
- Mac implementation: The `CommandContext` is captured before the panel becomes key; state and title come from `CommandDispatcher`, which validates again before it runs the command.
- Notes: Not every command has a reason; the panel then says "Not available here".

**PAL-005 · Folders, tabs, settings and typed paths** — `P1` · `full` · owner: ExplorerCommands(CommandFinderCommands) with ExplorerDialogsUI(SettingsDestinations)
- Behaviour:
  - A folder opens in the active tab, with `⌘↩` or a ⌘-click in a new tab. An open tab is shown in its window, a workspace replaces the tabs as usual, a saved search runs, a favorite opens with its app.
  - A setting opens the Settings window at its tab; the row scrolls into view and is marked for a moment. "Dark" leads to System Settings ▸ Appearance.
  - A text that starts like a path or an address (`~/Doc`, `C:\`, `\\server`, `smb://`, `%TEMP%`, `shell:`) lists the completions of the address bar and opens through the same address resolution.
  - `⇥`, or `→` at the end of the text, puts the path of the marked folder into the field.
  - The last entry, Search for "…", hands the text to the search of the current folder.
- Mac implementation: Payloads of `go.findCommandOrFolder` (`.location`, `.tab`, `.url`); `go.goToFolder` for typed paths, `search.recentSearches` for the search, `DialogPresenting.showSettings(_:)` for settings.
- Notes: The Settings window has no search field of its own; the entries are derived from the table its forms are built from.

**PAL-006 · Recently and often used entries** — `P1` · `full` · owner: ExplorerStores(CommandUsageStore)
- Behaviour:
  - Entries that were used lately or often rank higher among equally good matches, but never before a better match.
  - The empty field shows the five entries used last and up to five suggestions that fit the selection.
  - What was used is stored on this Mac only, never the typed text and never opened tabs. Settings ▸ Privacy ▸ Save search history turns it off; Clear MacExplorer History removes it.
- Mac implementation: `command-usage.json` with the identities of at most 100 entries and the dates of their last 10 uses; scored with `FrecencyScoring`.
- Notes: None.

**PAL-007 · Keyboard and VoiceOver in the panel** — `P1` · `full` · owner: ExplorerChromeUI(CommandFinderPanelController)
- Behaviour:
  - `↑`, `↓` and the Page keys move the mark, `⌘↑` and `⌘↓` go to the first and last entry; the keyboard stays in the text field, whose editing keys work as usual.
  - Shortcuts of the browser window do not reach it while the panel is open: `⌘⌫` edits the text and never deletes files.
  - VoiceOver reads the number of results after a pause in typing and each entry as one sentence: name, kind, place, state and shortcut.
  - The panel follows the text size of MacExplorer, the width of the window, Reduce Transparency and Increase Contrast.
- Mac implementation: `performKeyEquivalent(with:)` of the panel sorts the chords; announcements through the announcement service (A11Y-G020).
- Notes: None.
