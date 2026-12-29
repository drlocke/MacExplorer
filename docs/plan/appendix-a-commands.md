[← PLAN.md](../../PLAN.md)

> **Precedence:** the decision log (PLAN.md §5.9) overrides this catalog where they conflict.

# Appendix A — Commands, keyboard map, menu bar, context menus and command bar

Aligned with decision log D-01…D-31.

This appendix is **binding** for the implementation. `ExplorerCore` transcribes it into `CommandCatalog`, `KeyShortcut` presets, `MenuLayout` and `ContextMenuLayout`; `ExplorerChromeUI` builds the command bar from §6; `ExplorerCommands` implements one handler per Command ID; the app target's `MainMenuBuilder` builds the menu bar from §4. Every research ID quoted here is unchanged from `research/*.md`.

Contents:

1. Keymap policy
2. Command catalog
3. Keys and gestures handled outside menus
4. Menu bar
5. Context menus
6. Command bar
7. Shortcut conflict audit
8. Open issues

Conventions used throughout:

- `⌘` Command, `⌥` Option, `⌃` Control, `⇧` Shift, `↩` Return, `⌅` keypad Enter, `⇥` Tab, `⎋` Esc, `⌫` Delete (the Mac key; Windows *Backspace*), `⌦` Forward Delete (`fn`+`⌫` on laptops; Windows *Delete*), `Home`/`End`/`PgUp`/`PgDn` (`fn`+arrows on laptops), `Num +` etc. = keys of the numeric keypad.
- Chords are written with the **US character** that is registered (canonical form, §1.4). On other layouts AppKit localizes them (German: `⌘[` shows and fires as `⌘Ö`); menus, tooltips and help always show the effective key (§1.6).
- English titles use macOS title case and end in `…` when the command opens a dialog, sheet or panel that asks for more input. German titles use a space before `…` (macOS German style: "Einstellungen …", D-12); the String Catalog stores it as U+00A0 NO-BREAK SPACE + U+2026.
- German titles follow the terminology of decision D-12: Share = *Teilen*, Mount = *Aktivieren*, Eject = *Auswerfen*, Properties = *Eigenschaften*, item/items = *Objekt/Objekte*, Trash = *Papierkorb*, Desktop = *Schreibtisch*, Applications = *Programme*, tab = *Tab*, folder = *Ordner*, alias = *Alias*; wherever a string addresses the user it uses the informal „du“.
- `%@` / `%lld` in titles are String Catalog placeholders (item name, count); plural forms use catalog plural variations.

---

## 1. Keymap policy

### 1.1 Sources of truth

| Layer | Owner | Content |
|---|---|---|
| Catalog | `ExplorerCore.CommandCatalog` | Per command: `CommandID`, title keys (en/de), SF Symbol, kind, default bindings for **both presets**, Windows chord (documentation only), feature IDs, focus scopes of each binding. |
| Preset | `KeyBindingPreset.windows` (default), `KeyBindingPreset.finder` | Generated from the catalog. A preset is complete: every command either has bindings or is explicitly unbound. |
| User overrides | `~/Library/Application Support/MacExplorer/KeyBindings.json`, owned by `KeyBindingsStore` in ExplorerStores (D-30; base directory injectable in tests) | Only the differences to the selected preset. Written by *Settings ▸ Keyboard* (searchable editor with key recorder, conflict badges and *Reset to Preset*). |
| macOS App Shortcuts | System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts (`NSUserKeyEquivalents`) | Read-only for MacExplorer. They override menu items **by localized title**; the settings pane shows them as "Set by macOS" (MENUS-G22). |
| Effective binding | `ExplorerModel.KeyBindingRegistry` + `EffectiveShortcutResolver` | preset → user overrides → App Shortcuts → keyboard-layout localization. Recomputed at launch, on input-source change (`NSTextInputContext.keyboardSelectionDidChangeNotification`, `kTISNotifySelectedKeyboardInputSourceChanged`) and on `didBecomeActive` (MENUS-G2). |

`KeyBindings.json` format (schema version 1):

```json
{
  "version": 1,
  "preset": "windows",
  "bindings": {
    "tools.openInTerminal": ["ctrl+shift+cmd+t"],
    "file.duplicate": [],
    "file.rename": ["f2", "return@list"]
  }
}
```

- Keys are Command IDs; values replace **all** bindings of that command. `[]` unbinds.
- Chord grammar: modifiers `ctrl`, `opt`, `shift`, `cmd` (fixed order) joined with `+`, then one key: a US character (`a`, `1`, `[`, `.`, `/`, `+`, `=` …) or a named key (`return`, `enter`, `tab`, `space`, `delete`, `forwarddelete`, `escape`, `up`, `down`, `left`, `right`, `home`, `end`, `pageup`, `pagedown`, `f1`…`f20`, `num*`, `num+`, `num-`, `help`, `menu`). A suffix `@scope` selects a non-default scope (§1.4).
- Unknown commands, malformed chords and reserved chords are ignored with a log entry (`stores` category); the file is never rewritten silently.

### 1.2 Presets

**Windows (default).** The catalog column *Mac (Windows preset)*. Windows muscle memory first, within the rules of §1.3.

**Finder-compatible.** Only the differences are listed in the catalog column *Mac (Finder preset)*; an empty cell means "same as the Windows preset", `—` means "unbound in this preset". Summary of the differences:

| Area | Windows preset | Finder-compatible preset |
|---|---|---|
| `↩` in the item list | Open | Rename (Open stays on `⌘↓`/`⌘O`) |
| `⌫` in the item list and tree | Back | nothing (the setting can switch it to Back; never Move to Trash, D-07) |
| View layouts | `⌃⇧1`…`⌃⇧8` | `⌘1` Large Icons, `⌘2` Details, `⌘3` List, `⌘4` Extra Large Icons (plus `⌃⇧1`…`⌃⇧8`) |
| Go to tab *n* | `⌘1`…`⌘9` | unbound |
| `⌘R` | Refresh | Open File Location / Show Original (Refresh moves to `⌥⌘R`) |
| `⌘Y` | Redo (hidden alternate) | Quick Look |
| `⇧⌘C` | Copy as Path | Go ▸ This Mac |
| `⇧⌘T` | Reopen Closed Tab | View ▸ Always Show Tab Bar |
| `⌥Space` / `⇧Space` | toggle focused item / — | Quick Look in full screen / toggle focused item |
| `⌥`-double-click | Properties | Open and Close Window |
| `⌘⌫` in Trash | Delete Permanently… (confirmation) | Restore (Finder "Put Back") |
| Sort By / Group By digits | Windows order (Name, Date modified, Type, Size, Date created, Tags, Date added) | Finder order (Name, Kind, Date last opened, Date added, Date modified, Size, Tags) |

### 1.3 Binding rules (priority order)

1. **Never bind a system-reserved chord** (list below, plus the runtime list from `CopySymbolicHotKeys`, MENUS-G15). The key recorder refuses *hard* conflicts and warns on *latent* ones.
2. **Ctrl → ⌘** wherever the result is free (Ctrl+C → `⌘C`, Ctrl+Shift+N → `⇧⌘N`).
3. Where Ctrl → ⌘ collides with a system shortcut or an ingrained Mac convention, keep the **literal Control key** (`⌃⇧1`…`⌃⇧8` views, `⌃+` size columns, `⌃⇥` tabs), as macOS itself does for `⌃⇥`.
4. Where Windows has no shortcut, adopt the **Finder shortcut** for the same function (`⌘I`, `⌥⌘C`, `⌃⌘A`, `⇧⌘.`, `⌘K`, `⇧⌘G`, `⌘J`, `⌘E`, `⌘D`).
5. **No default binding contains both `⌃` and `⌥`** (VoiceOver namespace, MENUS-G17). The only exception is Sort By `⌃⌥⌘1`…`⌃⌥⌘7` (Finder parity), annotated; *Settings ▸ Keyboard ▸ Avoid VoiceOver keys* (offered automatically when `NSWorkspace.shared.isVoiceOverEnabled`) remaps them to `⌥⌘1`…`⌥⌘7`.
6. **No `⇧⌘`+digit and no `⌃⇧⌘`+digit** binding at all (screenshots, MENUS-G21). Sort By is capped at 7 (`⌃⌥⌘8` = Invert Colors, `⌥⌘8` = Zoom). **No plain `⌃`+digit** (`⌃0`…`⌃9`) default binding in either preset (Mission Control *Switch to Desktop n*, MENUS-G19, D-19); Finder's `⌃1`–`⌃7` / `⌃0` tag keys are not adopted. A user may still assign one in *Settings ▸ Keyboard*, which shows the latent badge.
7. **No menu key equivalent** that is unmodified, `⇧`-only, `⌥`-only or `⇧⌥`-only on a printable key (Option characters must stay typeable: German `⌥L` = `@`, MENUS-G8). `⌥`-only keys exist only as responder-level list keys (`⌥Space`, `⌥`+arrows, `⌥↩`).
8. **Every F-key command also has a non-F binding or a menu item** (F-keys need `fn` unless *Use F1, F2, etc. keys as standard function keys* is on; MENUS-G12). Menus, tooltips and help show "fn F2" while `com.apple.keyboard.fnState` is false.
9. **Text-editing keys are responder-level** (kind `.responder`): `↩`, `⌫`, `⌦`, `⇧⌦`, `Space`, `⌥Space`, `⌥↩`, `⌘.`, `⎋`, `⌘`/`⌥`/`⇧`+arrows (without `⌃`; `⌃⌘`+arrows have no text meaning and stay menu equivalents), `Home`/`End`/`PgUp`/`PgDn`. A disabled menu item still consumes its chord (measured, MENUS-G9), so no chord that a text field needs may be a menu key equivalent. They act only when a browser view (not a text field) is first responder (MENUS-G9). To stay discoverable, the corresponding menu items **show** the key (`⌦`, `Space`, `↩` and the other responder-level keys, D-21): `menuWillOpen(_:)` sets the key equivalent and `menuDidClose(_:)` clears it, so menu matching at keystroke time can never steal it from a text field; the keys themselves are handled by the item views.
10. **Clipboard, undo and select-all are nil-targeted standard selectors** (`cut:`, `copy:`, `paste:`, `selectAll:`, `undo:`, `redo:`, plus the custom `pasteAsMove:` etc.); custom-targeted clipboard items are forbidden (MENUS-G10). The rename field, address field and search field therefore always receive text cut/copy/paste/undo.
11. **Encoding rules** (MENUS-G1, MENUS-G5, MENUS-G23): `⇧`-bracket bindings are registered as `"["`/`"]"` with `[.shift, .command]`, never as `"{"`/`"}"`; `⌃⇧⇥` is registered as `"\u{19}"` (NSBackTabCharacter) with `[.control, .shift]`; `⌘⌫` uses `"\u{8}"`, never `"\u{7F}"`; F-keys use `NSF1FunctionKey`…; arrows use the arrow function keys.
12. **Automatic key-equivalent localization stays ON** app-wide (`applicationShouldAutomaticallyLocalizeKeyEquivalents` not overridden). Commands bound to `+` register `"+"` as the primary (German has a dedicated `+` key) and add a **hidden alternate** with `"="` (`isHidden = true`, `allowsKeyEquivalentWhenHidden = true`, `allowsAutomaticKeyEquivalentLocalization = false`) so US users can press `⌘=` / `⌃=` without Shift (MENUS-G4).
13. **One chord per scope.** A chord may be reused only in a *different* focus scope (§1.4). Global hotkeys must contain `⌘` or `⌃`, are registered by **physical key code** (`kVK_ANSI_E`), and must not equal any in-app binding (MENUS-G18).
14. Digit bindings are character equivalents. If the reachability probe (MENUS-G3) reports a digit binding unreachable on the current layout (AZERTY), the positional fallback in `NSApplication.sendEvent(_:)` matches the number-row key codes instead (MENUS-G7).

**Static reserved list** (never bound, in addition to runtime detection; menus.md §17 + MENUS-G16): `⌘Space`, `⌥⌘Space`, `⌃Space`, `⌃⌥Space`, `⌘⇥`, `` ⌘` `` and the layout's window-cycling key (German `⌘<`, `⌘´`, `⌥⌘´`), `⌥⌘⎋`, `⌥⇧⌘⎋`, `⌘⎋`, `⇧⌘3`/`4`/`5`/`6`/`7`, `⌃⇧⌘3`/`4`/`5`/`6`/`7`, `⇧⌘Space`, `⌃⇧⌘Space`, `⌃⌘Q`, `⇧⌘Q`, `⌥⇧⌘Q`, `⌥⌘D`, `⌃⌘D`, `⌃⌘Space`, `⇧⌘/` (German `⇧⌘ß`, Help search; except the standard Help item `help.macExplorerHelp`, whose `⌘?` is this chord on US layouts), `⌃↑`/`⌃↓`/`⌃←`/`⌃→` and their `⌃⇧` variants, `fn`+`⌃` tiling keys, `F11`, `⇧F11`, `⌃F1`…`⌃F8`, `⌘F5`, `⌥⌘F5`, `⌥⌘8`, `⌥⌘=`, `⌥⌘−`, `⌃⌥⌘8`, `⌃⌥⌘,`, `⌃⌥⌘.`, `⌃⌥⌘P`, `⌥⎋`, and — only as latent entries that the settings pane warns about when the user assigns them — `⌃1`…`⌃9` (Switch to Desktop *n*; never bound by default, rule 6 and D-19).

Standard system/AppKit items keep their system keys and are not re-bound: `⌘H`, `⌥⌘H`, `⌘M`, `⌥⌘M`, `⌘Q`, `⌘,`, `⌘?` (the standard Help item `help.macExplorerHelp`, as in every Mac app's Help menu; on US layouts it is the reserved `⇧⌘/` above), `⌃⌘F` (Enter Full Screen), and the system-added Edit items (AutoFill, Start Dictation, Emoji & Symbols).

### 1.4 Binding kinds, scopes and the notation used in the catalog

| Notation | Kind / scope | Meaning |
|---|---|---|
| `⌘X` (no suffix) | `.character` in scope **W** (window) | Menu key equivalent. Fires whenever a MacExplorer browser window is key, including while a text field edits; the handler validates against the editing context (for example `F2` is a no-op while renaming, `F4` is handled by the address controller while the address field edits). |
| `[L]` | `.responder` in scope **L** (browser views) | Handled in `keyDown(with:)`/`doCommand(by:)` of the item list, navigation tree, tab strip, breadcrumb, command bar, status bar and pane chrome; never while a text field is first responder. The menu shows the key only while open (§1.3 rule 9). `[I]` narrows to the item list only, `[N]` to the navigation tree only. |
| `[H]` | hidden alternate | An additional binding of the same command, registered as a hidden menu item (not shown, still fires). |
| `[⌥]` | Option alternate | `NSMenuItem.isAlternate` item that replaces the preceding item while `⌥` is held; same key character, mask plus `⌥`. |
| `[G]` | `.physical`, scope **G** (global) | System-wide Carbon hotkey (`RegisterEventHotKey`), active while MacExplorer runs; configurable and switchable off in *Settings ▸ General ▸ Global shortcuts* (Appendix B tab structure, D-06). |
| `[Tr]` | scope **Tr** | Binding active only while the active location is the Trash. |
| `[A]`, `[S]`, `[R]` | field scopes | Address field editing, search field editing, rename field editing. |
| `[P]`, `[QL]`, `[D]`, `[OP]`, `[SS]` | window scopes | Properties window, Quick Look panel, dialog/sheet, File Operations window, slide show. |

Dispatch order when a key is pressed (AppKit): global hotkeys (**G**) are taken by the system before the app sees the event → `performKeyEquivalent` on the key window's view hierarchy, which is where the buttons of an attached sheet or dialog (**D**, **P**, **QL**, **OP**) match first → the main menu (**W**, hidden alternates included) → `keyDown` of the first responder: a text field (**A**/**S**/**R**) or a browser view (**L**/**I**/**N**).

Consequences: (1) chords a text field needs are never **W** (rule 9); (2) where a **W** chord also has a field meaning (§3.4: `⌘↩`, `F4`), the **W** handler forwards to the field's controller while that field edits (address: go in new tab / history; search: search in new tab); (3) `file.moveToTrash` forwards `deleteToBeginningOfLine:` to an editing field editor instead of trashing, in case `⌘⌫` reaches the menu first (MENUS-G9 must confirm the measured order); (4) `F2` and similar are validated as no-ops while renaming. Chords reused in different scopes are listed in §3.4.

### 1.5 Keyboard-related settings (Settings ▸ Keyboard unless noted; tab structure of Appendix B, D-06)

| Setting | Values (default in bold) | Affects |
|---|---|---|
| Preset | **Windows**, Finder-compatible | all defaults |
| Return key in the item list | **Open (Windows)**, Rename (Finder) — follows the preset, overridable | `file.open`, `file.rename` (CMD-351, OPS-083) |
| `⌫` in the item list and tree (`keyboard.deleteKeyAction`) | **Go back (Windows)**, Do nothing (Finder preset default). *Move to Trash* is not offered for plain `⌫`; `⌘⌫` always moves to the Trash (D-07) | `go.back` (NAV-091) |
| `⌘Y` | **Redo (Windows)**, Quick Look (Finder) | `edit.redo`, `file.quickLook` (CMD-346, MAC-G005) |
| `⌥`-double-click | **Show Properties (Windows)**, Open and close window (Finder) | CMD-372 |
| Avoid VoiceOver keys | **off** (offered when VoiceOver runs) | Sort By → `⌥⌘1`…`⌥⌘7` (MENUS-G17) |
| `⌘9` selects the last tab | **off** | `tab.select9` (TAB-014) |
| Always ask what to do on drop | **off** | drop menu (CMD-401) |
| When typing into list view (*Settings ▸ View*, `view.typingInList`) | **Select the typed item**, Type into the search box | type-ahead (CMD-363, SRCH-006) |
| Global shortcut (*Settings ▸ General ▸ Global shortcuts*) | **on, `⌥⌘E`** (D-05, changed from `⌃⇧⌘E`; `⌘E` stays Eject in MacExplorer and free for other apps; `⌃⌥` combinations belong to VoiceOver) | `app.globalNewWindow` (MENUS-G18) |

### 1.6 Display of shortcuts

- Every surface uses the **effective** chord: menu items (automatic), tooltips ("Cut (⌘X)"), the command bar, the *Keyboard Shortcuts* help window, the settings pane and *Shortcut Diagnostics* (MENUS-G2, MENUS-G3). The settings pane also shows the canonical US form ("US: ⌘[").
- F-keys show "fn F2" while `fnState` is false (MENUS-G12). Responder-level keys are shown in menus only while the menu is open (rule 9).
- Badges in the settings pane: "macOS shortcut (on/off)", "May be reserved by macOS", "VoiceOver", "Types a character on this keyboard", "Set by macOS (App Shortcuts)", "Works by key position (AZERTY)".

### 1.7 Keys handled outside menus

Responder-level keys, field keys, dialog keys, mouse buttons and gestures are specified in §3. They are catalogued as bindings of the same Command IDs wherever a command exists (for example `⌦[L]` is a binding of `file.moveToTrash`), so the settings editor, the uniqueness test and the help window cover them.

### 1.8 Catalog integrity tests (ExplorerCore tests, plan §9)

- Command IDs are unique, match `^(app|file|edit|select|view|sort|group|column|go|tab|window|address|search|nav|share|archive|image|media|drive|network|server|trash|cloud|tools|compare|help|debug)\.[a-z][A-Za-z0-9]*$`, and every ID in §4, §5 and §6 exists in §2.
- Every command has an English and a German title, an SF Symbol that resolves with `NSImage(systemSymbolName:accessibilityDescription:)` on macOS 26, a kind, and at least one feature ID or an explicit "plan" reference.
- Per preset and per scope, no two commands share an effective chord on the CI layout (US) and on German (probe tables checked in, MENUS-G14); no binding equals a static reserved chord (whitelist: `⌘?` of `help.macExplorerHelp`, the standard Help item, which equals the reserved `⇧⌘/` on US layouts); rules 5–8 and 11–13 hold (including: no default plain `⌃`+digit binding, D-19; no `⌥⌘⇥` / `⌥⇧⌘⇥` binding, D-20).
- A command whose only key binding is an F-key must appear in the menu bar (rule 8; today only `file.rename`, reachable through File ▸ Rename, the context menu, the command bar and slow click); every `[⌥]` alternate has the same key character as its base item, checked per preset (the alternate relation is preset-specific where the catalog says so: `file.quickLookFullScreen` is an alternate only in the Finder preset, `edit.copyAsPathUnquoted` only in the Windows preset).

---

## 2. Command catalog

Every command of the app, grouped by category in the fixed category order. Column notes:

- **English / German title**: `A / B` lists state-dependent title variants (the handler's `CommandState.titleOverride` picks one; for example Pin/Unpin). `%@` = item or app name, `%lld` = count. Count-aware variants are used whenever more than one item is targeted ("Move 5 Items to Trash").
- **Mac (Windows preset)**: all default bindings, primary first; notation from §1.4. `—` = no default binding (every command stays assignable in *Settings ▸ Keyboard* and via App Shortcuts).
- **Mac (Finder preset)**: filled only where it differs; `—` = unbound in that preset.
- **Windows**: the Windows 11 File Explorer chord (documentation, help window, "Coming from Windows").
- **Kind**: `action`; `toggle` (checkbox or radio item with a checked state; radio groups: the eight layouts, `sort.by*`, `sort.ascending`/`descending`, `group.none`/`group.by*`, `group.ascending`/`descending`, `search.scope*`); `submenu` (fixed children listed in §4–§6); `dynamic list` (children computed at runtime; each child carries the parent ID plus a payload).
- **Feature IDs**: the research IDs the command implements (behaviour lives there).

| Command ID | English title | German title | SF Symbol | Mac (Windows preset) | Mac (Finder preset) | Windows | Kind | Feature IDs |
|---|---|---|---|---|---|---|---|---|
| app.about | About MacExplorer | Über MacExplorer | info.circle | — |  | — | action | CMD-043, CMD-500 |
| app.checkForUpdates | Check for Updates… | Nach Updates suchen … | arrow.down.app | — |  | — | action | MAC-G070 |
| app.settings | Settings… / Folder Options… (Tools menu) / Options (See more) | Einstellungen … / Ordneroptionen … (Menü „Extras“) / Optionen (Mehr anzeigen) | gearshape | ⌘, |  | — (Folder Options) | action | CMD-012, CMD-017, CMD-042, CMD-132, CMD-500, CMD-506, VIEW-097, A11Y-G140 |
| app.makeDefaultFileBrowser | Make MacExplorer the Default File Browser… / Restore Finder as Default… | MacExplorer als Standard-Dateibrowser festlegen … / Finder als Standard wiederherstellen … | folder.badge.gearshape | — |  | — | toggle | CMD-443, DEV-191, DEV-192, DEV-193, TAB-075, NAV-123, NAV-174, MAC-G061, MAC-G062 |
| app.services | Services | Dienste | gearshape.2 | — (system) |  | — | dynamic list | CMD-257, CMD-500, DEV-194, MAC-G081, MAC-G091, MAC-G092 |
| app.hide | Hide MacExplorer | MacExplorer ausblenden | eye.slash | ⌘H |  | — | action | CMD-377, CMD-500 |
| app.hideOthers | Hide Others | Andere ausblenden | rectangle.stack | ⌥⌘H |  | — | action | CMD-377 |
| app.showAll | Show All | Alle einblenden | rectangle.stack.fill | — |  | — | action | CMD-377 |
| app.quit | Quit MacExplorer | MacExplorer beenden | power | ⌘Q |  | Alt+F4 (last window) | action | CMD-348, CMD-377, OPS-049, TAB-059 |
| app.globalNewWindow | New MacExplorer Window (Global Shortcut) | Neues MacExplorer-Fenster (globaler Kurzbefehl) | macwindow.badge.plus | ⌥⌘E [G] |  | Win+E | action | CMD-339, CMD-430, MENUS-G18, NAV-122, TAB-031, DEV-197, PANE-056, VIEWS-G221 |
| app.globalSearch | Search in MacExplorer (Global Shortcut) | In MacExplorer suchen (globaler Kurzbefehl) | magnifyingglass.circle | — (suggested ⌃⇧⌘F [G]) |  | Win+S (system search) | action | SRCH-093, CMD-434, MENUS-G18 |
| file.newWindow | New Window | Neues Fenster | macwindow.badge.plus | ⌘N |  | Ctrl+N | action | CMD-040, CMD-314, CMD-379, CMD-509, TAB-030, TAB-035, NAV-121 |
| file.newFolder | New Folder | Neuer Ordner | folder.badge.plus | ⇧⌘N |  | Ctrl+Shift+N | action | CMD-002, CMD-070, CMD-319, OPS-095, OPS-097, OPS-099, PANE-025, DEV-082 |
| file.newFolderWithSelection | New Folder with Selection / New Folder with Selection (%lld Items) | Neuer Ordner mit Auswahl / Neuer Ordner mit Auswahl (%lld Objekte) | folder.badge.plus | ⌃⌘N |  | — | action | CMD-002, OPS-100 |
| file.newMenu | New | Neu | plus.circle | — (command bar primary click = New Folder) |  | — | submenu | CMD-002, CMD-071, CMD-243, OPS-096, OPS-099 |
| file.newAlias | Alias… | Alias … | arrowshape.turn.up.right | — |  | — (New ▸ Shortcut) | action | CMD-002, OPS-102, OPS-105, DEV-175 |
| file.newSymbolicLink | Symbolic Link… | Symbolischer Link … | link.badge.plus | — |  | — | action | OPS-104, DEV-179 |
| file.newHardLink | Hard Link… | Harter Link … | link.circle | — |  | — | action | OPS-104 |
| file.newTextDocument | Text Document | Textdokument | doc.text | — |  | — | action | CMD-002, OPS-096, OPS-097, MENUS-G23 |
| file.newRichTextDocument | Rich Text Document | RTF-Dokument | doc.richtext | — |  | — | action | CMD-002, OPS-096, OPS-097 |
| file.newBitmapImage | Bitmap Image | Bitmapbild | photo | — |  | — | action | CMD-002, OPS-096, OPS-097 |
| file.newCompressedFolder | Compressed (zipped) Folder | ZIP-komprimierter Ordner | doc.zipper | — |  | — | action | CMD-002, OPS-096, DEV-086 |
| file.newFromTemplate | %@ (template name) | %@ (Vorlagenname) | doc.badge.plus | — |  | — | dynamic list | CMD-002, OPS-096, OPS-097, OPS-098 |
| file.openTemplatesFolder | Open Templates Folder | Vorlagenordner öffnen | folder | — |  | — | action | OPS-098, CMD-501 |
| file.open | Open / Open %lld Items | Öffnen / %lld Objekte öffnen | arrow.up.right.square | ⌘O · ⌘↓[L] · ↩[L] · ⌅[L] | ⌘O · ⌘↓[L] | Enter, double-click | action | CMD-074, CMD-196, CMD-200, CMD-351, CMD-400, NAV-094, NAV-102, VIEW-195, PANE-067, DEV-033, DEV-078, DEV-080, DEV-176, DEV-184 |
| file.openAndCloseWindow | Open and Close Window | Öffnen und Fenster schließen | arrow.up.right.square.fill | ⌥⌘O [⌥] | ⌥⌘O [⌥] · ⌥-double-click | — | action | CMD-192, CMD-372 |
| file.openInNewTab | Open in New Tab / Open %lld Folders in New Tabs | In neuem Tab öffnen / %lld Ordner in neuen Tabs öffnen | rectangle.badge.plus | ⌘↩ · ⌘-double-click · middle-click |  | middle-click | action | CMD-204, CMD-370, CMD-411, CMD-416, TAB-027, TAB-028, NAV-016, NAV-102, PANE-024 |
| file.openInNewWindow | Open in New Window | In neuem Fenster öffnen | macwindow.on.rectangle | ⌥⌘↩ · ⌥⌘-double-click |  | Ctrl+Enter | action | CMD-204, CMD-370, CMD-416, TAB-032, NAV-102 |
| file.openWith | Open With | Öffnen mit | arrow.up.forward.app | — |  | — | dynamic list | CMD-074, CMD-201, DEV-185 |
| file.alwaysOpenWith | Always Open With | Immer öffnen mit | arrow.up.forward.app.fill | — ([⌥] of Open With) |  | — | dynamic list | CMD-192, CMD-201, CMD-203, DEV-188 |
| file.chooseAnotherApp | Choose Another App… | Andere App auswählen … | app.badge.checkmark | — |  | — | action | CMD-202, CMD-203, DEV-186, DEV-187, DEV-189 |
| file.findAppInAppStore | App Store… | App Store … | bag | — |  | — (Search the Microsoft Store) | action | CMD-201, DEV-189 |
| file.edit | Edit / Edit with %@ | Bearbeiten / Mit %@ bearbeiten | pencil.and.outline | — |  | — | action | CMD-075, CMD-207, CMD-251, DEV-150, DEV-205 |
| file.quickLook | Quick Look / Quick Look “%@” / Quick Look %lld Items | Übersicht / Übersicht von „%@“ / Übersicht von %lld Objekten | eye | Space[L] | Space[L] · ⌘Y | — (PowerToys Peek Ctrl+Space) | toggle | CMD-252, CMD-364, MAC-G001, MAC-G002, MAC-G003, MAC-G005, MAC-G007, MAC-G008, MAC-G009, MAC-G010, MAC-G011, MAC-G012, A11Y-G017 |
| file.quickLookFullScreen | Quick Look in Full Screen | Übersicht im Vollbildmodus | eye.circle | — (a normal item below Quick Look, **not** an `[⌥]` alternate: in this preset the alternate would show and fire `⌥Space`, which is `select.toggleFocused`) | ⌥Space[L] [⌥] | — | action | MAC-G005, MAC-G006 |
| file.openFileLocation | Open File Location / Open Folder Location / Show Original / Show Disk Image | Dateipfad öffnen / Ordnerpfad öffnen / Original zeigen / Image zeigen | folder | ⌥⌘R | ⌘R | — | action | CMD-142, CMD-170, CMD-206, CMD-293, NAV-125, SRCH-026, SRCH-081, PANE-053, PANE-155, DEV-036, DEV-177, SEARCH-G009 |
| file.fixAlias | Fix Alias… | Alias reparieren … | wrench | — |  | — | action | CMD-170, CMD-277, NAV-155, PANE-159, DEV-178 |
| file.showPackageContents | Show Package Contents | Paketinhalt zeigen | shippingbox | — |  | — | action | NAV-006, CMD-257, CMD-278, OPS-119 |
| file.showInFinder | Show in Finder | Im Finder zeigen | macwindow | — |  | — | action | CMD-257, DEV-071, DEV-198, DEV-203, MAC-G062 |
| file.properties | Properties… | Eigenschaften … | info.circle | ⌘I · ⌥↩[L] · ⌥-double-click | ⌘I · ⌥↩[L] | Alt+Enter, Alt+double-click | action | CMD-016, CMD-073, CMD-245, CMD-301, CMD-372, PANE-106, PANE-107, PANE-142, PANE-160, PANE-161, PANE-162, PANE-163, PANE-164, DEV-018, DEV-108, MAC-G026 |
| file.rename | Rename / Rename %lld Items / Rename Volume… | Umbenennen / %lld Objekte umbenennen / Volume umbenennen … | pencil | F2 | F2 · ↩[L] | F2 | action | CMD-006, CMD-069, CMD-154, CMD-325, CMD-367, CMD-409, OPS-083, OPS-084, OPS-085, OPS-091, OPS-092, PANE-108, DEV-016, A11Y-G026 |
| file.batchRename | Batch Rename… | Stapelumbenennung … | pencil.line | — |  | — (PowerRename) | action | OPS-094, CMD-006 |
| file.duplicate | Duplicate | Duplizieren | plus.square.on.square | ⌘D |  | — (Ctrl+C, Ctrl+V) | action | CMD-257, CMD-374, OPS-005, OPS-021 |
| file.resumeCopy | Resume Copy | Kopieren fortsetzen | arrow.forward.circle | — |  | — | action | OPS-G012, OPS-044 |
| file.resumeInFinder | Resume in Finder | Im Finder fortsetzen | macwindow | — |  | — | action | OPS-G012 |
| file.createAlias | Create Alias / Create %lld Aliases | Alias erstellen / %lld Aliasse erstellen | arrowshape.turn.up.right | ⌃⌘A · ⌥⌘-drag |  | — (Alt+drag) | action | CMD-221, CMD-303, CMD-402, OPS-101, OPS-105, DEV-173, DEV-174, DEV-183 |
| file.pinToQuickAccess | Pin to Quick Access / Unpin from Quick Access | An Schnellzugriff anheften / Von Schnellzugriff lösen | pin | ⌃⌘T |  | — | toggle | CMD-014, CMD-060, CMD-072, CMD-225, PANE-006, PANE-030, PANE-043, MAC-G032 |
| file.removeFromQuickAccess | Remove from Quick Access | Aus Schnellzugriff entfernen | minus.circle | — |  | — | action | CMD-225, PANE-042, PANE-044 |
| file.addToFavorites | Add to Favorites / Remove from Favorites | Zu Favoriten hinzufügen / Aus Favoriten entfernen | star | — |  | — | toggle | CMD-219, PANE-045 |
| file.removeFromRecent | Remove from Recent | Aus „Zuletzt verwendet“ entfernen | clock.badge.xmark | — |  | — | action | CMD-226, PANE-047 |
| file.includeInLibrary | Include in Library | In Bibliothek aufnehmen | books.vertical | — |  | — | dynamic list | CMD-072, CMD-214, DEV-109 |
| file.moveToTrash | Move to Trash / Move %lld Items to Trash | In den Papierkorb legen / %lld Objekte in den Papierkorb legen | trash | ⌘⌫ · ⌦[L] | ⌘⌫ · ⌦[L] (not in Trash) | Delete, Ctrl+D | action | CMD-008, CMD-068, CMD-246, CMD-309, CMD-405, OPS-075, OPS-078, OPS-080, OPS-081, DEV-054, DEV-095, DEV-105, DEVICES-G6, MAC-G042, MAC-G043 |
| file.deletePermanently | Delete Permanently… | Endgültig löschen … | trash.slash | ⌥⌘⌫ [⌥] · ⇧⌦[L] · ⌘⌫ [Tr] · ⌦[L][Tr] | ⌥⌘⌫ [⌥] · ⇧⌦[L] (in Trash: ⌥⌘⌫ only) | Shift+Delete | action | CMD-008, CMD-068, CMD-284, CMD-335, OPS-076, DEV-097, DEVICES-G6 |
| file.restorePreviousVersions | Restore Previous Versions… | Vorgängerversionen wiederherstellen … | clock.arrow.circlepath | — |  | — | action | CMD-215, PANE-130, PANE-131, DEV-152, DEV-153 |
| file.browseTimeMachine | Browse Time Machine Backups… | Time Machine-Backups durchsuchen … | clock.arrow.2.circlepath | — |  | — (File History) | action | CMD-076, DEV-154, DEV-155, DEV-156 |
| file.removeProperties | Remove Properties… | Eigenschaften entfernen … | eraser | — |  | — | action | CMD-073, PANE-129 |
| file.print | Print… | Drucken … | printer | ⌘P |  | — (print verb) | action | CMD-104, CMD-230, DEV-147 |
| file.customizeFolder | Customize This Folder… | Ordner anpassen … | paintbrush | — |  | — | action | CMD-240, PANE-138, PANE-139, PANE-140, VIEW-073, VIEW-156 |
| file.tags | Tags | Tags | tag | — |  | — | dynamic list | CMD-257, VIEW-210, MAC-G022 |
| file.editTags | Tags… | Tags … | tag.circle | — |  | — | action | CMD-257, MAC-G023, MAC-G026 |
| file.toggleFavoriteTag1 | Favorite Tag 1 (title = tag name) | Favoritentag 1 (Titel = Tagname) | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag2 | Favorite Tag 2 | Favoritentag 2 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag3 | Favorite Tag 3 | Favoritentag 3 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag4 | Favorite Tag 4 | Favoritentag 4 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag5 | Favorite Tag 5 | Favoritentag 5 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag6 | Favorite Tag 6 | Favoritentag 6 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.toggleFavoriteTag7 | Favorite Tag 7 | Favoritentag 7 | tag.fill | — |  | — | toggle | MAC-G024 |
| file.removeAllTags | Remove All Tags | Alle Tags entfernen | tag.slash | — |  | — | action | MAC-G024 |
| file.takeOwnership | Take Ownership… | Besitz übernehmen … | person.badge.key | — |  | — | action | DEV-160, PANE-122 |
| file.manageFileMenu | Manage File | Datei verwalten | doc.badge.ellipsis | — |  | — | submenu | CMD-205 |
| file.moreOptionsMenu | More Options | Weitere Optionen | ellipsis | — (⌥-/⇧-right-click opens the full menu) |  | Shift+F10, Shift+right-click | submenu | CMD-190, CMD-191, CMD-192, CMD-256, CMD-338, CMD-511 |
| edit.undo | Undo / Undo %@ | Widerrufen / „%@“ widerrufen | arrow.uturn.backward | ⌘Z |  | Ctrl+Z | action | CMD-013, CMD-242, CMD-343, OPS-106, OPS-108, OPS-109, OPS-110, OPS-111, DEV-104, DEVICES-G9 |
| edit.redo | Redo / Redo %@ | Wiederholen / „%@“ wiederholen | arrow.uturn.forward | ⇧⌘Z · ⌘Y[H] | ⇧⌘Z | Ctrl+Y | action | CMD-013, CMD-242, CMD-346, OPS-107, DEVICES-G9 |
| edit.cut | Cut / Cut “%@” / Cut %lld Items | Ausschneiden / „%@“ ausschneiden / %lld Objekte ausschneiden | scissors | ⌘X |  | Ctrl+X | action | CMD-003, CMD-063, CMD-246, CMD-340, OPS-002, OPS-003, OPS-010, VIEW-141, MENUS-G10, A11Y-G027 |
| edit.copy | Copy / Copy “%@” / Copy %lld Items | Kopieren / „%@“ kopieren / %lld Objekte kopieren | doc.on.doc | ⌘C |  | Ctrl+C, Ctrl+Insert | action | CMD-004, CMD-061, CMD-246, CMD-341, OPS-001, OPS-010, OPS-013, MENUS-G10 |
| edit.paste | Paste / Paste %lld Items / Paste Into Folder | Einsetzen / %lld Objekte einsetzen / In Ordner einsetzen | doc.on.clipboard | ⌘V |  | Ctrl+V, Shift+Insert | action | CMD-005, CMD-062, CMD-242, CMD-246, CMD-342, OPS-004, OPS-005, OPS-007, OPS-011, OPS-012, MENUS-G10 |
| edit.moveItemHere | Move Item Here / Move %lld Items Here | Objekt hierher bewegen / %lld Objekte hierher bewegen | arrow.right.doc.on.clipboard | ⌥⌘V [⌥] |  | — | action | CMD-005, OPS-004 |
| edit.pasteAlias | Paste Alias | Alias einsetzen | arrowshape.turn.up.right.circle | ⌃⌘V |  | — (Paste shortcut) | action | CMD-065, CMD-242, OPS-009 |
| edit.pasteAsNewFile | Paste as New File | Als neue Datei einsetzen | doc.badge.plus | — |  | — | action | OPS-008 |
| edit.pasteAndMatchStyle | Paste and Match Style | Einsetzen und Stil anpassen | doc.on.clipboard.fill | ⌥⇧⌘V [A][S][R] |  | — | action | OPS-G002 |
| edit.copyAsPath | Copy as Path | Als Pfad kopieren | doc.plaintext | ⇧⌘C · ⌥⌘C[H] | ⌥⌘C | Ctrl+Shift+C | action | CMD-064, CMD-212, CMD-355, OPS-014, NAV-018, NAV-G003, PANE-029 |
| edit.copyAsPathUnquoted | Copy as Pathname (Unquoted) | Als Pfadname ohne Anführungszeichen kopieren | doc.plaintext.fill | ⌥⇧⌘C [⌥] | ⌥⇧⌘C (normal item, not an `[⌥]` alternate: its base `⌥⌘C` already contains ⌥, so the two differ by ⇧) | — | action | CMD-192, CMD-212 |
| edit.copyPathAsMenu | Copy Path As | Pfad kopieren als | doc.on.doc | — |  | — | submenu | OPS-016, CMD-212 |
| edit.copyName | Copy Name | Namen kopieren | textformat | — |  | — | action | OPS-016 |
| edit.copyNameWithoutExtension | Copy Name without Extension | Namen ohne Erweiterung kopieren | textformat.alt | — |  | — | action | OPS-016 |
| edit.copyParentPath | Copy Parent Folder Path | Pfad des übergeordneten Ordners kopieren | folder | — |  | — | action | OPS-016 |
| edit.copyHomeRelativePath | Copy Path Relative to Home | Pfad relativ zum Benutzerordner kopieren | house | — |  | — | action | OPS-016 |
| edit.copyAsUNCPath | Copy as UNC Path | Als UNC-Pfad kopieren | network | — |  | — | action | CMD-212, CMD-276 |
| edit.copyTo | Copy To | Kopieren nach | doc.on.doc.fill | — (suggested ⌃⇧⌘C) |  | — (Alt, H, C) | dynamic list | CMD-067, OPS-018, OPS-019, OPS-124, A11Y-G042 |
| edit.moveTo | Move To | Verschieben nach | arrow.right.square | — (suggested ⌃⇧⌘M) |  | — (Alt, H, M) | dynamic list | CMD-066, OPS-017, OPS-019, OPS-124, A11Y-G042 |
| edit.copyToFolder | Copy to Folder… | In Ordner kopieren … | folder.badge.plus | — |  | — (Choose location…) | action | CMD-067, OPS-018 |
| edit.moveToFolder | Move to Folder… | In Ordner verschieben … | folder.fill.badge.plus | — |  | — (Choose location…) | action | CMD-066, OPS-017 |
| edit.copyToOtherSide | Copy to Other Side / Copy → / Copy ← (command bar) | Auf die andere Seite kopieren / Kopieren → / Kopieren ← (Befehlsleiste) | arrow.right.doc.on.clipboard | ⌥⇧⌘K |  | — | action | TAB-084 |
| edit.moveToOtherSide | Move to Other Side / Move → / Move ← (command bar) | Auf die andere Seite verschieben / Verschieben → / Verschieben ← (Befehlsleiste) | arrowshape.right | ⌥⇧⌘M |  | — | action | TAB-084 |
| edit.showClipboard | Show Clipboard | Zwischenablage einblenden | clipboard | — |  | — | action | CMD-502 |
| select.all | Select All | Alles auswählen | checkmark.circle | ⌘A |  | Ctrl+A | action | CMD-015, CMD-077, CMD-344, OPS-112, VIEW-188, PANE-057, A11Y-G024 |
| select.none | Select None | Nichts auswählen | circle.slash | ⌥⌘A |  | — | action | CMD-015, CMD-077, OPS-113, VIEW-189 |
| select.invert | Invert Selection | Auswahl umkehren | circle.lefthalf.filled | ⌥⇧⌘A |  | — | action | CMD-015, CMD-077, OPS-114, VIEW-190, A11Y-G041 |
| select.toggleFocused | Toggle Selection of Focused Item | Auswahl des fokussierten Objekts umschalten | checkmark.square | ⌥Space[I] | ⇧Space[I] | Ctrl+Space | action | CMD-308, CMD-364, OPS-116, VIEW-186, A11Y-G041 |
| view.layoutMenu | View | Anzeigen | square.grid.2x2 | — |  | — | submenu | CMD-010, CMD-244, CMD-510 |
| view.layoutExtraLargeIcons | Extra Large Icons | Extra große Symbole | square.grid.2x2 | ⌃⇧1 | ⌃⇧1 · ⌘4 | Ctrl+Shift+1 | toggle | CMD-010, CMD-123, CMD-315, VIEW-001, VIEW-002, VIEW-010, MENUS-G19, MENUS-G21 |
| view.layoutLargeIcons | Large Icons | Große Symbole | square.grid.3x2 | ⌃⇧2 | ⌃⇧2 · ⌘1 | Ctrl+Shift+2 | toggle | CMD-010, CMD-315, VIEW-003, VIEW-013, PANE-103 |
| view.layoutMediumIcons | Medium Icons | Mittelgroße Symbole | square.grid.3x3 | ⌃⇧3 |  | Ctrl+Shift+3 | toggle | CMD-010, CMD-315, VIEW-004 |
| view.layoutSmallIcons | Small Icons | Kleine Symbole | square.grid.4x3.fill | ⌃⇧4 |  | Ctrl+Shift+4 | toggle | CMD-010, CMD-315, VIEW-005 |
| view.layoutList | List | Liste | list.bullet | ⌃⇧5 | ⌃⇧5 · ⌘3 | Ctrl+Shift+5 | toggle | CMD-010, CMD-315, VIEW-006 |
| view.layoutDetails | Details | Details | list.bullet.rectangle | ⌃⇧6 | ⌃⇧6 · ⌘2 | Ctrl+Shift+6 | toggle | CMD-010, CMD-315, VIEW-007, VIEW-013, PANE-103, DEV-004 |
| view.layoutTiles | Tiles | Kacheln | rectangle.grid.2x2 | ⌃⇧7 |  | Ctrl+Shift+7 | toggle | CMD-010, CMD-315, VIEW-008 |
| view.layoutContent | Content | Inhalt | list.bullet.below.rectangle | ⌃⇧8 |  | Ctrl+Shift+8 | toggle | CMD-010, CMD-315, VIEW-009, VIEW-014 |
| view.compact | Compact View | Kompaktansicht | rectangle.compress.vertical | — |  | — | toggle | CMD-133, VIEW-012, VIEW-102, TAB-056 |
| view.zoomIn | Zoom In | Vergrößern | plus.magnifyingglass | ⌘+ · ⌘=[H] · ⌘ Num+ |  | Ctrl+wheel | action | CMD-313, VIEW-011, PANE-061, MENUS-G4 |
| view.zoomOut | Zoom Out | Verkleinern | minus.magnifyingglass | ⌘− · ⌘ Num− |  | Ctrl+wheel | action | CMD-313, VIEW-011, PANE-061, MENUS-G4 |
| view.zoomActualSize | Actual Size | Originalgröße | 1.magnifyingglass | ⌘0 |  | — | action | CMD-313, VIEW-011 |
| view.textSizeMenu | Text Size | Textgröße | textformat.size | — |  | — | submenu | VIEWS-G241, A11Y-G081 |
| view.textBigger | Bigger | Größer | textformat.size.larger | ⌃⌘+ · ⌃⌘=[H] |  | — | action | VIEWS-G241, A11Y-G080, A11Y-G081, A11Y-G083 |
| view.textSmaller | Smaller | Kleiner | textformat.size.smaller | ⌃⌘− |  | — | action | VIEWS-G241, A11Y-G081 |
| view.textDefault | Default Size | Standardgröße | textformat.size | — |  | — | action | VIEWS-G241, A11Y-G081 |
| view.showMenu | Show | Einblenden | eye | — |  | — | submenu | CMD-010, CMD-133 |
| view.navigationPane | Navigation Pane | Navigationsbereich | sidebar.left | ⌃⌘S · ⌥⌘S[H] |  | — | toggle | CMD-010, CMD-120, VIEW-080, PANE-001 |
| view.detailsPane | Details Pane / Details (command bar) | Detailbereich / Details (Befehlsleiste) | sidebar.right | ⌥⌘I · ⌥⇧⌘P[H] |  | Alt+Shift+P | toggle | CMD-018, CMD-122, CMD-306, VIEW-081, PANE-069, A11Y-G016 |
| view.previewPane | Preview Pane | Vorschaubereich | rectangle.righthalf.inset.filled | ⇧⌘P |  | Alt+P | toggle | CMD-121, CMD-304, VIEW-082, PANE-081, MAC-G011, A11Y-G016 |
| view.twoFolders | Two Folders | Zwei Ordner | rectangle.split.2x1 | ⌥⇧⌘S |  | — | toggle | TAB-083 |
| view.swapSides | Swap Sides | Seiten tauschen | arrow.left.arrow.right | — |  | — | action | TAB-083 |
| view.otherSide | Go to Other Side | Zur anderen Seite wechseln | arrow.left.arrow.right.square | ⌥⇧⌘O |  | — | action | TAB-083 |
| view.navigationPaneWider | Make Navigation Pane Wider | Navigationsbereich verbreitern | arrow.left.and.line.vertical.and.arrow.right | — |  | — (drag the splitter) | action | A11Y-G040, PANE-001 |
| view.navigationPaneNarrower | Make Navigation Pane Narrower | Navigationsbereich verschmälern | arrow.right.and.line.vertical.and.arrow.left | — |  | — (drag the splitter) | action | A11Y-G040, PANE-001 |
| view.sidePaneWider | Make Details Pane Wider / Make Preview Pane Wider | Detailbereich verbreitern / Vorschaubereich verbreitern | arrow.left.and.line.vertical.and.arrow.right | — |  | — (drag the splitter) | action | A11Y-G040, PANE-069, PANE-081 |
| view.sidePaneNarrower | Make Details Pane Narrower / Make Preview Pane Narrower | Detailbereich verschmälern / Vorschaubereich verschmälern | arrow.right.and.line.vertical.and.arrow.left | — |  | — (drag the splitter) | action | A11Y-G040, PANE-069, PANE-081 |
| view.statusBar | Status Bar / Hide Status Bar | Statusleiste / Statusleiste ausblenden | rectangle.bottomthird.inset.filled | ⌘/ |  | — | toggle | VIEW-087, VIEW-117, PANE-100 |
| view.commandBar | Command Bar / Hide Command Bar | Befehlsleiste / Befehlsleiste ausblenden | rectangle.topthird.inset.filled | ⌥⌘T |  | — | toggle | CMD-001, CMD-510 |
| view.alwaysShowTabBar | Always Show Tab Bar | Tableiste immer anzeigen | square.on.square | — | ⇧⌘T | — | toggle | TAB-001 |
| view.itemCheckBoxes | Item Check Boxes | Kontrollkästchen für Objekte | checkmark.square | — |  | — | toggle | CMD-128, VIEW-083, VIEW-119, VIEW-191, OPS-115 |
| view.fileNameExtensions | File Name Extensions | Dateinamenerweiterungen | textformat | — |  | — | toggle | CMD-129, VIEW-084, VIEW-108, VIEW-212 |
| view.hiddenItems | Hidden Items | Ausgeblendete Objekte | eye.slash | ⇧⌘. |  | — | toggle | CMD-130, VIEW-085, VIEW-106, VIEW-140, VIEW-212, DEV-121, DEV-164, SRCH-031 |
| view.protectedSystemFiles | Protected Operating System Files | Geschützte Systemdateien | lock.shield | — |  | — | toggle | CMD-130, VIEW-110 |
| view.hideSelected | Hide Selected Items / Unhide Selected Items | Ausgewählte Objekte ausblenden / Ausgewählte Objekte einblenden | eye.slash.circle | — |  | — | toggle | CMD-131, VIEW-086, DEV-164 |
| view.refresh | Refresh | Aktualisieren | arrow.clockwise | ⌘R · F5[H] | ⌥⌘R · F5[H] | F5, Ctrl+R | action | CMD-241, CMD-328, CMD-345, NAV-073, VIEW-203, PANE-037, PANE-066, SRCH-028, VIEWS-G261, TABS-G13, NAV-G023 |
| view.stop | Stop | Stoppen | xmark | ⌘.[L] · ⎋[L] |  | Esc | action | NAV-022, NAV-154, SRCH-020, VIEWS-G263 |
| view.viewOptions | Show View Options / Hide View Options | Darstellungsoptionen einblenden / Darstellungsoptionen ausblenden | slider.horizontal.3 | ⌘J |  | — | toggle | CMD-504, VIEWS-G240, VIEWS-G242, VIEWS-G243, VIEWS-G244, VIEWS-G245, VIEWS-G246, VIEWS-G247, VIEWS-G251, VIEWS-G252, VIEWS-G253 |
| view.customizeCommandBar | Customize Command Bar… | Befehlsleiste anpassen … | slider.horizontal.below.rectangle | — |  | — | action | CMD-001, CMD-048, OPS-122 |
| view.commandBarLabels | Command Bar Labels | Beschriftungen der Befehlsleiste | textformat.abc | — |  | — | dynamic list | CMD-001, CMD-048 |
| view.filterMenu | Filter | Filter | line.3.horizontal.decrease.circle | — |  | — | dynamic list | CMD-011, VIEW-060, VIEW-064, VIEW-065 |
| view.clearFilters | Clear All Filters | Alle Filter löschen | xmark.circle | — |  | — | action | VIEW-065, SRCH-097 |
| view.folderViewMenu | Folder View | Ordneransicht | folder.badge.gearshape | — |  | — | submenu | VIEW-070, VIEW-076, VIEW-077 |
| view.alwaysOpenInThisView | Always Open in This View | Immer in dieser Ansicht öffnen | pin.square | — |  | — | toggle | VIEWS-G248 |
| view.optimizeFolderFor | Optimize Folder For | Ordner optimieren für | wand.and.stars | — |  | — | dynamic list | CMD-240, VIEW-071, VIEW-072, VIEW-073, PANE-138 |
| view.applyToFolders | Apply to All Folders of This Type | Auf alle Ordner dieses Typs anwenden | square.stack.3d.down.right | — |  | — (Apply to Folders) | action | VIEW-074, VIEWS-G249 |
| view.applyToSubfolders | Apply to Subfolders | Auf Unterordner anwenden | arrow.down.right.circle | — |  | — | action | VIEW-073, VIEWS-G249 |
| view.resetFolder | Reset This Folder | Diesen Ordner zurücksetzen | arrow.counterclockwise | — |  | — | action | VIEW-075, VIEWS-G249 |
| view.resetAllFolders | Reset All Folders… | Alle Ordner zurücksetzen … | arrow.counterclockwise.circle | — |  | — (Reset Folders) | action | VIEW-075 |
| view.expandFolder | Expand Folder | Ordner erweitern | chevron.down | →[I] |  | — | action | VIEWS-G230, VIEWS-G231, VIEWS-G233, VIEWS-G236 |
| view.collapseFolder | Collapse Folder | Ordner reduzieren | chevron.right | ←[I] |  | — | action | VIEWS-G230, VIEWS-G231, VIEWS-G237 |
| view.expandAllSubfolders | Expand All Subfolders | Alle Unterordner erweitern | rectangle.expand.vertical | ⌥→[I] · ⌥-click on a disclosure triangle |  | — | action | VIEWS-G231, VIEWS-G232 |
| view.collapseAllFolders | Collapse All Folders | Alle Ordner reduzieren | rectangle.compress.vertical | ⌥←[I] |  | — | action | VIEWS-G231, VIEWS-G232, VIEWS-G237 |
| view.customizeHome | Customize Home… | Start anpassen … | house.circle | — |  | — | action | PANE-040, PANE-048, PANE-050, PANE-054 |
| view.galleryCollection | Collection | Sammlung | photo.stack | — |  | — | dynamic list | CMD-032, PANE-058 |
| view.manageCollection | Manage Collection… | Sammlung verwalten … | photo.stack.fill | — |  | — | action | PANE-058, PANE-059 |
| view.arrangeBy | Arrange By | Anordnen nach | square.stack | — |  | — | dynamic list | VIEW-059, DEV-110, SRCH-098 |
| view.statusBarFreeSpace | Show Free Space in Status Bar | Freien Speicher in der Statusleiste anzeigen | internaldrive | — |  | — | toggle | PANE-104 |
| view.statusBarZoomSlider | Show Zoom Slider in Status Bar | Zoomregler in der Statusleiste anzeigen | slider.horizontal.below.square.filled.and.square | — |  | — | toggle | PANE-061, PANE-104 |
| view.seeMore | See More | Mehr anzeigen | ellipsis.circle | — |  | — | submenu | CMD-012, SRCH-083, OPS-122 |
| sort.menu | Sort By / Sort (command bar) | Sortieren nach / Sortieren (Befehlsleiste) | arrow.up.arrow.down | — |  | — | submenu | CMD-009, CMD-124, CMD-244, VIEW-041 |
| sort.byName | Name | Name | textformat.abc | ⌃⌥⌘1 (VoiceOver-annotated) |  | — (header click) | toggle | CMD-009, VIEW-040, VIEW-041, VIEW-043, VIEW-044, VIEW-045, VIEW-046, VIEW-047 |
| sort.byDateModified | Date Modified | Änderungsdatum | calendar | ⌃⌥⌘2 | ⌃⌥⌘5 | — | toggle | CMD-009, VIEW-040, VIEW-041 |
| sort.byType | Type | Typ | doc | ⌃⌥⌘3 | ⌃⌥⌘2 | — | toggle | CMD-009, VIEW-040, VIEW-041 |
| sort.bySize | Size | Größe | ruler | ⌃⌥⌘4 | ⌃⌥⌘6 | — | toggle | CMD-009, VIEW-029, VIEW-040, VIEW-041 |
| sort.byDateCreated | Date Created | Erstelldatum | calendar.badge.plus | ⌃⌥⌘5 | — | — | toggle | CMD-009, VIEW-041 |
| sort.byTags | Tags | Tags | tag | ⌃⌥⌘6 | ⌃⌥⌘7 | — | toggle | CMD-009, VIEW-041, VIEW-210 |
| sort.byDateAdded | Date Added | Hinzugefügt am | calendar.badge.clock | ⌃⌥⌘7 | ⌃⌥⌘4 | — | toggle | VIEW-023, VIEW-041, VIEW-211 |
| sort.byDateAccessed | Date Accessed | Letzter Zugriff | clock | — |  | — | toggle | VIEW-023, VIEW-041 |
| sort.byDateLastOpened | Date Last Opened | Zuletzt geöffnet | clock.arrow.circlepath | — | ⌃⌥⌘3 | — | toggle | VIEW-023, VIEW-041 |
| sort.byColumn | %@ (column name) | %@ (Spaltenname) | list.bullet | — |  | — | dynamic list | CMD-009, VIEW-020, VIEW-041 |
| sort.more | More… | Weitere … | ellipsis | — |  | — | action | CMD-124, CMD-244, CMD-286 |
| sort.ascending | Ascending | Aufsteigend | arrow.up | — |  | — (header click) | toggle | CMD-009, VIEW-040 |
| sort.descending | Descending | Absteigend | arrow.down | — |  | — (header click again) | toggle | CMD-009, VIEW-040 |
| group.menu | Group By | Gruppieren nach | rectangle.3.group | — |  | — | submenu | CMD-125, CMD-244, VIEW-050, VIEW-057 |
| group.none | (None) | (Ohne) | rectangle | ⌃⌘0 |  | — | toggle | CMD-125, VIEW-050 |
| group.byName | Name | Name | textformat.abc | ⌃⌘1 |  | — | toggle | CMD-125, VIEW-050, VIEW-053 |
| group.byDateModified | Date Modified | Änderungsdatum | calendar | ⌃⌘2 | ⌃⌘5 | — | toggle | CMD-125, VIEW-050, VIEW-054, VIEW-058 |
| group.byType | Type | Typ | doc | ⌃⌘3 | ⌃⌘2 | — | toggle | CMD-125, VIEW-050, VIEW-056 |
| group.bySize | Size | Größe | ruler | ⌃⌘4 | ⌃⌘6 | — | toggle | CMD-125, VIEW-050, VIEW-055 |
| group.byDateCreated | Date Created | Erstelldatum | calendar.badge.plus | ⌃⌘5 | — | — | toggle | CMD-125, VIEW-050, VIEW-054 |
| group.byTags | Tags | Tags | tag | ⌃⌘6 | ⌃⌘7 | — | toggle | CMD-125, VIEW-050, VIEW-056 |
| group.byDateAdded | Date Added | Hinzugefügt am | calendar.badge.clock | ⌃⌘7 | ⌃⌘4 | — | toggle | VIEW-050, VIEW-054 |
| group.byDateAccessed | Date Accessed | Letzter Zugriff | clock | — |  | — | toggle | VIEW-050, VIEW-054 |
| group.byDateLastOpened | Date Last Opened | Zuletzt geöffnet | clock.arrow.circlepath | — | ⌃⌘3 | — | toggle | VIEW-050, VIEW-054 |
| group.byColumn | %@ (column name) | %@ (Spaltenname) | list.bullet | — |  | — | dynamic list | CMD-125, VIEW-050, VIEW-056 |
| group.more | More… | Weitere … | ellipsis | — |  | — | action | CMD-125, CMD-244, CMD-286 |
| group.ascending | Ascending | Aufsteigend | arrow.up | — |  | — | toggle | CMD-125 |
| group.descending | Descending | Absteigend | arrow.down | — |  | — | toggle | CMD-125 |
| group.collapse | Collapse Group / Expand Group | Gruppe reduzieren / Gruppe erweitern | chevron.down | ←/→ on a focused group header[I] · click on the chevron |  | ← / → | toggle | CMD-290, VIEW-051, VIEW-052, A11Y-G006 |
| group.collapseAll | Collapse All Groups | Alle Gruppen reduzieren | rectangle.compress.vertical | ⌃⌘← · ⌥-click on a chevron |  | Ctrl+Num − | action | CMD-290, CMD-361, VIEW-052, A11Y-G006 |
| group.expandAll | Expand All Groups | Alle Gruppen erweitern | rectangle.expand.vertical | ⌃⌘→ · ⌥-click on a chevron |  | Ctrl+Num + | action | CMD-290, CMD-361, VIEW-052 |
| group.selectAll | Select All in Group | Alle in der Gruppe auswählen | checkmark.circle | — (click on the group header) |  | click on the header | action | CMD-290, VIEW-051 |
| column.menu | Columns | Spalten | tablecells | — |  | — | submenu | CMD-126, CMD-504 |
| column.toggle | %@ (column name) | %@ (Spaltenname) | checkmark | — |  | — | dynamic list | CMD-126, CMD-285, VIEW-020, VIEW-021, VIEW-023, DEV-125 |
| column.sizeToFit | Size Column to Fit | Spaltenbreite anpassen | arrow.left.and.right | — (double-click the column divider) |  | double-click the divider | action | CMD-285, VIEW-025, VIEW-026 |
| column.sizeAllToFit | Size All Columns to Fit | Größe aller Spalten anpassen | arrow.left.and.right.square | ⌃+ · ⌃=[H] · ⌃ Num+ |  | Ctrl+Plus (Num +) | action | CMD-127, CMD-285, CMD-318, VIEW-026, MENUS-G4, MENUS-G13, A11Y-G044 |
| column.chooseDetails | Choose Details… / More… | Details auswählen … / Weitere … | checklist | — |  | — | action | CMD-126, CMD-286, VIEW-022, VIEWS-G240 |
| column.resetToDefault | Reset Columns to Default | Spalten zurücksetzen | arrow.counterclockwise | — |  | — | action | CMD-285, VIEW-020 |
| column.moveLeft | Move Column Left | Spalte nach links bewegen | arrow.left.square | — (drag the header) |  | drag the header | action | VIEW-024, A11Y-G043 |
| column.moveRight | Move Column Right | Spalte nach rechts bewegen | arrow.right.square | — (drag the header) |  | drag the header | action | VIEW-024, A11Y-G043 |
| column.filter | Filter “%@” | „%@“ filtern | line.3.horizontal.decrease | — (header ▾ on hover) |  | header ▾ | dynamic list | CMD-292, VIEW-060, VIEW-061, VIEW-062, VIEW-063, VIEW-064, SRCH-095, SRCH-096 |
| go.back | Back | Zurück | chevron.backward | ⌘[ · ⌘←[L] · ⌫[L] · mouse button 4 · swipe | ⌘[ · ⌘←[L] | Alt+←, Backspace, XButton1 | action | CMD-302, CMD-371, NAV-070, NAV-080, NAV-081, NAV-091, NAV-100, NAV-101, SRCH-007, MENUS-G5, SEARCH-G011 |
| go.forward | Forward | Vorwärts | chevron.forward | ⌘] · ⌘→[L] · mouse button 5 · swipe |  | Alt+→, XButton2 | action | CMD-305, CMD-371, NAV-071, NAV-100, NAV-101, MENUS-G5 |
| go.up | Up | Nach oben | arrow.up | ⌘↑[L] |  | Alt+↑ | action | CMD-307, NAV-002, NAV-072 |
| go.enclosingInNewTab | Enclosing Folder in New Tab | Übergeordneten Ordner in neuem Tab öffnen | arrow.up.square | ⌃⌘↑ |  | — | action | NAV-072, CMD-505 |
| go.history | History | Verlauf | clock | — (press and hold or right-click Back/Forward) |  | Recent locations ▾ | dynamic list | NAV-074, NAV-082, NAV-083, NAV-084, CMD-505 |
| go.recentFolders | Recent Folders | Benutzte Ordner | clock.arrow.circlepath | — |  | — | dynamic list | CMD-044, CMD-505, NAV-141 |
| go.clearRecentFolders | Clear Menu | Einträge löschen | clear | — |  | — | action | CMD-044, NAV-064 |
| go.frequentFolders | Frequent Folders | Häufig verwendete Ordner | chart.bar | — |  | — (jump list) | dynamic list | CMD-046, CMD-431, NAV-142, PANE-042 |
| go.pinnedFolders | Pinned Folders | Angeheftete Ordner | pin | — |  | — (jump list) | dynamic list | CMD-431, CMD-509, NAV-140, TAB-051 |
| go.home | Home | Start | house | ⌥⇧⌘H |  | — | action | PANE-003, PANE-040, NAV-076, NAV-120, CMD-378 |
| go.gallery | Gallery | Katalog | photo.on.rectangle | — |  | — | action | PANE-004, PANE-057, VIEW-016, DEV-117 |
| go.thisMac | This Mac | Dieser Mac | desktopcomputer | — | ⇧⌘C | — | action | PANE-007, DEV-001, NAV-076, CMD-378 |
| go.libraries | Libraries | Bibliotheken | books.vertical | — |  | — | action | PANE-011, DEV-107 |
| go.network | Network | Netzwerk | network | ⇧⌘K |  | — | action | PANE-009, DEV-041, CMD-378 |
| go.tags | Tags | Tags | tag | — |  | — | dynamic list | MAC-G020, SEARCH-G007 |
| go.trash | Trash | Papierkorb | trash | ⇧⌘B |  | — | action | PANE-012, DEV-094, CMD-505 |
| go.homeFolder | Home Folder | Benutzerordner | house.fill | ⇧⌘H |  | — | action | CMD-378, DEV-113, PANE-003 |
| go.desktop | Desktop | Schreibtisch | menubar.dock.rectangle | ⇧⌘D |  | — | action | CMD-378, DEV-113 |
| go.documents | Documents | Dokumente | doc | ⇧⌘O |  | — | action | CMD-378, DEV-113 |
| go.downloads | Downloads | Downloads | arrow.down.circle | ⌥⌘L |  | — | action | CMD-378, DEV-113 |
| go.pictures | Pictures | Bilder | photo | — |  | — | action | DEV-113 |
| go.music | Music | Musik | music.note | — |  | — | action | DEV-113 |
| go.movies | Movies | Filme | film | — |  | — | action | DEV-113 |
| go.applications | Applications | Programme | app | ⇧⌘A |  | — | action | CMD-378, DEV-114 |
| go.utilities | Utilities | Dienstprogramme | wrench.and.screwdriver | ⇧⌘U |  | — | action | CMD-378, DEV-114 |
| go.library | Library | Library | building.columns | ⇧⌘L |  | — | action | CMD-378, DEV-114, VIEWS-G250 |
| go.iCloudDrive | iCloud Drive | iCloud Drive | icloud | ⇧⌘I |  | — | action | CMD-378, NAV-009, DEV-061, DEV-114 |
| go.cloudStorage | Cloud Storage | Cloud-Speicher | externaldrive.badge.icloud | — |  | — | dynamic list | PANE-005, DEV-061 |
| go.recents | Recents | Zuletzt benutzt | clock | ⇧⌘F |  | — | action | CMD-378, PANE-046, DEV-114 |
| go.airDrop | AirDrop | AirDrop | dot.radiowaves.left.and.right | ⇧⌘R |  | — | action | CMD-378, DEV-114, DEV-139 |
| go.findCommandOrFolder | Find Command or Folder… | Befehl oder Ordner finden … | text.magnifyingglass | ⌥⌘P |  | — | action | PAL-001, PAL-002, PAL-003, PAL-004, PAL-005, PAL-006, PAL-007 |
| go.goToFolder | Go to Folder… | Gehe zum Ordner … | arrow.right.circle | ⇧⌘G |  | Alt+D, Win+R | action | CMD-300, CMD-378, CMD-432, NAV-030, NAV-040, NAV-041, NAV-042, NAV-043, NAV-051, DEV-050, DEV-118 |
| tab.new | New Tab | Neuer Tab | plus.rectangle.on.rectangle | ⌘T · middle-click on the empty tab strip |  | Ctrl+T | action | CMD-321, CMD-379, TAB-002, TAB-003, TAB-035, NAV-121 |
| tab.close | Close Tab | Tab schließen | xmark | ⌘W · middle-click on a tab |  | Ctrl+W, Ctrl+F4, middle-click | action | CMD-045, CMD-322, CMD-347, TAB-004, TAB-005, TAB-006, TAB-007 |
| tab.closeOthers | Close Other Tabs | Andere Tabs schließen | xmark.square | — (⌥-click on a tab's close button) |  | — | action | CMD-289, TAB-010 |
| tab.closeToRight | Close Tabs to the Right | Tabs rechts schließen | arrow.right.to.line | — |  | — | action | CMD-289, TAB-011 |
| tab.duplicate | Duplicate Tab | Tab duplizieren | square.on.square | — |  | — | action | CMD-289, CMD-376, TAB-009, NAV-083 |
| tab.reopenClosed | Reopen Closed Tab / Reopen Closed Window (top entry of the closed-items stack is a window) | Geschlossenen Tab wieder öffnen / Geschlossenes Fenster wieder öffnen | arrow.uturn.backward.square | ⇧⌘T | — | — | action | CMD-289, CMD-375, TAB-080 |
| tab.next | Show Next Tab | Nächsten Tab anzeigen | chevron.right.square | ⌃⇥ · ⇧⌘][H] |  | Ctrl+Tab | action | CMD-323, TAB-012, TAB-013, MENUS-G5, MENUS-G20 |
| tab.previous | Show Previous Tab | Vorherigen Tab anzeigen | chevron.left.square | ⌃⇧⇥ · ⇧⌘[[H] |  | Ctrl+Shift+Tab | action | CMD-320, TAB-013, MENUS-G5, MENUS-G23 |
| tab.selectMenu | Go to Tab | Gehe zu Tab | number.square | — |  | — | submenu | TAB-014 |
| tab.select1 | Tab 1 | Tab 1 | 1.square | ⌘1 | — | Ctrl+1 | action | CMD-317, TAB-014, MENUS-G7 |
| tab.select2 | Tab 2 | Tab 2 | 2.square | ⌘2 | — | Ctrl+2 | action | CMD-317, TAB-014 |
| tab.select3 | Tab 3 | Tab 3 | 3.square | ⌘3 | — | Ctrl+3 | action | CMD-317, TAB-014 |
| tab.select4 | Tab 4 | Tab 4 | 4.square | ⌘4 | — | Ctrl+4 | action | CMD-317, TAB-014 |
| tab.select5 | Tab 5 | Tab 5 | 5.square | ⌘5 | — | Ctrl+5 | action | CMD-317, TAB-014 |
| tab.select6 | Tab 6 | Tab 6 | 6.square | ⌘6 | — | Ctrl+6 | action | CMD-317, TAB-014 |
| tab.select7 | Tab 7 | Tab 7 | 7.square | ⌘7 | — | Ctrl+7 | action | CMD-317, TAB-014 |
| tab.select8 | Tab 8 | Tab 8 | 8.square | ⌘8 | — | Ctrl+8 | action | CMD-317, TAB-014 |
| tab.select9 | Tab 9 / Last Tab | Tab 9 / Letzter Tab | 9.square | ⌘9 | — | Ctrl+9 | action | CMD-317, TAB-014 |
| tab.moveToNewWindow | Move Tab to New Window | Tab in neues Fenster bewegen | macwindow.on.rectangle | — (drag the tab out) |  | drag the tab out | action | CMD-289, TAB-017, TAB-081 |
| tab.mergeAllWindows | Merge All Windows | Alle Fenster zusammenführen | rectangle.stack | — |  | — | action | TAB-018, TAB-081 |
| tab.moveLeft | Move Tab Left | Tab nach links bewegen | arrow.left.square | ⌃⇧PgUp |  | — (drag) | action | TAB-016, A11Y-G043 |
| tab.moveRight | Move Tab Right | Tab nach rechts bewegen | arrow.right.square | ⌃⇧PgDn |  | — (drag) | action | TAB-016, A11Y-G043 |
| window.minimize | Minimize | Im Dock ablegen | dock.arrow.down.rectangle | ⌘M |  | Win+↓ | action | TAB-054, CMD-507 |
| window.minimizeAll | Minimize All | Alle im Dock ablegen | dock.arrow.down.rectangle | ⌥⌘M [⌥] |  | Win+M | action | TAB-054, CMD-435 |
| window.zoom | Zoom | Zoomen | macwindow | — (double-click the empty tab strip, per system setting) |  | Win+↑ | action | TAB-026, TAB-054, CMD-438 |
| window.fullScreen | Enter Full Screen / Exit Full Screen | Vollbildmodus aktivieren / Vollbildmodus beenden | arrow.up.left.and.arrow.down.right | ⌃⌘F · fn F (system) |  | F11 | toggle | CMD-330, TAB-055, TABS-G7 |
| window.moveToMainDisplay | Move Window to Main Display | Fenster auf Hauptbildschirm bewegen | display | — |  | Win+Shift+← / → | action | TABS-G2, TABS-G5, TABS-G9 |
| window.gatherWindows | Gather Windows | Fenster sammeln | square.stack | — |  | — | action | TABS-G9, TABS-G2 |
| window.bringAllToFront | Bring All to Front | Alle nach vorne bringen | square.stack.3d.up | — |  | — | action | CMD-507, TAB-047 |
| window.windowList | %@ (window title) | %@ (Fenstertitel) | macwindow | — (system window list) |  | Alt+Tab | dynamic list | TAB-047, TAB-048, TAB-050, TABS-G18 |
| window.fileOperations | File Operations | Dateivorgänge | arrow.triangle.2.circlepath | — |  | — | toggle | OPS-041, OPS-042, OPS-043, OPS-044, OPS-045, A11Y-G012 |
| window.focusNextArea | Move Focus to Next Pane | Fokus in nächsten Bereich bewegen | arrow.right.to.line.compact | F6 · ⇥[L] (Keyboard navigation on) |  | F6, Tab | action | CMD-329, NAV-092, PANE-038, A11Y-G011, A11Y-G047, A11Y-G049, MENUS-G20 |
| window.focusPreviousArea | Move Focus to Previous Pane | Fokus in vorherigen Bereich bewegen | arrow.left.to.line.compact | ⇧F6 · ⇧⇥[L] |  | Shift+F6, Shift+Tab | action | CMD-329, NAV-092, A11Y-G047 |
| window.showContextMenu | Show Context Menu | Kontextmenü anzeigen | contextualmenu.and.cursorarrow | ⇧⌘M · ⇧F10[H] · ⌃↩ (system "Show contextual menu") · Menu key[L] |  | Shift+F10, Menu key | action | CMD-190, CMD-336, CMD-366, VIEW-192, TAB-008, NAV-017, A11Y-G045, MENUS-G16 |
| window.closeWindow | Close Window | Fenster schließen | xmark.rectangle | ⇧⌘W |  | Alt+F4 | action | CMD-045, CMD-348, TAB-045 |
| window.closeAll | Close All Windows | Alle Fenster schließen | xmark.rectangle.fill | ⌥⌘W ([⌥] of Close Tab) |  | — | action | CMD-045, TAB-046 |
| workspace.menu | Workspaces | Arbeitsbereiche | rectangle.stack | — |  | — | submenu | TAB-085 |
| workspace.saveTabs | Save Current Tabs | Aktuelle Tabs sichern | plus.rectangle.on.rectangle | — |  | — | action | TAB-085 |
| workspace.update | Update with Current Tabs | Mit aktuellen Tabs aktualisieren | arrow.triangle.2.circlepath | — |  | — | action | TAB-086 |
| workspace.select1 | Workspace 1 (the name of the workspace) | Arbeitsbereich 1 (der Name des Arbeitsbereichs) | 1.square | ⌥⇧⌘1 |  | — | action | TAB-085 |
| workspace.select2 | Workspace 2 (the name of the workspace) | Arbeitsbereich 2 (der Name des Arbeitsbereichs) | 2.square | ⌥⇧⌘2 |  | — | action | TAB-085 |
| workspace.select3 | Workspace 3 (the name of the workspace) | Arbeitsbereich 3 (der Name des Arbeitsbereichs) | 3.square | ⌥⇧⌘3 |  | — | action | TAB-085 |
| workspace.select4 | Workspace 4 (the name of the workspace) | Arbeitsbereich 4 (der Name des Arbeitsbereichs) | 4.square | ⌥⇧⌘4 |  | — | action | TAB-085 |
| workspace.select5 | Workspace 5 (the name of the workspace) | Arbeitsbereich 5 (der Name des Arbeitsbereichs) | 5.square | ⌥⇧⌘5 |  | — | action | TAB-085 |
| workspace.select6 | Workspace 6 (the name of the workspace) | Arbeitsbereich 6 (der Name des Arbeitsbereichs) | 6.square | ⌥⇧⌘6 |  | — | action | TAB-085 |
| workspace.select7 | Workspace 7 (the name of the workspace) | Arbeitsbereich 7 (der Name des Arbeitsbereichs) | 7.square | ⌥⇧⌘7 |  | — | action | TAB-085 |
| workspace.select8 | Workspace 8 (the name of the workspace) | Arbeitsbereich 8 (der Name des Arbeitsbereichs) | 8.square | ⌥⇧⌘8 |  | — | action | TAB-085 |
| workspace.select9 | Workspace 9 (the name of the workspace) | Arbeitsbereich 9 (der Name des Arbeitsbereichs) | 9.square | ⌥⇧⌘9 |  | — | action | TAB-085 |
| workspace.open | Open | Öffnen | rectangle.stack | — |  | — | action | TAB-085 |
| workspace.openInNewWindow | Open in New Window | In neuem Fenster öffnen | macwindow.on.rectangle | — |  | — | action | TAB-085 |
| workspace.rename | Rename Workspace | Arbeitsbereich umbenennen | pencil | — |  | — | action | TAB-086 |
| workspace.symbol | Symbol | Symbol | star.square | — |  | — | dynamic list | TAB-086 |
| workspace.moveUp | Move Workspace Up | Arbeitsbereich nach oben bewegen | arrow.up | — |  | — | action | TAB-086 |
| workspace.moveDown | Move Workspace Down | Arbeitsbereich nach unten bewegen | arrow.down | — |  | — | action | TAB-086 |
| workspace.delete | Delete Workspace… | Arbeitsbereich löschen … | trash | — |  | — | action | TAB-086 |
| address.edit | Edit Address | Adresse bearbeiten | character.cursor.ibeam | ⌘L · click on the empty address area |  | Ctrl+L, Alt+D | action | CMD-288, CMD-300, CMD-311, NAV-015, NAV-030, NAV-031, NAV-032, NAV-033, NAV-034, NAV-036, NAV-046, NAV-048, NAV-049, NAV-052 |
| address.showHistory | Show Address History | Adressverlauf anzeigen | chevron.down.circle | F4 · ⌥↓[A] |  | F4, Alt+↓ | action | CMD-327, NAV-060, NAV-062, NAV-063 |
| address.menu | Address Bar | Adressleiste | menubar.rectangle | — |  | — | submenu | CMD-288, NAV-017 |
| address.copyAddress | Copy Address | Adresse kopieren | doc.on.doc | — |  | — | action | CMD-288, NAV-017, NAV-018, OPS-015 |
| address.copyAddressAsText | Copy Address as Text | Adresse als Text kopieren | doc.plaintext | — |  | — | action | CMD-288, NAV-018 |
| address.pasteAndGo | Paste and Go | Einsetzen und öffnen | arrow.right.doc.on.clipboard | — |  | — | action | NAV-035 |
| address.clearHistory | Delete Address Bar History | Adressleistenverlauf löschen | clear | — |  | — (Delete history) | action | CMD-044, NAV-064, NAV-065 |
| search.menu | Find | Suchen | magnifyingglass | — |  | — | submenu | CMD-503 |
| search.find | Find… | Suchen … | magnifyingglass | ⌘F · F3[H] |  | Ctrl+F, Ctrl+E, F3 | action | CMD-310, CMD-326, SRCH-001, SRCH-002, SRCH-003, SRCH-005, SRCH-008, SRCH-009, SRCH-014, SRCH-107, SEARCH-G001, SEARCH-G003, SEARCH-G004, PANE-052, A11Y-G023 |
| search.findInThisMac | Find in This Mac | Auf diesem Mac suchen | desktopcomputer | ⌥⌘F |  | — | action | SRCH-012, SEARCH-G004 |
| search.findInCurrentFolder | Find in “%@” | In „%@“ suchen | folder | — |  | — | action | SRCH-010, SEARCH-G002, SEARCH-G004 |
| search.scopeMenu | Search In | Suchen in | scope | — |  | — | submenu | CMD-140, SRCH-074 |
| search.scopeThisMac | This Mac | Dieser Mac | desktopcomputer | — |  | — (This PC) | toggle | CMD-140, SRCH-012, SRCH-074 |
| search.scopeCurrentFolder | Current Folder | Aktueller Ordner | folder | — |  | — | toggle | CMD-140, SRCH-011, SRCH-074 |
| search.scopeAllSubfolders | All Subfolders | Alle Unterordner | folder.fill | — |  | — | toggle | CMD-140, SRCH-010, SRCH-074 |
| search.scopeShared | Shared | Geteilt | server.rack | — |  | — | toggle | SEARCH-G005, SRCH-016 |
| search.scopeCustom | Custom… | Benutzerdefiniert … | folder.badge.questionmark | — |  | — | toggle | CMD-140, SRCH-013 |
| search.searchAgainIn | Search Again In | Erneut suchen in | arrow.clockwise.circle | — |  | — | dynamic list | CMD-140, SRCH-013, SRCH-015, SRCH-074 |
| search.optionsMenu | Search Options | Suchoptionen | slider.horizontal.3 | — |  | — | submenu | CMD-029, CMD-141, SRCH-073, SRCH-082 |
| search.dateModified | Date Modified | Änderungsdatum | calendar | — |  | — | dynamic list | CMD-029, CMD-141, SRCH-053, SRCH-054, SRCH-075 |
| search.kind | Kind | Art | square.stack.3d.up | — |  | — | dynamic list | CMD-029, SRCH-051, SRCH-076 |
| search.size | Size | Größe | ruler | — |  | — | dynamic list | CMD-029, SRCH-052, SRCH-077 |
| search.otherProperties | Other Properties | Andere Eigenschaften | list.bullet | — |  | — | dynamic list | CMD-029, SRCH-041, SRCH-078 |
| search.advancedMenu | Advanced Options | Erweiterte Optionen | gearshape | — |  | — | submenu | CMD-142, SRCH-080 |
| search.includeFileContents | File Contents | Dateiinhalte | doc.text.magnifyingglass | — |  | — | toggle | CMD-142, SRCH-059, SRCH-066, SRCH-072, VIEW-138 |
| search.includeSystemFiles | System Files | Systemdateien | gearshape.2 | — |  | — | toggle | CMD-142, SRCH-067, SRCH-070, VIEW-135, VIEW-136 |
| search.includeZippedFolders | Zipped (Compressed) Folders | ZIP-komprimierte Ordner | doc.zipper | — |  | — | toggle | CMD-142, SRCH-017, SRCH-068, VIEW-137 |
| search.changeIndexedLocations | Change Indexed Locations… | Indizierte Orte ändern … | externaldrive.badge.checkmark | — |  | — | action | CMD-142, SRCH-069, SRCH-100, SRCH-102, SRCH-103 |
| search.recentSearches | Recent Searches | Letzte Suchvorgänge | clock.arrow.circlepath | — |  | — | dynamic list | CMD-142, SRCH-079, SRCH-084, SRCH-085, SRCH-087 |
| search.clearHistory | Clear Search History | Suchverlauf löschen | clear | — |  | — | action | CMD-142, SRCH-086 |
| search.save | Save Search… | Suche speichern … | square.and.arrow.down | ⌘S (search or tag view only) |  | — | action | CMD-029, CMD-142, SRCH-081, SRCH-089, SRCH-090, SRCH-091, SEARCH-G016 |
| search.copyLink | Copy Search Link | Suchlink kopieren | link | — |  | — | action | SRCH-092, SEARCH-G016 |
| search.syntaxHelp | Search Syntax… | Suchsyntax … | text.magnifyingglass | — |  | — | action | SRCH-040, SRCH-082 |
| search.close | Close Search | Suche schließen | xmark.circle | ⎋[S] (second ⎋) |  | Esc | action | CMD-143, SRCH-004, SRCH-030, SRCH-083 |
| search.inNewTab | Search in New Tab | In neuem Tab suchen | rectangle.badge.plus | ⌘↩[S] |  | — | action | SRCH-109, SEARCH-G017 |
| nav.menu | Navigation Pane | Navigationsbereich | sidebar.left | — |  | — | submenu | CMD-120, CMD-504 |
| nav.expandToCurrentFolder | Expand to Current Folder | Bis zum aktuellen Ordner erweitern | arrow.down.to.line | ⇧⌘E |  | Ctrl+Shift+E | action | CMD-316, NAV-130, PANE-021, VIEW-123, A11Y-G007 |
| nav.expandToOpenFolder | Expand to Open Folder | Zum geöffneten Ordner erweitern | arrow.triangle.branch | — |  | — | toggle | CMD-120, NAV-131, PANE-020, VIEW-123 |
| nav.showAllFolders | Show All Folders | Alle Ordner anzeigen | list.bullet.indent | — |  | — | toggle | CMD-120, PANE-013, VIEW-124 |
| nav.showLibraries | Show Libraries | Bibliotheken anzeigen | books.vertical | — |  | — | toggle | CMD-120, PANE-011, VIEW-125 |
| nav.showHome | Show Home | Start anzeigen | house | — |  | — | toggle | CMD-281, PANE-017 |
| nav.showGallery | Show Gallery | Katalog anzeigen | photo.on.rectangle | — |  | — | toggle | CMD-281, PANE-017 |
| nav.showThisMac | Show This Mac | „Dieser Mac“ anzeigen | desktopcomputer | — |  | — | toggle | PANE-017, VIEW-127 |
| nav.showNetwork | Show Network | Netzwerk anzeigen | network | — |  | — | toggle | CMD-281, PANE-017, VIEW-126 |
| nav.showServers | Show Servers | Server anzeigen | server.rack | — |  | — | toggle | SRV-001 |
| nav.showWorkspaces | Show Workspaces | Arbeitsbereiche anzeigen | rectangle.stack | — |  | — | toggle | TAB-085 |
| nav.showTags | Show Tags | Tags anzeigen | tag | — |  | — | toggle | MAC-G020 |
| nav.showTrash | Show Trash | Papierkorb anzeigen | trash | — |  | — | toggle | CMD-281, PANE-017 |
| nav.settings | Navigation Pane Settings… | Einstellungen für den Navigationsbereich … | gearshape | — |  | — | action | CMD-281, PANE-017, PANE-036 |
| nav.expand | Expand | Erweitern | chevron.down | →[N] · Num +[N] |  | →, Num + | action | CMD-333, CMD-360, PANE-018, PANE-022, PANE-023, A11Y-G007 |
| nav.collapse | Collapse | Reduzieren | chevron.right | ←[N] · Num −[N] |  | ←, Num − | action | CMD-332, CMD-360, PANE-022, PANE-023 |
| nav.expandAll | Expand All Below | Alle darunter erweitern | rectangle.expand.vertical | Num *[N] · ⌥→[N] · ⌥-click on a disclosure triangle |  | Num * | action | CMD-359, PANE-023 |
| nav.collapseAll | Collapse All Below | Alle darunter reduzieren | rectangle.compress.vertical | ⌥←[N] |  | — | action | PANE-023 |
| nav.movePinUp | Move Up | Nach oben verschieben | arrow.up.circle | — (drag the pin) |  | drag the pin | action | PANE-028, PANE-030, A11Y-G043 |
| nav.movePinDown | Move Down | Nach unten verschieben | arrow.down.circle | — (drag the pin) |  | drag the pin | action | PANE-028, PANE-030, A11Y-G043 |
| nav.resetDefaultPins | Restore Default Pinned Folders | Standardordner wieder anheften | pin.circle | — |  | — | action | PANE-006, PANE-030 |
| nav.moveSectionUp | Move Up | Nach oben bewegen | arrow.up | — (drag the heading) |  | — | action | PANE-169, A11Y-G043 |
| nav.moveSectionDown | Move Down | Nach unten bewegen | arrow.down | — (drag the heading) |  | — | action | PANE-169, A11Y-G043 |
| nav.resetSectionOrder | Restore Default Section Order | Standardreihenfolge der Abschnitte wiederherstellen | arrow.up.arrow.down.circle | — |  | — | action | PANE-169 |
| nav.importFinderFavorites | Import Finder Sidebar Favorites… | Favoriten der Finder-Seitenleiste importieren … | square.and.arrow.down.on.square | — |  | — | action | MAC-G030, MAC-G031 |
| nav.renameTag | Rename Tag… | Tag umbenennen … | tag | — |  | — | action | MAC-G022, MAC-G023, SEARCH-G014 |
| nav.deleteTag | Delete Tag… | Tag löschen … | tag.slash | — |  | — | action | MAC-G023, SEARCH-G014 |
| nav.tagColor | Tag Color | Tagfarbe | paintpalette | — |  | — | dynamic list | MAC-G022, SEARCH-G013 |
| nav.removeFromNavigationPane | Remove from Navigation Pane | Aus dem Navigationsbereich entfernen | minus.circle | — |  | — | action | MAC-G020, CMD-287 |
| share.share | Share… | Teilen … | square.and.arrow.up | — |  | — | action | CMD-007, CMD-019, CMD-100, CMD-228, CMD-246, DEV-138, PANE-074 |
| share.shareMenu | Share | Teilen | square.and.arrow.up | — |  | — | dynamic list | CMD-007, CMD-257, DEV-138 |
| share.airDrop | AirDrop | AirDrop | dot.radiowaves.left.and.right | — |  | — (Nearby sharing) | action | CMD-218, CMD-228, CMD-229, DEV-139, DEV-143 |
| share.email | Mail Recipient | E-Mail-Empfänger | envelope | — |  | — | action | CMD-101, CMD-216, DEV-141 |
| share.sendToMenu | Send To | Senden an | paperplane | — |  | — | submenu | CMD-209, OPS-020, DEV-120, DEV-142 |
| share.sendToCompressedFolder | Compressed (zipped) Folder | ZIP-komprimierter Ordner | doc.zipper | — |  | — | action | CMD-102, CMD-210, DEV-086 |
| share.sendToDesktop | Desktop (Create Alias) / Create Alias on Desktop | Schreibtisch (Alias erstellen) / Alias auf dem Schreibtisch erstellen | menubar.dock.rectangle | — |  | — | action | CMD-211, CMD-274 |
| share.sendToDocuments | Documents | Dokumente | doc | — |  | — | action | CMD-213 |
| share.sendToBluetooth | Bluetooth Device | Bluetooth-Gerät | wave.3.right | — ([⌥] of AirDrop in Send To) |  | — | action | CMD-218 |
| share.sendToVolume | %@ (volume name) | %@ (Volumename) | externaldrive | — |  | — | dynamic list | CMD-220 |
| share.sendToCustom | %@ (Send To entry) | %@ (Ziel) | folder | — |  | — | dynamic list | CMD-209, DEV-120 |
| share.customizeSendTo | Customize Send To… | „Senden an“ anpassen … | slider.horizontal.3 | — |  | — | action | CMD-209, DEV-120 |
| share.giveAccessMenu | Give Access To | Zugriff gewähren auf | person.2 | — |  | — | submenu | CMD-106, CMD-222, DEV-056 |
| share.removeAccess | Remove Access | Zugriff entfernen | person.2.slash | — |  | — | action | CMD-106, CMD-222 |
| share.specificPeople | Specific People… | Bestimmte Personen … | person.badge.plus | — |  | — | action | CMD-106, DEV-056, PANE-137 |
| share.advancedSharing | Advanced Sharing… | Erweiterte Freigabe … | person.2.badge.gearshape | — |  | — | action | CMD-107, CMD-222, DEV-056, PANE-137, PANE-152 |
| archive.compressToMenu | Compress To / Compress %lld Items To | Komprimieren in / %lld Objekte komprimieren in | doc.zipper | — |  | — | submenu | CMD-102, CMD-208 |
| archive.compressToZip | ZIP File / Compress to ZIP File | ZIP-Datei / In ZIP-Datei komprimieren | doc.zipper | — |  | — | action | CMD-102, CMD-208, CMD-210, DEV-086, DEV-089, DEV-091 |
| archive.compressTo7z | 7z File | 7z-Datei | doc.zipper | — |  | — | action | CMD-208, DEV-087 |
| archive.compressToTar | TAR File | TAR-Datei | doc.zipper | — |  | — | action | CMD-208, DEV-087 |
| archive.compressWithOptions | Additional Options… | Zusätzliche Optionen … | slider.horizontal.3 | — |  | — | action | CMD-208, DEV-088, DEV-092 |
| archive.extractAll | Extract All… | Alle extrahieren … | archivebox | — |  | — | action | CMD-022, CMD-164, CMD-233, DEV-083, DEV-085, DEV-090, DEV-093 |
| archive.extractHere | Extract Here | Hier extrahieren | archivebox.fill | — |  | — | action | DEV-084 |
| archive.extractToFolderNamed | Extract to “%@” | Nach „%@“ extrahieren | archivebox.circle | — |  | — | action | DEV-084 |
| archive.extractToMenu | Extract To | Extrahieren nach | archivebox | — |  | — | dynamic list | CMD-164, DEV-081 |
| archive.deleteFromArchive | Delete from Archive… | Aus dem Archiv löschen … | trash | — |  | Delete (inside a zip) | action | CMD-294, DEV-082 |
| archive.filenameEncoding | Filename Encoding | Dateinamencodierung | textformat.abc.dottedunderline | — |  | — | dynamic list | DEV-089 |
| image.menu | Image | Bild | photo | — |  | — | submenu | CMD-501 |
| image.rotateLeft | Rotate Left | Nach links drehen | rotate.left | — |  | — | action | CMD-021, CMD-144, CMD-232, DEV-145, PANE-065 |
| image.rotateRight | Rotate Right | Nach rechts drehen | rotate.right | — |  | — | action | CMD-021, CMD-144, CMD-232, DEV-145, PANE-065 |
| image.setDesktopPicture | Set as Desktop Picture | Als Schreibtischbild festlegen | photo.on.rectangle.angled | — |  | — | action | CMD-020, CMD-146, CMD-231, DEV-144 |
| image.convert | Convert Image… | Bild konvertieren … | arrow.triangle.2.circlepath.circle | — |  | — | action | CMD-257 |
| image.createPDF | Create PDF | PDF erstellen | doc.richtext.fill | — |  | — | action | CMD-257 |
| image.removeBackground | Remove Background | Hintergrund entfernen | person.crop.rectangle | — |  | — | action | CMD-030, DEV-134 |
| image.blurBackground | Blur Background | Hintergrund weichzeichnen | drop | — |  | — | action | CMD-030, DEV-132 |
| image.eraseObjects | Erase Objects in Photos… | Objekte in Fotos entfernen … | eraser.line.dashed | — |  | — (Erase objects) | action | CMD-030, DEV-133 |
| image.visualLookUp | Visual Look Up | Visuelles Nachschlagen | viewfinder | — |  | — (Visual search with Bing) | action | CMD-030, DEV-131 |
| image.addPhonePhotos | Add Phone Photos… | Telefonfotos hinzufügen … | iphone | — |  | — | action | CMD-032, PANE-064 |
| image.importFromDevice | Import from iPhone or iPad | Von iPhone oder iPad importieren | iphone.and.arrow.forward | — (system Continuity Camera items) |  | — | dynamic list | CMD-032, CMD-257, PANE-064 |
| media.menu | Media | Medien | play.circle | — |  | — | submenu | CMD-148, CMD-149 |
| media.play | Play | Wiedergeben | play.fill | — |  | — | action | CMD-148, CMD-149, CMD-255, DEV-149 |
| media.playAll | Play All | Alle wiedergeben | play.circle | — |  | — | action | CMD-148, CMD-149 |
| media.playOnAirPlay | Play on AirPlay Device… | Auf AirPlay-Gerät wiedergeben … | airplayvideo | — |  | — (Cast to device) | action | CMD-147, DEV-148 |
| media.addToMusicPlaylist | Add to Music Playlist… | Zur Musik-Playlist hinzufügen … | music.note.list | — |  | — | action | CMD-148 |
| media.slideShow | Slide Show | Diashow | play.rectangle | ⌥⌘Y |  | — | action | CMD-145, DEV-146, MAC-G006 |
| drive.menu | Drive | Laufwerk | externaldrive | — |  | — | submenu | CMD-506 |
| drive.eject | Eject / Eject “%@” | Auswerfen / „%@“ auswerfen | eject | ⌘E · ⏏ button in the navigation pane |  | — | action | CMD-027, CMD-162, CMD-239, PANE-008, PANE-031, DEV-009, DEV-014, DEV-036, DEV-040, DEV-048, DEVICES-G7, DEVICES-G10 |
| drive.ejectAll | Eject All | Alle auswerfen | eject.circle | ⌥⇧⌘E (normal item below Eject, **not** an `[⌥]` alternate: `⌥⌘E` is the global `app.globalNewWindow`, which the system takes first, D-05) |  | — | action | DEV-015, DEVICES-G7 |
| drive.ejectForWindows | Eject for Windows | Für Windows auswerfen | eject.circle.fill | — ([⌥] of Eject in context menus) |  | — | action | DEVICES-G12 |
| drive.mount | Mount | Aktivieren | externaldrive.badge.plus | — |  | Enter (ISO default verb) | action | CMD-026, CMD-173, CMD-234, CMD-282, DEV-033, DEV-034, DEV-035 |
| drive.diskImageMenu | Disk Image | Image | opticaldiscdrive | — |  | — | submenu | CMD-506 |
| drive.verifyImage | Verify | Überprüfen | checkmark.shield | — |  | — | action | CMD-173, CMD-282 |
| drive.burnImage | Burn Disc Image… | Image brennen … | flame | — |  | — | action | CMD-173, CMD-234, DEV-037 |
| drive.newDiskImageFromFolder | New Disk Image from “%@”… | Neues Image aus „%@“ … | internaldrive | — |  | — | action | DEV-039 |
| drive.burnToDisc | Burn to Disc… | Auf Disc brennen … | opticaldisc | — |  | — | action | CMD-103, DEV-038 |
| drive.finishBurning | Finish Burning | Brennen abschließen | opticaldisc.fill | — |  | — | action | CMD-163, DEV-038 |
| drive.eraseDisc | Erase Disc… | Disc löschen … | opticaldisc | — |  | — | action | CMD-163, DEV-038, DEV-040 |
| drive.format | Format… | Formatieren … | externaldrive.badge.xmark | — |  | — | action | CMD-160, CMD-239, PANE-031, DEV-011, DEV-017 |
| drive.encrypt | Encrypt “%@”… | „%@“ verschlüsseln … | lock | — |  | — (Turn on BitLocker) | action | CMD-157, CMD-239, DEV-024 |
| drive.decrypt | Decrypt “%@”… | „%@“ entschlüsseln … | lock.open | — |  | — | action | CMD-157, DEV-024 |
| drive.unlock | Unlock “%@”… | „%@“ entsperren … | lock.open.fill | — |  | — | action | DEV-024 |
| drive.changePassword | Change Password… | Passwort ändern … | key | — |  | — | action | DEV-024 |
| drive.firstAid | Check for Errors… | Auf Fehler überprüfen … | stethoscope | — |  | — | action | CMD-274, DEV-019, PANE-147 |
| drive.cleanUp | Clean Up… | Bereinigen … | sparkles | — |  | — (Disk Cleanup) | action | CMD-159, DEV-021, PANE-145 |
| drive.openAutoPlay | Open AutoPlay… | Automatische Wiedergabe öffnen … | play.square | — |  | — | action | CMD-161, CMD-239, DEV-025, DEV-027 |
| drive.importPictures | Import Pictures and Videos… | Bilder und Videos importieren … | photo.on.rectangle.angled | — |  | — | action | DEV-028, DEV-029, DEV-030, DEV-031 |
| network.menu | Network | Netzwerk | network | — |  | — | submenu | CMD-156, CMD-506 |
| network.connectToServer | Connect to Server… | Mit Server verbinden … | server.rack | ⌘K |  | — | action | CMD-031, CMD-150, NAV-049, PANE-032, DEV-043, DEV-044, DEV-050, DEV-051, DEVICES-G5 |
| network.mapNetworkDrive | Map Network Drive… | Netzlaufwerk verbinden … | externaldrive.connected.to.line.below | — |  | — (See more ▸ Map network drive) | action | CMD-072, CMD-150, CMD-238, PANE-032, PANE-033, DEV-044, DEV-045, DEV-046, DEV-047 |
| network.disconnectNetworkDrive | Disconnect Network Drive… | Netzlaufwerk trennen … | externaldrive.badge.minus | — |  | — | action | CMD-151, CMD-238, DEV-048, DEV-052 |
| network.addNetworkLocation | Add a Network Location… | Netzwerkadresse hinzufügen … | plus.rectangle.on.folder | — |  | — | action | CMD-152, DEV-049 |
| network.removeNetworkLocation | Remove Network Location | Netzwerkadresse entfernen | minus.rectangle | — |  | — | action | CMD-152, DEV-049 |
| network.disconnect | Disconnect | Trennen | eject | — (⌘E also unmounts via drive.eject) |  | — | action | CMD-238, CMD-276, DEV-048, DEVICES-G1 |
| network.connectAs | Connect As… | Verbinden als … | person.crop.circle | — |  | — | action | CMD-276, DEV-046, DEVICES-G1 |
| network.forgetPassword | Forget Password… | Gespeichertes Passwort entfernen … | lock.slash | — |  | — | action | DEV-046 |
| network.shareScreen | Share Screen… | Bildschirm teilen … | rectangle.on.rectangle | — |  | — | action | CMD-276, DEVICES-G1, DEVICES-G2, DEVICES-G4 |
| network.remoteDesktop | Remote Desktop… | Remotedesktopverbindung … | display | — |  | — (Connect with Remote Desktop Connection) | action | CMD-156, DEVICES-G3, DEVICES-G4, DEVICES-G5 |
| network.connectSSH | Connect with SSH… | Mit SSH verbinden … | terminal | — |  | — | action | DEVICES-G4 |
| network.openDeviceWebpage | Open Device Webpage | Gerätewebseite öffnen | safari | — |  | — (View device webpage) | action | CMD-156, CMD-276, DEV-057 |
| network.copyServerAddress | Copy Server Address | Serveradresse kopieren | doc.on.doc | — |  | — | action | CMD-276 |
| network.reconnectAtLogin | Reconnect at Login | Verbindung bei Anmeldung wiederherstellen | arrow.clockwise.circle | — |  | — | toggle | CMD-150, CMD-276, DEV-045 |
| network.settings | Network Settings… | Netzwerkeinstellungen … | network | — |  | — (Network and Sharing Center) | action | CMD-156, CMD-276, PANE-163, DEV-042, DEV-201 |
| server.menu | Servers | Server | server.rack | — |  | — | submenu | SRV-001 |
| server.showAll | Show All Servers | Alle Server zeigen | list.bullet.rectangle | — |  | — | action | SRV-004 |
| server.new | New Server… | Neuer Server … | plus | — |  | — | action | SRV-006 |
| server.newGroup | New Server Group… | Neue Servergruppe … | folder.badge.plus | — |  | — | action | SRV-002 |
| server.add | Add to Servers… | Zu den Servern hinzufügen … | plus.square.on.square | — |  | — | action | SRV-009 |
| server.importSSH | Import from SSH Configuration… | Aus SSH-Konfiguration importieren … | square.and.arrow.down | — |  | — | action | SRV-009 |
| server.open | Connect / Open | Verbinden / Öffnen | arrow.up.forward.app | — |  | — | action | SRV-003 |
| server.connect | Connect Using | Verbinden über | point.3.connected.trianglepath.dotted | — |  | — | submenu | SRV-003, SRV-005 |
| server.openInNewTab | Connect in New Tab / Open in New Tab | In neuem Tab verbinden / In neuem Tab öffnen | plus.rectangle.on.rectangle | — |  | — | action | SRV-003 |
| server.checkAgain | Check Again | Erneut prüfen | arrow.clockwise | — |  | — | action | SRV-008 |
| server.disconnect | Disconnect | Trennen | eject | — |  | — | action | SRV-003 |
| server.copyAddress | Copy Address | Adresse kopieren | doc.on.doc | — |  | — | action | SRV-003 |
| server.edit | Edit Server… | Server bearbeiten … | pencil | — |  | — | action | SRV-006 |
| server.duplicate | Duplicate Server | Server duplizieren | plus.square.on.square | — |  | — | action | SRV-006 |
| server.rename | Rename | Umbenennen | character.cursor.ibeam | — |  | — | action | SRV-002 |
| server.makeDefault | Use as Default | Als Standard verwenden | star | — |  | — | action | SRV-005 |
| server.moveUp | Move Up | Nach oben bewegen | arrow.up | — |  | — | action | SRV-002 |
| server.moveDown | Move Down | Nach unten bewegen | arrow.down | — |  | — | action | SRV-002 |
| server.remove | Remove… | Entfernen … | trash | — |  | — | action | SRV-002 |
| trash.empty | Empty Trash… | Papierkorb entleeren … | xmark.bin | ⇧⌘⌫ |  | — | action | CMD-023, CMD-165, CMD-247, PANE-012, PANE-034, DEV-100, DEV-106 |
| trash.emptyVolume | Empty Trash on This Volume… / Empty Trash on “%@”… | Papierkorb auf diesem Volume entleeren … / Papierkorb auf „%@“ entleeren … | xmark.bin.circle | — |  | — | action | DEV-100, DEVICES-G7 |
| trash.restore | Restore / Restore Selected Items / Restore %lld Items | Wiederherstellen / Ausgewählte Objekte wiederherstellen / %lld Objekte wiederherstellen | arrow.uturn.left.circle | — | ⌘⌫ [Tr] | — | action | CMD-024, CMD-165, CMD-248, CMD-284, DEV-099, DEVICES-G8, DEVICES-G11 |
| trash.restoreAll | Restore All Items | Alle Objekte wiederherstellen | arrow.uturn.left.circle.fill | — |  | — | action | CMD-024, CMD-165, DEV-099 |
| trash.restoreTo | Restore To… | Wiederherstellen nach … | arrow.uturn.left.square | — |  | — (Cut + Paste) | action | CMD-284 |
| trash.settings | Trash Settings… | Papierkorbeinstellungen … | gearshape | — |  | — (Recycle Bin Properties) | action | CMD-025, OPS-079, PANE-160, DEV-101, DEV-102, DEV-103 |
| trash.showDeleteConfirmation | Show Delete Confirmation | Löschbestätigung anzeigen | exclamationmark.bubble | — |  | — (Show recycle confirmation) | toggle | CMD-068, OPS-077, DEV-096 |
| cloud.menu | Cloud Files | Cloud-Dateien | icloud | — |  | — | submenu | CMD-236 |
| cloud.providerMenu | %@ (provider name) | %@ (Anbietername) | icloud | — |  | — (OneDrive ▸) | dynamic list | CMD-236, PANE-035, DEV-071 |
| cloud.downloadNow | Download Now | Jetzt laden | icloud.and.arrow.down | — |  | — | action | CMD-236, DEV-062, DEV-066, DEV-067, DEV-074 |
| cloud.keepOnDevice | Always Keep on This Device | Immer auf diesem Gerät beibehalten | checkmark.icloud | — |  | — | toggle | CMD-236, DEV-064 |
| cloud.freeUpSpace | Free Up Space | Speicherplatz freigeben | icloud.slash | — |  | — | action | CMD-236, DEV-065 |
| cloud.freeUpSpaceInCloud | Free Up Space in Cloud… / Free Up Space in %@… | Speicherplatz in der Cloud freigeben … / Speicherplatz in %@ freigeben … | icloud.slash | — |  | — | action | DEV-212 |
| cloud.pauseSync | Pause Syncing / Resume Syncing | Synchronisierung anhalten / Synchronisierung fortsetzen | pause.circle | — |  | — | toggle | DEV-069 |
| cloud.excludeFromSync | Don't Sync This Item | Dieses Objekt nicht synchronisieren | nosign | — |  | — | toggle | DEV-073 |
| cloud.resolveConflicts | Resolve Conflicts… | Konflikte lösen … | exclamationmark.icloud | — |  | — | action | DEV-068 |
| cloud.openProviderApp | Open %@ | %@ öffnen | arrow.up.forward.app | — |  | — | action | PANE-035, DEV-071 |
| cloud.iCloudSettings | iCloud Settings… | iCloud-Einstellungen … | gearshape | — |  | — | action | PANE-035, DEV-072, DEV-075 |
| tools.openInTerminal | Open in Terminal | Im Terminal öffnen | terminal | — (suggested ⌃⇧⌘T) |  | — | action | CMD-028, CMD-041, CMD-250, NAV-047, NAV-077, DEV-128, MENUS-G23 |
| tools.openInTerminalTab | Open in Terminal (New Tab) | Im Terminal öffnen (neuer Tab) | terminal.fill | — ([⌥] of Open in Terminal) |  | — | action | CMD-028, CMD-192, MAC-G091 |
| tools.analyzeDiskSpace | Analyze Disk Space | Speicherplatz analysieren | chart.pie | — |  | — | action | DEV-206, DEV-207, DEV-208 |
| tools.runInTerminal | Run in Terminal | Im Terminal ausführen | chevron.left.forwardslash.chevron.right | — |  | — | action | CMD-172, CMD-254, DEV-190 |
| tools.runInTerminalAsAdmin | Run in Terminal as Administrator | Im Terminal als Administrator ausführen | person.badge.key | — |  | — (Run as administrator) | action | CMD-172, CMD-235 |
| tools.installFont | Install Font | Schrift installieren | textformat | — |  | — | action | CMD-253 |
| tools.installFontForAllUsers | Install Font for All Users… | Schrift für alle Benutzer installieren … | textformat.alt | — |  | — | action | CMD-253 |
| tools.checkSecurity | Check Security… | Sicherheit prüfen … | checkmark.shield | — |  | — (Scan with Microsoft Defender…) | action | CMD-227, DEV-169, DEV-170, MAC-G010, PANE-118 |
| tools.openUsingRosetta | Open Using Rosetta | Mit Rosetta öffnen | cpu | — |  | — | action | CMD-172, CMD-278 |
| tools.addToDock | Add to Dock | Zum Dock hinzufügen | dock.rectangle | — |  | — (Pin to taskbar / Start) | action | CMD-171, CMD-223, CMD-224, DEV-151 |
| tools.uninstallApp | Uninstall “%@”… | „%@“ deinstallieren … | trash.square | — |  | — | action | CMD-155, DEV-190 |
| tools.intelligenceMenu | AI Actions | KI-Aktionen | sparkles | — |  | — | submenu | CMD-030, CMD-249, DEV-130, DEV-137 |
| tools.summarize | Summarize | Zusammenfassen | text.alignleft | — |  | — | action | CMD-030, DEV-135, PANE-055 |
| tools.createFAQ | Create FAQ | FAQ erstellen | questionmark.bubble | — |  | — | action | CMD-030 |
| tools.askAboutFile | Ask About This File… | Zu dieser Datei fragen … | bubble.left.and.text.bubble.right | — |  | — (Ask Copilot) | action | DEV-136 |
| tools.quickActions | Quick Actions | Schnellaktionen | bolt | — |  | — | dynamic list | CMD-195, PANE-065, DEV-194 |
| tools.customActions | Custom Actions | Eigene Aktionen | hammer | — |  | — | dynamic list | CMD-195 |
| tools.editCustomActions | Edit Custom Actions… | Eigene Aktionen bearbeiten … | hammer.circle | — |  | — | action | CMD-195, CMD-194 |
| tools.folderActionsSetup | Folder Actions Setup… | Ordneraktionen konfigurieren … | folder.badge.gearshape | — |  | — | action | MAC-G090 |
| tools.automaticRules | Automatic Rules | Automatische Regeln | wand.and.sparkles | — |  | — | action | RULE-001 |
| tools.createRuleForFolder | Create Rule for This Folder… | Regel für diesen Ordner erstellen … | wand.and.sparkles | — |  | — | action | RULE-003 |
| tools.librariesMenu | Libraries | Bibliotheken | books.vertical | — |  | — | submenu | CMD-506 |
| tools.newLibrary | New Library… | Neue Bibliothek … | books.vertical.fill | — |  | — (New ▸ Library) | action | CMD-002, CMD-214, DEV-111 |
| tools.manageLibrary | Manage Library… | Bibliothek verwalten … | slider.horizontal.3 | — |  | — | action | CMD-166, PANE-164, DEV-108 |
| tools.setSaveLocation | Set Save Location | Speicherort festlegen | tray.and.arrow.down | — |  | — | dynamic list | CMD-167, DEV-112 |
| tools.optimizeLibraryFor | Optimize Library For | Bibliothek optimieren für | wand.and.stars | — |  | — | dynamic list | CMD-168 |
| tools.libraryShowInNavigationPane | Show in Navigation Pane | Im Navigationsbereich anzeigen | sidebar.left | — |  | — (Don't show in navigation pane) | toggle | CMD-169, CMD-287 |
| tools.changeLibraryIcon | Change Icon… | Symbol ändern … | photo | — |  | — | action | CMD-169 |
| tools.restoreLibrarySettings | Restore Library Settings | Bibliothekseinstellungen wiederherstellen | arrow.counterclockwise | — |  | — | action | CMD-169 |
| tools.deleteLibrary | Delete Library… | Bibliothek löschen … | books.vertical.circle | — |  | — (Delete) | action | DEV-111 |
| tools.restoreDefaultLibraries | Restore Default Libraries | Standardbibliotheken wiederherstellen | arrow.counterclockwise.circle | — |  | — | action | DEV-107, DEV-111 |
| tools.systemMenu | System | System | gearshape.2 | — |  | — | submenu | CMD-155 |
| tools.systemSettings | System Settings… | Systemeinstellungen … | gearshape | — |  | Win+I (system) | action | CMD-155, DEV-008 |
| tools.aboutThisMac | About This Mac | Über diesen Mac | info.circle | — |  | Win+Pause (system) | action | CMD-155, CMD-441, PANE-162, DEV-008 |
| tools.diskUtility | Disk Utility | Festplattendienstprogramm | stethoscope | — |  | — (Manage) | action | CMD-155, DEV-008, DEV-011 |
| tools.activityMonitor | Activity Monitor | Aktivitätsanzeige | waveform.path.ecg | — |  | — | action | CMD-155 |
| tools.printersAndScanners | Printers & Scanners… | Drucker & Scanner … | printer | — |  | — (Add devices and printers) | action | CMD-156 |
| tools.sharingSettings | Sharing Settings… | Einstellungen für „Teilen“ … | person.2.circle | — |  | — | action | CMD-106, DEV-056 |
| tools.storageSettings | Storage Settings… | Speichereinstellungen … | internaldrive | — |  | — (Storage Sense) | action | CMD-159, DEV-021, DEV-077 |
| tools.defaultApps | Default Apps… | Standard-Apps … | app.badge | — |  | — (Settings ▸ Apps ▸ Default apps) | action | DEV-188 |
| tools.clearHistory | Clear History… | Verlauf löschen … | clock.badge.xmark | — |  | — (Clear File Explorer history) | action | CMD-044, VIEW-093, VIEW-094, VIEW-096, PANE-050, PANE-051 |
| compare.menu | Compare | Vergleichen | square.split.2x1 | — |  | — | submenu | CMP-011 |
| compare.selection | Compare Selected Items / Compare (context menu) | Ausgewählte Objekte vergleichen / Vergleichen (Kontextmenü) | square.split.2x1 | — |  | — | action | CMP-011 |
| compare.withRemembered | Compare with Remembered Item (Compare with “%@”) | Mit gemerktem Objekt vergleichen (Mit „%@“ vergleichen) | square.split.2x1 | — |  | — | action | CMP-011 |
| compare.remember | Remember for Comparison | Für Vergleich merken | pin.square | — |  | — | action | CMP-011 |
| compare.withTab | Compare with Tab | Mit Tab vergleichen | rectangle.split.2x1.fill | — |  | — | dynamic list | CMP-011 |
| compare.copyToLeft | Copy to Left Side / Copy to Left (command bar) | Auf die linke Seite kopieren / Nach links kopieren (Befehlsleiste) | arrow.left.square | ⌥⌘←[L] |  | — | action | CMP-008, CMP-012 |
| compare.copyToRight | Copy to Right Side / Copy to Right (command bar) | Auf die rechte Seite kopieren / Nach rechts kopieren (Befehlsleiste) | arrow.right.square | ⌥⌘→[L] |  | — | action | CMP-008, CMP-012 |
| compare.previousDifference | Previous Difference | Vorheriger Unterschied | arrow.up | ⌥⌘↑[L] |  | — | action | CMP-012 |
| compare.nextDifference | Next Difference / Difference (command bar) | Nächster Unterschied / Unterschied (Befehlsleiste) | arrow.down | ⌥⌘↓[L] |  | — | action | CMP-012 |
| compare.swapSides | Swap Compared Sides | Verglichene Seiten tauschen | arrow.left.arrow.right | — |  | — | action | CMP-001 |
| compare.optionsMenu | Comparison Options / Options (command bar) | Vergleichsoptionen / Optionen (Befehlsleiste) | slider.horizontal.3 | — |  | — | submenu | CMP-007 |
| compare.ignoreWhitespace | Ignore White Space | Leerraum ignorieren | space | — |  | — | toggle | CMP-007 |
| compare.ignoreCase | Ignore Case | Groß-/Kleinschreibung ignorieren | textformat | — |  | — | toggle | CMP-007 |
| compare.ignoreLineEndings | Ignore Line Endings | Zeilenenden ignorieren | return | — |  | — | toggle | CMP-007 |
| compare.includeHiddenItems | Compare Hidden Items | Ausgeblendete Objekte vergleichen | eye | — |  | — | toggle | CMP-007 |
| help.macExplorerHelp | MacExplorer Help | MacExplorer-Hilfe | questionmark.circle | ⌘? · F1[H] |  | F1 | action | CMD-043, CMD-356, CMD-508, MAC-G084, MENUS-G6, A11Y-G141 |
| help.keyboardShortcuts | Keyboard Shortcuts | Tastaturkurzbefehle | keyboard | — |  | — | action | CMD-508, NAV-090, MENUS-G2, MENUS-G12 |
| help.shortcutDiagnostics | Shortcut Diagnostics… | Kurzbefehl-Diagnose … | keyboard.badge.ellipsis | — |  | — | action | MENUS-G3, MENUS-G14, MENUS-G15 |
| help.comingFromWindows | Coming from Windows | Umstieg von Windows | arrow.left.arrow.right | — |  | — | action | CMD-049, CMD-358, CMD-508, MENUS-G5, MENUS-G21 |
| help.whatsNew | What's New in MacExplorer | Neu in MacExplorer | sparkles | — |  | — | action | CMD-508 |
| help.setUp | Set Up MacExplorer… | MacExplorer einrichten … | checklist | — |  | — | action | NAV-151, DEV-192, DEV-199, DEV-200, DEV-201 |
| help.collectDiagnostics | Collect Diagnostics… | Diagnosedaten sammeln … | stethoscope | — |  | — | action | MAC-G071, MAC-G072 |
| debug.renderSnapshot | Render Window Snapshot | Fenster-Schnappschuss rendern | camera.viewfinder | — |  | — | action | plan §4.7 |
| debug.dumpModelState | Dump Model State | Modellzustand ausgeben | doc.text.magnifyingglass | — |  | — | action | plan §4.7 |
| debug.performanceHUD | Performance HUD | Leistungsanzeige | gauge | — |  | — | toggle | VIEWS-G285 |
| debug.resetAllSettings | Reset All Settings… | Alle Einstellungen zurücksetzen … | arrow.counterclockwise | — |  | — | action | MAC-G073, MAC-G074 |

Catalog notes:

- Dialog-internal buttons (conflict dialog, Properties tabs, Settings panes, wizards) are not commands; their keys are in §3.3.
- `file.moveToTrash` and `file.deletePermanently` change meaning **by location**, not by binding: in the Trash, the Windows preset routes `⌘⌫`/`⌦` to `file.deletePermanently` (with confirmation, CMD-284); the Finder preset routes `⌘⌫` to `trash.restore` (Put Back). Outside the Trash `⌘⌫` always moves to the Trash, whatever `keyboard.deleteKeyAction` says (D-07).
- **Confirmations (D-10).** `file.deletePermanently`, `trash.empty` and every other permanent deletion always confirm; there is no "without confirmation" variant (Finder's `⌥⇧⌘⌫` *Empty Trash* is not provided and the chord stays unbound). `file.moveToTrash` confirms only while `files.confirmTrash` is on (default off, Windows 11), which `trash.showDeleteConfirmation` toggles. `tools.clearHistory` and every *Restore Defaults* (Settings tabs, command bar customization) ask for confirmation although Windows applies them immediately.
- **Toggle defaults fixed by the decision log.** `view.fileNameExtensions` is on (extensions shown, D-08). Sorting keeps folders above files in both directions while `view.keepFoldersOnTop` is on (default); `sort.descending` then reverses only the order inside the folder block and inside the file block. Off reproduces Windows exactly: folders first when ascending, **last** when descending (VIEW-044, D-01).
- **Sizes and buckets (D-02, D-04, D-27).** Every size string produced for a command surface (status bar, tooltips, infotips, Properties, dialogs) follows `view.sizeUnits` (`binary` default, 1 KB = 1024 B; `decimal`); the Size column additionally follows `view.sizeColumnFormat` (`adaptive` default, "12.3 MB"; `alwaysKB` = classic Windows). The size buckets of `group.bySize`, `column.filter` on Size and `search.size` are those of Appendix C §C.3.2, with its exact byte boundaries and labels. `group.byName` and `column.filter` on Name use the name ranges of Appendix C §C.3.3: 0–9, A–H, I–P, Q–Z, one bucket per non-Latin script (localized script name), then Other (D-27).
- **Aliases (D-11).** `file.createAlias`, `file.newAlias`, `edit.pasteAlias` and `share.sendToDesktop` name new aliases with the duplicate naming style: Windows style `Name - Alias` (German `Name - Alias`), Finder style `Name alias` (German `Name Alias`).
- **Metadata writing (D-24, D-26).** `file.tags`, `file.editTags`, `file.toggleFavoriteTag1`…`7`, `file.removeAllTags`, `file.removeProperties` and tag renames/deletions that touch items (`nav.renameTag`, `nav.deleteTag`) run as `PropertyWriter` jobs of ExplorerOperations (progress, undo, error handling like every other job). *Tags* are Finder tags; embedded document keywords are the separate *Keywords* property and are not changed by the tag commands. `file.removeProperties` handles only the formats `PropertyWriter` can write (PDF, images, M4A; MP3 ID3v2.4 and OOXML core properties with own minimal writers); everything without a system API is P2.
- **Stores (D-30).** The tag registry behind `file.tags`, `nav.renameTag`, `nav.tagColor`, `nav.deleteTag` and the favourite-tag slots is `TagRegistryStore`; key bindings are `KeyBindingsStore` (§1.1); the command bar layout is `CommandBarLayoutStore` (§6.4); `tools.customActions` / `tools.editCustomActions` use `CustomActionsStore`. All live in ExplorerStores.
- **Icon zoom.** `view.zoomActualSize` (`⌘0`) sets the preset size of the checked icon layout (Extra large 256, Large 96, Medium 48, Small 16 pt; VIEW-011) and is disabled in List, Details, Tiles and Content. `view.zoomIn` / `view.zoomOut` step through the VIEW-011 size table and layouts.
- **Date accessed vs date last opened.** `sort.byDateAccessed` / `group.byDateAccessed` use Appendix C `dateAccessed` (file access time; Home Recent and Favorites: the recent-use date). `sort.byDateLastOpened` / `group.byDateLastOpened` use Appendix C `dateLastOpened` (`kMDItemLastUsedDate`), the key behind Finder's *Date Last Opened* (`⌃⌥⌘3` / `⌃⌘3` in the Finder preset); they are disabled where Spotlight has no value (non-indexed and network volumes). German titles follow Appendix C („Letzter Zugriff“, „Zuletzt geöffnet“).
- **Pane width (A11Y-G040 K20).** `view.navigationPaneWider` / `view.navigationPaneNarrower` and `view.sidePaneWider` / `view.sidePaneNarrower` change the width of the navigation pane and of the visible details or preview pane in 20-pt steps within the splitter's limits; disabled while the pane is hidden or at its limit. No default key equivalents; assignable in *Settings ▸ Keyboard*.
- **Commands for specified behaviour** (principle 2, every menu item is a Command ID): `file.newHardLink` creates a hard link to a chosen file on the same volume in the open folder (`linkat`, files only, P2, OPS-104); `file.resumeCopy` resumes an interrupted MacExplorer copy on a folder with the "Partial copy" badge and `file.resumeInFinder` selects a Finder partial copy in Finder (OPS-G012); `drive.unlock` opens the password sheet of a locked APFS volume and `drive.changePassword` changes the password of an encrypted one (DEV-024); `network.forgetPassword` deletes the saved Keychain item of a mapping after confirmation (DEV-046); `network.connectSSH` opens `ssh://user@host` in Terminal for hosts that offer `_ssh._tcp` or `_sftp-ssh._tcp` (P2, DEVICES-G4); `trash.emptyVolume` empties the user's Trash on one volume with the `trash.empty` confirmation (D-10, DEV-100); `archive.filenameEncoding` re-decodes non-UTF-8 ZIP entry names (CP437, CP850, CP852, CP866, CP932, CP936, CP949, CP1252, UTF-8; DEV-089); `image.eraseObjects` hands the image to Photos for Clean Up and is hidden when Clean Up is unavailable (DEV-133); `media.playOnAirPlay` opens the media with the AirPlay route picker (AirPlay only, DEV-148); `tools.defaultApps` opens the Default Apps sheet (DEV-188); `window.gatherWindows` moves every MacExplorer window onto the display under the pointer, fitted per TABS-G2 (TABS-G9); `search.copyLink` copies the `macexplorer://search?…` link of the active search or tag view (SRCH-092, SEARCH-G016); `search.syntaxHelp` opens the search syntax popover (SRCH-040).
- **Not provided by decision:** a Columns (Miller) layout command and any shortcut reserved for it (VIEW-211 extra, not a Windows feature, D-15); the Sparkle framework of MAC-G070's research (D-31; the own updater of D-16 replaces it).
- Windows-only verbs that are not applicable on macOS have **no command** and are documented in `docs/FEATURES.md` instead: Pin to Start (CMD-223), Fax (CMD-105, CMD-217), Always available offline / Sync / Work offline (CMD-237, DEV-058), Optimize drives (CMD-158, DEV-020), Access media / DLNA (CMD-153), Homegroup (CMD-174, DEV-059), Open in new process (CMD-040, TAB-057, VIEW-111), Troubleshoot compatibility and Run as different user (CMD-172, CMD-235), Cast to device over DLNA/Miracast (CMD-147; the AirPlay counterpart is `media.playOnAirPlay`, DEV-148), the Windows 10 ribbon and its KeyTips (CMD-047, CMD-049, CMD-175, CMD-357, CMD-358), the window system menu (CMD-352, TAB-026), Menu bar focus F10 (CMD-350).

---

## 3. Keys and gestures handled outside menus

These keys are implemented in responders (`keyDown(with:)`, `doCommand(by:)`, `control(_:textView:doCommandBy:)`, `cancelOperation(_:)`, `accessibilityPerformShowMenu()`), in dialogs or as mouse/trackpad events. Where a Command ID exists, the key is registered as a binding of that command (kind `.responder`), so it appears in *Settings ▸ Keyboard*, in the help window and in the uniqueness test.

Scope abbreviations: **I** item list (all layouts, Home, This Mac, Network, Gallery, search results, Trash), **N** navigation tree, **TS** tab strip, **BC** breadcrumb (not editing), **CB** command bar, **GH** focused group header, **SH** focused Home section header, **R** rename field, **A** address field (editing), **S** search field, **D** dialog/sheet, **P** Properties window, **QL** Quick Look panel, **OP** File Operations window, **SS** slide show, **MP** media preview (preview pane with focus), **DR** during a drag.

### 3.1 Browser views (never while a text field is first responder)

| Chord | Behaviour | Scope | Command ID | Feature IDs |
|---|---|---|---|---|
| `↩`, `⌅` | Open the selection with the default verb (folders navigate in the same tab; more than 15 items asks "Are you sure you want to open N items?"). Finder preset / setting *Return key renames*: start rename. In Trash: Properties (Windows double-click rule). On a focused group or section header: toggle it. | I, N | file.open / file.rename | CMD-351, CMD-196, VIEW-195, NAV-094, PANE-022, CMD-284 |
| `⌘↓` | Open (both presets). | I, N | file.open | NAV-094, NAV-102 |
| `⌘↑` | Up; the folder we came from is selected. | I, N, TS, BC | go.up | CMD-307, NAV-072 |
| `⌘←` / `⌘→` | Back / Forward. | I, N, TS, BC | go.back / go.forward | CMD-302, CMD-305 |
| `⌥⌘↑` / `⌥⌘↓`, `⌥⌘←` / `⌥⌘→` | In a comparison: previous / next difference, copy to the left / right side. | I | compare.previousDifference / compare.nextDifference, compare.copyToLeft / compare.copyToRight | CMP-012 |
| `⌫` | Back (Windows preset; setting `keyboard.deleteKeyAction`: Back / Do nothing). Finder preset: nothing. Never deletes: *Move to Trash* is not offered for plain `⌫` (D-07). | I, N | go.back | NAV-091, CMD-302 |
| `⌦` | Move to Trash (in Trash, Windows preset: Delete Permanently… with confirmation). | I, N | file.moveToTrash / file.deletePermanently | CMD-008, CMD-309, OPS-075, CMD-284 |
| `⇧⌦` | Delete Permanently… (always confirms). | I, N | file.deletePermanently | CMD-335, OPS-076 |
| `Space` | Toggle the Quick Look panel for the selection (deliberate deviation from Windows Space-select). | I, N | file.quickLook | CMD-364, MAC-G001, MAC-G005 |
| `⌥Space` | Windows preset: toggle the selection of the focused item without moving it. Finder preset: Quick Look in full screen. | I | select.toggleFocused / file.quickLookFullScreen | CMD-308, VIEW-186, MAC-G005 |
| `⇧Space` | Finder preset: toggle the selection of the focused item. | I | select.toggleFocused | MAC-G005 |
| `⌥↩` | Properties (Windows Alt+Enter). | I, N, TS | file.properties | CMD-301, PANE-106 |
| `↑` `↓` `←` `→` | Move the selection (grid-aware in icon, Tiles and Content layouts; List is column-major). In Details with disclosure triangles `→`/`←` expand/collapse the selected folders (`←` on a child selects the parent). | I | — / view.expandFolder / view.collapseFolder | VIEW-184, VIEWS-G231 |
| `⇧`+arrows | Extend the selection from the anchor. | I, N | — | CMD-334, VIEW-185 |
| `⌥`+arrows | Move the keyboard focus (dashed focus ring) without changing the selection; `⌥Space` toggles. In Details/List with disclosure triangles `⌥→`/`⌥←` expand/collapse recursively instead. | I | — / view.expandAllSubfolders / view.collapseAllFolders | CMD-308, VIEW-186, VIEWS-G231, VIEWS-G232 |
| `Home` / `End` (`fn←` / `fn→`) | Select the first / last item and scroll to it (Gallery: newest / oldest). | I, N | — | CMD-324, CMD-331, VIEW-184, PANE-060 |
| `⇧Home` / `⇧End` | Extend the selection to the first / last item. | I | — | CMD-365 |
| `PgUp` / `PgDn` (`fn↑` / `fn↓`) | Move the selection by one visible page (Windows semantics, not only scrolling); `⇧` extends. | I, N | — | CMD-362, CMD-365, A11Y-G041 |
| Printable characters | Type-ahead: select the first item (in sort order) whose display name starts with the typed text; repeating one letter cycles; buffer resets after 1 s. Built from `event.characters` with dead-key and Option-character composition (German `⌥L` = `@`); inactive while a dead key is pending or marked text exists. Setting *When typing into list view: Type into the search box* moves focus to the search field instead. | I, N, TS | — | CMD-363, NAV-093, SRCH-006, VIEW-187, MENUS-G8, MENUS-G11, A11Y-G025 |
| `→` / `←` | Expand / collapse the node; on an expanded node `→` moves to the first child, on a collapsed node `←` moves to the parent. Selection follows focus after 150 ms (navigates the content). | N | nav.expand / nav.collapse | CMD-332, CMD-333, PANE-022 |
| `⌥→` / `⌥←` | Expand / collapse recursively (lazy, capped depth). | N | nav.expandAll / nav.collapseAll | CMD-359, PANE-023 |
| `Num *` / `Num +` / `Num −` | Expand all below / expand / collapse (keypad key codes 0x43 / 0x45 / 0x4E only; main-row `* + -` stay type-ahead). | N | nav.expandAll / nav.expand / nav.collapse | CMD-359, CMD-360, MENUS-G13 |
| `←` / `→` | Collapse / expand the focused group; `Space` or `↩` selects all items of the group. | GH | group.collapse / group.selectAll | CMD-290, VIEW-052, A11Y-G006 |
| `←` / `→` | Collapse / expand the focused Home section (state persists). | SH | — | PANE-040, A11Y-G010 |
| `←` / `→`, `Space` / `↩` | Move between tabs / select the focused tab (Keyboard navigation on). | TS | — | TAB-015 |
| `←` / `→`, `Space` / `↩`, `↓` | Move between segments / navigate to the segment / open the segment's subfolder menu; `↩` on the empty area enters edit mode. | BC | address.edit | NAV-012, NAV-095 |
| `←` / `→`, `Space` / `↩`, `↓` | Move between buttons / activate / open a ▾ menu. | CB | — | CMD-001, A11Y-G011 |
| `⇧F10`, PC Menu key (key code 0x6E), `⌃↩` (system *Show contextual menu* → `accessibilityPerformShowMenu()`) | Open the context menu of the focused element at its rectangle (compact style; `⌥` held while it opens = full style). Also `⇧⌘M` (menu item, the Menu key / `⇧F10` equivalent, D-20). | I, N, TS, BC, column header, GH | window.showContextMenu | CMD-336, CMD-366, VIEW-192, A11Y-G045, MENUS-G16 |
| `F6` / `⇧F6` | Cycle focus through the window areas in the plan's order (§5.6): tab strip → navigation bar (address, then search) → command bar → navigation pane → content → details/preview pane → status bar (reverse with `⇧`). Menu items *Window ▸ Move Focus to Next/Previous Pane*; listed here for completeness. There is no `⌥⌘⇥` alternative (D-20). | window | window.focusNextArea / window.focusPreviousArea | CMD-329, NAV-092, PANE-038, A11Y-G047 |
| `⇥` / `⇧⇥` | Standard key-view loop between controls (all controls only with *Keyboard navigation* on, the macOS default otherwise). | window | window.focusNextArea / window.focusPreviousArea | NAV-092, A11Y-G047, MENUS-G20 |
| `⎋` | In order: cancel a pending **cut** (ghosting ends; the file URLs stay on the pasteboard as a copy; deliberate deviation, Windows keeps the cut, §7 row 61), dismiss an open infotip, stop loading. | I, N | view.stop | CMD-003, CMD-349, NAV-022, A11Y-G046, OPS-003, VIEW-141 |
| `⌃⇧PgUp` / `⌃⇧PgDn` | Move the active tab left / right (menu items). | window | tab.moveLeft / tab.moveRight | A11Y-G043 |

### 3.2 Text fields (rename, address, search)

Standard macOS text bindings apply in all three fields (`⌥←`/`⌥→` word, `⌘←`/`⌘→` line, `⌥⌫` delete word, `⌘⌫` delete to start, `⌘A`, `⌘Z`, `⌘X`/`⌘C`/`⌘V` on text, `⌃⌘Space` emoji). Menu commands that would act on files are disabled or routed to the field while it edits (§1.3 rules 9–10).

| Chord | Behaviour | Scope | Command ID | Feature IDs |
|---|---|---|---|---|
| `↩` | Commit the new name (validation, extension-change confirmation, merge offer for folders). | R | — | CMD-006, OPS-085, OPS-088, OPS-089 |
| `⎋`, `⌘.` | Cancel the rename (keep the old or default name). | R | — | OPS-085 |
| `⇥` / `⇧⇥` | Commit and start renaming the next / previous item in view order. | R | — | CMD-006, CMD-367, OPS-085, OPS-G003 |
| `⌥↩`, `⌃↩`, `⌥⇥` inside the field | Rejected (no newline or tab characters in names). | R | — | MENUS-G9, OPS-G001 |
| `⌃⇥` / `⌃⇧⇥` | Commit the rename and show the next / previous tab (the **W** key equivalents of `tab.next` / `tab.previous` fire before the field editor, §1.4). | R | tab.next / tab.previous | TAB-013 |
| `↩` | Go to the typed path/URL/command (`terminal`, `cmd`, `sh` open Terminal here). | A | — | NAV-032, NAV-046, NAV-047, CMD-368 |
| `⌘↩` / `⌥⌘↩` | Go in a new tab / new window. | A | file.openInNewTab / file.openInNewWindow | NAV-032 |
| `⌥↩` | If the path is a file: reveal and select it in its folder instead of opening it. | A | — | NAV-032, NAV-046 |
| `⎋` | Revert and leave edit mode (first closes an open suggestion list). | A | — | NAV-032, NAV-060 |
| `↓` / `↑`, `↩` | Move through AutoSuggest entries / accept. | A | — | NAV-060 |
| `⌥↓`, `F4` | Open the typed-path history drop-down. | A | address.showHistory | NAV-063 |
| `→` | Accept the inline completion. `⇥` accepts only with the Tab-completion setting on. | A | — | NAV-061, NAV-066 |
| `⌥⌫` | Delete the previous word (Windows Ctrl+Backspace = previous path segment). | A | — | CMD-368 |
| `↩` | Run or refresh the search. | S | — | SRCH-003 |
| `⎋` | 1st: close the suggestion drop-down; 2nd: clear the text and close the search (the pre-search folder, selection and scroll position come back); 3rd (empty box): focus the item list. | S | search.close | SRCH-004, CMD-143 |
| `↓` / `↑`, `↩` | Into recent searches / file suggestions / tag suggestions. | S | — | SRCH-005, SRCH-084, SRCH-088, SEARCH-G017 |
| `⌦` / `⌫` on a highlighted history entry | Remove that entry. | S | — | SRCH-085 |
| `⌘↩` | Run the query in a new tab. | S | search.inNewTab | SRCH-109 |

### 3.3 Dialogs, secondary windows and panels

| Chord | Behaviour | Scope | Feature IDs |
|---|---|---|---|
| `↩` / `⎋`, `⌘.` | Default button / Cancel in every alert and sheet. | D | CMD-458, NAV-022 |
| `↑` / `↓`, `PgUp` / `PgDn`, `⌘↑` / `⌘↓` | Find Command or Folder…: move the mark by one, by six, to the first / last entry. The keyboard stays in the text field. | panel | PAL-007 |
| `↩` / `⌘↩` | Find Command or Folder…: run or open the marked entry / open a folder in a new tab. | panel | PAL-004, PAL-005 |
| `⇥`, `→` at the end of the text | Find Command or Folder…: put the path of the marked folder into the field. | panel | PAL-005 |
| `⎋`, `⌘.`, `⌘W`, the command's shortcut | Find Command or Folder…: close. Every other chord with `⌘` or `⌃` is kept from the browser window. | panel | PAL-001, PAL-007 |
| `⌘R` / `⌘S` / `⌘L` | "Replace or Skip Files": Replace the files in the destination / Skip these files / Let me decide for each file. **No default button** (`↩` does nothing, avoids data loss); `⎋` stops the operation. | D | OPS-059, A11Y-G013 |
| `Space` | Toggle the focused check box ("File Conflicts" list, any check box with Keyboard navigation). | D | OPS-060, CMD-455, A11Y-G014 |
| `⌘T` / `⌘S` | Error dialog: Try Again / Skip (`⎋` = Cancel). | D | OPS-065 |
| `⌃⇥` / `⌃⇧⇥`, `⇧⌘]` / `⇧⌘[` | Next / previous Properties tab. | P | CMD-451, PANE-107, A11Y-G015 |
| `⌘1`…`⌘9` | Select Properties tab *n*. | P | CMD-452, A11Y-G015 |
| `↩` / `⎋` / `⌘W` | OK / Cancel / close (asks "Discard changes?" when there are unapplied edits). | P | PANE-107 |
| `⎋` / `Space` | Cancel the focused job (moves ask for confirmation) / pause or resume it. | OP | A11Y-G012, OPS-044 |
| `←`/`→` (`↑`/`↓` in list layouts), `Space`, `⎋`, `⌘W`, `⌘↩`, `⌘+`/`⌘−` | Previous/next item, close, close, close, index sheet (system), zoom (system). Other list keys (`⌘⌫`, `⌘O`, `⌘↓`, `⌘C`, type-ahead) pass through to the file view while the panel is key. | QL | MAC-G003, MAC-G005, MAC-G006, A11Y-G017 |
| `←` / `→`, `Space`, `⎋` | Back / next, pause / play, exit the slide show (right-click shows Play, Pause, Shuffle, Loop, Speed, Next, Back, Exit). | SS | CMD-145 |
| `Space` | Play / pause audio or video in the focused preview pane. | MP | PANE-087, A11Y-G101, A11Y-G120 |
| `⎋` | Cancel a drag (only drags MacExplorer started). | DR | CMD-412, OPS-037, NAV-G010 |
| `Space` | Spring the target under the pointer open immediately: a tab or navigation-pane node always; a folder, breadcrumb segment, pin or Back/Forward/Up button only while `files.drag.springLoadedFolders` is on (gating and trigger as in §3.5 *Hover during a drag*). | DR | CMD-406, PANE-027, NAV-G014, A11Y-G064 |

### 3.4 Chords reused in different scopes

| Chord | Scope → meaning |
|---|---|
| `⌘1`…`⌘9` | W → Go to tab *n* (Windows preset) or views `⌘1`–`⌘4` (Finder preset); P → Properties tab *n*. |
| `⌃⇥` / `⌃⇧⇥` | W → next/previous tab (also while renaming: the rename is committed first, §3.2); P → next/previous Properties tab; with Full Keyboard Access the system may take `⌃⇥` (fallback `⇧⌘]`/`⇧⌘[`). |
| `↩` | I/N → Open (or Rename); R → commit; A → go; S → run search; D → default button; GH/SH → toggle. |
| `⎋` | I/N → cancel cut / stop; R → cancel rename; A → revert; S → clear / close search; D → cancel; QL → close; SS → exit; DR → cancel drag. |
| `Space` | I/N → Quick Look; DR → spring open; SS/MP → pause/play; D → toggle check box; QL → close. |
| `⌘↩` | W → Open in New Tab; A → go in new tab; S → search in new tab; QL → index sheet. |
| `⌥↩` | I/N → Properties; A → reveal file. |
| `←` / `→` | I → move; N → collapse/expand; GH/SH → collapse/expand; TS/BC/CB → move focus; QL → previous/next; SS → back/next. |
| `⇥` / `⇧⇥` | window → key-view loop; R → rename next/previous; A → accept completion (setting). |
| `⌘R` / `⌘S` / `⌘L` / `⌘T` | W → Refresh / Save Search / Edit Address / New Tab; D (conflict or error sheet) → Replace / Skip / Let me decide / Try Again. The sheet's buttons win while it is attached. |
| `⌘W` | W → Close Tab; QL → close panel; P → close Properties window. |
| `⌘+` / `⌘−` | W → icon zoom; QL → image zoom. |
| `F4` | W → Show Address History; A → toggle the history drop-down. |
| `⌘⌫` / `⌦` | W/I → Move to Trash; Tr → Delete Permanently… (Windows preset) or Restore (Finder preset, `⌘⌫` only); A/S/R → text deletion. |

### 3.5 Mouse, trackpad and drag gestures

| Gesture | Behaviour | Scope | Command ID | Feature IDs |
|---|---|---|---|---|
| Click / `⌘`-click / `⇧`-click / `⌘⇧`-click | Select / toggle / range / add range (`⌃`-click is the secondary click on the Mac). | I | — | CMD-373, VIEW-180, VIEW-181, VIEW-182 |
| Drag on empty space (Details: on the empty part of a row) | Rubber-band selection with auto-scroll; `⌘`-drag toggles, `⇧`-drag extends. | I | — | CMD-408, VIEW-183 |
| Click on an item check box / header check box | Toggle / select all (when *Item Check Boxes* is on). | I | view.itemCheckBoxes | CMD-128, VIEW-191 |
| Double-click | Open (setting *Single-click to open an item* switches to hover-select / single-click open). In Trash: Properties. | I | file.open | CMD-400, VIEW-092, CMD-284 |
| `⌘`-double-click / middle-click on a folder | Open in a new tab; it becomes active unless `general.tabs.openInBackground` is on; ⇧ at click time inverts. | I | file.openInNewTab | CMD-411, CMD-416, TAB-003, TAB-028 |
| `⌥⌘`-double-click | Open in a new window. | I | file.openInNewWindow | CMD-416, TAB-032 |
| `⌥`-double-click | Windows preset: Properties. Finder preset: open and close the window. | I | file.properties / file.openAndCloseWindow | CMD-372, PANE-106 |
| Slow second click on the name of a selected item | Start rename. | I | file.rename | CMD-409 |
| Secondary click (right-click, `⌃`-click, two-finger click) | Context menu (compact style); on empty space it also clears the selection. `⌥`- or `⇧`-secondary-click: full (classic) style. | all | window.showContextMenu | CMD-190, CMD-191, CMD-273, CMD-338 |
| Click / `⌘`-click / `⌥⌘`-click / middle-click on a navigation-pane node, breadcrumb segment, Home tile or tag | Navigate / new tab / new window / new tab (`⌘`-click and middle-click: the new tab becomes active unless `general.tabs.openInBackground` is on; ⇧ at click time inverts). | N, BC, Home | file.openInNewTab / file.openInNewWindow | NAV-016, PANE-024, SEARCH-G007, TAB-003 |
| Mouse button 4 / 5 | Back / Forward. | window | go.back / go.forward | CMD-371, NAV-100 |
| Two-finger swipe (trackpad) / one-finger swipe (Magic Mouse) left/right | Back / Forward (per the system *Swipe between pages* setting). | content | go.back / go.forward | CMD-371, NAV-101 |
| `⌘`+scroll wheel, pinch | Continuous icon size 16–256 pt (steps through the layouts like Windows Ctrl+wheel); Gallery row height. | I | view.zoomIn / view.zoomOut | CMD-313, CMD-417, VIEW-011, PANE-061 |
| Force click | Quick Look / Look Up (system); during a drag: spring immediately (gating as for *Hover during a drag*). | I | file.quickLook | CMD-417, NAV-G013 |
| Click on a group header / its chevron / `⌥`-click on the chevron | Select all items in the group / collapse-expand / all groups. | I | group.selectAll / group.collapse / group.collapseAll | CMD-290, VIEW-052 |
| `⌥`-click on a disclosure triangle | Expand/collapse recursively (Details, tree). | I, N | view.expandAllSubfolders / nav.expandAll | VIEWS-G232, PANE-023 |
| Column header: click / click again / `⇧`-click / drag / drag divider / double-click divider / hover ▾ | Sort / reverse / add a secondary sort key / reorder / resize / size to fit / filter drop-down. | I | sort.* / column.sizeToFit / column.filter | CMD-285, CMD-292, VIEW-040, VIEW-042, VIEW-024, VIEW-025 |
| Tab: click / drag / drag out / drop on another window / middle-click / `⌥`-click on close button | Select / reorder / new window / merge / close / close other tabs. | TS | tab.moveToNewWindow / tab.close / tab.closeOthers | TAB-012, TAB-016, TAB-017, TAB-018, TAB-004, TAB-010 |
| Empty tab-strip area: drag / double-click / middle-click / secondary click | Move the window / system title-bar action (zoom or minimize per *Double-click a window's title bar*; never New Tab, D-18) / New Tab / tab-strip menu (§5). | TS | window.zoom / tab.new | TAB-026, CMD-295 |
| Back / Forward button: press and hold, or secondary click | Recent-locations menu of the tab. | nav bar | go.history | NAV-074 |
| Address bar: click on the empty area / on a segment's chevron / on the root chevron / on the trailing ▾ | Edit mode / subfolder menu / root locations / typed-path history. | nav bar | address.edit / address.showHistory | NAV-012, NAV-013, NAV-015, NAV-063 |
| Drag without modifiers | Same volume: move; other volume: copy; app bundles follow Finder rules; drop caption "Move to …" / "Copy to …". | DR | — | CMD-415, OPS-022, OPS-024 |
| `⌥`-drag / `⌘`-drag (also `⇧`-drag) / `⌥⌘`-drag | Copy / move / create alias (Windows Ctrl / Shift / Alt; Alt means copy on the Mac, documented). | DR | file.createAlias | CMD-303, CMD-312, CMD-337, CMD-402, OPS-023, DEV-174 |
| Secondary-button drag (mouse), or `⌃⌥` held at the drop (trackpad), or setting *Always ask what to do on drop* | Drop menu: **Move Here** or **Copy Here** (default in bold), Create Alias Here, (archives) Extract Here, Cancel. | DR | — | CMD-401, OPS-025, PANE-026, A11Y-G113 |
| Hover during a drag | Folder items, breadcrumb segments, Quick access pins and the Back/Forward/Up buttons spring open only while `files.drag.springLoadedFolders` is on (default off, Appendix B; Windows never springs the content area, NAV-G014). Hovering a tab always switches to it and hovering a navigation-pane node always expands it (Windows). `accessibility.springLoading` (Follow system · Off · Space bar only) decides the trigger for all of them; *Follow system* uses the system spring-loading delay (Appendix B open issue 3). | DR | — | CMD-406, CMD-407, NAV-G013, NAV-G014, OPS-026, OPS-029, PANE-027, A11Y-G064 |
| Drop on the Trash node / Home Trash tile | Move to Trash (`⌥` held: Delete Permanently… with confirmation). | DR | file.moveToTrash / file.deletePermanently | CMD-405, OPS-033 |
| Drop on an app / on an archive / on a tag | Open with that app / add to the archive / assign the tag. | DR | — | CMD-403, CMD-404, MAC-G021 |
| Hover over an item | Infotip (type, size, date modified; folders computed lazily). | I, N | — | CMD-410, VIEW-170, VIEW-171 |

---

## 4. Menu bar

Order: **MacExplorer, File, Edit, View, Go, Tools, Window, Help** (German: MacExplorer, Ablage, Bearbeiten, Darstellung, Gehe zu, Extras, Fenster, Hilfe).

**Why a Tools menu (Extras):** Windows File Explorer has a whole command family with no Finder counterpart — the *This PC* network group (Map network drive, Disconnect network drive, Add a network location), drive maintenance (Format, Check for errors, Clean up, Encrypt, AutoPlay), disk-image and burn tools, Libraries management, custom and folder actions, and the Windows *Manage*/*Settings* launchers. Putting them into File or View would double those menus and hide the everyday verbs. A Tools menu is established on the Mac (Microsoft Office for Mac, BBEdit) and keeps the Windows-only functions discoverable in one place.

Rules:

- Every item is a Command ID from §2; titles, symbols, shortcuts, enablement and check states come from the catalog and the handlers. Items that do not apply are **disabled, not hidden** (HIG), except the type-specific groups marked *(shown when …)*, which are hidden when no selected item has that type.
- `[⌥]` = Option alternate of the item above (same key character). `▸` = submenu. `⟨dynamic⟩` = children computed at runtime from the named source. `---` = separator.
- Menu items show SF Symbols (macOS 26 menus show item images).
- The Help menu's search field (system) finds every item, which replaces the Windows ribbon KeyTips (CMD-049).
- Commands that are **not** in the menu bar by design: the containers of the command bar and context menus (`view.layoutMenu`, `view.seeMore`, `file.moreOptionsMenu`, `file.manageFileMenu`, `cloud.providerMenu`), `share.share` (the menu bar offers the same services through `share.shareMenu`), `workspace.open` (the menu bar opens workspaces by name through `workspace.select1` … `workspace.select9`), `nav.moveSectionUp` and `nav.moveSectionDown` (they act on the heading that was clicked, which cannot be selected; Settings ▸ Navigation has the order for the keyboard, PANE-169), and the global hotkeys `app.globalNewWindow` and `app.globalSearch` (configured in *Settings ▸ General ▸ Global shortcuts*). Every other command appears at least once below.

### MacExplorer

- `app.about`
- `app.checkForUpdates` *(MAC-G070; hidden in builds without a signing certificate)*
- ---
- `app.settings`
- `app.makeDefaultFileBrowser`
- ---
- `trash.empty`
- `trash.emptyVolume` *(enabled when a volume, or one volume's group in the Trash, is targeted)*
- `trash.settings`
- ---
- `app.services` ▸ ⟨dynamic: system Services menu, `NSApp.servicesMenu`⟩
- ---
- `app.hide`
- `app.hideOthers`
- `app.showAll`
- ---
- `app.quit`

### File (Ablage)

- `file.newWindow`
- `tab.new`
- `file.newFolder`
- `file.newFolderWithSelection`
- `file.newMenu` ▸
  - `file.newFolder`
  - `file.newAlias`
  - `file.newSymbolicLink`
  - `file.newHardLink`
  - ---
  - `file.newBitmapImage`
  - `file.newCompressedFolder`
  - `file.newRichTextDocument`
  - `file.newTextDocument`
  - `file.newFromTemplate` ⟨dynamic: installed-app templates (Microsoft Word Document, Microsoft Excel Worksheet, Microsoft PowerPoint Presentation, Pages/Numbers/Keynote Document) and user templates, merged alphabetically with the fixed entries above, Windows ShellNew order⟩
  - ---
  - `tools.newLibrary` *(shown inside Libraries)*
  - `file.openTemplatesFolder`
- `image.importFromDevice` ▸ ⟨dynamic: system Continuity Camera items, "Import from iPhone or iPad"⟩
- ---
- `file.open`
  - `file.openAndCloseWindow` [⌥]
- `file.openInNewTab`
- `file.openInNewWindow`
- `file.openWith` ▸ ⟨dynamic: apps for the selection, default first as "%@ (default)", then alphabetical; --- `file.findAppInAppStore`; `file.chooseAnotherApp`⟩
  - `file.alwaysOpenWith` [⌥] ▸ ⟨same list⟩
- `file.edit`
- `file.quickLook`
  - `file.quickLookFullScreen` [⌥] *(Finder preset; in the Windows preset a normal item directly below Quick Look, §2)*
- `file.openFileLocation`
- `file.fixAlias`
- `file.showPackageContents`
- `file.showInFinder`
- `tools.openInTerminal`
  - `tools.openInTerminalTab` [⌥]
- `tools.analyzeDiskSpace`
- ---
- `tab.close`
  - `window.closeAll` [⌥]
- `window.closeWindow`
- ---
- `file.properties`
- `file.rename`
- `file.batchRename`
- `file.duplicate`
- `file.resumeCopy` *(shown for a folder with the "Partial copy" badge)*
- `file.resumeInFinder` *(shown for a Finder partial copy)*
- `file.createAlias`
- `file.pinToQuickAccess`
- `file.removeFromQuickAccess` *(frequent folders)*
- `file.addToFavorites`
- `file.removeFromRecent` *(Home ▸ Recent)*
- `file.includeInLibrary` ▸ ⟨dynamic: libraries; --- `tools.newLibrary`⟩
- `file.tags` ⟨inline tag-colour row of favourite tags; `file.toggleFavoriteTag1`…`7` are its items⟩
- `file.editTags`
- `file.removeAllTags`
- ---
- `archive.compressToMenu` ▸
  - `archive.compressToZip`
  - `archive.compressTo7z`
  - `archive.compressToTar`
  - ---
  - `archive.compressWithOptions`
- `archive.extractAll`
- `archive.extractHere`
- `archive.extractToFolderNamed`
- `archive.extractToMenu` ▸ ⟨dynamic: Desktop, Documents, Downloads, recent destinations; --- "Choose Folder…" (payload `chooseFolder`)⟩
- `archive.filenameEncoding` ▸ *(shown inside a ZIP archive with non-UTF-8 names; also the archive's status-bar pop-up)* ⟨CP437, CP850, CP852, CP866, CP932, CP936, CP949, CP1252, UTF-8; checkmark = current⟩
- `drive.mount`
- `drive.eject`
- `drive.ejectAll` *(a normal item, not the `[⌥]` alternate of Eject: ⌥⇧⌘E, because ⌥⌘E is the global shortcut, D-05)*
- ---
- `share.shareMenu` ▸ ⟨dynamic: `NSSharingServicePicker.standardShareMenuItem` services (AirDrop, Mail, Messages, Notes …)⟩
- `share.sendToMenu` ▸
  - `share.sendToCompressedFolder`
  - `share.sendToDesktop`
  - `share.sendToDocuments`
  - `share.email`
  - `share.airDrop`
    - `share.sendToBluetooth` [⌥] *(shown when Bluetooth File Exchange exists)*
  - `share.sendToVolume` ⟨dynamic: removable, ejectable and network volumes⟩
  - `share.sendToCustom` ⟨dynamic: entries of the Send To folder; with ⌥ held also the home subfolders⟩
  - ---
  - `share.customizeSendTo`
- `share.giveAccessMenu` ▸
  - `share.removeAccess`
  - `share.specificPeople`
  - ---
  - `share.advancedSharing`
- `file.print`
- ---
- `file.moveToTrash`
  - `file.deletePermanently` [⌥]
- `trash.showDeleteConfirmation`
- `archive.deleteFromArchive` *(inside an archive)*
- `trash.restore`
- `trash.restoreAll`
- `trash.restoreTo`
- `file.restorePreviousVersions`
- `file.browseTimeMachine`
- `file.removeProperties`
- `file.customizeFolder`
- ---
- `image.menu` ▸ *(shown when an image is selected)*
  - `image.rotateLeft`
  - `image.rotateRight`
  - `image.setDesktopPicture`
  - ---
  - `image.convert`
  - `image.createPDF`
- `media.menu` ▸ *(shown when audio or video is selected)*
  - `media.play`
  - `media.playAll`
  - `media.playOnAirPlay`
  - `media.addToMusicPlaylist`
  - ---
  - `media.slideShow`
- `tools.intelligenceMenu` ▸ *(shown when Apple Intelligence is available)*
  - `tools.summarize`
  - `tools.createFAQ`
  - `tools.askAboutFile`
  - ---
  - `image.removeBackground`
  - `image.blurBackground`
  - `image.eraseObjects` *(shown when Photos Clean Up is available)*
  - `image.visualLookUp`
- `tools.quickActions` ▸ ⟨dynamic: Shortcuts Quick Actions, Automator workflows; --- `tools.customActions` items; --- `tools.editCustomActions`⟩
- `tools.installFont` *(shown for fonts)*
- `tools.installFontForAllUsers` *(shown for fonts)*

### Edit (Bearbeiten)

- `edit.undo`
- `edit.redo`
- ---
- `edit.cut`
- `edit.copy`
- `edit.paste`
  - `edit.moveItemHere` [⌥]
- `edit.pasteAlias`
- `edit.pasteAsNewFile`
- `edit.pasteAndMatchStyle`
- ---
- `edit.copyAsPath`
  - `edit.copyAsPathUnquoted` [⌥] *(Windows preset; in the Finder preset a normal item on `⌥⇧⌘C` directly below Copy as Path, §2)*
- `edit.copyPathAsMenu` ▸
  - `edit.copyName`
  - `edit.copyNameWithoutExtension`
  - `edit.copyParentPath`
  - `edit.copyHomeRelativePath`
  - ---
  - `edit.copyAsUNCPath` *(enabled on SMB volumes)*
- `edit.copyTo` ▸ ⟨dynamic: recent destinations, Desktop, Documents, Downloads, Music, Pictures, Movies; --- `edit.copyToFolder`⟩
- `edit.moveTo` ▸ ⟨same list; --- `edit.moveToFolder`⟩
- `edit.copyToOtherSide`
- `edit.moveToOtherSide`
- ---
- `select.all`
- `select.none`
- `select.invert`
- `select.toggleFocused`
- ---
- `search.menu` ▸
  - `search.find`
  - `search.findInThisMac`
  - `search.findInCurrentFolder`
  - ---
  - `search.scopeMenu` ▸
    - `search.scopeThisMac`
    - `search.scopeCurrentFolder`
    - `search.scopeAllSubfolders`
    - `search.scopeShared`
    - ---
    - `search.scopeCustom`
  - `search.searchAgainIn` ▸ ⟨dynamic: Libraries, Internet (default browser), Custom…⟩
  - `search.optionsMenu` ▸
    - `search.dateModified` ▸ ⟨Today, Yesterday, This week, Last week, This month, Last month, This year, Last year⟩
    - `search.kind` ▸ ⟨Windows kind list mapped to UTTypes⟩
    - `search.size` ▸ ⟨the buckets of Appendix C §C.3.2 with its labels and byte boundaries (D-04): Empty (0 KB), Tiny (0 - 16 KB), Small (16 KB - 1 MB), Medium (1 - 128 MB), Large (128 MB - 1 GB), Huge (1 - 4 GB), Gigantic (> 4 GB)⟩
    - `search.otherProperties` ▸ ⟨Type, Name, Folder path, Tags, …⟩
    - ---
    - `search.syntaxHelp`
  - `search.advancedMenu` ▸
    - `search.includeFileContents`
    - `search.includeSystemFiles`
    - `search.includeZippedFolders`
    - ---
    - `search.changeIndexedLocations`
  - `search.recentSearches` ▸ ⟨dynamic: search history; --- `search.clearHistory`⟩
  - ---
  - `search.save`
  - `search.copyLink`
  - `search.inNewTab`
  - `search.close`
- ---
- `edit.showClipboard`
- *(system-added: AutoFill ▸, Start Dictation…, Emoji & Symbols)*

### View (Darstellung)

- `view.layoutExtraLargeIcons`
- `view.layoutLargeIcons`
- `view.layoutMediumIcons`
- `view.layoutSmallIcons`
- `view.layoutList`
- `view.layoutDetails`
- `view.layoutTiles`
- `view.layoutContent`
- ---
- `view.compact`
- `view.zoomIn`
- `view.zoomOut`
- `view.zoomActualSize` *(icon layouts: preset size of the checked layout; disabled in List, Details, Tiles and Content)*
- `view.textSizeMenu` ▸
  - `view.textBigger`
  - `view.textSmaller`
  - `view.textDefault`
- ---
- `sort.menu` ▸
  - `sort.byName`
  - `sort.byDateModified`
  - `sort.byType`
  - `sort.bySize`
  - `sort.byDateCreated`
  - `sort.byTags`
  - `sort.byDateAdded`
  - `sort.byDateAccessed`
  - `sort.byDateLastOpened` *(shown in the Finder preset, which binds it; in the Windows preset `dateLastOpened` is offered through `sort.byColumn` when its column is visible)*
  - `sort.byColumn` ⟨dynamic: the other visible columns of the current view in column order (layouts without headers: the template's other default columns), for example #, Title, Contributing artists, Album, Rating, Original Location, Date Deleted, Folder; keys with a fixed item above are not repeated (VIEW-041, Appendix C §C.2.3)⟩
  - ---
  - `sort.ascending`
  - `sort.descending`
  - ---
  - `sort.more`
- `group.menu` ▸
  - `group.none`
  - `group.byName`
  - `group.byDateModified`
  - `group.byType`
  - `group.bySize`
  - `group.byDateCreated`
  - `group.byTags`
  - `group.byDateAdded`
  - `group.byDateAccessed`
  - `group.byDateLastOpened` *(shown in the Finder preset, as for Sort By)*
  - `group.byColumn` ⟨dynamic: the other visible groupable columns of the current view in column order (layouts without headers: the template's other default columns); keys with a fixed item above are not repeated (VIEW-041, Appendix C §C.2.3)⟩
  - ---
  - `group.ascending`
  - `group.descending`
  - ---
  - `group.more`
  - ---
  - `group.collapse`
  - `group.collapseAll`
  - `group.expandAll`
  - `group.selectAll`
- `view.filterMenu` ▸ ⟨dynamic: kind filters (Documents, Spreadsheets, Presentations, PDFs, Images, Videos, Audio, Folders), checkmarks; --- `view.clearFilters`⟩
- `column.menu` ▸ *(Details layout)*
  - `column.toggle` ⟨dynamic: columns of the folder template, Name disabled⟩
  - ---
  - `column.sizeToFit` *(the sort column, or the header that has keyboard focus)*
  - `column.moveLeft`
  - `column.moveRight`
  - `column.filter` ▸
  - ---
  - `column.resetToDefault`
  - `column.chooseDetails`
- `column.sizeAllToFit`
- `view.expandFolder`
- `view.collapseFolder`
- `view.expandAllSubfolders`
- `view.collapseAllFolders`
- ---
- `nav.menu` ▸
  - `view.navigationPane`
  - `view.navigationPaneWider`
  - `view.navigationPaneNarrower`
  - ---
  - `nav.expandToOpenFolder`
  - `nav.showAllFolders`
  - `nav.showLibraries`
  - ---
  - `nav.expandToCurrentFolder`
  - `nav.expand`
  - `nav.collapse`
  - `nav.expandAll`
  - `nav.collapseAll`
  - ---
  - `nav.showHome`
  - `nav.showGallery`
  - `nav.showThisMac`
  - `nav.showNetwork`
  - `nav.showServers`
  - `nav.showWorkspaces`
  - `nav.showTags`
  - `nav.showTrash`
  - ---
  - `nav.movePinUp`
  - `nav.movePinDown`
  - `nav.resetDefaultPins`
  - `nav.resetSectionOrder`
  - ---
  - `nav.renameTag`
  - `nav.tagColor` ▸
  - `nav.deleteTag`
  - `nav.removeFromNavigationPane`
  - ---
  - `nav.settings`
- `view.detailsPane`
- `view.previewPane`
- `view.sidePaneWider`
- `view.sidePaneNarrower`
- ---
- `view.twoFolders`
- `view.otherSide`
- `view.swapSides`
- ---
- `view.showMenu` ▸
  - `view.itemCheckBoxes`
  - `view.fileNameExtensions`
  - `view.hiddenItems`
  - `view.protectedSystemFiles`
- `view.hideSelected`
- ---
- `view.refresh`
- `view.stop`
- `media.slideShow`
- ---
- `view.commandBar`
- `view.customizeCommandBar`
- `view.commandBarLabels` ▸ ⟨Automatic, Always Show Labels, Icons Only⟩
- `view.statusBar`
- `view.statusBarFreeSpace`
- `view.statusBarZoomSlider`
- `view.alwaysShowTabBar`
- `view.viewOptions`
- `view.folderViewMenu` ▸
  - `view.alwaysOpenInThisView`
  - `view.optimizeFolderFor` ▸ ⟨General items, Documents, Pictures, Music, Videos⟩
  - ---
  - `view.applyToFolders`
  - `view.applyToSubfolders`
  - ---
  - `view.resetFolder`
  - `view.resetAllFolders`
- `view.customizeHome` *(Home)*
- `view.galleryCollection` ▸ *(Gallery)* ⟨dynamic: All Collections, --- source folders; --- `view.manageCollection`⟩
- `image.addPhonePhotos` *(Gallery)*
- `view.arrangeBy` ▸ *(Libraries)* ⟨Folder, Month, Day, Rating, Tag, Author, Album, Artist, Genre⟩
- ---
- `window.fullScreen` *(system-provided "Enter Full Screen")*

### Go (Gehe zu)

- `go.back`
- `go.forward`
- `go.up`
- `go.enclosingInNewTab`
- ---
- `go.home`
- `go.gallery`
- `go.thisMac`
- `go.network`
- `go.libraries`
- `go.tags` ▸ ⟨dynamic: tags⟩
- `go.trash`
- ---
- `go.homeFolder`
- `go.desktop`
- `go.documents`
- `go.downloads`
- `go.pictures`
- `go.music`
- `go.movies`
- `go.applications`
- `go.utilities`
- `go.library`
- `go.iCloudDrive`
- `go.cloudStorage` ▸ ⟨dynamic: File Provider domains (OneDrive, Dropbox, Google Drive …)⟩
- `go.recents`
- `go.airDrop`
- ---
- `go.pinnedFolders` ▸ ⟨dynamic: Quick access pins⟩
- `go.frequentFolders` ▸ ⟨dynamic: top frequent folders; ⌥ on an item = "Remove from List" (payload)⟩
- `go.recentFolders` ▸ ⟨dynamic: recent folders; --- `go.clearRecentFolders`⟩
- `go.history` ▸ ⟨dynamic: back/forward list of the active tab, current entry checked⟩
- ---
- `go.findCommandOrFolder`
- `go.goToFolder`
- `address.edit`
- `address.showHistory`
- `address.menu` ▸
  - `address.copyAddress`
  - `address.copyAddressAsText`
  - ---
  - `address.pasteAndGo`
  - ---
  - `address.clearHistory`
- ---
- `network.connectToServer`
- `server.menu` ▸
  - `server.showAll`
  - ---
  - `server.new`
  - `server.newGroup`
  - `server.add` *(a computer, a share or a mounted network volume is selected)*
  - `server.importSSH`
  - ---
  - `server.open`
  - `server.connect` ▸ ⟨dynamic: the ways into the server⟩
  - `server.openInNewTab`
  - `server.checkAgain`
  - `server.disconnect`
  - ---
  - `server.edit`
  - `server.duplicate`
  - `server.rename`
  - `server.makeDefault`
  - `server.moveUp`
  - `server.moveDown`
  - `server.copyAddress`
  - ---
  - `server.remove`

### Tools (Extras)

- `compare.menu` ▸
  - `compare.selection`
  - `compare.remember`
  - `compare.withRemembered`
  - `compare.withTab` ▸
  - ---
  - `compare.copyToLeft`
  - `compare.copyToRight`
  - ---
  - `compare.previousDifference`
  - `compare.nextDifference`
  - ---
  - `compare.swapSides`
  - `compare.optionsMenu` ▸
    - `compare.ignoreWhitespace`
    - `compare.ignoreCase`
    - `compare.ignoreLineEndings`
    - ---
    - `compare.includeHiddenItems`
- ---
- `network.mapNetworkDrive`
- `network.disconnectNetworkDrive`
- `network.addNetworkLocation`
- `network.removeNetworkLocation`
- `network.menu` ▸
  - `network.connectAs`
  - `network.forgetPassword`
  - `network.shareScreen`
  - `network.remoteDesktop`
  - `network.connectSSH`
  - `network.openDeviceWebpage`
  - ---
  - `network.copyServerAddress`
  - `network.reconnectAtLogin`
  - `network.disconnect`
  - ---
  - `network.settings`
- ---
- `drive.menu` ▸
  - `file.rename` *(title "Rename Volume…" when a volume is targeted)*
  - `drive.format`
  - `drive.encrypt`
  - `drive.decrypt`
  - `drive.unlock`
  - `drive.changePassword`
  - `drive.firstAid`
  - `drive.cleanUp`
  - ---
  - `drive.eject`
  - `drive.ejectAll`
  - `drive.ejectForWindows`
  - ---
  - `drive.openAutoPlay`
  - `drive.importPictures`
- `drive.diskImageMenu` ▸
  - `drive.mount`
  - `drive.verifyImage`
  - `drive.burnImage`
  - ---
  - `drive.newDiskImageFromFolder`
  - ---
  - `drive.burnToDisc`
  - `drive.finishBurning`
  - `drive.eraseDisc`
- `cloud.menu` ▸
  - `cloud.downloadNow`
  - `cloud.keepOnDevice`
  - `cloud.freeUpSpace`
  - `cloud.freeUpSpaceInCloud`
  - ---
  - `cloud.pauseSync`
  - `cloud.excludeFromSync`
  - `cloud.resolveConflicts`
  - ---
  - `cloud.openProviderApp`
  - `cloud.iCloudSettings`
- `tools.librariesMenu` ▸
  - `tools.newLibrary`
  - `tools.manageLibrary`
  - `tools.setSaveLocation` ▸ ⟨dynamic: member folders, checkmark = save location⟩
  - `tools.optimizeLibraryFor` ▸ ⟨General items, Documents, Music, Pictures, Videos⟩
  - `tools.libraryShowInNavigationPane`
  - `tools.changeLibraryIcon`
  - `tools.restoreLibrarySettings`
  - `tools.deleteLibrary`
  - ---
  - `tools.restoreDefaultLibraries`
- ---
- `tools.checkSecurity`
- `file.takeOwnership`
- `tools.runInTerminal`
- `tools.runInTerminalAsAdmin`
- `tools.openUsingRosetta`
- `tools.addToDock`
- `tools.uninstallApp`
- ---
- `tools.customActions` ▸ ⟨dynamic: custom actions; --- `tools.editCustomActions`⟩
- `tools.folderActionsSetup`
- `tools.automaticRules`
- `tools.createRuleForFolder`
- ---
- `tools.systemMenu` ▸
  - `tools.systemSettings`
  - `tools.aboutThisMac`
  - ---
  - `tools.diskUtility`
  - `tools.activityMonitor`
  - ---
  - `network.settings`
  - `tools.printersAndScanners`
  - `tools.sharingSettings`
  - `tools.storageSettings`
  - `tools.defaultApps`
- ---
- `nav.importFinderFavorites`
- `tools.clearHistory`
- `app.settings` *(title "Folder Options…" in this menu only — Windows entry point, CMD-506)*

### Window (Fenster)

- `window.minimize`
  - `window.minimizeAll` [⌥]
- `window.zoom`
- *(system-added: Fill, Center, Move & Resize ▸, Full Screen Tile ▸, Remove Window from Set)*
- `window.moveToMainDisplay`
- `window.gatherWindows`
- ---
- `tab.previous`
- `tab.next`
- `tab.selectMenu` ▸
  - `tab.select1` … `tab.select9`
- `tab.moveLeft`
- `tab.moveRight`
- ---
- `tab.duplicate`
- `tab.reopenClosed` *(title "Reopen Closed Window" when the most recently closed item is a window)*
- `tab.closeOthers`
- `tab.closeToRight`
- `tab.moveToNewWindow`
- `tab.mergeAllWindows`
- ---
- `workspace.menu` ▸
  - `workspace.select1` … `workspace.select9` *(titles are the names; a missing one is hidden)*
  - ---
  - `workspace.saveTabs`
  - `workspace.update`
  - `workspace.openInNewWindow`
  - ---
  - `workspace.rename`
  - `workspace.symbol` ▸
  - `workspace.moveUp`
  - `workspace.moveDown`
  - `workspace.delete`
- ---
- `window.focusNextArea`
- `window.focusPreviousArea`
- `window.showContextMenu`
- ---
- `window.fileOperations`
- ---
- `window.bringAllToFront`
- ---
- `window.windowList` ⟨dynamic: system window list; `NSApp.windowsMenu` = this menu⟩

### Help (Hilfe)

- *(system search field)*
- `help.macExplorerHelp`
- `help.keyboardShortcuts`
- `help.shortcutDiagnostics`
- `help.comingFromWindows`
- ---
- `help.whatsNew`
- `help.setUp`
- `help.collectDiagnostics`

### Debug (hidden; shown with ⌥-click on the Help menu title or the launch argument `--debug-menu`, plan §4.7)

- `debug.renderSnapshot`
- `debug.dumpModelState`
- `debug.performanceHUD`
- ---
- `debug.resetAllSettings`

### Dock menu (CMD-431, CMD-509)

- `go.pinnedFolders` ▸
- `go.frequentFolders` ▸
- ---
- `file.newWindow`
- `tab.new`
- ---
- `window.gatherWindows`
- *(system-added: window list, Options, Show All Windows, Hide, Quit)*

---

## 5. Context menus

### 5.1 Construction rules

- `ContextMenuLayout` holds one ordered item list per **target kind** (§5.2 onwards). `ContextMenuBuilder` evaluates each item against the target (selection kinds, UTType conformance, volume capabilities, location, clipboard, availability) and drops items whose handler reports `hidden`; items that are merely unavailable in this state are disabled. Leading, trailing and doubled separators collapse.
- **Default verb in bold**: the first item of the Open group (`attributedTitle` with the bold menu font).
- **Style "Compact (Windows 11)"** (default): exactly the lists below. The **"More Options ▸"** submenu (`file.moreOptionsMenu`) holds the classic-only verbs — the Mac-conformant form of "Show more options", no two-stage menu.
- **Style "Full (Windows 10 classic)"** (setting, and always when the menu is opened with `⌥`- or `⇧`-secondary-click or `⇧F10` with `⌥`): the More Options items are inlined at the position of the submenu, framed by separators.
- **Layout preset "Windows 11 grouped (2025+)"** (setting, CMD-205): `archive.compressToMenu`, `edit.copyAsPath`, `image.rotateRight`, `image.rotateLeft` and `image.setDesktopPicture` move into a `file.manageFileMenu` ▸ submenu placed after the Open group.
- **Icon row** (setting *Show main commands as: Text (default) / Icon row*, CMD-190, CMD-194): `edit.cut`, `edit.copy`, `edit.paste` (folders and background only), `file.rename`, `share.share` and `file.moveToTrash` are removed from their text positions and shown as one palette row (custom `NSMenuItem.view`, arrow-key navigable) at the top of the menu (at the bottom when the menu opens upwards).
- **Option alternates** while the menu is open (CMD-192): `file.open` → `file.openAndCloseWindow`, `file.openWith` → `file.alwaysOpenWith`, `edit.copyAsPath` → `edit.copyAsPathUnquoted` (Windows preset only; the Finder preset leaves the unquoted variant to the Edit menu, §2), `file.moveToTrash` → `file.deletePermanently`, `tools.openInTerminal` → `tools.openInTerminalTab`, `drive.eject` → `drive.ejectForWindows`, `share.airDrop` → `share.sendToBluetooth`, `edit.paste` → `edit.moveItemHere`, `file.quickLook` → `file.quickLookFullScreen` (Finder preset only; the Windows preset leaves full-screen Quick Look to the File menu, §2); `share.sendToMenu` additionally lists the home subfolders (Desktop, Documents, Downloads, Movies, Music, Pictures, Public).
- **Counts**: with more than one target the count-aware title variants are used ("Open 5 Items", "Compress 5 Items To", "Move 5 Items to Trash").
- **Settings ▸ Files ▸ Context menus** (Appendix B tab structure, D-06) can hide any built-in item, move Properties to the top group, show third-party actions in the main menu or in `tools.quickActions` ▸, and hide the Mac additions group (Quick Look, Tags, Show in Finder, Services) (CMD-194, CMD-257). The lists below are the defaults.
- Keyboard: `⇧F10`, Menu key, `⌃↩`, `⇧⌘M` open the menu for the focused target; type-select works inside the menu (CMD-193).

Shared blocks referenced below (expanded in place):

- **[OPEN-FILE]**: **`file.open`** · `file.openWith` ▸ · `file.edit` *(when an editor is configured for the type)* · `file.quickLook`
- **[OPEN-FOLDER]**: **`file.open`** · `file.openInNewTab` · `file.openInNewWindow`
- **[CLIP]**: `edit.cut` · `edit.copy` · `file.rename` · `file.duplicate`
- **[ORGANIZE-FILE]**: `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath` · `file.addToFavorites` · --- · `compare.withRemembered` *(after another item was remembered)* · `compare.remember`
- **[TAGS]**: `file.tags` (colour row) · `file.editTags`
- **[EXTENSIONS]**: `tools.quickActions` ▸ · `app.services` ▸
- **[MORE-FILE]**: `file.moreOptionsMenu` ▸ = `file.print` · `share.sendToMenu` ▸ · `file.createAlias` · `edit.copyPathAsMenu` ▸ · --- · `share.giveAccessMenu` ▸ · `file.restorePreviousVersions` · `tools.checkSecurity` · --- · `file.showInFinder`
- **[TAIL]**: `file.moveToTrash` · --- · `file.properties`

### 5.2 File (document; also fonts, scripts, media, packages opened as files)

- [OPEN-FILE]
- ---
- [CLIP]
- ---
- [ORGANIZE-FILE]
- ---
- *(type-specific group)*: fonts → `tools.installFont` · `tools.installFontForAllUsers`; scripts and Unix executables → `tools.runInTerminal` · `tools.runInTerminalAsAdmin`; audio/video → `media.play` · `media.playAll` · `media.playOnAirPlay` · `media.addToMusicPlaylist`; packages → `file.showPackageContents`
- `cloud.providerMenu` ▸ *(iCloud / File Provider items)* = `cloud.downloadNow` · `cloud.keepOnDevice` · `cloud.freeUpSpace` · --- · `cloud.pauseSync` · `cloud.excludeFromSync` · `cloud.resolveConflicts` · --- · `share.shareMenu` ▸ · `cloud.openProviderApp` · `file.showInFinder`
- `tools.intelligenceMenu` ▸ *(eligible types, Apple Intelligence available)* = `tools.summarize` · `tools.createFAQ` · `tools.askAboutFile`
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- [MORE-FILE]
- ---
- [TAIL]

### 5.3 Folder

- [OPEN-FOLDER]
- `file.resumeCopy` *(folder with the "Partial copy" badge)* · `file.resumeInFinder` *(Finder partial copy)*
- ---
- `edit.cut` · `edit.copy` · `edit.paste` *(title "Paste Into Folder"; when the clipboard holds files)* · `file.rename` · `file.duplicate`
- ---
- `file.pinToQuickAccess` · `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath`
- ---
- `compare.withRemembered` *(after another item was remembered)* · `compare.remember`
- ---
- `tools.openInTerminal`
- `tools.analyzeDiskSpace`
- `cloud.providerMenu` ▸ *(cloud folders)*
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- `file.moreOptionsMenu` ▸
  - `share.sendToMenu` ▸
  - `file.createAlias`
  - `file.includeInLibrary` ▸
  - `edit.copyPathAsMenu` ▸
  - ---
  - `share.giveAccessMenu` ▸
  - `file.restorePreviousVersions`
  - `file.customizeFolder`
  - `drive.newDiskImageFromFolder`
  - `tools.folderActionsSetup`
  - `tools.createRuleForFolder`
  - ---
  - `file.showInFinder`
- ---
- [TAIL]

### 5.4 Multiple items (mixed files and folders)

Items are the intersection of what every target supports; count-aware titles.

- **`file.open`** · `file.openWith` ▸ *(only when all files share at least one app)* · `file.openInNewTab` *(only when all targets are folders)* · `file.quickLook`
- ---
- `edit.cut` · `edit.copy` · `file.rename` *(Windows numbered rename "Base (n)")* · `file.batchRename` · `file.duplicate`
- ---
- `share.shareMenu` ▸ · `archive.compressToMenu` ▸ *(archive named after the clicked item)* · `edit.copyAsPath` *(all paths, one per line)* · `file.newFolderWithSelection`
- ---
- `compare.selection` *(title "Compare"; exactly two items)*
- ---
- `file.pinToQuickAccess` *(all folders)* · `file.addToFavorites` *(all files)*
- `image.menu` items inline *(all images: rotate, set as desktop picture)*
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- `file.moreOptionsMenu` ▸ = `share.sendToMenu` ▸ · `file.createAlias` · `edit.copyPathAsMenu` ▸ · --- · `file.showInFinder`
- ---
- [TAIL] *(Properties shows the combined "N Files, M Folders" sheet)*

### 5.5 Folder background (empty area of a folder view)

- `view.layoutMenu` ▸ *(the eight layouts, --- `view.compact`)*
- `sort.menu` ▸
- `group.menu` ▸
- `view.refresh`
- ---
- `edit.paste` *(when the clipboard holds files)* · `edit.pasteAlias` · `edit.pasteAsNewFile` *(when it holds text or an image)*
- `edit.undo` · `edit.redo` *(with the action name, when available)*
- ---
- `file.newMenu` ▸ · `file.newFolder`
- ---
- `tools.openInTerminal`
- `tools.analyzeDiskSpace`
- `compare.withTab` ▸ *(folders of the other tabs)*
- `image.importFromDevice` ▸ *(Continuity Camera)*
- ---
- `file.moreOptionsMenu` ▸ = `file.pinToQuickAccess` *(current folder)* · `share.giveAccessMenu` ▸ · `address.copyAddress` · `tools.folderActionsSetup` · `tools.createRuleForFolder` · --- · `file.showInFinder`
- ---
- `file.customizeFolder` · `view.viewOptions`
- `file.properties` *(of the current folder)*

### 5.6 Application bundle

- **`file.open`**
- `file.showPackageContents`
- `tools.openUsingRosetta` *(universal apps on Apple Silicon)*
- `tools.addToDock`
- ---
- [CLIP]
- ---
- `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath`
- ---
- `tools.checkSecurity`
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- `file.moreOptionsMenu` ▸ = `share.sendToMenu` ▸ · `file.createAlias` · `edit.copyPathAsMenu` ▸ · --- · `file.showInFinder`
- ---
- `tools.uninstallApp` *(apps in /Applications or ~/Applications; replaces `file.moveToTrash`)* or `file.moveToTrash` *(elsewhere)*
- ---
- `file.properties`

### 5.7 Alias or symbolic link

- **`file.open`** *(opens the resolved target)*
- `file.openFileLocation` *(title "Show Original")*
- `file.fixAlias` *(broken aliases)*
- `file.quickLook`
- ---
- [CLIP]
- ---
- `share.shareMenu` ▸ *(target is a file)* · `edit.copyAsPath` · `file.pinToQuickAccess` *(target is a folder)* or `file.addToFavorites` *(target is a file)*
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- `file.moreOptionsMenu` ▸ = `share.sendToMenu` ▸ · `file.createAlias` · `edit.copyPathAsMenu` ▸ · --- · `file.showInFinder`
- ---
- [TAIL] *(Properties opens with the Alias tab)*

### 5.8 Image

- **`file.open`** · `file.openWith` ▸ · `file.edit` *(default "Edit with Preview")* · `file.quickLook`
- ---
- `image.rotateLeft` · `image.rotateRight` · `image.setDesktopPicture`
- ---
- [CLIP]
- ---
- [ORGANIZE-FILE]
- ---
- `tools.intelligenceMenu` ▸ = `image.removeBackground` · `image.blurBackground` · `image.eraseObjects` *(Photos Clean Up available)* · `image.visualLookUp`
- `image.convert` · `image.createPDF`
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- [MORE-FILE]
- ---
- [TAIL]

### 5.9 Archive (zip, 7z, rar, tar and compressed tar)

- **`file.open`** *(browses inside, like Windows)* · `file.openInNewTab`
- `archive.extractAll` · `archive.extractHere` *(setting "Show extra extract commands")* · `archive.extractToFolderNamed` *(same setting)* · `archive.extractToMenu` ▸
- `file.openWith` ▸ · `file.quickLook`
- ---
- [CLIP]
- ---
- [ORGANIZE-FILE]
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- [MORE-FILE]
- ---
- [TAIL]

**Item inside an archive** (browsing a Compressed Folder): **`file.open`** *(extracts to a temporary folder)* · `file.quickLook` · `archive.extractToMenu` ▸ | `edit.copy` | `archive.deleteFromArchive` | `file.properties`.

### 5.10 Disk image (dmg, iso, img, cdr, sparseimage, sparsebundle; vhd/vhdx)

- **`drive.mount`** *(disabled for VHD/VHDX with the tooltip "macOS cannot mount VHD images")*
- `file.openWith` ▸
- `drive.verifyImage`
- `drive.burnImage` *(when a burner is present)*
- `file.quickLook`
- ---
- [CLIP]
- ---
- `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath`
- ---
- [TAGS]
- ---
- [EXTENSIONS]
- ---
- [MORE-FILE]
- ---
- [TAIL]

### 5.11 Volume (internal; This Mac tile and navigation-pane node)

- [OPEN-FOLDER]
- ---
- `file.pinToQuickAccess`
- `file.rename` *(title "Rename Volume…"; when the volume supports renaming)*
- ---
- `drive.format` *(not the boot volume)* · `drive.encrypt` / `drive.decrypt` *(external or non-boot APFS)* · `drive.unlock` *(locked APFS volume)* · `drive.changePassword` *(encrypted APFS volume)* · `drive.firstAid`
- ---
- `tools.openInTerminal`
- `tools.analyzeDiskSpace`
- `edit.copyAsPath` · `share.sendToDesktop` *(title "Create Alias on Desktop")*
- ---
- `file.moreOptionsMenu` ▸ = `share.advancedSharing` · `file.restorePreviousVersions` · `file.includeInLibrary` ▸ · `drive.cleanUp` · --- · `file.showInFinder`
- ---
- `file.properties` *(Volume tab with capacity chart)*

The boot volume shows no Format, Encrypt/Decrypt or Eject.

### 5.12 Removable volume (USB stick, SD card, external disk, mounted disk image, optical disc)

- [OPEN-FOLDER]
- **`drive.eject`** *(⌥: `drive.ejectForWindows` on FAT/exFAT)*
- ---
- `file.pinToQuickAccess`
- `file.rename` *(title "Rename Volume…")*
- ---
- `drive.openAutoPlay` · `drive.importPictures` *(DCIM present)*
- *(optical)* `drive.burnToDisc` · `drive.finishBurning` · `drive.eraseDisc`
- *(mounted disk image)* `file.openFileLocation` *(title "Show Disk Image")*
- ---
- `drive.format` · `drive.encrypt` / `drive.decrypt` · `drive.unlock` *(locked APFS volume)* · `drive.changePassword` *(encrypted APFS volume)* · `drive.firstAid`
- ---
- `tools.openInTerminal`
- `tools.analyzeDiskSpace`
- `edit.copyAsPath` · `share.sendToDesktop` *(title "Create Alias on Desktop")*
- ---
- `file.moreOptionsMenu` ▸ = `share.advancedSharing` · `file.restorePreviousVersions` · `file.includeInLibrary` ▸ · `drive.cleanUp` · --- · `file.showInFinder`
- ---
- `file.properties`

### 5.13 Network volume (mounted share, mapped drive)

- [OPEN-FOLDER]
- ---
- `file.pinToQuickAccess`
- `server.add`
- `network.reconnectAtLogin` *(Windows "Map network drive" state)*
- `network.forgetPassword` *(a password is saved in the keychain)*
- ---
- `network.copyServerAddress` · `edit.copyAsUNCPath` *(SMB)* · `edit.copyAsPath`
- ---
- `tools.openInTerminal`
- `tools.analyzeDiskSpace`
- ---
- `network.disconnect`
- ---
- `file.properties`

### 5.14 Network host (computer, NAS, device in Network)

- **`file.open`** *(lists the shares)* · `file.openInNewTab` · `file.openInNewWindow`
- ---
- `network.connectAs` · `network.mapNetworkDrive`
- `network.shareScreen` *(host offers `_rfb._tcp`)* · `network.remoteDesktop` *(host is RDP-capable)* · `network.connectSSH` *(host offers `_ssh._tcp` or `_sftp-ssh._tcp`)* · `network.openDeviceWebpage` *(presentation URL or `_http._tcp`)*
- ---
- `server.add`
- `file.pinToQuickAccess`
- `network.copyServerAddress`
- ---
- `network.disconnect` *(when connected)*
- ---
- `file.properties`

**Saved network location** (This Mac ▸ Network locations): [OPEN-FOLDER] | `file.rename` · `network.removeNetworkLocation` | `network.copyServerAddress` | `file.properties`.

**Network page background**: `view.layoutMenu` ▸ · `sort.menu` ▸ · `view.refresh` | `network.connectToServer` · `network.mapNetworkDrive` · `network.disconnectNetworkDrive` | `network.settings`.

### 5.15 Trash location background

- `view.layoutMenu` ▸ · `sort.menu` ▸ · `group.menu` ▸ · `view.refresh`
- ---
- `edit.undo` · `edit.redo`
- ---
- `trash.restoreAll`
- `trash.empty`
- ---
- `trash.settings` *(in the Properties position, as in Windows)*

### 5.16 Item in the Trash

- **`trash.restore`**
- `trash.restoreTo`
- ---
- `file.quickLook`
- `edit.cut` *(Cut + Paste elsewhere restores to that folder)*
- ---
- `file.deletePermanently`
- ---
- `file.properties` *(Original location, Date deleted)*

### 5.17 Home page

**Quick access tile — pinned folder**: [OPEN-FOLDER] | `file.pinToQuickAccess` *(Unpin)* · `nav.movePinUp` · `nav.movePinDown` | `edit.copy` · `edit.paste` *(Paste Into Folder)* | `edit.copyAsPath` · `share.shareMenu` ▸ · `tools.openInTerminal` | [TAGS] | `file.properties`.

**Quick access tile — frequent folder**: [OPEN-FOLDER] | `file.pinToQuickAccess` · `file.removeFromQuickAccess` | `edit.copyAsPath` · `tools.openInTerminal` | `file.properties`.

**Favorite (file)**: **`file.open`** · `file.openWith` ▸ · `file.openFileLocation` · `file.quickLook` | `file.addToFavorites` *(Remove from Favorites)* | `share.shareMenu` ▸ · `edit.copyAsPath` | [TAGS] | `file.properties`.

**Recent item**: **`file.open`** · `file.openWith` ▸ · `file.openFileLocation` · `file.quickLook` | `file.removeFromRecent` · `file.addToFavorites` | `share.shareMenu` ▸ · `edit.copyAsPath` | [TAGS] | `file.properties`. `⌦`/`⌘⌫` on a Recent row move the **file** to the Trash (Windows); removing only the entry is menu-only (CMD-226).

**Recommended card**: **`file.open`** · `file.openFileLocation` | `file.removeFromRecent`.

**Section header**: Quick access → `nav.resetDefaultPins` · `nav.importFinderFavorites`; Recent → `tools.clearHistory`; every header → `view.customizeHome`.

**Home background**: `view.filterMenu` ▸ · `view.refresh` | `view.customizeHome` | `tools.clearHistory`.

### 5.18 This Mac

**Standard folder tile** (Desktop, Documents, Downloads, Pictures, Music, Movies): [OPEN-FOLDER] | `edit.copy` · `edit.paste` *(Paste Into Folder)* | `file.pinToQuickAccess` · `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath` | `tools.openInTerminal` | `file.moreOptionsMenu` ▸ = `share.sendToMenu` ▸ · `file.createAlias` · `file.includeInLibrary` ▸ · `file.showInFinder` | `file.properties` *(Location tab)*.

**Volume tile**: §5.11, §5.12, §5.13. **Network location tile**: saved network location (§5.14).

**This Mac background**: `view.layoutMenu` ▸ · `sort.menu` ▸ · `group.menu` ▸ · `view.refresh` | `network.connectToServer` · `network.mapNetworkDrive` · `network.disconnectNetworkDrive` · `network.addNetworkLocation` | `drive.ejectAll` | `tools.diskUtility` *(Windows "Manage")* · `tools.aboutThisMac` *(Windows "Properties")*.

### 5.19 Navigation pane nodes

| Node kind | Items (a vertical bar separates groups) |
|---|---|
| Home | `file.openInNewTab` · `file.openInNewWindow` \| `view.customizeHome` \| `nav.showHome` |
| Gallery | `file.openInNewTab` · `file.openInNewWindow` \| `view.manageCollection` \| `nav.showGallery` |
| Cloud root (iCloud Drive, File Provider domain) | [OPEN-FOLDER] \| `file.pinToQuickAccess` \| `cloud.downloadNow` · `cloud.keepOnDevice` · `cloud.freeUpSpaceInCloud` \| `cloud.openProviderApp` · `cloud.iCloudSettings` *(iCloud)* \| `edit.copyAsPath` · `tools.openInTerminal` \| `file.properties` |
| Quick access pin | [OPEN-FOLDER] \| `file.pinToQuickAccess` *(Unpin)* · `nav.movePinUp` · `nav.movePinDown` \| `edit.copy` · `edit.paste` · `file.rename` \| `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath` · `tools.openInTerminal` · `tools.analyzeDiskSpace` \| [TAGS] \| `file.moreOptionsMenu` ▸ (as §5.3) \| `file.moveToTrash` \| `file.properties`. A pin whose target is missing: `file.pinToQuickAccess` *(Unpin)* \| `file.properties`. |
| Folder (tree child) | `nav.expand` / `nav.collapse` \| [OPEN-FOLDER] \| `edit.cut` · `edit.copy` · `edit.paste` · `file.rename` \| `file.pinToQuickAccess` · `share.shareMenu` ▸ · `archive.compressToMenu` ▸ · `edit.copyAsPath` \| `tools.openInTerminal` · `tools.analyzeDiskSpace` \| `file.newFolder` *(inside this folder)* \| [TAGS] \| `file.moreOptionsMenu` ▸ (as §5.3) \| `file.moveToTrash` \| `file.properties` |
| This Mac | `nav.expand` / `nav.collapse` \| `file.openInNewTab` · `file.openInNewWindow` \| `file.pinToQuickAccess` \| `network.connectToServer` · `network.mapNetworkDrive` · `network.disconnectNetworkDrive` · `network.addNetworkLocation` \| `drive.ejectAll` \| `tools.diskUtility` · `tools.aboutThisMac` \| `nav.showThisMac` |
| Volume (internal / removable / network) | §5.11 / §5.12 / §5.13, preceded by `nav.expand` / `nav.collapse`; the row also shows the ⏏ button (`drive.eject`) |
| Network | `nav.expand` / `nav.collapse` \| `file.openInNewTab` · `file.openInNewWindow` \| `file.pinToQuickAccess` \| `network.connectToServer` · `network.mapNetworkDrive` · `network.disconnectNetworkDrive` \| `network.settings` \| `nav.showNetwork` |
| Network host | §5.14 |
| Libraries root | [OPEN-FOLDER] \| `tools.newLibrary` · `tools.restoreDefaultLibraries` \| `nav.showLibraries` |
| Library | [OPEN-FOLDER] \| `tools.manageLibrary` · `tools.setSaveLocation` ▸ · `tools.optimizeLibraryFor` ▸ \| `edit.paste` *(into the save location)* \| `tools.libraryShowInNavigationPane` · `tools.changeLibraryIcon` · `tools.restoreLibrarySettings` \| `file.rename` · `tools.deleteLibrary` \| `file.properties` |
| Workspaces section header, "Save Current Tabs" row | `workspace.saveTabs` \| `nav.showWorkspaces` \| `nav.moveSectionUp` · `nav.moveSectionDown` · `nav.resetSectionOrder` *(heading)* \| `nav.settings` |
| Workspace | `workspace.open` · `workspace.openInNewWindow` \| `workspace.update` \| `workspace.rename` · `workspace.symbol` ▸ \| `workspace.moveUp` · `workspace.moveDown` \| `workspace.delete` |
| Servers section header, "New Server…" row; server; group; way in | §5.30 |
| Tags section header | `nav.showTags` \| `nav.moveSectionUp` · `nav.moveSectionDown` · `nav.resetSectionOrder` *(heading)* \| `nav.settings` |
| Tag | [OPEN-FOLDER] *(opens the tag view)* \| `nav.renameTag` · `nav.tagColor` ▸ · `nav.deleteTag` \| `nav.removeFromNavigationPane` \| `search.save` *(save the tag view)* |
| Trash | [OPEN-FOLDER] \| `file.pinToQuickAccess` \| `trash.empty` \| `trash.settings` \| `nav.showTrash` |
| Pane background, other section headers | `nav.showLibraries` · `nav.showAllFolders` · `nav.expandToOpenFolder` \| `nav.showHome` · `nav.showGallery` · `nav.showThisMac` · `nav.showNetwork` · `nav.showServers` · `nav.showWorkspaces` · `nav.showTags` · `nav.showTrash` \| `nav.moveSectionUp` · `nav.moveSectionDown` *(heading)* · `nav.resetSectionOrder` \| `nav.resetDefaultPins` · `nav.importFinderFavorites` \| `nav.settings` |

### 5.20 Breadcrumb segment and address bar

**Segment** (acts on that segment's folder; the empty area of the bar acts on the current folder):

- `file.openInNewTab`
- `file.openInNewWindow`
- ---
- `address.copyAddress`
- `address.copyAddressAsText`
- `address.edit`
- ---
- `file.openFileLocation` *(title "Open Folder Location"; segments other than the current one)*
- `tools.openInTerminal`
- `file.showInFinder`
- `file.pinToQuickAccess`
- ---
- `file.properties`
- ---
- `address.clearHistory`

**Address field in edit mode**: the standard text menu (Cut, Copy, Paste, Select All, Spelling off) followed by `address.pasteAndGo`.

### 5.21 Tab and tab strip

**Tab**:

- `tab.duplicate`
- ---
- `tab.close`
- `tab.closeOthers`
- `tab.closeToRight` *("Close Tabs to the Left" in right-to-left layouts)*
- ---
- `tab.moveToNewWindow`
- `tab.moveLeft`
- `tab.moveRight`
- ---
- `address.copyAddress`
- `file.pinToQuickAccess`
- `compare.withTab` ▸ *(folders of the other tabs)*
- ---
- `tab.new`
- `tab.reopenClosed`

**Empty tab-strip area**: `tab.new` · `tab.reopenClosed` | `tab.mergeAllWindows` | `view.alwaysShowTabBar`.

### 5.22 Column header (Details)

- `column.sizeToFit` *(the clicked column)*
- `column.sizeAllToFit`
- ---
- `column.toggle` ⟨dynamic: Name (disabled), Date modified, Type, Size, Date created, Authors, Tags, Title, … the template's common columns⟩
- ---
- `column.chooseDetails` *(title "More…")*
- `column.resetToDefault`
- ---
- `column.moveLeft`
- `column.moveRight`
- `column.filter` ▸ *(the clicked column's buckets; keyboard alternative to the hover ▾)*

### 5.23 Group header

- `group.collapse` *(Collapse Group / Expand Group)*
- `group.collapseAll`
- `group.expandAll`
- ---
- `group.selectAll`
- ---
- `trash.emptyVolume` *(Trash grouped by volume: empties that volume's Trash)*
- ---
- `group.menu` ▸

### 5.24 Search result item and search results background

**Result item**: the menu of its target kind (§5.2–§5.10) with `file.openFileLocation` *("Open File Location" for files, "Open Folder Location" for folders)* inserted directly after the Open group.

**Results background**: `view.layoutMenu` ▸ · `sort.menu` ▸ · `group.menu` ▸ · `view.refresh` | `search.optionsMenu` ▸ · `search.save` · `search.copyLink` · `search.close`.

### 5.25 Library (as an item in the Libraries page)

Same list as the Library node in §5.19.

### 5.26 Tag (tag view background and tag rows in the details pane)

**Tag view background**: `view.layoutMenu` ▸ · `sort.menu` ▸ · `group.menu` ▸ · `view.refresh` | `nav.renameTag` · `nav.tagColor` ▸ | `search.save` · `search.copyLink`.

**Tag token in the details pane / Properties**: `nav.renameTag` · `nav.tagColor` ▸ | `go.tags` ▸ *(opens that tag's view)* | `nav.deleteTag`.

### 5.27 Gallery item

[OPEN-FILE] | `image.rotateLeft` · `image.rotateRight` · `image.setDesktopPicture` | [CLIP] | `share.shareMenu` ▸ · `edit.copyAsPath` · `file.addToFavorites` | `file.openFileLocation` | `tools.intelligenceMenu` ▸ | [TAGS] | [EXTENSIONS] | [MORE-FILE] | [TAIL].

### 5.28 Status bar

- `view.layoutDetails`
- `view.layoutLargeIcons`
- ---
- `view.statusBarFreeSpace`
- `view.statusBarZoomSlider`
- ---
- `window.fileOperations`
- ---
- `view.statusBar` *(title "Hide Status Bar")*

### 5.29 Command bar (secondary click on the bar)

- `view.commandBarLabels` ▸ ⟨Automatic, Always Show Labels, Icons Only⟩
- `view.customizeCommandBar`
- ---
- `view.commandBar` *(title "Hide Command Bar")*

### 5.30 Servers (navigation pane and overview)

**Server**: `server.open` · `server.connect` ▸ *(more than one way in)* · `server.openInNewTab` *(files)* | `server.checkAgain` · `server.disconnect` *(mounted)* | `server.edit` · `server.rename` · `server.duplicate` · `server.copyAddress` | `server.moveUp` · `server.moveDown` | `server.remove`.

**Group**: `server.open` "Open" · `server.openInNewTab` "Open in New Tab" | `server.new` *(in this group)* · `server.checkAgain` | `server.rename` · `server.moveUp` · `server.moveDown` | `server.remove`.

**Way in**: `server.open` · `server.openInNewTab` *(files)* | `server.makeDefault` · `server.checkAgain` · `server.disconnect` *(mounted)* | `server.edit` · `server.copyAddress`.

**Section header, background of the overview, "New Server…" row**: `server.showAll` · `server.checkAgain` | `server.new` · `server.newGroup` · `server.importSSH` | `nav.showServers` | `nav.moveSectionUp` · `nav.moveSectionDown` · `nav.resetSectionOrder` *(heading)* | `nav.settings`.

---

## 6. Command bar

Row 3 of the window (plan §5.2), a custom `CommandBarView` on the Liquid Glass chrome — not `NSToolbar`. Every button is a Command ID; enablement, check state, title and tooltip come from the catalog and the handlers (same validation as the menus).

### 6.1 Base layout (all locations, left to right)

| # | Item | Presentation | Notes |
|---|---|---|---|
| 1 | `file.newMenu` "New ▾" | icon `plus.circle` + label | Split button: primary click = `file.newFolder`, the ▾ part opens the New ▸ submenu (§4). Disabled in read-only locations (Home, This Mac, Network, Trash, search results, archives on read-only volumes). |
| — | separator | | |
| 2 | `edit.cut` | icon only | |
| 3 | `edit.copy` | icon only | |
| 4 | `edit.paste` | icon only | Enabled when the clipboard holds files and the location is writable. |
| 5 | `file.rename` | icon only | Enabled for one or more items (multi-select = numbered rename). |
| 6 | `share.share` | icon only | Opens the system share picker anchored to the button; enabled for files and folders. |
| 7 | `file.moveToTrash` | icon only | ⌥-click = `file.deletePermanently`. In Trash it is `file.deletePermanently`. |
| — | separator | | |
| 8 | `sort.menu` "Sort ▾" | icon `arrow.up.arrow.down` + label | The Sort By items (§4), then `---` and `group.menu` ▸ "Group By" (Windows 11 nests *Group by ▸* in its Sort drop-down, VIEW-041). |
| 9 | `view.layoutMenu` "View ▾" | icon `square.grid.2x2` + label | The eight layouts, --- `view.compact`, --- `view.showMenu` ▸ (`view.navigationPane`, `view.detailsPane`, `view.previewPane`, `view.itemCheckBoxes`, `view.fileNameExtensions`, `view.hiddenItems`). |
| 10 | `view.filterMenu` "Filter ▾" | icon `line.3.horizontal.decrease.circle` + label | Kind filters with check marks and `view.clearFilters`. Part of the base layout in **every** location (D-14; Windows shows it only on Home): in folders it filters by kind with the same predicates as the Home filter and the Type column filter. The button is highlighted while a filter is active. |
| — | separator (only when a contextual group follows) | | |
| 11 | contextual groups (§6.2) | icon + label | Appear and disappear with the location/selection (not merely disabled), inserted in the order of §6.2. |
| — | flexible space | | |
| 12 | `view.seeMore` "…" | icon only (`ellipsis.circle`) | Overflow menu (§6.3). Never overflows itself. |
| 13 | `view.twoFolders` "Two Folders" | icon `rectangle.split.2x1` + label, toggle | Pressed state while the tab shows two folders (TAB-083). |
| 14 | `view.detailsPane` "Details" | icon `sidebar.right` + label, toggle | Far right, pressed state while the details pane is shown. |

### 6.2 Contextual groups

| Condition | Group (in this order) | Feature IDs |
|---|---|---|
| The tab shows **two folders** (before every other group) | `edit.copyToOtherSide` "Copy →" · `edit.moveToOtherSide` "Move →" *(the arrow points to the other side)* · `view.swapSides` | TAB-083, TAB-084 |
| The tab shows a **comparison** | `compare.copyToLeft` "Copy to Left" · `compare.copyToRight` "Copy to Right" · `compare.previousDifference` · `compare.nextDifference` "Difference 1 of 3" · `compare.swapSides` · `compare.optionsMenu` "Options ▾" | CMP-007, CMP-008, CMP-012 |
| Location = **Home** | — (New disabled; Filter shows the Home kind filters) | CMD-011, PANE-040 |
| Location = **This Mac** | `network.connectToServer` · `network.disconnectNetworkDrive` | CMD-031, DEV-008 |
| Location = **Network** | `network.connectToServer`; host selected: + `network.connectAs` · `network.shareScreen` *(if offered)*; mounted share selected: + `network.disconnect` | CMD-031, CMD-156, DEVICES-G1, DEVICES-G2 |
| Location = **Servers** (a group or all of them) | `server.new` "New Server…" · `server.checkAgain` | SRV-004, SRV-008 |
| Location = **Trash** | `trash.empty` · `trash.restoreAll` *(no selection)* or `trash.restore` *(title "Restore Selected Items", with a selection)* | CMD-023, CMD-024 |
| Location = **Gallery** | `view.galleryCollection` "Collection ▾" · `image.addPhonePhotos` | CMD-032, PANE-058, PANE-064 |
| Location = **search results** or a tag view | `search.optionsMenu` "Search Options ▾" · `search.save` · `search.close` | CMD-029, SRCH-082, SRCH-083 |
| Location = **inside an archive**, or an archive selected | `archive.extractAll` | CMD-022, CMD-164 |
| Location = **library** | `tools.manageLibrary` · `tools.setSaveLocation` "Set Save Location ▾" · `tools.optimizeLibraryFor` "Optimize Library For ▾" | CMD-166, CMD-167, CMD-168 |
| Selection contains **images** only | `image.setDesktopPicture` · `image.rotateLeft` · `image.rotateRight` | CMD-020, CMD-021 |
| Selection = **disk image(s)** | `drive.mount` | CMD-026, CMD-173 |
| Selection = **ejectable volume(s)** (This Mac, navigation pane focus) | `drive.eject` | CMD-027, CMD-162 |
| Selection = **one drive** | `tools.analyzeDiskSpace` | DEV-206 |
| Location = **folder** (default) | — | CMD-001 |

Location groups come first, then selection groups. The labels of `edit.copyToOtherSide` and `edit.moveToOtherSide` collapse last, together with Details, and so do those of `compare.copyToLeft`, `compare.copyToRight` and `compare.nextDifference`; `view.swapSides`, `compare.previousDifference` and `compare.swapSides` show their icon only. Contextual buttons always show a label while space allows (Windows).

### 6.3 "See more (…)" overflow menu

- `edit.undo` *(title with the action name; disabled when nothing to undo)*
- `file.pinToQuickAccess` *(current folder when nothing is selected)*
- ---
- `select.all`
- `select.none`
- `select.invert`
- ---
- `file.properties`
- `app.settings` *(title "Options", Windows wording)*
- *(This Mac and Network)* ---, `network.mapNetworkDrive`, `network.disconnectNetworkDrive`, `network.addNetworkLocation`
- *(with a selection)* ---, `edit.copyAsPath`, `archive.compressToZip` *(title "Compress to ZIP File")*, `tools.openInTerminal`
- ---
- *(overflowed bar items, in bar order; a ▾ item becomes a submenu)*
- ---
- `view.customizeCommandBar`

### 6.4 Labels, icons, overflow and tooltips

- **Label modes** (`view.commandBarLabels`, command-bar context menu §5.29): *Automatic* (default), *Always Show Labels*, *Icons Only*.
- **Automatic collapse order** as the window narrows: (1) contextual labels collapse to icons; (2) the labels of New, Sort, View and Filter collapse; (3) the Details label collapses; (4) items move into "…", starting with the right-most contextual button, then Filter, View, Sort. **Never overflow**: New, the clipboard group (items 2–7), "…" and Details. The clipboard group is always icon-only (Windows).
- Disabled base items are dimmed, never removed (Windows); contextual items are removed when not applicable.
- **Tooltips**: "Title (shortcut)" with the effective chord, for example "Cut (⌘X)", "Rename (fn F2)", "Details pane (⌥⌘I)"; no shortcut → title only. VoiceOver: the bar is an `NSAccessibility` toolbar, each button has its title as label and the shortcut as help.
- **Customization** (`view.customizeCommandBar`, replaces the Windows 10 Quick Access Toolbar, CMD-048): *View ▸ Customize Command Bar…* opens MacExplorer's own sheet, because the chrome is custom and not an `NSToolbar` (D-17; the native customization palette and toolbar context menu that CMD-001, CMD-048, CMD-510 and OPS-122 assumed are not available). The sheet lists every command of kind action, toggle or submenu from §2, grouped by category; the user can add, remove and reorder base items, choose the label mode and *Restore Defaults* (asks for confirmation, D-10). Contextual groups are not customizable (they follow §6.2). Stored by `CommandBarLayoutStore` in ExplorerStores (D-30).
- **Keyboard**: `F6` reaches the bar; `←`/`→` move between buttons, `Space`/`↩` activate, `↓` opens ▾ menus (§3.1).

---

## 7. Shortcut conflict audit

Every place where the Windows key (or an earlier research proposal) could not be mapped 1:1. "Superseded" names research proposals that this appendix overrides; the affected research text stays unchanged (IDs are stable), this table is authoritative.

| # | Windows key / proposal | Naive Mac mapping | Problem | Resolution | IDs |
|---|---|---|---|---|---|
| 1 | Ctrl+Shift+1…8 (layouts) | `⇧⌘1`…`⇧⌘8` | `⇧⌘3/4/5/6/7` are system screenshot (and unknown-owner) hotkeys on physical keys | `⌃⇧1`…`⌃⇧8` (literal Ctrl); Finder preset adds `⌘1`–`⌘4`. views.md `⌃⌘1…8` superseded (those are Group By) | CMD-315, VIEW-010, MENUS-G19, MENUS-G21 |
| 2 | Ctrl+1…9 (tab *n*) | `⌘1`…`⌘9` | Finder uses `⌘1`–`⌘4` for views; AZERTY digits are positional on Windows | Windows preset `⌘1`…`⌘9`; Finder preset unbound; AZERTY positional fallback (§1.3 rule 14) | CMD-317, TAB-014, MENUS-G7 |
| 3 | Ctrl+D (delete) | `⌘D` | Finder `⌘D` = Duplicate; a Mac user would lose files | Not mapped; `⌘D` = Duplicate; delete = `⌘⌫` / `⌦` | CMD-309, OPS-021, OPS-075, DEV-095 |
| 4 | Delete (to Recycle Bin) | `⌫` | The Mac `⌫` is Windows Backspace | `⌦` (fn-⌫, responder-level) and `⌘⌫` | CMD-008, OPS-075 |
| 5 | Backspace (Back) | `⌫` | Would clash with text deletion; Finder users expect nothing | `⌫[L]` only in the item list/tree (Windows preset), setting; Finder preset: nothing | CMD-302, NAV-091 |
| 6 | Shift+Delete (permanent) | `⇧⌫` | Not a Mac convention | `⇧⌦[L]` and `⌥⌘⌫` (Finder "Delete Immediately") | CMD-335, OPS-076, DEV-097 |
| 7 | Ctrl+E (search) | `⌘E` | Finder `⌘E` = Eject | `⌘F` / `F3`; `⌘E` = Eject. SRCH-002 `⌘E` search superseded | CMD-310, SRCH-002 |
| 8 | Ctrl+R (refresh) | `⌘R` | Finder `⌘R` = Show Original / Show in Enclosing Folder | Refresh `⌘R` + `F5`; Open File Location / Show Original `⌥⌘R`; Finder preset swaps them. PANE-053, PANE-155, DEV-177 `⌘R` superseded; PANE-066 "refresh without ⌘R" superseded | CMD-328, CMD-345, NAV-073, NAV-125, SRCH-026 |
| 9 | Ctrl+Y (redo) | `⌘Y` | Finder `⌘Y` = Quick Look | Windows preset: Redo (`⇧⌘Z` shown, `⌘Y` hidden), setting; Finder preset: Quick Look. OPS-107 "default off" superseded | CMD-346, OPS-107, MAC-G005 |
| 10 | Ctrl+Shift+C (copy as path) | `⇧⌘C` | Finder `⇧⌘C` = Computer (This Mac) | Windows preset `⇧⌘C` = Copy as Path, `⌥⌘C` hidden alternate; This Mac gets `⇧⌘C` only in the Finder preset. NAV-018, OPS-014, DEV-001, PANE-007 superseded | CMD-212, CMD-355 |
| 11 | Alt+← / Alt+→ / Alt+↑ | `⌥←` `⌥→` `⌥↑` | Word navigation in text; `⌥`+arrows are the focus-only move and recursive expand in lists | `⌘[` / `⌘]` / `⌘↑`, plus `⌘←`/`⌘→`[L]; NAV-070/071/072 `⌥` aliases dropped | CMD-302, CMD-305, CMD-307, VIEW-186, VIEWS-G231 |
| 12 | Alt+D (address) | `⌥D` | Types "∂" (Option characters, rule 7) | `⌘L`, `⇧⌘G`, `F4` | CMD-300, NAV-030 |
| 13 | Alt+Enter (Properties) | `⌥↩` | Inserts a line break in text fields | `⌘I` (menu), `⌥↩[L]` only in browser views; rename field rejects it | CMD-301, MENUS-G9 |
| 14 | Alt+P / Alt+Shift+P (panes) | `⌥P` / `⌥⇧P` | Type "π" / "∏" | `⇧⌘P` (Finder Show Preview) / `⌥⌘I` (Finder Show Inspector) + `⌥⇧⌘P` hidden. views.md `⌥⇧⌘P` primary superseded (MENUS-G23 note) | CMD-304, CMD-306, VIEW-081, PANE-069 |
| 15 | Ctrl+arrows / Ctrl+Space (focus-only, toggle) | `⌃`+arrows / `⌃Space` | Mission Control / Spaces and input-source hotkeys | `⌥`+arrows[I], `⌥Space`[I]; Finder preset `⇧Space` (its `⌥Space` = full-screen Quick Look). OPS-116 `⌃`+arrows superseded | CMD-308, VIEW-186, MAC-G005 |
| 16 | Space (select focused) | Space | Mac users rely on Space = Quick Look | Space = Quick Look (documented deviation) | CMD-364, MAC-G005 |
| 17 | Enter (open) | `↩` | Finder `↩` = rename | Windows preset: Open; Finder preset / setting: Rename; Open also on `⌘↓`/`⌘O` | CMD-351, OPS-083, VIEW-195 |
| 18 | Ctrl+Plus (size all columns) | `⌘+` | `⌘+` = zoom; `⌥⌘=` = Accessibility Zoom; `⌃=` localizes to `⌃*` on German | `⌃+` (+ hidden `⌃=` for US, `⌃ Num+`). CMD-127/CMD-318 `⌃=` and VIEW-026 `⌘ keypad+`/`⌥⌘0` superseded | CMD-127, CMD-318, VIEW-026, MENUS-G4 |
| 19 | Ctrl+wheel (icon size) | `⌃`-scroll | Accessibility Zoom when enabled | `⌘`-scroll, pinch, `⌘+` / `⌘−` / `⌘0` (+ hidden `⌘=`). VIEW-011 `⌘=`/`⌘-` primaries superseded | CMD-313, VIEW-011, MENUS-G4 |
| 20 | Ctrl+Tab / Ctrl+Shift+Tab | `⌃⇥` / `⌃⇧⇥` | `"\t"`+`⌃⇧` never fires; Full Keyboard Access may take `⌃⇥` | `⌃⇥` and `"\u{19}"`+`⌃⇧`; hidden `⇧⌘]`/`⇧⌘[` (German `⇧⌘Ä`/`⇧⌘Ö`) | CMD-320, CMD-323, TAB-013, MENUS-G5, MENUS-G20 |
| 21 | Ctrl+F4 (close tab) | `⌃F4` | System "move focus to next window"; F4 is a hardware key | `⌘W` | CMD-347, TAB-004 |
| 22 | Alt+F4 (close window) | `⌥F4` | No Mac meaning | `⇧⌘W` (window), `⌘Q` (app), `⌥⌘W` close all | CMD-348, TAB-045, TAB-046 |
| 23 | F11 (full screen) | `F11` | System Show Desktop | `⌃⌘F`, fn F (system) | CMD-330, TAB-055 |
| 24 | F1 (help) | `⌘?` | `F1` = brightness without fn; `⌘?` unreachable on German | `⌘?` + hidden `F1`; system Help search `⇧⌘/` (German `⇧⌘ß`), the same chord on US layouts, which the standard Help item keeps (§1.3, whitelisted in §1.8) | CMD-356, MENUS-G6 |
| 25 | F2 / F3 / F4 / F5 / F6 | same F-keys | Need fn on Apple keyboards; F3/F4 are Mission Control/Launchpad keys | Kept, plus: Rename via menu (Finder `↩`), `⌘F`, `⌘L`/`⌥↓`, `⌘R`, `⇥` and the *Window ▸ Move Focus to Next/Previous Pane* items (no `⌥⌘⇥`, D-20) | CMD-325…CMD-329, MENUS-G12 |
| 26 | Shift+F10 / Menu key | `⇧F10` | fn needed; many Mac keyboards lack the Menu key | `⇧⌘M` (menu, plan §5.6), hidden `⇧F10`, `⌃↩` via the system *Show contextual menu* (`accessibilityPerformShowMenu`), key code 0x6E | CMD-336, CMD-366, MENUS-G16 |
| 27 | Win+E | `⌘E` global | `⌘E` is Eject and cannot be global (a system-wide `⌘E` would also take Use Selection for Find and Finder's Eject from every app); `⌃⌥⌘E` = VO-⌘-E; `⌃⌥E` in the VO namespace | Global `⌥⌘E` (physical key E, one-handed, D-05; changed by the owner from `⌃⇧⌘E`). While MacExplorer runs the hot key also takes `⌥⌘E` from other apps (Safari's Develop ▸ Empty Caches); the user can pick another chord in *Settings ▸ General*. Eject All moved to `⌥⇧⌘E` (#55). CMD-339, CMD-430, NAV-122, TAB-031, DEV-197, PANE-056 superseded | MENUS-G18 |
| 28 | Win+S (search) | `⌃⌥Space` global | VO-Space and the input-source hotkey 61 | Unassigned by default, suggestion `⌃⇧⌘F`. SRCH-093 superseded | MENUS-G18 |
| 29 | Ctrl+Num + / Ctrl+Num − (all groups) | `⌃ Num+` | `⌃+` is size-to-fit | `⌃⌘→` / `⌃⌘←` | CMD-361, VIEW-052 |
| 30 | Num * / Num + / Num − (tree) | main-row `* + -` | Main-row keys feed type-ahead (`-draft.txt`) | Keypad key codes only [N]; `⌥→` / `→` / `←` on keyboards without a keypad | CMD-359, CMD-360, MENUS-G13 |
| 31 | Ctrl+drag / Shift+drag / Alt+drag | `⌃`/`⇧`/`⌥`-drag | `⌃`-click is the secondary click; on the Mac `⌥` means copy | `⌥` copy, `⌘` (and `⇧`) move, `⌥⌘` alias (Finder convention; documented) | CMD-303, CMD-312, CMD-337, OPS-023 |
| 32 | Right-button drag menu | right-drag | Trackpads cannot right-drag; `⌃`-drag starts a context menu | Right-drag with a mouse, `⌃⌥` held at the drop, or *Always ask what to do on drop*. OPS-025 / PANE-026 `⌃`-drag superseded | CMD-401, OPS-025 |
| 33 | Ctrl+click (toggle) | `⌃`-click | Secondary click on the Mac | `⌘`-click | CMD-373, VIEW-181 |
| 34 | Alt+double-click (Properties) | `⌥`-double-click | Finder: open and close the window | Windows preset: Properties; Finder preset: Finder behaviour (setting) | CMD-372, PANE-106 |
| 35 | Ctrl+Enter (new window, undocumented) | `⌘↩` | Mac/Safari convention: `⌘↩` = new tab | `⌘↩` = Open in New Tab, `⌥⌘↩` = Open in New Window. TAB-027 `⇧⌘↩` and TAB-032 `⌘↩`-new-window superseded | CMD-204, CMD-370 |
| 36 | Middle-click | middle button | Trackpads and Magic Mouse have none | Middle button plus `⌘`-click (navigation pane, breadcrumb, Home tiles) and `⌘`-double-click (content) | CMD-411, TAB-028, NAV-016 |
| 37 | Move to / Copy to (Alt, H, M / C) | `⌃⌥⌘M` / `⌃⌥⌘C` | VO-⌘-M / VO-⌘-C | Unassigned; suggestions `⌃⇧⌘M` / `⌃⇧⌘C`. OPS-017/OPS-018 superseded | MENUS-G23, A11Y-G042 |
| 38 | Open in Terminal (no key) | `⌃⌥⌘T` | VO-⌘-T | Unassigned; suggestion `⌃⇧⌘T`. NAV-077, DEV-128 superseded | MENUS-G23 |
| 39 | New Text Document (no key) | `⌃⌥⌘N` | `⌃⌥` namespace | Unassigned; suggestion `⌃⇧⌘N` | CMD-002, MENUS-G23 |
| 40 | Sort By (no Windows key; Finder `⌃⌥⌘1`–`7`) | `⌃⌥⌘1`…`⌃⌥⌘9` | VO-⌘-digit; `⌃⌥⌘8` = Invert Colors | `⌃⌥⌘1`…`⌃⌥⌘7` kept for Finder parity, VoiceOver-annotated; *Avoid VoiceOver keys* → `⌥⌘1`…`⌥⌘7`. VIEW-040 `…9` superseded | MENUS-G17, MENUS-G19 |
| 41 | Find in current folder (proposal `⌃⌥⌘F`) | `⌃⌥⌘F` | VO namespace | Unassigned (`⌘F` already searches the current folder by default). SEARCH-G004 proposal superseded | SEARCH-G004, MENUS-G17 |
| 42 | Invert Selection (no key) | — | OPS-114 found no free key | `⌥⇧⌘A` (free; family of `⌥⌘A` Select None) | CMD-015, VIEW-190 |
| 43 | Paste as New File (proposal `⌥⇧⌘V`) | `⌥⇧⌘V` | Standard Paste and Match Style in text fields | Menu only; `⌥⇧⌘V` stays Paste and Match Style (text) | OPS-008, OPS-G002 |
| 44 | Rotate left/right in Gallery (proposal `⌥⌘L`/`⌥⌘R`) | `⌥⌘L` / `⌥⌘R` | Downloads / Open File Location | Unassigned (command bar and context menu); Quick Look and Preview keep their own rotate keys | PANE-065, DEV-145 |
| 45 | Home page (proposal `⇧⌘H`) | `⇧⌘H` | Finder `⇧⌘H` = Home folder | `⇧⌘H` = Home Folder, `⌥⇧⌘H` = Home page. PANE-003 superseded | PANE-003, NAV-076 |
| 46 | Text size (proposal `⌃⌘=`/`⌃⌘-`/`⌃⌘0`) | as proposed | `⌃⌘0` = Group By (None); `=` localizes badly | `⌃⌘+` (+ hidden `⌃⌘=`) / `⌃⌘−`; Default Size without key | A11Y-G081, VIEWS-G241 |
| 47 | Favourite tags (Finder `⌃1`–`⌃7`, `⌃0`) | `⌃1`…`⌃7`, `⌃0` | Latent system "Switch to Desktop *n*"; MENUS-G19 "never ⌃+digit" | Not adopted (D-19): no default binding in either preset, MENUS-G19's "never ⌃+digit" rule holds (§1.3 rule 6). Tags are applied from the File ▸ Tags row, the context menu, the details pane and the tag editor (`file.editTags`); a user may assign the keys in *Settings ▸ Keyboard* (latent badge). MAC-G024 keyboard proposal superseded | MAC-G024, MENUS-G15, MENUS-G19 |
| 48 | Move tab left/right (proposal `⌃⇧PgUp/PgDn`) | same | On laptops typed as fn+`⌃⇧↑/↓`, which can collide with window tiling | Kept (full keyboards; Chrome/Edge convention); menu items as fallback; latent badge when tiling keys are active | A11Y-G043, MENUS-G19 |
| 49 | Performance HUD (proposal `⌃⌥⌘P`) | `⌃⌥⌘P` | Full Keyboard Access pass-through | No key (debug menu only) | VIEWS-G285, MENUS-G16 |
| 50 | ⌘D / ⌥⌘D duplicate tab | `⌘D` / `⌥⌘D` | File command / system Dock hiding | Duplicate Tab unbound | TAB-009 |
| 51 | Close other tabs (proposal `⌥⌘W`) | `⌥⌘W` | Finder "Close All" | `⌥⌘W` = Close All Windows; close others = `⌥`-click on a close button | TAB-010, TAB-046 |
| 52 | Show All Tabs `⇧⌘\` | `⇧⌘\` | No native tabbing (`tabbingMode = .disallowed`) | Not provided | TAB-001, MENUS-G1 |
| 53 | Put Back in Trash (Finder `⌘⌫`) | `⌘⌫` | Windows Delete in the bin = permanent delete | Windows preset: `⌘⌫`/`⌦` = Delete Permanently… (confirm), Restore unbound; Finder preset: `⌘⌫` = Restore. DEV-099 "do not reuse" respected in the Windows preset | CMD-284, DEV-099 |
| 54 | Reopen closed tab (no Windows key) | `⇧⌘T` | Finder `⇧⌘T` = Show Tab Bar | Windows preset: Reopen Closed Tab; Finder preset: Always Show Tab Bar | CMD-375, TAB-080 |
| 55 | Eject All (proposal `⌥⌘E`) | `⌥⌘E` | The global new-window shortcut `⌥⌘E` (D-05) is taken by the system before the app sees it | `⌥⇧⌘E` in both presets; a normal File menu item below Eject (an `[⌥]` alternate must be `⌘E` plus `⌥`) | DEV-015, DEVICES-G7 |
| 56 | Focus cycling alternative (plan `⌥⌘⇥`) | `⌥⌘⇥` | Close to the system `⌘⇥` app switcher family | Not provided (D-20): focus cycling is `F6` / `⇧F6`, `⇥` / `⇧⇥` and the *Window ▸ Move Focus to Next/Previous Pane* items | CMD-329, NAV-092 |
| 57 | Show Context Menu (plan `⇧⌘M`) | `⇧⌘M` | none known | Adopted as the menu key equivalent of `window.showContextMenu`, the Menu key / `⇧F10` equivalent (D-20) | CMD-366 |
| 58 | Ctrl+Insert / Shift+Insert | `⌃Help` / `⇧Help` | Help key only on PC keyboards | Not bound by default (assignable) | CMD-341, CMD-342, OPS-001 |
| 59 | Ctrl+F1 (ribbon), Alt KeyTips, F10 menu | — | No ribbon on the Mac; menu bar focus is the system `⌃F2` | Not applicable; Help menu search and menu type-select | CMD-047, CMD-049, CMD-350, CMD-357, CMD-358 |
| 60 | Win+arrows (snap), Win+D, Win+number, Alt+Tab | — | System-level on both platforms | macOS tiling, Mission Control, Dock, `⌘⇥`; Window menu items | CMD-353, CMD-435, CMD-438, CMD-439, TAB-054 |
| 61 | Esc during a pending cut (Windows keeps the cut) | `⎋` | Windows keeps the cut on Esc; on the Mac `⎋` cancels the pending action | Deliberate Mac deviation: `⎋` in the item list or tree ends the cut ghosting, the file URLs stay on the pasteboard and a later Paste copies (§3.1); documented in *Help ▸ Coming from Windows* (`help.comingFromWindows`) and the user guide | CMD-003, OPS-003, VIEW-141 |
| 62 | Services shortcuts of other apps (Safari `⇧⌘L`, Stickies `⇧⌘Y`) | — | Our key equivalents shadow them inside MacExplorer | Accepted (Finder does the same) | MENUS-G22 |
| 63 | Option-produced characters (`⌥L` = `@`, `⌥5` = `[` on German) | `⌥`-letter shortcuts | Would swallow typing | No `⌥`-only menu equivalents (rule 7); type-ahead uses `event.characters` with dead-key composition; nav.md `charactersIgnoringModifiers` superseded | MENUS-G8 |
| 64 | Brackets on German (`⌘[`, `⇧⌘[`) | `⌘[` | Needs `⌥` on German | Automatic localization: `⌘Ö`/`⌘Ä`, `⇧⌘Ö`/`⇧⌘Ä`; never `{ }` | MENUS-G1, MENUS-G5 |
| 65 | Status bar `⌘/`, Hidden items `⇧⌘.` on German | as is | `⌘/` becomes `⌘ß`; unlocalized it would land on `⇧⌘7` (system) | Localization stays on; menus show `⌘ß` | MENUS-G1, MENUS-G6 |
| 66 | Conflict dialog access keys (Alt+R/S/L) | `⌘R` / `⌘S` / `⌘L` in the sheet | Same chords as Refresh / Save Search / Edit Address | Sheet scope wins while attached (§1.4 precedence); no default button | OPS-059, A11Y-G013 |
| 67 | Properties dialog Ctrl+1…9 | `⌘1`…`⌘9` | Same chords as Go to tab *n* | Scope P (Properties window is key) | CMD-452, A11Y-G015 |
| 68 | Find Command or Folder… (command palettes elsewhere use `⇧⌘P`) | `⌥⌘P` | `⇧⌘P` is Preview Pane, as in Finder, and `⌥⇧⌘P` Details Pane; in Finder `⌥⌘P` is Show Path Bar, which has no command here because the address bar is always shown | `⌥⌘P` in both presets | PAL-001 |

---

## 8. Open issues

Entries resolved by the decision log were removed: `⌥⌘⇥` (D-20), `⇧⌘M` (D-20), German terminology and "Properties" / „Eigenschaften“ (D-12), cloud wording (D-13), Filter ▾ in every location (D-14), Columns layout (D-15), Check for Updates (D-16), command bar customization sheet (D-17), empty tab-strip double-click (D-18), `⌃1`–`⌃7` tag keys (D-19) and responder-level keys shown in menus (D-21). Issue 6 (key name `files.confirmTrash`) was removed because Appendix B now uses the decision-log name. Numbers are stable identifiers that other documents cite.

1. **SF Symbol availability.** A few chosen names need SF Symbols 4/5 (`externaldrive.badge.icloud`, `keyboard.badge.ellipsis`, `clock.badge.xmark`, `person.2.badge.gearshape`, `slider.horizontal.below.square.filled.and.square`, `bubble.left.and.text.bubble.right`, `app.badge.checkmark`, `eraser.line.dashed`, `arrow.left.and.line.vertical.and.arrow.right`, `arrow.right.and.line.vertical.and.arrow.left`). All should exist on macOS 26; the catalog integrity test (§1.8) resolves every name and fails on a missing one, in which case the nearest older symbol is substituted in `SymbolCatalog`.
2. **Finder preset Sort/Group digit order** (Name, Kind, Date Last Opened, Date Added, Date Modified, Size, Tags) is taken from Finder's View menu of recent macOS releases; verify on macOS 26 before the preset ships.
3. **`⌘S` Save Search** is enabled only while a search or tag view is shown; confirm that no future document-like feature needs `⌘S`.
4. **`⌘⌫` in the Trash vs D-07.** D-07 says "`⌘⌫` always moves to the Trash". Inside the Trash that is meaningless, and this appendix routes `⌘⌫` there to `file.deletePermanently` (Windows preset, with confirmation, CMD-284) or `trash.restore` (Finder preset). The catalog reads D-07 as "outside the Trash, independent of `keyboard.deleteKeyAction`"; the decision log should say so explicitly.
5. **Empty Trash without confirmation removed (D-10).** "Permanent delete always confirms" rules out Finder's `⌥⇧⌘⌫` (`trash.emptyWithoutConfirmation` was dropped; CMD-023 stays with `trash.empty`). Finder users who press `⌥⇧⌘⌫` now get nothing; registering it as a hidden alternate of `trash.empty` (which confirms) would keep the muscle memory without violating D-10. Decide.

<!-- Issue 6 was removed (see above); the list restarts at 7 so that cited numbers stay stable. -->

7. **German "Paste".** Resolved by D-39: „Einsetzen“ (edit.paste, edit.pasteAlias „Alias einsetzen“, edit.pasteAsNewFile „Als neue Datei einsetzen“).
8. **Share vs network sharing in German.** Following D-12, the Share command and menu (`share.share`, `share.shareMenu`) are „Teilen“ and `tools.sharingSettings` names the macOS pane (`Einstellungen für „Teilen“ …`). Network file sharing (SMB shares, a Windows concept) keeps „Freigabe“ in `share.advancedSharing` („Erweiterte Freigabe …“), which is also the macOS German term („Dateifreigabe“). Confirm that D-12's "Share = Teilen" is meant for the Share command only.
9. **Texts outside this appendix that must follow it.** (a) Plan §5.6 (*Drag and drop*) still says spring-loaded folders open after the system delay, without the gating of §3.5 (`files.drag.springLoadedFolders` for folders, segments, pins and the navigation buttons; tabs and navigation-pane expansion always; trigger `accessibility.springLoading`). (b) VIEW-041's German list (features/03-views.md) reads „Zugriffsdatum“; the catalog now uses Appendix C's column title „Letzter Zugriff“ for `sort.byDateAccessed` / `group.byDateAccessed`, and adds `sort.byDateLastOpened` / `group.byDateLastOpened` („Zuletzt geöffnet“) for the Finder preset's `⌃⌥⌘3` / `⌃⌘3`. (c) OPS-104 says hard links are not created in 1.0; `file.newHardLink` (P2) now exists. (d) `network.forgetPassword` is „Gespeichertes Passwort entfernen …“ instead of the proposal „Passwort vergessen …“ (08-devices open issue 3), which German users read as "forgot password". (e) `nav.expandToOpenFolder` now uses Appendix B's label „Zum geöffneten Ordner erweitern“ (05-panes open issue 2); German Windows says „Erweitern, um Ordner zu öffnen“, so D-12's "Windows terms for Windows-only concepts" would favour that wording; if the decision log prefers it, Appendix B and this row change together.
10. **`drive.ejectForWindows` as `[⌥]` of `drive.eject` in context menus.** `drive.eject` carries `⌘E` while the alternate has no key equivalent, so AppKit cannot fold the pair (an alternate needs the same key equivalent as its base, or both need none) and the §1.8 alternate test fails for the context-menu layout. Either context menus carry no key equivalents at all (the menu bar keeps them), or Eject for Windows becomes a normal item shown for FAT/exFAT volumes. Decide.
