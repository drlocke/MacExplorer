[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.7 Command surfaces: command bar, ribbon mapping, context menus, Send To, Open With, keyboard

This area specifies every surface through which a command is reached: the Windows 11 command bar (row 3 of the window, custom chrome, D-17), the mapping of the Windows 10 ribbon onto the Mac menu bar, the context menu engine and its per-target layouts, *Send To ▸*, *Open With ▸* and the Choose Application sheet, Quick Actions, Services and custom actions, the menu bar and the Dock menu, and the complete keyboard layer (presets, customization, layout localization, conflicts with macOS and VoiceOver, global hotkey, dialog keys). The command data itself — Command IDs, titles, SF Symbols, chords, menu and context-menu layouts, command-bar items — is the binding catalog of Appendix A; setting keys are those of Appendix B. The verbs behind the commands (copy, rename, delete, mount, extract, …) are specified by their owning areas and appear here only as cross-references (`→ specified in …`), so that every research ID of `menus.md` and `gaps-menus.md` is accounted for exactly once. Packages: the catalog and layouts live in ExplorerCore, resolution and validation in ExplorerModel, the shared menu builder in ExplorerDesign, the command bar in ExplorerChromeUI, sheets and Settings tabs in ExplorerDialogsUI, handlers in ExplorerCommands, Launch Services and system-shortcut access in ExplorerSystem, persistence (`KeyBindingsStore`, `CommandBarLayoutStore`, `CustomActionsStore`) in ExplorerStores, and the menu bar, global hotkey and key-routing hooks in the app target.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| CMD-001 | Command bar container | P0 | full | ExplorerChromeUI(CommandBarView) |
| CMD-012 | See more (…) menu | P1 | full | ExplorerChromeUI(CommandBarView) |
| CMD-019 | Command bar button states and tooltips | P1 | full | ExplorerChromeUI(CommandBarView) |
| CMD-048 | Quick Access Toolbar (QAT) → Customize Command Bar | P1 | full | ExplorerDialogsUI(CustomizeCommandBarSheet) |
| CMD-510 | Default toolbar and command bar layout (Windows 11 order) | P0 | full | ExplorerCore(CommandBarLayout) |
| CMD-047 | Ribbon minimise/expand, "Show the ribbon", Ctrl+F1 | P2 | n/a | docs(FEATURES.md) |
| CMD-049 | KeyTips (Alt navigation of the ribbon) | P2 | n/a | App(MainMenuBuilder) |
| CMD-105 | Share › Send › Fax | P2 | n/a | docs(FEATURES.md) |
| CMD-175 | Optional "Ribbon panel" UI and the ribbon-to-menu mapping | P2 | n/a | ExplorerCore(CommandCatalog) |
| CMD-190 | Windows 11 modern context menu (structure) | P0 | full | ExplorerDesign(ContextMenuBuilder) |
| CMD-191 | "Show more options" (classic Windows 10 context menu) | P0 | full | ExplorerDesign(ContextMenuBuilder) |
| CMD-256 | "Show more options" item (itself) | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-192 | Extended verbs (Shift held while opening the menu) | P1 | full | ExplorerDesign(ContextMenuBuilder) |
| CMD-246 | Icon row commands (Cut / Copy / Paste / Rename / Share / Delete) | P0 | full | ExplorerDesign(ContextMenuBuilder) |
| CMD-205 | "Manage file ▸" flyout | P2 | full | ExplorerCore(ContextMenuLayout) |
| CMD-194 | Context menu customisation | P2 | full | ExplorerDialogsUI(SettingsFilesTab) |
| CMD-193 | Access keys in context menus and menus | P2 | partial | ExplorerDesign(ContextMenuBuilder) |
| CMD-196 | Multi-selection limit for Open/Print/Edit (MultipleInvokePromptMinimum) | P2 | full | ExplorerCommands(FileCommandHandler) |
| CMD-336 | Context menu (Shift+F10) | P1 | full | ExplorerCommands(WindowCommandHandler) |
| CMD-366 | Menu (Application) key | P2 | partial | ExplorerBrowserUI(KeyInputRouting) |
| CMD-418 | Touch: long-press / press-and-hold = right-click | P2 | n/a | docs(FEATURES.md) |
| CMD-511 | Context menu default layout (Mac compact style) | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-270 | Single file | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-271 | Multiple files | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-272 | Folder | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-273 | Folder background (empty area of a folder view) | P0 | full | ExplorerCore(ContextMenuLayout) |
| CMD-277 | Shortcut (`.lnk`, Finder alias, symlink) | P1 | full | ExplorerCore(ContextMenuLayout) |
| CMD-278 | Executable / Mac application bundle / script | P1 | partial | ExplorerCore(ContextMenuLayout) |
| CMD-253 | Install verbs (fonts, certificates, packages, drivers) | P2 | partial | ExplorerCommands(ToolsCommandHandler) |
| CMD-279 | Image file | P1 | full | ExplorerCore(ContextMenuLayout) |
| CMD-280 | Zip archive (and `.7z/.rar/.tar*`) | P1 | full | ExplorerCore(ContextMenuLayout) |
| CMD-282 | Disk image | P1 | full | ExplorerCore(ContextMenuLayout) |
| CMD-209 | Send to ▸ (mechanics) | P1 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-210 | Send to › Compressed (zipped) folder | P1 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-211 | Send to › Desktop (create shortcut) | P1 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-213 | Send to › Documents | P1 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-216 | Send to › Mail recipient | P2 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-217 | Send to › Fax recipient | P2 | n/a | docs(FEATURES.md) |
| CMD-218 | Send to › Bluetooth device | P2 | partial | ExplorerCommands(ShareCommandHandler) |
| CMD-220 | Send to › Removable / optical / network drives | P1 | full | ExplorerCommands(ShareCommandHandler) |
| CMD-201 | Open with ▸ | P0 | full | ExplorerCommands(FileCommandHandler) |
| CMD-202 | "Choose another app" dialog | P1 | full | ExplorerDialogsUI(ChooseApplicationSheet) |
| CMD-203 | "Always use this app" / change default app | P1 | full | ExplorerSystem(ApplicationService) |
| CMD-195 | Third-party context menu extensions → Quick Actions and custom actions | P2 | partial | ExplorerCommands(ToolsCommandHandler) |
| CMD-257 | Mac-native context menu additions (Quick Look, Tags, Services …) | P1 | full | ExplorerDesign(ContextMenuBuilder) |
| CMD-500 | MacExplorer (application) menu | P0 | full | App(MainMenuBuilder) |
| CMD-501 | File menu | P0 | full | App(MainMenuBuilder) |
| CMD-502 | Edit menu | P0 | full | App(MainMenuBuilder) |
| CMD-503 | Edit › Find submenu (Search Tools) | P1 | full | App(MainMenuBuilder) |
| CMD-504 | View menu | P0 | full | App(MainMenuBuilder) |
| CMD-505 | Go menu | P0 | full | App(MainMenuBuilder) |
| CMD-506 | Tools menu | P1 | partial | App(MainMenuBuilder) |
| CMD-507 | Window menu | P0 | full | App(MainMenuBuilder) |
| CMD-508 | Help menu | P1 | full | App(MainMenuBuilder) |
| CMD-000 | Keymap policy and presets | P0 | full | ExplorerCore(KeyBindingPreset) |
| CMD-520 | Complete binding table (Windows preset) | P0 | full | ExplorerCore(CommandCatalog) |
| CMD-377 | Mac standard app shortcuts | P0 | full | App(MainMenuBuilder) |
| MENUS-G2 | Canonical versus effective shortcut in the KeyBindingRegistry | P0 | full | ExplorerModel(EffectiveShortcutResolver) |
| MENUS-G3 | Shortcut reachability probe and "Shortcut Diagnostics" window | P1 | full | ExplorerModel(ShortcutReachabilityProbe) |
| MENUS-G15 | Runtime detection of system shortcuts (symbolic hotkeys) | P1 | full | ExplorerSystem(SystemShortcutService) |
| MENUS-G16 | Additions to the reserved-combination list | P0 | full | ExplorerCore(ReservedChords) |
| MENUS-G22 | Services shortcuts and user App Shortcuts (NSUserKeyEquivalents) | P2 | full | ExplorerModel(EffectiveShortcutResolver) |
| MENUS-G23 | Corrected default bindings (delta to CMD-520 and the other areas) | P0 | full | ExplorerCore(KeyBindingPreset) |
| MENUS-G14 | Keyboard layout test matrix | P0 | full | App(KeymapLayoutE2ETests) |
| MENUS-G1 | Automatic key-equivalent localization (measured on German) and policy | P0 | full | App(MainMenuBuilder) |
| MENUS-G4 | Zoom and "Size all columns to fit" with `+`, `-`, `=` on all layouts | P1 | full | App(MainMenuBuilder) |
| MENUS-G5 | Bracket bindings: Back/Forward and Previous/Next Tab | P0 | full | ExplorerCore(KeyShortcut) |
| MENUS-G6 | `.` `/` `?` `\` `` ` `` `<` bindings, the Help shortcut and the window-cycling key | P1 | full | App(MainMenuBuilder) |
| MENUS-G7 | Digit-row bindings on AZERTY | P0 | full | App(DigitRowFallback) |
| MENUS-G8 | Option-produced characters must stay typeable | P0 | full | ExplorerCore(KeyBindingRules) |
| MENUS-G11 | Input methods, dead keys and marked text | P1 | full | ExplorerBrowserUI(KeyInputRouting) |
| MENUS-G12 | F-key bindings on Mac keyboards (fn/Globe, standard function keys, Touch Bar) | P1 | full | ExplorerDesign(KeyEquivalentFormatter) |
| MENUS-G13 | Numpad-only Windows bindings on keyboards without a keypad | P2 | full | ExplorerChromeUI(NavigationPaneViewController) |
| MENUS-G9 | Function keys, arrows, Return and Forward Delete versus text fields | P0 | full | ExplorerBrowserUI(KeyInputRouting) |
| MENUS-G10 | Cut/Copy/Paste/Undo must be nil-targeted standard actions | P0 | full | App(MainMenuBuilder) |
| CMD-349 | Cancel (Esc) | P0 | full | ExplorerBrowserUI(KeyInputRouting) |
| MENUS-G17 | VoiceOver: keep default bindings out of the VO namespace (⌃⌥) | P1 | full | ExplorerCore(KeyBindingPreset) |
| MENUS-G19 | Mission Control, Spaces and window tiling versus view, group and navigation bindings | P0 | full | ExplorerCore(KeyBindingPreset) |
| MENUS-G20 | Full Keyboard Access and "Keyboard navigation" | P1 | partial | ExplorerChromeUI(ExplorerWindowController) |
| MENUS-G21 | Screenshot shortcuts versus Windows Ctrl+Shift+digit | P0 | full | ExplorerCore(ReservedChords) |
| MENUS-G24 | System and assistive-technology collision matrix | P0 | full | App(KeymapLayoutE2ETests) |
| MENUS-G18 | Global "open MacExplorer" hotkey (Win+E) and other global hotkeys | P1 | partial | App(GlobalHotKeyController) |
| CMD-350 | Menu bar focus | P2 | n/a | App(MainMenuBuilder) |
| CMD-354 | Screenshot | P2 | n/a | ExplorerCore(ReservedChords) |
| CMD-433 | Win+X Quick Link menu › File Explorer | P2 | n/a | docs(FEATURES.md) |
| CMD-436 | Win+. (emoji) in rename and address fields | P2 | full | App(MainMenuBuilder) |
| CMD-437 | Win+V (clipboard history) | P2 | n/a | docs(FEATURES.md) |
| CMD-440 | Win+Ctrl+F | P2 | n/a | docs(FEATURES.md) |
| CMD-442 | Win+PrtScn / Win+Shift+S | P2 | n/a | ExplorerCore(ReservedChords) |
| CMD-450 | F4 in dialogs | P2 | full | ExplorerDialogsUI(DialogKeyHandling) |
| CMD-451 | Ctrl+Tab / Ctrl+Shift+Tab in tabbed dialogs | P1 | full | ExplorerDialogsUI(PropertiesWindow) |
| CMD-452 | Ctrl+1…9 in tabbed dialogs | P2 | full | ExplorerDialogsUI(PropertiesWindow) |
| CMD-453 | Tab / Shift+Tab | P1 | full | ExplorerDialogsUI(DialogKeyHandling) |
| CMD-454 | Alt+underlined letter | P2 | n/a | ExplorerDialogsUI(DialogKeyHandling) |
| CMD-455 | Spacebar on a check box | P2 | full | ExplorerDialogsUI(DialogKeyHandling) |
| CMD-456 | Backspace in Open/Save dialogs | P2 | full | ExplorerDialogsUI(FolderPickerSheet) |
| CMD-457 | Arrow keys in option groups | P2 | full | ExplorerDialogsUI(DialogKeyHandling) |
| CMD-458 | Enter / Esc in dialogs | P0 | full | ExplorerDialogsUI(DialogKeyHandling) |

The table lists the 98 features specified in this area. The other 272 research IDs of `menus.md` and `gaps-menus.md` are verbs, keys and gestures owned by other areas; each appears once as a cross-reference line in its group below.

#### 6.7.1 Command bar

The Windows 11 command bar is row 3 of the window (plan §5.2): a custom view on the Liquid Glass chrome, not an `NSToolbar` (D-17). Its items, groups and overflow menu are the data of Appendix A §6; the verbs behind the buttons are specified by their owning areas (cross-references at the end of this group).

**CMD-001 · Command bar container** — `P0` · `full` · owner: ExplorerChromeUI(CommandBarView)
- Behaviour:
  - Visible by default in every window (`ui.commandBar.visible` = true, global); *View ▸ Command Bar / Hide Command Bar* (`view.commandBar`, „Befehlsleiste“ / „Befehlsleiste ausblenden“, `⌥⌘T`) toggles it in all windows at once.
  - **Base layout**, left to right (Appendix A §6.1): New ▾ (split button: primary click = New Folder, the ▾ part opens New ▸; disabled in Home, This Mac, Network, Trash, search results and archives on read-only volumes) | Cut · Copy · Paste · Rename · Share · Delete (icon-only; Paste enabled only with files on the pasteboard and a writable location; Rename enabled for one or more items; Share enabled for files and folders; `⌥`-click on Delete = Delete Permanently…; inside the Trash the Delete button is Delete Permanently…) | Sort ▾ | View ▾ | Filter ▾ (in every location, D-14; highlighted while a filter is active) | separator only when a contextual group follows | contextual groups | flexible space | See more "…" | Details (toggle, pressed while the details pane is shown).
  - **Contextual groups** (Appendix A §6.2) appear and disappear — they are never shown disabled — for: This Mac, Network (with host / mounted-share additions), Trash, Gallery, search results or tag view, inside an archive or with an archive selected, library, images-only selection, disk-image selection, ejectable-volume selection. Location groups come first, then selection groups; a plain folder has none. Contextual buttons show icon and label while space allows.
  - **Labels** (`view.commandBarLabels`): Automatic (default) · Always Show Labels · Icons Only („Automatisch“ · „Beschriftungen immer anzeigen“ · „Nur Symbole“). The clipboard group is always icon-only.
  - **Narrowing order** (Automatic): (1) contextual labels collapse to icons, (2) labels of New, Sort, View and Filter collapse, (3) the Details label collapses, (4) items move into "…", starting with the right-most contextual button, then Filter, View, Sort. New, the clipboard group, "…" and Details never overflow.
  - **Keyboard**: F6 reaches the bar in the focus cycle (D-20); `←`/`→` move between buttons, Space/`↩` activate, `↓` opens a ▾ menu.
  - **Secondary click** on the bar opens Appendix A §5.29: Command Bar Labels ▸ · Customize Command Bar… · Hide Command Bar.
  - **Accessibility**: the bar is an accessibility toolbar; every button has its localized title as label and the effective shortcut as help; contextual group changes are not announced as focus changes.
- Mac implementation: `CommandBarView` builds its items from `CommandBarLayout` (ExplorerCore) and the user layout `ui.commandBar.items` (`CommandBarLayoutStore`, ExplorerStores, D-30). Enablement, check state and titles come from `CommandRegistry.state(for:in:)` with the window's `CommandContext` (location, selection kinds, pasteboard); the contextual groups are recomputed from the same context on each selection or location change, on the same main-actor turn. Borderless glass buttons with SF Symbols from `SymbolCatalog`; ▾ items pop up an `NSMenu` built from the same Command IDs as the menu bar; `ObservationTracker` bridges the `@Observable` models.
- Notes: The research's `NSToolbar` / `NSMenuToolbarItem` / `NSToolbarItemGroup` design and the native overflow chevron are superseded by the custom chrome (D-17, plan §5.2). Deviations from Windows: Filter ▾ in every location (D-14); Share enabled for folders (AirDrop sends folders); label modes and customization (Windows 11 has none). Dependencies: CMD-012, CMD-019, CMD-048, CMD-510, OPS-122.

**CMD-012 · See more (…) menu** — `P1` · `full` · owner: ExplorerChromeUI(CommandBarView)
- Behaviour: The icon-only "…" button (`view.seeMore`, "See More" / „Mehr anzeigen“) opens, in this order (Appendix A §6.3): Undo ⟨action⟩ (disabled when there is nothing to undo) · Pin to Quick Access (the current folder when nothing is selected) | Select All · Select None · Invert Selection | Properties… · Options (= `app.settings`, title "Options" / „Optionen“, opens Settings on the General tab) | *(This Mac and Network)* Map Network Drive… · Disconnect Network Drive… · Add a Network Location… | *(with a selection)* Copy as Path · Compress to ZIP File · Open in Terminal | the overflowed bar items in bar order (a ▾ item becomes a submenu) | Customize Command Bar…. Items carry the same titles, states and shortcuts as in the menu bar. "…" never overflows itself.
- Mac implementation: an `NSMenu` popped up below the button (`popUp(positioning:at:in:)`); keyboard `↓`, Space or `↩` on the focused button opens it.
- Notes: The Windows wording "Options" is used only here and for Tools ▸ Folder Options… (`app.settings` title variants).

**CMD-019 · Command bar button states and tooltips** — `P1` · `full` · owner: ExplorerChromeUI(CommandBarView)
- Behaviour:
  - Disabled base items are dimmed, never removed (Windows); contextual items are removed when they do not apply.
  - Enablement is the same `CommandState` as in the menu bar and the context menus: Cut, Copy, Rename and Delete need a selection; Paste needs files on the pasteboard and a writable location; New and Paste are disabled in read-only locations; Share is enabled for files and folders; Rename stays enabled for a multiple selection (numbered rename).
  - Tooltips read "Title (effective chord)", for example "Cut (⌘X)" / „Ausschneiden (⌘X)“, "Rename (fn F2)" (MENUS-G12), "Details Pane (⌥⌘I)"; the German keyboard shows localized chords ("Back (⌘Ö)"); App Shortcuts overrides appear (MENUS-G22); a command without a chord shows only its title.
- Mac implementation: tooltip text from `KeyEquivalentFormatter` + `EffectiveShortcutResolver`; the same string is the button's `accessibilityHelp`.
- Notes: Windows disables Share for folders; MacExplorer enables it (deviation, CMD-007).

**CMD-048 · Quick Access Toolbar (QAT) → Customize Command Bar** — `P1` · `full` · owner: ExplorerDialogsUI(CustomizeCommandBarSheet)
- Behaviour:
  - *View ▸ Customize Command Bar…* (`view.customizeCommandBar`, „Befehlsleiste anpassen …“; also in See more and the bar's context menu) opens MacExplorer's own sheet (D-17). It lists every command of kind action, toggle or submenu from the catalog, grouped by category, with a search field; the user adds, removes and reorders base items (drag and drop or Add/Remove buttons), chooses the label mode and can *Restore Defaults* („Standard wiederherstellen“), which asks for confirmation (D-10).
  - Every Windows 10 QAT command (Undo, Redo, Delete, Properties, New Folder, Rename) can be added, so a ribbon user can rebuild the QAT. "Show below the Ribbon" and "Minimize the Ribbon" have no equivalent (no ribbon).
  - Contextual groups are not customizable. "…" (See more) cannot be removed, because it holds the overflow and the entry to this sheet.
  - The layout is global (all windows update immediately) and persists across launches; *Reset All Settings…* with its first check box restores the default layout (Appendix B §B.5.8).
- Mac implementation: SwiftUI sheet hosted in `NSHostingView`; `CommandBarLayoutStore` (versioned JSON in `~/Library/Application Support/MacExplorer`, base directory injectable). Unknown Command IDs in a stored layout are dropped with a log entry (category `stores`); an unreadable file falls back to the default layout.
- Notes: The research's native `NSToolbar` customization palette and toolbar context menu (Icon and Text / Icon Only / Text Only) are not available with the custom chrome (D-17); the label modes replace them.

**CMD-510 · Default toolbar and command bar layout (Windows 11 order)** — `P0` · `full` · owner: ExplorerCore(CommandBarLayout)
- Behaviour: A new user sees the Windows 11 row order: tab strip in the title-bar row → navigation bar (Back, Forward, Up, Refresh, address bar with history ▾, search field) → command bar with the default items New ▾ | Cut, Copy, Paste, Rename, Share, Delete | Sort ▾ | View ▾ | Filter ▾ | *contextual* | … ‖ Details. `ui.commandBar.items` defaults to exactly this list (Appendix B §B.3.1).
- Mac implementation: `CommandBarLayout.default` in ExplorerCore; the navigation bar and tab strip belong to ExplorerChromeUI (NAV, TAB areas).
- Notes: The research's layout options A/B (unified `NSToolbar` vs. titlebar accessory) are superseded by the custom three-row chrome of plan §5.2.

Cross-references:

- **CMD-002 · New ▾ menu** → specified in File operations: OPS-096, OPS-095 — `file.newMenu` "New ▾" split button; primary click = `file.newFolder` (⇧⌘N); bar behaviour in CMD-001
- **CMD-003 · Cut** → specified in File operations: OPS-002, OPS-003 — `edit.cut` ⌘X; icon-only bar button (CMD-001)
- **CMD-004 · Copy** → specified in File operations: OPS-001 — `edit.copy` ⌘C; icon-only bar button (CMD-001)
- **CMD-005 · Paste** → specified in File operations: OPS-004 — `edit.paste` ⌘V, `edit.moveItemHere` ⌥⌘V [⌥]; icon-only bar button (CMD-001)
- **CMD-006 · Rename** → specified in File operations: OPS-083, OPS-091 — `file.rename` F2 (multi-selection = numbered rename); icon-only bar button (CMD-001)
- **CMD-007 · Share** → specified in Devices, network, cloud and integrations: DEV-138 — `share.share` "Share…" / „Teilen …“, system share picker anchored to the button, enabled for files and folders
- **CMD-008 · Delete (split: Recycle / Permanently delete)** → specified in File operations: OPS-075, OPS-076 — `file.moveToTrash` ⌘⌫ · ⌦[L]; ⌥-click on the bar button = `file.deletePermanently` (always confirms, D-10)
- **CMD-009 · Sort ▾ menu** → specified in Views, sorting, grouping and selection: VIEW-041 — `sort.menu` "Sort ▾"
- **CMD-010 · View ▾ menu** → specified in Views, sorting, grouping and selection: VIEW-001, VIEW-080 — `view.layoutMenu` "View ▾": the eight layouts ⌃⇧1…⌃⇧8, `view.compact`, `view.showMenu` ▸; no Columns or Gallery layout (D-15)
- **CMD-011 · Filter ▾ (Home / Recommended)** → specified in Views, sorting, grouping and selection: VIEW-064, VIEW-065 — `view.filterMenu` "Filter ▾", part of the base bar in every location (D-14)
- **CMD-013 · Undo (command)** → specified in File operations: OPS-106, OPS-107 — `edit.undo` ⌘Z / `edit.redo` ⇧⌘Z (⌘Y hidden); first item of "See more" (CMD-012)
- **CMD-014 · Pin to Quick access (command bar)** → specified in Navigation pane, Home, panes and Properties: PANE-043 — `file.pinToQuickAccess` ⌃⌘T (title toggles to Unpin)
- **CMD-015 · Select all / Select none / Invert selection** → specified in File operations: OPS-112, OPS-113, OPS-114 — `select.all` ⌘A, `select.none` ⌥⌘A, `select.invert` ⌥⇧⌘A
- **CMD-016 · Properties (command)** → specified in Navigation pane, Home, panes and Properties: PANE-106 — `file.properties` "Properties…" / „Eigenschaften …“ ⌘I
- **CMD-017 · Options (Folder Options)** → specified in Views, sorting, grouping and selection: VIEW-097 — `app.settings` ⌘, (title "Options" / „Optionen“ in See more)
- **CMD-018 · Details toggle button (23H2+)** → specified in Navigation pane, Home, panes and Properties: PANE-069 — `view.detailsPane` ⌥⌘I; the "Details" toggle at the far right of the bar is specified in CMD-001

#### 6.7.2 Contextual command bar buttons

The Windows 11 contextual command bar buttons. Their appearance rules (conditions, order, labels) are part of CMD-001 and Appendix A §6.2; the verbs are specified by their owning areas.

Cross-references:

- **CMD-020 · Set as background (images)** → specified in Devices, network, cloud and integrations: DEV-144 — `image.setDesktopPicture`; contextual group rules in CMD-001
- **CMD-021 · Rotate left / Rotate right (images)** → specified in Devices, network, cloud and integrations: DEV-145 — `image.rotateLeft` / `image.rotateRight` (no default keys)
- **CMD-022 · Extract all (compressed folders)** → specified in Devices, network, cloud and integrations: DEV-083 — `archive.extractAll` "Extract All…"
- **CMD-023 · Empty Recycle Bin (Recycle Bin location)** → specified in Devices, network, cloud and integrations: DEV-100 — `trash.empty` "Empty Trash…" ⇧⌘⌫, always confirms; no ⌥⇧⌘⌫ variant (D-10)
- **CMD-024 · Restore all items / Restore the selected items (Recycle Bin)** → specified in Devices, network, cloud and integrations: DEV-099 — `trash.restoreAll` (no selection) / `trash.restore` "Restore Selected Items" (with a selection)
- **CMD-025 · Recycle Bin properties (Recycle Bin location)** → specified in Devices, network, cloud and integrations: DEV-101; File operations: OPS-079 — `trash.settings` → Settings ▸ Files ▸ Delete and Trash (`files.trash.removeImmediately`, `files.confirmTrash`)
- **CMD-026 · Mount (disk images)** → specified in Devices, network, cloud and integrations: DEV-033, DEV-035 — `drive.mount` „Aktivieren“ (D-12)
- **CMD-027 · Eject (removable, optical, mounted images)** → specified in Devices, network, cloud and integrations: DEV-014 — `drive.eject` ⌘E „Auswerfen“ (D-12)
- **CMD-028 · Open in Terminal (folder / background)** → specified in Devices, network, cloud and integrations: DEV-128; Navigation and address bar: NAV-077 — `tools.openInTerminal`, no default key (suggestion ⌃⇧⌘T, MENUS-G23); app from `integrations.terminalApp`
- **CMD-029 · Search options ▾ / Close search (search results)** → specified in Search: SRCH-082, SRCH-083 — `search.optionsMenu`, `search.save` (⌘S in search/tag views), `search.close` (⎋ in the search field)
- **CMD-030 · AI actions / Ask Copilot (contextual, 24H2/25H2)** → specified in Devices, network, cloud and integrations: DEV-130, DEV-137 — `tools.intelligenceMenu` "AI Actions" / „KI-Aktionen“ (context menu only, never on the bar)
- **CMD-031 · Network / This PC contextual commands in the command bar** → specified in Devices, network, cloud and integrations: DEV-008, DEV-044 — This Mac / Network groups: `network.connectToServer` ⌘K, `network.disconnectNetworkDrive`; See more network items (CMD-012)
- **CMD-032 · Gallery contextual commands** → specified in Navigation pane, Home, panes and Properties: PANE-058, PANE-064 — `view.galleryCollection` "Collection ▾", `image.addPhonePhotos`
- **CMD-033 · Drag Tray / share-on-drag (25H2)** → specified in File operations: OPS-040; Devices, network, cloud and integrations: DEV-140 — `files.drag.dropTray` (default off)

#### 6.7.3 Windows 10 ribbon mapping

The Windows 10 ribbon (File menu, Home, Share, View, contextual and location tabs, Quick Access Toolbar) is not reproduced as a UI. Every ribbon command is mapped to a Command ID in the Mac menu bar (and, where Windows 11 has it, the command bar or a context menu); the cross-reference lines of this group are the mapping table (ribbon command → owning feature → Mac menu item). Windows-only ribbon commands have no command and are documented in docs/FEATURES.md.

**CMD-175 · Optional "Ribbon panel" UI and the ribbon-to-menu mapping** — `P2` · `n/a` · owner: ExplorerCore(CommandCatalog)
- Behaviour:
  - No ribbon and no optional "Ribbon panel" exist in MacExplorer (not HIG-conformant; Appendix A §2 "Not provided"); there is no *View ▸ Show Ribbon Panel* command.
  - Every ribbon research ID CMD-040…CMD-174 is either listed in the feature IDs of at least one Command ID that appears in the menu bar, or is one of the documented not-applicable commands: Open new window in new process (CMD-040), ribbon minimise (CMD-047), KeyTips (CMD-049), Fax (CMD-105), Offline Files (part of CMD-072), Cast to device (CMD-147), Access media (CMD-153), Optimize (CMD-158), Run as different user / Troubleshoot compatibility (part of CMD-172), Homegroup (CMD-174).
  - *Help ▸ Coming from Windows* contains a "Where did the ribbon commands go?" table generated from the same mapping (ribbon tab ▸ group ▸ command → Mac menu path and chord).
- Mac implementation: an ExplorerCore test walks the research IDs CMD-040…CMD-174 and asserts the rule above against `CommandCatalog` feature IDs and the not-applicable list; the help table is rendered from the catalog.
- Notes: Documented in docs/FEATURES.md with the Mac alternatives: the command bar (Windows 11 layout), the menu bar and Help ▸ Search. The QAT is replaced by *Customize Command Bar…* (CMD-048).

**CMD-047 · Ribbon minimise/expand, "Show the ribbon", Ctrl+F1** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: There is no ribbon to minimise; Ctrl+F1 is not mapped (CMD-357).
- Mac implementation: none.
- Notes: Documented in docs/FEATURES.md; closest Mac alternative: *View ▸ Hide Command Bar* (`view.commandBar`, `⌥⌘T`) to reclaim the space.

**CMD-049 · KeyTips (Alt navigation of the ribbon)** — `P2` · `n/a` · owner: App(MainMenuBuilder)
- Behaviour: No KeyTips and no Alt access-key badges (ribbon, Windows 11 command bar or context menu). The replacements: the system search field of the Help menu finds and runs every command (all commands are in the menu bar, principle 2), menu type-select (typing the first letters of an item), and Full Keyboard Access / Keyboard navigation for the command bar (CMD-001). *Help ▸ Coming from Windows* says "Use Help ▸ Search to run any command" / „Nutze Hilfe ▸ Suchen, um einen beliebigen Befehl auszuführen“.
- Mac implementation: `NSApp.helpMenu` is set so that AppKit adds the search field; no menu item is excluded from the menu bar except the containers listed in Appendix A §4.
- Notes: Documented in docs/FEATURES.md. CMD-358 (the KeyTips keyboard row) points here.

**CMD-105 · Share › Send › Fax** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: No Fax command (macOS removed fax support); no Send To entry either (CMD-217).
- Mac implementation: none.
- Notes: Documented in docs/FEATURES.md; closest Mac alternative: Send To ▸ Mail Recipient (`share.email`) or Print… (`file.print`).

Cross-references:

- **CMD-040 · File menu › Open new window ▸ (Open new window / Open new window in new process)** → specified in Tabs and windows: TAB-030, TAB-057 — File ▸ New Window `file.newWindow` ⌘N; "Open new window in new process" not applicable (one process)
- **CMD-041 · File menu › Open Windows PowerShell ▸ (Open Windows PowerShell / Open Windows PowerShell as administrator)** → specified in Devices, network, cloud and integrations: DEV-128 — File ▸ Open in Terminal `tools.openInTerminal`; "as administrator" not applicable for GUI (scripts: `tools.runInTerminalAsAdmin`)
- **CMD-042 · File menu › Change folder and search options (Options)** → specified in Views, sorting, grouping and selection: VIEW-097 — App menu ▸ Settings… ⌘, and Tools ▸ Folder Options… (`app.settings`)
- **CMD-043 · File menu › Help ▸ (Help / About Windows) and the ribbon "?" button** → specified in Mac integration: MAC-G084 — Help ▸ MacExplorer Help `help.macExplorerHelp` ⌘? (F1 hidden, MENUS-G6); "About Windows" → `app.about`
- **CMD-044 · File menu › Delete history ▸ (Recent location list / Address bar history)** → specified in Navigation and address bar: NAV-064; Navigation pane, Home, panes and Properties: PANE-051 — `address.clearHistory`, Go ▸ Recent Folders ▸ Clear Menu (`go.clearRecentFolders`), Tools ▸ Clear History… (`tools.clearHistory`, confirms, D-10)
- **CMD-045 · File menu › Close** → specified in Tabs and windows: TAB-004, TAB-045, TAB-046 — File ▸ Close Tab `tab.close` ⌘W ([⌥] Close All Windows `window.closeAll` ⌥⌘W), Close Window `window.closeWindow` ⇧⌘W
- **CMD-046 · File menu › Frequent places (right column)** → specified in Navigation and address bar: NAV-142 — Go ▸ Frequent Folders ▸ `go.frequentFolders` (also in the Dock menu)
- **CMD-060 · Home › Clipboard › Pin to Quick access** → specified in Navigation pane, Home, panes and Properties: PANE-043 — File ▸ Pin to Quick Access `file.pinToQuickAccess` ⌃⌘T
- **CMD-061 · Home › Clipboard › Copy** → specified in File operations: OPS-001 — Edit ▸ Copy `edit.copy` ⌘C
- **CMD-062 · Home › Clipboard › Paste** → specified in File operations: OPS-004 — Edit ▸ Paste `edit.paste` ⌘V
- **CMD-063 · Home › Clipboard › Cut** → specified in File operations: OPS-002 — Edit ▸ Cut `edit.cut` ⌘X
- **CMD-064 · Home › Clipboard › Copy path** → specified in File operations: OPS-014 — Edit ▸ Copy as Path `edit.copyAsPath` ⇧⌘C (⌥⌘C hidden)
- **CMD-065 · Home › Clipboard › Paste shortcut** → specified in File operations: OPS-009 — Edit ▸ Paste Alias `edit.pasteAlias` ⌃⌘V
- **CMD-066 · Home › Organize › Move to ▾** → specified in File operations: OPS-017, OPS-019 — Edit ▸ Move To ▸ `edit.moveTo` / Move to Folder… `edit.moveToFolder` (no default key)
- **CMD-067 · Home › Organize › Copy to ▾** → specified in File operations: OPS-018, OPS-019 — Edit ▸ Copy To ▸ `edit.copyTo` / Copy to Folder… `edit.copyToFolder` (no default key)
- **CMD-068 · Home › Organize › Delete ▾ (Recycle / Permanently delete / Show recycle confirmation)** → specified in File operations: OPS-075, OPS-076, OPS-077 — File ▸ Move to Trash `file.moveToTrash`, [⌥] Delete Permanently… `file.deletePermanently`, Show Delete Confirmation `trash.showDeleteConfirmation`
- **CMD-069 · Home › Organize › Rename** → specified in File operations: OPS-083 — File ▸ Rename `file.rename` F2
- **CMD-070 · Home › New › New folder** → specified in File operations: OPS-095 — File ▸ New Folder `file.newFolder` ⇧⌘N
- **CMD-071 · Home › New › New item ▾** → specified in File operations: OPS-096 — File ▸ New ▸ `file.newMenu`
- **CMD-072 · Home › New › Easy access ▾** → specified in Navigation pane, Home, panes and Properties: PANE-043; Devices, network, cloud and integrations: DEV-044, DEV-058, DEV-109 — Easy access ▾ is split: File ▸ Pin to Quick Access, Tools ▸ Map Network Drive…, File ▸ Include in Library ▸; Always available offline / Sync / Work offline not applicable
- **CMD-073 · Home › Open › Properties ▾ (Properties / Remove properties)** → specified in Navigation pane, Home, panes and Properties: PANE-106, PANE-129 — File ▸ Properties… `file.properties` ⌘I, File ▸ Remove Properties… `file.removeProperties`
- **CMD-074 · Home › Open › Open ▾ (Open / Open with list / Choose another app)** → specified in Devices, network, cloud and integrations: DEV-184; this area: CMD-201, CMD-202 — File ▸ Open `file.open` ⌘O, Open With ▸ `file.openWith`, Choose Another App… `file.chooseAnotherApp`
- **CMD-075 · Home › Open › Edit** → specified in Devices, network, cloud and integrations: DEV-150 — File ▸ Edit / Edit with %@ `file.edit`
- **CMD-076 · Home › Open › History (File History)** → specified in Devices, network, cloud and integrations: DEV-154 — File ▸ Browse Time Machine Backups… `file.browseTimeMachine`
- **CMD-077 · Home › Select › Select all / Select none / Invert selection** → specified in File operations: OPS-112, OPS-113, OPS-114 — Edit ▸ Select All / Select None / Invert Selection
- **CMD-100 · Share › Send › Share** → specified in Devices, network, cloud and integrations: DEV-138 — File ▸ Share ▸ `share.shareMenu`; command bar `share.share`
- **CMD-101 · Share › Send › Email** → specified in Devices, network, cloud and integrations: DEV-141 — Send To ▸ Mail Recipient `share.email` (CMD-216)
- **CMD-102 · Share › Send › Zip** → specified in Devices, network, cloud and integrations: DEV-086 — File ▸ Compress To ▸ ZIP File `archive.compressToZip`; Send To ▸ Compressed (zipped) Folder (CMD-210)
- **CMD-103 · Share › Send › Burn to disc** → specified in Devices, network, cloud and integrations: DEV-038 — Tools ▸ Disk Image ▸ Burn to Disc… `drive.burnToDisc` (only with a burner)
- **CMD-104 · Share › Send › Print** → specified in Devices, network, cloud and integrations: DEV-147 — File ▸ Print… `file.print` ⌘P
- **CMD-106 · Share › Share with › Remove access / Specific people… / (Homegroup view / view and edit / Stop sharing)** → specified in Devices, network, cloud and integrations: DEV-056 — File ▸ Give Access To ▸ `share.giveAccessMenu` (Remove Access, Specific People…); Homegroup items not applicable
- **CMD-107 · Share › Share with › Advanced security** → specified in Devices, network, cloud and integrations: DEV-159 — Give Access To ▸ Advanced Sharing… `share.advancedSharing`; Properties ▸ Security ▸ Advanced
- **CMD-120 · View › Panes › Navigation pane ▾ (Navigation pane / Expand to open folder / Show all folders / Show libraries)** → specified in Views, sorting, grouping and selection: VIEW-080, VIEW-123, VIEW-124, VIEW-125 — View ▸ Navigation Pane ▸ `nav.menu` (Navigation Pane ⌃⌘S, Expand to Open Folder, Show All Folders, Show Libraries)
- **CMD-121 · View › Panes › Preview pane** → specified in Navigation pane, Home, panes and Properties: PANE-081 — View ▸ Preview Pane `view.previewPane` ⇧⌘P
- **CMD-122 · View › Panes › Details pane** → specified in Navigation pane, Home, panes and Properties: PANE-069 — View ▸ Details Pane `view.detailsPane` ⌥⌘I
- **CMD-123 · View › Layout gallery (8 view modes)** → specified in Views, sorting, grouping and selection: VIEW-001, VIEW-010 — View ▸ the eight layouts ⌃⇧1…⌃⇧8
- **CMD-124 · View › Current view › Sort by ▾** → specified in Views, sorting, grouping and selection: VIEW-041 — View ▸ Sort By ▸ `sort.menu`
- **CMD-125 · View › Current view › Group by ▾** → specified in Views, sorting, grouping and selection: VIEW-050 — View ▸ Group By ▸ `group.menu`
- **CMD-126 · View › Current view › Add columns ▾** → specified in Views, sorting, grouping and selection: VIEW-021, VIEW-022 — View ▸ Columns ▸ `column.menu`, Choose Details… `column.chooseDetails`
- **CMD-127 · View › Current view › Size all columns to fit** → specified in Views, sorting, grouping and selection: VIEW-026 — View ▸ Size All Columns to Fit `column.sizeAllToFit` ⌃+ (MENUS-G4)
- **CMD-128 · View › Show/hide › Item check boxes** → specified in Views, sorting, grouping and selection: VIEW-083 — View ▸ Show ▸ Item Check Boxes `view.itemCheckBoxes`
- **CMD-129 · View › Show/hide › File name extensions** → specified in Views, sorting, grouping and selection: VIEW-084 — View ▸ Show ▸ File Name Extensions `view.fileNameExtensions` (shown by default, D-08)
- **CMD-130 · View › Show/hide › Hidden items** → specified in Views, sorting, grouping and selection: VIEW-085 — View ▸ Show ▸ Hidden Items `view.hiddenItems` ⇧⌘.
- **CMD-131 · View › Show/hide › Hide selected items** → specified in Views, sorting, grouping and selection: VIEW-086 — View ▸ Hide Selected Items / Unhide Selected Items `view.hideSelected`
- **CMD-132 · View › Options ▾ (Change folder and search options)** → specified in Views, sorting, grouping and selection: VIEW-097 — `app.settings` ⌘,
- **CMD-133 · Compact view / Show ▸ (Windows 11 View ▾ extras)** → specified in Views, sorting, grouping and selection: VIEW-012 — View ▸ Compact View `view.compact`; View ▸ Show ▸ `view.showMenu`
- **CMD-140 · Search Tools › Search › Location group (This PC / Current folder / All subfolders / Search again in ▾)** → specified in Search: SRCH-074 — Edit ▸ Find ▸ Search In ▸ `search.scopeMenu`, Search Again In ▸
- **CMD-141 · Search Tools › Search › Refine group (Date modified ▾ / Kind ▾ / Size ▾ / Other properties ▾)** → specified in Search: SRCH-075, SRCH-076, SRCH-077, SRCH-078 — Search Options ▸ Date Modified / Kind / Size / Other Properties
- **CMD-142 · Search Tools › Search › Options group (Recent searches ▾ / Advanced options ▾ / Save search / Open file location)** → specified in Search: SRCH-079, SRCH-080, SRCH-081 — Recent Searches ▸, Advanced Options ▸, Save Search… `search.save`, Open File Location `file.openFileLocation` ⌥⌘R
- **CMD-143 · Search Tools › Search › Close search** → specified in Search: SRCH-030 — Edit ▸ Find ▸ Close Search `search.close`
- **CMD-144 · Picture Tools › Manage › Rotate left / Rotate right** → specified in Devices, network, cloud and integrations: DEV-145 — File ▸ Image ▸ Rotate Left / Rotate Right
- **CMD-145 · Picture Tools › Manage › Slide show** → specified in Devices, network, cloud and integrations: DEV-146 — View ▸ Slide Show `media.slideShow` ⌥⌘Y
- **CMD-146 · Picture Tools › Manage › Set as background** → specified in Devices, network, cloud and integrations: DEV-144 — File ▸ Image ▸ Set as Desktop Picture
- **CMD-147 · Picture/Music/Video Tools › Cast to device ▾ (Play To)** → specified in Devices, network, cloud and integrations: DEV-148 — Cast to device: no command (AirPlay only inside the media preview), documented in docs/FEATURES.md
- **CMD-148 · Music Tools › Play › Play all / Play / Add to playlist** → specified in Devices, network, cloud and integrations: DEV-149 — File ▸ Media ▸ Play / Play All / Add to Music Playlist… (`media.menu`)
- **CMD-149 · Video Tools › Play › Play all / Play / Add to playlist** → specified in Devices, network, cloud and integrations: DEV-149 — File ▸ Media ▸ Play / Play All (videos)
- **CMD-150 · Computer tab › Network › Map network drive ▾ (Map network drive… / Disconnect network drive…)** → specified in Devices, network, cloud and integrations: DEV-044, DEV-045 — Go ▸ Connect to Server… ⌘K, Tools ▸ Map Network Drive… `network.mapNetworkDrive`, Tools ▸ Network ▸ Reconnect at Login `network.reconnectAtLogin`
- **CMD-151 · Computer tab › Network › Disconnect network drive…** → specified in Devices, network, cloud and integrations: DEV-048 — Tools ▸ Disconnect Network Drive… `network.disconnectNetworkDrive`
- **CMD-152 · Computer tab › Network › Add a network location** → specified in Devices, network, cloud and integrations: DEV-049 — Tools ▸ Add a Network Location… `network.addNetworkLocation`
- **CMD-153 · Computer tab › Network › Access media ▾ (Connect to a media server / media server list)** → specified in Devices, network, cloud and integrations: DEV-057 — Access media (DLNA): no command, documented in docs/FEATURES.md
- **CMD-154 · Computer tab › Location › Properties / Open / Rename** → specified in Devices, network, cloud and integrations: DEV-016, DEV-018 — Volume Rename… (`file.rename` title "Rename Volume…"), Properties… ⌘I, Open
- **CMD-155 · Computer tab › System › Open Settings / Uninstall or change a program / System properties / Manage** → specified in Devices, network, cloud and integrations: DEV-008, DEV-190 — Tools ▸ System ▸ (System Settings…, About This Mac, Disk Utility, Activity Monitor), Uninstall `tools.uninstallApp`
- **CMD-156 · Network tab (Network folder)** → specified in Devices, network, cloud and integrations: DEV-041, DEV-057, DEVICES-G3 — Tools ▸ Network ▸ `network.menu` (Open Device Webpage, Remote Desktop…, Network Settings…)
- **CMD-157 · Drive Tools › Manage › Protect › BitLocker ▾ (Turn on BitLocker / Manage BitLocker / Unlock drive / Back up recovery key / Change password…)** → specified in Devices, network, cloud and integrations: DEV-024 — Tools ▸ Drive ▸ Encrypt “%@”… / Decrypt “%@”… (`drive.encrypt` / `drive.decrypt`)
- **CMD-158 · Drive Tools › Manage › Optimize** → specified in Devices, network, cloud and integrations: DEV-020 — Optimize drives: no command, documented in docs/FEATURES.md
- **CMD-159 · Drive Tools › Manage › Cleanup (Disk Cleanup)** → specified in Devices, network, cloud and integrations: DEV-021 — Tools ▸ Drive ▸ Clean Up… `drive.cleanUp`, Tools ▸ System ▸ Storage Settings… `tools.storageSettings`
- **CMD-160 · Drive Tools › Manage › Format** → specified in Devices, network, cloud and integrations: DEV-017 — Tools ▸ Drive ▸ Format… `drive.format`
- **CMD-161 · Drive Tools › Media › AutoPlay** → specified in Devices, network, cloud and integrations: DEV-025 — Tools ▸ Drive ▸ Open AutoPlay… `drive.openAutoPlay`
- **CMD-162 · Drive Tools › Media › Eject** → specified in Devices, network, cloud and integrations: DEV-014 — File ▸ Eject `drive.eject` ⌘E
- **CMD-163 · Drive Tools › Media › Finish burning / Erase this disc** → specified in Devices, network, cloud and integrations: DEV-038 — Tools ▸ Disk Image ▸ Finish Burning / Erase Disc… (optical media only)
- **CMD-164 · Compressed Folder Tools › Extract › Extract To gallery / Extract all** → specified in Devices, network, cloud and integrations: DEV-081, DEV-083 — File ▸ Extract To ▸ `archive.extractToMenu`, Extract All… `archive.extractAll`
- **CMD-165 · Recycle Bin Tools › Manage › Empty Recycle Bin / Recycle Bin properties; Restore › Restore all items / Restore the selected items** → specified in Devices, network, cloud and integrations: DEV-099, DEV-100, DEV-101 — App menu ▸ Empty Trash… / Trash Settings…, File ▸ Restore / Restore All Items
- **CMD-166 · Library Tools › Manage › Manage library** → specified in Devices, network, cloud and integrations: DEV-108 — Tools ▸ Libraries ▸ Manage Library… `tools.manageLibrary`
- **CMD-167 · Library Tools › Manage › Set save location ▾** → specified in Devices, network, cloud and integrations: DEV-112 — Tools ▸ Libraries ▸ Set Save Location ▸ `tools.setSaveLocation`
- **CMD-168 · Library Tools › Manage › Optimize library for ▾ (General items / Documents / Music / Pictures / Videos)** → specified in Devices, network, cloud and integrations: DEV-108; Views, sorting, grouping and selection: VIEW-071 — Tools ▸ Libraries ▸ Optimize Library For ▸ `tools.optimizeLibraryFor`
- **CMD-169 · Library Tools › Manage › Show in navigation pane / Change icon / Restore settings** → specified in Devices, network, cloud and integrations: DEV-111 — Tools ▸ Libraries ▸ Show in Navigation Pane / Change Icon… / Restore Settings
- **CMD-170 · Shortcut Tools › Manage › Open file location** → specified in Devices, network, cloud and integrations: DEV-177, DEV-178 — File ▸ Open File Location (title "Show Original") `file.openFileLocation` ⌥⌘R, Fix Alias… `file.fixAlias`
- **CMD-171 · Application Tools › Manage › Pin to taskbar** → specified in Devices, network, cloud and integrations: DEV-151 — Tools ▸ Add to Dock `tools.addToDock`
- **CMD-172 · Application Tools › Manage › Run as administrator ▾ (Run as administrator / Troubleshoot compatibility)** → specified in Devices, network, cloud and integrations: DEV-190 — Tools ▸ Run in Terminal / Run in Terminal as Administrator / Open Using Rosetta; GUI elevation and compatibility troubleshooter not applicable
- **CMD-173 · Disk Image Tools › Manage › Mount / Burn** → specified in Devices, network, cloud and integrations: DEV-033, DEV-037 — Tools ▸ Disk Image ▸ Mount / Verify / Burn… (`drive.mount`, `drive.verifyImage`, `drive.burnImage`)
- **CMD-174 · Homegroup tab (Windows 7 to 10 1709)** → specified in Devices, network, cloud and integrations: DEV-059 — Homegroup: no command, documented in docs/FEATURES.md
- **CMD-357 · Ribbon toggle** → specified in this area: CMD-047 — Ctrl+F1 ribbon toggle: not applicable
- **CMD-358 · KeyTips** → specified in this area: CMD-049 — KeyTips: replaced by the Help menu search and menu type-select

#### 6.7.4 Context menu architecture

One builder produces every context menu of the app from the declarative per-target layouts of Appendix A §5 (`ContextMenuLayout`). The entries below define the mechanics; the per-target lists follow in the next group.

**CMD-190 · Windows 11 modern context menu (structure)** — `P0` · `full` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour:
  - **Invocation**: secondary click (right-click, `⌃`-click, two-finger click/tap), `⇧F10`, the PC Menu key, `⌃↩` (system "Show contextual menu") and `⇧⌘M` (`window.showContextMenu`, D-20). Keyboard invocation opens the menu at the focused element's rectangle.
  - **Target**: a secondary click on an unselected item selects it first; on empty space it clears the selection and opens the background menu (VIEW-192).
  - **Composition**: the builder evaluates each item of the target kind's layout against the target (selection kinds, UTType conformance, volume capabilities, location, pasteboard, availability): items whose handler reports hidden are dropped, items that are merely unavailable are disabled; leading, trailing and doubled separators collapse. The first item of the Open group is **bold** (default verb). Items show SF Symbols and their effective key equivalents (responder-level keys via D-21). With more than one target the count-aware titles are used ("Open 5 Items" / „5 Objekte öffnen“, "Move 5 Items to Trash" / „5 Objekte in den Papierkorb legen“).
  - **Style** `files.contextMenu.style`: *Compact (Windows 11, "More Options" submenu)* (default) or *Full (Windows 10 classic)* (CMD-191); Option alternates (CMD-192); optional icon row (CMD-246); Manage File grouping (CMD-205).
  - **Responsiveness**: opening a menu performs no synchronous disk I/O beyond cached resource values; dynamic submenus (Open With, Send To, Quick Actions, Services, Share) are filled when they open.
  - Type-select works inside an open menu (CMD-193).
- Mac implementation: `ContextMenuBuilder` (ExplorerDesign, shared by BrowserUI and ChromeUI) turns a `ContextMenuLayout` (ExplorerCore) plus `CommandRegistry` states into an `NSMenu`; shown with `NSMenu.popUpContextMenu(_:with:for:)` from `menu(for:)`, or `popUp(positioning:at:in:)` for keyboard invocation; `accessibilityPerformShowMenu()` on item list, tree, tab strip, breadcrumb, column header and group header; bold default verb via `attributedTitle` with `NSFont.boldSystemFont(ofSize: NSFont.menuFontSize)`; dynamic submenus via `NSMenuDelegate.menuNeedsUpdate(_:)`.
- Notes: Windows 11's two-stage menu ("Show more options" replaces the menu) is not reproduced: the HIG discourages menus that replace themselves; the "More Options ▸" submenu is the Mac form (CMD-256). Dependencies: VIEW-192, A11Y-G045, OPS-123 (file-operation placement follows this entry).

**CMD-191 · "Show more options" (classic Windows 10 context menu)** — `P0` · `full` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour:
  - Style *Full (Windows 10 classic)* inlines the "More Options" items at the position of the submenu, framed by separators, so every command is at the top level.
  - Independently of the setting, a secondary click with `⌥` or `⇧` held, and `⇧F10` with `⌥` held, open the full style once.
  - There is never a two-stage menu; the compact style's "More Options ▸" submenu is always present when it has visible children (CMD-256).
- Mac implementation: the same builder with the style parameter `.full` for that invocation (`NSEvent.modifierFlags` at the time of the click).
- Notes: The Windows 11 registry tweak that makes the classic menu the default corresponds to the setting `files.contextMenu.style` = full. CMD-338 (Shift+right-click) points here.

**CMD-256 · "Show more options" item (itself)** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: "More Options ▸" (`file.moreOptionsMenu`, „Weitere Optionen“) is the last group before Move to Trash / Properties in the compact style of every item menu, with the per-target contents of Appendix A §5 ([MORE-FILE]: Print…, Send To ▸, Create Alias, Copy Path As ▸ | Give Access To ▸, Restore Previous Versions…, Check Security… | Show in Finder; folders add Include in Library ▸, Customize This Folder…, New Disk Image from “%@”…, Folder Actions Setup…). It is hidden when all its children are hidden, and it is not a menu-bar item (container only, Appendix A §4).
- Mac implementation: a submenu item whose children are evaluated like top-level items.
- Notes: The Windows accelerator hint "Shift+F10" is not shown on the item; `⇧F10` opens the menu itself (CMD-336).

**CMD-192 · Extended verbs (Shift held while opening the menu)** — `P1` · `full` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour:
  - Holding `⌥` while a context menu is open swaps these items live (Appendix A §5.1; the menu bar carries the same `[⌥]` alternates where these items appear there, except that Eject has no alternate there: Eject All is a normal item below it): Open ↔ Open and Close Window („Öffnen und Fenster schließen“), Open With ▸ ↔ Always Open With ▸ („Immer öffnen mit“), Copy as Path ↔ Copy as Pathname (Unquoted) („Als Pfadname ohne Anführungszeichen kopieren“), Move to Trash ↔ Delete Permanently… („Endgültig löschen …“), Open in Terminal ↔ Open in Terminal (New Tab), Eject ↔ Eject for Windows („Für Windows auswerfen“), AirDrop ↔ Bluetooth Device (only when that app exists, CMD-218), Paste ↔ Move Item Here („Objekt hierher bewegen“), Quick Look ↔ Quick Look in Full Screen.
  - Opened with `⌥`, Send To ▸ additionally lists the home subfolders Desktop, Documents, Downloads, Movies, Music, Pictures and Public (Windows extended Send to).
  - The Windows-only extended verbs are not applicable and not offered: Open PowerShell / command window here, Open Linux shell here, Run as different user, Open in new process, Open as Portable Device, Pin to Start.
- Mac implementation: `NSMenuItem.isAlternate = true`, same key character as the base item and the mask plus `.option`; the Send To extension is computed in `menuNeedsUpdate(_:)` from `NSEvent.modifierFlags`.
- Notes: Windows uses Shift for extended verbs; `⌥` is the Mac convention for "more options" (`⇧`-secondary-click still opens the full style, CMD-191).

**CMD-246 · Icon row commands (Cut / Copy / Paste / Rename / Share / Delete)** — `P0` · `full` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour:
  - Default `files.contextMenu.clipboardCommands` = *Menu items* (≠ Windows icon row): Cut, Copy, Paste, Rename, Share and Move to Trash appear as text items in their groups.
  - *A row of icons* („Symbolzeile“): these commands are removed from their text positions and shown as one row of icon buttons at the top of the menu (at the bottom when the menu opens upwards). Paste appears only for folders and the background; Share for files and folders; Move to Trash is Delete Permanently… inside the Trash. Each button has a tooltip "Title (chord)" and an accessibility label; `←`/`→` move between the buttons, `↩`/Space activate, `↑`/`↓` leave the row.
- Mac implementation: a custom `NSMenuItem.view` (an `NSStackView` of borderless buttons with keyboard handling); `NSMenu.presentationStyle = .palette` (macOS 14+) is evaluated first and used if it supports command buttons with tooltips and arrow-key navigation (verify; OPS-123). The open direction is derived from the invocation point, the menu's height and the screen's visible frame.
- Notes: The Windows 2026 Context Menu page offers the same text/icon choice.

**CMD-205 · "Manage file ▸" flyout** — `P2` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: With `files.contextMenu.groupManageFile` on (default off; „Selten verwendete Befehle unter „Datei verwalten“ zusammenfassen“), Compress To ▸, Copy as Path, Rotate Right, Rotate Left and Set as Desktop Picture move from their positions into a "Manage File ▸" submenu („Datei verwalten“, `file.manageFileMenu`) placed right after the Open group. Cloud items stay in the provider submenu.
- Mac implementation: a layout transform applied by the builder; `file.manageFileMenu` is a container (not in the menu bar).
- Notes: The research's three layout presets (Windows 11 2024 / grouped 2025+ / classic) are reduced to `files.contextMenu.style` plus this switch (Appendix B §B.2.6). Microsoft marked the flyout name as provisional.

**CMD-194 · Context menu customisation** — `P2` · `full` · owner: ExplorerDialogsUI(SettingsFilesTab)
- Behaviour: *Settings ▸ Files ▸ Context menus* („Kontextmenüs“) holds: Menu style (`files.contextMenu.style`), Manage File grouping (`files.contextMenu.groupManageFile`), clipboard commands as menu items or icon row (`files.contextMenu.clipboardCommands`), "Show Properties at the bottom" (`files.contextMenu.propertiesAtBottom`, default on; off moves Properties… into the first group), "Show Quick Actions and custom actions: In a submenu · In the main menu" (`files.contextMenu.quickActions`), "Show Mac additions" (`files.contextMenu.macAdditions`), and "Hide commands" (`files.contextMenu.hiddenCommands`, a check list of the built-in items, for example Send To, Create Alias, Print). A preview of the file context menu next to the controls updates as the settings change. Changes apply to the next menu without relaunch; the tab's Restore Defaults (with confirmation, D-10) resets them.
- Mac implementation: SwiftUI form; the preview is rendered by `ContextMenuBuilder` into a non-interactive list; values in `settings.v1` via `SettingsStore`.
- Notes: Mirrors the Windows 11 Insider "Context Menu" settings page (August 2026).

**CMD-193 · Access keys in context menus and menus** — `P2` · `partial` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour: Menus show no underlined mnemonics. In an open menu typing the first letters of an item selects it (native type-select); `↩` invokes, `⎋` closes. The help ("Coming from Windows") explains it.
- Mac implementation: native `NSMenu` type-select; nothing custom.
- Notes: partial: a single letter selects but does not invoke (single-key invoke is not HIG-conformant).

**CMD-196 · Multi-selection limit for Open/Print/Edit (MultipleInvokePromptMinimum)** — `P2` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: Open, Print… and Edit are never hidden for large selections. Invoking Open (↩, ⌘O, double-click, menu), Print… or Edit on more than `files.confirmOpeningMoreThan` items (default 15, range 2–1,000) first shows a sheet: "Are you sure you want to open %lld items?" / „Möchtest du wirklich %lld Objekte öffnen?“ with [Cancel] (`⎋`) and [Open] (`↩`) („Abbrechen“ / „Öffnen“); for Print the verb reads "print" / „drucken“ and the button [Print] / [Drucken]. Exactly the limit opens without asking.
- Mac implementation: check in the handlers of `file.open`, `file.print` and `file.edit` before calling ExplorerSystem; count = number of targets after resolving aliases.
- Notes: Windows hides the verbs above 15 items (`MultipleInvokePromptMinimum`); the Finder-style confirmation is safer and keeps the commands discoverable.

**CMD-336 · Context menu (Shift+F10)** — `P1` · `full` · owner: ExplorerCommands(WindowCommandHandler)
- Behaviour: *Window ▸ Show Context Menu* (`window.showContextMenu`, „Kontextmenü anzeigen“) with `⇧⌘M` (D-20), hidden `⇧F10`, the system `⌃↩` and the Menu key opens the context menu of the focused element — the focused item (or the selection) in the item list, the focused tree node, tab, breadcrumb segment, column header or group header — at that element's rectangle; with the item list focused and nothing selected it opens the background menu of the current folder. `⌥` held opens the full style.
- Mac implementation: the handler asks the focused view (through `BrowserViewControlling` / `ChromeControlling`) for its menu target and anchor rectangle; `accessibilityPerformShowMenu()` routes `⌃↩` to the same code.
- Notes: Windows Shift+F10 opens the classic menu in Windows 11; MacExplorer opens the configured style (`⌥` for full).

**CMD-366 · Menu (Application) key** — `P2` · `partial` · owner: ExplorerBrowserUI(KeyInputRouting)
- Behaviour: On PC keyboards that deliver the Menu key, pressing it in a browser view opens the focused element's context menu exactly like `⇧⌘M`.
- Mac implementation: `keyDown(with:)` checks `keyCode == 0x6E` (`kVK_ContextualMenu`) and calls `window.showContextMenu`.
- Notes: partial: most Mac keyboards have no Menu key; `⇧⌘M`, `⌃↩` and `⇧F10` are the alternatives.

**CMD-418 · Touch: long-press / press-and-hold = right-click** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: Macs have no touchscreen; there is no long-press gesture.
- Mac implementation: none.
- Notes: Documented in docs/FEATURES.md; closest Mac alternatives: two-finger click or tap on the trackpad, `⌃`-click, and `⇧⌘M` (A11Y-G113).

**CMD-511 · Context menu default layout (Mac compact style)** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Every item menu uses the same group order (Appendix A §5.1 shared blocks): **Open group** ([OPEN-FILE] / [OPEN-FOLDER]) | **Clipboard and edit** ([CLIP]: Cut, Copy, Rename, Duplicate; Paste Into Folder for folders) | **Organize and share** ([ORGANIZE-FILE]: Share ▸, Compress To ▸, Copy as Path, Add to Favorites or Pin to Quick Access) | **type-specific group** (Extract, Mount, Eject, Rotate, Set as Desktop Picture, Play, Install, Run in Terminal …) | cloud provider ▸ | AI Actions ▸ („KI-Aktionen“) | **Tags** ([TAGS]) | **Extensions** ([EXTENSIONS]: Quick Actions ▸, Services ▸) | **More Options ▸** | **Move to Trash** | **Properties…** ([TAIL]).
- Mac implementation: the shared blocks are named fragments of `ContextMenuLayout` expanded in place; a test compares every target list with Appendix A §5.
- Notes: The research's "Intelligence ▸" is named "AI Actions" / „KI-Aktionen“ (catalog `tools.intelligenceMenu`).

#### 6.7.5 Context menu layouts per target

Default (compact style) menus per target kind. The authoritative item lists are Appendix A §5.2–§5.29; the entries below state what each list must contain and the conditions that the builder evaluates. Menus of targets owned by other areas (volumes, network, navigation pane, address bar, tabs, column and group headers, Home, search results, Trash) are cross-referenced at the end of this group.

**CMD-270 · Single file** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Compact menu of one document (Appendix A §5.2): **Open** · Open With ▸ · Edit with ⟨app⟩ *(only when an editor is configured for the type, `integrations.editors`)* · Quick Look | Cut · Copy · Rename · Duplicate | Share ▸ · Compress To ▸ · Copy as Path · Add to Favorites | *type-specific* (fonts: Install Font, Install Font for All Users…; scripts and Unix executables: Run in Terminal, Run in Terminal as Administrator; audio/video: Play, Play All, Add to Music Playlist…; packages: Show Package Contents) · cloud provider ▸ *(iCloud / File Provider items)* · AI Actions ▸ *(eligible types, Apple Intelligence available)* | Tags row · Tags… | Quick Actions ▸ · Services ▸ | More Options ▸ (Print…, Send To ▸, Create Alias, Copy Path As ▸ | Give Access To ▸, Restore Previous Versions…, Check Security… | Show in Finder) | Move to Trash | **Properties…**.
- Mac implementation: target kind `.file(UTType)`; type-specific group chosen by UTType conformance (`public.font`, `public.shell-script`/`public.unix-executable`, `public.audiovisual-content`, `com.apple.package`).
- Notes: Windows modern menu (icon row, Open, Open with, Edit in Notepad, AI actions, Add to Favorites, Compress to, Copy as path, Properties, Show more options) and classic menu (Open · Print · Edit | Open with | Share | Scan… | Give access to | Restore previous versions | Send to | Cut · Copy | Create shortcut · Delete · Rename | Properties) are both covered by compact + full style.

**CMD-271 · Multiple files** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: For several targets (Appendix A §5.4) the menu contains only commands that every target supports (intersection), with count-aware titles: **Open %lld Items** · Open With ▸ *(only when all files share at least one app)* · Open in New Tab *(only when all targets are folders; "Open %lld Folders in New Tabs")* · Quick Look | Cut · Copy · Rename (numbered "Base (n)") · Batch Rename… · Duplicate | Share ▸ · Compress %lld Items To ▸ (archive named after the clicked item) · Copy as Path (all paths, one per line) · New Folder with Selection (%lld Items) | Pin to Quick Access *(all folders)* · Add to Favorites *(all files)* | image commands inline *(all images)* | Tags | Extensions | More Options ▸ (Send To ▸, Create %lld Aliases, Copy Path As ▸ | Show in Finder) | Move %lld Items to Trash | **Properties…** (combined "N Files, M Folders" sheet).
- Mac implementation: capabilities are evaluated per target and intersected before hiding/disabling.
- Notes: Windows hides Open/Print/Edit above 15 items; MacExplorer asks instead (CMD-196).

**CMD-272 · Folder** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.3: **Open** · Open in New Tab · Open in New Window | Cut · Copy · Paste Into Folder *(when the pasteboard holds files; pastes into this folder, Windows classic behaviour)* · Rename · Duplicate | Pin to Quick Access · Share ▸ · Compress To ▸ · Copy as Path | Open in Terminal · cloud provider ▸ *(cloud folders)* | Tags | Quick Actions ▸ · Services ▸ | More Options ▸ (Send To ▸, Create Alias, Include in Library ▸, Copy Path As ▸ | Give Access To ▸, Restore Previous Versions…, Customize This Folder…, New Disk Image from “%@”…, Folder Actions Setup… | Show in Finder) | Move to Trash | **Properties…**.
- Mac implementation: target kind `.folder`; packages shown as files use CMD-270 plus Show Package Contents.
- Notes: Windows shows no Share for folders; MacExplorer offers it (AirDrop sends folders).

**CMD-273 · Folder background (empty area of a folder view)** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: A secondary click on empty space clears the selection and opens (Appendix A §5.5): View ▸ (the eight layouts | Compact View) · Sort By ▸ · Group By ▸ · Refresh | Paste *(pasteboard holds files)* · Paste Alias · Paste as New File *(pasteboard holds text or an image)* | Undo ⟨action⟩ · Redo ⟨action⟩ *(when available)* | New ▸ · New Folder | Open in Terminal | Import from iPhone or iPad ▸ *(Continuity Camera)* | More Options ▸ (Pin to Quick Access (current folder), Give Access To ▸, Copy Address, Folder Actions Setup… | Show in Finder) | Customize This Folder… · Show View Options | **Properties…** (of the current folder). Read-only locations disable Paste and New.
- Mac implementation: target kind `.background(folderURL)`, chosen when the click hits no item (`indexPathForItem(at:) == nil` / `row(at:) == -1`; in Details also the empty part of a row per VIEW-183).
- Notes: Refresh is top level (Mac users lack a visible refresh gesture).

**CMD-277 · Shortcut (`.lnk`, Finder alias, symlink)** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.7: **Open** (opens the resolved target) · Show Original (`file.openFileLocation`, `⌥⌘R`) · Fix Alias… *(broken aliases only)* · Quick Look | Cut · Copy · Rename · Duplicate | Share ▸ *(target is a file)* · Copy as Path · Pin to Quick Access *(target is a folder)* or Add to Favorites *(target is a file)* | Tags | Extensions | More Options ▸ | Move to Trash | **Properties…** (opens on the Alias tab). A Windows `.lnk` file on a shared volume is treated as a shortcut when its target can be mapped (DEV-176), otherwise as a plain file.
- Mac implementation: `URLResourceValues.isAliasFile` / `isSymbolicLink`; target resolution with `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])` when the menu opens (cached for the menu's lifetime).
- Notes: Windows' Run as administrator, Pin to Start/taskbar and Troubleshoot compatibility on shortcuts are not applicable. Alias behaviour: DEV-176, DEV-177, DEV-178.

**CMD-278 · Executable / Mac application bundle / script** — `P1` · `partial` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour:
  - Application bundle (Appendix A §5.6): **Open** · Show Package Contents · Open Using Rosetta *(universal apps on Apple Silicon)* · Add to Dock | Cut · Copy · Rename · Duplicate | Share ▸ · Compress To ▸ · Copy as Path | Check Security… | Tags | Extensions | More Options ▸ | Uninstall “%@”… („„%@“ deinstallieren …“; apps in /Applications or ~/Applications, replaces Move to Trash) or Move to Trash *(elsewhere)* | **Properties…**.
  - Scripts and Unix executables use the file menu (CMD-270) with Run in Terminal · Run in Terminal as Administrator in the type-specific group.
- Mac implementation: `isApplicationKey`, `isExecutableKey` + `UTType.unixExecutable`, `UTType.shellScript`/`.pythonScript`.
- Notes: partial: Windows "Run as administrator" for GUI apps, "Troubleshoot compatibility" and "Run as different user" are not applicable (DEV-190); Pin to Start/taskbar → Add to Dock (DEV-151).

**CMD-253 · Install verbs (fonts, certificates, packages, drivers)** — `P2` · `partial` · owner: ExplorerCommands(ToolsCommandHandler)
- Behaviour:
  - Font files (`public.font` conformance) show *Install Font* („Schrift installieren“) and *Install Font for All Users…* („Schrift für alle Benutzer installieren …“) in the type-specific group. Before installing, the file is validated; an invalid font shows "“%@” is not a valid font file." / „„%@“ ist keine gültige Schriftdatei.“ and nothing is copied. Install Font copies to `~/Library/Fonts` through the operation engine (conflict dialog if the name exists, undoable); Install Font for All Users copies to `/Library/Fonts` only after the user chooses to continue as administrator.
  - Installer packages (`.pkg`, `.mpkg`), certificates (`.cer`, `.crt`, `.p12`, `.pem`) and configuration profiles (`.mobileconfig`) need no extra verb: **Open** hands them to Installer, Keychain Access and System Settings respectively.
  - `.msi`, `.inf`, `.msix`/`.appx` install verbs are not applicable.
- Mac implementation: `CTFontManagerCreateFontDescriptorsFromURL` for validation; copy jobs of ExplorerOperations; administrator path via `PrivilegedExecutor`.
- Notes: partial because of the Windows-only package types.

**CMD-279 · Image file** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.8: **Open** · Open With ▸ · Edit with ⟨app⟩ (default "Edit with Preview") · Quick Look | Rotate Left · Rotate Right · Set as Desktop Picture | Cut · Copy · Rename · Duplicate | Share ▸ · Compress To ▸ · Copy as Path · Add to Favorites | AI Actions ▸ (Remove Background, Blur Background, Visual Look Up) · Convert Image… · Create PDF | Tags | Extensions | More Options ▸ | Move to Trash | **Properties…**. With Manage File grouping on, the rotate/desktop-picture items move into Manage File ▸ (CMD-205).
- Mac implementation: `UTType.image` conformance; AI items only when available (DEV-137).
- Notes: Windows' Visual search with Bing → Visual Look Up; Erase objects is not applicable (DEV-133).

**CMD-280 · Zip archive (and `.7z/.rar/.tar*`)** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.9: **Open** (browses inside the archive like a folder) · Open in New Tab · Extract All… · Extract Here and Extract to “%@” *(only with `files.archives.extraExtractCommands`)* · Extract To ▸ | Open With ▸ · Quick Look | Cut · Copy · Rename · Duplicate | Share ▸ · Compress To ▸ · Copy as Path · Add to Favorites | Tags | Extensions | More Options ▸ | Move to Trash | **Properties…**.
- Mac implementation: archive kinds by UTType (`public.zip-archive`, `org.7-zip.7-zip-archive`, `com.rarlab.rar-archive`, `public.tar-archive`, compressed tar variants).
- Notes: Items inside an archive have their own menu (CMD-294). Archive behaviour: DEV-078, DEV-083.

**CMD-282 · Disk image** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.10: **Mount** (bold default; „Aktivieren“, D-12; disabled for VHD/VHDX with the tooltip "macOS cannot mount VHD images" / „macOS kann keine VHD-Images aktivieren“) · Open With ▸ · Verify · Burn Disc Image… *(only when a burner is present)* · Quick Look | Cut · Copy · Rename · Duplicate | Share ▸ · Compress To ▸ · Copy as Path | Tags | Extensions | More Options ▸ | Move to Trash | **Properties…**.
- Mac implementation: target kinds for `.dmg`, `.iso`, `.img`, `.cdr`, `.sparseimage`, `.sparsebundle`, `.vhd`, `.vhdx`.
- Notes: Mount/burn behaviour: DEV-033, DEV-034, DEV-035, DEV-037.

Cross-references:

- **CMD-274 · Drive / volume (internal, in This PC and the navigation pane)** → specified in Devices, network, cloud and integrations: DEV-010; Navigation pane, Home, panes and Properties: PANE-031 — volume menu = Appendix A §5.11
- **CMD-275 · Removable drive (USB stick, SD card, external disk) / optical drive** → specified in Devices, network, cloud and integrations: DEV-010; Navigation pane, Home, panes and Properties: PANE-031 — removable volume menu = Appendix A §5.12
- **CMD-276 · Network location (mapped drive, network share, network computer, Network root)** → specified in Navigation pane, Home, panes and Properties: PANE-033; Devices, network, cloud and integrations: DEVICES-G1 — network volume and host menus = Appendix A §5.13, §5.14
- **CMD-281 · Navigation pane background (empty area of the tree)** → specified in Navigation pane, Home, panes and Properties: PANE-036 — navigation-pane background menu = Appendix A §5.19
- **CMD-283 · Recycle Bin (the Recycle Bin object in the navigation pane, on Home, or in This PC)** → specified in Navigation pane, Home, panes and Properties: PANE-034 — Trash node menu = Appendix A §5.15/§5.19
- **CMD-284 · Items in the Recycle Bin** → specified in Devices, network, cloud and integrations: DEV-094, DEV-099 — items in the Trash = Appendix A §5.16; ⌦ / ⌘⌫ = Delete Permanently… in the Windows preset, `trash.restore` in the Finder preset; double-click per `files.trash.doubleClick`
- **CMD-285 · Column headers (Details view)** → specified in Views, sorting, grouping and selection: VIEW-021 — column header menu = Appendix A §5.22
- **CMD-286 · "Choose Details" dialog** → specified in Views, sorting, grouping and selection: VIEW-022 — Choose Details dialog (`column.chooseDetails`)
- **CMD-287 · Navigation pane items** → specified in Navigation pane, Home, panes and Properties: PANE-029, PANE-030, PANE-032, PANE-033, PANE-035 — navigation-pane node menus = Appendix A §5.19
- **CMD-288 · Address bar and breadcrumb segments** → specified in Navigation and address bar: NAV-017 — breadcrumb and address bar menu = Appendix A §5.20
- **CMD-289 · Tabs** → specified in Tabs and windows: TAB-008 — tab and tab strip menu = Appendix A §5.21
- **CMD-290 · Group headers (grouped views)** → specified in Views, sorting, grouping and selection: VIEW-051, VIEW-052 — group header menu = Appendix A §5.23
- **CMD-291 · Home items (Quick access tiles, Favorites, Recent, Recommended) and section headers** → specified in Navigation pane, Home, panes and Properties: PANE-053 — Home page menus = Appendix A §5.17
- **CMD-292 · Column header filter dropdown (Details view)** → specified in Views, sorting, grouping and selection: VIEW-060 — column header filter drop-down (`column.filter`)
- **CMD-293 · Search result items** → specified in Search: SRCH-026 — search result menus = Appendix A §5.24
- **CMD-294 · Items inside a zip (browsing a Compressed Folder)** → specified in Devices, network, cloud and integrations: DEV-080, DEV-081, DEV-082 — item inside an archive = Appendix A §5.9
- **CMD-295 · Window title bar / tab strip empty area and toolbar background** → specified in Tabs and windows: TAB-026 — empty tab-strip area: double-click = system title-bar action (D-18; the research proposal "double-click opens a new tab" is superseded), secondary click = tab-strip menu, command bar secondary click = Appendix A §5.29

#### 6.7.6 Context menu verbs owned by other areas

Context menu verbs whose behaviour belongs to other areas. Their position in each menu is defined by the layouts of the previous groups (Appendix A §5).

Cross-references:

- **CMD-204 · Open in new tab / Open in new window** → specified in Tabs and windows: TAB-027, TAB-032; Navigation and address bar: NAV-102 — `file.openInNewTab` ⌘↩ / `file.openInNewWindow` ⌥⌘↩
- **CMD-206 · Open file location / Open folder location** → specified in Navigation and address bar: NAV-125 — `file.openFileLocation` ⌥⌘R
- **CMD-207 · Edit in Notepad / Edit with Photos / Edit with Paint / Edit with Clipchamp** → specified in Devices, network, cloud and integrations: DEV-150, DEV-205 — `file.edit` "Edit with %@" / „Mit %@ bearbeiten“ (`integrations.editors`)
- **CMD-208 · Compress to ▸ (ZIP File / 7z File / TAR File / Additional options) and the "Create Archive" wizard** → specified in Devices, network, cloud and integrations: DEV-086, DEV-087, DEV-088 — `archive.compressToMenu` ▸ (ZIP File, 7z File, TAR File, Additional Options…)
- **CMD-212 · Copy as path** → specified in File operations: OPS-014 — `edit.copyAsPath` ⇧⌘C, [⌥] `edit.copyAsPathUnquoted` ⌥⇧⌘C, `edit.copyAsUNCPath` (SMB only)
- **CMD-214 · Include in library ▸** → specified in Devices, network, cloud and integrations: DEV-109 — `file.includeInLibrary` ▸ (More Options ▸ of folders)
- **CMD-215 · Restore previous versions** → specified in Devices, network, cloud and integrations: DEV-152; Navigation pane, Home, panes and Properties: PANE-131 — `file.restorePreviousVersions`
- **CMD-219 · Add to Favorites / Remove from Favorites (files, Windows 11 22H2+)** → specified in Navigation pane, Home, panes and Properties: PANE-045 — `file.addToFavorites` (title toggles)
- **CMD-221 · Create shortcut** → specified in File operations: OPS-101 — `file.createAlias` ⌃⌘A (More Options ▸)
- **CMD-222 · Give access to ▸ (Remove access / Specific people… / Advanced sharing…)** → specified in Devices, network, cloud and integrations: DEV-056 — `share.giveAccessMenu` ▸ (More Options ▸)
- **CMD-223 · Pin to Start / Unpin from Start** → specified in Devices, network, cloud and integrations: DEV-151 — Pin to Start: no command (closest alternative Add to Dock, `tools.addToDock`)
- **CMD-224 · Pin to taskbar / Unpin from taskbar** → specified in Devices, network, cloud and integrations: DEV-151 — `tools.addToDock`
- **CMD-225 · Unpin from Quick access / Remove from Quick access** → specified in Navigation pane, Home, panes and Properties: PANE-043, PANE-044 — `file.pinToQuickAccess` (Unpin), `file.removeFromQuickAccess`
- **CMD-226 · Remove from Recent (Home › Recent files)** → specified in Navigation pane, Home, panes and Properties: PANE-047 — `file.removeFromRecent`
- **CMD-227 · Scan with Microsoft Defender…** → specified in Devices, network, cloud and integrations: DEV-170 — `tools.checkSecurity` "Check Security…" / „Sicherheit prüfen …“
- **CMD-228 · Share (context menu) / Nearby sharing** → specified in Devices, network, cloud and integrations: DEV-138, DEV-139 — `share.shareMenu` / `share.airDrop` (Nearby sharing → AirDrop)
- **CMD-229 · Send to My Phone (Phone Link)** → specified in Devices, network, cloud and integrations: DEV-143 — covered by `share.airDrop`; no separate item
- **CMD-230 · Print (context menu)** → specified in Devices, network, cloud and integrations: DEV-147 — `file.print` (More Options ▸)
- **CMD-231 · Set as desktop background (context menu)** → specified in Devices, network, cloud and integrations: DEV-144 — `image.setDesktopPicture` (image menu, CMD-279)
- **CMD-232 · Rotate right / Rotate left (context menu)** → specified in Devices, network, cloud and integrations: DEV-145 — `image.rotateLeft` / `image.rotateRight` (image menu, CMD-279)
- **CMD-233 · Extract All… (context menu)** → specified in Devices, network, cloud and integrations: DEV-083 — `archive.extractAll` (archive menu, CMD-280)
- **CMD-234 · Mount / Burn disc image (context menu)** → specified in Devices, network, cloud and integrations: DEV-033, DEV-037 — `drive.mount` / `drive.burnImage` (disk image menu, CMD-282)
- **CMD-235 · Run as administrator / Troubleshoot compatibility / Run as different user** → specified in Devices, network, cloud and integrations: DEV-190 — `tools.runInTerminalAsAdmin` (scripts only); Run as different user not applicable
- **CMD-236 · Cloud provider items (OneDrive ▸: Always keep on this device / Free up space / View online / Version history / Share / Manage access)** → specified in Devices, network, cloud and integrations: DEV-064, DEV-065, DEV-066, DEV-071 — `cloud.providerMenu` ▸ (Download Now, Always Keep on This Device, Free Up Space; D-13 wording)
- **CMD-237 · Always available offline (network files, Offline Files)** → specified in Devices, network, cloud and integrations: DEV-058 — Always available offline: no command, documented in docs/FEATURES.md
- **CMD-238 · Map network drive… / Disconnect network drive… / Disconnect (context menu)** → specified in Devices, network, cloud and integrations: DEV-044, DEV-048 — `network.mapNetworkDrive`, `network.disconnectNetworkDrive`, `network.disconnect`
- **CMD-239 · Drive verbs (Format… / Eject / Turn on BitLocker / Unlock drive / Open AutoPlay… / Open as Portable Device)** → specified in Devices, network, cloud and integrations: DEV-010, DEV-017, DEV-024, DEV-025 — `drive.format`, `drive.eject`, `drive.encrypt`, `drive.openAutoPlay`; Open as Portable Device not applicable
- **CMD-240 · Customize this folder…** → specified in Navigation pane, Home, panes and Properties: PANE-138, PANE-139, PANE-140 — `file.customizeFolder` "Customize This Folder…"
- **CMD-241 · Refresh** → specified in Views, sorting, grouping and selection: VIEW-203; Navigation and address bar: NAV-073 — `view.refresh` ⌘R (F5 hidden); top level of the background menu
- **CMD-242 · Background menu: Paste / Paste shortcut / Undo <action> / Redo <action>** → specified in File operations: OPS-004, OPS-009, OPS-106, OPS-107 — background menu `edit.paste`, `edit.pasteAlias`, `edit.undo` / `edit.redo` with action names
- **CMD-243 · Background menu: New ▸** → specified in File operations: OPS-099 — background menu `file.newMenu` ▸ and `file.newFolder`
- **CMD-244 · Background menu: View ▸ / Sort by ▸ / Group by ▸** → specified in Views, sorting, grouping and selection: VIEW-041, VIEW-050 — background menu `view.layoutMenu` ▸, `sort.menu` ▸, `group.menu` ▸ (with More… = Choose Details)
- **CMD-245 · Properties (context menu)** → specified in Navigation pane, Home, panes and Properties: PANE-106 — `file.properties`, last item by default (`files.contextMenu.propertiesAtBottom`)
- **CMD-247 · Empty Recycle Bin (context menu of the Recycle Bin)** → specified in Devices, network, cloud and integrations: DEV-100; Navigation pane, Home, panes and Properties: PANE-034 — `trash.empty` in the Trash node and Trash background menus
- **CMD-248 · Restore (context menu of items in the Recycle Bin)** → specified in Devices, network, cloud and integrations: DEV-099 — `trash.restore` (Trash item menu)
- **CMD-249 · AI actions ▸ / Ask Copilot (context menu)** → specified in Devices, network, cloud and integrations: DEV-130 — `tools.intelligenceMenu` ▸
- **CMD-250 · Open in Terminal (context menu)** → specified in Devices, network, cloud and integrations: DEV-128 — `tools.openInTerminal` (folder and background menus)
- **CMD-251 · Edit (classic verb)** → specified in Devices, network, cloud and integrations: DEV-150 — `file.edit`
- **CMD-252 · Preview (legacy image verb)** → specified in Mac integration: MAC-G008, MAC-G005 — `file.quickLook` "Quick Look “%@”" / „Übersicht von „%@““, Space[L]
- **CMD-254 · Script verbs (Run with PowerShell, Edit, Merge (.reg), Open with Code, Git Bash Here)** → specified in Devices, network, cloud and integrations: DEV-190 — `tools.runInTerminal` for scripts; `.reg` merge not applicable
- **CMD-255 · Media verbs (Play, Add to play queue, Play with Media Player, Add to Media Player play queue)** → specified in Devices, network, cloud and integrations: DEV-149 — `media.play`, `media.playAll`, `media.addToMusicPlaylist`

#### 6.7.7 Send To

*Send To ▸* reproduces the classic Windows submenu with Mac targets. OPS-020, DEV-120 and DEV-142 describe the same submenu from the operations and devices research; this group is authoritative for its contents and semantics, the individual operations (copy, compress, alias, mail) are executed by their owning areas.

**CMD-209 · Send to ▸ (mechanics)** — `P1` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour:
  - *Send To ▸* („Senden an“, `share.sendToMenu`) is in File ▸ and in More Options ▸ of the file, folder, multiple-item, application and alias menus (inline in the full style). It is enabled only for a selection of file-system items (not for Trash items, archive entries or virtual locations).
  - Fixed order: Compressed (zipped) Folder · Desktop (Create Alias) · Documents · Mail Recipient · AirDrop *([⌥] Bluetooth Device, CMD-218)* · one entry per mounted removable, ejectable or network volume (CMD-220) · the entries of the Send To folder · *(with `⌥` held)* the home subfolders Desktop, Documents, Downloads, Movies, Music, Pictures, Public · separator · Customize Send To… („„Senden an“ anpassen …“, `share.customizeSendTo`).
  - **Send To folder**: `~/Library/Application Support/MacExplorer/SendTo/` holds aliases or symbolic links to folders and apps; each resolvable entry appears with its icon and name (sorted by name); entries whose original cannot be found are not listed. Customize Send To… (also Settings ▸ Files ▸ New items ▸ [Customize Send To…]) creates the folder if needed and opens it in a new MacExplorer tab.
  - **Semantics**: folder and volume targets **copy** the items into the target (operation engine: progress, conflict dialog, undo); app targets open the items with that app.
- Mac implementation: the Send To folder is enumerated when the submenu opens (`menuNeedsUpdate(_:)`), aliases resolved with `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`; copies are `FileOperationEngine` jobs; app targets use `NSWorkspace.shared.open(_:withApplicationAt:configuration:)`.
- Notes: Windows Send to a folder uses drop semantics (a move on the same volume); MacExplorer always copies, which is safer; Appendix B has no setting for this (see Open issues). Fax recipient is omitted (CMD-217).

**CMD-210 · Send to › Compressed (zipped) folder** — `P1` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: *Compressed (zipped) Folder* („ZIP-komprimierter Ordner“, `share.sendToCompressedFolder`) creates a ZIP next to the items with the naming of DEV-086: one item → `Name.zip`; several items → named after the clicked or focused item; an existing name → `Name (2).zip`; the new archive is selected and enters inline rename.
- Mac implementation: runs `archive.compressToZip`.
- Notes: Archive creation (engine, metadata exclusion): DEV-086, DEV-091.

**CMD-211 · Send to › Desktop (create shortcut)** — `P1` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: *Desktop (Create Alias)* („Schreibtisch (Alias erstellen)“, `share.sendToDesktop`) creates, for each selected item, an alias on `~/Desktop` named with the duplicate naming style `files.copyNaming` (D-11): Windows style `Name - Alias`, then `Name - Alias (2)`; Finder style `Name alias` (German `Name - Alias` / `Name Alias`). With `files.aliasKind` = symbolic links, symbolic links are created instead. The action is undoable and does not enter rename mode.
- Mac implementation: `URL.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)` via the alias-creation job of ExplorerOperations (OPS-101).
- Notes: The research name `Name - Shortcut` / „Name - Verknüpfung“ is superseded by D-11.

**CMD-213 · Send to › Documents** — `P1` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: *Documents* („Dokumente“, `share.sendToDocuments`) copies the items into `~/Documents` (progress, conflict dialog, undo).
- Mac implementation: a copy job with the destination from `FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)`.
- Notes: —

**CMD-216 · Send to › Mail recipient** — `P2` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: *Mail Recipient* („E-Mail-Empfänger“, `share.email`) opens a new message in the default mail app with the items attached. For images the picture-size choice of DEV-141 is offered. The entry is disabled when the mail service cannot take the selection (for example folders for a mail app that rejects them).
- Mac implementation: `NSSharingService(named: .composeEmail)`, `canPerform(withItems:)` for enablement, `perform(withItems:)`.
- Notes: Resize dialog and sizes: DEV-141.

**CMD-217 · Send to › Fax recipient** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: No Fax entry in Send To.
- Mac implementation: none.
- Notes: Documented in docs/FEATURES.md; closest Mac alternative: Mail Recipient (CMD-216).

**CMD-218 · Send to › Bluetooth device** — `P2` · `partial` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: *AirDrop* (`share.airDrop`) replaces "Bluetooth device": it opens the AirDrop picker for the selection (files and folders). The `⌥` alternate *Bluetooth Device* („Bluetooth-Gerät“, `share.sendToBluetooth`) exists only when `/System/Applications/Utilities/Bluetooth File Exchange.app` is installed and then hands the files to it; on systems without that app the alternate is absent.
- Mac implementation: `NSSharingService(named: .sendViaAirDrop)`; app presence checked with `FileManager.fileExists` when the menu opens.
- Notes: partial: Bluetooth File Exchange is not present on current macOS (DEV-142), so Bluetooth OBEX transfer is normally unavailable.

**CMD-220 · Send to › Removable / optical / network drives** — `P1` · `full` · owner: ExplorerCommands(ShareCommandHandler)
- Behaviour: Each mounted removable, ejectable or network (non-local) volume is an entry with its icon and localized volume name (`share.sendToVolume`); choosing it copies the items to the volume's root folder (progress, conflicts, undo). Read-only volumes are shown disabled. Optical discs are not listed; burning uses Burn to Disc… (DEV-038). The list updates when volumes mount or unmount.
- Mac implementation: `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeLocalizedNameKey], options: [.skipHiddenVolumes])` evaluated when the submenu opens.
- Notes: Windows copies to the drive root the same way; the Windows optical staging area has no Mac counterpart.

#### 6.7.8 Open With and Choose Application

The Open With surfaces: the submenu, the Choose Application sheet and the ways to change a default app. Launch Services access lives in ExplorerSystem(`ApplicationService`); the DEV research entries DEV-185…DEV-189 describe the same features from the system side and follow this specification for the command surfaces.

**CMD-201 · Open with ▸** — `P0` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour:
  - *Open With ▸* („Öffnen mit“, `file.openWith`) in File ▸ and in the Open group of file, image, archive and disk-image menus; not offered for folders (they open in MacExplorer).
  - Contents, built when the submenu opens: the default app first, titled "%@ (default)" / „%@ (Standard)“ | the other apps able to open the target, sorted by localized display name (case- and diacritic-insensitive), each with its 16-pt icon | App Store… („App Store …“, `file.findAppInAppStore`) · Choose Another App… („Andere App auswählen …“, `file.chooseAnotherApp`).
  - Multiple selection: the list is the intersection of the per-file app lists; the default marker is shown only when all files share the default; with an empty intersection *Open With* is hidden (Appendix A §5.4).
  - Choosing an app opens all targets with that app in one request (the app receives all documents at once) and changes no default.
  - No app at all for the type: the submenu contains only App Store… and Choose Another App…. *Open* on such a file shows the "no application" alert of DEV-189, whose [Choose Application…] opens CMD-202.
  - `⌥` alternate *Always Open With ▸* („Immer öffnen mit“, `file.alwaysOpenWith`): the same list; choosing an app opens the target(s) and makes that app the default **for these files only** (Finder behaviour); the current per-file default carries a check mark.
  - Aliases and symlinks are resolved first; packages are treated as files.
  - App Store… opens the Mac App Store search for the file's extension (partial: the store cannot search by file type).
- Mac implementation: `NSWorkspace.shared.urlsForApplications(toOpen:)` (macOS 12+), default from `urlForApplication(toOpen:)`, icons from `NSWorkspace.shared.icon(forFile:)` at 16 pt; opening via `NSWorkspace.shared.open(_:withApplicationAt:configuration:)` with one call per app; per-file default via `NSWorkspace.shared.setDefaultApplication(at:toOpenFileAt:)` (async completion, errors shown as an alert); App Store via `macappstore://apps.apple.com/search?term=⟨ext⟩` (URL scheme verified on macOS 26). Items are built in `menuNeedsUpdate(_:)`; the lookups run in `ApplicationService`.
- Notes: Windows "Search the Microsoft Store" → App Store…; Windows' single-app shortcut ("Open with…" without submenu) is not copied, the submenu is always shown (Finder convention). Dependencies: DEV-184, DEV-185, DEV-189.

**CMD-202 · "Choose another app" dialog** — `P1` · `full` · owner: ExplorerDialogsUI(ChooseApplicationSheet)
- Behaviour:
  - A sheet on the browser window titled "Select an app to open this .%@ file" / „Wähle eine App zum Öffnen dieser .%@-Datei aus“ (files without extension: "Select an app to open “%@”" / „Wähle eine App zum Öffnen von „%@“ aus“).
  - Content: *Current default* (when one exists) · *Suggested apps* (the apps of CMD-201) · an expandable *All apps* section, switched with "Show all apps" / „Alle Apps anzeigen“ (Finder's Recommended / All Applications) · a search field that filters by app name · [Browse…] („Durchsuchen …“, an open panel restricted to applications) · "Find in the App Store" / „Im App Store suchen“.
  - Buttons: [Just Once] („Nur einmal“, default, `↩`) opens the target(s) with the chosen app; [Always] („Immer“) makes the chosen app the default for **all files of this type** and then opens; `⎋` cancels. [Always] is disabled for a multiple selection of different types.
  - When macOS refuses the type-wide change (protected types such as `public.html`, dynamic `dyn.*` types of unknown extensions), the app is set as the default for this file only and the sheet says "The default app couldn't be changed for all files of this type. MacExplorer set it for this file only." / „Die Standard-App konnte nicht für alle Dateien dieses Typs geändert werden. MacExplorer hat sie nur für diese Datei festgelegt.“
  - Also opened from the DEV-189 alert and from Properties ▸ General ▸ "Opens with:" [Change…] (DEV-187).
- Mac implementation: SwiftUI list in `NSHostingView`; "All apps" from an `NSMetadataQuery` (`kMDItemContentType == "com.apple.application-bundle"` in /Applications, /System/Applications, ~/Applications; `FileManager` scan as fallback), loaded asynchronously with a progress indicator; `NSWorkspace.shared.setDefaultApplication(at:toOpen: UTType)` (async); system confirmation prompts are the system's own.
- Notes: Windows 11 layout in Mac styling. DEV-186 proposes a third button "Always for this file"; that choice is offered by *Always Open With ▸* (CMD-201) instead (see Open issues).

**CMD-203 · "Always use this app" / change default app** — `P1` · `full` · owner: ExplorerSystem(ApplicationService)
- Behaviour:
  - Three explicit user actions change a default app: [Always] in the Choose Application sheet (type-wide), *Always Open With ▸* (this file only), and Properties ▸ General ▸ "Opens with:" pop-up + [Change All…] (type-wide, after the confirmation "Are you sure you want to change all similar documents to open with the application “%@”?" / „Möchtest du wirklich alle ähnlichen Dokumente mit dem Programm „%@“ öffnen?“).
  - The change is a system-wide Launch Services setting (Finder and other apps follow it); MacExplorer never changes defaults on its own (principle 5). The "(default)" markers and Open With lists reflect the change the next time they open.
  - Failures (system refusal, missing app) are reported with the app and type names; nothing is changed silently.
- Mac implementation: `setDefaultApplication(at:toOpen:)` and `setDefaultApplication(at:toOpenFileAt:)` with async completion, errors mapped to `ExplorerError`.
- Notes: Windows Settings ▸ Apps ▸ Default apps corresponds to DEV-188 (P2); the Properties row is specified by DEV-187.

Cross-references:

- **CMD-200 · Open (default verb)** → specified in Devices, network, cloud and integrations: DEV-184; Views, sorting, grouping and selection: VIEW-195 — `file.open` (bold default verb of every context menu, CMD-190)

#### 6.7.9 Quick Actions, Services and Mac additions

Windows extends the context menu with shell verbs and COM handlers; on the Mac, Finder Sync extensions and File Provider actions work only in Finder. MacExplorer offers Quick Actions (Shortcuts, Automator), user-defined custom actions and the AppKit Services menu instead, plus the Mac-native additions that Finder users expect.

**CMD-195 · Third-party context menu extensions → Quick Actions and custom actions** — `P2` · `partial` · owner: ExplorerCommands(ToolsCommandHandler)
- Behaviour:
  - *Quick Actions ▸* („Schnellaktionen“, `tools.quickActions`) appears in the [EXTENSIONS] group of item and background menus and in File ▸. Placement follows `files.contextMenu.quickActions` (submenu, default · main menu). Its sources, in this order:
    1. Shortcuts from the Shortcuts app that the user enabled in *Settings ▸ Integrations ▸ Quick Actions* (the list offers every shortcut reported by the Shortcuts app); they run with the selected files as input.
    2. Automator Quick Actions and Services in `~/Library/Services/*.workflow` that accept files or folders.
    3. Custom actions (`tools.customActions`, „Eigene Aktionen“), edited in *Settings ▸ Integrations ▸ Quick Actions* or with *Edit Custom Actions…* (`tools.editCustomActions`, „Eigene Aktionen bearbeiten …“).
  - A **custom action** has a name, an SF Symbol or icon, a target filter (UTTypes; files, folders and/or background) and a command: either "Open with app" (bundle identifier) or a shell command template with the placeholders `%P` (first selected path), `%F` (all selected paths), `%D` (current folder); every substituted path is shell-quoted. Commands run asynchronously in `/bin/zsh -lc` in the current folder; a non-zero exit status shows an alert with the action name, the exit status and the first lines of the error output.
  - Actions run only after an explicit user choice; nothing is imported automatically. Actions whose filter does not match the target are hidden.
  - Finder Sync extensions (Dropbox, OneDrive overlays and menus) and File Provider custom actions are not applicable in a third-party file manager; *Show in Finder* (CMD-257) makes Finder's menu reachable for them.
- Mac implementation: `Process` with argument arrays (no shell) for `/usr/bin/shortcuts run ⟨name⟩ --input-path ⟨file⟩…` and `/usr/bin/automator -i ⟨file⟩ ⟨workflow⟩`; `/usr/bin/shortcuts list` for the Settings list; custom actions persisted by `CustomActionsStore` (ExplorerStores, D-30, versioned JSON). The enumeration runs off the main actor and is cached until the Settings change or the Services folder changes.
- Notes: partial: Finder-only extension mechanisms cannot be hosted. Windows registry verbs ("Open with Code", "Git Bash Here") become custom actions. MacExplorer's own services for other apps are DEV-194.

**CMD-257 · Mac-native context menu additions (Quick Look, Tags, Services …)** — `P1` · `full` · owner: ExplorerDesign(ContextMenuBuilder)
- Behaviour:
  - Items expected by Mac users, in the positions of Appendix A §5: Quick Look “%@” (`file.quickLook`, Space) in the Open group; Duplicate (`⌘D`, Windows naming `Name - Copy`, OPS-021) in the clipboard group; the Tags colour row (favourite tags, click toggles) and Tags… in the [TAGS] group; Services ▸ („Dienste“, `app.services`) in the [EXTENSIONS] group; Show Package Contents for bundles; Show in Finder („Im Finder zeigen“) in More Options ▸; Import from iPhone or iPad ▸ („Von iPhone oder iPad importieren“) in the background menu; Convert Image… and Create PDF for images (P2).
  - `files.contextMenu.macAdditions` ("Show Mac additions" / „Mac-Ergänzungen anzeigen“, default on) off removes Quick Look, Tags, Show in Finder and Services from all context menus (menu bar unaffected).
  - Services ▸ lists the system services that accept the selection (for example Terminal's "New Terminal at Folder", Folder Actions Setup, Automator services, third-party services), exactly as enabled in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services.
  - Show in Finder always opens **Finder**, also when MacExplorer is the default file viewer.
- Mac implementation: the file views and the navigation outline are `NSServicesMenuRequestor`s: `validRequestor(forSendType:returnType:)` returns self for `.fileURL`, `NSFilenamesPboardType` and `.string`; `writeSelection(to:types:)` writes the selected URLs (background menu: the current folder); `NSMenu.allowsContextMenuPlugIns` stays true (MAC-G092). Show in Finder sends Finder a reveal (`/usr/bin/open -R -b com.apple.finder ⟨path⟩`), never `NSWorkspace.activateFileViewerSelecting`, which could route back to MacExplorer. The tag row is a custom `NSMenuItem.view`; tag changes run as `PropertyWriter` jobs (D-26). Continuity Camera uses `NSMenuItem.importFromDeviceIdentifier`.
- Notes: Windows has no equivalent group. Dependencies: MAC-G081, MAC-G092, DEV-198, DEV-203, MAC-G022.

#### 6.7.10 Menu bar and Dock menu

The menu bar is the complete, searchable command index (principle 2). Its structure is Appendix A §4; rules that apply to every menu:

- Order **MacExplorer, File, Edit, View, Go, Tools, Window, Help** (German: MacExplorer, Ablage, Bearbeiten, Darstellung, Gehe zu, Extras, Fenster, Hilfe).
- Every item is a Command ID; titles, SF Symbols, shortcuts, enablement and check states come from the catalog and the handlers (same `CommandState` as command bar and context menus).
- Items that do not apply are **disabled, not hidden** (HIG), except the type-specific groups marked *(shown when …)* in Appendix A §4 (for example Image ▸, Media ▸, Install Font), which are hidden when no selected item has that type.
- Every command appears at least once, except the containers of the command bar and the context menus (`view.layoutMenu`, `view.seeMore`, `file.moreOptionsMenu`, `file.manageFileMenu`, `cloud.providerMenu`), `share.share` (the menu bar uses `share.shareMenu`) and the global hotkeys.
- `[⌥]` alternates replace their base item while `⌥` is held; responder-level keys are shown only while the menu is open (D-21).

**CMD-500 · MacExplorer (application) menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: About MacExplorer („Über MacExplorer“) · Check for Updates… („Nach Updates suchen …“, MAC-G070) | Settings… `⌘,` („Einstellungen …“) · Make MacExplorer the Default File Browser… / Restore Finder as Default… (`app.makeDefaultFileBrowser`) | Empty Trash… `⇧⌘⌫` („Papierkorb entleeren …“, always confirms) · Trash Settings… („Papierkorbeinstellungen …“) | Services ▸ | Hide MacExplorer `⌘H` · Hide Others `⌥⌘H` · Show All | Quit MacExplorer `⌘Q`. There is no self-updater and no update check (D-16, D-31) and no Empty Trash without confirmation (D-10).
- Mac implementation: `NSApp.servicesMenu` = the Services submenu; standard selectors for Hide/Quit.
- Notes: The research's "⌥ Empty Recycle Bin ⌥⇧⌘⌫ (no confirmation)" is dropped (Appendix A open issue 5). Empty Trash is placed here as in Finder.

**CMD-501 · File menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Appendix A §4 "File (Ablage)", in groups: new (New Window `⌘N`, New Tab `⌘T`, New Folder `⇧⌘N`, New Folder with Selection `⌃⌘N`, New ▸, Import from iPhone or iPad ▸) | open (Open `⌘O` [⌥ Open and Close Window], Open in New Tab `⌘↩`, Open in New Window `⌥⌘↩`, Open With ▸ [⌥ Always Open With ▸], Edit with ⟨app⟩, Quick Look, Open File Location `⌥⌘R`, Fix Alias…, Show Package Contents, Show in Finder, Open in Terminal) | close (Close Tab `⌘W` [⌥ Close All Windows `⌥⌘W`], Close Window `⇧⌘W`) | item (Properties… `⌘I`, Rename `F2`, Batch Rename…, Duplicate `⌘D`, Create Alias `⌃⌘A`, Pin to Quick Access `⌃⌘T`, Remove from Quick Access, Add to Favorites, Remove from Recent, Include in Library ▸, Tags row, Tags…, Remove All Tags) | archive and drive (Compress To ▸, Extract All…, Extract Here, Extract to “%@”, Extract To ▸, Mount, Eject `⌘E`, Eject All `⌥⇧⌘E`) | share (Share ▸, Send To ▸, Give Access To ▸, Print… `⌘P`) | delete and restore (Move to Trash `⌘⌫` [⌥ Delete Permanently… `⌥⌘⌫`], Show Delete Confirmation, Delete from Archive…, Restore, Restore All Items, Restore To…, Restore Previous Versions…, Browse Time Machine Backups…, Remove Properties…, Customize This Folder…) | type-specific (Image ▸, Media ▸, AI Actions ▸, Quick Actions ▸, Install Font, Install Font for All Users…).
- Mac implementation: built from `MenuLayout` (ExplorerCore); dynamic submenus filled in `menuNeedsUpdate(_:)`.
- Notes: The research's "Move to Recycle Bin" / "Create Shortcut" / "Shortcut…" titles follow the D-12 vocabulary (Trash, Alias).

**CMD-502 · Edit menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Undo ⟨action⟩ `⌘Z` · Redo ⟨action⟩ `⇧⌘Z` (`⌘Y` hidden) | Cut `⌘X` · Copy `⌘C` · Paste `⌘V` [⌥ Move Item Here `⌥⌘V`] · Paste Alias `⌃⌘V` · Paste as New File · Paste and Match Style | Copy as Path `⇧⌘C` [⌥ Copy as Pathname (Unquoted) `⌥⇧⌘C`] · Copy Path As ▸ · Copy To ▸ · Move To ▸ | Select All `⌘A` · Select None `⌥⌘A` · Invert Selection `⌥⇧⌘A` · Toggle Selection of Focused Item | Find ▸ (CMD-503) | Show Clipboard | system items (AutoFill, Start Dictation…, Emoji & Symbols).
- Mac implementation: clipboard, undo and select-all items are nil-targeted standard selectors (MENUS-G10).
- Notes: German Paste terminology is an open issue of Appendix A (open issue 7).

**CMD-503 · Edit › Find submenu (Search Tools)** — `P1` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Find ▸ („Suchen“, `search.menu`): Find… `⌘F` (F3 hidden) · Find in This Mac `⌥⌘F` · Find in “%@” | Search In ▸ (This Mac, Current Folder, All Subfolders, Shared, Custom…) · Search Again In ▸ · Search Options ▸ (Date Modified ▸, Kind ▸, Size ▸ with the Appendix C §C.3.2 buckets, Other Properties ▸) · Advanced Options ▸ (File Contents, System Files, Zipped (Compressed) Folders | Change Indexed Locations…) · Recent Searches ▸ (… | Clear Search History) | Save Search… (`⌘S`, only in search and tag views) · Search in New Tab · Close Search.
- Mac implementation: the same Command IDs as the command bar's Search Options ▾ (contextual group).
- Notes: Search semantics: SRCH-073 … SRCH-091.

**CMD-504 · View menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Appendix A §4 "View (Darstellung)": the eight layouts `⌃⇧1`…`⌃⇧8` | Compact View · Zoom In `⌘+` · Zoom Out `⌘−` · Actual Size `⌘0` · Text Size ▸ | Sort By ▸ (`⌃⌥⌘1`…`⌃⌥⌘7`) · Group By ▸ (`⌃⌘0`…`⌃⌘7`) · Filter ▸ · Columns ▸ · Size All Columns to Fit `⌃+` · folder expansion items | Navigation Pane ▸ (`⌃⌘S`) · Details Pane `⌥⌘I` · Preview Pane `⇧⌘P` | Show ▸ (Item Check Boxes, File Name Extensions, Hidden Items `⇧⌘.`, Protected Operating System Files) · Hide Selected Items | Refresh `⌘R` · Stop · Slide Show `⌥⌘Y` | Command Bar `⌥⌘T` · Customize Command Bar… · Command Bar Labels ▸ · Status Bar `⌘/` · status bar options · Always Show Tab Bar · Show View Options `⌘J` · folder view ▸ · Customize Home… · Gallery items (shown in Gallery) | Enter Full Screen `⌃⌘F`.
- Mac implementation: radio groups for layouts and sort/group keys use check marks (`state = .on`).
- Notes: No Columns or Gallery layout items (D-15), no Show Ribbon Panel (CMD-175), *Customize Command Bar…* instead of *Customize Toolbar…* (D-17).

**CMD-505 · Go menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Back `⌘[` · Forward `⌘]` · Up `⌘↑` · Enclosing Folder in New Tab `⌃⌘↑` | Home `⌥⇧⌘H` · Gallery · This Mac · Network `⇧⌘K` · Libraries · Tags ▸ · Trash `⇧⌘B` | Home Folder `⇧⌘H` · Desktop `⇧⌘D` · Documents `⇧⌘O` · Downloads `⌥⌘L` · Pictures · Music · Movies · Applications `⇧⌘A` · Utilities `⇧⌘U` · Library `⇧⌘L` · iCloud Drive `⇧⌘I` · Cloud Storage ▸ · Recents `⇧⌘F` · AirDrop `⇧⌘R` | Pinned Folders ▸ · Frequent Folders ▸ · Recent Folders ▸ · History ▸ | Go to Folder… `⇧⌘G` · Edit Address `⌘L` · Show Address History `F4` · Address Bar ▸ | Connect to Server… `⌘K`.
- Mac implementation: dynamic submenus from `QuickAccessStore`, `RecentItemsStore` and the active tab's `NavigationHistory`.
- Notes: Finder chords kept with the same meaning (CMD-378); navigation behaviour is the NAV area.

**CMD-506 · Tools menu** — `P1` · `partial` · owner: App(MainMenuBuilder)
- Behaviour: *Tools* („Extras“) groups the Windows-only command families with no Finder counterpart: Map Network Drive… · Disconnect Network Drive… · Add a Network Location… · Remove Network Location · Network ▸ | Drive ▸ · Disk Image ▸ · Cloud Files ▸ · Libraries ▸ | Check Security… · Take Ownership… · Run in Terminal · Run in Terminal as Administrator · Open Using Rosetta · Add to Dock · Uninstall “%@”… | Custom Actions ▸ · Folder Actions Setup… | System ▸ | Import Finder Sidebar Favorites… · Clear History… · Folder Options… (`app.settings`).
- Mac implementation: as the other menus; a Tools menu is established in Mac apps (Microsoft Office for Mac, BBEdit).
- Notes: partial: several launchers only open system tools (System ▸, Storage) — see their owning entries (DEV-008, DEV-021).

**CMD-507 · Window menu** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: Minimize `⌘M` [⌥ Minimize All `⌥⌘M`] · Zoom · system tiling items (Fill, Center, Move & Resize ▸, Full Screen Tile ▸) · Move Window to Main Display | Show Previous Tab `⌃⇧⇥` · Show Next Tab `⌃⇥` · Go to Tab ▸ (1…9, `⌘1`…`⌘9`) · Move Tab Left · Move Tab Right | Duplicate Tab · Reopen Closed Tab `⇧⌘T` · Close Other Tabs · Close Tabs to the Right · Move Tab to New Window · Merge All Windows | Move Focus to Next Pane `F6` · Move Focus to Previous Pane `⇧F6` · Show Context Menu `⇧⌘M` | File Operations | Bring All to Front | window list.
- Mac implementation: `NSApp.windowsMenu` = this menu, so macOS adds the tiling items and the window list.
- Notes: No Show All Tabs (no native window tabbing, `tabbingMode = .disallowed`); no `⌥⌘⇥` (D-20).

**CMD-508 · Help menu** — `P1` · `full` · owner: App(MainMenuBuilder)
- Behaviour: the system search field (finds and runs every menu item) | MacExplorer Help `⌘?` (F1 hidden) · Keyboard Shortcuts · Shortcut Diagnostics… · Coming from Windows („Umstieg von Windows“: Space = Quick Look, `⌘D` = Duplicate, `⌘E` = Eject, the `⌃` keys for layouts, the ribbon mapping, per-layout keys) | What's New in MacExplorer · Set Up MacExplorer… · Collect Diagnostics…. `⌥`-click on the Help title (or the launch argument `--debug-menu`) shows the hidden Debug menu (plan §4.7).
- Mac implementation: `NSApp.helpMenu` = this menu; the help content is the bundled HTML help (plan §11).
- Notes: The research's *Report an Issue…* and *Acknowledgements* are not in the catalog; there are no third-party licences to acknowledge (D-31).

Cross-references:

- **CMD-509 · Dock menu** → specified in Navigation and address bar: NAV-140; Tabs and windows: TAB-051 — Dock menu = Appendix A §4 "Dock menu" (Pinned Folders ▸, Frequent Folders ▸, New Window, New Tab)

#### 6.7.11 Keymap policy, presets and customization

One catalog, two presets and a user override file define every key binding of the app. Appendix A §1–§3 and §7 hold the data (chords, scopes, conflict resolutions); the entries below define how that data is validated, resolved, displayed and customized.

**CMD-000 · Keymap policy and presets** — `P0` · `full` · owner: ExplorerCore(KeyBindingPreset)
- Behaviour:
  - Two complete presets, selected with `keyboard.preset`: **Windows** (default) and **Finder-compatible**. A preset is complete: every command either has bindings or is explicitly unbound. The differences are exactly the table of Appendix A §1.2 (`↩` Open vs Rename, `⌫` Back vs nothing, `⌘1`–`⌘4` layouts vs tab numbers, `⌘R` Refresh vs Show Original, `⌘Y` Redo vs Quick Look, `⇧⌘C` Copy as Path vs This Mac, `⇧⌘T` Reopen Closed Tab vs Always Show Tab Bar, `⌥Space`/`⇧Space`, `⌥`-double-click, `⌘⌫` in the Trash, Sort By/Group By digit order).
  - Binding rules in priority order are Appendix A §1.3 rules 1–14: never a system-reserved chord; Ctrl → `⌘` where free; the literal `⌃` where `⌘` collides (`⌃⇧1`…`⌃⇧8`, `⌃+`, `⌃⇥`); the Finder chord where Windows has none; no default chord with both `⌃` and `⌥` except the annotated Sort By set; no `⇧⌘`+digit, `⌃⇧⌘`+digit or plain `⌃`+digit (D-19); no unmodified, `⇧`-only, `⌥`-only or `⇧⌥`-only printable menu equivalent; every F-key command also reachable without the F-key; text-editing keys are responder-level; clipboard/undo/select-all are nil-targeted standard selectors; the encoding rules; automatic key-equivalent localization on; one chord per scope; digit-row positional fallback.
  - Effective binding = preset → user overrides → macOS App Shortcuts → keyboard-layout localization (MENUS-G2).
  - User overrides live in `~/Library/Application Support/MacExplorer/KeyBindings.json` (schema `version` 1, fields `version`, `preset`, `bindings`). Keys are Command IDs; a value replaces **all** bindings of that command; `[]` unbinds. Chord grammar: modifiers `ctrl`, `opt`, `shift`, `cmd` in this fixed order joined by `+`, then one US character or a named key (`return`, `enter`, `tab`, `space`, `delete`, `forwarddelete`, `escape`, arrows, `home`, `end`, `pageup`, `pagedown`, `f1`…`f20`, `num*`, `num+`, `num-`, `help`, `menu`), optional `@scope` suffix. Unknown commands, malformed chords and reserved chords are ignored with a log entry (category `stores`); the file is never rewritten silently.
  - Switching the preset asks for confirmation, lists the bindings that change, applies the new preset's values to the preset-linked settings (`keyboard.returnKeyRenames`, `keyboard.deleteKeyAction`, `keyboard.commandYAction`, `keyboard.optionDoubleClick`) and clears `keyboard.bindingOverrides`. *Reset to Preset* („Auf Vorgabe zurücksetzen“) clears the overrides only.
  - *Settings ▸ Keyboard ▸ Customize shortcuts* (Appendix B tab 7): searchable list of every command (en/de title, category, effective chords, scope, Windows chord), a key recorder, the badges of Appendix A §1.6, *Reset to Preset* and *Shortcut Diagnostics…*. The recorder refuses hard-reserved chords (MENUS-G15, MENUS-G16), `⌥`-only printable chords (MENUS-G8) and F-key-only assignments for a command that is not in the menu bar; it warns on latent chords (for example `⌃1`). A chord already used in the same scope shows the other command's name and is moved only after the user confirms („Ersetzen“ / "Replace").
- Mac implementation: `CommandCatalog` rows generate `KeyBindingPreset.windows` and `.finder` (ExplorerCore); `KeyShortcut` carries kind (`.character`, `.physical(keyCode)`, `.responder`) and scope (W, L, I, N, G, Tr, A, S, R, P, QL, D, OP, SS; Appendix A §1.4). `KeyBindingsStore` (ExplorerStores, base directory injectable, D-30) reads/writes the JSON atomically; `KeyBindingRegistry` (ExplorerModel) resolves the effective table; `MainMenuBuilder` sets `keyEquivalent` + `keyEquivalentModifierMask` (F-keys via `NSF1FunctionKey`…); responder-level keys are dispatched by the views (MENUS-G9). Menu bar, command bar, context menus and Dock menu share one validation path (`CommandState`, `NSMenuItemValidation`). The settings UI is ExplorerDialogsUI(SettingsKeyboardTab); the rows are Appendix B §B.2.7 (`keyboard.*`).
- Notes: Windows has no keyboard settings; the whole customization layer is a Mac addition. Research proposals superseded by D-05, D-19, D-20 and MENUS-G23 are not carried over. Dependencies: CMD-520, MENUS-G2, MENUS-G3, MENUS-G15, MENUS-G16, MENUS-G23.

**CMD-520 · Complete binding table (Windows preset)** — `P0` · `full` · owner: ExplorerCore(CommandCatalog)
- Behaviour:
  - The authoritative table is the catalog column *Mac (Windows preset)* of Appendix A §2 plus the responder-level keys of §3; Appendix A §7 lists every place where the Windows key could not be mapped 1:1. The research table CMD-520 is superseded where they differ, in particular: Size All Columns to Fit `⌃+` (not `⌃=`), global new window `⌥⌘E` (not `⌃⌥⌘E`, D-05; changed by the owner from `⌃⇧⌘E`), Eject All `⌥⇧⌘E` (`⌥⌘E` is taken by the global shortcut), Copy as Path `⇧⌘C` with `⌥⌘C` as hidden alternate, `⌘⌫`/`⌦` inside the Trash = Delete Permanently… (Windows preset), Show Context Menu `⇧⌘M` (D-20), no `⌥⇧⌘⌫` Empty Trash without confirmation (D-10), no `⌃⇧9` Columns layout (D-15), Group By `⌃⌘0`…`⌃⌘7`, Sort By `⌃⌥⌘1`…`⌃⌥⌘7`.
  - With default macOS settings on a US layout every chord of the table fires its command; per preset and per scope no two commands share an effective chord on US and German layouts.
  - *Help ▸ Keyboard Shortcuts* (`help.keyboardShortcuts`, „Tastaturkurzbefehle“) shows the effective table of the active preset: command, Mac chord (effective, MENUS-G2), Windows chord, scope; searchable, printable (⌘P), with a [Customize…] button that opens Settings ▸ Keyboard. `docs/KEYBOARD_SHORTCUTS.md` documents the same table.
- Mac implementation: catalog integrity tests of Appendix A §1.8 (unique IDs matching the category regex; every ID used in §4–§6 exists in §2; English and German title, SF Symbol resolvable on macOS 26, kind and feature IDs present; no duplicate effective chord per preset and scope on US and German, using checked-in probe tables; no reserved chord; rules 5–8 and 11–13; no default plain `⌃`+digit; no `⌥⌘⇥`/`⌥⇧⌘⇥`; F-key-only commands appear in the menu bar; every `[⌥]` alternate shares its base item's key character).
- Notes: The research table's "Recycle Bin" wording is replaced by the D-12 vocabulary ("Trash" / „Papierkorb“). Dependencies: MENUS-G14, MENUS-G23.

**CMD-377 · Mac standard app shortcuts** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: The standard items keep their system chords and meaning in both presets and cannot be reassigned in the recorder: Settings… `⌘,` („Einstellungen …“), Hide MacExplorer `⌘H` („MacExplorer ausblenden“), Hide Others `⌥⌘H` („Andere ausblenden“), Show All („Alle einblenden“), Minimize `⌘M` („Im Dock ablegen“), [⌥] Minimize All `⌥⌘M`, Quit MacExplorer `⌘Q` („MacExplorer beenden“), Enter Full Screen `⌃⌘F` (system), MacExplorer Help `⌘?`. The system-added Edit items (AutoFill, Start Dictation…, Emoji & Symbols) stay in the Edit menu in both languages.
- Mac implementation: standard selectors (`hide:`, `hideOtherApplications:`, `unhideAllApplications:`, `performMiniaturize:`, `miniaturizeAll:`, `terminate:`, `toggleFullScreen:`); `NSApp.servicesMenu`, `NSApp.windowsMenu` and `NSApp.helpMenu` are assigned so that the system fills the Services menu, the window list and the Help search field.
- Notes: Required by the HIG; Windows Alt+F4 maps to `⇧⌘W`/`⌘Q` (TAB-045).

**MENUS-G2 · Canonical versus effective shortcut in the KeyBindingRegistry** — `P0` · `full` · owner: ExplorerModel(EffectiveShortcutResolver)
- Behaviour:
  - The registry stores the **canonical** chord (US character or named key plus modifier mask) and its kind. Every surface shows the **effective** chord for the current keyboard layout: menus (AppKit), command bar tooltips ("Back (⌘Ö)" on German), the Keyboard Shortcuts window, Settings ▸ Keyboard and Shortcut Diagnostics. The settings pane also shows the canonical form in a secondary column ("US: ⌘[" / „US: ⌘[“).
  - The effective table is recomputed at launch, on every input-source change and on app activation, without relaunch.
  - A value read back from `NSMenuItem.keyEquivalent` (localized) is never written into the registry or `KeyBindings.json`.
  - The German help states: „Kurzbefehle passen sich deiner Tastaturbelegung an; die Menüs zeigen immer die Tasten, die du auf deiner Tastatur drücken musst.“ (English: "Shortcuts adapt to your keyboard layout; the menus always show the keys to press on your keyboard.")
- Mac implementation: after `applicationDidFinishLaunching` read `keyEquivalent` + `keyEquivalentModifierMask` of each item, run the reachability probe (MENUS-G3) to find the physical key, and build display strings with `UCKeyTranslate` for the current layout; include `userKeyEquivalent` overrides (MENUS-G22). Triggers: `NSTextInputContext.keyboardSelectionDidChangeNotification`, the distributed notification `kTISNotifySelectedKeyboardInputSourceChanged`, `NSApplication.didBecomeActiveNotification`.
- Notes: Whether AppKit re-localizes key equivalents after a live input-source switch is unverified (MENUS-G14); if it does not, `MainMenuBuilder` re-applies the canonical key equivalents on the change notification so that localization runs again. Windows shows fixed key names ("Strg+Umschalt+N" in German Windows); the Mac shows the keys of the actual layout.

**MENUS-G3 · Shortcut reachability probe and "Shortcut Diagnostics" window** — `P1` · `full` · owner: ExplorerModel(ShortcutReachabilityProbe)
- Behaviour:
  - For every `.character` binding the probe reports `reachable(physical chords)`, `unreachable` or `ambiguous` (two bindings on one physical chord). It runs at launch and on each input-source change and finishes in ≤ 100 ms (measured: 795 synthetic events in 0.062 s).
  - *Help ▸ Shortcut Diagnostics…* (`help.shortcutDiagnostics`, „Kurzbefehl-Diagnose …“; also a button in Settings ▸ Keyboard) lists every command with effective chord, physical keys and a status: ✓, "Not typeable on this keyboard" („Auf dieser Tastatur nicht eingebbar“), "Types a character" („Tippt ein Zeichen“), "Taken by macOS" („Von macOS belegt“), "Taken by VoiceOver" („Von VoiceOver belegt“). A live "Press a key" field („Drücke eine Taste“) echoes `keyCode`, `characters`, `charactersIgnoringModifiers`, modifiers, the matched command and the system owner.
  - Unreachable bindings are listed in Settings ▸ Keyboard with the action "Choose Another Shortcut…" („Anderen Kurzbefehl wählen …“).
- Mac implementation: a hidden `NSMenu` mirrors every `.character` binding (target = probe). For key codes 0x00–0x32 and keypad 0x41–0x5C × the 16 `⌃⌥⇧⌘` combinations (Esc 0x35 excluded, MENUS-G16) create `CGEvent(keyboardEventSource: nil, virtualKey:, keyDown: true)`, set `flags`, wrap with `NSEvent(cgEvent:)` and call `probeMenu.performKeyEquivalent(with:)`. Dead keys are detected with `UCKeyTranslate` returning a non-zero `deadKeyState`. The window is ExplorerDialogsUI(ShortcutDiagnosticsWindow).
- Notes: No Windows equivalent. The same engine drives MENUS-G14 (tests) and the MENUS-G7 fallback decision.

**MENUS-G15 · Runtime detection of system shortcuts (symbolic hotkeys)** — `P1` · `full` · owner: ExplorerSystem(SystemShortcutService)
- Behaviour:
  - Each binding is classified against the system hotkeys: **hard** (enabled; the key never reaches the app), **latent** (present but disabled, for example `⌃1`–`⌃9`, `⌃Space`, `⌥⌘8`), **unknown owner** (enabled, no known name; soft warning only).
  - Settings ▸ Keyboard shows the badge "macOS: ⟨name⟩ (on)", "macOS shortcut, currently off" („macOS-Kurzbefehl, derzeit aus“) or "May be reserved by macOS" („Möglicherweise von macOS reserviert“), plus a button "Open Keyboard Shortcuts…" that opens System Settings ▸ Keyboard.
  - Refreshed at launch, on app activation and on input-source change. The app never writes `com.apple.symbolichotkeys`.
- Mac implementation: `CopySymbolicHotKeys` (HIToolbox) gives `kHISymbolicHotKeyCode`, `kHISymbolicHotKeyModifiers` (Carbon masks: cmdKey 0x100, shiftKey 0x200, optionKey 0x800, controlKey 0x1000, fn 0x20000) and `kHISymbolicHotKeyEnabled`; names come from `CFPreferencesCopyAppValue("AppleSymbolicHotKeys", "com.apple.symbolichotkeys")` plus a built-in ID → name table (IDs 7–13, 15–26, 27, 28–31, 32–37, 51, 52, 57, 59–65, 79–82, 98, 118–133, 160, 162–164, 175, 184 and the tiling entries). Comparison uses the physical chord of each binding from MENUS-G3. The System Settings URL lives in the single pane-identifier table of `SystemLinks` and is verified on macOS 26.
- Notes: Measured 234 entries on the development machine; its unknown-owner entries were `⌃⌘S`, `⇧⌘F`, `⇧⌘7`, `⌃⇧⌘7`, `⌘⎋`, `⇧⌘Space`, `⌃⇧⌘Space`. `⌃⌘S` (Navigation Pane) and `⇧⌘F` (Recents) are Finder's own chords and stay bound; MENUS-G24 verifies that they reach the app.

**MENUS-G16 · Additions to the reserved-combination list** — `P0` · `full` · owner: ExplorerCore(ReservedChords)
- Behaviour:
  - The static reserved list is the one of Appendix A §1.3 (research §17 plus these additions): `⌥⇧⌘⎋` (force quit the frontmost app; a synthesized event terminated the test process), `⌥⌘⎋`, `⌘⎋`, `⇧⌘6`/`⌃⇧⌘6`, `⇧⌘7`/`⌃⇧⌘7`, `⇧⌘Space`/`⌃⇧⌘Space`, `⌘M`/`⌥⌘M` (only as the standard Window items), `⌃⌘D`, `⌃⌘Space`, `⌃⌘Q`, `⌃⌥⌘P` (Full Keyboard Access pass-through), `⌥⎋` (Speak Selection), `⌥⌘D`, the layout's window-cycling and drawer keys (read from symbolic hotkeys 27 and 51; German `⌘´`, `⌥⌘´`; AppKit localizes `` ⌘` `` to `⌘<`), the Help search key `⇧⌘/` (German `⇧⌘ß`), the Accessibility Zoom keys at their physical positions (German `⌥⌘8`, `⌥⌘´`, `⌥⌘ß`, `⌥⌘#`, keypad `⌥⌘` Num* / Num+ / Num−), `⌃⌥⌘8`, `⌃⌥⌘.`, `⌃⌥⌘,` and the fn/Globe tiling keys.
  - `⌃↩` (system "Show contextual menu") is kept as a context-menu key because the meaning is identical (CMD-336).
  - No default binding equals a reserved chord, with one explicit exemption: `help.macExplorerHelp` keeps `⌘?`, the standard AppKit key equivalent of the app's Help item (Appendix A §2 and the Help menu of §4), although on US/ABC `⌘?` is the same physical chord as the reserved Help search key `⇧⌘/` (on German `⌘?` is unreachable and the Help search key is `⇧⌘ß`, MENUS-G6). Like `⌘M`/`⌥⌘M` above, it is a standard system item, not a re-binding. The recorder rejects hard-reserved chords (including `⇧⌘/` / `⇧⌘ß` for every user assignment) and warns on latent ones.
- Mac implementation: `ReservedChords` (static table in ExplorerCore) merged at runtime with the MENUS-G15 list by `KeyBindingRegistry`; `ReservedChords.exemptions` contains exactly the pair (`help.macExplorerHelp`, `⌘?`), and the catalog test fails on any other default binding that equals a reserved chord; the probe never synthesizes Esc combinations.
- Notes: "Static list + runtime detection" replaces the research's static list. `⌘`+grave accent is never hard-coded.

**MENUS-G22 · Services shortcuts and user App Shortcuts (NSUserKeyEquivalents)** — `P2` · `full` · owner: ExplorerModel(EffectiveShortcutResolver)
- Behaviour:
  - Key equivalents of other apps' Services (for example Safari "Search With Google" `⇧⌘L`, Stickies `⇧⌘Y`) are shadowed by MacExplorer's own menu equivalents while MacExplorer is active (accepted, Finder does the same; Appendix A §7 #62).
  - User App Shortcuts (System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts) override menu items by localized title. Settings ▸ Keyboard shows them read-only with the badge "Set by macOS (App Shortcuts)" („Von macOS festgelegt (App-Kurzbefehle)“); tooltips, the Keyboard Shortcuts window and Diagnostics show the override.
  - Help documents that an App Shortcut defined for a German title stops matching when the app runs in English (and vice versa).
- Mac implementation: read `NSMenuItem.userKeyEquivalent` and honour `usesUserKeyEquivalents` while building the effective table; `NSUserKeyEquivalents` is never written.
- Notes: The registry is the app's own editor; App Shortcuts remain a system feature.

**MENUS-G23 · Corrected default bindings (delta to CMD-520 and the other areas)** — `P0` · `full` · owner: ExplorerCore(KeyBindingPreset)
- Behaviour: The presets contain these corrections (all already in Appendix A §2/§7):
  - Size All Columns to Fit `⌃+` (+ hidden `⌃=` for US, localization off; `⌃ Num+`); Zoom In `⌘+` (+ hidden `⌘=`), Zoom Out `⌘−`, Actual Size `⌘0`.
  - Layouts `⌃⇧1`…`⌃⇧8` (views.md `⌃⌘1…8` superseded); Group By `⌃⌘0`…`⌃⌘7`; Sort By `⌃⌥⌘1`…`⌃⌥⌘7` (VoiceOver-annotated, MENUS-G17).
  - Previous Tab `⌃⇧⇥` registered as `"\u{19}"` + `[.control, .shift]`; `⇧⌘[`/`⇧⌘]` registered as `"["`/`"]"` + `[.shift, .command]`.
  - `⌦`, `⇧⌦`, `⌘←`/`⌘→`, `⌫`, `↩`, Home/End, Space, `⌥Space`, `⌥↩` are responder-level (MENUS-G9).
  - Help `⌘?` + hidden `F1`; global new window `⌥⌘E`; Eject All `⌥⇧⌘E`; global search unassigned; Open in Terminal, Move To, Copy To and New Text Document unassigned. For these unassigned commands the key recorder pre-fills the suggested chord (`⌃⇧⌘F`, `⌃⇧⌘T`, `⌃⇧⌘M`, `⌃⇧⌘C`, `⌃⇧⌘N`), which the user confirms.
  - Type-ahead input uses `event.characters` with dead-key composition (MENUS-G8).
- Mac implementation: presets are regenerated from the catalog; a unit test asserts that no two commands share an effective chord on the CI layout.
- Notes: Details Pane is `⌥⌘I` with `⌥⇧⌘P` as hidden alternate (Appendix A §7 #14 settles the views.md sketch).

**MENUS-G14 · Keyboard layout test matrix** — `P0` · `full` · owner: App(KeymapLayoutE2ETests)
- Behaviour:
  - Automated part: `KeymapLayoutE2ETests` run the MENUS-G3 probe against the real main menu of the launched app on the machine's current layout and assert: no unreachable binding except the documented ones (`⌘?` on German); no two commands on one physical chord; no binding equal to an enabled system hotkey (MENUS-G15); no `⌃⌥` binding except the annotated Sort By set.
  - Manual part: the tester adds U.S. (or ABC), German, Swiss German and French (AZERTY) input sources, switches **while the app runs**, and records per row the key shown in the menu, the physical keys that fire it (Diagnostics window) and pass/fail:

| Command (canonical) | U.S./ABC | German (measured) | Swiss German | French AZERTY |
|---|---|---|---|---|
| Back `⌘[` / Forward `⌘]` | `⌘[` / `⌘]` | `⌘Ö` / `⌘Ä` | record (typed `⌥⌘5`/`⌥⌘6`) | record (typed `⌥⇧⌘5` / `⌥⇧⌘` + `) °` key) |
| Previous/Next Tab `⇧⌘[` / `⇧⌘]` | same | `⇧⌘Ö` / `⇧⌘Ä` | record | record |
| Previous/Next Tab `⌃⇧⇥` / `⌃⇥` | same | same | same | same |
| Zoom In `⌘+` | `⌘=` (hidden) and `⇧⌘=` | `⌘+`, `⌘ Num+` | record (typed `⇧⌘1`) | `⌘=` (hidden) and `⇧⌘=` |
| Zoom Out `⌘−` / Actual Size `⌘0` | same | same | same | `⌘−` / record `⌘` + `à 0` |
| Size All Columns to Fit `⌃+` | `⌃=` (hidden) | `⌃+`, `⌃ Num+` | record (typed `⌃⇧1`) | `⌃=` (hidden) |
| Hidden Items `⇧⌘.` | same | `⇧⌘.` | `⇧⌘.` | record (`⇧⌘;`) |
| Status Bar `⌘/` | `⌘/` | `⌘ß` | record (typed `⇧⌘7`) | record (typed `⇧⌘:`) |
| Help `⌘?` / `F1` | `⌘?` / fn F1 | unreachable / fn F1 (system `⇧⌘ß`) | record / fn F1 | record / fn F1 |
| Settings `⌘,` | same | same | same | `⌘` + `, ?` key |
| Tabs `⌘1`…`⌘9` | same | same | same | record: `⌘` + `&` (no `⇧`) expected |
| Layouts `⌃⇧1`…`⌃⇧8` | same | same | same | record (6 risky) |
| Group By `⌃⌘0`…`⌃⌘7`, Sort By `⌃⌥⌘1`…`⌃⌥⌘7` | same | same | same | record (0 and 6 risky) |
| `⌥⌘L`, `⌥⌘C`, `⌥⌘V` | same | same | same | same (labelled letters) |
| `⌘⌫` / `⌦`, `⌥⌘⌫` / `⇧⌦` | same | same | same | same |
| Global new window `⌥⌘E` | physical E | physical E | physical E | physical E |
| Type-ahead `@`, `é`, `ê` | `⇧2`, `⌥E`+E, `⌥I`+E | `⌥L`, `´`+E, `^`+E | `⌥G`, `´`+E, `^`+E | `@` key, `é` key, `^`+E |

  - Definition of done: every row passes on all four layouts; the menu shows the key that fires; a live input-source switch updates menus, tooltips and help without relaunch; the German column matches the measured values on macOS 26.
- Mac implementation: UI-test host = MacExplorer.app; the probe tables of US and German are checked in for the unit tests of CMD-520.
- Notes: CI runners use U.S.; Swiss German and French AppKit results were not measurable in research (switching the user's global input source) and are recorded in this matrix. Show All Tabs is not provided (no native tabbing, Appendix A §7 #52).

#### 6.7.12 Keyboard layouts and key encoding

How canonical US chords behave on other keyboard layouts. The German results below were measured on the development machine (macOS 27, German ISO keyboard) and must be re-checked on macOS 26 (MENUS-G14).

**MENUS-G1 · Automatic key-equivalent localization (measured on German) and policy** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour:
  - Automatic key-equivalent localization stays **on** app-wide, so German users get what Apple's apps show: Back `⌘Ö`, Forward `⌘Ä`, Previous/Next Tab `⇧⌘Ö`/`⇧⌘Ä`, Status Bar `⌘ß`, Zoom In `⌘+` (dedicated key, also `⌘ Num+`), Zoom Out `⌘−`, Actual Size `⌘0`, Hidden Items `⇧⌘.`, Settings `⌘,`, letter chords with `⌥⌘` on the labelled letter, digits on the physical digit key.
  - Letters, digits, arrows, Return, Tab, F-keys and `⌫` are never changed by localization.
  - Key-equivalent mirroring keeps its default (relevant only for right-to-left localizations, which 1.0 does not ship).
  - Chords that localization makes unreachable are never bound: `'` (becomes a dead `´`), `{`/`}` with `⌘`; `⌘?` stays only for US/ABC with the MENUS-G6 fallbacks.
- Mac implementation: `NSMenuItem.allowsAutomaticKeyEquivalentLocalization` and `allowsAutomaticKeyEquivalentMirroring` keep their default YES (apps linked against SDK 12+); `applicationShouldAutomaticallyLocalizeKeyEquivalents(_:)` is not overridden; the opt-out is set only on the hidden US alternates of MENUS-G4. Localization is applied after `finishLaunching`, also to menus not attached to the main menu; afterwards `keyEquivalent` returns the localized string while `keyEquivalentModifierMask` keeps the canonical mask (never persisted, MENUS-G2). Encoding: `⌘⌫` = `"\u{8}"` (NSBackspaceCharacter; `"\u{7F}"` would fire on `⌘⌦`), `⇧`-brackets = `"["`/`"]"` + `[.shift, .command]`, `⌃⇧⇥` = `"\u{19}"`.
- Notes: Windows matches accelerators on virtual-key codes; macOS matches characters, which is why this policy exists. Turning localization off would move `⌘/` onto `⇧⌘7`, a system hotkey on the test machine.

**MENUS-G4 · Zoom and "Size all columns to fit" with `+`, `-`, `=` on all layouts** — `P1` · `full` · owner: App(MainMenuBuilder)
- Behaviour:
  - Zoom In `⌘+` (primary), Zoom Out `⌘−`, Actual Size `⌘0`; Size All Columns to Fit `⌃+` (Windows Ctrl+Plus). Keypad `⌘ Num+` / `⌘ Num−` / `⌃ Num+` fire the same items.
  - US and French users press `⌘=` / `⌃=` without Shift (hidden alternates); on German the hidden alternate stays on the harmless `⇧⌘0` / `⌃⇧0` instead of being localized to `*`.
  - Menus show "Zoom In ⌘+" and "Size All Columns to Fit ⌃+" on every layout; the hidden alternate never appears.
- Mac implementation: primary items use `keyEquivalent "+"` (German, Austrian and German–Standard have an unshifted `+` key). Per command one hidden alternate: `keyEquivalent "="`, same mask, `isHidden = true`, `allowsKeyEquivalentWhenHidden = true`, `allowsAutomaticKeyEquivalentLocalization = false`. Swiss German types `+` as `⇧1`; the AppKit result is recorded in MENUS-G14.
- Notes: Resolves the views.md proposals `⌘=`/`⌘-` and "`⌘` + keypad-plus, alias `⌥⌘0`" (Appendix A §7 #18, #19). Behaviour of zoom and column sizing: VIEW-011, VIEW-026.

**MENUS-G5 · Bracket bindings: Back/Forward and Previous/Next Tab** — `P0` · `full` · owner: ExplorerCore(KeyShortcut)
- Behaviour:
  - Back `⌘[` / Forward `⌘]` fire as `⌘Ö` / `⌘Ä` on German and Austrian layouts; the hidden tab alternates `⇧⌘[` / `⇧⌘]` fire as `⇧⌘Ö` / `⇧⌘Ä`.
  - Layout-independent alternates always work: `⌘←`/`⌘→` and `⌫` in the item list (responder-level), mouse buttons 4/5, the swipe gesture, `⌃⇥`/`⌃⇧⇥` for tabs.
  - No hidden "typed character" alternates (`⌥⌘5`/`⌥⌘6`) are registered for German (they would collide with the VoiceOver-safe Sort By set of MENUS-G17).
  - *Help ▸ Coming from Windows* lists the per-layout keys, for example "German keyboard: Back ⌘Ö, Forward ⌘Ä, previous/next tab ⇧⌘Ö/⇧⌘Ä or ⌃⇥" / „Deutsche Tastatur: Zurück ⌘Ö, Vorwärts ⌘Ä, vorheriger/nächster Tab ⇧⌘Ö/⇧⌘Ä oder ⌃⇥“.
- Mac implementation: `KeyShortcut` normalizes `⇧`-bracket chords to `"["`/`"]"` + `[.command, .shift]` and rejects `"{"`/`"}"` (measured unreachable on German with localization on); `⌃⇧⇥` is stored as `"\u{19}"` + `[.control, .shift]` (`"\t"` + `⌃⇧` never fires). The catalog test fails on a forbidden encoding.
- Notes: Swiss German and French typed forms are recorded in MENUS-G14. TAB-013 relies on this.

**MENUS-G6 · `.` `/` `?` `\` `` ` `` `<` bindings, the Help shortcut and the window-cycling key** — `P1` · `full` · owner: App(MainMenuBuilder)
- Behaviour:
  - Hidden Items `⇧⌘.` (German `⇧⌘.`); Status Bar `⌘/` (German `⌘ß`).
  - Help: `help.macExplorerHelp` keeps `⌘?` (reachable on US/ABC, unreachable on German) plus a hidden `F1` (fn F1) in both presets; the system Help-menu search key (`⇧⌘/`, German `⇧⌘ß`) always opens the Help search field. The Keyboard Shortcuts window shows "Help: F1 or ⇧⌘ß (German keyboard)" / „Hilfe: F1 oder ⇧⌘ß (deutsche Tastatur)“.
  - Never bound: `` ⌘` ``, the layout's window-cycling key (German `⌘´`; `` ⌘` `` localizes to `⌘<`) and `⌥⌘´`.
  - Show All Tabs `⇧⌘\` is not provided (no native window tabbing).
- Mac implementation: the window-cycling and drawer chords are read from symbolic hotkeys 27 and 51 (MENUS-G15) instead of being hard-coded.
- Notes: The Finder-compatible preset keeps `⇧⌘.` and `⌘/` exactly like Finder.

**MENUS-G7 · Digit-row bindings on AZERTY** — `P0` · `full` · owner: App(DigitRowFallback)
- Behaviour:
  - Digit bindings (`⌘1`…`⌘9` tabs, `⌃⇧1`…`⌃⇧8` layouts, `⌃⌘0`…`⌃⌘7` Group By, `⌃⌥⌘1`…`⌃⌥⌘7` Sort By) fire on the physical number-row key on every layout, like Windows' positional VK_1…VK_9: on French AZERTY `⌘` + the `& 1` key without Shift selects tab 1.
  - Menus show "⌘1". A binding that works only through the fallback carries the badge "Works by key position (AZERTY)" („Funktioniert über die Tastenposition (AZERTY)“) in Settings ▸ Keyboard.
- Mac implementation: primary mechanism = character key equivalents `"1"`…`"9"`, `"0"`. Fallback, enabled per binding only when the probe reports it unreachable: an `NSApplication` subclass `sendEvent(_:)` override matches `keyCode` ∈ {0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19, 0x1D} (digits 1…9, 0) plus the exact modifier mask, dispatches the command before menu matching, and never runs while the first responder has marked text.
- Notes: French layout data: `⌃`, `⌃⇧`, `⌃⌘`, `⌃⌥⌘` give digits except on the 6, 9 and 0 keys (U+001D, U+001C, nothing), which are the most likely fallback cases. Whether AppKit already matches `⌘1` on `⌘&` must be measured (MENUS-G14).

**MENUS-G8 · Option-produced characters must stay typeable** — `P0` · `full` · owner: ExplorerCore(KeyBindingRules)
- Behaviour:
  - No default and no user-recorded menu key equivalent is unmodified, `⇧`-only, `⌥`-only or `⇧⌥`-only on a printable key. The only `⌥`-only defaults (`⌥Space`, `⌥`+arrows, `⌥↩`) are responder-level keys of the browser views.
  - Users can type Option characters in the rename field, address bar, search box and type-ahead on every layout (German `⌥L` @, `⌥5` [, `⌥6` ], `⌥7` |, `⌥⇧7` \, `⌥8` {, `⌥9` }, `⌥N` ~ (dead), `⌥E` €, `⌥Space` U+00A0; Swiss German `⌥G` @; French `⌥⇧L` |; German–Standard `⌥Q` @).
  - Type-ahead builds its buffer from `event.characters` (not `charactersIgnoringModifiers`) and composes dead keys (German `´` + e = é, French `^` + e = ê).
  - Every local key-event monitor returns the event unchanged when the first responder is an `NSTextView` or an `NSTextInputClient` with marked text.
  - The recorder warns when an in-app chord types a character on the current layout: "⌥L types @ on your German keyboard; the file list will treat it as typing." / „⌥L tippt auf deiner deutschen Tastatur @; die Dateiliste behandelt die Taste als Eingabe.“
- Mac implementation: rule check in `KeyBindingRules` (used by the catalog tests and the recorder); printable check via `UCKeyTranslate` for the current layout; dead-key composition via `interpretKeyEvents(_:)` on a hidden `NSTextInputClient` or `UCKeyTranslate` carrying `deadKeyState`.
- Notes: The nav.md type-ahead design with `charactersIgnoringModifiers` is superseded (Appendix A §7 #63). The Windows AltGr = Ctrl+Alt pitfall is the reason for the rule. Dependencies: VIEW-187, NAV-093.

**MENUS-G11 · Input methods, dead keys and marked text** — `P1` · `full` · owner: ExplorerBrowserUI(KeyInputRouting)
- Behaviour:
  - `⌃Space` and `⌃⌥Space` (input-source switching, symbolic hotkeys 60 and 61) are never bound, even while disabled.
  - List-level bindings and type-ahead do nothing while a text client has marked text (IME composition) or a dead key is pending; the composed character is then accepted.
  - IME shortcuts (for example Kotoeri `⌃⇧J`, `⌃⇧K`, `⌃⇧;`) keep working inside the text fields.
- Mac implementation: `NSTextInputClient.hasMarkedText()` check before list-level dispatch; `UCKeyTranslate` `deadKeyState` for pending dead keys. The Globe/fn and Caps Lock input switching is invisible to apps and needs no handling.
- Notes: Prepares additional UI languages beyond en/de.

**MENUS-G12 · F-key bindings on Mac keyboards (fn/Globe, standard function keys, Touch Bar)** — `P1` · `full` · owner: ExplorerDesign(KeyEquivalentFormatter)
- Behaviour:
  - Every F-key command has a non-F-key route in the Windows preset: F1 → Help menu / `⇧⌘/`; F2 → File ▸ Rename (Finder preset `↩`); F3 → `⌘F`; F4 → `⌘L` (history `⌥↓` in the address field); F5 → `⌘R`; F6/`⇧F6` → `⇥`/`⇧⇥` and *Window ▸ Move Focus to Next/Previous Pane*; `⇧F10` → `⇧⌘M`, `⌃↩`, secondary click; F11 → `⌃⌘F`.
  - Tooltips, the Keyboard Shortcuts window and Settings ▸ Keyboard show "fn F2" while `com.apple.keyboard.fnState` is false and "F2" while it is true (re-read on app activation).
  - Never bound: F11, `⇧F11`, `⌃F1`…`⌃F8`, `⌘F5`, `⌥⌘F5`.
  - The onboarding for Windows users explains fn and offers a link to System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Function Keys; the app never changes that setting.
- Mac implementation: `UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState")` (global domain); `KeyEquivalentFormatter` renders the fn prefix. Optional `NSTouchBar` with Back, Forward, Up, New Folder, Rename, Quick Look and Move to Trash (P2) for Touch Bar Macs supported by macOS 26.
- Notes: Apple keyboards send dedicated key codes for Mission Control and Spotlight that apps never see as F-keys.

**MENUS-G13 · Numpad-only Windows bindings on keyboards without a keypad** — `P2` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour:
  - Navigation tree: Num * expands everything below the selected node, Num + expands, Num − collapses (keypad keys only); on every keyboard `⌥→` expands recursively, `→` expands, `←` collapses.
  - Main-row `*`, `+` and `-` feed type-ahead in the tree and the item list (names such as `-draft.txt`, `+notes.md`).
  - Size All Columns to Fit: `⌃+` (main row on German, `⇧=` on US with the hidden `⌃=`) and `⌃ Num+`.
  - While VoiceOver's NumPad Commander is on, VoiceOver takes the keypad (documented, not fought).
  - *Help ▸ Coming from Windows* lists `⌥→` / `→` / `←` / `⌃+` next to the Num keys.
- Mac implementation: keypad keys are identified by `keyCode` (0x43 `*`, 0x45 `+`, 0x4E `-`, 0x4B `/`, 0x51 `=`, 0x41 decimal, 0x4C Enter, 0x52–0x5C digits, 0x47 Clear), not by `NSEvent.ModifierFlags.numericPad` (arrow keys carry it too), in the outline view's `keyDown(with:)`.
- Notes: Tree behaviour: PANE-022, PANE-023; column sizing: VIEW-026.

#### 6.7.13 Keys, text fields and assistive technology

Rules that keep the file-level shortcuts from breaking text editing and that keep MacExplorer out of the key space of macOS, VoiceOver and Full Keyboard Access.

**MENUS-G9 · Function keys, arrows, Return and Forward Delete versus text fields** — `P0` · `full` · owner: ExplorerBrowserUI(KeyInputRouting)
- Behaviour:
  - While the rename field, the address field or the search field is editing, `⌦`, `⇧⌦`, `⌫`, `↩`, Space, `⌥Space`, `⌥`/`⌘`/`⇧`+arrows, Home/End/PgUp/PgDn and `⌥↩` edit text only: no item is moved to the Trash, deleted, opened, renamed or navigated.
  - Remaining window-scope chords validate against the editing context: `F2` while renaming is a no-op; `F4` while the address field edits toggles its history drop-down; `⌘⌫` in a field deletes to the start of the line; `⌘X`/`⌘C`/`⌘V`/`⌘Z` act on the text (MENUS-G10).
  - The rename field never receives newline or tab characters: `⌥↩`, `⌃↩`, `⌥⇥` and `⌃⇥` inside it insert nothing.
  - The menus still **show** `⌦`, Space, `↩` and the other responder-level keys (D-21).
- Mac implementation: these keys are bindings of kind `.responder`, handled in `keyDown(with:)`/`doCommand(by:)` (`deleteForward:`, `moveToBeginningOfLine:`, `insertNewline:` …) of the item list, navigation tree, tab strip, breadcrumb, command bar, status bar and pane chrome, and act only while one of those is first responder. Display: `NSMenuDelegate.menuWillOpen(_:)` sets their `keyEquivalent`, `menuDidClose(_:)` clears it, so keystroke-time menu matching can never take the key from a text field (a disabled menu item still consumes its chord, measured). `file.moveToTrash` forwards `deleteToBeginningOfLine:` to an editing field editor if `⌘⌫` reaches the menu first. The rename delegate's `control(_:textView:doCommandBy:)` rejects `insertNewlineIgnoringFieldEditor:`, `insertLineBreak:`, `insertTabIgnoringFieldEditor:` and `insertParagraphSeparator:`.
- Notes: Windows suspends accelerators while an edit control has focus; Mac users expect the same. The research harness used a non-key window; MENUS-G24 confirms the dispatch order with a real key window. Dependencies: OPS-085, NAV-034, SRCH-009.

**MENUS-G10 · Cut/Copy/Paste/Undo must be nil-targeted standard actions** — `P0` · `full` · owner: App(MainMenuBuilder)
- Behaviour: In one session the same menu items and chords (`⌘X`, `⌘C`, `⌘V`, `⌘Z`, `⇧⌘Z`, `⌘A`) act on text while a field editor is first responder and on files while a browser view is first responder. Move Item Here (`⌥⌘V`) is implemented only by the file views and is disabled while a text field edits.
- Mac implementation: `target = nil` with the standard selectors `cut(_:)`, `copy(_:)`, `paste(_:)`, `selectAll(_:)`, `undo(_:)`, `redo(_:)` (resolved through `NSResponder.undoManager`) and the custom `pasteAsMove(_:)`. Custom-targeted clipboard items are forbidden: a `MainMenuBuilder` test asserts `target == nil` for `edit.cut`, `edit.copy`, `edit.paste`, `edit.moveItemHere`, `select.all`, `edit.undo` and `edit.redo`.
- Notes: Protects the P0 cut/paste goal: file `⌘X`/`⌘V` must never break text `⌘X`/`⌘V`. File semantics: OPS-002, OPS-004.

**CMD-349 · Cancel (Esc)** — `P0` · `full` · owner: ExplorerBrowserUI(KeyInputRouting)
- Behaviour: `⎋` cancels the innermost active task and nothing else:
  - open menu → closes it (system); drag started by MacExplorer → cancels the drag; alert or sheet → Cancel;
  - rename field → cancels the rename (old or default name kept); address field → first closes the suggestion list, then reverts and leaves edit mode; search field → 1st closes suggestions, 2nd clears the text and closes the search (pre-search folder, selection and scroll position return), 3rd (empty box) focuses the item list;
  - Quick Look panel → closes; slide show → exits;
  - item list or tree → in this order: cancels a pending **cut** (ghosting ends; the URLs stay on the pasteboard as a copy), dismisses an open infotip, stops loading (`view.stop`, also `⌘.`).
  - With nothing to cancel, `⎋` has no effect.
- Mac implementation: `cancelOperation(_:)` in each responder; `view.stop` "Stop" / „Stoppen“ (`⌘.`[L], `⎋`[L]); scopes and precedence as Appendix A §3.4.
- Notes: The Windows "Esc cancels a pending cut" behaviour is unverified on 25H2; it is implemented and verified in acceptance (Appendix A §7 #61). Dependencies: OPS-003, NAV-022, SRCH-004, OPS-037.

**MENUS-G17 · VoiceOver: keep default bindings out of the VO namespace (⌃⌥)** — `P1` · `full` · owner: ExplorerCore(KeyBindingPreset)
- Behaviour:
  - No default binding contains both `⌃` and `⌥`, except Sort By `⌃⌥⌘1`…`⌃⌥⌘7` (kept for Finder parity and annotated; collides with VO-⌘-digit "Describe hot spot").
  - `keyboard.avoidVoiceOverKeys` ("Avoid VoiceOver keys (⌃⌥)" / „VoiceOver-Tasten vermeiden (⌃⌥)“, default off) remaps Sort By to `⌥⌘1`…`⌥⌘7` (`⌥⌘8` is skipped, system Zoom). While VoiceOver runs and the setting is off, Settings ▸ Keyboard shows an inline suggestion to turn it on.
  - Settings ▸ Keyboard shows a "VoiceOver" badge on `⌃⌥` bindings with the tooltip "While VoiceOver is on, press VO-Tab first" / „Wenn VoiceOver aktiv ist, drücke zuerst VO-Tab“; the Keyboard Shortcuts window mentions VO-Tab while VoiceOver runs.
  - Documented, not fought: NumPad Commander (VO-Clear) takes the keypad, Keyboard Commander (VO-⇧-K) can take `⌥`+key including `⌥`+arrows and `⌥Space`, Quick Nav takes arrows and letters (type-ahead is inactive while it is on).
- Mac implementation: `NSWorkspace.shared.isVoiceOverEnabled` (KVO). Collisions that led to the rule: `⌃⌥⌘E` (VO-⌘-E), `⌃⌥⌘T` (VO-⌘-T), `⌃⌥⌘M`, `⌃⌥⌘C`, `⌃⌥Space` (VO-Space and input-source hotkey 61), `⌃⌥E`.
- Notes: The research proposals `⌃⌥⌘E` (CMD-430), `⌃⌥E` (TAB-031), `⌃⌥⌘T` (NAV-077, DEV-128), `⌃⌥⌘M`/`⌃⌥⌘C` (OPS-017/018) and `⌃⌥Space` (SRCH-093) are superseded (MENUS-G23). The `⌃⌥`-at-drop trackpad gesture of the drop menu is not a VO command and stays (OPS-025).

**MENUS-G19 · Mission Control, Spaces and window tiling versus view, group and navigation bindings** — `P0` · `full` · owner: ExplorerCore(KeyBindingPreset)
- Behaviour:
  - Never bound: `⌃↑`, `⌃↓`, `⌃←`, `⌃→` and their `⌃⇧` variants, the fn/Globe+`⌃` tiling keys (F, C, R, arrows) and fn+`⌃⇧` / fn+`⌃⌥⇧` arrows.
  - Latent, never bound by default in either preset (warning badge when the user assigns them): `⌃1`…`⌃9`, `⌃0`, `⌃⌥1`…`⌃⌥6`, `⌃` + keypad digits (D-19).
  - Used and conflict-free: `⌃⇧1`…`⌃⇧8` (layouts), `⌃⌘0`…`⌃⌘7` (Group By), `⌃⌘↑`, `⌃⌘←`, `⌃⌘→`, `⌥`+arrows, `⌘1`…`⌘9`.
  - With "Switch to Desktop 1…9" enabled, `⌃⇧1`, `⌃⌘1` and `⌘1` still change layout, grouping and tab.
- Mac implementation: runtime check through MENUS-G15.
- Notes: Layouts are `⌃⇧1`…`⌃⇧8`; views.md `⌃⌘1…8` is superseded because those chords are Group By.

**MENUS-G20 · Full Keyboard Access and "Keyboard navigation"** — `P1` · `partial` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour:
  - Every control is reachable with Keyboard navigation and Full Keyboard Access, every command has a menu item, focus rings are visible, and there is no keyboard trap.
  - The key-view loop follows plan §5.6: tab strip → navigation bar (address, then search) → command bar → navigation pane → content → details/preview pane → status bar.
  - Where Full Keyboard Access takes a key, a documented fallback exists: `⌃⇥`/`⌃⇧⇥` tabs → `⇧⌘]`/`⇧⌘[` (German `⇧⌘Ä`/`⇧⌘Ö`); Space (Quick Look) → File ▸ Quick Look, and `keyboard.commandYAction` = Quick Look makes `⌘Y` Quick Look; Tab → F6.
- Mac implementation: explicit `nextKeyView` chain; `focusRingType = .default`. `NSApp.isFullKeyboardAccessEnabled` reflects only System Settings ▸ Keyboard ▸ Keyboard navigation; there is no public API for the Accessibility "Full Keyboard Access" state, so no code branches on it.
- Notes: partial because the Full Keyboard Access state is unreadable. The research focus order (navigation pane first) is superseded by plan §5.6 (D-20). Dependencies: NAV-092, A11Y-G047.

**MENUS-G21 · Screenshot shortcuts versus Windows Ctrl+Shift+digit** — `P0` · `full` · owner: ExplorerCore(ReservedChords)
- Behaviour:
  - No default binding uses `⇧⌘`+digit or `⌃⇧⌘`+digit. The recorder rejects `⇧⌘3`–`⇧⌘7` and `⌃⇧⌘3`–`⌃⇧⌘7` while they are enabled system hotkeys and warns on the other `⇧⌘`/`⌃⇧⌘` digits.
  - Windows Ctrl+Shift+1…8 map to `⌃⇧1`…`⌃⇧8` (the Control key sits where Ctrl sits on a PC).
  - *Help ▸ Coming from Windows*: "Views: ⌃⇧1…⌃⇧8 (the Control key, as on Windows). ⇧⌘3/4/5 stay screenshots." / „Ansichten: ⌃⇧1 … ⌃⇧8 (die Control-Taste, wie unter Windows). ⇧⌘3/4/5 bleiben Bildschirmfotos.“
- Mac implementation: the screenshot hotkeys are physical (key codes 0x14, 0x15, 0x17, 0x16, 0x1A) and sit on the same keys on every layout; user-changed screenshot keys are detected by MENUS-G15.
- Notes: `⌃⇧9` stays unused because the Columns layout is not in 1.0 (D-15).

**MENUS-G24 · System and assistive-technology collision matrix** — `P0` · `full` · owner: App(KeymapLayoutE2ETests)
- Behaviour: The tester runs the release build with a real key window on macOS 26 and on the newest macOS available at release and records each row; the results are attached to the release checklist:

| Situation | Steps | Expected |
|---|---|---|
| Default macOS settings | Press every binding of the Windows preset | Each fires its command; none triggers Mission Control, a screenshot, input switching, Spotlight or Force Quit |
| `⌃1`–`⌃9` desktops enabled | Enable "Switch to Desktop 1…9", press `⌃⇧1`, `⌃⌘1`, `⌘1` | Layout / Group By / tab change; no desktop switch; no conflict badge on them |
| Input sources `⌃Space` / `⌃⌥Space` enabled | Add a second input source, press them | The input source changes; MacExplorer does nothing; no binding shows a conflict |
| VoiceOver on (`⌘F5`) | Press `⌃⌥⌘1`, then VO-Tab `⌃⌥⌘1` | The first goes to VoiceOver, the second sorts by Name; "VoiceOver" badges shown; *Avoid VoiceOver keys* offered and remaps Sort By to `⌥⌘1`…`⌥⌘7` |
| VoiceOver on, global hotkey | Press `⌥⌘E` in another app | A new MacExplorer window opens; VoiceOver unaffected |
| Full Keyboard Access on | Tab into the list; press Space, `⌃⇥`, `⇧⌘]` (German `⇧⌘Ä`) | Result recorded; Quick Look works via Space or the documented fallback; tabs switch via `⇧⌘]` |
| Editing rename / address / search field | Press `⌦`, `⇧⌦`, `⌘←`, `⌘→`, `⌘↑`, `⌘↓`, Home, End, `⌘⌫`, F2, F4, `⌘C`, `⌘V`, `⌘X`, `⌘Z` | Only text editing happens (F4 opens the address history); no file is trashed, deleted, opened or navigated |
| File list focused | `⌘X` then `⌘V` in another folder; `⌘C`/`⌘V`; `⌥⌘V` | Move and copy of files with the cut marker (OPS area) |
| Unknown-owner system entries | Press `⌃⌘S`, `⇧⌘F` | Navigation pane toggles / Recents opens; if not, the binding is moved and the change recorded |
| `⌥⇧⌘⎋`, `⌥⌘⎋` | Review only (not pressed) | No binding and no recorder assignment possible |
| fn state | Toggle "Use F1, F2, etc. keys as standard function keys" | Help and tooltips switch between "fn F2" and "F2" after reactivation |
| Keyboard without keypad | Use `⌥→`, `→`, `←`, `⌃+` | Tree expand all / expand / collapse and column autosize work |

- Mac implementation: manual procedure with the Diagnostics window (MENUS-G3) as the recording tool.
- Notes: Confirms the harness measurements of MENUS-G9 and the unknown-owner analysis of MENUS-G15.

#### 6.7.14 Global, system and Windows-key shortcuts

The Windows-key and shell shortcuts related to Explorer. Most are system functions on both platforms; MacExplorer adds one configurable global hotkey and otherwise leaves the system's keys alone.

**MENUS-G18 · Global "open MacExplorer" hotkey (Win+E) and other global hotkeys** — `P1` · `partial` · owner: App(GlobalHotKeyController)
- Behaviour:
  - Default global shortcut **`⌥⌘E`** (D-05; changed by the owner from `⌃⇧⌘E`: one hand reaches ⌥ next to ⌘, `⌘E` keeps working in other apps, `⌃⌥` belongs to VoiceOver), setting `general.globalShortcut.openWindow` ("Open MacExplorer from anywhere:" / „MacExplorer von überall öffnen:“) in Settings ▸ General ▸ Global shortcuts, on by default in both presets, with a key recorder and an off switch; shown in the onboarding. Only the built-in default is ⌥⌘E: an absent value resolves to it, a chord the user stored (also ⌃⇧⌘E or Off) is kept, and [Use Suggestion] after Turn Off as well as Restore Defaults bring it back. What it opens follows `general.globalShortcut.opens` (A new window · A new tab in the front window · The front window; default new window at `general.startLocation`); the window behaviour is TAB-031 (NAV-122 refers to it).
  - The optional global search shortcut `general.globalShortcut.search` ("Search in MacExplorer from anywhere:" / „Von überall in MacExplorer suchen:“) is **unassigned** by default; its recorder suggests `⌃⇧⌘F`.
  - Validation of a global chord: contains `⌘` or `⌃`; is not a hard or latent system hotkey (MENUS-G15); contains no `⌃⌥` pair (VoiceOver); equals no in-app binding of any scope. If another app already registered the chord, the recorder row shows "This shortcut is already used by another app." / „Dieser Kurzbefehl wird bereits von einer anderen App verwendet.“ (the TAB-031 message); the chord is not stored, and the previous shortcut stays stored, registered and active.
  - The system delivers a registered hot key to MacExplorer before any app sees the key, also when MacExplorer is frontmost, so no in-app binding uses `⌥⌘E`: Eject All moved to `⌥⇧⌘E` and is a normal File menu item below Eject (no longer its `[⌥]` alternate). While MacExplorer runs, `⌥⌘E` is unavailable to other apps (for example Safari's Develop ▸ Empty Caches); the user can pick another chord.
  - The hotkey works only while MacExplorer runs; the onboarding offers *Open at login* (default off, D-09).
- Mac implementation: `RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(cmdKey | optionKey), EventHotKeyID(signature:id:), GetApplicationEventTarget(), 0, &ref)` with `kEventHotKeyExclusive` (`eventHotKeyExistsErr` = already used by another app: the new chord is discarded and the previous registration is kept, TAB-031); measured on SDK 26.5 / macOS 27: no deprecation warning, `noErr`, no TCC permission. The chord is stored as physical key code + modifiers (Appendix B type `Shortcut?`), so it is the key labelled E on QWERTY, QWERTZ and AZERTY; the recorder displays it with `UCKeyTranslate`. The app target re-registers on every change of the setting and unregisters on quit.
- Notes: Supersedes the research proposals `⌃⌥⌘E` (CMD-430, CMD-339, DEV), `⌃⌥E` (TAB-031) and `⌃⌥Space` (SRCH-093). partial: Windows' Win+E works without Explorer running; on the Mac the app must run.

**CMD-350 · Menu bar focus** — `P2` · `n/a` · owner: App(MainMenuBuilder)
- Behaviour: Windows F10 activates the app's menu bar. MacExplorer binds no key for it: macOS provides menu-bar focus through the system shortcut `⌃F2` (fn`⌃F2`), which is reserved (MENUS-G12), and the Help menu search reaches every command.
- Mac implementation: nothing to implement beyond keeping `⌃F2` unbound and every command in the menu bar (principle 2).
- Notes: Documented in docs/FEATURES.md with the Mac alternative `⌃F2` and Help ▸ Search.

**CMD-354 · Screenshot** — `P2` · `n/a` · owner: ExplorerCore(ReservedChords)
- Behaviour: PrtScn has no in-app meaning; macOS screenshots use `⇧⌘3`, `⇧⌘4`, `⇧⌘5` (system), which MacExplorer never binds (MENUS-G21).
- Mac implementation: part of the reserved list.
- Notes: Documented in docs/FEATURES.md with the Mac alternative `⇧⌘3`/`⇧⌘4`/`⇧⌘5`.

**CMD-433 · Win+X Quick Link menu › File Explorer** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: The Windows power-user menu is a shell feature without a macOS counterpart.
- Mac implementation: none.
- Notes: Closest Mac alternative: the Dock icon and its Dock menu (New Window, New Tab, Pinned/Frequent Folders), or the global shortcut `⌥⌘E` (MENUS-G18).

**CMD-436 · Win+. (emoji) in rename and address fields** — `P2` · `full` · owner: App(MainMenuBuilder)
- Behaviour: `⌃⌘Space` (and Globe+E) opens the system Character Viewer in the rename field, the address field and the search field; the chosen character is inserted at the caret. Edit ▸ Emoji & Symbols (system-added) is present in English and German. MacExplorer never binds `⌃⌘Space`.
- Mac implementation: standard field editors; the Edit menu is built so that AppKit inserts its system items (AutoFill, Start Dictation…, Emoji & Symbols); `⌃⌘Space` is in the reserved list.
- Notes: Whether a name containing emoji is valid is decided by the rename validation (OPS-086).

**CMD-437 · Win+V (clipboard history)** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: MacExplorer offers no clipboard history of its own.
- Mac implementation: none; pasteboard writes of MacExplorer (file URLs plus the path as text) appear automatically in the macOS clipboard history when the user has enabled it.
- Notes: Closest Mac alternative: the system clipboard history of macOS 26 (Spotlight) and Edit ▸ Show Clipboard (`edit.showClipboard`).

**CMD-440 · Win+Ctrl+F** — `P2` · `n/a` · owner: docs(FEATURES.md)
- Behaviour: "Search for PCs" in an Active Directory domain has no macOS counterpart in a file manager.
- Mac implementation: none.
- Notes: Closest Mac alternative: Go ▸ Network (`⇧⌘K`) and Connect to Server… (`⌘K`).

**CMD-442 · Win+PrtScn / Win+Shift+S** — `P2` · `n/a` · owner: ExplorerCore(ReservedChords)
- Behaviour: Screenshot capture stays with macOS (`⇧⌘3`, `⇧⌘5`); MacExplorer binds none of these chords.
- Mac implementation: part of the reserved list (MENUS-G21).
- Notes: Closest Mac alternative: the macOS Screenshot app; its save location (`com.apple.screencapture` `location`, default Desktop) is an ordinary folder. A dedicated "Screenshots" sidebar location is not part of the 1.0 catalogs.

Cross-references:

- **CMD-430 · Win+E** → specified in Navigation and address bar: NAV-122 — Win+E behaviour; binding ⌥⌘E (D-05) and registration in MENUS-G18
- **CMD-431 · Taskbar jump list for File Explorer** → specified in Tabs and windows: TAB-051 — jump list → Dock menu (Pinned Folders ▸, Frequent Folders ▸, New Window, New Tab); NAV-140 (Navigation and address bar) only refers back to this entry
- **CMD-432 · Win+R (Run) with paths** → specified in Navigation and address bar: NAV-051 — Win+R → Go ▸ Go to Folder… ⇧⌘G (address parser)
- **CMD-434 · Win+S / Win+Q (search)** → specified in Search: SRCH-093 — Win+S → optional global search shortcut, unassigned by default (MENUS-G18)
- **CMD-435 · Win+D / Win+M (desktop)** → specified in Tabs and windows: TAB-054 — Win+D / Win+M → system Show Desktop, `window.minimizeAll` ⌥⌘M [⌥]
- **CMD-438 · Win+arrows (Snap)** → specified in Tabs and windows: TAB-054 — Win+arrows → macOS window tiling and the Window menu
- **CMD-439 · Win+number / Shift+click (new instance)** → specified in Tabs and windows: TAB-050 — Win+number / Shift+click → Dock click and Dock menu ▸ New Window
- **CMD-441 · Win+Pause** → specified in Navigation pane, Home, panes and Properties: PANE-162 — Win+Pause → Tools ▸ System ▸ About This Mac
- **CMD-443 · Explorer as the system file manager (Finder replacement)** → specified in Devices, network, cloud and integrations: DEV-192, DEV-193 — `app.makeDefaultFileBrowser` (Settings ▸ Advanced ▸ Default file manager)

#### 6.7.15 Dialog keyboard conventions

How MacExplorer's own dialogs, sheets and secondary windows honour the Windows dialog keys (Microsoft list) in their Mac form. System panels (`NSOpenPanel`, `NSSavePanel`, `NSAlert`) keep their native behaviour. Dialog-specific access keys (conflict dialog `⌘R`/`⌘S`/`⌘L`, error dialog `⌘T`/`⌘S`) are specified with those dialogs (OPS-059, OPS-065).

**CMD-450 · F4 in dialogs** — `P2` · `full` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: A focused pop-up button or combo box in any MacExplorer dialog opens its list with Space, `↓` or `⌥↓` (Keyboard navigation on); the list is navigated with arrows and closed with `↩` (choose) or `⎋` (keep the old value).
- Mac implementation: native `NSPopUpButton`/`NSComboBox`; SwiftUI `Picker` in forms uses the menu style so that the native control and its keys apply.
- Notes: Windows F4 is not mapped (F4 is a hardware key on Apple keyboards).

**CMD-451 · Ctrl+Tab / Ctrl+Shift+Tab in tabbed dialogs** — `P1` · `full` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: In the Properties window (and every other tabbed MacExplorer window, for example Settings) `⌃⇥` / `⌃⇧⇥` and `⇧⌘]` / `⇧⌘[` select the next / previous tab; from the last tab `⌃⇥` wraps to the first (Windows). The keys act on the window's tabs, never on the browser tabs behind it (scope P, Appendix A §3.4).
- Mac implementation: `performKeyEquivalent(with:)` in the window's tab controller; `⌃⇧⇥` matched as `"\u{19}"` (MENUS-G5).
- Notes: Full Keyboard Access may take `⌃⇥`; `⇧⌘]`/`⇧⌘[` remain (MENUS-G20). Dialog framework: PANE-107.

**CMD-452 · Ctrl+1…9 in tabbed dialogs** — `P2` · `full` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: `⌘1`…`⌘9` select tab *n* of the key Properties window (in tab order); a number beyond the tab count does nothing. While the Properties window is key these chords never switch browser tabs.
- Mac implementation: scope P binding handled in the window before the main menu (Appendix A §1.4 dispatch order).
- Notes: Appendix A §7 #67.

**CMD-453 · Tab / Shift+Tab** — `P1` · `full` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: `⇥` / `⇧⇥` move forward / backward through the controls of every sheet and dialog in visual order (top to bottom, leading to trailing). With Keyboard navigation on every control is reached; with it off, text fields and lists only (macOS default). There is no keyboard trap: `⎋` always leaves an embedded list or popover.
- Mac implementation: explicit key-view loop per sheet (`nextKeyView`, SwiftUI `focusable`/`FocusState`); verified with Keyboard navigation on and off.
- Notes: System setting "Keyboard navigation" decides the reach (MENUS-G20).

**CMD-454 · Alt+underlined letter** — `P2` · `n/a` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: Mac dialogs have no underlined mnemonics and none are drawn. The Mac equivalents apply: `↩` = default button, `⎋` and `⌘.` = Cancel, and the explicit `⌘`-letter equivalents that individual dialogs define (Appendix A §3.3).
- Mac implementation: `NSButton.keyEquivalent`.
- Notes: Documented in docs/FEATURES.md with the Mac alternative (default/cancel buttons and dialog `⌘`-letter keys).

**CMD-455 · Spacebar on a check box** — `P2` · `full` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: Space toggles the focused check box in every MacExplorer dialog, including the "File Conflicts" list (Keyboard navigation on).
- Mac implementation: native `NSButton` check boxes / SwiftUI `Toggle` with the check-box style.
- Notes: The conflict list itself is OPS-060.

**CMD-456 · Backspace in Open/Save dialogs** — `P2` · `full` · owner: ExplorerDialogsUI(FolderPickerSheet)
- Behaviour: In system Open/Save panels `⌘↑` goes to the enclosing folder (native). MacExplorer's own folder pickers (Move to Folder…, Copy to Folder…, extraction destination) support `⌘↑` for the parent folder as well.
- Mac implementation: `NSOpenPanel` behaviour is native; the folder list of the own picker handles `⌘↑` in `keyDown(with:)` and shows the parent folder with the previous folder selected.
- Notes: Windows Backspace is not mapped in pickers (on the Mac `⌫` is text deletion in the picker's path field).

**CMD-457 · Arrow keys in option groups** — `P2` · `full` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: With a radio group focused, `↑`/`↓` (vertical) or `←`/`→` (horizontal) move the choice (Keyboard navigation on).
- Mac implementation: native radio groups (`NSButton` radio / SwiftUI `Picker(.radioGroup)`).
- Notes: —

**CMD-458 · Enter / Esc in dialogs** — `P0` · `full` · owner: ExplorerDialogsUI(DialogKeyHandling)
- Behaviour: In every alert and sheet `↩` activates the default button and `⎋` or `⌘.` activate Cancel. Exception: "Replace or Skip Files" has **no** default button (`↩` does nothing, avoiding data loss) and `⎋` stops the operation (OPS-059).
- Mac implementation: `NSAlert` / sheet buttons with `keyEquivalent = "\r"` and `"\u{1b}"`; SwiftUI `.keyboardShortcut(.defaultAction)` / `.cancelAction`.
- Notes: —

#### 6.7.16 Keyboard shortcut rows owned by other areas

Rows of the Microsoft "File Explorer keyboard shortcuts" list, the undocumented Explorer keys and the Mac bonus keys. Each row is a binding of a Command ID whose behaviour belongs to another area; the Mac chord is fixed in Appendix A §2/§3 and validated by CMD-520 and MENUS-G14.

Cross-references:

- **CMD-300 · Focus address bar (Alt+D)** → specified in Navigation and address bar: NAV-030 — `address.edit` ⌘L, `go.goToFolder` ⇧⌘G (⌥D is not used: it types ∂)
- **CMD-301 · Properties (Alt+Enter)** → specified in Navigation pane, Home, panes and Properties: PANE-106 — `file.properties` ⌘I, ⌥↩[L]
- **CMD-302 · Back (Alt+Left / Backspace)** → specified in Navigation and address bar: NAV-070, NAV-091 — `go.back` ⌘[ · ⌘←[L] · ⌫[L] (`keyboard.deleteKeyAction`, D-07)
- **CMD-303 · Create shortcut by drag (Alt+drag)** → specified in File operations: OPS-023 — ⌥⌘-drag = create alias
- **CMD-304 · Preview pane (Alt+P)** → specified in Navigation pane, Home, panes and Properties: PANE-081 — `view.previewPane` ⇧⌘P
- **CMD-305 · Forward (Alt+Right)** → specified in Navigation and address bar: NAV-071 — `go.forward` ⌘] · ⌘→[L]
- **CMD-306 · Details pane (Alt+Shift+P)** → specified in Navigation pane, Home, panes and Properties: PANE-069 — `view.detailsPane` ⌥⌘I (⌥⇧⌘P hidden)
- **CMD-307 · Up one level (Alt+Up)** → specified in Navigation and address bar: NAV-072 — `go.up` ⌘↑[L]
- **CMD-308 · Move focus without selecting + toggle (Ctrl+Arrow+Space)** → specified in Views, sorting, grouping and selection: VIEW-186 — ⌥+arrows[I] focus-only move, ⌥Space[I] `select.toggleFocused`
- **CMD-309 · Delete to Recycle Bin (Ctrl+D / Delete)** → specified in File operations: OPS-075 — `file.moveToTrash` ⌘⌫ · ⌦[L]; Windows Ctrl+D is not mapped (⌘D = Duplicate)
- **CMD-310 · Focus search box (Ctrl+E / Ctrl+F)** → specified in Search: SRCH-002 — `search.find` ⌘F (F3 hidden); ⌘E stays Eject
- **CMD-311 · Focus address bar (Ctrl+L)** → specified in Navigation and address bar: NAV-030 — `address.edit` ⌘L
- **CMD-312 · Copy by drag (Ctrl+drag)** → specified in File operations: OPS-023 — ⌥-drag = copy
- **CMD-313 · Icon size by wheel (Ctrl+scroll)** → specified in Views, sorting, grouping and selection: VIEW-011 — ⌘-scroll, pinch, `view.zoomIn` ⌘+ / `view.zoomOut` ⌘− / `view.zoomActualSize` ⌘0 (MENUS-G4)
- **CMD-314 · New window (Ctrl+N)** → specified in Tabs and windows: TAB-030 — `file.newWindow` ⌘N
- **CMD-315 · View mode (Ctrl+Shift+1…8)** → specified in Views, sorting, grouping and selection: VIEW-010 — layouts ⌃⇧1…⌃⇧8 (MENUS-G19, MENUS-G21)
- **CMD-316 · Expand tree to current folder (Ctrl+Shift+E)** → specified in Navigation pane, Home, panes and Properties: PANE-021; Navigation and address bar: NAV-130 — `nav.expandToCurrentFolder` ⇧⌘E
- **CMD-317 · Go to tab n (Ctrl+1…9)** → specified in Tabs and windows: TAB-014 — `tab.select1`…`tab.select9` ⌘1…⌘9 (MENUS-G7 positional fallback)
- **CMD-318 · Size all columns to fit (Ctrl+Plus)** → specified in Views, sorting, grouping and selection: VIEW-026 — `column.sizeAllToFit` ⌃+ (⌃= hidden, ⌃ Num+)
- **CMD-319 · New folder (Ctrl+Shift+N)** → specified in File operations: OPS-095 — `file.newFolder` ⇧⌘N
- **CMD-320 · Previous tab (Ctrl+Shift+Tab)** → specified in Tabs and windows: TAB-013 — `tab.previous` ⌃⇧⇥ (registered as U+0019, MENUS-G5), ⇧⌘[ hidden
- **CMD-321 · New tab (Ctrl+T)** → specified in Tabs and windows: TAB-002 — `tab.new` ⌘T
- **CMD-322 · Close tab (Ctrl+W)** → specified in Tabs and windows: TAB-004 — `tab.close` ⌘W
- **CMD-323 · Next tab (Ctrl+Tab)** → specified in Tabs and windows: TAB-013 — `tab.next` ⌃⇥, ⇧⌘] hidden
- **CMD-324 · End** → specified in Views, sorting, grouping and selection: VIEW-184 — End[L] selects the last item
- **CMD-325 · Rename (F2)** → specified in File operations: OPS-083 — `file.rename` F2 (fn F2)
- **CMD-326 · Search (F3)** → specified in Search: SRCH-002 — F3 = hidden binding of `search.find`
- **CMD-327 · Address bar (F4)** → specified in Navigation and address bar: NAV-063 — `address.showHistory` F4 · ⌥↓[A]
- **CMD-328 · Refresh (F5)** → specified in Views, sorting, grouping and selection: VIEW-203 — `view.refresh` ⌘R, F5 hidden
- **CMD-329 · Cycle focus (F6)** → specified in Navigation and address bar: NAV-092 — `window.focusNextArea` F6 / `window.focusPreviousArea` ⇧F6 (D-20)
- **CMD-330 · Full screen (F11)** → specified in Tabs and windows: TAB-055 — `window.fullScreen` ⌃⌘F (F11 is the system Show Desktop key)
- **CMD-331 · Home** → specified in Views, sorting, grouping and selection: VIEW-184 — Home[L] selects the first item
- **CMD-332 · Left arrow (tree)** → specified in Navigation pane, Home, panes and Properties: PANE-022 — ← [N] collapse / move to parent
- **CMD-333 · Right arrow (tree)** → specified in Navigation pane, Home, panes and Properties: PANE-022 — → [N] expand / move to first child
- **CMD-334 · Extend selection (Shift+arrows)** → specified in Views, sorting, grouping and selection: VIEW-185 — ⇧+arrows extend from the anchor
- **CMD-335 · Permanent delete (Shift+Delete)** → specified in File operations: OPS-076 — `file.deletePermanently` ⌥⌘⌫ · ⇧⌦[L]
- **CMD-337 · Move by drag (Shift+drag)** → specified in File operations: OPS-023 — ⌘-drag (also ⇧-drag) = move
- **CMD-338 · Extended menu (Shift+right-click)** → specified in this area: CMD-191 — ⌥- or ⇧-secondary-click opens the full (classic) style once
- **CMD-339 · Open Explorer (Win+E)** → specified in Navigation and address bar: NAV-122 — Win+E; the default chord ⌥⌘E and its registration are MENUS-G18 (D-05)
- **CMD-340 · Cut** → specified in File operations: OPS-002 — `edit.cut` ⌘X
- **CMD-341 · Copy** → specified in File operations: OPS-001 — `edit.copy` ⌘C; ⌃Help (Ctrl+Insert) not bound by default
- **CMD-342 · Paste** → specified in File operations: OPS-004 — `edit.paste` ⌘V; ⇧Help (Shift+Insert) not bound by default
- **CMD-343 · Undo** → specified in File operations: OPS-106 — `edit.undo` ⌘Z
- **CMD-344 · Select all** → specified in File operations: OPS-112 — `select.all` ⌘A
- **CMD-345 · Refresh** → specified in Views, sorting, grouping and selection: VIEW-203 — `view.refresh` ⌘R / F5
- **CMD-346 · Redo** → specified in File operations: OPS-107 — `edit.redo` ⇧⌘Z, ⌘Y hidden (`keyboard.commandYAction`)
- **CMD-347 · Close document/tab** → specified in Tabs and windows: TAB-004 — `tab.close` ⌘W (⌃F4 is a system key)
- **CMD-348 · Close window** → specified in Tabs and windows: TAB-045, TAB-059 — `window.closeWindow` ⇧⌘W, `app.quit` ⌘Q
- **CMD-351 · Open selected item (Enter)** → specified in Views, sorting, grouping and selection: VIEW-195 — ↩[L] opens (`keyboard.returnKeyRenames` switches to rename)
- **CMD-352 · Window menu** → specified in Tabs and windows: TAB-026 — Alt+Space window menu: not applicable (macOS has no window system menu)
- **CMD-353 · App switching** → specified in Tabs and windows: TAB-047, TAB-050 — ⌘⇥ and the window-cycling key stay with the system
- **CMD-355 · Copy as path** → specified in File operations: OPS-014 — `edit.copyAsPath` ⇧⌘C (⌥⌘C hidden)
- **CMD-356 · Help** → specified in Mac integration: MAC-G084 — `help.macExplorerHelp` ⌘? + hidden F1 (MENUS-G6)
- **CMD-359 · Expand all below (tree)** → specified in Navigation pane, Home, panes and Properties: PANE-023 — `nav.expandAll` Num *[N] · ⌥→[N]
- **CMD-360 · Expand/collapse (tree)** → specified in Navigation pane, Home, panes and Properties: PANE-022, PANE-023 — `nav.expand` / `nav.collapse` Num + / Num −[N], → / ←
- **CMD-361 · Expand/collapse all groups** → specified in Views, sorting, grouping and selection: VIEW-052 — `group.expandAll` ⌃⌘→ / `group.collapseAll` ⌃⌘←
- **CMD-362 · Page navigation** → specified in Views, sorting, grouping and selection: VIEW-184 — PgUp / PgDn move the selection by one page
- **CMD-363 · Type-to-select** → specified in Views, sorting, grouping and selection: VIEW-187; Navigation and address bar: NAV-093; Search: SRCH-006 — type-ahead; input composition rules in MENUS-G8 and MENUS-G11
- **CMD-364 · Space** → specified in Mac integration: MAC-G005; Views, sorting, grouping and selection: VIEW-186 — Space[L] = Quick Look (documented deviation), ⌥Space[I] = toggle the focused item
- **CMD-365 · Extend to start/end** → specified in Views, sorting, grouping and selection: VIEW-185 — ⇧Home / ⇧End / ⇧PgUp / ⇧PgDn extend the selection
- **CMD-367 · Rename-mode keys** → specified in File operations: OPS-085 — rename field ↩ / ⎋ / ⇥ / ⇧⇥ (Appendix A §3.2)
- **CMD-368 · Address bar keys** → specified in Navigation and address bar: NAV-032, NAV-034, NAV-047 — address field keys (Appendix A §3.2)
- **CMD-369 · Search box keys** → specified in Search: SRCH-004, SRCH-005 — search field keys (Appendix A §3.2)
- **CMD-370 · Open in new window/tab (keyboard)** → specified in Tabs and windows: TAB-027, TAB-032 — ⌘↩ = Open in New Tab, ⌥⌘↩ = Open in New Window
- **CMD-371 · Mouse back/forward buttons** → specified in Navigation and address bar: NAV-100, NAV-101 — mouse buttons 4/5, swipe
- **CMD-372 · Properties by Alt+double-click** → specified in Navigation pane, Home, panes and Properties: PANE-106 — ⌥-double-click = Properties (`keyboard.optionDoubleClick`)
- **CMD-373 · Click selection modifiers** → specified in Views, sorting, grouping and selection: VIEW-181, VIEW-182 — ⌘-click toggle, ⇧-click range, ⌘⇧-click add range
- **CMD-374 · Duplicate (Mac-only)** → specified in File operations: OPS-021 — `file.duplicate` ⌘D
- **CMD-375 · Reopen closed tab (Mac bonus)** → specified in Tabs and windows: TAB-080 — `tab.reopenClosed` ⇧⌘T
- **CMD-376 · Duplicate tab** → specified in Tabs and windows: TAB-009 — `tab.duplicate`, no default key (Appendix A §7 #50)
- **CMD-378 · Finder "Go" shortcuts (Mac bonus)** → specified in Navigation and address bar: NAV-076; Devices, network, cloud and integrations: DEV-113, DEV-114 — Go menu Finder chords (⇧⌘H, ⇧⌘D, ⇧⌘O, ⌥⌘L, ⇧⌘A, ⇧⌘U, ⇧⌘I, ⇧⌘K, ⇧⌘R, ⇧⌘F, ⇧⌘L, ⇧⌘G, ⌘K)
- **CMD-379 · "Open File Explorer to" start location** → specified in Navigation and address bar: NAV-120 — `general.startLocation` (default Home)

#### 6.7.17 Mouse, trackpad and drag gestures

Mouse, trackpad and drag gestures of the Windows research list. The gesture-to-command mapping is Appendix A §3.5; behaviour belongs to the owning areas.

Cross-references:

- **CMD-400 · Double-click** → specified in Views, sorting, grouping and selection: VIEW-195 — double-click opens (single-click mode per Settings ▸ General ▸ Click items as follows)
- **CMD-401 · Right-button drag (drop menu)** → specified in File operations: OPS-025 — drop menu (right-drag, ⌃⌥ at the drop, `keyboard.alwaysAskOnDrop`)
- **CMD-402 · Ctrl+Shift+drag** → specified in File operations: OPS-023 — ⌥⌘-drag = create alias
- **CMD-403 · Drop onto a program** → specified in File operations: OPS-031 — drop onto an app
- **CMD-404 · Drop onto an archive** → specified in File operations: OPS-032 — drop onto an archive
- **CMD-405 · Drop onto the Recycle Bin** → specified in File operations: OPS-033 — drop onto the Trash (⌥ = Delete Permanently… with confirmation)
- **CMD-406 · Hover during drag (spring-loading)** → specified in Navigation and address bar: NAV-G014; Navigation pane, Home, panes and Properties: PANE-027 — spring-loading, Space during a drag springs at once
- **CMD-407 · Drop targets in the window chrome** → specified in File operations: OPS-027, OPS-028, OPS-029 — drop targets in breadcrumb, navigation pane and tabs
- **CMD-408 · Rubber-band (marquee) selection** → specified in Views, sorting, grouping and selection: VIEW-183 — rubber-band selection
- **CMD-409 · Slow click to rename** → specified in File operations: OPS-083 — slow second click starts rename
- **CMD-410 · Hover infotip** → specified in Navigation pane, Home, panes and Properties: PANE-105 — hover infotips
- **CMD-411 · Middle-click** → specified in Tabs and windows: TAB-028 — middle-click on a folder opens it in a new tab that becomes active by default (in the background only with `general.tabs.openInBackground` on; ⇧ inverts); on a tab: close; on empty tab-strip space: new tab
- **CMD-412 · Cancel drag** → specified in File operations: OPS-037 — ⎋ cancels a drag
- **CMD-413 · Drag feedback text** → specified in File operations: OPS-024 — drop caption and badges
- **CMD-414 · Drag to and from other apps (virtual files)** → specified in File operations: OPS-034, OPS-035 — drag to and from other apps, file promises
- **CMD-415 · Default drop effect rules** → specified in File operations: OPS-022 — default drop effect
- **CMD-416 · Open in new tab or window by click** → specified in Navigation and address bar: NAV-102 — ⌘-double-click = new tab, ⌥⌘-double-click = new window
- **CMD-417 · Trackpad gestures (Mac bonus)** → specified in Navigation and address bar: NAV-101; Views, sorting, grouping and selection: VIEW-011; Mac integration: MAC-G008 — swipe = Back/Forward, pinch = icon size, force click = Quick Look

#### 6.7.18 Open issues

1. **Send To folder targets have no setting.** The research proposed "Send To folder targets: Copy (default) / Behave like drag and drop". Appendix B defines no key, so CMD-209 fixes the behaviour to *copy*. If the Windows drop semantics (move on the same volume) should be selectable, Appendix B needs a key such as `files.sendTo.folderTargets`.
2. **Choose Application buttons differ from DEV-186.** DEV-186 proposes three buttons ([Just Once], [Always for this file] via the undocumented `com.apple.LaunchServices.OpenWith` xattr, [Always for all .ext files] as default). CMD-202 keeps the Windows two-button model with [Just Once] as default (no system change without an explicit choice, principle 5) and offers the per-file default through *Always Open With ▸*, using the public `NSWorkspace.setDefaultApplication(at:toOpenFileAt:)`. The DEV area's specification of DEV-186 must follow this (or the decision log must decide otherwise).
3. **Extract command titles disagree between the appendices.** Appendix B labels `files.archives.extraExtractCommands` "Show “Extract Here” and “Extract to Folder”" / „„Hier entpacken“ und „In Ordner entpacken“ anzeigen“, while Appendix A titles the commands "Extract Here" / „Hier extrahieren“ and "Extract to “%@”" / „Nach „%@“ extrahieren“. One German verb (entpacken vs. extrahieren) and one English title must be chosen.
4. **Components not yet listed in plan §4.2.** This area uses `ContextMenuBuilder` (ExplorerDesign), `KeyBindingRules`, `ReservedChords`, `CommandBarLayout` (ExplorerCore), `EffectiveShortcutResolver`, `ShortcutReachabilityProbe` (ExplorerModel), `SystemShortcutService`, `QuickActionService` (ExplorerSystem), `GlobalHotKeyController`, `DigitRowFallback` (app target) and the sheets `CustomizeCommandBarSheet`, `ChooseApplicationSheet`, `ShortcutDiagnosticsWindow`, `SettingsKeyboardTab`, `SettingsFilesTab`, `DialogKeyHandling`, `FolderPickerSheet` (ExplorerDialogsUI). Plan §4.2 places "item context menus" in ExplorerBrowserUI; this area puts the shared builder into ExplorerDesign so that BrowserUI and ChromeUI (tree, tabs, breadcrumb, command bar ▾ menus) use one implementation. §4.2 should list these components.
5. **`files.confirmOpeningMoreThan` covers Print and Edit here.** Its Appendix B label speaks only of opening ("Ask before opening more than … items at once"); CMD-196 applies the same threshold to Print… and Edit (the Windows limit covers Open, Print and Edit). Confirm, or restrict the confirmation to Open.
6. **Show in Finder must reach Finder even when MacExplorer is the `NSFileViewer`.** CMD-257 uses `open -R -b com.apple.finder`; MAC-G062 lists `open -R` behaviour with a changed `NSFileViewer` as unverified. If the `-b` form is not honoured, a Finder `reveal` Apple Event (Automation permission) is the fallback; verify on macOS 26.
7. **Live re-localization of key equivalents after an input-source switch is unverified** (MENUS-G2, MENUS-G14). The fallback (re-applying the canonical key equivalents on the change notification) must be measured before the matrix is signed off.
8. **Icon-row placement when a menu opens upwards** (CMD-246) relies on computing the direction from the invocation point, the menu height and the screen's visible frame; AppKit does not report the final direction. If the computation is unreliable, the row stays at the top in all cases (document the deviation).
9. **Appendix A §3.5 still calls middle-click a "background tab".** Its rows for middle-click on a folder and on navigation-pane nodes, breadcrumb segments, Home tiles and tags say "background tab", while Appendix B (`general.tabs.openInBackground`, default off) and TAB-028 make new tabs active. CMD-411 follows Appendix B; Appendix A §3.5 should be corrected (the same finding as the Tabs area's open issue 1).
10. **`⌘?` and the Help search key are one chord on US/ABC.** MENUS-G16 exempts `help.macExplorerHelp` `⌘?` from the reserved list, but MENUS-G6 promises both that `⌘?` opens MacExplorer Help on US/ABC and that `⇧⌘/` always opens the Help search field. Only one of them can fire while symbolic hotkey 98 is on. Measure which one wins on macOS 26 and word MENUS-G6 and the Keyboard Shortcuts window to match; F1 stays the layout-independent Help key.
