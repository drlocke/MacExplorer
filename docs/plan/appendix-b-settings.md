[← PLAN.md](../../PLAN.md)

> **Precedence:** the decision log (PLAN.md §5.9) overrides this catalog where they conflict.

# Appendix B — Settings catalog

Aligned with decision log D-01…D-71.

This appendix is the single source of truth for every user setting and every piece of persisted UI state. It is **binding** for:

- `ExplorerCore`: `AppSettings` (one typed property per row of B.2, keyed by the **Key** column; the key strings are storage identifiers and are never renamed without a migration, B.5.3), `ViewSettings`, `FolderType` and folder type detection (B.4).
- `ExplorerStores`: `SettingsStore` (storage, validation, migrations, managed overrides, Restore Defaults, Reset All, export/import, B.5), `ViewSettingsStore` (B.4.6), `KeyBindingsStore` (`KeyBindings.json`, B.2.7), `CommandBarLayoutStore` (command bar customization, B.3.1), `TagRegistryStore` and `CustomActionsStore` (B.3.4) (D-30), and `RecentDestinationsStore` (`recent-destinations.json`: recent Move To / Copy To / Extract To destinations, B.3.4, cleared by Clear MacExplorer History, B.1.4).
- `ExplorerDialogsUI`: the Settings window (B.1) and the View Options panel (⌘J) where it edits catalog keys.
- `ExplorerModel`: `AppModel` publishes `AppSettings` as an `@Observable` value; every change applies immediately to all windows (VIEW-076, VIEW-097).

Every research ID quoted here is unchanged from `research/*.md`. Where a research file proposes something that this catalog does not adopt, the row in B.6 says why. The decision log (§5.9, `D-nn`) overrides the research and older plan text; rows cite the decision where one applies. Command IDs and shortcuts are owned by Appendix A; property keys and default column widths by Appendix C.

Contents: B.0 conventions · B.1 Settings window structure · B.2 settings table (per tab) · B.3 UI state (not in the Settings window) · B.4 per-folder view settings and folder types · B.5 storage, versioning, migration and Restore Defaults · B.6 considered and not adopted · Open issues.

---

## B.0 Conventions

### B.0.1 Columns of the settings table

| Column | Meaning |
|---|---|
| **Key** | Dotted camelCase storage key. The first segment is the Settings tab that owns the setting (`general`, `view`, `search`, `privacy`, `navigation`, `files`, `keyboard`, `accessibility`, `integrations`, `advanced`); per-tab Restore Defaults works on this prefix (B.5.6). `ui.*` keys are UI state (B.3). |
| **Type** | See B.0.2. Enum case names are the stored raw values. |
| **Default** | The built-in default. "≠ Win:" explains a deliberate deviation from the Windows default. `†` = not reset by the tab's Restore Defaults (B.5.6). `(verify)` = the Windows default could not be confirmed in research; the MacExplorer default is still binding. |
| **Windows equivalent** | The exact Windows option text and where it lives. `FO ▸ General / View / Search` = File Explorer Options (Folder Options) tabs; `FO ▸ View ▸ Nav pane` = the "Navigation pane" group of the View tab's Advanced settings. "none" = Windows has no such option (the Windows behaviour is given in brackets). |
| **English / German label** | The text in the Settings window. Radio and pop-up values are separated by ` · `. German uses the binding terminology rule of D-12: macOS terms for Mac concepts (Papierkorb, Schreibtisch, Programme, Tab, Ordner, Alias, Übersicht, Tags), Windows terms for Windows-only concepts (the pane and bar names of D-40: Navigationsbereich, Detailbereich, Vorschaubereich, Befehlsleiste, Adressleiste, Statusleiste; also Schnellzugriff, "Name - Kopie (2)"), and the fixed choices Share = Teilen (network file sharing keeps „Freigabe“, D-12), Paste = Einsetzen and Paste Shortcut = „Alias einsetzen“ (D-12, D-39), Mount = Aktivieren, Eject = Auswerfen, Properties = Eigenschaften, item/items = Objekt/Objekte, Trash restore = „Wiederherstellen“ (D-47), expand to open folder = „Zum geöffneten Ordner erweitern“ (D-46). Banned variants: „Vorschaufenster“ (D-40), „Einfügen“ in the sense of Paste (D-39), „Zurücklegen“ / "Put Back" (D-47). The informal „du“ is used throughout (OPS-G037), and the German ellipsis is preceded by a space („Andere …“). String Catalog keys: `setting.<key>.label`, `setting.<key>.value.<case>`, `setting.<key>.help` in `ExplorerDialogsUI.xcstrings`. |
| **Tab › Section** | Where the control lives in the Settings window (B.1). "— (panel)" = edited outside the Settings window. |
| **Also exposed** | Other surfaces bound to the same key: menu bar (for example "View ▸ Show ▸ Hidden Items"), command bar, context menus, the View Options panel, onboarding. Menu items are named with their Appendix A command ID where one exists. Shortcuts are shown only where Appendix A fixes them; Appendix A is authoritative. |
| **Feature IDs** | Research IDs that define the behaviour. |

### B.0.2 Types

| Type | Swift shape | Notes |
|---|---|---|
| `Bool` | `Bool` | |
| `Enum(a, b, …)` | `String`-backed enum | Stored as the raw value. An unknown stored value falls back to the default (B.5.4). |
| `Int (min–max unit)` / `Double (min–max unit)` | `Int` / `Double` | Values outside the range are clamped on read and logged. |
| `String` | `String` | Bundle identifiers, sound identifiers, URL templates. |
| `List<T>` | `[T]` | Order is significant unless noted. |
| `Dictionary<K, V>` | `[K: V]` | |
| `Shortcut` / `Shortcut?` | `KeyShortcut` (ExplorerCore) | Global shortcuts store the **physical** key code plus modifiers (Appendix A §1.3 rule 13); `nil` = off. |
| `Bookmark` / `Bookmark?` | `struct StoredBookmark { data: Data; path: String }` | Bookmark data (no security scope; the app is not sandboxed) plus the last known POSIX path for display and fallback. Resolved with `.withoutUI` and `.withoutMounting`, so reading settings never mounts a server (VIEWS-G260). |
| `System` | — | The value is read from and written to macOS (LaunchServices, `SMAppService`, `NSFileViewer`), never stored in `AppSettings`. The control reads the live state when the tab appears and on app activation; changing it performs the system call and shows its result or error. Restore Defaults never touches it (§2 principle 5, §7); Uninstall (`help.uninstall`, `scripts/uninstall.sh`) resets the folder handler, `NSFileViewer` and the login item (D-70). |

---

## B.1 Settings window structure

### B.1.1 Window

- **Scene:** SwiftUI `Settings` scene hosting a `TabView` with toolbar-style tabs (SF Symbol + title), each tab a `Form` with `.formStyle(.grouped)`. Fixed width 720 pt; the height fits the tab's content up to 80 % of the screen height, then the form scrolls. The window title is the selected tab's name (macOS convention).
- **Immediate apply.** There is no OK / Cancel / Apply: every control writes its key at once (VIEW-097, deliberate Mac adaptation, documented in the user guide). The Settings window supports **Edit ▸ Undo** for the last change and for the last Restore Defaults while it is key.
- **Restore Defaults** button at the bottom leading edge of every tab (Windows has one per Folder Options tab, VIEW-097); behaviour in B.5.6.
- **Managed settings** (B.5.5) are shown disabled with the footnote "This setting is managed by your organization." / „Diese Einstellung wird von deiner Organisation verwaltet.“ (SEARCH-G006).
- **System-backed rows** show the live system state and action buttons; failures appear inline under the row.
- **Accessibility:** every control's accessibility label equals its visible label; footnotes are the accessibility help. Full Keyboard Access reaches every control (A11Y-G047).
- The last selected tab is remembered (`ui.settingsWindow.selectedTab`, B.3.1).

### B.1.2 Entry points

| Entry point | Opens | IDs |
|---|---|---|
| App menu ▸ Settings… (⌘,) — `app.settings` | last selected tab | VIEW-097, CMD-132, A11Y-G140 |
| Tools ▸ Folder Options… (`app.settings`, Windows title variant) | General tab (Windows opens Folder Options on General) | VIEW-097, CMD-132, CMD-506 |
| Command bar "…" (See more) ▸ Options (`app.settings`) | General tab | VIEW-097, CMD-132 |
| Search options ▸ Change Indexed Locations… (`search.changeIndexedLocations`) | Search tab, Index section | SRCH-069 |
| View ▸ Navigation Pane ▸ Navigation Pane Settings… (`nav.settings`); navigation pane background menu | Navigation tab | CMD-281, PANE-017 |
| [Customize…] in the Help ▸ Keyboard Shortcuts window (`help.keyboardShortcuts`) | Keyboard tab | CMD-000, CMD-508 |
| App menu ▸ Trash Settings…, Trash node context menu ▸ Properties (`trash.settings`) | Files tab, Delete and Trash section (there is no separate Trash Properties sheet) | CMD-025, DEV-101, PANE-160 |

Deep links go through the Model contract `DialogPresenting.showSettings(tab:anchor:)`; the anchor scrolls to and highlights a section.

### B.1.3 Tabs and sections

This tab structure is authoritative for the Settings window (D-06); it supersedes the tab lists in §4.2 and §5.4.

| # | Tab (EN / DE) | SF Symbol | Sections, in order (EN / DE) | Windows origin |
|---|---|---|---|---|
| 1 | General / Allgemein | `gearshape` | New windows and tabs / Neue Fenster und Tabs · Browse folders / Ordner durchsuchen · Click items as follows / Klickoptionen · Tabs / Tabs · Startup and session / Start und Sitzung · Global shortcuts / Globale Kurzbefehle · Windows and displays / Fenster und Displays · Notifications and sounds / Mitteilungen und Töne · Language / Sprache (read-only: "Language: English (follows macOS)" + "Change in System Settings…", MAC-G086) | FO ▸ General ("Open File Explorer to", "Browse folders", "Click items as follows"); FO ▸ View "Restore previous folder windows at logon" (§7 places it here); Windows Settings ▸ Display ▸ Multiple displays |
| 2 | View / Ansicht | `eye` | Folder views / Ordneransichten ([Apply to Folders] [Reset Folders], target line, B.4.5) · Advanced settings / Erweiterte Einstellungen → "Files and folders" / „Dateien und Ordner“ (Windows order) · Sorting and formats / Sortierung und Formate · Details view / Detailansicht · Icons and thumbnails / Symbole und Miniaturansichten · Status bar / Statusleiste · Preview pane and Quick Look / Vorschaubereich und Übersicht · Network and slow volumes / Netzwerk- und langsame Volumes (footnote from VIEWS-G273) | FO ▸ View (Folder views, Advanced settings "Files and Folders") |
| 3 | Search / Suchen | `magnifyingglass` | How to search / Suchmethode · When searching non-indexed locations / Beim Durchsuchen nicht indizierter Orte · Search scope / Suchbereich (+ [Use Finder's Setting]) · While typing / Während der Eingabe · Matching / Übereinstimmung · Index / Index (volume table with Spotlight status, [Spotlight Settings…], [Rebuild Spotlight Index for Volume…], name index) | FO ▸ Search; Indexing Options (SRCH-100…SRCH-106) |
| 4 | Privacy / Datenschutz | `hand.raised` | Home / Start · History / Verlauf · [Clear MacExplorer History…] / [MacExplorer-Verlauf löschen …] (B.1.4) | FO ▸ General ▸ Privacy |
| 5 | Navigation / Navigation | `sidebar.left` | Navigation pane / Navigationsbereich (the Windows "Navigation pane" group first, in Windows order, then Mac additions) · Tags / Tags (tag registry editor: colour, name, "Show in navigation pane", Favorite Tags strip — data in `TagRegistryStore` (D-30), MAC-G022, MAC-G023; renaming, recolouring or deleting a tag on every tagged item runs as a `PropertyWriter` job of ExplorerOperations with progress and undo, D-26; the strip drives the context-menu tag row, not ⌃-digit shortcuts, D-19; the tag row's Add to / Remove from Favorite Tags, `tag.addToFavorites` / `tag.removeFromFavorites`, D-56, edit the same strip) · This Mac and Network / Dieser Mac und Netzwerk · Address bar / Adressleiste · Home / Start · Gallery / Katalog ([Manage Collection…]) · [Import Finder Sidebar…] (also Tools ▸ `nav.importFinderFavorites`; P2, a read-only import of Finder's sidebar favorites from the shared file list file when it can be decoded, no deprecated `LSSharedFileList` API, D-69; MAC-G030, MAC-G031) | FO ▸ View ▸ Nav pane |
| 6 | Files / Dateien | `doc.on.doc` | Copy and move / Kopieren und Verschieben · Delete and Trash / Löschen und Papierkorb (includes the read-only row "Remove items from the Trash after 30 days: On (set in Finder)" with [Open Finder Settings], DEV-102) · Names / Namen · Copy as Path / Als Pfad kopieren · New items / Neue Objekte ([Customize Templates…] OPS-098 — the New ▸ built-ins are fixed by D-44: Folder, Alias, Text Document, Rich Text Document, Markdown Document, Bitmap Image (a valid BMP), Compressed (zipped) Folder, followed by the user templates from the Templates folder; [Customize Send To…] DEV-120 — Send To folder targets always copy, D-68) · Archives and disk images / Archive und Festplattenimages · Drag and drop / Ziehen und Ablegen · Undo / Widerrufen · Context menus / Kontextmenüs | Recycle Bin Properties; FO ▸ View "Hide folder merge conflicts" stays on the View tab (Windows position) |
| 7 | Keyboard / Tastatur | `keyboard` | Keyboard shortcuts / Tastaturkurzbefehle · Mouse and drag / Maus und Ziehen · Customize shortcuts / Kurzbefehle anpassen (searchable editor with key recorder, conflict badges, [Reset to Preset], [Shortcut Diagnostics…]; Appendix A §1.1, §1.6; no ⌃-digit shortcut is assigned by default and Finder's ⌃1–⌃7 tag keys are not adopted (D-19, MAC-G024); the recorder warns when a user-chosen ⌃-digit binding is taken by Mission Control's "Switch to Desktop n"; bindings stored by `KeyBindingsStore`, D-30) | none (Windows has no keyboard settings) |
| 8 | Accessibility / Bedienungshilfen | `accessibility` | Text / Text · VoiceOver / VoiceOver · Keyboard and pointer / Tastatur und Zeiger · Motion / Bewegung · [Open System Accessibility Settings…] | Windows Settings ▸ Accessibility (system level) |
| 9 | Integrations / Integrationen | `puzzlepiece.extension` | Apps / Apps ([Default Apps…] runs `tools.defaultApps`, D-56, DEV-188) · Source control / Versionsverwaltung · AI actions / KI-Aktionen (hidden when Apple Intelligence is unavailable, with the one-line explanation of DEV-137) · AutoPlay / Automatische Wiedergabe · Finder / Finder · Quick Actions / Schnellaktionen (custom actions list in `CustomActionsStore`, D-30, CMD-195) | Windows Settings ▸ System ▸ Advanced ("File Explorer + version control"), ▸ Bluetooth & devices ▸ AutoPlay, ▸ Apps ▸ Actions |
| 10 | Advanced / Erweitert | `gearshape.2` | Default file manager / Standard-Dateimanager (§7, D-06) · Performance / Leistung · Compatibility / Kompatibilität · Maintenance / Wartung ([Clear Thumbnail Cache] with the current cache use, VIEWS-G282 · [Reset All Folders…] VIEW-075 · [Export Settings…] [Import Settings…] MAC-G075 · [Reset All Settings…] MAC-G074 · [Collect Diagnostics…] (`help.collectDiagnostics`) MAC-G072 · [Uninstall MacExplorer…] (`help.uninstall`, also in the Help menu, D-56; like `scripts/uninstall.sh` it also resets the default folder handler, `NSFileViewer`, the login item and the global shortcut, D-70) MAC-G076) | none |

Windows options that are **not** offered (not applicable on macOS, listed in the user guide instead of silently omitted, VIEW-128): "Always show menus" (VIEW-101), "Launch folder windows in a separate process" (VIEW-111, TAB-057), "Show sync provider notifications" (VIEW-118), "Use Sharing Wizard (Recommended)" (VIEW-120). See B.6.

### B.1.4 Clear MacExplorer History

Privacy ▸ [Clear MacExplorer History…], also Tools ▸ `tools.clearHistory` (Windows: FO ▸ General ▸ Privacy "Clear File Explorer history" [Clear]; VIEW-096, NAV-064, PANE-051, SRCH-086, OPS-019). A confirmation sheet names what is cleared: recent files (sets the recents baseline, because `kMDItemLastUsedDate` cannot be erased), frequent folders and removed-frequent exclusions, typed address history (shared by the address bar and the Go to Folder sheet, D-35), search history, the entries used in Find Command or Folder… (PAL-006), Go ▸ Recent Folders, the Dock menu recents, recent Move To / Copy To / Extract To destinations (`RecentDestinationsStore`, B.3.4), and the stack of closed tabs and windows behind Reopen Closed Tab / Reopen Closed Window (`tab.reopenClosed`, D-67). Pins, favorites, tags, saved searches and the history of open tabs are kept. Footnote: "History is cleared in MacExplorer. Other apps keep their own recent items." ⌥-click skips the confirmation. ≠ Win (no confirmation, D-10): the action cannot be undone after the session ends (PANE-051).

---

## B.2 Settings table

### B.2.1 General (`general.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `general.startLocation` | Enum(home, thisMac, homeFolder, desktop, documents, downloads, iCloudDrive, custom) | home | FO ▸ General "Open File Explorer to:" (Home · This PC · OneDrive) | Open MacExplorer to: Home · This Mac · ⟨user name⟩ · Desktop · Documents · Downloads · iCloud Drive · Other… | MacExplorer öffnen für: Start · Dieser Mac · ⟨Benutzername⟩ · Schreibtisch · Dokumente · Downloads · iCloud Drive · Andere … | General › New windows and tabs | Onboarding; used by ⌘T, the + button, the Dock menu, the global shortcut, `applicationShouldHandleReopen` | VIEW-090, NAV-120, TAB-035, PANE-056, CMD-379 |
| `general.startLocationFolder` | Bookmark? | nil | none | (folder chooser shown for "Other…"; a missing folder falls back to Home) | (Ordnerauswahl für „Andere …“) | General › New windows and tabs | — | NAV-120, TAB-035 |
| `general.newWindowOpens` | Enum(currentFolder, startLocation) | currentFolder | none (Ctrl+N opens the current folder, Windows 10 behaviour; verify on 25H2) | New windows (⌘N) open: The current folder · The location above | Neue Fenster (⌘N) öffnen: Den aktuellen Ordner · Den oben gewählten Ort | General › New windows and tabs | File ▸ New Window | NAV-121, TAB-030 |
| `general.newTabOpens` | Enum(startLocation, currentFolder) | startLocation | none (Ctrl+T opens the "Open File Explorer to" location) | New tabs (⌘T) open: The location above · The current folder | Neue Tabs (⌘T) öffnen: Den oben gewählten Ort · Den aktuellen Ordner | General › New windows and tabs | File ▸ New Tab, + button, middle-click on empty tab-strip space, tab strip context menu (D-18; double-clicking empty strip space performs the system title-bar action instead) | NAV-121, TAB-002 |
| `general.browseFolders` | Enum(sameWindow, newWindow, newTab) | sameWindow (§5.8) | FO ▸ General ▸ Browse folders: "Open each folder in the same window" · "Open each folder in its own window" | Open each folder in the same window · Open each folder in its own window · Open each folder in its own tab | Jeden Ordner im selben Fenster öffnen · Jeden Ordner in einem eigenen Fenster öffnen · Jeden Ordner in einem eigenen Tab öffnen | General › Browse folders | ⌥⌘-double-click inverts the choice (TAB-032) | VIEW-091, NAV-102, TAB-033, TAB-032 |
| `general.openExternalFoldersInNewTab` | Bool | true | FO ▸ General ▸ Browse folders "Open desktop folders and external folder links in new tab" (on) | Open folders from other apps in a new tab | Ordner aus anderen Apps in einem neuen Tab öffnen | General › Browse folders | — | TAB-034, TABS-G8, DEV-191, NAV-123 |
| `general.reuseTabShowingFolder` | Bool | true | none (verify: Windows activated an existing window before tabs) | Switch to a tab that already shows the folder | Zu einem Tab wechseln, der den Ordner bereits zeigt | General › Browse folders | — | TAB-034 |
| `general.clickItems` | Enum(doubleClick, singleClick) | doubleClick | FO ▸ General ▸ Click items as follows: "Single-click to open an item (point to select)" · "Double-click to open an item (single-click to select)" | Single-click to open an item (point to select) · Double-click to open an item (single-click to select) | Öffnen durch einfachen Klick (Markieren durch Zeigen) · Öffnen durch Doppelklick (Markieren durch einfachen Klick) | General › Click items as follows | — | VIEW-092, NAV-102, VIEW-143 |
| `general.singleClickUnderline` | Enum(always, onHover) | onHover (verify) | "Underline icon titles consistent with my browser" · "Underline icon titles only when I point at them" | Always underline item names · Underline item names only when I point at them | Objektnamen immer unterstreichen · Objektnamen nur beim Zeigen unterstreichen | General › Click items as follows (enabled with single-click only) | — | VIEW-092 |
| `general.tabs.alwaysShowTabBar` | Bool | true (§5.8) | none (the tab strip is always visible) | Always show the tab bar | Tableiste immer anzeigen | General › Tabs | View ▸ Always Show Tab Bar (`view.alwaysShowTabBar`; Finder preset ⇧⌘T); off with a single tab: the strip hides and the navigation bar moves into the title-bar row (D-67, §5.2) | TAB-001 |
| `general.tabs.newTabPosition` | Enum(end, afterCurrent) | end | none (new tabs go to the end) | Open new tabs: At the end · Next to the current tab | Neue Tabs öffnen: Am Ende · Neben dem aktuellen Tab | General › Tabs | — | TAB-003 |
| `general.tabs.openInBackground` | Bool | false (D-32): tabs opened by middle-click, ⌘-click or Open in New Tab become the active tab, like Windows | none (new tabs take focus) | Open tabs from middle-click and ⌘-click in the background | Per mittlerer Maustaste oder ⌘-Klick geöffnete Tabs im Hintergrund öffnen | General › Tabs | ⇧ at click time inverts | TAB-003, TAB-028, NAV-016 |
| `general.tabs.showParentFolderForSameNames` | Bool | true. ≠ Win (not available): purely additive; off gives the exact Windows titles | none | Show the parent folder for tabs with the same name | Übergeordneten Ordner bei Tabs mit gleichem Namen anzeigen | General › Tabs | also window titles (TABS-G18) | TABS-G17, TABS-G18 |
| `general.tabs.confirmClosingMultipleTabs` | Bool | false | none (never asks) | Ask before closing a window with several tabs | Vor dem Schließen eines Fensters mit mehreren Tabs nachfragen | General › Tabs | — | CMD-045 |
| `general.openAtLogin` | System (`SMAppService.mainApp`) | off `†` — never registered automatically (D-09; §2 principle 5, §7); onboarding offers it; Uninstall removes the login item (D-70) | none (Explorer is the shell) | Open MacExplorer at login | MacExplorer bei der Anmeldung öffnen | General › Startup and session | Onboarding | DEV-196, TAB-071 |
| `general.keepRunningWithoutWindows` | Bool | true | none (Explorer always runs) | Keep running when all windows are closed | Weiter ausführen, wenn alle Fenster geschlossen sind | General › Startup and session | — | DEV-196, TAB-005, TAB-059 |
| `general.reopenWindows` | Enum(whenLoggingIn, always, never) | always. ≠ Win (off): Finder-like, expected from a Finder replacement; "When logging in" is the Windows option | FO ▸ View "Restore previous folder windows at logon" (off) | Reopen windows and tabs: When logging in · Whenever MacExplorer opens · Never | Fenster und Tabs wieder öffnen: Bei der Anmeldung · Bei jedem Start von MacExplorer · Nie | General › Startup and session | holding ⇧ at launch skips the restore once | VIEW-112, NAV-124, TAB-070, TAB-071, TABS-G14 |
| `general.restoreTabHistory` | Bool | true | none (history is not restored, verify) | Restore the Back and Forward history of tabs | Verlauf „Zurück“ und „Vorwärts“ der Tabs wiederherstellen | General › Startup and session | — | TAB-070, NAV-083 |
| `general.offerReopenAfterCrash` | Bool | true | none | Offer to reopen windows after an unexpected quit | Nach einem unerwarteten Beenden anbieten, die Fenster wieder zu öffnen | General › Startup and session | — | TAB-072 |
| `general.globalShortcut.openWindow` | Shortcut? | ⌥⌘E (D-05, §7; changed from ⌃⇧⌘E, only the default: a stored chord is kept; ⌃⌥ combinations belong to VoiceOver) | Win+E (fixed) | Open MacExplorer from anywhere: | MacExplorer von überall öffnen: | General › Global shortcuts | `app.globalNewWindow`; onboarding; Uninstall unregisters it (D-70) | NAV-122, TAB-031, DEV-197, CMD-430, MENUS-G18 |
| `general.globalShortcut.opens` | Enum(newWindow, newTabInFrontWindow, frontWindow) | newWindow | Win+E always opens a new window | The shortcut opens: A new window · A new tab in the front window · The front window | Der Kurzbefehl öffnet: Ein neues Fenster · Einen neuen Tab im vordersten Fenster · Das vorderste Fenster | General › Global shortcuts | — | TAB-031, NAV-122 |
| `general.globalShortcut.search` | Shortcut? | nil (suggested in the recorder: ⌃⇧⌘F) | none (Win+S is system search) | Search in MacExplorer from anywhere: | Von überall in MacExplorer suchen: | General › Global shortcuts | `app.globalSearch` | SRCH-093, MENUS-G18 |
| `general.windows.rememberPositionsPerDisplayArrangement` | Bool | true | Windows Settings ▸ System ▸ Display ▸ Multiple displays "Remember window locations based on monitor connection" (on, verify) | Remember window positions for each display arrangement | Fensterpositionen für jede Display-Anordnung merken | General › Windows and displays | — | TABS-G3, TAB-053 |
| `general.windows.moveBackOnReconnect` | Bool | true | (same Windows option) | Move windows back when a display is reconnected | Fenster zurückbewegen, wenn ein Display wieder verbunden wird | General › Windows and displays | manual counterpart: Window ▸ Gather Windows (`window.gatherWindows`, D-56) | TABS-G5 |
| `general.windows.minimizeOnDisconnect` | Bool | false. ≠ Win (on, verify): macOS moves windows to the remaining display | "Minimize windows when a monitor is disconnected" | Minimize windows when a display is disconnected | Fenster im Dock ablegen, wenn ein Display getrennt wird | General › Windows and displays | — | TABS-G6 |
| `general.windows.alwaysShowToolbarInFullScreen` | Bool | true. ≠ Win (F11 hides the header): the address bar must stay visible (§1.1, P0) | none | Always show tabs and toolbars in full screen | Tabs und Symbolleisten im Vollbildmodus immer anzeigen | General › Windows and displays | — | TAB-055 |
| `general.notifications.operationsFinished` | Bool | true | none | Show a notification when long file operations finish | Mitteilung anzeigen, wenn lange Dateivorgänge abgeschlossen sind | General › Notifications and sounds | — | OPS-050 |
| `general.notifications.driveCanBeRemoved` | Bool | true | "Safe To Remove Hardware" notification (always) | Show a notification when a drive can be safely removed | Mitteilung anzeigen, wenn ein Laufwerk sicher entfernt werden kann | General › Notifications and sounds | — | DEV-014 |
| `general.notifications.networkDrivesNotReconnected` | Bool | true | "Could not reconnect all network drives" notification (always) | Show a notification when network drives can't be reconnected | Mitteilung anzeigen, wenn Netzlaufwerke nicht wieder verbunden werden können | General › Notifications and sounds | — | DEV-045, DEV-052 |
| `general.sounds.trash` | Bool | true. ≠ Win (silent delete): Finder plays these sounds; follows the system "Play user interface sound effects" | Sound scheme "Empty Recycle Bin" event (verify) | Play sound effects when moving items to the Trash and emptying it | Toneffekte beim Bewegen in den Papierkorb und beim Entleeren abspielen | General › Notifications and sounds | — | OPS-050, OPS-082 |
| `general.sounds.navigationClick` | Bool | false | Sound control panel ▸ File Explorer ▸ "Start Navigation" ((None) since Windows 8, verify) | Play a click sound when navigating | Beim Navigieren einen Klickton abspielen | General › Notifications and sounds | — | NAV-G030 |
| `general.sounds.navigationClickSound` | String (sound identifier) | "click" (original sound shipped with the app) | (sound file of the event) | Sound: Click · ⟨system alert sounds⟩ · Other… | Ton: Klick · ⟨Systemwarntöne⟩ · Andere … | General › Notifications and sounds (enabled with the row above) | — | NAV-G030 |

### B.2.2 View (`view.*`)

The "Advanced settings" rows appear in the Windows 11 order of FO ▸ View (VIEW section 9, VIEWS-G220). "Restore previous folder windows at logon" is `general.reopenWindows`; the "Navigation pane" group is on the Navigation tab (B.2.5).

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `view.rememberFolderViews` | Bool | true | implicit (per-folder bags; turning it off needs the registry) | Remember each folder's view settings | Ansichtseinstellungen jedes Ordners merken | View › Folder views | — | VIEW-070, VIEW-076 |
| `view.autoDetectFolderType` | Bool | true | implicit (automatic folder type discovery, no UI) | Choose the folder type automatically from its contents | Ordnertyp automatisch anhand des Inhalts wählen | View › Folder views | — | VIEW-072, VIEWS-G273 |
| `view.alwaysShowIcons` | Bool | false | FO ▸ View "Always show icons, never thumbnails" (off) | Always show icons, never thumbnails | Immer Symbole statt Miniaturansichten anzeigen | View › Advanced settings | disables View Options "Show icon preview" with a note | VIEW-100, VIEWS-G243 |
| `view.compactView` | Bool | false | "Decrease space between items (compact view)" (off) | Decrease space between items (compact view) | Abstand zwischen Objekten verringern (Kompaktansicht) | View › Advanced settings | View ▸ Compact View (`view.compact`); command bar View ▸ Compact view | VIEW-012, VIEW-102, TAB-056, CMD-133 |
| `view.fileIconOnThumbnails` | Bool | true | "Display file icon on thumbnails" (on) | Display file icon on thumbnails | Dateisymbol auf Miniaturansichten anzeigen | View › Advanced settings | — | VIEW-103 |
| `view.folderTipSize` | Bool | true | "Display file size information in folder tips" (on) | Display file size information in folder tips | Dateigrößeninformationen in Ordnertipps anzeigen | View › Advanced settings | — | VIEW-104, VIEW-171, PANE-105 |
| `view.fullPathInTitle` | Bool | false | "Display the full path in the title bar" (off) | Display the full path in the title bar and tabs | Vollständigen Pfad in der Titelleiste und in Tabs anzeigen | View › Advanced settings | — | VIEW-105, NAV-110, TAB-019, TAB-049 |
| `view.windowPreloading` | Bool | true | "Enable window preloading for faster launch times" (on) | Enable window preloading for faster launch times | Vorabladen von Fenstern für schnellere Startzeiten aktivieren | View › Advanced settings (disabled unless `general.keepRunningWithoutWindows`) | — | VIEWS-G220, VIEWS-G221 |
| `view.showHiddenItems` | Bool | false | "Hidden files and folders": "Don't show hidden files, folders, or drives" (default) · "Show hidden files, folders, and drives" | Don't show hidden files, folders, or drives · Show hidden files, folders, and drives | Ausgeblendete Dateien, Ordner und Laufwerke nicht anzeigen · Ausgeblendete Dateien, Ordner und Laufwerke anzeigen | View › Advanced settings | View ▸ Show ▸ Hidden Items (`view.hiddenItems`, ⇧⌘.); command bar View ▸ Show ▸ Hidden items | VIEW-085, VIEW-106, VIEW-140, SRCH-031, CMD-130 |
| `view.hideEmptyDrives` | Bool | true | "Hide empty drives" (on) | Hide empty drives | Leere Laufwerke ausblenden | View › Advanced settings | — | VIEW-107, DEV-005 |
| `view.showFileNameExtensions` | Bool | true. ≠ Win (hidden): D-08 (safer; matches Finder's "Show all filename extensions"), §5.8 | "Hide extensions for known file types" (on) — shown as that inverted check box, unchecked | Hide extensions for known file types | Erweiterungen bei bekannten Dateitypen ausblenden | View › Advanced settings | View ▸ Show ▸ File Name Extensions (`view.fileNameExtensions`); command bar View ▸ Show ▸ File name extensions | VIEW-084, VIEW-108, OPS-092, CMD-129 |
| `view.hideFolderMergeConflicts` | Bool | true | "Hide folder merge conflicts" (on) | Hide folder merge conflicts | Konflikte beim Zusammenführen von Ordnern ausblenden | View › Advanced settings | — | VIEW-109, OPS-062 |
| `view.hideProtectedSystemFiles` | Bool | true | "Hide protected operating system files (Recommended)" (on); unchecking shows a warning | Hide protected operating system files (Recommended) | Geschützte Systemdateien ausblenden (empfohlen) | View › Advanced settings | View ▸ Show ▸ Protected Operating System Files (`view.protectedSystemFiles`, inverted) | VIEW-110, DEV-121 |
| `view.showDeviceIdentifiers` | Bool | false. ≠ Win (on): macOS has no drive letters; BSD names are noise for most users | "Show drive letters" (on) | Show device identifiers of volumes (disk3s1) | Geräte-IDs von Volumes anzeigen (disk3s1) | View › Advanced settings | — | VIEW-113, PANE-007 |
| `view.colorCompressedEncrypted` | Bool | false | "Show encrypted or compressed NTFS files in color" (off) | Show compressed or encrypted files in color | Komprimierte oder verschlüsselte Dateien farbig anzeigen | View › Advanced settings | — | VIEW-114, DEV-166 |
| `view.showInfoTips` | Bool | true | "Show pop-up description for folder and desktop items" (on) | Show pop-up descriptions for items | Popupbeschreibungen für Objekte anzeigen | View › Advanced settings | — | VIEW-115, VIEW-170, PANE-105 |
| `view.showRichPreviews` | Bool | true | "Show preview handlers in preview pane" (on) | Show rich previews in the preview pane | Ausführliche Vorschauen im Vorschaubereich anzeigen | View › Advanced settings | — | VIEW-116, PANE-096 |
| `view.showStatusBar` | Bool | true | "Show status bar" (on) | Show status bar | Statusleiste anzeigen | View › Advanced settings | View ▸ Status Bar (`view.statusBar`, ⌘/) | VIEW-117, VIEW-087, PANE-100 |
| `view.itemCheckBoxes` | Bool | false | "Use check boxes to select items" (off) | Use check boxes to select items | Kontrollkästchen zur Auswahl von Objekten verwenden | View › Advanced settings | View ▸ Show ▸ Item Check Boxes (`view.itemCheckBoxes`); command bar View ▸ Show ▸ Item check boxes | VIEW-083, VIEW-119, VIEW-191, OPS-115 |
| `view.typingInList` | Enum(selectTypedItem, typeIntoSearchBox) | selectTypedItem | "When typing into list view": "Automatically type into the Search Box" · "Select the typed item in the view" (default) | When typing into list view: Automatically type into the search box · Select the typed item in the view | Bei der Eingabe in der Listenansicht: Automatisch in das Suchfeld eingeben · Eingegebenes Objekt in der Ansicht auswählen | View › Advanced settings | — | VIEW-121, VIEW-187, SRCH-006, NAV-093, CMD-363 |
| `view.keepFoldersOnTop` | Bool | true (D-01, §5.8): folders stay above files in both sort directions. Off = the exact Windows order (folders first when ascending, last when descending, VIEW-044) | none (Windows reverses the folder block on descending sorts) | Keep folders on top, also when sorting in descending order | Ordner immer oben anzeigen, auch bei absteigender Sortierung | View › Sorting and formats | — | VIEW-044, VIEW-042 |
| `view.naturalSort` | Bool | true | Group Policy "Turn off numerical sorting in File Explorer" (not configured) | Sort numbers in names by value (1, 2, 10) | Zahlen in Namen nach ihrem Wert sortieren (1, 2, 10) | View › Sorting and formats | — | VIEW-043, VIEW-047 |
| `view.sizeUnits` | Enum(binary, decimal) | binary (D-02, §5.8) | none (1 KB = 1,024 bytes everywhere) | Size units: Binary (1 KB = 1,024 bytes) · Decimal (1 KB = 1,000 bytes, like Finder) | Größeneinheiten: Binär (1 KB = 1.024 Byte) · Dezimal (1 KB = 1.000 Byte, wie im Finder) | View › Sorting and formats | applies to every size string in the app (D-02): columns, status bar, Details pane, Properties, dialogs, tooltips and folder tips; no code path formats sizes with a fixed `ByteCountFormatter` style | VIEW-027, VIEW-055, VIEW-017, PANE-102, PANE-165 |
| `view.sizeColumnFormat` | Enum(adaptive, alwaysKB) | adaptive (D-02, §5.8): the newest Windows 11 behaviour, e.g. `12.3 MB` | none (Windows 11 KB5101684 switched the Size column to adaptive units; classic Windows: always "20 KB") | Size column: Adaptive units (KB, MB, GB) · Always in KB (classic Windows) | Spalte „Größe“: Passende Einheit (KB, MB, GB) · Immer in KB (klassisches Windows) | View › Sorting and formats | — | VIEW-027 |
| `view.dateFormat` | Enum(short, relative, medium) | short (D-22, §5.8): the locale's short date with a four-digit year plus short time without comma (`25.09.2026 14:03`, `9/25/2026 2:03 PM`), built from the locale's patterns (Appendix C §C.4.3) | none (short date + short time) | Dates: Short (date and time) · Relative (Today, Yesterday) · Medium (with month name) | Datumsangaben: Kurz (Datum und Uhrzeit) · Relativ (Heute, Gestern) · Mittel (mit Monatsnamen) | View › Sorting and formats | View Options panel "Use relative dates" switches short ⇄ relative; this key is the single date model (D-66): no other date-style setting exists, and the value styles of Appendix C §C.4.1 follow it | VIEW-027, VIEWS-G247 |
| `view.calculateFolderSizes` | Bool | false | none (Size is blank for folders) | Calculate folder sizes | Ordnergrößen berechnen | View › Sorting and formats | default of the per-folder View Options "Calculate all sizes" (B.4.1); the Details pane is not governed by this key: it computes a selected folder's size automatically on local volumes and offers a *Calculate* link on network volumes (fixed, D-48) | VIEW-029, VIEWS-G252 |
| `view.truncateInMiddle` | Bool | true. ≠ Win (end ellipsis): keeps the extension visible (Mac convention) | none | Shorten long names in the middle | Lange Namen in der Mitte kürzen | View › Sorting and formats | — | VIEW-014 |
| `view.highlightOnHover` | Bool | true | none (hover highlight always) | Highlight items under the pointer | Objekte unter dem Zeiger hervorheben | View › Sorting and formats | — | VIEW-143 |
| `view.details.disclosureTriangles` | Bool | true. ≠ Win (Details is flat): Finder habit, purely additive; off = exact Windows | none | Show disclosure triangles in Details view | Aufklapppfeile in der Detailansicht anzeigen | View › Details view | View Options panel; Details is an `NSOutlineView` in both states (D-64) | VIEWS-G230, VIEWS-G231, VIEWS-G232 |
| `view.details.rememberExpandedFolders` | Bool | true | none | Remember expanded folders | Aufgeklappte Ordner merken | View › Details view | — | VIEWS-G237 |
| `view.details.alternatingRows` | Bool | false | none | Use alternating row colors | Abwechselnde Zeilenfarben verwenden | View › Details view | — | VIEW-007 |
| `view.details.fitColumnsToWindow` | Bool | false | none (columns may exceed the window) | Fit columns to the window width | Spalten an die Fensterbreite anpassen | View › Details view | — | VIEW-025 |
| `view.details.fillEmptySpace` | Bool | true. ≠ Win (the room right of the last column stays empty): long names get the room | none | Fill empty space with columns | Leeren Platz mit Spalten füllen | View › Details view | no effect while `view.details.fitColumnsToWindow` is on | VIEW-025 |
| `view.details.fillWeights` | Dictionary<PropertyKey, Int (1–10)> | name 1 | none | Columns that fill the empty space: | Spalten, die den leeren Platz füllen: | View › Details view | enabled with `view.details.fillEmptySpace` only; Name fills when none of the columns is shown | VIEW-025 |
| `view.icons.folderContentPreviews` | Bool | true | none (folder peek always, Windows 10) | Show folder contents on folder icons | Ordnerinhalt auf Ordnersymbolen anzeigen | View › Icons and thumbnails | — | VIEW-155, PANE-041 |
| `view.icons.tagDots` | Bool | true | none | Show tag colors next to names | Tag-Farben neben Namen anzeigen | View › Icons and thumbnails | — | VIEW-210 |
| `view.icons.quarantineBadge` | Bool | false | none | Mark files downloaded from the internet | Aus dem Internet geladene Dateien kennzeichnen | View › Icons and thumbnails | — | VIEW-164 |
| `view.icons.brokenAliasBadge` | Bool | true | none | Mark broken aliases and links | Defekte Aliasse und Links kennzeichnen | View › Icons and thumbnails | — | VIEW-164, DEV-178 |
| `view.icons.videoDurationBadge` | Bool | false | none | Show the duration on video thumbnails | Dauer auf Videominiaturansichten anzeigen | View › Icons and thumbnails | — | VIEW-152, PANE-063 |
| `view.statusBar.freeSpace` | Bool | true. ≠ Win (removed in Windows 7): Finder parity | none | Show available space | Verfügbaren Speicherplatz anzeigen | View › Status bar | — | VIEW-087, PANE-104 |
| `view.statusBar.iconSizeSlider` | Bool | false | none (Ctrl+wheel only) | Show the icon size slider | Regler für die Symbolgröße anzeigen | View › Status bar | applies to every view except Gallery, which always shows its own thumbnail size slider (D-49) | VIEW-011, PANE-104 |
| `view.statusBar.backgroundActivity` | Bool | true | none | Show background activity (operations, searches) | Hintergrundaktivität anzeigen (Vorgänge, Suchen) | View › Status bar | — | PANE-104 |
| `view.preview.blockDownloadedWebFiles` | Bool | true | none (fixed security behaviour since the 2025/2026 updates) | Block previews of downloaded web files | Vorschau geladener Webdateien blockieren | View › Preview pane and Quick Look | also gates Quick Look (MAC-G010); Preview Anyway (`file.previewAnyway`, D-56) unblocks one file | PANE-095, MAC-G010 |
| `view.preview.multipleSelection` | Enum(summary, focusedItem) | summary | none (placeholder, verify) | When several items are selected: Show a summary · Preview the focused item | Wenn mehrere Objekte ausgewählt sind: Zusammenfassung anzeigen · Fokussiertes Objekt anzeigen | View › Preview pane and Quick Look | — | PANE-097 |
| `view.preview.folderContents` | Bool | false | none ("No preview available.") | Preview folder contents | Ordnerinhalt in der Vorschau anzeigen | View › Preview pane and Quick Look | — | PANE-097 |
| `view.preview.showWithDetailsPane` | Bool | false | none (Details pane and Preview pane are mutually exclusive) | Show the Details pane and the preview pane together | Detailbereich und Vorschaubereich gemeinsam anzeigen | View › Preview pane and Quick Look | — | PANE-069, VIEW-081, VIEW-082 |
| `view.quickLook.scope` | Enum(selection, folder) | selection | none (PowerToys Peek pages through the folder) | Quick Look shows: Selected items only · All items in the folder | Übersicht zeigt: Nur ausgewählte Objekte · Alle Objekte im Ordner | View › Preview pane and Quick Look | — | MAC-G002 |
| `view.quickLook.downloadCloudFiles` | Bool | true | none | Download cloud-only files for Quick Look | Nur in der Cloud gespeicherte Dateien für die Übersicht laden | View › Preview pane and Quick Look | — | MAC-G008, DEV-067 |
| `view.network.thumbnails` | Bool | true | Group Policy for thumbnails on network folders (verify) | Show thumbnails | Miniaturansichten anzeigen | View › Network and slow volumes | — | VIEW-158, VIEWS-G273, DEV-060 |
| `view.network.folderPreviews` | Bool | false | none | Show folder contents on folder icons | Ordnerinhalt auf Ordnersymbolen anzeigen | View › Network and slow volumes | — | VIEWS-G273, VIEW-155 |
| `view.network.customIcons` | Bool | false | none | Show custom icons | Eigene Symbole anzeigen | View › Network and slow volumes | — | VIEWS-G273, VIEWS-G271 |
| `view.network.countFolderItems` | Bool | false | none | Count items in folders | Objekte in Ordnern zählen | View › Network and slow volumes | — | VIEWS-G273, VIEWS-G242 |
| `view.network.readContentsForColumns` | Bool | true | none | Read file contents for columns (dimensions, duration, pages) | Dateiinhalte für Spalten lesen (Abmessungen, Dauer, Seiten) | View › Network and slow volumes | — | VIEWS-G273, VIEWS-G271 |
| `view.network.previewAutoLoadLimitMB` | Int (0–1,000 MB) | 50 | none | Load previews automatically up to: | Vorschauen automatisch laden bis: | View › Network and slow volumes | — | VIEWS-G273 |
| `view.textSizePerLayout` | Dictionary<LayoutFamily(icons, list, details, tiles, content), Int (10–16 pt)> | icons 12, all others 13 | none (only the system text size) | Text size: | Textgröße: | — (View Options panel, ⌘J) | multiplied by `accessibility.textSize` | VIEWS-G240, VIEWS-G241 |

### B.2.3 Search (`search.*`)

The first two sections mirror FO ▸ Search exactly and bind to the same keys as the Search options menu toggles (SRCH-071, SRCH-082).

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `search.bypassIndex` | Bool | false | FO ▸ Search ▸ How to search "Don't use the index when searching in file folders for system files (searches might take longer)" (off) | Don't use the Spotlight index when searching folders (searches might take longer) | Beim Durchsuchen von Ordnern nicht den Spotlight-Index verwenden (Suchvorgänge dauern möglicherweise länger) | Search › How to search | — | VIEW-135, SRCH-070 |
| `search.includeSystemFiles` | Bool | true | "Include system directories" (on) = Search options ▸ Advanced options ▸ "System files" | Include system folders | Systemordner einbeziehen | Search › When searching non-indexed locations | command bar Search options ▸ Advanced options ▸ System Files; Edit ▸ Find ▸ Search Options | VIEW-136, SRCH-067, SRCH-031 |
| `search.includeCompressedFiles` | Bool | false | "Include compressed files (ZIP, CAB...)" (off) = "Zipped (compressed) folders" | Include compressed files (ZIP, TAR, 7z…) | Komprimierte Dateien einbeziehen (ZIP, TAR, 7z …) | Search › When searching non-indexed locations | Search options ▸ Advanced options ▸ Compressed Files | VIEW-137, SRCH-068, SRCH-017 |
| `search.alwaysSearchContents` | Bool | false | "Always search file names and contents (this might take several minutes)" (off) = "File contents" | Always search file names and contents (this might take several minutes) | Immer Dateinamen und -inhalte durchsuchen (dies kann einige Minuten dauern) | Search › When searching non-indexed locations | Search options ▸ Advanced options ▸ File Contents; scope bar "Contents" | VIEW-138, SRCH-066 |
| `search.thisMacIncludesNonIndexedDrives` | Bool | true | none (pre-2026 This PC searches crawled non-indexed drives) | When searching This Mac, also search drives Spotlight doesn't index (slower) | Beim Durchsuchen von „Dieser Mac“ auch Laufwerke ohne Spotlight-Index durchsuchen (langsamer) | Search › When searching non-indexed locations | — | SRCH-012 |
| `search.contentFileSizeLimitMB` | Int (1–10,000 MB) | 100 | none | Skip the contents of files larger than: | Inhalt von Dateien überspringen, die größer sind als: | Search › When searching non-indexed locations | — | SRCH-066, SRCH-072 |
| `search.defaultScope` | Enum(currentFolder, thisMac, previous) | currentFolder | none (always the current folder and its subfolders) | When performing a search: Search This Mac · Search the Current Folder · Use the Previous Search Scope | Bei Suchvorgängen: Diesen Mac durchsuchen · Aktuellen Ordner durchsuchen · Letzten Suchbereich verwenden | Search › Search scope | onboarding "Searching" page; [Use Finder's Setting] | SEARCH-G001, SEARCH-G002, SEARCH-G003, SEARCH-G006, SRCH-010 |
| `search.thisMacPersonalFoldersOnly` | Bool | false | Windows Search "Find my files: Classic" (Enhanced ≈ off) | When searching This Mac, search only my home folder and external drives | Beim Durchsuchen von „Dieser Mac“ nur den Benutzerordner und externe Laufwerke durchsuchen | Search › Search scope | — | SRCH-101 |
| `search.tagViewsIncludeServers` | Bool | false | none | Include connected servers in tag views | Verbundene Server in Tag-Ansichten einbeziehen | Search › Search scope | — | SEARCH-G007 |
| `search.webSearchURL` | String (URL template with `%@`) | `https://www.google.com/search?q=%@` (open issue 6) | "Search again in ▸ Internet" (default browser search) | “Search Again In ▸ Internet” uses: | „Erneut suchen in ▸ Internet“ verwendet: | Search › Search scope | Search Again In ▸ Internet (`search.searchAgainIn`, whose list is fixed by D-58: This Mac, Home, iCloud Drive, each volume, Libraries, File Contents, Internet, Custom…) | SRCH-013 |
| `search.resultsWhileTyping` | Bool | true. ≠ Win 11 (Enter runs the search): classic Windows and Finder behaviour | none (Windows 7/10 word wheel; Windows 11 Enter) | Show results as I type | Ergebnisse während der Eingabe anzeigen | Search › While typing | — | SRCH-003 |
| `search.fileSuggestions` | Bool | true | none (always) | Suggest files while typing | Dateien während der Eingabe vorschlagen | Search › While typing | — | SRCH-088, SRCH-064 |
| `search.colorFilters` | Bool | true | none (Windows 7/10 colour recognised keywords) | Color recognized filters (kind:, date:) | Erkannte Filter farbig markieren (kind:, date:) | Search › While typing | — | SRCH-008 |
| `search.highlightMatches` | Bool | true | none | Highlight search terms in results | Suchbegriffe in den Ergebnissen hervorheben | Search › While typing | — | SRCH-024 |
| `search.liveResults` | Bool | true. ≠ Win (snapshot until F5, verify): Spotlight results are live | none | Keep search results up to date | Suchergebnisse aktuell halten | Search › While typing | — | SRCH-028 |
| `search.nameMatching` | Enum(anywhere, wordStart) | anywhere | none (indexed: word start; crawled: anywhere; 2026: substring) | Match names: Anywhere in the name · At the start of words | Namen vergleichen: Überall im Namen · Am Wortanfang | Search › Matching | — | SRCH-034, SRCH-039 |
| `search.fuzzyNames` | Bool | false | none | Find names with small typos | Namen mit kleinen Tippfehlern finden | Search › Matching | — | SRCH-038 |
| `search.distinguishDiacritics` | Bool | false | Indexing Options ▸ Advanced "Treat similar words with diacritics as different words" (off) | Treat characters with diacritics as different (é ≠ e) | Zeichen mit diakritischen Zeichen unterscheiden (é ≠ e) | Search › Matching | — | SRCH-103 |
| `search.verifyExactPhrases` | Bool | true | none | Check exact phrases in file contents | Genaue Wortfolgen im Dateiinhalt prüfen | Search › Matching | — | SRCH-037 |
| `search.contentTypes` | List<ExtractorID> | every built-in text extractor except image text recognition | Indexing Options ▸ File Types (per extension) | Search the contents of: (check list) | Inhalt durchsuchen von: (Liste) | Search › Matching | — | SRCH-072, SRCH-103 |
| `search.textInImages` | Bool | false | none | Search text in images (slower) | Text in Bildern durchsuchen (langsamer) | Search › Matching | — | SRCH-072 |
| `search.naturalLanguage` | Bool | false | Windows 7 "Use natural language search" (off); Copilot+ semantic search | Natural language search | Suche in natürlicher Sprache | Search › Matching (hidden without Apple Intelligence) | search field sparkle toggle | SRCH-065, SRCH-039 |
| `search.nonIndexedNotice` | Bool | true | info bar "Searches might be slow in non-indexed locations" (don't show again, verify) | Show a notice when searching locations Spotlight doesn't index | Hinweis anzeigen, wenn Orte ohne Spotlight-Index durchsucht werden | Search › Index | the notice's "Don't Show Again" | SRCH-022 |
| `search.nameIndex.enabled` | Bool | false | none | Fast name search for drives Spotlight doesn't index | Schnelle Namenssuche für Laufwerke ohne Spotlight-Index | Search › Index | — | SRCH-106 |
| `search.nameIndex.locations` | List<Bookmark> | [] `†` | none | Locations: (+ / −) | Orte: (+ / −) | Search › Index | — | SRCH-106 |
| `search.nameIndex.addFrequentLocations` | Bool | false | Windows Search "Automatically find additional relevant locations" (2026) | Automatically add frequently used locations | Häufig verwendete Orte automatisch hinzufügen | Search › Index | — | SRCH-104 |

### B.2.4 Privacy (`privacy.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `privacy.showRecentFiles` | Bool | true | FO ▸ General ▸ Privacy "Show recently used files" (on) | Show recently used files | Zuletzt verwendete Dateien anzeigen | Privacy › Home | Home ▸ Recent section, which is also where Go ▸ Recents (`go.recents`, ⇧⌘F), `shell:Recent` and a typed "Recents" lead: there is no separate Recents location (D-33) | VIEW-093, PANE-046, PANE-050 |
| `privacy.showFrequentFolders` | Bool | true | "Show frequently used folders" (on) | Show frequently used folders | Häufig verwendete Ordner anzeigen | Privacy › Home | also gates recording for Go ▸ Recent Folders (D-36; there is no separate switch for it) and the Dock menu "Frequent" (jump list parity) | VIEW-094, PANE-042, NAV-140, NAV-141, NAV-142 |
| `privacy.includeOtherAppsRecents` | Bool | true | implicit (recent items of all apps) | Include files opened in other apps | In anderen Apps geöffnete Dateien einbeziehen | Privacy › Home | — | VIEW-093, PANE-046 |
| `privacy.includeICloudFiles` | Bool | true | "Include account-based insights, recent, favorite, and recommended files" (formerly "Show files from Office.com"; on when signed in) | Include iCloud Drive recents and shared files | Zuletzt verwendete und geteilte Dateien aus iCloud Drive einbeziehen | Privacy › Home | — | VIEW-095, PANE-049, PANE-050 |
| `privacy.showRecommended` | Bool | false | "Show recommended section" (24H2+, off for local accounts, verify) | Show recommended section | Bereich „Empfohlen“ anzeigen | Privacy › Home | — | PANE-048 |
| `privacy.saveSearchHistory` | Bool | true | Group Policy "Turn off display of recent search entries in the File Explorer search box" (not configured) | Save search history | Suchverlauf speichern | Privacy › History | also gates which entries Find Command or Folder… remembers | SRCH-084, SRCH-087, PAL-006 |
| `privacy.saveAddressHistory` | Bool | true | none (typed paths are always recorded) | Save address bar history | Adressleistenverlauf speichern | Privacy › History | covers the address bar and the Go to Folder sheet (`go.goToFolder`, ⇧⌘G), which share one typed-path history and the same `AddressResolver` (D-35) | NAV-062, NAV-064 |

### B.2.5 Navigation (`navigation.*`)

The first six rows are the Windows FO ▸ View ▸ Navigation pane group, in Windows order.

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `navigation.pane.alwaysShowAvailabilityStatus` | Bool | true (verify; research sources disagree) | FO ▸ View ▸ Nav pane "Always show availability status" | Always show availability status | Verfügbarkeitsstatus immer anzeigen | Navigation › Navigation pane | — | VIEW-122, PANE-016, DEV-063 |
| `navigation.pane.expandToOpenFolder` | Bool | false | "Expand to open folder" (off) | Expand to open folder | Zum geöffneten Ordner erweitern (D-46, same wording as Appendix A) | Navigation › Navigation pane | View ▸ Navigation Pane ▸ Expand to Open Folder (`nav.expandToOpenFolder`); navigation pane background menu | VIEW-123, NAV-130, PANE-020, CMD-281 |
| `navigation.pane.showAllFolders` | Bool | false | "Show all folders" (off) | Show all folders | Alle Ordner anzeigen | Navigation › Navigation pane | View ▸ Navigation Pane ▸ Show All Folders (`nav.showAllFolders`); navigation pane background menu | VIEW-124, PANE-013, CMD-281 |
| `navigation.pane.showLibraries` | Bool | false | "Show libraries" (off) | Show libraries | Bibliotheken anzeigen | Navigation › Navigation pane | View ▸ Navigation Pane ▸ Show Libraries (`nav.showLibraries`); navigation pane background menu | VIEW-125, PANE-011, DEV-107 |
| `navigation.pane.showNetwork` | Bool | true | "Show network" (on) | Show network | Netzwerk anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showNetwork`) | VIEW-126, PANE-009, PANE-017 |
| `navigation.pane.showThisMac` | Bool | true | "Show This PC" (on) | Show This Mac | „Dieser Mac“ anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showThisMac`) | VIEW-127, PANE-007, PANE-017 |
| `navigation.pane.showHome` | Bool | true | none (registry only) | Show Home | „Start“ anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showHome`) | PANE-003, PANE-017 |
| `navigation.pane.showGallery` | Bool | true | none (registry only) | Show Gallery | „Katalog“ anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showGallery`) | PANE-004, PANE-017 |
| `navigation.pane.showCloudProviders` | Bool | true | none | Show iCloud Drive and cloud providers | iCloud Drive und Cloud-Anbieter anzeigen | Navigation › Navigation pane | — | PANE-005, DEV-061 |
| `navigation.pane.showQuickAccess` | Bool | true | none | Show pinned folders (Quick access) | Angeheftete Ordner anzeigen (Schnellzugriff) | Navigation › Navigation pane | — | PANE-006, PANE-017 |
| `navigation.pane.removableDrivesAtTopLevel` | Bool | true | none (Windows 11 shows removable drives as roots, verify) | Show removable drives at the top level | Wechseldatenträger auf oberster Ebene anzeigen | Navigation › Navigation pane | — | PANE-008, DEV-009 |
| `navigation.pane.showServers` | Bool | true | none | Show servers | Server anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showServers`) | SRV-001 |
| `navigation.pane.showWorkspaces` | Bool | true | none | Show workspaces | Arbeitsbereiche anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showWorkspaces`) | TAB-085 |
| `navigation.pane.showTags` | Bool | true | none | Show tags | Tags anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showTags`) | MAC-G020 |
| `navigation.pane.showRecentTags` | Bool | true (Finder default, verify) | none | Show recent tags | Zuletzt verwendete Tags anzeigen | Navigation › Navigation pane | — | MAC-G020 |
| `navigation.pane.showTrash` | Bool | true. ≠ Win (Recycle Bin only with "Show all folders"): Mac users expect the Trash in the sidebar | none | Show Trash | Papierkorb anzeigen | Navigation › Navigation pane | navigation pane background menu (`nav.showTrash`) | PANE-012, DEV-094 |
| `navigation.pane.showDevices` | Bool | true | Windows Settings "Show mobile device in File Explorer" (different feature) | Show connected devices (iPhone, cameras) | Verbundene Geräte anzeigen (iPhone, Kameras) | Navigation › Navigation pane | — | PANE-014, DEV-028 |
| `navigation.pane.showSystemRoot` | Bool | false | none | Show the system root folder (/) | Systemstammordner anzeigen (/) | Navigation › Navigation pane | — | PANE-010 |
| `navigation.pane.layout` | Enum(windows11, windows10) | windows11 | none (Windows 10 had the Quick access node) | Layout: Windows 11 (Home and pinned folders) · Windows 10 (Quick access node) | Layout: Windows 11 (Start und angeheftete Ordner) · Windows 10 (Knoten „Schnellzugriff“) | Navigation › Navigation pane | — | PANE-015, PANE-002 |
| `navigation.pane.sectionStyle` | Enum(separators, headings) | separators | none | Separate sections with: Lines · Headings | Abschnitte trennen durch: Linien · Überschriften | Navigation › Navigation pane | — | PANE-002 |
| `navigation.pane.sectionOrder` | List<String (section)> | cloud, quickAccess, locations, tags, workspaces, servers. Unknown names are kept, missing ones are added at their default place | none (fixed order) | Order of the sections: | Reihenfolge der Abschnitte: | Navigation › Navigation pane | drag a heading in the pane; its menu (`nav.moveSectionUp`, `nav.moveSectionDown`, `nav.resetSectionOrder`) | PANE-169 |
| `navigation.pane.iconStyle` | Enum(symbols, fullColor) | symbols. ≠ Win (full-colour icons): macOS sidebar convention (HIG) | none | Icons: Symbols in the accent color · Full-color icons | Symbole: In der Akzentfarbe · Farbig | Navigation › Navigation pane | — | PANE-016 |
| `navigation.pane.disclosureTriangles` | Enum(always, onHover) | always. ≠ Win (chevrons fade out): Mac source lists always show them, and keyboard users need them (A11Y-G046) | none | Show disclosure triangles: Always · When pointing at the pane | Aufklapppfeile anzeigen: Immer · Beim Zeigen auf den Bereich | Navigation › Navigation pane | — | PANE-019, A11Y-G046 |
| `navigation.pane.archivesAsFolders` | Bool | true | implicit (ZIP files are shell folders) | Show compressed files as folders | Komprimierte Dateien als Ordner anzeigen | Navigation › Navigation pane | — | PANE-018, DEV-078 |
| `navigation.pane.thisMacLabel` | Enum(thisMac, computerName) | thisMac | none ("This PC") | Name “This Mac”: This Mac · The computer name | „Dieser Mac“ benennen: Dieser Mac · Mit dem Computernamen | Navigation › Navigation pane | — | PANE-007, DEV-001 |
| `navigation.thisMac.showFolders` | Bool | true (§5.5). ≠ Win 11 (Folders group removed; Windows 10 showed it) | none | Show standard folders on This Mac | Standardordner in „Dieser Mac“ anzeigen | Navigation › This Mac and Network | — | DEV-001, PANE-007 |
| `navigation.thisMac.showAllVolumes` | Bool | false | none (recovery and EFI partitions are hidden) | Show all volumes, including system volumes | Alle Volumes anzeigen, auch Systemvolumes | Navigation › This Mac and Network | — | DEV-006 |
| `navigation.network.showHiddenShares` | Bool | false | none (`$` shares are hidden) | Show hidden shares ($) | Versteckte Freigaben anzeigen ($) | Navigation › This Mac and Network | — | DEV-043 |
| `navigation.addressBar.style` | Enum(breadcrumbs, text) | breadcrumbs | none | Address bar shows: Breadcrumbs · The path as text | Adressleiste zeigt: Pfadsegmente · Den Pfad als Text | Navigation › Address bar | — | NAV-036 |
| `navigation.addressBar.suggestions` | Bool | true | registry `AutoComplete\AutoSuggest` (yes) | Show suggestions while typing | Vorschläge während der Eingabe anzeigen | Navigation › Address bar | — | NAV-060, NAV-065 |
| `navigation.addressBar.inlineCompletion` | Bool | false | Internet Options ▸ Advanced "Use inline AutoComplete in File Explorer and Run Dialog" (off) | Complete addresses inline | Adressen während der Eingabe ergänzen | Navigation › Address bar | — | NAV-061 |
| `navigation.addressBar.tabCompletion` | Bool | false | none | Complete paths with the Tab key (like Terminal) | Pfade mit der Tabulatortaste ergänzen (wie im Terminal) | Navigation › Address bar | — | NAV-066 |
| `navigation.addressBar.networkPathStyle` | Enum(url, unc) | url. ≠ Win (UNC): macOS paths are URLs; typed UNC paths are always accepted | none (`\\server\share`) | Show network paths as: `smb://server/share` · `\\server\share` | Netzwerkpfade anzeigen als: `smb://server/share` · `\\server\share` | Navigation › Address bar | — | DEV-050, DEV-043, NAV-049 |
| `navigation.addressBar.serversUnderNetwork` | Bool | true | implicit (`\\server\share` sits under Network) | Show connected servers under Network in the address bar | Verbundene Server in der Adressleiste unter „Netzwerk“ anzeigen | Navigation › Address bar | — | NAV-002 |
| `navigation.abbreviateHome` | Bool | false | none (full paths) | Show the home folder as ~ in paths | Benutzerordner in Pfaden als ~ anzeigen | Navigation › Address bar | applies to the address field, full-path titles and tab tooltips (not to Copy as Path) | NAV-031, NAV-110, TAB-019 |
| `navigation.home.frequentFolderLimit` | Int (0–50) | 10 | none (up to 10 in Windows 10) | Frequent folders to show: | Anzahl häufig verwendeter Ordner: | Navigation › Home | — | PANE-042 |
| `navigation.home.recentFileLimit` | Int (5–100) | 20 | none (20 in Windows 10; Windows 11 up to 25, verify) | Recent files to show: | Anzahl zuletzt verwendeter Dateien: | Navigation › Home | — | PANE-046 |
| `navigation.home.sections` | List<HomeSection(id, visible)> | recommended, quickAccess, tags (shown automatically when tagged items exist), favorites, recent, shared — all visible | none (fixed order) | Sections: (reorder, show or hide) | Bereiche: (anordnen, ein- oder ausblenden) | Navigation › Home | View ▸ Customize Home… (`view.customizeHome`) | PANE-040, MAC-G025, PANE-049 |
| `navigation.home.tagFavoriteFiles` | Bool | false | none | Also tag favorite files with “Favorite” | Favorisierte Dateien zusätzlich mit dem Tag „Favorit“ versehen | Navigation › Home | the tag is written by a `PropertyWriter` job (D-26) | PANE-045 |
| `navigation.gallery.collection` | List<Bookmark> | Pictures, Desktop, Downloads (§5.5) `†`. ≠ Win (Pictures library only) | Gallery ▸ Collection ▸ "Manage collection" | Collection folders: [Manage Collection…] | Sammlungsordner: [Sammlung verwalten …] | Navigation › Gallery | View ▸ Collection ▸ Manage Collection… (`view.manageCollection`); Gallery command bar | PANE-058, PANE-059, VIEW-016 |
| `navigation.gallery.includePhotosLibrary` | Bool | false | none (OneDrive Camera Roll) | Include the Photos library | Fotos-Mediathek einbeziehen | Navigation › Gallery | — | PANE-058 |
| `navigation.gallery.playVideosOnHover` | Bool | false | none | Play videos when pointing at them | Videos beim Zeigen abspielen | Navigation › Gallery | — | PANE-063, A11Y-G101 |

### B.2.6 Files (`files.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `files.parallelJobsPerVolume` | Int (1–8) | 2 (§4.4). ≠ Win (all operations run at once) | none | Operations running at the same time per destination volume: | Gleichzeitige Vorgänge pro Zielvolume: | Files › Copy and move | — | OPS-047, OPS-043 |
| `files.copiesGetNewCreationDate` | Bool | false. ≠ Win (copies get a new creation date): Finder keeps both dates (OPS-054 decision) | none | Give copies a new creation date (like Windows) | Kopien ein neues Erstellungsdatum geben (wie Windows) | Files › Copy and move | — | OPS-054 |
| `files.avoidAppleDoubleFiles` | Bool | false | none | Don't create ._ files on non-Mac volumes | Keine ._-Dateien auf Nicht-Mac-Volumes erstellen | Files › Copy and move | — | OPS-054, DEV-091 |
| `files.windowsInvalidCharacters` | Enum(ask, replace, keep) | ask | none (Windows never allows them) | Names with characters Windows doesn't allow: Ask · Replace with _ · Keep | Namen mit Zeichen, die Windows nicht erlaubt: Nachfragen · Durch _ ersetzen · Beibehalten | Files › Copy and move | — | DEV-055, OPS-073 |
| `files.confirmOpeningMoreThan` | Int (2–1,000 items) | 15 | Group Policy `MultipleInvokePromptMinimum` (15; hides Open, Print and Edit) | Ask before opening, printing or editing more than … items at once | Vor dem gleichzeitigen Öffnen, Drucken oder Bearbeiten von mehr als … Objekten nachfragen | Files › Copy and move | applies to Open, Print… and Edit (`file.open`, `file.print`, `file.edit`; D-68) | CMD-196, TAB-027 |
| `files.warnBeforeDropBox` | Bool | true | none | Warn before putting items into drop boxes | Vor dem Ablegen in Briefkästen warnen | Files › Copy and move | — | NAV-G022 |
| `files.confirmTrash` | Bool | false (D-10, §5.8): only moving to the Trash is governed by this key; permanent deletion always asks | Recycle Bin Properties "Display delete confirmation dialog" (off) | Display delete confirmation dialog | Dialog zur Bestätigung des Löschvorgangs anzeigen | Files › Delete and Trash | File ▸ Show Delete Confirmation (`trash.showDeleteConfirmation`) | OPS-077, DEV-096, CMD-068 |
| `files.trash.removeImmediately` | Dictionary<VolumeUUID, Bool> | {} (every volume uses the Trash) | Recycle Bin Properties "Don't move files to the Recycle Bin. Remove files immediately when deleted." (per location) | Don't move items to the Trash. Remove items immediately when deleted. (per volume) | Objekte nicht in den Papierkorb legen, sondern beim Löschen sofort entfernen (pro Volume) | Files › Delete and Trash | Trash Settings… (`trash.settings`) | OPS-079, DEV-101, CMD-025 |
| `files.trash.removableDrives` | Enum(moveToTrash, deleteImmediately) | moveToTrash. ≠ Win (removable drives have no Recycle Bin): undoable, macOS standard | implicit | On removable drives, deleting: Moves items to the Trash · Deletes items immediately (like Windows) | Löschen auf Wechseldatenträgern: Legt Objekte in den Papierkorb · Löscht Objekte sofort (wie Windows) | Files › Delete and Trash | Trash Settings… (`trash.settings`) | DEVICES-G6, OPS-078 |
| `files.trash.ejectWithItems` | Enum(ask, keep, empty) | ask | none | When ejecting a drive with items in the Trash: Ask · Eject and keep the items · Empty them, then eject | Beim Auswerfen eines Laufwerks mit Objekten im Papierkorb: Nachfragen · Auswerfen und Objekte behalten · Objekte löschen, dann auswerfen | Files › Delete and Trash | the eject alert's suppression check box sets `keep`; Empty Trash on This Volume… (`trash.emptyVolume`, D-56) empties one volume's Trash at any time | DEVICES-G7 |
| `files.trash.showDisconnectedDriveNote` | Bool | true | none | Show a note about items on disconnected drives | Hinweis auf Objekte auf getrennten Laufwerken anzeigen | Files › Delete and Trash | — | DEVICES-G8 |
| `files.trash.showOtherComputersItems` | Bool | false | none | Show items deleted on other computers on external drives | Auf anderen Computern gelöschte Objekte auf externen Laufwerken anzeigen | Files › Delete and Trash | — | DEVICES-G11 |
| `files.trash.maxSizeGB` | Int? (1–10,000 GB) | nil = no limit. ≠ Win (custom size per volume): macOS has no Trash limit and Finder enforces none | Recycle Bin Properties "Custom size: Maximum size (MB)" | Limit the Trash size to: | Größe des Papierkorbs begrenzen auf: | Files › Delete and Trash | Trash Settings… (`trash.settings`) | DEV-101, OPS-079 |
| `files.trash.doubleClick` | Enum(properties, quickLook) | properties | double-click on a Recycle Bin item opens Properties | Double-clicking an item in the Trash: Shows its properties · Opens Quick Look | Doppelklick auf ein Objekt im Papierkorb: Zeigt die Eigenschaften · Öffnet die Übersicht | Files › Delete and Trash | — | CMD-284 |
| `files.iCloud.warnBeforeRemoving` | Bool | true, seeded once from Finder's `FXEnableRemoveFromICloudDriveWarning` (B.5.7) | none (OneDrive shows its own notices) | Show warning before removing from iCloud Drive | Warnung vor dem Entfernen aus iCloud Drive anzeigen | Files › Delete and Trash | the alerts' "Don't ask again" check box | MAC-G040, MAC-G041, MAC-G042 |
| `files.cloud.freeAfterUpload` | Dictionary<CloudID, Enum(never, afterUpload, afterOneDay, afterSevenDays)> | {} (never, for every cloud; `AppSettings.CloudFreePolicy.standard`, D-135) | none (Storage Sense is about space, not uploads) | Free up space after uploading: Never · Right after the upload · After 1 day without opening · After 7 days without opening (per cloud) | Nach dem Hochladen Speicherplatz freigeben: Nie · Direkt nach dem Hochladen · Nach 1 Tag ohne Öffnen · Nach 7 Tagen ohne Öffnen (pro Cloud) | Files › Cloud | — | DEV-210 |
| `files.ejectRemovesMacHelperFiles` | Bool | false | none | Remove macOS helper files when ejecting FAT and exFAT drives | Beim Auswerfen von FAT- und exFAT-Laufwerken macOS-Hilfsdateien entfernen | Files › Delete and Trash | drive context menu "Eject for Windows…" (⌥ alternate of Eject) | DEVICES-G12 |
| `files.copyNaming` | Enum(windows, finder) | windows (§5.8, D-11). The duplicate naming style also names new aliases: Windows style `Name - Alias`, Finder style `Name alias` (German `Name - Alias` / `Name Alias`); there is no separate alias naming setting (B.6) | fixed "Name - Copy", "Name - Copy (2)"; shortcuts "Name - Shortcut" | Name copies and aliases: Name - Copy (2), Name - Alias · Name copy 2, Name alias | Kopien und Aliasse benennen: Name - Kopie (2), Name - Alias · Name Kopie 2, Name Alias | Files › Names | — | OPS-005, OPS-006, OPS-061, CMD-374, OPS-101, OPS-105, CMD-211, DEV-183 |
| `files.aliasKind` | Enum(alias, symbolicLink) | alias | none (.lnk shortcuts) | Create Alias makes: Aliases · Symbolic links | „Alias erstellen“ erzeugt: Aliasse · Symbolische Links | Files › Names | — | CMD-065, DEV-173, DEV-179, OPS-104 |
| `files.warnOnExtensionChange` | Bool | true | fixed warning "If you change a file name extension, the file might become unusable." | Show warning before changing an extension | Vor dem Ändern einer Dateinamenerweiterung warnen | Files › Names | — | OPS-088 |
| `files.avoidDoubleExtension` | Bool | true. ≠ Win (typing "name.txt" gives "name.txt.txt"): Finder avoids the pitfall | none | Don't add a hidden extension twice when renaming | Ausgeblendete Erweiterung beim Umbenennen nicht doppelt anhängen | Files › Names | — | OPS-092 |
| `files.windowsNameRulesEverywhere` | Bool | false | none (Windows rules apply everywhere) | Use Windows file-name rules on all volumes | Windows-Regeln für Dateinamen auf allen Volumes verwenden | Files › Names | — | NAV-G005, OPS-086, OPS-087 |
| `files.internetShortcutFormat` | Enum(automatic, webloc, url) | automatic (.webloc on Mac volumes, .url on FAT, exFAT and SMB) | fixed .url | Internet shortcuts: Automatic · .webloc · .url | Internetverknüpfungen: Automatisch · .webloc · .url | Files › Names | — | DEV-180, OPS-103 |
| `files.copyAsPath.format` | Enum(quoted, plain, shellEscaped, fileURL) | quoted | fixed: every path in double quotes | Copy as Path format: Quoted · Plain · Shell-escaped · File URL | Format für „Als Pfad kopieren“: In Anführungszeichen · Ohne Anführungszeichen · Für die Shell maskiert · Datei-URL | Files › Copy as Path | `edit.copyAsPath`; Edit ▸ Copy Path As ▸ (⌥) offers the other formats once | OPS-014, NAV-018, CMD-212, CMD-355 |
| `files.copyAsPath.abbreviateHome` | Bool | false | none | Abbreviate the home folder as ~ | Benutzerordner als ~ abkürzen | Files › Copy as Path | — | CMD-212, OPS-016 |
| `files.archives.open` | Enum(asFolder, archiveUtility) | asFolder | implicit (a ZIP file opens as a folder) | Open compressed files: As folders · With Archive Utility | Komprimierte Dateien öffnen: Als Ordner · Mit dem Archivierungsprogramm | Files › Archives and disk images | browsing uses the archive engine of D-53 (`/usr/bin/tar` and `ditto`, no bundled libarchive): Zstandard only where the system bsdtar supports it, encrypted 7z and RAR archives show a "not supported" error | DEV-078, DEV-079 |
| `files.archives.extraExtractCommands` | Bool | false | none (Extract All only) | Show “Extract Here” and “Extract to ‘Name’” | „Hier extrahieren“ und „Nach ‚Name‘ extrahieren“ anzeigen | Files › Archives and disk images | archive context menu: `archive.extractHere`, `archive.extractToFolderNamed` (Appendix A §5.9; the label quotes their titles fixed by D-57, "Extract Here" / „Hier extrahieren“ and "Extract to “%@”" / „Nach „%@“ extrahieren“, with the sample name "Name" for `%@` and nested quotes) | DEV-084 |
| `files.archives.hideMacMetadata` | Bool | true | none | Hide __MACOSX folders in archives | __MACOSX-Ordner in Archiven ausblenden | Files › Archives and disk images | — | DEV-091 |
| `files.archives.includeMacMetadata` | Bool | false | none | Include macOS metadata when compressing | Beim Komprimieren macOS-Metadaten einbeziehen | Files › Archives and disk images | — | DEV-091, DEV-086 |
| `files.archives.storeSymlinks` | Bool | true | none | Store symbolic links as links | Symbolische Links als Links speichern | Files › Archives and disk images | — | DEV-086, DEV-090 |
| `files.diskImages.open` | Enum(mountAndOpen, defaultApp) | mountAndOpen | double-click mounts an ISO/IMG and opens it | Open disk images: Mount and open in MacExplorer · With the default app | Festplattenimages öffnen: Aktivieren und in MacExplorer öffnen · Mit der Standard-App | Files › Archives and disk images | — | DEV-033, DEV-035 |
| `files.diskImages.verify` | Bool | true | none | Verify disk images before mounting | Festplattenimages vor dem Aktivieren überprüfen | Files › Archives and disk images | — | DEV-033 |
| `files.drag.showDropDescription` | Bool | true | fixed drop description ("Move to Documents") | Show what a drop will do (Move to, Copy to) | Anzeigen, was beim Ablegen passiert („Verschieben nach“, „Kopieren nach“) | Files › Drag and drop | size: `accessibility.dragLabelSize` | OPS-024 |
| `files.drag.springLoadedFolders` | Bool | false. Tabs still switch and navigation pane nodes still expand on hover (Windows) | none (the content area never springs open) | Open folders while dragging over them | Ordner beim Ziehen darüber öffnen | Files › Drag and drop | trigger mode: `accessibility.springLoading` | NAV-G014, OPS-026, OPS-027, VIEW-145 |
| `files.drag.dropTray` | Bool | false | Windows 2026 "Drop Tray" (System ▸ Multitasking) | Show share targets while dragging | Ziele zum Teilen beim Ziehen anzeigen | Files › Drag and drop | — | CMD-033, DEV-140, OPS-040 |
| `files.undoLevels` | Int (10–1,000) | 100 | none (undocumented depth) | Undo levels: | Anzahl der Widerrufen-Schritte: | Files › Undo | — | OPS-111 |
| `files.contextMenu.style` | Enum(compact, full) | compact | Windows 11 modern menu with "Show more options" | Menu style: Compact (Windows 11, “More Options” submenu) · Full (Windows 10 classic) | Menüstil: Kompakt (Windows 11, Untermenü „Weitere Optionen“) · Vollständig (klassisches Windows 10) | Files › Context menus | ⌥- or ⇧-secondary-click opens the full menu once (Appendix A §5.1) | CMD-190, CMD-191, OPS-123 |
| `files.contextMenu.groupManageFile` | Bool | false | Windows 11 2025+ "Manage file" flyout (Insider) | Group rarely used commands under “Manage File” | Selten verwendete Befehle unter „Datei verwalten“ zusammenfassen | Files › Context menus | `file.manageFileMenu` | CMD-205 |
| `files.contextMenu.clipboardCommands` | Enum(menuItems, iconRow) | menuItems. ≠ Win (icon row): macOS menus are text; the icon row is optional (CMD-190) | Windows 2026 Context Menu page "show … as text" | Show Cut, Copy, Paste, Rename, Share and Delete as: Menu items · A row of icons | Ausschneiden, Kopieren, Einsetzen, Umbenennen, Teilen und Löschen anzeigen als: Menüeinträge · Symbolzeile (Paste = „Einsetzen“, D-39) | Files › Context menus | — | CMD-190, CMD-194, OPS-123 |
| `files.contextMenu.propertiesAtBottom` | Bool | true | Windows 2026 Context Menu page "move Properties to the bottom" | Show Properties at the bottom | „Eigenschaften“ unten anzeigen | Files › Context menus | — | CMD-194 |
| `files.contextMenu.quickActions` | Enum(submenu, mainMenu) | submenu | per app extension: main menu or submenu | Show Quick Actions and custom actions: In a submenu · In the main menu | Schnellaktionen und eigene Aktionen anzeigen: In einem Untermenü · Im Hauptmenü | Files › Context menus | Services items are not affected: they always go at the end of context menus (D-68) | CMD-194, CMD-195 |
| `files.contextMenu.macAdditions` | Bool | true | none | Show Mac additions | Mac-Ergänzungen anzeigen | Files › Context menus | — | CMD-257 |
| `files.contextMenu.hiddenCommands` | List<CommandID> | [] | Windows 2026 Context Menu page toggles (Send to, Create shortcut, Print) | Hide commands: (check list) | Befehle ausblenden: (Liste) | Files › Context menus | — | CMD-194 |

### B.2.7 Keyboard (`keyboard.*`)

**Storage:** the binding rows are persisted in `KeyBindings.json` (preset + binding differences, Appendix A §1.1), not in `settings.v1`. `KeyBindingsStore` (ExplorerStores, D-30) owns the file; `SettingsStore` exposes the rows as typed values on top of it, so the Settings window, Restore Defaults, Reset All and export treat them like other keys. `keyboard.preset` is the file's `preset` field, and every other binding row is a view over the bindings of the named commands. Two rows are **not** binding rows and are ordinary `settings.v1` keys (B.5.1), because the Appendix A §1.1 schema has only `version`, `preset` and `bindings`: `keyboard.avoidVoiceOverKeys` (the effective-binding resolver of Appendix A §1.1 reads it and applies the §1.3 rule 5 remap of the Sort By bindings; user overrides of those commands still win) and `keyboard.alwaysAskOnDrop` (read by the drop handling, not by any binding). The preset-linked rows have **preset-dependent defaults** (Windows preset / Finder-compatible preset); switching the preset sets them to the new preset's values after a confirmation that lists what changes, and clears the binding overrides. Appendix A §1.5 is the source of this list.

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `keyboard.preset` | Enum(windows, finder) | windows | none | Keyboard shortcuts: Windows · Finder-compatible | Tastaturkurzbefehle: Windows · Finder-kompatibel | Keyboard › Keyboard shortcuts | Help ▸ Keyboard Shortcuts | CMD-000, VIEW-010, MAC-G005 |
| `keyboard.returnKeyRenames` | Bool | false (Finder preset: true) (§5.8) | none (Enter opens) | Return key renames (like Finder) | Zeilenschalter benennt um (wie im Finder) | Keyboard › Keyboard shortcuts | bindings of `file.open` / `file.rename` | CMD-351, OPS-083, VIEW-195, NAV-094 |
| `keyboard.deleteKeyAction` | Enum(goBack, nothing) | goBack (Windows; Finder preset: nothing) (D-07). Moving to the Trash is deliberately not offered for plain ⌫ (too dangerous, B.6); outside the Trash ⌘⌫ always moves to the Trash, whatever this key says (Appendix A) | none (Backspace goes back) | Delete key (⌫) in the file list: Goes back · Does nothing | Rückschritttaste (⌫) in der Dateiliste: Geht zurück · Tut nichts | Keyboard › Keyboard shortcuts | binding of `go.back` (`file.moveToTrash` keeps ⌘⌫ in every preset) | NAV-091 |
| `keyboard.commandYAction` | Enum(redo, quickLook) | redo (Finder preset: quickLook) | Ctrl+Y = Redo | ⌘Y: Redo · Quick Look | ⌘Y: Wiederholen · Übersicht | Keyboard › Keyboard shortcuts | bindings of `edit.redo` / `file.quickLook` | CMD-346, MAC-G005, OPS-107 |
| `keyboard.optionDoubleClick` | Enum(properties, openAndCloseWindow) | properties (Finder preset: openAndCloseWindow) | Alt+double-click = Properties | ⌥-double-click: Shows properties · Opens and closes the window | ⌥-Doppelklick: Zeigt die Eigenschaften · Öffnet und schließt das Fenster | Keyboard › Mouse and drag | bindings of `file.properties` / `file.openAndCloseWindow` | CMD-372 |
| `keyboard.commandNineSelectsLastTab` | Bool | false | Ctrl+9 = ninth tab (verify) | ⌘9 selects the last tab | ⌘9 wählt den letzten Tab | Keyboard › Keyboard shortcuts | binding of the tab-select command | TAB-014 |
| `keyboard.avoidVoiceOverKeys` | Bool | false (offered automatically while VoiceOver runs); stored in `settings.v1` | none | Avoid VoiceOver keys (⌃⌥) | VoiceOver-Tasten vermeiden (⌃⌥) | Keyboard › Keyboard shortcuts | Sort By `⌃⌥⌘1`…`⌃⌥⌘7` → `⌥⌘1`…`⌥⌘7` (Appendix A §1.3 rule 5) | MENUS-G17 |
| `keyboard.alwaysAskOnDrop` | Bool | false; stored in `settings.v1` | right-drag shows the drop menu | Always ask what to do when dropping | Beim Ablegen immer fragen, was geschehen soll | Keyboard › Mouse and drag | drop menu (Appendix A §3.5) | CMD-401, A11Y-G111, OPS-025 |
| `keyboard.bindingOverrides` | Dictionary<CommandID, List<Shortcut>> | {} | none | (shortcut editor, per command) | (Kurzbefehl-Editor, pro Befehl) | Keyboard › Customize shortcuts | [Reset to Preset] clears it | CMD-000, MENUS-G15, MENUS-G16 |

### B.2.8 Accessibility (`accessibility.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `accessibility.textSize` | Double? (0.85–2.25) | nil = follow the system per-app text size (Finder does) | Windows Settings ▸ Accessibility ▸ Text size (100–225 %) | Text size: Follow system · Custom (85 %–225 %) | Textgröße: Wie System · Eigene (85 %–225 %) | Accessibility › Text | View ▸ Text Size ▸ Bigger / Smaller / Default (`view.textBigger` ⌃⌘+, `view.textSmaller`, `view.textDefault`; §5.7) | A11Y-G080, A11Y-G081, A11Y-G083, VIEWS-G241 |
| `accessibility.increaseTextContrast` | Enum(automatic, always, never) | automatic (on while macOS Increase Contrast is on) | contrast themes | Increase text contrast: Automatically · Always · Never | Textkontrast erhöhen: Automatisch · Immer · Nie | Accessibility › Text | — | A11Y-G093, A11Y-G090 |
| `accessibility.itemDescriptions` | Enum(brief, standard, full) | standard | Narrator verbosity (system) | Item descriptions: Brief · Standard · Full | Objektbeschreibungen: Kurz · Standard · Vollständig | Accessibility › VoiceOver | — | A11Y-G003, A11Y-G002 |
| `accessibility.speakExtensions` | Bool | true | none | Speak file name extensions | Dateinamenerweiterungen vorlesen | Accessibility › VoiceOver | — | A11Y-G002 |
| `accessibility.announceOperations` | Bool | true | none | Announce file operations | Dateivorgänge ansagen | Accessibility › VoiceOver | — | A11Y-G021 |
| `accessibility.announceProgress` | Bool | false | none | Announce progress every 25 percent | Fortschritt alle 25 Prozent ansagen | Accessibility › VoiceOver | — | A11Y-G021 |
| `accessibility.announceFolderChanges` | Bool | true | none | Announce folder changes | Ordneränderungen ansagen | Accessibility › VoiceOver | — | A11Y-G022 |
| `accessibility.announceSearchResults` | Bool | true | none | Announce search results | Suchergebnisse ansagen | Accessibility › VoiceOver | — | A11Y-G023 |
| `accessibility.announceSelection` | Bool | true | none | Announce selection changes | Auswahländerungen ansagen | Accessibility › VoiceOver | — | A11Y-G024 |
| `accessibility.announceForOtherScreenReaders` | Bool | false | none | Post announcements for other screen readers | Ansagen auch für andere Bildschirmleser senden | Accessibility › VoiceOver | — | A11Y-G020 |
| `accessibility.infoTipsForKeyboardFocus` | Bool | true | none | Show pop-up descriptions for the keyboard focus | Popupbeschreibungen für den Tastaturfokus anzeigen | Accessibility › Keyboard and pointer | — | A11Y-G046, VIEW-170 |
| `accessibility.typeAheadDelay` | Double (0.5–5.0 s) | 1.0 | system timing (about 1 s) | Type-ahead delay: | Verzögerung der Direktauswahl: | Accessibility › Keyboard and pointer | — | A11Y-G112, A11Y-G065, NAV-093, VIEW-187 |
| `accessibility.renameByClickingName` | Bool | true | fixed (a slow second click renames) | Rename by clicking a selected name | Durch Klicken auf einen ausgewählten Namen umbenennen | Accessibility › Keyboard and pointer | — | A11Y-G065, OPS-083 |
| `accessibility.springLoading` | Enum(followSystem, off, spaceBarOnly) | followSystem | none (hover delay) | Spring-loading: Follow system · Off · Space bar only | Aufspringende Ordner: Wie System · Aus · Nur mit der Leertaste | Accessibility › Keyboard and pointer | — | A11Y-G064, NAV-G014, PANE-027 |
| `accessibility.dragLabelSize` | Enum(followPointerSize, large) | followPointerSize | none | Drag label size: Follow pointer size · Large | Größe des Zieh-Etiketts: Wie die Zeigergröße · Groß | Accessibility › Keyboard and pointer | visibility: `files.drag.showDropDescription` | A11Y-G110, OPS-024 |
| `accessibility.reduceMotion` | Enum(followSystem, always) | followSystem | Windows Settings ▸ Accessibility ▸ Visual effects "Animation effects" | Reduce motion: Follow system · Always | Bewegung reduzieren: Wie System · Immer | Accessibility › Motion | — | A11Y-G100 |

### B.2.9 Integrations (`integrations.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `integrations.terminalApp` | String (bundle identifier) | `com.apple.Terminal` | the default terminal app (Windows Terminal) | Terminal app: | Terminal-App: | Integrations › Apps | File ▸ Open in Terminal; address bar `terminal`, `cmd`, `zsh` | DEV-128, NAV-047, NAV-077, CMD-028 |
| `integrations.editors` | Dictionary<UTType identifier, bundle identifier> | `public.plain-text` → TextEdit, `public.image` → Preview, `public.movie` → QuickTime Player | "Edit" verbs per file type | Edit with: (per type) | Bearbeiten mit: (pro Typ) | Integrations › Apps | context menu Edit with ▸ (`file.edit`) | CMD-207, DEV-150, DEV-205 |
| `integrations.diffTool` | String? (bundle identifier) | nil | none | Compare files with: | Dateien vergleichen mit: | Integrations › Apps | — | DEV-205 |
| `integrations.securityScannerApp` | String? (bundle identifier) | nil (no scan button: XProtect has no on-demand scan API, so nothing is scanned unless the user picks an app) | "Scan with Microsoft Defender…" (fixed to Defender) | Scan for malware with: None · ⟨chosen app⟩ · Choose App… | Auf Schadsoftware prüfen mit: Keine · ⟨gewählte App⟩ · App auswählen … | Integrations › Apps | Check Security sheet (`tools.checkSecurity`): [Scan with %@] opens the selection with the app | DEV-170 |
| `integrations.screenSharingApp` | Enum(systemDefault, screenSharing) | systemDefault | Remote Desktop Connection | Share Screen opens: The default app · Screen Sharing | „Bildschirm teilen“ öffnet: Die Standard-App · Bildschirmfreigabe | Integrations › Apps | — | DEVICES-G2 |
| `integrations.git.detectRepositories` | Bool | false | Windows Settings ▸ System ▸ Advanced "File Explorer + version control" (opt-in folder list) | Detect Git repositories automatically | Git-Repositorys automatisch erkennen | Integrations › Source control | — | DEV-123, DEV-127 |
| `integrations.git.repositories` | List<Bookmark> | [] `†` | "Add folders" list | Repositories: (+ / −) | Repositorys: (+ / −) | Integrations › Source control | — | DEV-123 |
| `integrations.git.showStatus` | Bool | true | Git status column of the version-control integration | Show Git status in file views | Git-Status in Dateiansichten anzeigen | Integrations › Source control | a folder shows the highest-priority status of its contents; clean folders show nothing (D-29) | DEV-124, DEV-125, DEV-126 |
| `integrations.ai.enabled` | Bool | true (the section is hidden when Apple Intelligence is unavailable) | AI actions shown by default (Settings ▸ Apps ▸ Actions, verify) | Show AI actions | KI-Aktionen anzeigen | Integrations › AI actions | context menu AI Actions ▸ | DEV-130, DEV-137, CMD-030, PANE-055 |
| `integrations.ai.disabledActions` | List<AIActionID> | [] | per-action toggles | Actions: (check list) | Aktionen: (Liste) | Integrations › AI actions | — | DEV-131, DEV-132, DEV-133, DEV-134, DEV-135, DEV-136 |
| `integrations.autoPlay.enabled` | Bool | false (D-133; Windows: on) | Windows Settings ▸ Bluetooth & devices ▸ AutoPlay "Use AutoPlay for all media and devices" (on) | Use AutoPlay for drives and memory cards | Automatische Wiedergabe für Laufwerke und Speicherkarten verwenden | Integrations › AutoPlay | drive context menu Open AutoPlay… | DEV-025 |
| `integrations.autoPlay.removableDrive` | Enum(ask, openFolder, takeNoAction) | ask | "Removable drive" (ask each time, verify) | Removable drive: Ask every time · Open folder to view files · Take no action | Wechseldatenträger: Jedes Mal nachfragen · Ordner öffnen, um Dateien anzuzeigen · Keine Aktion durchführen | Integrations › AutoPlay | — | DEV-025, DEV-027 |
| `integrations.autoPlay.memoryCard` | Enum(ask, importPhotos, openFolder, takeNoAction) | ask | "Memory card" | Memory card: Ask every time · Import photos and videos · Open folder to view files · Take no action | Speicherkarte: Jedes Mal nachfragen · Fotos und Videos importieren · Ordner öffnen, um Dateien anzuzeigen · Keine Aktion durchführen | Integrations › AutoPlay | — | DEV-025, DEV-031 |
| `integrations.finder.useFinderVisibilitySettings` | Bool | false | none | Use Finder's settings for invisible files and filename extensions | Finder-Einstellungen für unsichtbare Dateien und Suffixe verwenden | Integrations › Finder | while on, `view.showHiddenItems` and `view.showFileNameExtensions` mirror Finder read-only | VIEW-212 |
| `integrations.finder.addPinsToFinderSidebar` | Bool | false (experimental; runs a self-test when turned on) | none | Also add new pins to Finder's sidebar (experimental) | Neue angeheftete Ordner auch zur Finder-Seitenleiste hinzufügen (experimentell) | Integrations › Finder | — | MAC-G032 |

### B.2.10 Advanced (`advanced.*`)

| Key | Type | Default | Windows equivalent | English label | German label | Tab › Section | Also exposed | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| `advanced.defaultFileManager` | System (LaunchServices handler for `public.folder` + `NSFileViewer`; one toggle for both, §7) | off `†` — only ever changed by the user | none (Explorer is the shell) | Use MacExplorer as the default file manager [Make Default] · [Restore Finder] | MacExplorer als Standard-Dateimanager verwenden [Als Standard festlegen] · [Finder wiederherstellen] | Advanced › Default file manager | `app.makeDefaultFileBrowser`; onboarding | DEV-191, DEV-192, DEV-193, TAB-075, NAV-123, NAV-174 |
| `advanced.viewSettingsLimit` | Int (1,000–20,000 folders) | 10,000 (§4.8). ≠ Win (BagMRU 5,000) | registry `BagMRU Size` (5,000; up to 20,000) | Remember view settings for up to … folders | Ansichtseinstellungen für bis zu … Ordner merken | Advanced › Performance | — | VIEW-070 |
| `advanced.interpretDriveLetters` | Bool | false | native `C:\` paths | Accept Windows drive letters in the address bar (`C:\…`) | Windows-Laufwerkbuchstaben in der Adressleiste akzeptieren (`C:\…`) | Advanced › Compatibility | — | NAV-053 |
| `advanced.driveLetters` | Dictionary<String (letter), VolumeUUID> | {C: startup volume} `†` | drive letters | Drive letters: (table) | Laufwerkbuchstaben: (Tabelle) | Advanced › Compatibility (enabled with the row above) | — | NAV-053, DEV-050 |
| `advanced.checkForUpdates` | Bool | false (until the user allows it in the launch question) | none (Windows Update) | Check for updates automatically | Automatisch nach Updates suchen | Advanced › Updates | launch question; `app.checkForUpdates` checks once regardless | MAC-G070 |

---

## B.3 UI state (not in the Settings window)

UI state is remembered but never shown in the Settings window. Restore Defaults never touches it; Reset All Settings (B.5.8) does.

### B.3.1 Global UI state (`ui.*`, stored in `settings.v1` except `ui.commandBar.items`, which `CommandBarLayoutStore` persists, D-30)

| Key | Type | Default | Windows equivalent | Changed by | Scope | Feature IDs |
|---|---|---|---|---|---|---|
| `ui.updates.asked` | Bool | false | none | the launch question about automatic update checks (either answer) | global | MAC-G070 |
| `ui.updates.lastCheck` | Double (0–100,000,000,000 s since 1970) | 0 (never) | none | every automatic check | global: the next automatic check is due 24 hours later | MAC-G070 |
| `ui.updates.remindAfter` | Double (0–100,000,000,000 s since 1970) | 0 | none | Remind Me Later in the update offer (+24 hours) | global | MAC-G070 |
| `ui.updates.skippedVersion` | String? | nil | none | Skip This Version in the update offer | global: automatic checks don't offer that version again; Check for Updates… does | MAC-G070 |
| `ui.navigationPane.visible` | Bool | true | View ▸ Show ▸ Navigation pane (global) | View ▸ Navigation Pane ▸ Navigation Pane (`view.navigationPane`, ⌃⌘S); command bar View ▸ Show; sidebar toolbar button | global: every window updates at once (VIEW-076) | VIEW-080, PANE-001 |
| `ui.navigationPane.width` | Double (150–480 pt) | 220 | splitter width (remembered per user) | dragging the splitter | width for new windows = last width set by the user; open windows keep their own (B.3.2) | PANE-001 |
| `ui.navigationPane.expandedSections` | Dictionary<Section, Bool> | workspaces and servers false, all others true | none | disclosure triangles of the headings in the navigation pane | global: every tab and window (PANE-169) | PANE-169 |
| `ui.rightPane` | Enum(none, details, preview) | none | View ▸ Show ▸ Details pane / Preview pane (global, mutually exclusive) | View ▸ Details Pane (`view.detailsPane`, ⌥⌘I); View ▸ Preview Pane (`view.previewPane`, ⇧⌘P); command bar Details button | global, every window | VIEW-081, VIEW-082, PANE-069, PANE-081 |
| `ui.detailsPane.width` | Double (220–600 pt) | 300 | splitter (remembered) | dragging the splitter | new windows | PANE-069 |
| `ui.previewPane.width` | Double (220–900 pt) | 360 | splitter (remembered) | dragging the splitter | new windows | PANE-081 |
| `ui.commandBar.visible` | Bool | true | (always visible in Windows 11) | View ▸ Command Bar (`view.commandBar`, ⌥⌘T) | global | §5.2, OPS-122 |
| `ui.commandBar.items` | List<CommandID> | Windows 11 layout (New, Cut, Copy, Paste, Rename, Share, Delete, Sort, View, Filter, See more; Details at the trailing edge; Appendix A §6). Filter ▾ is part of the base bar in every location (D-14) | Windows 10 Quick Access Toolbar customization | View ▸ Customize Command Bar… (`view.customizeCommandBar`), which opens MacExplorer's own sheet (the chrome is custom, not an `NSToolbar`, D-17) | global; persisted by `CommandBarLayoutStore` (ExplorerStores, D-30), not in `settings.v1` | §5.2, OPS-122 |
| `ui.searchField.width` | Double (140–600 pt) | 240 | address/search splitter (remembered) | dragging the splitter | new windows | SRCH-001 |
| `ui.search.previousScope` | Enum(thisMac, currentFolder, currentFolderOnly, shared)? — a scope *kind*, never a path | nil (resolves to currentFolder; other fallbacks per SEARCH-G002) | none (Windows always searches the current folder; Finder keeps `FXLastSearchScope`) | explicit scope choices only: a scope-bar segment, Search Again In ▸ This Mac or the current folder, Edit ▸ Find ▸ Find in This Mac / Find in “…” (`search.findInThisMac`, `search.findInCurrentFolder`); never scopes forced by the location, restored scopes, refinements or Search Again In ▸ Custom… | global (all windows and tabs, survives relaunch); read only while `search.defaultScope` = previous | SEARCH-G002, SEARCH-G001 |
| `ui.home.expandedSections` | Dictionary<HomeSectionID, Bool> | all expanded | Home remembers collapsed sections (KB5124010, 2026) | section chevrons on Home | global | PANE-040 |
| `ui.gallery.thumbnailSize` | Double (80–400 pt) | 180 | Gallery View ▸ size | Gallery size slider, pinch | global | PANE-061 |
| `ui.gallery.sort` | Enum(dateTakenNewest, dateTakenOldest, dateModified, name) | dateTakenNewest | fixed order | Gallery Sort menu | global | PANE-062 |
| `ui.viewOptionsPanel.open` | Bool | false | none | View ▸ Show View Options (`view.viewOptions`, ⌘J) | global; reopened at launch | VIEWS-G240 |
| `ui.fileOperations.showMoreDetails` | Bool | false | "More details" / "Fewer details" (remembered) | disclosure in the File Operations window | global | OPS-042 |
| `ui.settingsWindow.selectedTab` | Enum(general, view, search, privacy, navigation, files, keyboard, accessibility, integrations, advanced) | general | Folder Options opens on General | selecting a Settings tab | global | VIEW-097 |
| `ui.createArchive.lastOptions` | struct (format, compression level, encryption method; **never** the password) | ZIP, level 6 | Create Archive wizard | Create Archive sheet | global | DEV-088, DEV-086 |
| `ui.extractArchive.showWhenComplete` | Bool | true | Extract Compressed (Zipped) Folders "Show extracted files when complete" (on, remembered) | the check box of the Extract All sheet (`archive.extractAll`); on = the destination opens in a new tab when the job finishes | global | DEV-083 |
| `ui.batchRename.lastRules` | List<RenameRule> | [] | PowerRename remembers its last rules | Batch Rename sheet | global | OPS-094, OPS-091 |
| `ui.onboarding.completedSteps` | List<String> | [] | none | onboarding | global | DEV-199, MAC-G030, SEARCH-G006 |
| `ui.dismissedTips` | List<String> | [] | none | "Don't show again" on one-time tips | global | DEVICES-G6, MAC-G032 |
| `ui.comparison.ignoresWhitespace` | Bool | false | none | Tools ▸ Compare ▸ Comparison Options ▸ Ignore White Space (`compare.ignoreWhitespace`); Options ▾ of the command bar in a comparison | global: open text comparisons align again at once | CMP-007 |
| `ui.comparison.ignoresCase` | Bool | false | none | Tools ▸ Compare ▸ Comparison Options ▸ Ignore Case (`compare.ignoreCase`) | global, as above | CMP-007 |
| `ui.comparison.ignoresLineEndings` | Bool | true | none | Tools ▸ Compare ▸ Comparison Options ▸ Ignore Line Endings (`compare.ignoreLineEndings`) | global, as above | CMP-007 |
| `ui.comparison.includesHiddenItems` | Bool | true | none | Tools ▸ Compare ▸ Comparison Options ▸ Compare Hidden Items (`compare.includeHiddenItems`) | global: the shown folder comparison runs again | CMP-002 |

### B.3.2 Per window (`session.json`, `WindowState`)

Saved debounced on change and on quit (§4.8), restored per `general.reopenWindows`.

| Field | Content | Feature IDs |
|---|---|---|
| `placements` | One `PlacementRecord` per display configuration signature: display UUID and name, top-left offset in the display's `visibleFrame`, size, visible-frame size at save, backing scale, zoomed, full screen, minimized, frame before zoom and before full screen. Validated on decode (finite, 0 < size < 100,000 pt). | TABS-G1, TABS-G3, TABS-G7, TAB-053, TAB-070 |
| `tabs`, `selectedTabID` | Tab order and the active tab | TAB-016, TAB-070 |
| `navigationPaneWidth`, `rightPaneWidth`, `searchFieldWidth` | The window's current widths (visibility is global, B.3.1) | PANE-001, PANE-069, SRCH-001 |
| `zOrder` | Restore order | TAB-070 |
| `displacedFrom` | Display UUID the window was moved away from, for "Move windows back" | TABS-G4, TABS-G5 |
| `workspaceID` | The workspace the window shows, so it stays marked after a relaunch | TAB-085 |

`session.json` also holds `newWindowPlacement[signature][displayUUID]` (the size and position for new windows per display, TABS-G3; TABS-G3's separate `Placement.json` is folded into `session.json`, §4.8) and `closedItems` (the reopen-closed-tab stack, at most 25 entries, TAB-080; cleared by Clear MacExplorer History). The prewarmed spare window is never saved (VIEWS-G221).

### B.3.3 Per tab (`session.json`, `TabState`)

| Field | Content | Feature IDs |
|---|---|---|
| `location` | Bookmark + POSIX path, or a virtual location ID (Home, This Mac, Network, Trash, Gallery, search, tag, archive path) | NAV-001, TAB-070 |
| `history` | Back/Forward entries with, per entry: location, selection IDs, focused item, scroll anchor, expanded folders, column filters, search spec. Only the current entry when `general.restoreTabHistory` is off. | NAV-080, NAV-081, NAV-083, VIEWS-G237, SRCH-007 |
| `selection`, `focusedItem`, `scrollAnchor` | Current values (item ID + offset) | VIEW-193 |
| `columnFilters` | Active header filters — per navigation entry, **not** per folder (Windows clears them; Back/Forward restores them) | VIEW-065 |
| `search` | Query, scope, options of a search tab | SRCH-007 |
| `navigationPaneExpansion`, `navigationPaneScroll` | Tree expansion per tab; new tabs inherit the current tab's expansion | PANE-001 |
| `galleryCollectionFilter` | Selected Collection filter in Gallery | PANE-058 |
| `cachedTitle`, `cachedIcon` | For instant restore without I/O | TABS-G14 |
| `split` | The second folder of the tab: its own tab state, the side it is on, which side is active and the share of the leading side | TAB-083 |

View settings are never stored per tab: they come from the per-folder store (B.4, TAB-023).

### B.3.4 Other persisted data (stores, not settings)

These are user data in their own versioned files (§4.8); the Settings window may edit them but they are not `AppSettings` keys, and neither Restore Defaults nor Reset All Settings clears them unless their check box in the Reset All sheet is ticked.

| Data | Store / file | Edited from | Feature IDs |
|---|---|---|---|
| Quick access pins (default: home folder, Desktop, Downloads, Documents, Pictures, Music, Movies) | `QuickAccessStore` | Pin/Unpin, drag in the navigation pane, Finder sidebar import | PANE-006, PANE-043, MAC-G030 |
| Favorites, recent files, frequent folders, hidden recents/frequents | `FavoritesStore`, `RecentItemsStore` | Home context menus, Clear MacExplorer History | PANE-042, PANE-045, PANE-047 |
| Libraries (locations, save location, optimize for, show in navigation pane) | `LibraryStore` | Library Properties | DEV-107, DEV-108, PANE-011 |
| Search history, saved searches | `SearchHistoryStore`, `SavedSearchStore` | search field, Save Search | SRCH-084, SRCH-089 |
| Mapped network drives (with "Reconnect at sign-in"), network locations, recent servers | `NetworkLocationStore` | Connect to Server / Map Network Drive | DEV-044, DEV-045, DEV-049 |
| Entries used in Find Command or Folder… (at most 100, with the dates of their last 10 uses; only while `privacy.saveSearchHistory` is on) | `CommandUsageStore` (`command-usage.json`) | Find Command or Folder…; cleared by Clear MacExplorer History (B.1.4) | PAL-006 |
| Typed address history (25 entries) | `AddressHistoryStore` | address bar | NAV-062 |
| Recent Move To / Copy To / Extract To destinations (last 10, most recent first, bookmark + display name) | `RecentDestinationsStore` (`recent-destinations.json`) | Move To ▸, Copy To ▸, Extract To ▸ and their folder pickers (`edit.moveTo`, `edit.copyTo`, `archive.extractToMenu`); cleared by Clear MacExplorer History (B.1.4) | OPS-019, OPS-017, OPS-018 |
| Tag registry (names, colours, show in sidebar, favorite slots) | `TagRegistryStore` (D-30); tag changes on items are written by `PropertyWriter` jobs (D-26) | Navigation › Tags, Tags… | MAC-G022, MAC-G023 |
| Custom actions (Quick Actions) | `CustomActionsStore` (D-30) | Integrations › Quick Actions | CMD-195 |
| New item templates, Send To targets | `Templates/`, `SendTo/` folders | Customize Templates…, Customize Send To… | OPS-098, DEV-120, CMD-209 |
| Trash ledger (original locations) | `trash-ledger.json` | — | DEV-095, DEV-098 |
| Per-folder view settings | `view-settings.json` (B.4.6) | views, View Options panel, Properties ▸ Customize | VIEW-070 |

---

## B.4 Per-folder view settings and folder types

### B.4.1 `ViewSettings` fields

`ViewSettings` (ExplorerCore, `Codable`, `Sendable`, `Equatable`) is the per-folder record. **Preset** fields are the ones copied by Apply to Folders, Use as Defaults and Apply to Sub-folders and restored by Reset Folders (VIEWS-G253); the others belong to the folder only.

| Field | Type | Default (from the folder type, B.4.2) | Preset | Notes | Feature IDs |
|---|---|---|---|---|---|
| `folderType` | `FolderType` | detected (B.4.4) | — | The template itself | VIEW-071, VIEW-073, PANE-138 |
| `folderTypeSource` | Enum(known, detected, undetermined, user, subtreeRule, library, fixed) | — | no | `user` is never overwritten by detection; `undetermined` (no files seen yet) is re-detected on the next visit | VIEW-072 |
| `layout` | `ViewLayout`(extraLargeIcons, largeIcons, mediumIcons, smallIcons, list, details, tiles, content) | template | yes | The eight Windows layouts only; there is no Columns (Miller) layout case in 1.0 (D-15, VIEW-211) | VIEW-001, VIEW-002…VIEW-009 |
| `iconSize` | Double (16–256 pt) | 256 / 96 / 48 / 16 for the four icon layouts | yes | Continuous zoom (⌘-scroll, pinch, ⌘+ / ⌘−; Appendix A §7 row 19) walks the VIEW-011 step table. The View menu checks the icon layout whose band contains the size: Small icons < 32 (drawn at 16), Medium 32–72, Large 80–176, Extra large 192–256; choosing a menu item sets the preset size. Past the ends the zoom steps into List → Details → Tiles → Content. | VIEW-011 |
| `sort` | List<SortDescriptor(key, ascending)> (1–3) | template | yes | First header click uses the property's default direction (Appendix C `S·G·F`); tie-break: natural Name ascending; folders placement per `view.keepFoldersOnTop` | VIEW-040, VIEW-042, VIEW-044, VIEW-046 |
| `groupBy` | PropertyKey? | template | yes | nil = (None) | VIEW-050, VIEW-058 |
| `groupAscending` | Bool | property default (dates and sizes descending) | yes | Group order, independent of the item sort | VIEW-050, VIEW-054 |
| `columns` | List<ColumnState(key, width)> | template (widths: Appendix C `W·Al`) | yes | Name is always first and cannot be removed; widths 20–2,000 pt | VIEW-020…VIEW-026 |
| `collapsedGroups` | Set<String> | [] | no | | VIEW-052 |
| `showIconPreview` | Bool | true | yes | Vetoed globally by `view.alwaysShowIcons` and the network policy | VIEWS-G243, VIEW-100 |
| `showItemInfo` | Bool | false | yes | Icon layouts only | VIEWS-G242 |
| `labelPosition` | Enum(bottom, right) | bottom | yes | Medium, Large, Extra large icons | VIEWS-G244 |
| `gridSpacing` | Double (0.5–2.0) | 1.0 | yes | Multiplied with the global compact/normal base (`view.compactView`) | VIEWS-G245 |
| `background` | Enum(default, color(RGBA), picture(Bookmark)) | default | yes | Icon layouts only; nothing is written into the folder | VIEWS-G246 |
| `detailsIconSize` | Int (16 or 32) | 16 | yes | | VIEWS-G251 |
| `calculateFolderSizes` | Bool? | nil = `view.calculateFolderSizes` | yes | Asks first on network volumes | VIEWS-G252, VIEW-029 |
| `pinned` | Bool | false | no | "Always open in this view": exempt from LRU eviction and from every preset copy and reset | VIEWS-G248 |
| `expandedFolders` | List<ExpandedEntry(fileID, relativePath)> (≤ 200) | [] | no | Only with `view.details.rememberExpandedFolders`; restored lazily, level 1 only on network volumes | VIEWS-G237 |
| `folderPicture` | Bookmark? | nil | no | Properties ▸ Customize ▸ Folder pictures | VIEW-156, PANE-139 |
| `lastUsed` | Date | — | no | LRU | VIEW-070 |

Not per folder (global, B.2): compact view, check boxes, extensions, hidden items, status bar, text size, date format, pane visibility and widths (VIEW-076). Not persisted at all per folder: column filters (per navigation entry), selection and scroll position (per tab).

### B.4.2 Folder types and their templates

This table must stay identical to Appendix C §C.2.1 and §C.2.2 (reconciled when this appendix was written). Ownership: Appendix C owns the column sets and widths, this appendix owns the `FolderType` cases, which ones the user can choose, and the view mechanics; if they ever differ, Appendix C wins for columns and this table for everything else. Column titles below map to Appendix C keys: Date = `date` (System.ItemDate), Tags = Finder tags `tags`, # = `track`, Contributing artists = `artist`, Length = `duration`.

| Folder type | `FolderType` raw value | Selectable in Properties ▸ Customize | Layout | Details columns, in order | Sort | Group by | Windows source | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| General items / Allgemeine Objekte | `generalItems` | yes | Details | Name, Date modified, Type, Size | Name ↑ | (None) | Generic | VIEW-020, VIEW-071 |
| Documents / Dokumente | `documents` | yes | Details | Name, Date modified, Type, Size | Name ↑ | (None) | Documents | VIEW-020, VIEW-071 |
| Pictures / Bilder | `pictures` | yes | Large icons (96 pt) | Name, Date, Tags, Size, Rating (Appendix C open issue 14: another source lists Name, Date, Type, Size, Tags) | Name ↑ | (None) | Pictures | VIEW-020, VIEW-003 |
| Music / Musik | `music` | yes | Details | Name, #, Title, Contributing artists, Album | Name ↑ | (None) | Music | VIEW-020 |
| Videos / Videos | `videos` | yes | Large icons (96 pt) | Name, Date, Type, Size, Length | Name ↑ | (None) | Videos | VIEW-020 |
| Downloads | `downloads` | no (fixed for `~/Downloads`) | Details | Name, Date modified, Type, Size | Date modified ↓ | Date modified ↓ | Downloads (1903+) | VIEW-058 |
| Search results | `searchResults` | no | Details | Name, Date modified, Type, Size, Folder | relevance (`searchRank` ↓), then Date modified ↓; no header indicator until a header is clicked | (None) | SearchResults | SRCH-023, SRCH-025 |
| Tag views | `tagResults` | no | Details | Name, Date modified, Type, Size, Folder, Tags | Date modified ↓ | (None) | (search results) | SEARCH-G008 |
| Trash | `trash` | no | Details | Name, Original location, Date deleted, Size, Item type, Date modified | Name ↑ (verify) | (None) | RecycleBin | VIEW-020, VIEW-077, DEV-098 |
| This Mac | `thisMac` | no | Tiles | Name, Type, Total size, Free space | Folders in the fixed order Desktop, Documents, Downloads, Music, Pictures, Movies; volumes Name ↑ with the startup volume first | `thisMacGroup`: Folders · Devices and drives · Network locations (§5.5) | MyComputer | VIEW-017, VIEW-077, DEV-001, DEV-004 |
| Network | `network` | no | Large icons | Name, Category, Workgroup, Network location | Name ↑ | `networkCategory` ↑ (fixed order; §5.5 "grouped by service") | NetworkExplorer | VIEW-020, VIEW-077, DEV-041 |
| Network host (share list) | `networkHost` | no | Large icons | Name, Type, Comments | Name ↑ | (None) | (server shares) | DEV-043 |
| Compressed folder | `archive` | no | Details | Name, Type, Compressed size, Password protected, Size, Ratio, Date modified | Name ↑ | (None) | CompressedFolder | DEV-078 |
| Libraries (root) | `libraries` | no | Large icons | Name, Type | Name ↑ | (None) | Libraries | DEV-107 |

Modifiers and special cases:

- **Cloud folders** (iCloud Drive, File Provider domains): the detected template plus the **Status** column (`cloudStatus`) inserted after Name, like Windows' StorageProvider* folder types (Name, Status, Date modified, Type, Size for General items) (VIEW-161, DEV-062). This is an overlay, not a separate `FolderType`.
- **A library:** the library's *Optimize for* type, grouped by `libraryLocation` ("Arrange by: Folder", Appendix C §C.2.2); the view record is keyed by the library ID, not by a folder; Apply to Folders is disabled for libraries (VIEW-074, DEV-110).
- **Home and Gallery** are fixed pages without `ViewSettings` (their state is in B.3.1) (PANE-040, PANE-054, PANE-057).
- **Package contents** opened as a folder and **volume roots** use General items (NAV-006).
- Defaults of the non-Details layouts (icons, Tiles, Content) use the same sort and grouping; Tiles and Content lines come from Appendix C.

### B.4.3 Resolution order of a folder's effective view

1. The pinned per-folder entry (`pinned == true`).
2. The per-folder entry (only when `view.rememberFolderViews` is on).
3. The nearest subtree rule (Properties ▸ Customize "Also apply this template to all subfolders", View Options "Apply to Sub-folders").
4. The user template default for the folder type (Apply to Folders, Use as Defaults).
5. The built-in template (B.4.2).
6. Global vetoes on top: `view.alwaysShowIcons`, the network and slow-volume policy (`view.network.*`, VIEWS-G273), `view.calculateFolderSizes` when the folder has no value.

(VIEWS-G253.) The resolver is a pure ExplorerCore function; the store supplies the inputs.

### B.4.4 Folder type detection

Applied when a folder without a stored entry (or with `folderTypeSource == undetermined`) is opened:

1. A user choice (Properties ▸ Customize "Optimize this folder for", source `user`) always wins.
2. A subtree rule of an ancestor applies next (source `subtreeRule`).
3. **Known folders** (source `known`): `~/Documents` → `documents`; `~/Pictures` → `pictures`; `~/Music` → `music`; `~/Movies` → `videos`; `~/Downloads` → `downloads`; `~/Desktop`, the home folder and volume roots → `generalItems`. Resolved with `FileManager.urls(for:in:)`, so moved or iCloud-synced folders still match. Subfolders of known folders are detected by content (verify whether Windows propagates the known-folder type).
4. **Content sniffing** (only with `view.autoDetectFolderType`, only on `localFast` and `localRotational` volumes; network, slow and cloud-only folders get General items, VIEWS-G270, VIEWS-G273): take the first 200 non-hidden direct children from the enumeration batch (T0/T1 data only: UTType from the extension, no content reads, no extra I/O). Ignore folders and packages. Classify each file by UTType conformance: `public.image` → Pictures; `public.audio` → Music; `public.movie` (excluding audio-only) → Videos; `public.text`, `com.adobe.pdf`, `public.presentation`, `public.spreadsheet`, `public.composite-content`, `public.rtf`, `org.openxmlformats.*`, `com.microsoft.*` documents, `com.apple.iwork.*` → Documents. If one class holds **more than 50 %** of the counted files, that type is chosen; otherwise General items ("unless the majority of files in that folder are of the specific file type", VIEW-072). With zero files the folder shows General items and the entry is stored as `undetermined`.
5. The detected type is stored (source `detected`) and not re-evaluated on later visits, like Windows. Changing the type in Properties ▸ Customize resets the folder's preset fields to the new type's template (unless pinned).

Detection never delays the first paint: the folder opens with the known-folder or General template, and a different detected template is applied in the same run-loop turn as the first batch, before rows are drawn (VIEWS-G222).

### B.4.5 Apply to Folders, Reset Folders and related actions

**Target.** The Settings window's Folder views section acts on the **frontmost browser window's active tab** (captured when Settings opens and whenever the key browser window or its active tab changes). A line under the buttons names it: "Current folder: Documents (Documents)" / „Aktueller Ordner: Dokumente (Dokumente)“. Both buttons are disabled when there is no browser window, and for Home, Gallery and libraries (VIEW-074).

**Apply to Folders** / **Für Ordner übernehmen** (VIEW-074; also View ▸ Folder View ▸ Apply to All Folders of This Type, `view.applyToFolders`):
- Alert (not destructive): "Do you want all folders of this type to match this folder's view settings?" / „Sollen alle Ordner dieses Typs die Ansichtseinstellungen dieses Ordners übernehmen?“ Informative text when pinned folders exist: "Folders set to “Always open in this view” keep their settings." / „Ordner mit „Immer in dieser Ansicht öffnen“ behalten ihre Einstellungen.“ Buttons [Apply] [Cancel] (Windows: Yes / No; HIG verbs, OPS-G037).
- Effect: the current folder's effective preset fields become the user template default for its type; the preset fields of every non-pinned entry of that type are cleared (the entries keep type, source, pin, expansion and folder picture); open tabs showing folders of that type re-resolve their view.
- Undo: one level through Edit ▸ Undo (a snapshot of the affected records, VIEWS-G249).

**Reset Folders** / **Ordner zurücksetzen** (VIEW-075; the View Options panel's Restore to Defaults):
- Destructive-style alert, Cancel is the default: "Do you want to reset all folders of this type to their default view settings?" / „Sollen alle Ordner dieses Typs auf ihre Standard-Ansichtseinstellungen zurückgesetzt werden?“ Buttons [Reset Folders] [Cancel].
- Effect: removes the user template default of the type and clears the preset fields of every non-pinned entry of that type. Undoable once.

**Reset This Folder** (View ▸ Folder View ▸, `view.resetFolder`): clears the preset fields of the current folder's entry only, so it follows its type again; the pin is removed too. Undoable once.

**Reset All Folders…** (`view.resetAllFolders`; View ▸ Folder View ▸ and Advanced › Maintenance): clears the whole store — entries, template defaults, subtree rules — after a destructive alert with the check box "Also reset folders set to “Always open in this view”" (off by default). Not undoable (VIEW-075).

**View Options panel (⌘J)** buttons (VIEWS-G249): *Use as Defaults* = Apply to Folders for the folder's type (the button names the type: "Use as Defaults for Documents Folders"; holding ⌥ turns it into "Use as Defaults for All Folders", which applies to every type); *Restore to Defaults* = Reset Folders for the type; *Apply to Sub-folders* copies the preset to all remembered descendants and stores a subtree rule (alert "Apply these view settings to all folders inside “X”?" / „Diese Ansichtseinstellungen auf alle Ordner in „X“ anwenden?“). *Always open in this view* sets `pinned` (also View ▸ Folder View ▸ Always Open in This View, `view.alwaysOpenInThisView`; View ▸ Folder View ▸ Apply to Subfolders is `view.applyToSubfolders`).

**Properties ▸ Customize** (VIEW-073, PANE-138; also View ▸ Folder View ▸ Optimize Folder For ▸, `view.optimizeFolderFor`, applied at once): "Optimize this folder for:" General items · Documents · Pictures · Music · Videos (DE: Allgemeine Objekte · Dokumente · Bilder · Musik · Videos; D-12) and "Also apply this template to all subfolders" (DE „Vorlage auch für alle Unterordner übernehmen“), applied on OK/Apply (Properties keeps Windows' OK/Cancel/Apply semantics). The subfolder option stores a subtree rule instead of rewriting thousands of records.

### B.4.6 `ViewSettingsStore` storage

- File `~/Library/Application Support/MacExplorer/view-settings.json` (§4.8), atomic writes, debounced 1 s, flushed on quit and on critical memory pressure (VIEWS-G284). Opened lazily off the main actor; until it is loaded, folders use the templates (VIEWS-G222).
- Shape: `{ "version": 1, "entries": [ { "key": { "volume": "<volume UUID>", "fileID": <resource id>, "path": "<POSIX path>" }, "settings": {…}, "lastUsed": "<ISO 8601>" } ], "templateDefaults": { "<FolderType>": {preset fields} }, "subtreeRules": [ { "key": {…}, "folderType": "<FolderType>?", "preset": {…}? } ], "libraries": { "<LibraryID>": {…} } }`.
- Key: volume UUID + file resource identifier, so renames and moves keep the settings (an improvement on Windows, VIEW-070); volumes without stable IDs (some SMB and FAT volumes) use the path. Nothing is ever written into user folders (no `.DS_Store`, no xattrs).
- Only fields that differ from the resolved template are stored per entry.
- LRU bound `advanced.viewSettingsLimit` (default 10,000); pinned entries are exempt; eviction drops the least recently used entry.
- With `view.rememberFolderViews` off, no entries are written or read (templates, subtree rules and template defaults still apply).

---

## B.5 Storage, versioning, migration and Restore Defaults

### B.5.1 Storage format

- `AppSettings` (and the `ui.*` state) is stored in `UserDefaults.standard` under the key `settings.v1` (§4.8) as one JSON document: `{ "schemaVersion": <Int>, "values": { "<dotted key>": <JSON value>, … } }`.
- `values` is a **flat map** keyed by the catalog keys. Only values that the user (or onboarding, a migration or an import) has **explicitly set** are stored; an absent key resolves to the current built-in default. Consequently, a default changed in a later version reaches every user who never touched that setting, and Restore Defaults simply removes keys.
- Keyboard binding rows are stored in `KeyBindings.json` (Appendix A §1.1) by `KeyBindingsStore`, which carries its own `version`; `keyboard.avoidVoiceOverKeys` and `keyboard.alwaysAskOnDrop` are not bindings and live in `values` like every other key (B.2.7). `ui.commandBar.items` is stored by `CommandBarLayoutStore`; the tag registry and custom actions have their own stores (`TagRegistryStore`, `CustomActionsStore`, B.3.4). All four are ExplorerStores types (D-30) with their own versioned JSON files in `~/Library/Application Support/MacExplorer` (§4.8).
- `System` rows are never stored.
- `SettingsStore` takes its `UserDefaults` suite and base directory as parameters (tests use a private suite and a temporary folder, §9). Writes are coalesced (0.3 s) and flushed on quit.
- `AppModel` exposes `AppSettings` as an `@Observable` value; views and services observe individual keys, so a change is live in every window without a relaunch. Side effects that follow a change (re-register the global shortcut, create or destroy the spare window, re-register the login item) are performed by `ExplorerCommands`/the app target, not by the store.

### B.5.2 Catalog in code

Each row of B.2 becomes one `SettingDescriptor` in ExplorerCore: key, type, default (or a preset-dependent default provider), validator (range, enum cases), owning tab, `resetByRestoreDefaults` (false for `†` rows), `isSystemBacked`, and the feature IDs. `AppSettings` properties are generated from, or checked against, this table. The Settings window builds its forms from the descriptors, so the table, the store and the UI cannot drift.

### B.5.3 Versioning and migrations

- `schemaVersion` starts at 1. It increases only when a migration is needed: a key is renamed, split, merged or removed, a type changes, or the meaning of a stored value changes. Adding a key needs no migration (absent = default).
- Migrations are ordered, idempotent, pure functions over the flat JSON map: `[Int: (inout [String: JSONValue]) -> Void]`, applied from the stored version up to the current one at launch, before any UI or service reads a setting. Each migration has a fixture test (input map → expected map).
- Enum raw values and keys are storage identifiers: renaming either in code requires a migration.
- Before migrating, the raw document is copied to `~/Library/Application Support/MacExplorer/Backups/settings-v<n>-<yyyyMMdd-HHmmss>.json`; the last 3 backups are kept (MAC-G073).
- `KeyBindings.json`, `view-settings.json` and the files of `CommandBarLayoutStore`, `TagRegistryStore` and `CustomActionsStore` follow the same rules with their own `version` fields; `session.json` falls back to "no restore" when its version is unknown.

### B.5.4 Validation, corruption and downgrade

- **Invalid value** (wrong type, out of range, unknown enum case): that key falls back to its default for the session and is logged (`Logger` category `stores`); the stored value is left untouched until the user changes the setting.
- **Unknown key** (written by a newer version): preserved verbatim; every write re-emits it.
- **Newer `schemaVersion`** (downgrade): known keys are read best-effort, unknown keys are preserved, and `schemaVersion` is never lowered. The Settings window shows a one-line notice "Some settings were saved by a newer version of MacExplorer and are kept unchanged." / „Einige Einstellungen wurden von einer neueren Version von MacExplorer gespeichert und bleiben unverändert.“ No modal alert (deviates from MAC-G073's alert: nothing is lost and nothing blocks launch).
- **Unreadable document** (not JSON): it is moved to `Backups/settings-corrupt-<date>.json`, the app starts with defaults, and a one-time notice explains it (MAC-G073).

### B.5.5 Managed settings and launch arguments

- **Configuration profiles:** for every catalog key, `UserDefaults.standard.objectIsForced(forKey: "<dotted key>")` means an administrator forces it; the forced value (flat, not inside `settings.v1`) overrides the stored value, and the control is disabled with the managed footnote. Documented keys for admins include `view.naturalSort` (VIEW-047), `privacy.saveSearchHistory` (SRCH-087) and `search.defaultScope` (SEARCH-G006); every other key works the same way.
- **Argument domain:** `-<dotted key> <value>` launch arguments override a key for that launch only and are never persisted (used by tests, `make snapshots` and support). `-AppleLanguages (de)` selects the UI language as usual.

### B.5.6 Restore Defaults per tab

Behaviour for every tab: the button is disabled when every resettable key of the tab already has its default; otherwise an alert asks "Restore the default settings on the “View” tab?" / „Standardwerte auf dem Tab „Ansicht“ wiederherstellen?“ with the informative text "N settings will change." / „N Einstellungen werden geändert.“ and the buttons [Restore Defaults] [Cancel]. It removes the tab's resettable keys from `values` (B.5.1), applies at once, is undoable once through Edit ▸ Undo, never touches managed, `System` or `†` rows, and posts a VoiceOver announcement. ≠ Win (no confirmation, D-10): changes apply immediately without a Cancel button, so the confirmation replaces Windows' Cancel.

| Tab | Windows "Restore Defaults" | MacExplorer resets | Not reset |
|---|---|---|---|
| General | FO ▸ General: Open File Explorer to, Browse folders, Click items as follows, Privacy check boxes (history is kept) | every `general.*` key, including the global shortcuts | `general.openAtLogin` (System) |
| View | FO ▸ View: the Advanced settings list, including the Navigation pane group; not the folder views | every `view.*` key, including `view.textSizePerLayout` | per-folder view settings and template defaults (use Reset Folders / Reset All Folders); the Navigation pane group (Navigation tab) |
| Search | FO ▸ Search | every `search.*` key | `search.nameIndex.locations`; search history and saved searches |
| Privacy | part of FO ▸ General (check boxes only) | every `privacy.*` key | all history (use Clear MacExplorer History) |
| Navigation | part of FO ▸ View (Navigation pane group) | every `navigation.*` key | `navigation.gallery.collection`; pins, tags, libraries (stores) |
| Files | none (Recycle Bin Properties has none) | every `files.*` key, including `files.trash.removeImmediately` | templates and Send To folders |
| Keyboard | none | `KeyBindings.json` (`KeyBindingsStore`) back to the Windows preset with no overrides (= [Reset to Preset] plus the preset switch), and the `settings.v1` keys `keyboard.avoidVoiceOverKeys` and `keyboard.alwaysAskOnDrop` | App Shortcuts set in System Settings (read-only) |
| Accessibility | none | every `accessibility.*` key | — |
| Integrations | none | every `integrations.*` key | `integrations.git.repositories`; custom actions (`CustomActionsStore`) |
| Advanced | none | `advanced.viewSettingsLimit`, `advanced.interpretDriveLetters` | `advanced.defaultFileManager` (System), `advanced.driveLetters` |

### B.5.7 First launch, seeding and onboarding

- With no `settings.v1`, every key resolves to its default; nothing is written until something is set.
- **Seeding from Finder** (once, never written back to Finder): `files.iCloud.warnBeforeRemoving` from `com.apple.finder` `FXEnableRemoveFromICloudDriveWarning` (MAC-G040). Finder's search scope is **not** applied automatically; onboarding and [Use Finder's Setting] offer it (SEARCH-G006). `integrations.finder.useFinderVisibilitySettings` stays off (VIEW-212).
- **Onboarding** writes explicit values for what the user chooses: search scope (SEARCH-G006), file name extensions (CMD-129, shown by default, D-08), the global shortcut (default ⌥⌘E, D-05, MENUS-G18), Open at login (default off, D-09) and the default file manager (System rows, only on the user's click), Finder sidebar import (stores), Full Disk Access guidance (no setting). Completed steps go to `ui.onboarding.completedSteps`.

### B.5.8 Reset All Settings, export and import

- **Reset All Settings…** (Advanced › Maintenance, also `--reset-settings` at launch and ⌥ held at launch, MAC-G074): a sheet with check boxes — [x] Settings and keyboard shortcuts (`settings.v1` incl. `ui.*`, `KeyBindings.json`, the `CommandBarLayoutStore` layout) · [x] Folder view settings (`view-settings.json`) · [ ] Quick access pins and favorites · [ ] Tag registry (`TagRegistryStore`) · [ ] Custom actions (`CustomActionsStore`) · [ ] Also restore Finder as the default file manager. It writes a backup first (B.5.3), removes the selected data and relaunches the app.
- **Export Settings…** writes a `.mexsettings` JSON file (`schemaVersion`, `appVersion`, `exportedAt`, sections: settings, key bindings, pins, tags, custom actions, network favorites as URLs only, saved searches) with section check boxes. Bookmarks are exported as path + bookmark data and resolved by bookmark first, then by path. Excluded: `System` rows, `ui.*` (including the command bar layout), caches, window placement and any password. **Import Settings…** shows a preview (sections and counts) with Merge / Replace; imported documents run through the migrations; imported custom actions stay disabled until each command is reviewed (MAC-G075).

### B.5.9 Tests (ExplorerCore and ExplorerStores, §9)

- Catalog integrity: unique keys; the key prefix equals the owning tab; every default passes its validator; every key has English and German label strings (and every enum case a value string) marked translated; every key used in code exists in the catalog and vice versa.
- Coding round-trip; "only explicit values are stored"; a changed default reaches users who never set the key.
- One fixture per migration; invalid values; unknown keys preserved across a downgrade and upgrade; corrupt document recovery.
- Managed override and argument-domain override; managed rows disabled in the UI.
- Restore Defaults per tab resets exactly the keys listed in B.5.6 (table-driven) and is undoable.
- Folder type detection table (known folders, 50 % threshold, zero files, network volumes, user choice precedence); the B.4.3 resolution order; Apply to Folders / Reset Folders effects on pinned and non-pinned entries; LRU eviction with pinned entries; rename/move keeps the entry.

---

## B.6 Considered and not adopted as settings

| Proposal | Source | Decision |
|---|---|---|
| "Always show menus" | VIEW-101 | Not applicable: the macOS menu bar is always shown. |
| "Launch folder windows in a separate process" | VIEW-111, TAB-057 | Not applicable: one process; risky work runs out of process. |
| "Show sync provider notifications" | VIEW-118 | Not applicable (advertising banners). Provider errors are always shown inline. |
| "Use Sharing Wizard (Recommended)" | VIEW-120 | Not applicable; sharing is configured in System Settings. |
| Drag modifier scheme "macOS / Windows" | OPS-023 | Not a setting: §5.8 fixes the macOS modifiers plus the right-drag menu; `keyboard.alwaysAskOnDrop` covers modifier-free drops. |
| Terminology mode "Windows / Mac wording" ("Call it Trash") | PANE-168, OPS-G036, CMD-008 | Not a setting: the plan's terminology rule (D-12) fixes one vocabulary per language (English "Trash", "Properties"; German „Papierkorb“, „Eigenschaften“, „Teilen“, „Objekt“, „Alias“ …). |
| Separate "Windows keyboard compatibility" alias switch | NAV-090 | Covered by the keyboard preset and per-command overrides (Appendix A §1.2). |
| "Use Finder-style view shortcuts" | VIEW-010 | Part of the Finder-compatible preset. |
| ⌘D = Delete, ⌘E = focus search toggles | CMD-309, CMD-310 | Per-command overrides in the shortcut editor, not separate settings. |
| "Queue operations that use the same disk" | OPS-047 | Covered by `files.parallelJobsPerVolume` (§4.4). |
| Own on-disk thumbnail cache size | VIEW-157 | §4.8: memory cache only (Quick Look keeps its own disk cache); Advanced shows [Clear Thumbnail Cache] and the current use. |
| "Start without a window at login" | DEV-196 | Fixed behaviour: a login launch opens only restored windows (Windows parity). |
| Tabs showing an ejected volume: go to This Mac or close | DEV-007 | Fixed by NAV-153: go to This Mac. |
| Collapse drag-expanded tree nodes after a drop | PANE-027 | Fixed behaviour (collapse, Mac default). |
| Status bar view buttons on/off | VIEW-013, PANE-103 | Always shown (Windows parity). |
| Windows 7 search options (partial matches, include subfolders, natural language) | SRCH-039 | Mapped to `search.nameMatching`, the default scope and `search.naturalLanguage`. |
| "Show filters as tokens" | SRCH-008 | Not in v1 (P2); `search.colorFilters` covers the recognition feedback. |
| "Thorough search" (`search.thoroughSearch`: run the crawler after Spotlight in indexed scopes too, to catch hidden, excluded or not yet imported files) | SRCH-099 | Not in 1.0, no key: it would run both backends for every search in indexed scopes, and `search.bypassIndex` already lets users who need files Spotlight misses search by scanning folders. SRCH-099 does not offer the mode until a key is added. |
| Title "folder name with path as subtitle" | NAV-110 | The window title is hidden (§5.2), so a subtitle would never be visible. |
| Automatic updates (Sparkle) | MAC-G070 | Replaced by the own updater (D-16, D-31): `advanced.checkForUpdates` (B.2.10), asked once at the first launch, and the `ui.updates.*` state (B.3.1). |
| Separate alias naming setting ("Name - Shortcut" / „Name - Verknüpfung“) | OPS-101, OPS-105, CMD-211, DEV-183 | Not a setting: new aliases follow the duplicate naming style `files.copyNaming` with the Mac term "Alias" (D-11). |
| ⌫ = Move to Trash option | NAV-091 | Not offered: too dangerous for a single key (D-07). `keyboard.deleteKeyAction` offers Back or nothing; outside the Trash ⌘⌫ always moves to the Trash. |
| ⌃1–⌃7 / ⌃0 favourite-tag shortcuts | MAC-G024 | Not adopted: ⌃-digit keys belong to Mission Control's "Switch to Desktop n" and are never assigned by default (D-19). Tags are applied from menus, the details pane and the tag editor. |
| Columns (Miller) layout | VIEW-211 | Not part of 1.0 (not a Windows feature): no `ViewLayout` case, no command, no reserved shortcut (D-15). |
| In-app language picker | MAC-G086 | macOS per-app language setting; General › Language links to it. |

---

## Open issues

Entries resolved by the decision log were removed: folders on top (D-01), Size column format and size units (D-02), global shortcut ⌥⌘E (D-05), Settings tab list (D-06), the ⌫ setting (D-07), research defaults for extensions and size units (D-02, D-08), launch at login (D-09), confirmations (D-10), alias naming (D-11), missing stores (D-30; TABS-G3's `Placement.json` stays folded into `session.json`, B.3.2) and the German word for "item" (D-12).

1. **Unverified Windows defaults** kept as stated with "(verify)": "Always show availability status", the single-click underline sub-option, Ctrl+N opening the current folder, the Trash default sort, the Windows 11 Home recent-file count, removable drives as navigation-pane roots, "Remember window locations based on monitor connection" and "Minimize windows when a monitor is disconnected", AutoPlay's removable-drive default, and Finder's "Recent Tags" default.
2. **Gallery default collection** follows §5.5 (Pictures, Desktop, Downloads) instead of Windows' Pictures-only default (PANE-058); **This Mac Folders group** shown per §5.5 although Windows 11 removed it (DEV-001). Both documented as deviations.
3. **Tab and nav-pane hover spring-loading** is always on (Windows parity) while `files.drag.springLoadedFolders` (default off) gates folders, breadcrumbs and pins; `accessibility.springLoading` decides the trigger for all of them. This reconciles NAV-G014, OPS-026, PANE-027 and A11Y-G064; check it against Appendix A's drag bindings.
4. **VIEW-135 vs SRCH-070** disagree on what "Don't use the index…" bypasses (system folders only vs everywhere). The catalog follows SRCH-070, because the SRCH area owns the Search tab.
5. **Pictures template columns.** B.4.2 follows Appendix C §C.2.1 (Name, Date, Tags, Size, Rating); research VIEW-020 has two conflicting sources (the other: Name, Date, Type, Size, Tags). Resolve together with Appendix C open issue 14 on a Windows 11 25H2 machine.
6. **Web search engine** for "Search Again In ▸ Internet" (SRCH-013) has no neutral default on macOS (no API for the browser's search engine). Google is used as Safari's default; this is a product decision to confirm.
7. **Per-folder text size.** Finder stores text size per folder; this catalog makes it global per layout family (`view.textSizePerLayout`, VIEWS-G241) so folder templates stay consistent. Finder users may expect per-folder sizes.
8. **Share vs network sharing in German (D-12).** The Share command, its targets and the drop tray use „Teilen“ („Ziele zum Teilen beim Ziehen anzeigen“, „… Umbenennen, Teilen und Löschen …“). Network file shares keep the macOS and Windows word „Freigabe“ (`navigation.network.showHiddenShares`: „Versteckte Freigaben anzeigen ($)“), and the Screen Sharing app keeps its system name „Bildschirmfreigabe“ (`integrations.screenSharingApp`). This reads D-12's "Share = Teilen" as the Share command only, like Appendix A open issue 8; the decision log should say so explicitly.
9. **„Objekt“ in Windows-derived labels (D-12).** The fixed choice item = Objekt also replaces Windows' „Element“ where this catalog would otherwise quote German Windows, so these labels deliberately differ from German File Explorer: the folder type "General items" = „Allgemeine Objekte“ (Windows „Allgemeine Elemente“; B.4.2 and Properties ▸ Customize), „Abstand zwischen Objekten verringern (Kompaktansicht)“ and „Kontrollkästchen zur Auswahl von Objekten verwenden“ (Windows „… Elementen …“). Appendix A (`view.hiddenItems` „Ausgeblendete Objekte“, `view.itemCheckBoxes` „Kontrollkästchen für Objekte“) and Appendix C (open issue 9) apply the same rule. Confirm the folder-type name in the l10n review.
10. **German "Paste".** Resolved by D-39: „Einsetzen“.
11. **Date format model.** Appendix C open issue 24 proposes mapping `view.dateFormat` onto the value styles of Appendix C §C.4.1: short = Windows style (D-22), relative = Windows style with relative dates, medium = macOS style (which also selects the macOS duration, dimension and GPS forms). The labels of this catalog fit that mapping; confirm it together with Appendix C.
12. **`RecentDestinationsStore` outside this appendix.** B.3.4 now lists the store with OPS-019's shape (own file `recent-destinations.json`, last 10 destinations, cleared by B.1.4), but plan §4.2 (ExplorerStores) and §4.8 do not name it, and the A11Y-G042 specification (10-a11y) sources recent destinations from `RecentItemsStore` and lists five of them. §4.2/§4.8 should add the store, and A11Y-G042 should read from it (showing five of the ten entries is compatible).
