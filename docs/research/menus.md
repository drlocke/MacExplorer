# Research: Command bar, ribbon, context menus and keyboard shortcuts (area CMD)

This file lists every command surface of Windows File Explorer, so that MacExplorer can reproduce it 1:1 in a native Mac form. It covers the Windows 11 command bar (21H2 to 25H2, plus Insider changes up to August 2026), the Windows 10 ribbon (File menu, core tabs, all contextual tool tabs, Quick Access Toolbar), the modern and classic ("Show more options") context menus for every kind of target, the "Send to" and "Open with" machinery, the complete official Microsoft list of File Explorer keyboard shortcuts, the undocumented shortcuts and mouse and modifier gestures, and the Explorer-related Windows key shortcuts. The file ends with a proposed Mac menu bar that holds every command, and a table of keyboard conflicts and how each is resolved.

Each feature has these fields: **id**, **name**, **windows** (the exact behaviour), **shortcut** (the Windows key, then the proposed Mac key), **mac** (implementation APIs and TCC notes), **design** (the Mac adaptation), **feasibility** and **priority**. IDs are stable. Other research areas (FILE operations, NAV/address bar, TABS, VIEW, PANE/preview, SRCH, PROP, SET/Folder Options, ARCH, NET, DRV, TRASH) cover some of these commands in depth. Here they appear as *commands*, meaning where they live and how they are invoked, and they are cross-referenced where the other area owns the behaviour.

Conventions used below:

* `⌘` Command, `⌥` Option, `⌃` Control, `⇧` Shift, `⌫` Delete (Backspace), `⌦` Forward Delete (fn+⌫ on laptops), `↩` Return, `⎋` Esc.
* "Win" = Windows logo key. "Ctrl→Cmd" = the Windows Ctrl combination maps to the same combination with ⌘.
* F-keys on Mac keyboards need `fn` (or Globe) unless "Use F1, F2, etc. keys as standard function keys" is enabled. Every command bound to an F-key therefore also gets a non-F-key binding or a menu item.
* "System conflict" means macOS reserves the combination system-wide (Mission Control, screenshots, input sources, Spotlight, accessibility). "Finder conflict" means only Finder uses it, so a Finder replacement may reassign it, but Mac users may expect the Finder meaning.

---

### 0. Keymap policy (applies to every shortcut below)

**CMD-000 — Keymap policy and presets**
- windows: Explorer uses Ctrl-based shortcuts, F-keys, Alt-based navigation (Alt+←/→/↑), Backspace for Back, Enter to open, F2 to rename, Delete to recycle, Space to toggle selection, Shift+F10/Menu key for the context menu, and Alt KeyTips on the Win10 ribbon (Alt+H, Alt+V …).
- shortcut: n/a (policy)
- mac: Keep one central `KeyBindingRegistry` (a JSON resource, overridable by the user in `~/Library/Application Support/MacExplorer/KeyBindings.json`). It holds `commandID → [KeyChord]`. The main menu is built from the registry, with `NSMenuItem.keyEquivalent` + `keyEquivalentModifierMask`, using `NSF2FunctionKey`… for F-keys. Chords that NSMenu cannot express are handled by a `performKeyEquivalent`/`keyDown` responder in the file-list controller. These include plain ⌫ (Back), ↩ (Open), Space, ⌥Space, numpad keys, ⇧F10 and Home/End. Menu validation goes through `NSMenuItemValidation`/`NSUserInterfaceValidations` so that every surface shares one enablement logic: menu bar, toolbar, context menu and Dock menu.
- design: Rules, in priority order: (1) never override a **system** shortcut; (2) Ctrl→⌘ wherever the result is free; (3) where Ctrl→⌘ collides with a system shortcut or a deeply ingrained Mac convention (⌘H, ⌘M, ⌘Q, ⇧⌘3/4/5, ⌃Space, ⌃arrows), keep the **literal Control key** (⌃), as macOS itself does for ⌃Tab. (4) Where Windows has no shortcut, adopt the Finder shortcut for the same function (⌘I, ⌥⌘C, ⌃⌘A, ⇧⌘., ⌘K, ⇧⌘G…). Two presets are offered in Settings › Keyboard: **"Windows (default)"** (this document) and **"Finder-compatible"**. The Finder preset gives ⌘1–⌘4 = views, ↩ = rename, ⌘D = duplicate, ⌘E = eject, ⌘R = show original, ⇧⌘T = show tab bar. Settings also has a searchable shortcut editor with conflict detection and a "Reset to preset" button.
- feasibility: full
- priority: P0

---

### 1. Windows 11 command bar (the toolbar under the address bar)

Windows 11 (21H2 and later) replaced the ribbon with a single-row *command bar*. From left to right it has: **New ▾**, the icon-only group **Cut, Copy, Paste, Rename, Share, Delete**, **Sort ▾**, **View ▾**, **Filter ▾** (Home only), *contextual buttons*, and **See more (…)**. From 23H2 there is also a **Details** toggle at the far right. Icons have tooltips that include the shortcut, for example "Cut (Ctrl+X)". When the window is narrow, buttons collapse into the "…" overflow. Disabled buttons are shown dimmed rather than hidden.

**CMD-001 — Command bar container**
- windows: A single row of buttons that changes with the location (Home, This PC, folder, Recycle Bin, Gallery, search results, Network) and with the selection type (image, zip, drive …). Labels are shown for New/Sort/View/contextual buttons. The clipboard group is icon-only. Overflow goes into "…". It cannot be customised (unlike the Win10 QAT).
- shortcut: none (F6 moves focus into it; Tab and arrow keys move between buttons).
- mac: `NSToolbar` (unified style, `window.toolbarStyle = .unified`) with `NSToolbarItem`/`NSMenuToolbarItem` (for the ▾ items) and `NSToolbarItemGroup` for the clipboard group (`.selectOne`/`.momentary` representation, `controlRepresentation = .automatic` so it collapses to a menu when space is short). A `ToolbarContextController` observes location and selection and inserts or removes contextual items with `insertItem(withItemIdentifier:at:)`/`removeItem(at:)`. Validation uses `NSToolbarItemValidation`. Overflow is native (the ›› chevron).
- design: The Mac toolbar sits in the title bar region (unified), with back/forward/up/address/search in the same toolbar or in a second custom row (the NAV area decides). Keep Windows 11 order. Show SF Symbols (`folder.badge.plus`, `scissors`, `doc.on.doc`, `doc.on.clipboard`, `pencil`, `square.and.arrow.up`, `trash`, `arrow.up.arrow.down`, `square.grid.2x2`, `line.3.horizontal.decrease`, `ellipsis.circle`). Allow "Customize Toolbar…" (a Mac bonus, which also replaces the Win10 QAT, see CMD-058). Tooltips show the Mac shortcut, for example "Cut (⌘X)".
- feasibility: full
- priority: P0

**CMD-002 — New ▾ menu**
- windows: A split menu button. Items (Windows 11 24H2 default install): **Folder** (Ctrl+Shift+N), **Shortcut**, separator, then registered ShellNew types in alphabetical order: **Bitmap image**, **Compressed (zipped) Folder**, **Rich Text Document** (gone in 24H2+ along with WordPad), **Text Document**, plus app-registered types such as Microsoft Word Document, Microsoft Excel Worksheet, Microsoft PowerPoint Presentation, Microsoft Access Database, Contact (Win10) and **Library** (only inside Libraries). The new item gets a unique name: `New folder`, `New folder (2)`, `New folder (3)`…; `New Text Document.txt`, `New Text Document (2).txt`; `New Bitmap image.bmp`; `New Compressed (zipped) Folder.zip`; `New Rich Text Document.rtf`. It is created in the current folder, selected and scrolled into view, and **enters inline rename immediately**, with the base name selected and the extension not selected. Pressing Esc keeps the default name. It is disabled in read-only locations (This PC, Home, Recycle Bin, search results, Network). Most ShellNew files are 0 bytes, except Compressed (zipped) Folder, which is a valid empty ZIP (22-byte end-of-central-directory record). "Shortcut" starts the **Create Shortcut wizard** ("What item would you like to create a shortcut for?" › "Type the location of the item:" [Browse…] › Next › "What would you like to name the shortcut?" › Finish). German names: `Neuer Ordner`, `Neuer Ordner (2)`, `Neues Textdokument.txt`.
- shortcut: Ctrl+Shift+N (folder) → **⇧⌘N**. Mac bonus: New Folder with Selection → **⌃⌘N** (Finder). The other entries have no shortcut, but the user can assign them (for example ⌃⌥⌘N for Text Document).
- mac: `FileManager.createDirectory(at:withIntermediateDirectories:false)` and `FileManager.createFile(atPath:contents:)`. The unique name comes from a `UniqueNameGenerator` that implements the Windows `Name (n)` pattern, which differs from Finder's `untitled folder 2`. Templates are app-bundled (`Templates/empty.zip`, `empty.rtf` = `{\rtf1}`, minimal valid `.docx/.xlsx/.pptx` OOXML created in-process, and Pages/Numbers/Keynote only if those apps are installed, detected via `NSWorkspace.urlForApplication(withBundleIdentifier:)`). A **user templates folder** `~/Library/Application Support/MacExplorer/Templates/` stands in for ShellNew: each file there appears as `New <file name>`. Shortcut = Finder alias, made with `URL.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`. An option also makes symlinks (`FileManager.createSymbolicLink`). The "Library" entry creates an app-level library (see CMD-166). Rename-on-create is triggered through the view's `beginRename(item:)`. All of this is undoable ("Undo New").
- design: File › New ▸ submenu, toolbar "New ▾" (`NSMenuToolbarItem`, primary click = New Folder, like the Windows split button), and the background context menu New ▸. The Create Shortcut wizard becomes a Mac sheet with a path field, a "Browse…" button (`NSOpenPanel`) and a name field. Localise the default names in EN and DE, with EN as the fallback.
- feasibility: full (OOXML templates: full; ShellNew registry: not-applicable, replaced by the templates folder)
- priority: P0 (Folder, Text Document, Shortcut), P1 (others)

**CMD-003 — Cut**
- windows: Marks the selection for move. Items are shown **ghosted/semi-transparent** until they are pasted or the clipboard content changes. Pressing Esc in the originating view is widely reported to cancel the pending cut (the icons return to normal); verify this on 25H2. Pasting moves the files and clears the clipboard. Cut is disabled with no selection or in read-only locations. It works across windows and apps (the shell data object carries the `Preferred DropEffect` = MOVE).
- shortcut: Ctrl+X → **⌘X**.
- mac: `NSPasteboard.general`: `clearContents()` + `writeObjects([NSURL])` (file URLs, `public.file-url`). Add the legacy `NSFilenamesPboardType` for compatibility, a plain-text representation of the paths, and a **private marker type** `com.macexplorer.pasteboard.operation` = `"move"` plus the source window's UUID. Record `pasteboard.changeCount`. Ghosting is drawn by comparing each item's URL with a `CutSet` that stays valid while `changeCount` is unchanged; it is checked on `NSApplication.didBecomeActiveNotification` and on a 1 s timer. Esc in the file view clears the `CutSet` and the private marker (the file URLs stay on the pasteboard, so a later paste becomes a copy). Finder cannot read "cut" state: pasting in Finder yields a copy, and Finder users use ⌥⌘V. Document this. Cut in the rename text field acts on text (the responder chain handles it automatically).
- design: Edit › Cut, toolbar icon, context menu top row. On Mac, ⌘X on files is new to Finder users: show a one-time tip ("Cut files are moved when you paste").
- feasibility: full
- priority: P0

**CMD-004 — Copy**
- windows: Puts the selection on the clipboard as files (CF_HDROP + shell IDList + Preferred DropEffect = COPY). A later paste copies. When the destination is the same folder, the copy is named `name - Copy.ext`, then `name - Copy (2).ext`, `name - Copy (3).ext`. Copying `name - Copy.ext` again gives `name - Copy - Copy.ext`. German: `name - Kopie.ext`.
- shortcut: Ctrl+C, Ctrl+Insert → **⌘C** (⌃Help on extended PC keyboards, where Help = Insert).
- mac: Same pasteboard writing as CMD-003 with operation `"copy"`. Any file URLs already on the pasteboard from Finder or other apps are treated as a copy.
- design: Edit › Copy, toolbar, context menu.
- feasibility: full
- priority: P0

**CMD-005 — Paste**
- windows: Pastes files from the clipboard into the current folder, or into the selected folder when the command runs from that folder's context menu. It copies or moves depending on DropEffect. It shows the progress dialog for long operations (the FILE area owns the progress and conflict dialogs: "Replace or Skip Files", "Replace the file in the destination", "Skip this file", "Compare info for both files", "Do this for all N conflicts", "The destination already has a file named …"). A cut-paste on the same volume is an instant rename; across volumes it is copy + delete. Paste of **non-file clipboard content** (text, image) works in Windows 11 only with third-party tools; plain Explorer disables Paste. It is disabled when the clipboard has no files or the location is read-only.
- shortcut: Ctrl+V, Shift+Insert → **⌘V** (⇧Help). **⌥⌘V = Move Item Here**, which forces a move even for Finder-originated copies (Finder convention).
- mac: Read `readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])`. Decide move or copy from the private marker plus a matching changeCount. Hand off to the FILE engine (`FileOperationQueue`), which uses `copyfile(3)` with `COPYFILE_ALL | COPYFILE_CLONE` (APFS clones) or `FileManager`. After a successful move-paste, clear the pasteboard (Windows behaviour). Bonus (P2, setting "Paste clipboard content as new file"): paste text as `Pasted text.txt` and an image as `Pasted image.png`.
- design: Edit › Paste (the title changes to "Paste 3 Items"), toolbar, context menu, and the top row of the folder-background context menu. Mac users know ⌥ swaps "Paste Item" to "Move Item Here" in the Edit menu: implement it as an alternate `NSMenuItem` (`isAlternate = true`, ⌥⌘V).
- feasibility: full
- priority: P0

**CMD-006 — Rename**
- windows: Starts inline rename of the focused item. **The name without the extension is selected** (the whole name for folders and for extension-less files). Enter commits, Esc cancels. **Tab commits and starts renaming the next item; Shift+Tab does the same for the previous item.** Invalid characters `\ / : * ? " < > |` produce a balloon tip: "A file name can't contain any of the following characters: \ / : * ? " < > |". Changing the extension shows "If you change a file name extension, the file might become unusable. Are you sure you want to change it?" [Yes] [No]. If the name exists: "There is already a file with the same name in this location." A folder name collision offers a merge ("The destination already has a folder named … Would you like to merge…"). **When several items are selected, F2/Rename renames all of them to `Base (1).ext`, `Base (2).ext`, …** in the current sort order, keeping each extension. An empty name reverts. With extensions hidden, only the base name is edited. Case-only renames are allowed.
- shortcut: F2 → **F2** (fn+F2). The File › Rename menu item shows F2. There is deliberately no ⌘ letter binding (⇧⌘R is Finder's AirDrop, ⌘R is Refresh). In the "Windows" preset **↩ opens** (see CMD-351); in the Finder-compatible preset ↩ renames.
- mac: A field editor over the name cell (`NSTextField` in `NSTableCellView`/collection item) using `control(_:textView:doCommandBy:)` for `insertTab:`/`insertBacktab:`/`cancelOperation:`. Selection range = `(name as NSString).deletingPathExtension` length. Validation: macOS forbids `/` (and `:` at the HFS layer, shown as `/` by Finder) and NUL. Windows-invalid characters are **allowed** on macOS but produce a **warning** when the destination is an SMB/exFAT/FAT volume (`URLResourceValues.volumeTypeName`/`volumeFormatDescription`). A leading "." warns as Finder does ("Names that begin with a dot "." are reserved for the system"). Perform the rename with `rename(2)`/`renamex_np(RENAME_EXCL)` so that case-only renames work on case-insensitive APFS (`FileManager.moveItem` fails on those). Multi-rename is one undo group. The extension-change warning honours the "Show file name extensions" setting.
- design: File › Rename (F2), toolbar icon, context menu. The multi-selection behaviour is identical to Windows. Also offer "Batch Rename…" (a PowerToys PowerRename-like sheet) as a P2 bonus under File. The extension warning is a Mac sheet (NSAlert, buttons "Use .md" / "Keep .txt", mirroring the Windows Yes/No).
- feasibility: full
- priority: P0

**CMD-007 — Share**
- windows: Opens the Windows share sheet for the selected **files** (disabled for folders and drives). It contains **Nearby sharing** (discovered devices, with "Turn on nearby sharing"), a **"Share using"** app list (Mail, Outlook, Teams, WhatsApp, Phone Link/"Send to my phone"…), **Copy** (24H2: copies the file to the clipboard), an image-compression option for pictures, and "Find more apps".
- shortcut: none → none by default (assignable).
- mac: `NSSharingServicePicker(items: urls).show(relativeTo:of:preferredEdge:)` from the toolbar button or the context menu item. AirDrop = `NSSharingService(named: .sendViaAirDrop)`. Folders **can** be shared on Mac (AirDrop supports folders), so enable Share for folders (a Mac bonus). A context-menu "Share ▸" submenu lists `NSSharingService.sharingServices(forItems:)` (deprecated, still functional) or uses `NSSharingServicePicker.standardShareMenuItem` (macOS 13+).
- design: The toolbar Share icon uses `square.and.arrow.up`, and File › Share ▸. Native share sheet, no custom UI.
- feasibility: full
- priority: P1

**CMD-008 — Delete (split: Recycle / Permanently delete)**
- windows: The command bar Delete icon moves the selection to the Recycle Bin. **No confirmation by default in Windows 10/11** ("Display delete confirmation dialog" in Recycle Bin Properties is off). With Shift held, or on volumes without a recycle bin (network shares, some removable media), or when the Recycle Bin is set to "Don't move files to the Recycle Bin", items are **permanently deleted** after a confirmation. Confirmation titles: "Delete File" / "Delete Folder" / "Delete Multiple Items". Texts: "Are you sure you want to permanently delete this file?" / "…this folder?" / "…these N items?". The dialog shows the icon, name, type, size and date modified, with buttons [Yes] [No]. Oversized items produce "This file is too big to recycle. Do you want to permanently delete it?". Undo (Ctrl+Z) restores recycled items.
- shortcut: Delete, Ctrl+D → **⌘⌫** (Mac standard) and **⌦** (forward delete, Windows "Delete" key). Permanent: Shift+Delete → **⌥⌘⌫** (Finder "Delete Immediately") and **⇧⌦**. Windows Ctrl+D is **not** mapped to ⌘D by default (⌘D = Duplicate, see CMD-374); the Windows preset can opt in.
- mac: `FileManager.trashItem(at:resultingItemURL:)`. Store the resulting URL and the original path (also written to our own index and to xattr `com.macexplorer.trash.origin`) for Undo and Restore. Permanent delete uses `FileManager.removeItem(at:)` (or `removefile(3)` with `REMOVEFILE_RECURSIVE` to get progress). There is no public "volume supports trash" resource key, so volumes without a trash are detected when `trashItem` fails (`NSFeatureUnsupportedError`). They fall back to a permanent delete after the confirmation "This item will be deleted immediately. You can't undo this action." The confirmation preference mirrors the Windows Recycle Bin properties (TRASH area).
- design: The toolbar trash icon (the Windows split menu is not needed, ⌥ switches it to "Delete Immediately…"). File › Move to Recycle Bin (⌘⌫); File › Delete Permanently… (⌥⌘⌫) as an ⌥ alternate. Localised term: "Recycle Bin" in the Windows persona, with a Setting "Call it Trash (Mac)".
- feasibility: full
- priority: P0

**CMD-009 — Sort ▾ menu**
- windows: Lists the sortable columns for the folder template. Generic items: **Name, Date modified, Type, Size**. Pictures: Name, Date, Tags, Size, Rating…. Music: Name, #, Title, Contributing artists, Album. Downloads: Name, Date modified, Type, Size (grouped by Date modified by default). A radio check marks the active one. 22H2–23H2 builds also had **"More options ▸"** (Date created, Authors, Categories, Tags, Title), which later builds removed. Then a separator, **Ascending** / **Descending** (radio), a separator and **Group by ▸** (same column list + **(None)**, and in some builds Ascending/Descending). Sorting by Name is *natural* (StrCmpLogicalW: `file2` < `file10`), with folders first in ascending order (at the end in descending order).
- shortcut: none in Windows → Mac bonus (Finder parity): **⌃⌥⌘1…⌃⌥⌘7** for sort columns (Name, Type, Date modified, Size, Date created, Tags, …), **⌃⌥⌘0** toggle ascending/descending (assignable).
- mac: `NSSortDescriptor` / our comparator using `localizedStandardCompare` for Windows-like natural order, `URLResourceValues` keys (`nameKey`, `contentModificationDateKey`, `creationDateKey`, `fileSizeKey`/`totalFileAllocatedSizeKey`, `localizedTypeDescriptionKey`, `tagNamesKey`, `addedToDirectoryDateKey`, `contentAccessDateKey`), Spotlight attributes via `MDItemCopyAttributes` for Authors/Title/Dimensions. Per-folder persistence belongs to the VIEW area.
- design: The toolbar "Sort ▾" (`NSMenuToolbarItem`), View › Sort By ▸, and the background context menu Sort by ▸. Use checkmarks as radios (`state = .on`).
- feasibility: full
- priority: P0

**CMD-010 — View ▾ menu**
- windows: **Extra large icons** (Ctrl+Shift+1), **Large icons** (Ctrl+Shift+2), **Medium icons** (Ctrl+Shift+3), **Small icons** (Ctrl+Shift+4), **List** (Ctrl+Shift+5), **Details** (Ctrl+Shift+6), **Tiles** (Ctrl+Shift+7), **Content** (Ctrl+Shift+8), separator, **Compact view** (toggle, removes extra spacing, default off on non-touch devices), separator, **Show ▸** with **Navigation pane**, **Details pane** (Alt+Shift+P), **Preview pane** (Alt+P) (Details and Preview are mutually exclusive), **Item check boxes**, **File name extensions**, **Hidden items**. The shortcut text is shown next to each view mode.
- shortcut: see CMD-315 for view modes (→ **⌃⇧1…⌃⇧8**), panes (→ ⌃⌘S, ⇧⌘P, ⌥⌘I), hidden items (→ **⇧⌘.**).
- mac: The view-mode enum maps to `NSCollectionView` layouts (icon sizes 256/96/48/16 pt for XL/L/M/S, as in Windows: 256, 96, 48, 16 px), `NSTableView`/`NSOutlineView` for Details, and a flow layout for List/Tiles/Content. Pane toggles use `NSSplitViewItem.isCollapsed` (animated). Check boxes: an overlay checkbox per item, synced with the selection. Extensions: an app-level preference. It is global, as in Windows, and overrides the per-file `NSFileExtensionHidden` flag for display. Do **not** write the system-wide `AppleShowAllExtensions` default. Hidden items include dotfiles, `isHidden` (UF_HIDDEN), and `.hidden` legacy lists.
- design: The toolbar "View ▾" and the View menu. Add Mac-only **Columns** (⌃⇧9) and **Gallery** modes at the end, marked as Mac extras.
- feasibility: full
- priority: P0

**CMD-011 — Filter ▾ (Home / Recommended)**
- windows: Available on **Home** (and on Recent/Favorites/Shared lists). It filters the file list by file kind (for example only Word documents, spreadsheets, presentations, PDFs), with a checkmark per active filter and "Clear filters". It is not shown in normal folders, which use column-header filters in Details view instead (see CMD-285).
- shortcut: none.
- mac: A predicate over the Home data source (UTType conformance: `UTType.pdf`, `.spreadsheet`, `.presentation`, `org.openxmlformats.wordprocessingml.document`, `.image`, `.movie`, `.audio`, `.text`).
- design: The toolbar item appears only when Home is shown (contextual).
- feasibility: full
- priority: P2

**CMD-012 — See more (…) menu**
- windows: Contents depend on the location. In a folder: **Undo** (Ctrl+Z; greyed out when there is nothing to undo; the label is sometimes "Undo" + action), **Pin to Quick access**, **Select all** (Ctrl+A), **Select none**, **Invert selection**, **Properties** (Alt+Enter), **Options** (Folder Options). This PC adds **Map network drive**, **Disconnect network drive**, **Add a network location**. Overflowed command bar buttons also land here. Some builds also show Compress to ZIP file / Copy path / Edit / Open in Terminal when space is short.
- shortcut: none for the menu itself.
- mac: `NSMenuToolbarItem` with `showsIndicator = false` and SF Symbol `ellipsis.circle`. Items are bound to the same command IDs as the menu bar.
- design: Keep it as "More ▾" in the toolbar for Windows familiarity. Mac users will also find each item in the menu bar (Edit › Select All/None/Invert; File › Properties/Get Info; App menu › Settings…).
- feasibility: full
- priority: P1

**CMD-013 — Undo (command)**
- windows: Undoes the last file operation **across all Explorer windows** (a shell-wide stack): New, Rename, Move, Copy (deletes the copies), Delete to Recycle Bin (restores), Create shortcut. Property edits made in the Properties dialog are not on this stack. Classic menu labels are dynamic: "Undo Rename  Ctrl+Z", "Undo Move", "Undo Copy", "Undo Delete", "Undo New". Redo (Ctrl+Y) has matching labels ("Redo Delete  Ctrl+Y"). Permanent deletes cannot be undone. Undo of a large delete asks nothing; undoing a copy may ask for confirmation to delete the copies.
- shortcut: Ctrl+Z → **⌘Z**; Ctrl+Y → **⇧⌘Z** (Mac standard) **and ⌘Y** (Windows; the Finder conflict is ⌘Y = legacy Quick Look, which we bind to Space instead).
- mac: One **app-global** `UndoManager` for file operations, shared by all windows (Windows semantics; Finder is also app-global). Each `FileOperation` registers its inverse with `registerUndo(withTarget:handler:)` and `setActionName("Rename")`, so the menu titles are "Undo Rename" and "Redo Rename". Text fields keep their own field-editor undo while editing.
- design: Edit › Undo <Action> / Redo <Action>, "More ▾" › Undo, background context menu "Undo <Action>".
- feasibility: full
- priority: P0

**CMD-014 — Pin to Quick access (command bar)**
- windows: Pins the selected folders, or the current folder when nothing is selected, to Quick access (the pinned section on Home and in the navigation pane). Toggles to "Unpin from Quick access". For files in 22H2+ the command is "Add to Favorites" (see CMD-219).
- shortcut: none → **⌃⌘T** (Finder "Add to Sidebar").
- mac: `QuickAccessStore`, an ordered list of paths persisted in Application Support plus a bookmark (`URL.bookmarkData(options: [])`) so that moved folders are still found. Changes are observed through `NSFilePresenter`/FSEvents.
- design: File › Pin to Quick access (the title toggles), context menu, and "More ▾".
- feasibility: full
- priority: P0

**CMD-015 — Select all / Select none / Invert selection**
- windows: Select all (Ctrl+A) selects every item in the view (in the rename field, all text). Select none clears the selection. Invert selection toggles every item. None of them have a toolbar icon; they live under "…" (Win11) and in the Home › Select group (Win10).
- shortcut: Ctrl+A → **⌘A**; Select none (no Windows key) → **⌥⌘A** (Finder "Deselect All"); Invert (no Windows key) → **⌥⇧⌘A** (new, mnemonic family; free).
- mac: `selectAll(_:)` (standard responder action), a custom `deselectAll(_:)`, and `invertSelection(_:)` over the `NSCollectionView.selectionIndexPaths`/`NSTableView.selectedRowIndexes`.
- design: Edit menu block: Select All, Select None, Invert Selection.
- feasibility: full
- priority: P0

**CMD-016 — Properties (command)**
- windows: Opens the Properties dialog of the selection, or of the current folder when nothing is selected. With a multiple selection it shows combined properties ("N Files, M Folders", total size). The PROP area owns the dialog.
- shortcut: Alt+Enter, Alt+double-click → **⌘I** (Mac standard), **⌥↩** (Windows-like), **⌥-double-click** (Windows; the Finder conflict is ⌥-double-click = open and close the window).
- mac: The PROP area's window (a non-modal `NSPanel`, one per item, as in Finder Get Info and Windows).
- design: File › Properties (⌘I), context menu (last item, as in Windows), and "More ▾".
- feasibility: full
- priority: P0

**CMD-017 — Options (Folder Options)**
- windows: Opens the "Folder Options" dialog (tabs General, View, Search). The SET area owns it.
- shortcut: none → **⌘,** (Mac standard Settings).
- mac: A SwiftUI `Settings` scene.
- design: App menu › Settings… and "More ▾" › Options.
- feasibility: full
- priority: P0

**CMD-018 — Details toggle button (23H2+)**
- windows: The rightmost command bar button "Details" toggles the **Details pane** (it shows the properties of the selected item and, in 24H2+, activity/sharing information). It is equivalent to Alt+Shift+P.
- shortcut: Alt+Shift+P → **⌥⌘I** (Finder "Show Inspector").
- mac: `NSSplitViewItem` inspector (`.inspector` behaviour, macOS 14+ `NSSplitViewItem(inspectorWithViewController:)`).
- design: The toolbar item at the trailing edge, with the SF Symbol `sidebar.right`.
- feasibility: full
- priority: P1

**CMD-019 — Command bar button states and tooltips**
- windows: Tooltips show the name plus the shortcut ("Copy (Ctrl+C)"). Disabled states: Cut/Copy/Rename/Delete/Share are disabled without a selection; Paste without files on the clipboard; New/Paste in read-only locations; Share for folders. Rename stays enabled for a multiple selection (it triggers numbered rename).
- shortcut: n/a
- mac: `NSToolbarItem.toolTip` built from the registry (Mac glyphs). Validation goes through one `CommandValidator` shared with menus.
- design: Mac-style tooltips; keep the Windows enablement rules, except Share, which is enabled for folders.
- feasibility: full
- priority: P1

### 2. Contextual command bar buttons (Windows 11)

These appear between **View ▾** and **…** only when the selection or location makes them meaningful. On the Mac they are contextual `NSToolbarItem`s inserted by the `ToolbarContextController` (CMD-001) and are always also available in the menu bar and the context menu.

**CMD-020 — Set as background (images)**
- windows: Shown when one or more images are selected (jpg, jpeg, png, bmp, gif, tif, heic with the extension, and so on). It sets the desktop wallpaper on **all monitors**. With several images selected it creates a **slideshow** from them.
- shortcut: none.
- mac: `NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])` for every `NSScreen.screens`. A slideshow from a selection has no public API: implement it as partial by setting the first image and offering "Open Wallpaper Settings" (`x-apple.systempreferences:com.apple.Wallpaper-Settings.extension`). Note that macOS applies the wallpaper per Space; the API sets it for the current Space only.
- design: Contextual toolbar button "Set as Background", Image ▸ submenu in the context menu, File › Set as Desktop Picture.
- feasibility: partial (multi-image slideshow and all Spaces not available through the API)
- priority: P2

**CMD-021 — Rotate left / Rotate right (images)**
- windows: Rotates the selected images 90° counterclockwise or clockwise. For JPEG, Windows rewrites the file; it is lossless when dimensions allow and otherwise re-encodes, and it may also normalise EXIF orientation. It works on multiple images. It is hidden or disabled for types the Windows imaging component cannot write (for example camera RAW). The Windows 10 ribbon has the same pair under Picture Tools.
- shortcut: none in Explorer (Windows Photo Viewer used Ctrl+, / Ctrl+.). Mac: none by default (assignable; ⌘[ / ⌘] are taken by Back/Forward).
- mac: ImageIO: `CGImageSourceCreateWithURL` → `CGImageDestinationCreateWithURL` (same UTType) → `CGImageDestinationCopyImageSource(dest, src, [kCGImageDestinationOrientation: newOrientation, kCGImageDestinationMergeMetadata: true], nil)`. This is **lossless** for JPEG/HEIC/TIFF because it only rewrites the orientation tag, the same approach as Finder's Rotate quick action. PNG/BMP/GIF have no orientation tag, so decode, rotate with `CGContext` and re-encode. Write to a temporary file, then `FileManager.replaceItemAt` for atomicity. Undoable (it stores the previous orientation).
- design: Contextual toolbar buttons (`rotate.left` / `rotate.right`), context menu Image ▸ Rotate Left/Right (in the Win11 "Manage file" flyout, see CMD-205).
- feasibility: full
- priority: P1

**CMD-022 — Extract all (compressed folders)**
- windows: Shown when a `.zip` is selected (24H2+: also `.7z`, `.rar`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tar.xz`, `.tar.zst`, `.gz`, `.bz2`, `.xz`, `.zst` via libarchive). It opens the wizard **"Extract Compressed (Zipped) Folders"**: heading "Select a Destination and Extract Files", "Files will be extracted to this folder:" [path, default `<parent>\<archive name without extension>`] [Browse…], checkbox **"Show extracted files when complete"** (checked), buttons [Extract] [Cancel]. Password-protected zips prompt "Password needed". The ARCH area owns the details.
- shortcut: none.
- mac: `Process` → `/usr/bin/ditto -x -k --sequesterRsrc --rsrc <zip> <dest>` for zip (Archive Utility semantics, keeps xattrs and `__MACOSX`), and `/usr/bin/bsdtar -xf <archive> -C <dest>` for tar/7z/rar (macOS bsdtar reads rar/7z). The supported filters must be checked at runtime (`bsdtar --version` lists liblzma/bz2lib/zlib; zstd may be missing, so bundle a fallback). Progress comes from parsing `bsdtar -v` output or the entry count.
- design: Contextual toolbar "Extract All", File › Extract All…, context menu "Extract All…". The wizard is a Mac sheet with the same fields.
- feasibility: full
- priority: P1

**CMD-023 — Empty Recycle Bin (Recycle Bin location)**
- windows: Shown when viewing the Recycle Bin (also in its context menu). Confirmation: "Are you sure you want to permanently delete these N items?" (title "Delete Multiple Items") or "…this file?" / "…this folder?" for one item [Yes] [No]. It is disabled when the bin is empty. It covers **all drives'** recycle bins.
- shortcut: none → **⇧⌘⌫** (Finder "Empty Trash…", with confirmation) and **⌥⇧⌘⌫** (without confirmation, Finder convention).
- mac: Enumerate `~/.Trash` and `/Volumes/*/.Trashes/<uid>`. This **requires Full Disk Access** on macOS 10.14+ for `~/.Trash`; without FDA, fall back to AppleScript `tell application "Finder" to empty trash` (Automation TCC prompt "MacExplorer wants to control Finder"). Delete with `removefile`. Show progress for large bins. Play the Finder "empty trash" sound only if a stable system sound is available (the Dock sound files live at private paths that change between releases), otherwise play no sound.
- design: App menu › Empty Recycle Bin… (Finder puts Empty Trash in the app menu), contextual toolbar button, and the Recycle Bin context menu. The Dock Trash menu belongs to the Dock and cannot be extended by third-party apps.
- feasibility: full (with FDA) / partial (without FDA, via Finder automation)
- priority: P0

**CMD-024 — Restore all items / Restore the selected items (Recycle Bin)**
- windows: In the Recycle Bin the command bar shows **"Restore all items"** (no selection) or **"Restore the selected items"** (with a selection). Items go back to their original paths. Missing original folders are recreated. Name conflicts trigger the standard conflict dialog. Undoable (Ctrl+Z moves them back to the bin).
- shortcut: none → **⌘⌫ inside the Recycle Bin = Restore** (Finder "Put Back" uses ⌘⌫ in Trash).
- mac: The original location comes from (1) our own trash index / xattr (items trashed by MacExplorer) and (2) for items trashed by Finder, the Trash folder's `.DS_Store` records `ptbL` (original folder path) and `ptbN` (original name). That format is undocumented, so parse it with a small DS_Store B-tree reader. If both are unknown, "Restore" is disabled for that item, with the tooltip "Original location unknown". Alternatively, AppleScript Finder "put back" is not scriptable, so it is not an option.
- design: Contextual toolbar button(s), the item context menu "Restore", File › Restore (Put Back).
- feasibility: partial (Finder-trashed items depend on parsing the undocumented .DS_Store)
- priority: P0

**CMD-025 — Recycle Bin properties (Recycle Bin location)**
- windows: Ribbon "Recycle Bin properties" (Win10) or the context menu Properties (Win11). Per drive: **Custom size (MB)** or **"Don't move files to the Recycle Bin. Remove files immediately when deleted."**, plus **"Display delete confirmation dialog"**.
- shortcut: none.
- mac: Maximum size: not supported by macOS Trash, so implement our own soft limit with a warning when exceeded (partial). "Remove immediately": an app preference, so our delete becomes a permanent delete. "Display delete confirmation": an app preference (default **off**, Windows 10/11 default). Also the Mac option "Remove items from the Trash after 30 days" (Finder's `FXRemoveOldTrashItems` is Finder-only; implement our own sweep, optional).
- design: A Settings › Recycle Bin pane, also reachable from the Recycle Bin context menu › Properties.
- feasibility: partial (size quota is not enforceable by the OS)
- priority: P1

**CMD-026 — Mount (disk images)**
- windows: For `.iso`, `.img`, `.vhd`, `.vhdx` the context menu (and the Win10 "Disk Image Tools" tab) offers **Mount**. The image appears as a new drive letter and the window navigates into it. It is also the default double-click action for ISO.
- shortcut: none.
- mac: `Process` → `/usr/bin/hdiutil attach -plist <image>` (without `-nobrowse`, so the volume also appears in Finder and other apps), then parse the plist for the mount point and navigate. Formats: `.dmg`, `.iso`, `.cdr`, `.img`, `.sparseimage`, `.sparsebundle` (hybrid `.toast` images mount only if they carry an ISO 9660 or HFS layout). **VHD/VHDX: not supported by macOS**, so disable with an explanation. For encrypted DMGs, MacExplorer does not collect the password itself (no `-stdinpass`). It opens the image with `NSWorkspace.open`, which hands it to DiskImageMounter, and the system shows its own password dialog.
- design: Contextual toolbar "Mount", context menu "Mount", File › Mount.
- feasibility: full (dmg/iso/img); not-applicable (vhd/vhdx)
- priority: P1

**CMD-027 — Eject (removable, optical, mounted images)**
- windows: Context menu "Eject" for removable drives, optical drives and mounted ISO/VHD. The Win10 ribbon has it under Drive Tools › Media and Disk Image Tools. On failure: "Problem Ejecting USB Mass Storage Device – This device is currently in use. Close any programs or windows that might be using the device, and then try again." Win11 also shows a toast "Safe to Remove Hardware".
- shortcut: none → **⌘E** (Finder "Eject"; the Windows Ctrl+E is Search, which lives on ⌘F/F3).
- mac: `NSWorkspace.shared.unmountAndEjectDevice(at:)` (throws on failure), or DiskArbitration `DADiskUnmount(disk, kDADiskUnmountOptionWhole, cb)` + `DADiskEject`. On a dissenter (`DADissenterGetStatus` = kDAReturnBusy), list the blocking processes via `Process("/usr/sbin/lsof", ["-Fpcn", "+f", "--", mountPoint])` and offer **"Force Eject"** (`kDADiskUnmountOptionForce`) as Finder does. A success notification uses `UNUserNotificationCenter`.
- design: File › Eject "Name" (⌘E), a sidebar eject button next to the volume (Finder-like), context menu, and a contextual toolbar button when a volume is selected in This Mac.
- feasibility: full
- priority: P0

**CMD-028 — Open in Terminal (folder / background)**
- windows: Windows 11 22H2+ modern context menu "Open in Terminal" (Windows Terminal at that folder, default profile). The classic menu with Shift held shows "Open PowerShell window here" / "Open command window here" (legacy) and "Open Linux shell here" (WSL). The Win10 File menu has "Open Windows PowerShell ▸ Open Windows PowerShell / Open Windows PowerShell as administrator".
- shortcut: none → none by default (assignable).
- mac: `NSWorkspace.shared.open([folderURL], withApplicationAt: terminalAppURL, configuration: .init())`. Terminal.app, iTerm2, Ghostty, Warp and WezTerm all accept a folder. The terminal is chosen in Settings (default Terminal, `com.apple.Terminal`). The "as administrator" variant is not-applicable (it could open Terminal running `sudo -s`, but that is only partial and not recommended).
- design: Folder and background context menu "Open in Terminal", and File › Open in Terminal. An ⌥ alternate "Open in Terminal (New Tab)" for iTerm/Terminal via AppleScript is optional.
- feasibility: full (admin variant: not-applicable)
- priority: P1

**CMD-029 — Search options ▾ / Close search (search results)**
- windows: After a search starts, the command bar gains **Search options ▾**. Scope: This PC (Win10: This PC / Current folder / All subfolders); **Date modified ▸** (Today, Yesterday, This week, Last week, This month, Last month, This year, Last year); **Kind ▸** (Calendar, Communication, Contact, Document, E-mail, Feed, Folder, Game, Instant Message, Journal, Link, Movie, Music, Note, Picture, Playlist, Program, Recorded TV, Saved search, Task, Video, Web history, Unknown); **Size ▸** (Empty (0 KB), Tiny (0 – 16 KB), Small (16 KB – 1 MB), Medium (1 – 128 MB), Large (128 MB – 1 GB), Huge (1 – 4 GB), Gigantic (> 4 GB)); **Other properties ▸** (Type, Name, Folder path, Tags, …); **Advanced options ▸** (Change indexed locations; "In non-indexed locations": File contents, System files, Zipped (compressed) folders); **Recent searches ▸** (Clear search history); **Save search**; **Open file location**. A **Close search** (X) button returns to the folder. The SRCH area owns the semantics.
- shortcut: none.
- mac: `NSMetadataQuery` predicates (`kMDItemContentModificationDate`, `kMDItemContentTypeTree`, `kMDItemFSSize`), a non-indexed fallback with `FileManager.enumerator` + content grep. Save search writes a `.savedSearch` (Finder smart-folder plist, which Finder can also open) or our own JSON.
- design: Contextual toolbar "Search Options ▾" and a Find › submenu in the Edit menu (see CMD-503). Finder-style scope buttons are optional.
- feasibility: full
- priority: P1

**CMD-030 — AI actions / Ask Copilot (contextual, 24H2/25H2)**
- windows: Context menu **"AI actions ▸"** (Copilot+ PCs and later all 24H2+ PCs, rolled out 2025). Images (.jpg/.jpeg/.png): **Visual search with Bing**, **Blur background with Photos**, **Erase objects with Photos**, **Remove background with Paint**. Documents in OneDrive/SharePoint (Word, PowerPoint, Excel, PDF, with an M365 + Copilot licence): **Summarize** and **Create an FAQ**. They are managed in Settings › Apps › Actions. There is also a separate **"Ask Copilot"** entry (late 2025), which sends the file to the Copilot app. The actions only launch other apps.
- shortcut: none.
- mac: macOS 26 **FoundationModels** (`SystemLanguageModel.default`, checking `.availability`) for Summarize and Create FAQ on text/PDF/RTF/DOCX. Text is extracted with PDFKit `PDFDocument.string`, `NSAttributedString(url:documentAttributes:)` for rtf/docx/html, and a context-size-aware chunked summary. Image actions: **Remove background** = Vision `VNGenerateForegroundInstanceMaskRequest` → `generateMaskedImage` → save `name (background removed).png`. **Blur background** = the same mask + `CIFilter.maskedVariableBlur`. **Visual Look Up** = VisionKit `ImageAnalyzer` + `ImageAnalysisOverlayView` in the preview window (no Bing). **Erase objects** is not-applicable (no public API). Show results in a sheet with "Copy" and "Save as…".
- design: Context menu "Intelligence ▸" (or "AI Actions ▸") shown only when `SystemLanguageModel.default.isAvailable` (for text actions), Settings › AI Actions toggles, and nothing in the toolbar (keep it uncluttered). The German label is "KI-Aktionen".
- feasibility: partial (Summarize/FAQ/Remove background/Blur: full on Apple Intelligence Macs; Erase objects: not-applicable; Bing: not-applicable, replaced by Visual Look Up)
- priority: P2

**CMD-031 — Network / This PC contextual commands in the command bar**
- windows: In **This PC**: "…" › Map network drive, Disconnect network drive, Add a network location (see CMD-150/151/152). In **Network**: Win11 shows "…" › Map network drive, Disconnect network drive (plus a "Network discovery is turned off" info bar with a "Turn on network discovery and file sharing" link when off). With a **drive** selected in This PC, the context menu (not the bar) holds Format…, Eject, BitLocker items, Properties.
- shortcut: none.
- mac: See CMD-150ff.
- design: Contextual toolbar items in This Mac: "Connect to Server…" (⌘K) and "Disconnect". The "More ▾" menu carries the rest.
- feasibility: partial (drive letters, network discovery toggle: not-applicable)
- priority: P1

**CMD-032 — Gallery contextual commands**
- windows: In **Gallery** (23H2+): **Collection ▾** (checkbox list of source folders + "Manage collection…"), **Add Phone Photos** (QR-code flow via Phone Link), Sort, and View (thumbnail sizes). The PANE/GAL area owns this.
- shortcut: none.
- mac: A collection of folders (default: the Pictures folder, matching the Windows Pictures library), with an `NSMetadataQuery` for images and videos. "Add Phone Photos" → Continuity Camera: AppKit adds the "Import from iPhone or iPad" menu (`NSMenuItem.importFromDeviceIdentifier`) when the responder implements `NSServicesMenuRequestor` and accepts image data. That is a full Mac analog.
- design: Contextual toolbar "Collection ▾", "Import from iPhone ▾" (native Continuity Camera menu).
- feasibility: full (via Continuity Camera instead of Phone Link)
- priority: P2

**CMD-033 — Drag Tray / share-on-drag (25H2)**
- windows: 2025 feature: while you drag a file, a "Drag Tray" slides down at the top of the screen with share targets (apps, Phone Link devices). Dropping shares the file.
- shortcut: none.
- mac: Not in the system. A Mac analog would be a drop-target panel (`NSPanel`, non-activating) shown when a drag leaves our window near the top edge, with AirDrop/Mail/Messages targets calling `NSSharingService.perform(withItems:)`.
- design: Optional (Settings › Sharing › "Show share targets while dragging"), off by default.
- feasibility: partial (custom implementation; there is no system hook for drags started in other apps)
- priority: P2

### 3. Windows 10 ribbon: File menu and ribbon chrome

The Windows 10 ribbon (Windows 8 through Windows 10 22H2; Windows 11 before 22H2 could still show it through registry hacks) has a blue **File** tab and three core tabs: **Home, Share, View**. Contextual tabs appear with a coloured header ("Manage" under "Drive Tools", "Picture Tools", and so on), and location tabs replace Home in special folders (Computer, Network, Search). Every command is listed below. On the Mac, ribbon commands are distributed into the menu bar (section 16). The ribbon **layout** itself is offered only as an optional P2 "Ribbon panel" (a SwiftUI command panel under the toolbar), because a ribbon is not HIG-conformant.

**CMD-040 — File menu › Open new window ▸ (Open new window / Open new window in new process)**
- windows: Opens a new Explorer window at the current folder. "In new process" starts a separate explorer.exe instance, which isolates crashes.
- shortcut: Ctrl+N → **⌘N**.
- mac: `WindowManager.newWindow(at: currentURL)`. A new process is not-applicable (a single app instance; `NSWorkspace.openApplication(… createsNewApplicationInstance: true)` is possible but makes no sense for a file manager).
- design: File › New Window (⌘N). The "new process" variant is dropped.
- feasibility: full (new process: not-applicable)
- priority: P0

**CMD-041 — File menu › Open Windows PowerShell ▸ (Open Windows PowerShell / Open Windows PowerShell as administrator)** (Win10 before 1703: "Open command prompt ▸ Open command prompt / Open command prompt as administrator")
- windows: Opens a shell in the current folder, optionally elevated (UAC prompt).
- shortcut: Alt, F, R (KeyTips) → none.
- mac: See CMD-028. Elevated: not-applicable (partial: Terminal with `sudo -s`, which prompts for the password in Terminal).
- design: File › Open in Terminal.
- feasibility: full (elevated: not-applicable)
- priority: P1

**CMD-042 — File menu › Change folder and search options (Options)**
- windows: Opens Folder Options.
- shortcut: → **⌘,**
- mac: See CMD-017.
- design: App menu › Settings…
- feasibility: full
- priority: P0

**CMD-043 — File menu › Help ▸ (Help / About Windows) and the ribbon "?" button**
- windows: "Help" opens the web search "get help with file explorer in windows" (Win10) and F1 does the same. "About Windows" runs winver.
- shortcut: F1 → **⌘?** (Mac Help menu search), plus F1 as an alternate.
- mac: Apple Help Book (`CFBundleHelpBookFolder`/`CFBundleHelpBookName`, `NSHelpManager.shared.openHelpAnchor(_:inBook:)`), or the bundled HTML documentation opened in an in-app help window. "About Windows" → App menu › About MacExplorer; "About This Mac" → `NSWorkspace.open(URL(string: "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension")!)`.
- design: The Help menu (see CMD-508).
- feasibility: full
- priority: P1

**CMD-044 — File menu › Delete history ▸ (Recent location list / Address bar history)** (Windows 8.x and early Windows 10; later Windows 10 moved this to Folder Options › Privacy › "Clear File Explorer history" [Clear])
- windows: Clears the recent-folders list, the address bar dropdown history, and (Win10 Clear) the Quick access frequent folders and recent files. The address bar context menu also has "Delete history".
- shortcut: none.
- mac: Clears our `HistoryStore` (address bar MRU, recent folders, recent files, search history) with `UserDefaults`/JSON. Also clear `NSDocumentController.shared.clearRecentDocuments` for our own recent items.
- design: Settings › Privacy › "Clear History…" [Clear] and Go › Recent Folders ▸ Clear Menu (Mac convention).
- feasibility: full
- priority: P1

**CMD-045 — File menu › Close**
- windows: Closes the window (Alt+F4); in Win11 Ctrl+W closes the tab and the last tab closes the window.
- shortcut: Alt+F4 → **⇧⌘W** (close window with all tabs) and **⌥⌘W** (close all windows, Finder convention); Ctrl+W → **⌘W** (close tab, then window).
- mac: `NSWindow.performClose(_:)`. With multiple tabs, ask "Close N tabs?" only if the setting "Warn when closing multiple tabs" is on (Windows does not warn; default off).
- design: File › Close Tab ⌘W, Close Window ⇧⌘W, ⌥ alternate "Close All" ⌥⌘W.
- feasibility: full
- priority: P0

**CMD-046 — File menu › Frequent places (right column)**
- windows: The right half of the File menu lists **Frequent places** (the most-used folders). Each has a pushpin to pin or unpin, and right-click gives "Open", "Pin to this list", "Remove from this list". Clicking navigates.
- shortcut: none.
- mac: Go › Frequent Folders ▸ (a menu of the top N from `FrequencyStore`, built with the same algorithm as Quick access "Frequent folders"). Each item has an ⌥ alternate "Remove from List".
- design: The Go menu submenu and the Dock menu (CMD-431).
- feasibility: full
- priority: P1

**CMD-047 — Ribbon minimise/expand, "Show the ribbon", Ctrl+F1**
- windows: A chevron at the top right minimises the ribbon to tabs only (a click shows it temporarily). Ctrl+F1 toggles. Double-clicking a tab toggles too.
- shortcut: Ctrl+F1 → no default (the Ribbon panel is optional; the command is View › Show/Hide Ribbon Panel, assignable).
- mac: SwiftUI panel collapse.
- design: Only relevant if the optional Ribbon panel is enabled.
- feasibility: partial (the ribbon is an optional UI adaptation)
- priority: P2

**CMD-048 — Quick Access Toolbar (QAT) and "Customize Quick Access Toolbar" ▾**
- windows: Tiny toolbar in the title bar. The dropdown has checkable items **Undo, Redo, Delete, Properties, New folder, Rename**, then **Show below the Ribbon**, **Minimize the Ribbon**. The defaults shown are Properties and New folder. Right-clicking any ribbon command gives "Add to Quick Access Toolbar", "Remove from Quick Access Toolbar", "Show Quick Access Toolbar below the Ribbon", "Minimize the Ribbon".
- shortcut: none.
- mac: `NSToolbar.allowsUserCustomization = true`, `autosavesConfiguration = true`, `runCustomizationPalette(_:)`. Every command in the registry is a toolbar item identifier, so "Add to Toolbar" can be offered from a right-click on toolbar items (the native "Customize Toolbar…" context menu).
- design: View › Customize Toolbar… and the toolbar's context menu (Icon and Text / Icon Only / Text Only, Customize Toolbar…). This fully covers the QAT.
- feasibility: full
- priority: P1

**CMD-049 — KeyTips (Alt navigation of the ribbon)**
- windows: Pressing Alt shows letter badges: File = F, Home = H, Share = S, View = V, and contextual tabs get two-letter tips starting with J (the exact letters vary by tab). Commands follow as sequences (Alt, H, N = New item; Alt, V, D = Details view…). Windows 11 22H2+ also shows **access keys** (underlined letters) in the modern context menu and in the command bar when Alt is pressed.
- shortcut: Alt → n/a on Mac.
- mac: Not applicable; Mac equivalents are the Help menu search field (type any command name) and Full Keyboard Access (Tab/Space through toolbar items) with `⌃F2` for the menu bar (system). NSMenu type-select works in open menus (typing the first letters of an item selects it).
- design: None. Document the Mac way in help ("Use Help ▸ Search to run any command").
- feasibility: not-applicable (replaced by Help menu search and type-select in menus)
- priority: P2

### 4. Windows 10 ribbon: Home tab

Groups from left to right: **Clipboard, Organize, New, Open, Select**.

**CMD-060 — Home › Clipboard › Pin to Quick access**
- windows: A big button that pins the selected folder, or the current folder when nothing is selected, to Quick access.
- shortcut: → **⌃⌘T**.
- mac/design: See CMD-014.
- feasibility: full
- priority: P0

**CMD-061 — Home › Clipboard › Copy**
- windows: Big button, same as Ctrl+C.
- shortcut: → **⌘C**. mac/design: CMD-004. feasibility: full. priority: P0

**CMD-062 — Home › Clipboard › Paste**
- windows: Big button, same as Ctrl+V.
- shortcut: → **⌘V**. mac/design: CMD-005. feasibility: full. priority: P0

**CMD-063 — Home › Clipboard › Cut**
- windows: Small button, same as Ctrl+X.
- shortcut: → **⌘X**. mac/design: CMD-003. feasibility: full. priority: P0

**CMD-064 — Home › Clipboard › Copy path**
- windows: Copies the full path(s) of the selected items as text, **each in double quotes**, multiple items separated by CRLF, for example `"C:\Users\me\file.txt"`. It is the same as the Win11 "Copy as path" (see CMD-212).
- shortcut: (Win11: Ctrl+Shift+C) → **⌥⌘C**.
- mac/design: See CMD-212.
- feasibility: full
- priority: P0

**CMD-065 — Home › Clipboard › Paste shortcut**
- windows: Creates shortcuts (`.lnk`) to the clipboard items in the current folder instead of copying them. It is enabled only when the clipboard holds files. Names follow `name - Shortcut`.
- shortcut: none → **⌃⌘V** (free; mnemonic "paste special").
- mac: Aliases with `URL.writeBookmarkData` from the pasteboard file URLs (or symlinks, per the setting "Shortcuts are: Aliases / Symbolic links").
- design: Edit › Paste Shortcut, and the background context menu "Paste shortcut" (classic block).
- feasibility: full
- priority: P1

**CMD-066 — Home › Organize › Move to ▾**
- windows: The dropdown lists recent or common destinations (Desktop, Documents, Downloads, Music, Pictures, Videos, recently used folders), then **Choose location…**, which opens the **"Move Items"** dialog ("Select the place where you want to move 'x'. Then click the Move button." with a folder tree, **[Make New Folder]**, **[Move]**, **[Cancel]**).
- shortcut: none (Alt, H, M) → none by default (assignable).
- mac: `NSOpenPanel` (`canChooseDirectories = true`, `canChooseFiles = false`, `canCreateDirectories = true`, `prompt = "Move"`, `message = "Select the place where you want to move …"`), then a FILE engine move. The recent destinations list lives in `DestinationMRU`.
- design: Edit › Move To ▸ (Recent destinations…, Choose Folder…). The context menu offers the same under "Move to ▸" (Mac bonus, since the classic Windows context menu lacks it without registry tweaks).
- feasibility: full
- priority: P1

**CMD-067 — Home › Organize › Copy to ▾**
- windows: The same as Move to, but the dialog is "Copy Items" with [Copy].
- shortcut: none → none (assignable).
- mac/design: See CMD-066 with `prompt = "Copy"`.
- feasibility: full
- priority: P1

**CMD-068 — Home › Organize › Delete ▾ (Recycle / Permanently delete / Show recycle confirmation)**
- windows: Split button. The main action recycles. The dropdown has **Recycle**, **Permanently delete** (with confirmation), and **Show recycle confirmation** (a checkable toggle for the recycle confirmation dialog).
- shortcut: Delete/Ctrl+D; Shift+Delete → **⌘⌫ / ⌦**; **⌥⌘⌫ / ⇧⌦**.
- mac/design: See CMD-008. "Show recycle confirmation" is a checkable item in File › Delete Options ▸, mirrored in Settings.
- feasibility: full
- priority: P0

**CMD-069 — Home › Organize › Rename**
- windows: The same as F2 (including multi-rename).
- shortcut: → **F2**. mac/design: CMD-006. feasibility: full. priority: P0

**CMD-070 — Home › New › New folder**
- windows: The same as Ctrl+Shift+N (`New folder (n)`, then rename mode).
- shortcut: → **⇧⌘N**. mac/design: CMD-002. feasibility: full. priority: P0

**CMD-071 — Home › New › New item ▾**
- windows: The same list as the New ▸ context submenu (Folder, Shortcut, then ShellNew types).
- shortcut: none. mac/design: CMD-002. feasibility: full. priority: P1

**CMD-072 — Home › New › Easy access ▾**
- windows: Items: **Pin to Quick access** (Win8: "Add current folder to Favorites"), **Map as drive** (network folders), **Always available offline** (Offline Files), **Sync** (sync offline files), **Work offline**, **Include in library ▸** (Camera Roll, Documents, Music, Pictures, Saved Pictures, Videos, "Create new library").
- shortcut: none.
- mac: Pin → CMD-014. Map as drive → mount the current SMB URL persistently (see CMD-150). Always available offline / Sync / Work offline → **not-applicable** (macOS has no Offline Files; closest analog: iCloud Drive/File Provider **"Keep Downloaded"**, using `FileManager.startDownloadingUbiquitousItem(at:)` and File Provider pinning, see CMD-236). Include in library → CMD-214.
- design: Distributed as File › Pin to Quick access, Tools › Map Network Drive…, File › Include in Library ▸.
- feasibility: partial (offline files: not-applicable)
- priority: P2

**CMD-073 — Home › Open › Properties ▾ (Properties / Remove properties)**
- windows: The main button opens Properties. **Remove properties** opens the dialog **"Remove Properties"**: ( ) "Create a copy with all possible properties removed", ( ) "Remove the following properties from this file:" [checkbox list: Title, Subject, Rating, Tags, Comments, Authors, Date taken, GPS…] [Select All] [OK] [Cancel]. The dialog link is "Remove Properties and Personal Information".
- shortcut: Alt+Enter → **⌘I**.
- mac: Images: ImageIO `CGImageDestinationCopyImageSource` with a metadata dictionary that removes `kCGImagePropertyGPSDictionary`, `kCGImagePropertyIPTCDictionary`, EXIF maker notes, and `kCGImageDestinationMetadata` = an empty `CGImageMetadata` (lossless). PDF: `PDFDocument.documentAttributes = [:]` + `write(to:)`. Audio: AVFoundation metadata removal via `AVAssetExportSession` passthrough with `metadata = []` (partial). Office (OOXML): rewrite `docProps/core.xml` inside the zip (partial). Also remove macOS xattrs `com.apple.metadata:kMDItemWhereFroms` and `com.apple.quarantine` (`removexattr(2)`), shown as an extra Mac checkbox "Download source (Where from)".
- design: A File › Remove Properties… sheet with the same two radio options and a checklist.
- feasibility: partial (depends on the file type)
- priority: P2

**CMD-074 — Home › Open › Open ▾ (Open / Open with list / Choose another app)**
- windows: The main button opens the selection with its default app. The dropdown lists the "Open with" apps and "Choose another app".
- shortcut: Enter → **↩ / ⌘↓ / ⌘O**.
- mac/design: See CMD-200/201/202.
- feasibility: full
- priority: P0

**CMD-075 — Home › Open › Edit**
- windows: Invokes the file type's registered **edit** verb (for example .txt → Notepad, .bat → Notepad, images → Paint, .html → Notepad). It is disabled when there is no edit verb.
- shortcut: none.
- mac: A per-UTType "Editor" preference (defaults: text → TextEdit, images → Preview, html → TextEdit, others → the default app), opened with `NSWorkspace.shared.open([url], withApplicationAt: editorURL, configuration:)`.
- design: File › Edit (visible only when an editor is configured or known), and the context menu "Edit".
- feasibility: full
- priority: P2

**CMD-076 — Home › Open › History (File History)**
- windows: Opens File History's restore browser for the current folder (back/forward through backup versions, the green Restore button). It is disabled if File History is not configured.
- shortcut: none.
- mac: Time Machine. Launching `/System/Applications/Time Machine.app` enters the Time Machine interface **for Finder**, not for our app, which is partial. The alternative is our own "Previous Versions" browser (CMD-215), which lists snapshots via `tmutil listbackups -m` (needs Full Disk Access) and local APFS snapshots via `tmutil listlocalsnapshots /`.
- design: File › Browse Time Machine Backups… (launches TM with the folder revealed in Finder first), and File › Previous Versions… (our own list).
- feasibility: partial
- priority: P2

**CMD-077 — Home › Select › Select all / Select none / Invert selection**
- windows: Three small buttons. See CMD-015.
- shortcut: → **⌘A / ⌥⌘A / ⌥⇧⌘A**.
- feasibility: full
- priority: P0

### 5. Windows 10 ribbon: Share tab

Groups: **Send** (Share, Email, Zip, Burn to disc, Print, Fax) and **Share with** (a gallery of people or groups, "Remove access", "Specific people…", "Advanced security"). Before 1803 the gallery also held "Homegroup (view)", "Homegroup (view and edit)" and "Stop sharing".

**CMD-100 — Share › Send › Share**
- windows: Opens the modern Share UI (Windows 10 1703+) for the selected files.
- shortcut: none. mac/design: CMD-007. feasibility: full. priority: P1

**CMD-101 — Share › Send › Email**
- windows: Creates a new mail in the default MAPI client with the files attached. For pictures it offers the "Attach Files" resize dialog: "Picture size: Smaller / Small / Medium / Large / Original size", "Total estimated size", [Attach] [Cancel].
- shortcut: none.
- mac: `NSSharingService(named: .composeEmail)!.perform(withItems: urls)` (the default mail client). Optional image resize before attaching: ImageIO `kCGImageSourceCreateThumbnailFromImageAlways` + `kCGImageSourceThumbnailMaxPixelSize` 640/800/1024/1280, written to a temporary folder.
- design: File › Share ▸ Email…, Send to ▸ Mail recipient.
- feasibility: full
- priority: P2

**CMD-102 — Share › Send › Zip**
- windows: The same as Send to › Compressed (zipped) folder. Naming: one item gives `name.zip`; multiple items give an archive named after the focused/right-clicked item; an existing name gets `name (2).zip`. Afterwards the new archive enters **rename mode**.
- shortcut: none.
- mac: `Process("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", src, dst])` for a single item (Archive Utility-compatible). For multiple items, stage the items in a temporary folder via hardlinks/clones, or build the archive with `bsdtar -a -cf name.zip -C parent item1 item2 …`, which is simpler (xattrs are kept as AppleDouble with `--mac-metadata`). Option "Exclude .DS_Store / __MACOSX" (default **on** for Windows-compatible zips).
- design: File › Compress to ▸ ZIP File (and 7z/TAR), and context menu "Compress to ▸". See CMD-208.
- feasibility: full
- priority: P0

**CMD-103 — Share › Send › Burn to disc**
- windows: Opens the "Burn a Disc" wizard (title, "Like a USB flash drive" (Live File System) / "With a CD/DVD player" (Mastered)). Files are staged in the "Files Ready to Be Written to the Disc" area and burned with "Finish burning".
- shortcut: none.
- mac: DiscRecording framework (`DRBurn`, `DRFolder`, `DRTrack`), still present in macOS but legacy, or `hdiutil makehybrid` + `hdiutil burn`. It requires an optical drive (rare).
- design: File › Burn to Disc… (hidden if no burner is present, detected via `DRDevice.devices()`).
- feasibility: partial (hardware-dependent, legacy API)
- priority: P2

**CMD-104 — Share › Send › Print**
- windows: Invokes the **print** verb for each selected file (the default app prints without UI, or Photo Printing Wizard for images: "Print Pictures" with printer, paper size, quality, layouts, copies). It is disabled for types without a print verb and hidden when more than 15 items are selected.
- shortcut: none in Explorer → **⌘P**.
- mac: In-app printing for common types: PDF (`PDFDocument.printOperation(for:scalingMode:autoRotate:)`), images (`NSPrintOperation(view: NSImageView)`, with a Mac print panel offering "Scale to fit"), plain/RTF text (`NSTextView` + `printOperation`), and HTML (`WKWebView.printOperation(with:)`). Other types: send the `aevt/pdoc` Apple Event to the default app (`NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEPrintDocuments…)` with a file list). That needs the Automation TCC permission (`NSAppleEventsUsageDescription`) and the "com.apple.security.automation.apple-events" entitlement (only relevant with the hardened runtime, which a notarized app has).
- design: File › Print… (⌘P), and the context menu "Print" (the 2026 Win11 menu brings Print back to the modern menu).
- feasibility: partial (full for PDF/image/text/HTML; others depend on the target app supporting pdoc)
- priority: P2

**CMD-105 — Share › Send › Fax**
- windows: Opens Windows Fax and Scan with the file as a fax.
- shortcut: none.
- mac: Not applicable (macOS removed fax support). Hide it.
- design: Omit it and list it in the docs as Windows-only.
- feasibility: not-applicable
- priority: P2

**CMD-106 — Share › Share with › Remove access / Specific people… / (Homegroup view / view and edit / Stop sharing)**
- windows: "Specific people…" opens the **Network access** wizard ("Choose people to share with", a user dropdown + [Add], Permission Level: Read / Read/Write / Remove, [Share], then "Your folder is shared." with the path `\\PC\Folder` and an "e-mail these links" link). "Remove access" stops the sharing ("Stop sharing" / "Change sharing permissions" dialog). The Homegroup items were removed in 1803.
- shortcut: none.
- mac: **File Sharing (SMB)**: `/usr/sbin/sharing -a <path> -S <shareName> -s 001 -g 000` (add share) and `sharing -r <name>` (remove). These **require administrator rights**, so run them via `AuthorizationExecuteWithPrivileges` (deprecated), or better via a privileged helper registered with `SMAppService.daemon(plistName:)` and XPC, or via `NSAppleScript("do shell script … with administrator privileges")` (a system password prompt; the app never sees the password). Permissions for specific people are POSIX mode + ACL entries (`acl_create_entry`, `acl_set_permset`, `acl_set_file`) with users from `ODNode`/`ODQuery` (OpenDirectory; list local users `/Local/Default` `kODRecordTypeUsers`). Show the share URL `smb://<LocalHostName>.local/<share>` (from `SCDynamicStoreCopyLocalHostName`). File Sharing must be on (System Settings › General › Sharing), which the app can only detect (`launchctl print system/com.apple.smbd`) and open (`x-apple.systempreferences:com.apple.Sharing-Settings.extension`).
- design: The context menu "Give access to ▸" (Remove access, Specific people…). The sheet mirrors the Windows wizard with Mac controls.
- feasibility: partial (requires admin and File Sharing enabled; Homegroup: not-applicable)
- priority: P2

**CMD-107 — Share › Share with › Advanced security**
- windows: Opens Properties › Security › **Advanced** ("Advanced Security Settings for X": Owner [Change], Permissions entries (Type, Principal, Access, Inherited from, Applies to), [Add] [Remove] [View/Edit], "Disable inheritance", "Replace all child object permission entries…", tabs Permissions / Auditing / Effective Access).
- shortcut: none.
- mac: An ACL editor on `acl_get_file(path, ACL_TYPE_EXTENDED)`: entries with tag (allow/deny), qualifier (user/group UUID via `mbr_uuid_to_id`), permission set (read, write, execute, delete, append, delete_child, readattr, writeattr, readextattr, writeextattr, readsecurity, writesecurity, chown), and flags (file_inherit, directory_inherit, limit_inherit, only_inherit). Owner change needs root (helper). Also POSIX `chmod`/`chown`. "Replace all child…" = a recursive apply. Effective access: compute with `access(2)`-like logic or `acl` evaluation for a chosen user (partial). Auditing is not-applicable.
- design: Properties › Security tab › Advanced… sheet (PROP area).
- feasibility: partial (Auditing: not-applicable; owner change needs admin)
- priority: P2

### 6. Windows 10 ribbon: View tab

Groups: **Panes, Layout, Current view, Show/hide, Options**.

**CMD-120 — View › Panes › Navigation pane ▾ (Navigation pane / Expand to open folder / Show all folders / Show libraries)**
- windows: Toggles the navigation pane and three checkable options. "Expand to open folder": the tree follows the current folder. "Show all folders": shows the Desktop namespace tree (Desktop › user, This PC, Libraries, Network, Control Panel, Recycle Bin). "Show libraries": adds Libraries to the pane. Windows 11 has no ribbon; there the same three options live in Folder Options › View › Navigation pane and in the navigation pane background menu.
- shortcut: none (Alt, V, N, … KeyTips) → Navigation pane toggle **⌃⌘S** (Finder "Hide/Show Sidebar"). Expand to open folder: **⇧⌘E** runs it once (see CMD-316).
- mac: `NSSplitViewItem(sidebarWithViewController:)` collapse; options are stored in preferences, and the NAV area owns the tree.
- design: View › Navigation Pane ▸ (Show Navigation Pane ⌃⌘S, Expand to Open Folder, Show All Folders, Show Libraries), and the navigation pane background context menu (CMD-281).
- feasibility: full
- priority: P0

**CMD-121 — View › Panes › Preview pane**
- windows: Toggles the preview pane (exclusive with the details pane).
- shortcut: Alt+P → **⇧⌘P** (Finder "Show Preview").
- mac: `NSSplitViewItem` + `QLPreviewView` (PANE area).
- design: View › Preview Pane (⇧⌘P), and a toolbar toggle.
- feasibility: full
- priority: P0

**CMD-122 — View › Panes › Details pane**
- windows: Toggles the details pane (exclusive with the preview pane).
- shortcut: Alt+Shift+P → **⌥⌘I**.
- mac/design: See CMD-018.
- feasibility: full
- priority: P0

**CMD-123 — View › Layout gallery (8 view modes)**
- windows: Extra large icons, Large icons, Medium icons, Small icons, List, Details, Tiles, Content. Hovering gives a live preview. The ribbon gallery shows 3×3 with a scroll arrow.
- shortcut: Ctrl+Shift+1…8 → **⌃⇧1…⌃⇧8** (see CMD-315).
- mac/design: See CMD-010.
- feasibility: full
- priority: P0

**CMD-124 — View › Current view › Sort by ▾**
- windows: The list of columns in the current view (radio) plus **Ascending / Descending** and **Choose columns…** (opens "Choose Details").
- shortcut: none → ⌃⌥⌘1…7 (Finder-parity bonus).
- mac/design: See CMD-009, CMD-286.
- feasibility: full
- priority: P0

**CMD-125 — View › Current view › Group by ▾**
- windows: The column list + **(None)** + **Ascending / Descending** + **Choose columns…**. Grouping by date gives buckets such as "Today", "Yesterday", "Earlier this week", "Last week", "Earlier this month", "Last month", "Earlier this year", "A long time ago". Grouping by Size: "Empty (0 KB)", "Tiny (0 – 16 KB)", "Small (16 KB – 1 MB)", "Medium (1 – 128 MB)", "Large (128 MB – 1 GB)", "Huge (1 – 4 GB)", "Gigantic (> 4 GB)"; folders appear as "Unspecified". Grouping by Name uses letter-range buckets ("0 – 9", "A – H", "I – P", "Q – Z", plus a bucket for other characters). Type grouping uses the localized type name.
- shortcut: none → **⌃⌘0** = Use groups on/off, **⌃⌘1…7** = group by column (Finder parity).
- mac: The VIEW area's grouping engine (`NSCollectionView` supplementary headers / `NSTableView` group rows with `isGroupRow`).
- design: View › Group By ▸, and the background context menu Group by ▸.
- feasibility: full
- priority: P0

**CMD-126 — View › Current view › Add columns ▾**
- windows: A checkable list of the available columns for the folder type, plus **Choose columns…**. It is available only in Details view.
- shortcut: none.
- mac: Toggles `NSTableColumn.isHidden`. The list is the same as the column header menu (CMD-285).
- design: View › Columns ▸ (checkable list + Choose Details…).
- feasibility: full
- priority: P1

**CMD-127 — View › Current view › Size all columns to fit**
- windows: Auto-sizes every column to its content (Details view).
- shortcut: Ctrl+Plus (numpad +) → **⌃+ (⌃=)** (literal Control, since ⌘+ is zoom).
- mac: For each `NSTableColumn`, compute the maximum `fittingSize` of the visible and non-visible rows (measured on a sample of up to 5,000 rows for speed), then `column.width = …`. Also double-click on a header divider = fit (native `NSTableView` behaviour for one column).
- design: View › Size All Columns to Fit (⌃=), and the column header context menu.
- feasibility: full
- priority: P1

**CMD-128 — View › Show/hide › Item check boxes**
- windows: Toggles checkboxes on items (hover and selection). Selecting with a checkbox click behaves like Ctrl-click. A "select all" checkbox appears in the Name column header in Details view.
- shortcut: none.
- mac: A checkbox overlay in the collection item / table cell, plus a header checkbox (custom `NSTableHeaderCell`).
- design: View › Show ▸ Item Check Boxes.
- feasibility: full
- priority: P1

**CMD-129 — View › Show/hide › File name extensions**
- windows: A global toggle (HideFileExt). Default off, meaning extensions are hidden for known types.
- shortcut: none → none by default (assignable; Finder has none).
- mac: See CMD-010. A Windows "known type" (an extension with a registered handler) maps to: `UTType(filenameExtension:)` returns a non-dynamic type **and** `NSWorkspace.shared.urlForApplication(toOpen:)` finds an app. Extensions of unknown types stay visible, as in Windows.
- design: View › Show ▸ File Name Extensions. The default follows Windows (**hidden for known types**). Settings can change it, and the onboarding screen offers the choice.
- feasibility: full
- priority: P0

**CMD-130 — View › Show/hide › Hidden items**
- windows: Toggles display of items with the Hidden attribute. They are drawn semi-transparent. "Hide protected operating system files (Recommended)" is a separate Folder Options setting.
- shortcut: none → **⇧⌘.** (Finder).
- mac: Show dotfiles and `URLResourceValues.isHidden` items at 50% opacity. "Protected OS files" equivalent: SIP-protected/system paths (`/System`, `/bin`, `/usr`, `/private` etc., using `URLResourceValues.volumeIsRootFileSystem` + `fileSecurity`/`isSystemImmutable`, plus the `SF_RESTRICTED` flag via `stat`/`st_flags`), which stay hidden unless "Show protected operating system files" is on (SET area).
- design: View › Show ▸ Hidden Items (⇧⌘.).
- feasibility: full
- priority: P0

**CMD-131 — View › Show/hide › Hide selected items**
- windows: Sets the Hidden attribute on the selected items. If all selected items are already hidden, the button acts as "unhide" (the pressed state is shown). When hidden items are not shown, they disappear from the view.
- shortcut: none.
- mac: `var rv = URLResourceValues(); rv.isHidden = true; try url.setResourceValues(rv)` (sets UF_HIDDEN via chflags). A dotfile cannot be "unhidden" this way (the name rules it), so show "Name begins with a dot" in a tooltip. Undoable.
- design: View › Hide Selected Items (the title toggles to "Unhide Selected Items").
- feasibility: full
- priority: P1

**CMD-132 — View › Options ▾ (Change folder and search options)**
- windows: Opens Folder Options.
- shortcut: → **⌘,**. mac/design: CMD-017. feasibility: full. priority: P0

**CMD-133 — Compact view / Show ▸ (Windows 11 View ▾ extras)**
- windows: "Compact view" reduces padding (Windows 11). The "Show ▸" submenu duplicates the Show/hide group plus the panes.
- shortcut: none.
- mac: A row-height/spacing preset for all views (`NSTableView.rowHeight` 22 pt compact vs 28 pt normal; `NSCollectionViewFlowLayout.minimumInteritemSpacing`).
- design: View › Compact View (checkable). Note that macOS "Sidebar icon size" is a separate system setting.
- feasibility: full
- priority: P1

### 7. Windows 10 ribbon: contextual and location tabs

Contextual tabs have a coloured "super-header" (for example "Picture Tools" above a tab named **Manage**; "Search Tools" above **Search**). On the Mac they become **contextual toolbar items** (CMD-001) and dedicated menu-bar submenus, which are enabled only when they apply. Nothing is lost, because every button maps to a menu command.

**CMD-140 — Search Tools › Search › Location group (This PC / Current folder / All subfolders / Search again in ▾)**
- windows: Scope buttons: **This PC** (search everywhere indexed), **Current folder** (this folder only, not recursive), **All subfolders** (recursive, the default). **Search again in ▾** offers Libraries, Internet (web search), and Custom… (a location picker).
- shortcut: none.
- mac: `NSMetadataQuery.searchScopes` = `[NSMetadataQueryLocalComputerScope]`, `[folderURL]` (then post-filter to direct children for "Current folder"), or `[folderURL]` recursive. Internet opens the default browser with the query (`NSWorkspace.open(URL(string: "https://duckduckgo.com/?q=…"))`, configurable). Custom opens `NSOpenPanel`.
- design: Scope buttons in the search results header (Finder-like scope bar: "This Mac", "Current Folder", "All Subfolders"), and Edit › Find ▸ Search Scope ▸.
- feasibility: full
- priority: P1

**CMD-141 — Search Tools › Search › Refine group (Date modified ▾ / Kind ▾ / Size ▾ / Other properties ▾)**
- windows: Each inserts a query token into the search box: `datemodified:today`, `kind:=document`, `size:large`, `type:`, `name:`, `folderpath:`, `tags:`… The value lists are those in CMD-029.
- shortcut: none.
- mac: Token → `NSPredicate` (`kMDItemContentModificationDate >= $time.today`, `kMDItemContentTypeTree == "public.text"`, `kMDItemFSSize` ranges). Keep Windows AQS syntax support in the search field (SRCH area) and render the tokens as `NSSearchField` tokens (`NSTokenField` style).
- design: The "Search Options ▾" toolbar menu (CMD-029).
- feasibility: full
- priority: P1

**CMD-142 — Search Tools › Search › Options group (Recent searches ▾ / Advanced options ▾ / Save search / Open file location)**
- windows: **Recent searches ▾**: an MRU list + "Clear search history". **Advanced options ▾**: "Change indexed locations" (Indexing Options control panel), then "In non-indexed locations" checkboxes: **File contents**, **System files**, **Zipped (compressed) folders**. **Save search**: saves a `.search-ms` file (default in the Searches folder) through a Save As dialog. **Open file location**: for the selected result, opens its parent folder with the item selected.
- shortcut: none. Open file location → **⌥⌘R** (Mac bonus "Show Original" family; ⌘R is Refresh).
- mac: Recent searches in `HistoryStore`. "Change indexed locations" → opens the Spotlight pane of System Settings (`x-apple.systempreferences:com.apple.Spotlight-Settings.extension`; these pane identifiers change between macOS releases, so keep them in one table and verify each on macOS 26, falling back to plain `x-apple.systempreferences:`). The non-indexed options switch our fallback crawler (content grep, include system files, look inside zips via `bsdtar -tf`). Save search: `NSSavePanel` with the `.savedSearch` (Finder smart folder plist: `RawQuery`, `SearchCriteria`, `FXScopeArrayOfPaths`) or our own `.macexplorersearch` JSON. Open file location: navigate to the parent and select the item.
- design: The "Search Options ▾" menu, and File › Open File Location (⌥⌘R) in search results, Recent, and Home.
- feasibility: full ("Change indexed locations": partial, it only opens System Settings)
- priority: P1

**CMD-143 — Search Tools › Search › Close search**
- windows: The red X button exits search results and returns to the folder where the search started (the query is cleared).
- shortcut: Esc (in the search box) → **⎋**.
- mac: Clears the search field and pops the search "location" off the navigation stack.
- design: The search field's cancel button, plus ⎋.
- feasibility: full
- priority: P1

**CMD-144 — Picture Tools › Manage › Rotate left / Rotate right**
- windows: See CMD-021.
- feasibility: full
- priority: P1

**CMD-145 — Picture Tools › Manage › Slide show**
- windows: Starts a full-screen slideshow of the selected pictures, or of all pictures in the folder if only one is selected. The slideshow context menu (right-click) has **Play, Pause, Shuffle, Loop, Slide show speed – Slow / Medium / Fast, Next, Back, Exit**. The keys are Esc (exit), ←/→ (back/next) and Space (pause/play).
- shortcut: none.
- mac: A borderless full-screen `NSWindow` on the current `NSScreen` (or `toggleFullScreen`), `NSImageView`/CALayer crossfade transitions (`CATransition` type fade), a timer of 3/5/10 s for fast/medium/slow, images decoded asynchronously with `CGImageSourceCreateThumbnailAtIndex` at screen size, and `IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep)` while it plays. `QLPreviewPanel` full-screen is an alternative for mixed types.
- design: View › Slide Show, shortcut **⌥⌘Y**. Finder uses ⌥⌘Y for the full-screen Quick Look slideshow, which is the same meaning, so the binding matches Mac expectations. The slideshow gets the same right-click menu as Windows.
- feasibility: full
- priority: P2

**CMD-146 — Picture Tools › Manage › Set as background**
- windows: See CMD-020.
- feasibility: partial
- priority: P2

**CMD-147 — Picture/Music/Video Tools › Cast to device ▾ (Play To)**
- windows: Lists DLNA/Miracast renderers and streams the media (removed in later Windows 10/11 builds).
- shortcut: none.
- mac: AirPlay has no public API for sending arbitrary files outside a player. Inside our own AVPlayer-based preview, `AVRoutePickerView` lets the user pick an AirPlay target (partial). DLNA is not-applicable.
- design: An AirPlay button in the media preview only.
- feasibility: partial
- priority: P2

**CMD-148 — Music Tools › Play › Play all / Play / Add to playlist**
- windows: **Play** plays the selected tracks, and **Play all** plays all music in the folder, both with Windows Media Player / Groove / Media Player (the default). **Add to playlist** adds them to the player's Now Playing list.
- shortcut: none.
- mac: Play and Play all use an **in-app mini player** (`AVQueuePlayer` with `AVPlayerItem`s, shown in the preview pane or a small panel), which avoids importing into the Music library as a side effect. Alternative: "Open with Music" (`NSWorkspace.open(urls, withApplicationAt: Music.app)`), which imports. Add to playlist → Music.app via Apple Events (`tell application "Music" to add POSIX file "…" to playlist "…"`), which needs the Automation TCC prompt.
- design: A File › Play ▸ submenu (Play, Play All, Add to Music Playlist…) that is enabled only for audio/video UTTypes (`UTType.audio`/`.movie`/`.audiovisualContent`).
- feasibility: full (in-app playback); partial (playlist integration via Automation)
- priority: P2

**CMD-149 — Video Tools › Play › Play all / Play / Add to playlist**
- windows: The same as Music Tools, for videos (Movies & TV / Media Player).
- shortcut: none.
- mac: `AVPlayerView` in a window, or QuickTime Player (`com.apple.QuickTimePlayerX`). "Add to playlist" is not-applicable for the TV app (no scripting for arbitrary files), so it is partial.
- design: As CMD-148.
- feasibility: partial
- priority: P2

**CMD-150 — Computer tab › Network › Map network drive ▾ (Map network drive… / Disconnect network drive…)**
- windows: The **"Map Network Drive"** dialog: "What network folder would you like to map?", "Specify the drive letter for the connection and the folder that you want to connect to:", **Drive:** [Z: ▾], **Folder:** [\\server\share ▾] [Browse…], "Example: \\server\share", ☑ **Reconnect at sign-in**, ☐ **Connect using different credentials**, the link "Connect to a Web site that you can use to store your documents and pictures.", [Finish] [Cancel]. The drive then appears in This PC under "Network locations" with the label "share (\\server) (Z:)".
- shortcut: none (Win: Alt, C, N…) → **⌘K** for "Connect to Server…" (Finder), and a dedicated "Map Network Drive…" item without a default key.
- mac: NetFS `NetFSMountURLAsync(url, nil /*mountpath → /Volumes*/, user, pass, openOptions, mountOptions, &requestID, queue, callback)`. Pass `kNAUIOptionKey: kNAUIOptionAllowUI` in openOptions so **the system shows its own authentication dialog** and Keychain handling; MacExplorer never handles the password. "Connect using different credentials" = `kNetFSForceNewSessionKey: true` + `kNAUIOptionForceUI`. Accept UNC input (`\\server\share` → `smb://server/share`). Browse… = an `NWBrowser(for: .bonjour(type: "_smb._tcp", domain: nil))` sheet listing hosts, then enumerate shares via NetFS `NetFSMountURLAsync` with no share (the system share picker) or via `smbutil view //host` (Process). Drive letters are **not-applicable**, replaced by a user-editable label. "Reconnect at sign-in" = store it in `MappedDrivesStore`, remount at app launch and wake (`NSWorkspace.didWakeNotification`), and offer "Start MacExplorer at login" (`SMAppService.mainApp.register()`). The mapped drive is shown in **This Mac › Network locations**.
- design: Go › Connect to Server… (⌘K) and Tools › Map Network Drive…. The sheet has URL/UNC fields, a Browse button, and the two checkboxes.
- feasibility: partial (no drive letters; reconnect is app-driven)
- priority: P1

**CMD-151 — Computer tab › Network › Disconnect network drive…**
- windows: The "Disconnect Network Drives" dialog lists mapped drives ("Select the network drive(s) you want to disconnect", columns Drive / Network Path) with [OK] [Cancel]. If files are open: "There are open files and/or incomplete directory searches pending on the connection to Z:. Are you sure that you want to disconnect?"
- shortcut: none.
- mac: List mounted volumes with `FileManager.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey, .volumeURLForRemountingKey], options: [])` and filter to `volumeIsLocal == false`. Unmount with `FileManager.default.unmountVolume(at:options: [])` (macOS 10.11+ async; `.allPartitionsAndEjectDisk` not needed) or `NSWorkspace.unmountAndEjectDevice`. On busy: `lsof` blockers + "Force Disconnect" (`umount -f` via DiskArbitration force).
- design: Tools › Disconnect Network Drive…, and an eject button next to network volumes in the sidebar.
- feasibility: full
- priority: P1

**CMD-152 — Computer tab › Network › Add a network location**
- windows: The **"Add Network Location"** wizard: "Welcome to the Add Network Location Wizard" › "Where do you want to create this network location?" › "Choose a custom network location" › "Specify the location of your website" ("Internet or network address:" examples `\\server\share`, `http://webserver/share`, `ftp://ftp.microsoft.com`) › (FTP: "Specify a user name and password, if required", ☑ "Log on anonymously") › "What do you want to name this location?" › Finish (☑ "Open this network location when I click Finish"). It creates an entry in "Network Shortcuts" that shows in This PC › Network locations.
- shortcut: none.
- mac: `NetworkLocationsStore` (name + URL). Opening: smb/afp/nfs/webdav (`http(s)://` via NetFS WebDAV) mount through NetFS. FTP: macOS no longer ships a Finder FTP mount in recent releases, so it is **partial**: open in the browser or offer read-only listing via `URLSession` FTP (deprecated). SFTP is not supported natively. Credentials again go through the system UI (NetFS UI option) or the Keychain via the system dialog.
- design: Tools › Add a Network Location…, and This Mac › "Network locations" group items with context menu Open / Rename / Delete / Properties.
- feasibility: partial (FTP/SFTP)
- priority: P2

**CMD-153 — Computer tab › Network › Access media ▾ (Connect to a media server / media server list)**
- windows: Connects to DLNA media servers, which then show under Network.
- shortcut: none.
- mac: Not applicable (no DLNA/UPnP client in macOS). A UPnP discovery over `NWConnection` UDP multicast (SSDP) is possible but out of scope.
- design: Omit it and list it in the docs as Windows-only.
- feasibility: not-applicable
- priority: P2

**CMD-154 — Computer tab › Location › Properties / Open / Rename**
- windows: For the selected drive: Properties (Drive Properties: General (capacity pie chart, Disk Cleanup, "Compress this drive to save disk space", "Allow files on this drive to have contents indexed…"), Tools (Error checking [Check], Optimize and defragment drive [Optimize]), Hardware, Sharing, Security, Previous Versions, Quota, Customize), Open, and Rename (drive label, F2).
- shortcut: F2 renames the drive label → **F2**. Alt+Enter → **⌘I**.
- mac: Rename: `var rv = URLResourceValues(); rv.volumeName = "New"; try volumeURL.setResourceValues(rv)` (settable for most local volumes), or `diskutil rename` as a fallback. Properties: a PROP area volume window with a capacity chart using `volumeTotalCapacityKey`, `volumeAvailableCapacityForImportantUsageKey`, `volumeAvailableCapacityKey`, `volumeLocalizedFormatDescriptionKey`. "Compress this drive" is not-applicable (APFS has no user toggle; there is per-file `ditto --hfsCompression`, which is a P2 bonus). "Allow files … indexed" → `mdutil -i on|off /Volumes/X`, which requires admin (partial).
- design: The This Mac volume context menu (CMD-274).
- feasibility: full (rename, open, properties); partial (indexing toggle)
- priority: P1

**CMD-155 — Computer tab › System › Open Settings / Uninstall or change a program / System properties / Manage**
- windows: They open the Settings app, "Apps & features", System › About (formerly the System control panel), and Computer Management (Disk Management, Services, Event Viewer, Device Manager).
- shortcut: Win+I (Settings), Win+Pause (System properties) → none in the app (system-level shortcuts don't belong to a file manager).
- mac: Open Settings: `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)`. Uninstall or change a program: navigate to `/Applications` in Details view sorted by Date/Size, and add an app context menu item "Move to Recycle Bin" (a proper uninstall is not-applicable; optional leftover scan of `~/Library/{Application Support,Caches,Preferences}/<bundle id>`). System properties: About (`x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension`) or System Information.app. Manage: Disk Utility (`com.apple.DiskUtility`), with Activity Monitor and Console as further entries.
- design: A Tools › System ▸ submenu (System Settings…, Applications, About This Mac, Disk Utility, Activity Monitor, Console).
- feasibility: partial (these are launchers)
- priority: P2

**CMD-156 — Network tab (Network folder)**
- windows: Location: **Properties**, **Open**. Network: **Map network drive**, **Open Network and Sharing Center**, **Add devices and printers**, **View device webpage** (for devices that advertise a presentation URL, such as routers and printers), **Connect with Remote Desktop Connection** (for PCs). An info bar appears when network discovery is off.
- shortcut: none.
- mac: The Network view lists `NWBrowser` results for `_smb._tcp`, `_afpovertcp._tcp`, `_nfs._tcp`, `_webdav._tcp`, `_ssh._tcp`, `_rfb._tcp` (Screen Sharing), `_http._tcp`/`_printer._tcp`/`_ipp._tcp`. Open = connect or mount. View device webpage = `http://<host>:<port><path TXT record>`. Remote Desktop → Screen Sharing (`vnc://host`). Network and Sharing Center → `x-apple.systempreferences:com.apple.Network-Settings.extension`. Add devices and printers → `x-apple.systempreferences:com.apple.Print-Scanner-Settings.extension`. This needs the **Local Network TCC permission** (`NSLocalNetworkUsageDescription` + `NSBonjourServices` in Info.plist). NetBIOS/WSD discovery of Windows PCs is not-applicable (only Bonjour, or the SMB servers that advertise it).
- design: Contextual toolbar items in the Network location, and the context menu per device.
- feasibility: partial (no NetBIOS/WSD discovery)
- priority: P2

**CMD-157 — Drive Tools › Manage › Protect › BitLocker ▾ (Turn on BitLocker / Manage BitLocker / Unlock drive / Back up recovery key / Change password…)**
- windows: Starts the BitLocker wizard (or BitLocker To Go for removable drives). Locked drives show "Unlock drive" and a padlock overlay.
- shortcut: none.
- mac: The boot volume uses **FileVault** (`fdesetup status`; enabling needs admin and is best done in System Settings: `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault`). External APFS: Finder's "Encrypt '<name>'…" = `diskutil apfs encryptVolume <disk> -user disk -stdinpassphrase`. The passphrase is entered by the **user** in our secure text field and passed via stdin; it is never stored, and the user types it themselves. Unlock: `diskutil apfs unlockVolume <disk> -stdinpassphrase`, or let the system prompt appear on mount (preferred). HFS+/exFAT drives must be converted or erased first (warn). BitLocker-encrypted Windows drives cannot be read (not-applicable).
- design: The volume context menu "Encrypt "<name>"…" / "Decrypt…" (Finder wording) and a padlock overlay on locked volumes.
- feasibility: partial
- priority: P2

**CMD-158 — Drive Tools › Manage › Optimize**
- windows: Opens "Optimize Drives" (defragment/TRIM, schedule).
- shortcut: none.
- mac: Not applicable (APFS/SSD maintenance is automatic; TRIM is managed by the OS).
- design: Omit it and list it in the docs.
- feasibility: not-applicable
- priority: P2

**CMD-159 — Drive Tools › Manage › Cleanup (Disk Cleanup)**
- windows: Opens Disk Cleanup (calculating, checklist of categories: Downloaded Program Files, Temporary Internet Files, Recycle Bin, Temporary files, Thumbnails…, [Clean up system files]).
- shortcut: none.
- mac: A partial implementation: open System Settings › General › Storage (`x-apple.systempreferences:com.apple.settings.Storage`), plus an optional in-app "Clean Up…" sheet with safe categories: Recycle Bin (size of `~/.Trash`), MacExplorer's own thumbnail cache, the user caches folder `~/Library/Caches` (with a warning), and Downloads older than N days. Sizes via `URLResourceValues.totalFileAllocatedSize`.
- design: The volume context menu › Properties › "Clean Up…" button (as in Windows, where Disk Cleanup sits in drive Properties).
- feasibility: partial
- priority: P2

**CMD-160 — Drive Tools › Manage › Format**
- windows: The **"Format <Label> (E:)"** dialog: **Capacity** [▾], **File system** [NTFS / FAT32 / exFAT / ReFS ▾], **Allocation unit size** [Default allocation size / 512 bytes … ▾], [Restore device defaults], **Volume label** [ ], Format options: ☑ **Quick Format**, [Start] [Close]. Warning: "WARNING: Formatting will erase ALL data on this disk. To format the disk, click OK. To quit, click CANCEL." Then "Format Complete." The system drive cannot be formatted ("You can't format this volume…").
- shortcut: none.
- mac: `Process("/usr/sbin/diskutil", ["eraseVolume", fs, label, bsdName])` with fs ∈ `APFS`, `JHFS+` (Mac OS Extended (Journaled)), `ExFAT`, `MS-DOS FAT32` (`FAT32`). Progress comes from diskutil stdout (percentages). Allocation unit size: `newfs_msdos -c` / `newfs_exfat -c` directly (partial; they need the device unmounted, and raw device access may need admin). Quick Format: diskutil always does a quick erase; full "secure erase" (`diskutil secureErase`) is not meaningful on SSDs. NTFS/ReFS: not-applicable (no write support in macOS). Refuse the boot and system volumes. Removable external disks usually erase without admin, while internal volumes require authorization (diskutil prompts itself or fails with an error, which is shown).
- design: The volume context menu "Format…" (Windows wording) opens a Mac sheet with the same fields (Capacity read-only, File system popup, Allocation unit size popup for FAT/exFAT only, Volume label, Quick Format checkbox, Start/Close) and a destructive-style confirmation.
- feasibility: partial (no NTFS/ReFS; allocation size limited)
- priority: P2

**CMD-161 — Drive Tools › Media › AutoPlay**
- windows: Opens the AutoPlay dialog for the drive ("Choose what to do with this drive": Open folder to view files, Import photos and videos, Take no action, Configure storage settings…). On insert, a toast "Select to choose what happens with removable drives" appears.
- shortcut: none.
- mac: DiskArbitration `DARegisterDiskAppearedCallback` (a session scheduled on the main queue) → a `UNUserNotificationCenter` notification with actions "Open in MacExplorer", "Import with Photos"/"Import with Image Capture" (when a DCIM folder exists), and "Take no action", per the setting per media type. The system "When you insert a …" behaviour for optical media (CDs & DVDs settings) is separate and not controllable. Photos/Image Capture auto-launch for cameras is controlled by Image Capture's per-device setting, so it is only partial.
- design: The volume context menu "Open AutoPlay…" and Settings › AutoPlay (Removable drives: Open folder / Take no action / Ask every time; Memory card (DCIM): Import photos / Open folder / Take no action / Ask).
- feasibility: partial
- priority: P2

**CMD-162 — Drive Tools › Media › Eject**
- windows: See CMD-027.
- feasibility: full
- priority: P0

**CMD-163 — Drive Tools › Media › Finish burning / Erase this disc**
- windows: For Live File System or Mastered optical discs: write the staged files, or erase a rewritable disc.
- shortcut: none.
- mac: DiscRecording (`DRBurn`, `DRErase`) or `drutil erase quick|full`. It needs hardware.
- design: Visible only for optical media.
- feasibility: partial
- priority: P2

**CMD-164 — Compressed Folder Tools › Extract › Extract To gallery / Extract all**
- windows: The **Extract To** gallery lists quick destinations (Documents, Music, Pictures, Videos, Desktop, Downloads, recent folders) and "Choose location…". It extracts the **selected items inside the zip** (or everything). **Extract all** opens the wizard (CMD-022). Inside a zip, Explorer browses it like a folder (read-only, with drag-out to extract).
- shortcut: none.
- mac: `bsdtar -xf archive -C dest <member paths>` for selected members; the zip browsing belongs to the ARCH area (a virtual folder via `bsdtar -tvf` listing or a bundled ZIPFoundation/libarchive).
- design: An "Extract To ▸" submenu in the context menu for items inside an archive and for the archive itself: Desktop, Documents, Downloads, recent destinations, "Choose Folder…".
- feasibility: full
- priority: P1

**CMD-165 — Recycle Bin Tools › Manage › Empty Recycle Bin / Recycle Bin properties; Restore › Restore all items / Restore the selected items**
- windows: See CMD-023, CMD-025 and CMD-024.
- feasibility: full / partial (see there)
- priority: P0

**CMD-166 — Library Tools › Manage › Manage library**
- windows: The "<Library> Library Locations" dialog: "Change how this library gathers its contents", a list of folders (with "Default save location" and "Public save location" markers), [Add…] [Remove], [OK] [Cancel].
- shortcut: none.
- mac: App-level libraries (`LibraryStore`: name, icon, folder bookmarks, default save location, "optimize for" template). The contents are the merged enumeration of the member folders.
- design: The library context menu › "Manage Library…" sheet with an `NSTableView` and +/- buttons (Mac-style).
- feasibility: full (app-level virtual folder; Finder will not see libraries)
- priority: P2

**CMD-167 — Library Tools › Manage › Set save location ▾**
- windows: Picks which member folder receives new or pasted items ("Set save location" / "Set public save location").
- shortcut: none.
- mac: `LibraryStore.defaultSaveURL`. New folder, Paste and drops into a library go there.
- design: The library context menu › Set Save Location ▸ (a checkmarked list of folders).
- feasibility: full
- priority: P2

**CMD-168 — Library Tools › Manage › Optimize library for ▾ (General items / Documents / Music / Pictures / Videos)**
- windows: Sets the folder template (default columns, view, sort, grouping) for the library.
- shortcut: none.
- mac: The VIEW area template presets.
- design: The library context menu › Optimize Library For ▸.
- feasibility: full
- priority: P2

**CMD-169 — Library Tools › Manage › Show in navigation pane / Change icon / Restore settings**
- windows: Toggles the library's visibility in the navigation pane, picks a custom icon (the "Change Icon" dialog with an .ico/.dll resource picker), and resets the library to the default folders.
- shortcut: none.
- mac: A visibility flag, an icon chosen from SF Symbols or an image file (`NSOpenPanel`, UTType .image/.icns), and a reset of the default libraries (Documents, Music, Pictures, Videos pointing to `~/Documents`, `~/Music`, `~/Pictures`, `~/Movies`; Camera Roll/Saved Pictures are not-applicable, so omit them).
- design: The library context menu.
- feasibility: full
- priority: P2

**CMD-170 — Shortcut Tools › Manage › Open file location**
- windows: For a `.lnk`, opens the target's folder with the target selected. If the target is missing: "Problem with Shortcut – The item 'X' that this shortcut refers to has been changed or moved…" with [Delete it] or the "Missing Shortcut" search dialog.
- shortcut: none in Windows → **⌥⌘R** (Finder uses ⌘R for "Show Original"; ⌘R stays Refresh for Windows parity).
- mac: Aliases: `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`. Bookmarks auto-resolve moved targets (Mac advantage). Symlinks: `url.resolvingSymlinksInPath()`. Windows `.lnk` files on shared drives: parse MS-SHLLINK (header + LinkInfo `LocalBasePath` / `CommonNetworkRelativeLink`) and map `\\server\share\…` to a mounted SMB volume (partial, P2). On a broken alias: "The alias "X" can't be opened because the original item can't be found." [Delete Alias] [Fix Alias…] [OK] (Finder wording, which covers the same actions as the Windows dialog).
- design: File › Open File Location (⌥⌘R), and the shortcut context menu "Open file location".
- feasibility: full (aliases/symlinks); partial (.lnk)
- priority: P1

**CMD-171 — Application Tools › Manage › Pin to taskbar**
- windows: Pins the executable to the taskbar (Windows 10 1809+ restricted the programmatic API; the user action still works).
- shortcut: none.
- mac: **"Add to Dock"**: there is no public API. The workaround writes `com.apple.dock` `persistent-apps` (apps) or `persistent-others` (folders) with `CFPreferencesSetAppValue` + `CFPreferencesAppSynchronize`, followed by `killall Dock` (it works for non-sandboxed apps but is unsupported and restarts the Dock). The alternative is to reveal the app so that the user drags it. Mark it partial and put it behind a confirmation ("The Dock will restart").
- design: The app context menu "Add to Dock" (P2), with an ⌥ alternate "Keep in Dock" (the same action).
- feasibility: partial (unsupported workaround)
- priority: P2

**CMD-172 — Application Tools › Manage › Run as administrator ▾ (Run as administrator / Troubleshoot compatibility)**
- windows: Runs the exe elevated (UAC consent), or starts the Program Compatibility Troubleshooter.
- shortcut: Ctrl+Shift+Enter runs a program as administrator from Start search and the Run box; Explorer itself has no documented shortcut for it → none.
- mac: GUI apps as root: **not-applicable**, since macOS forbids it and it is unsafe. For **scripts and CLI tools** (`public.shell-script`, `public.unix-executable`): "Run in Terminal" (`open -a Terminal <script>`) and "Run in Terminal as Administrator" (Terminal runs `sudo <script>`, and the password is typed in Terminal) are partial. Troubleshoot compatibility: not-applicable. The Mac analog is **"Open using Rosetta"** for universal apps on Apple Silicon (Get Info checkbox; persisted by LaunchServices and not publicly settable, so use `arch -x86_64` launch via Process for CLI tools only), which is partial.
- design: The executable context menu offers "Open", "Run in Terminal", "Show Package Contents" (Mac-only, for bundles) and "Open using Rosetta" (P2).
- feasibility: not-applicable (GUI elevation, troubleshooter) / partial (scripts)
- priority: P2

**CMD-173 — Disk Image Tools › Manage › Mount / Burn**
- windows: Mount (see CMD-026). Burn opens "Windows Disc Image Burner" (disc burner: [drive ▾], ☐ Verify disc after burning, [Burn]).
- shortcut: none.
- mac: Mount: `hdiutil attach`. Burn: `hdiutil burn <image> [-verifyburn]` (partial; needs an optical drive).
- design: The disk image context menu: "Mount", "Burn Disc Image…" (visible only if a burner exists), and "Verify" (Mac bonus: `hdiutil verify`).
- feasibility: full (mount) / partial (burn)
- priority: P1 (mount), P2 (burn)

**CMD-174 — Homegroup tab (Windows 7 to 10 1709)**
- windows: Share libraries and devices, View homegroup password, Change homegroup settings, Start troubleshooter.
- shortcut: none.
- mac: Not applicable (the feature was removed from Windows too).
- design: Omit it.
- feasibility: not-applicable
- priority: P2

**CMD-175 — Optional "Ribbon panel" UI (Windows 10 layout on Mac)**
- windows: The whole ribbon as described in sections 3 to 7.
- shortcut: n/a
- mac: SwiftUI `TabView`-like segmented header (File, Home, Share, View + contextual tabs in accent colour) over horizontally grouped `Button`s with labels and SF Symbols, collapsible, and placed as an `NSTitlebarAccessoryViewController` below the toolbar. Every button calls the same `CommandID`.
- design: Off by default. View › Show Ribbon Panel. It exists for users who want the Windows 10 look; the default is the Windows 11 command bar (the toolbar).
- feasibility: full (as an optional UI)
- priority: P2

### 8. Context menu architecture (Windows 11 modern menu, classic menu, extensions)

**CMD-190 — Windows 11 modern context menu (structure)**
- windows: Opened by right-click, the Menu key, or long-press (touch). The layout from top to bottom: (1) an **icon row** with Cut, Copy, Paste (folders/background only), Rename, Share, Delete (hover tooltips "Cut (Ctrl+X)"…; the row moves to the **bottom** when the menu opens upward near the screen bottom). (2) The **default verb in bold** (Open). (3) Built-in commands with right-aligned accelerator hints (for example "Copy as path Ctrl+Shift+C", "Properties Alt+Enter"). (4) App extensions (only packaged `IExplorerCommand` handlers: Notepad, Terminal, OneDrive, Clipchamp, Photos, 7-Zip, VS Code …). (5) **"Show more options  Shift+F10"** at the end. Rounded Mica/acrylic flyout, 16 px icons, and submenus open on hover. Legacy `IContextMenu` handlers are absent (only in the classic menu). The Nov 2025 Insider build 26220.7271 groups the rarely used items into **"Manage file ▸"** (CMD-205). The Aug 2026 Insider update makes the menu faster and adds a **Context Menu** settings page (CMD-194).
- shortcut: right-click, the Menu key, Shift+F10 (see CMD-336) → **⌃-click / secondary click**, **⇧F10**, **⌃↩** (keyboard, with the focused item as target).
- mac: One `ContextMenuBuilder` produces an `NSMenu` from a declarative `MenuSpec` (a list of `CommandID`s with target conditions: selection kinds, UTType conformance, volume capabilities, location type). It is shown via `NSMenu.popUpContextMenu(_:with:for:)` from `menu(for event:)`, or `popUp(positioning:at:in:)` for keyboard invocation at the focused item's rect. Menu item images use SF Symbols (`NSMenuItem.image`), which macOS 26 menus show by default. The default verb is bold (`attributedTitle` with `NSFont.boldSystemFont(ofSize: NSFont.menuFontSize)`). Keyboard hints show automatically for items with key equivalents.
- design: Two styles in Settings › Context Menu. **"Compact (Windows 11)"** (default): the primary commands at the top level, with the classic-only commands in a **"More Options ▸"** submenu at the bottom (the Mac-conformant equivalent of "Show more options", since HIG discourages menus that replace themselves). **"Full (Windows 10 classic)"**: every command at the top level in classic order. The Windows icon row is optional ("Show Cut/Copy/Rename/Share/Delete as: Text items (default) / Icon row"), implemented as an `NSMenuItem` with a custom `view` (an `NSStackView` of borderless buttons) that also supports arrow-key navigation.
- feasibility: full
- priority: P0

**CMD-191 — "Show more options" (classic Windows 10 context menu)**
- windows: Clicking "Show more options" closes the modern menu and opens the **classic** menu at the same position. It contains all legacy verbs and extensions with access keys (underlined letters). The classic order for a **file**: Open · Print · Edit | Open with ▸ · Share | Scan with Microsoft Defender… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties ("|" = separator). Registry tweak `HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32` makes it the default menu.
- shortcut: Shift+F10 (with an item selected), Shift+right-click → **⇧F10**, **⌥-right-click** and **⇧-right-click** (both open the Full style directly).
- mac: The same builder with the style set to `.full` for this invocation.
- design: The compact style's "More Options ▸" submenu is always present, and the modifier-click opens the full menu. There is no two-stage menu.
- feasibility: full
- priority: P0

**CMD-192 — Extended verbs (Shift held while opening the menu)**
- windows: Shift+right-click adds hidden "extended" verbs: **Copy as path** (only extended before Windows 11), **Open PowerShell window here** / **Open command window here** (legacy), **Open Linux shell here** (WSL), **Pin to Start** (for some types), **Run as different user** (executables), **Open in new process** (folders), **Open as Portable Device** (drives), and an **extended Send to ▸** that adds all user profile folders (Contacts, Downloads, Favorites, Links, Music, OneDrive, Pictures, Saved Games, Searches, Videos …).
- shortcut: Shift+right-click → **⌥-right-click** (and holding ⌥ while the menu is open swaps in alternates live, the Mac convention).
- mac: `NSMenuItem.isAlternate = true` with `keyEquivalentModifierMask = [.option]` for pairs: "Copy as Path" ↔ "Copy as Pathname (unquoted)", "Move to Recycle Bin" ↔ "Delete Immediately…", "Open" ↔ "Open and Close Window", "Open With ▸" ↔ "Always Open With ▸", "Properties" ↔ "Show Inspector" (summary of several items), "Open in Terminal" ↔ "Open in Terminal (New Tab)". Extended Send To: when opened with ⌥, add the home subfolders (Desktop, Documents, Downloads, Movies, Music, Pictures, Public). "Run as different user", "Open in new process" and "Open as Portable Device" are **not-applicable**.
- design: Uses Mac ⌥-alternates, so no new UI is needed.
- feasibility: full (Windows-only verbs: not-applicable)
- priority: P1

**CMD-193 — Access keys in context menus and menus**
- windows: Classic menus underline letters (&Open, Cu&t, &Copy, Create &shortcut, &Delete, Rena&me, P&roperties, Se&nd to, Give access &to…). Pressing the letter invokes the item; duplicates cycle. The Windows 11 modern menu gained access keys too (the letter is shown when invoked by keyboard).
- shortcut: letter keys while the menu is open → **type-select** (NSMenu selects the item whose title starts with the typed characters; Return invokes).
- mac: Native NSMenu type-select. Mac menus have no underlined mnemonics.
- design: No custom work. Mention in help.
- feasibility: partial (Mac type-select replaces mnemonics; single-key invoke is not HIG)
- priority: P2

**CMD-194 — Context menu customisation (Windows 11 Insider, August 2026)**
- windows: The new **Context Menu** page under Settings › Personalization lets the user: toggle built-in commands (for example **Send to**, **Create shortcut**, and **Print**, which is new to the modern menu); choose for each app extension whether it appears in the **main menu or a submenu**; display **Cut, Copy, Paste, Rename, Delete and Share as inline text instead of icons**; and **move Properties to the bottom**. The menu also opens faster.
- shortcut: none.
- mac: A Settings › Context Menu pane (SwiftUI `List` with toggles per command and drag reordering within groups), the "Clipboard commands as: Text / Icon row" choice, "Properties position: Bottom (default) / Top group", and "Third-party actions (Quick Actions, custom actions): Main menu / 'Quick Actions ▸' submenu". Persisted as a `MenuSpec` override JSON.
- design: A Mac-native preferences pane with a live preview of the menu.
- feasibility: full
- priority: P2

**CMD-195 — Third-party context menu extensions (shell verbs, IContextMenu, IExplorerCommand, Send To)**
- windows: Apps add items by static registry verbs (`HKCR\<type>\shell\<verb>\command`), COM handlers (classic `IContextMenu`), packaged `IExplorerCommand` (modern menu), and shortcuts in the SendTo folder. Examples: "Open with Code", 7-Zip ▸, "Scan with …", "Edit with Notepad++", Git Bash Here.
- shortcut: none.
- mac: Finder Sync extensions (Dropbox, OneDrive overlay/menu) work **only in Finder**, and Finder's File Provider custom actions are also Finder-only, so both are **not-applicable** to a third-party file manager. Offer three replacements: (1) **Quick Actions from the Shortcuts app**: `Process("/usr/bin/shortcuts", ["list"])` to enumerate them and `shortcuts run "<name>" --input-path <file> …` to run them (public CLI); only Shortcuts marked as Quick Actions for Finder are shown, filtered by a user-maintained list. (2) **Automator Quick Actions/Services** in `~/Library/Services/*.workflow`, run via `/usr/bin/automator -i <file> <workflow>`, plus invoking installed Services with `NSPerformService(serviceName, pasteboard)` (named services from app Info.plists `NSServices`, read by scanning `/Applications/*/Contents/Info.plist`, which is partial). (3) **Custom Actions** defined in Settings (name, icon, UTType filter, command template such as `open -a "Visual Studio Code" %F` or a shell command run via `/bin/zsh -lc` with `%P` path, `%F` files, `%D` folder) as the equivalent of registry verbs.
- design: The context menu "Quick Actions ▸" submenu (Finder wording) and Settings › Custom Actions.
- feasibility: partial (Finder Sync/File Provider actions: not-applicable)
- priority: P2

**CMD-196 — Multi-selection limit for Open/Print/Edit (MultipleInvokePromptMinimum)**
- windows: When **more than 15** files are selected, the context menu hides the **Open, Print and Edit** verbs (the policy value `MultipleInvokePromptMinimum`, default 15). Enter still opens them.
- shortcut: n/a
- mac: No hiding. Opening more than 15 items (configurable) shows the Finder-style confirmation "Are you sure you want to open N items?" [Cancel] [Open]. That is safer and Mac-conformant, and a setting can reproduce the Windows behaviour.
- design: An NSAlert sheet.
- feasibility: full
- priority: P2

### 9. Context menu commands (every verb)

**CMD-200 — Open (default verb)**
- windows: Files open with their default app (ShellExecute "open"). Folders navigate in the same window, or in a new window per Folder Options "Open each folder in its own window". Unknown types open the "Select an app to open this .xyz file" dialog. Downloaded files with Mark-of-the-Web may trigger SmartScreen or "Open File – Security Warning" ("Do you want to open this file?" [Open] [Cancel], ☑ "Always ask before opening this file"). A multiple selection opens each item. In the Recycle Bin, Open is replaced by **Properties** on double-click.
- shortcut: Enter / double-click → **↩**, **⌘↓**, **⌘O**, double-click.
- mac: Group the selection by default app (`NSWorkspace.shared.urlForApplication(toOpen:)`), then `NSWorkspace.shared.open(urls, withApplicationAt:, configuration: NSWorkspace.OpenConfiguration())` per group (one call per app, so that apps get all their documents at once). Apps (`.app`, `isApplicationKey`) launch through `openApplication(at:configuration:)`. Packages (`isPackageKey`) are treated as files (Windows has no packages, so show them as files with "Show Package Contents"). Aliases/symlinks resolve first. Gatekeeper/quarantine prompts come from LaunchServices automatically. There is no SmartScreen equivalent needed, since the OS provides it.
- design: The first bold item "Open".
- feasibility: full
- priority: P0

**CMD-201 — Open with ▸**
- windows: The submenu lists the apps registered for the type (OpenWithProgids/OpenWithList), with the default first, then **"Search the Microsoft Store"** and **"Choose another app"**. If only one app exists, the item is just "Open with…" (opens the dialog). A multiple selection works only for the same type.
- shortcut: none.
- mac: `NSWorkspace.shared.urlsForApplications(toOpen: url)` (macOS 12+), with the default from `urlForApplication(toOpen:)` marked **"<App> (default)"** (Finder convention), sorted by display name, with icons from `NSWorkspace.shared.icon(forFile:)` scaled to 16 pt. Multiple types: the intersection of the per-file lists. Then a separator, **"App Store…"** (`NSWorkspace.open(URL(string: "macappstore://apps.apple.com/search?term=<ext>")!)`, partial since search by type is not supported), and **"Choose Another App…"**. The ⌥ alternate is **"Always Open With ▸"**, which sets a **per-file** default via `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenFileAt: fileURL)` (macOS 12+), a Mac bonus.
- design: The context menu and File › Open With ▸.
- feasibility: full
- priority: P0

**CMD-202 — "Choose another app" dialog**
- windows: Windows 11 (2023+ redesign): title **"Select an app to open this .xyz file"**. It shows the current default at the top ("Current default"), a **Suggested apps** list, and an expandable list of all apps; the link **"Choose an app on your PC"** (a file browser for .exe); **"Browse apps in the Microsoft Store"**; buttons **[Just once]** and **[Always]**. Windows 10: "How do you want to open this file?", "Keep using this app", "Other options", "More apps ↓", "Look for an app in the Microsoft Store", "Look for another app on this PC", ☐ **"Always use this app to open .xyz files"**, [OK].
- shortcut: none.
- mac: A sheet (`NSViewController` + `NSTableView` or a SwiftUI `List` with a search field) listing recommended apps (`urlsForApplications(toOpen:)`), then "Other apps" from an `NSMetadataQuery` for `kMDItemContentType == "com.apple.application-bundle"` in `/Applications`, `/System/Applications`, `~/Applications` (or a `FileManager` scan). There is a toggle "Show all apps" (Finder "Enable: Recommended Applications / All Applications"). **"Browse…"** opens an `NSOpenPanel` limited to `.applicationBundle`. **"Find in App Store"** is also offered. Buttons: **[Just Once]** opens with the chosen app; **[Always]** calls `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: utType)` (async; the system may reject protected types such as `public.html` for browsers and show its own confirmation). Dynamic UTTypes (`dyn.*`, unknown extensions) cannot always be claimed, so fall back to a per-file default (partial).
- design: The Windows 11 layout in Mac styling. Default button = Just Once, Esc = Cancel.
- feasibility: full (unknown extensions: partial)
- priority: P1

**CMD-203 — "Always use this app" / change default app**
- windows: The "Always" button or the Windows 10 checkbox; Settings › Apps › Default apps; Properties › General › "Opens with: [Change…]".
- shortcut: none.
- mac: As in CMD-202. Properties › General "Opens with" popup + [Change All…] (Finder wording) calls `setDefaultApplication(at:toOpen:)`.
- design: The Properties window and the dialog.
- feasibility: full
- priority: P1

**CMD-204 — Open in new tab / Open in new window**
- windows: Modern menu items for folders, drives, libraries, Quick access pins, This PC and Network (22H2+ with tabs). **Middle-click** on a folder opens it in a new tab (in the background); from Aug 2026 this also works on address bar segments and Home. Windows 10 and earlier: "Open in new window" in the classic menu. Ctrl+Enter on a selected folder opens it in a new window (a long-standing but undocumented behaviour; verify on Win11, which has tabs).
- shortcut: middle-click; (Ctrl+Enter) → **⌘-double-click** or **middle-click** = new tab (Finder), **⌘↩** = Open in New Tab, **⌥⌘↩** = Open in New Window, **⌥⌘-double-click** = new window.
- mac: `TabController.openTab(url, select: false)` for middle-click (background, as in Windows), `select: true` for the menu command. `WindowManager.newWindow(at:)`.
- design: The context menu, and the File menu (Open in New Tab ⌘↩, Open in New Window ⌥⌘↩).
- feasibility: full
- priority: P0

**CMD-205 — "Manage file ▸" flyout (Insider build 26220.7271, November 2025)**
- windows: Groups the less-used commands: **Compress to ▸** (ZIP File, 7z File, TAR File), **Copy as path**, and for images **Rotate right**, **Rotate left** and **Set as desktop background**. Cloud actions (OneDrive "Always keep on this device", "Free up space") move into the provider's submenu. "Open folder location" moves next to "Open with", and "Send to My Phone" sits next to Open/Open with. Microsoft says the name may change.
- shortcut: none.
- mac: A `MenuSpec` layout preset.
- design: Settings › Context Menu › Layout: "Windows 11 (2024)" / "Windows 11 grouped (2025+)" / "Classic". In the grouped preset a **"Manage File ▸"** submenu is used.
- feasibility: full
- priority: P2

**CMD-206 — Open file location / Open folder location**
- windows: Shown for items in Home (Recent, Favorites, Recommended), search results, shortcuts, Gallery and Start/jump lists. It opens the containing folder in the same window (search: in the same tab) with the item **selected and scrolled into view**.
- shortcut: none → **⌥⌘R** (Finder uses ⌘R for "Show in Enclosing Folder"/"Show Original", and our ⌘R is Refresh).
- mac: Navigate to `url.deletingLastPathComponent()`, then `selectAndReveal(url)`.
- design: File › Open File Location (in search/Recent/Home: "Show in Enclosing Folder" as the ⌥ alternate title for Mac users).
- feasibility: full
- priority: P0

**CMD-207 — Edit in Notepad / Edit with Photos / Edit with Paint / Edit with Clipchamp**
- windows: Packaged app verbs in the modern menu: **Edit in Notepad** (text-like files), **Edit with Photos** and **Edit with Paint** (images), and **Edit with Clipchamp** (videos and images). The older Windows 10 "Edit with Paint 3D" is legacy.
- shortcut: none.
- mac: A per-UTType editor table (Settings › Editors), with defaults: text/source → TextEdit (or the user's editor, such as BBEdit, CotEditor or VS Code), images → Preview, videos → QuickTime Player (trim) or iMovie if installed. Photos cannot edit an arbitrary file without importing it, so it is not offered. Opening uses `NSWorkspace.open(_:withApplicationAt:configuration:)`.
- design: A single "Edit with <App>" item in the menu (the name comes from the configured editor), plus a separate "Edit" classic verb (CMD-075).
- feasibility: full
- priority: P1

**CMD-208 — Compress to ▸ (ZIP File / 7z File / TAR File / Additional options) and the "Create Archive" wizard**
- windows: 24H2+ (the modern menu, and "Manage file" in newer Insider builds). **ZIP File**, **7z File** and **TAR File** create an archive next to the source (naming as in CMD-102) and enter rename. **Additional options** opens the **Create Archive** wizard: Destination [path] [Browse…]; **Archive format**: 7zip, tar (GNU), tar (POSIX pax interchange), tar (Restricted POSIX pax interchange), tar (POSIX ustar), ZIP; **Compression method** (depends on the format; tar: None, BZIP2, Gzip, xz, Zstandard; 7z: Store, Deflate, BZIP2, LZMA1, LZMA2 (default), PPMd; ZIP: Store, Deflate); **Compression level**; ☐ **Retain symbolic links**; ☐ **Retain hard links** (tar only); [Create]. Before 24H2 there was only "Compress to ZIP file" (22H2) or Send to › Compressed (zipped) folder. The engine is libarchive.
- shortcut: none.
- mac: `/usr/bin/bsdtar` (libarchive, shipped with macOS): `bsdtar -c --format {zip|7zip|gnutar|pax|paxr|ustar} [--gzip|--bzip2|--xz|--zstd] --options "zip:compression=store|deflate,7zip:compression=store|deflate|bzip2|lzma1|lzma2|ppmd,compression-level=N" [-h to follow symlinks, i.e. without "Retain symbolic links"] -f <dest> -C <parent> <items…>`. Check the available filters at runtime (`bsdtar --version`). If zstd or 7zip writing is missing on a given macOS build, fall back to a bundled static libarchive (BSD-2 licence). ZIP via `ditto -c -k --sequesterRsrc --keepParent` when a single item needs Archive Utility compatibility. Option "Exclude macOS metadata (.DS_Store, AppleDouble)" defaults to on. Progress from the entry count.
- design: The context menu "Compress to ▸" (Windows wording) and File › Compress to ▸. The wizard is a Mac sheet with the same fields and labels.
- feasibility: full
- priority: P0 (ZIP), P1 (7z/TAR/wizard)

**CMD-209 — Send to ▸ (mechanics)**
- windows: A classic menu submenu built from the **SendTo folder** (`shell:sendto` = `%APPDATA%\Microsoft\Windows\SendTo`). Its items are shortcuts to folders or apps plus special handlers (`.ZFSendToTarget` = zip, `.DeskLink` = Desktop shortcut, `.MAPIMail` = mail, `.mydocs` = Documents). After them come **dynamic entries for removable, optical and mapped drives**. Holding **Shift** adds the user profile folders. Sending to a folder target performs a drop onto that folder with default drop semantics; sending to an app opens the files with that app. The user can customise it by editing the SendTo folder. The 2026 Insider "Customize menu" can show Send to in the modern menu.
- shortcut: none.
- mac: A `SendToStore` that reads `~/Library/Application Support/MacExplorer/SendTo/` (aliases or symlinks to folders and apps, created with "Customize Send To…", which opens that folder in MacExplorer), plus built-ins (CMD-210ff) and the dynamic volumes from `FileManager.mountedVolumeURLs(… options: [.skipHiddenVolumes])` that are removable, ejectable or remote (`volumeIsRemovableKey`, `volumeIsEjectableKey`, `volumeIsLocalKey`). Folder targets **copy** by default (a safer choice; Setting "Send To folder targets: Copy (default) / Behave like drag and drop"). App targets use `NSWorkspace.open(urls, withApplicationAt:)`.
- design: A context menu submenu in the classic block ("More Options ▸" in the compact style), File › Send To ▸. ⌥ extends it (CMD-192).
- feasibility: full
- priority: P1

**CMD-210 — Send to › Compressed (zipped) folder**
- windows: Creates a zip next to the items (naming as in CMD-102) and enters rename.
- shortcut: none.
- mac/design: CMD-102.
- feasibility: full
- priority: P1

**CMD-211 — Send to › Desktop (create shortcut)**
- windows: Creates a shortcut on the Desktop named `<name> - Shortcut` (German `<name> - Verknüpfung`); for an existing name it becomes `<name> - Shortcut (2)`.
- shortcut: none.
- mac: An alias on `~/Desktop` via `writeBookmarkData`. The naming style is set in Settings: "Windows (name - Shortcut)" (default) or "Mac (name alias)".
- design: Send To ▸ Desktop (create shortcut).
- feasibility: full
- priority: P1

**CMD-212 — Copy as path**
- windows: Windows 11: the modern menu shows **"Copy as path"** with the hint **Ctrl+Shift+C** (the key also works without the menu). Windows 10: only the extended (Shift) classic menu and the ribbon "Copy path". The clipboard text is each full path in **double quotes**, several items joined by **CRLF** (for example `"C:\Users\Me\a.txt"` + CRLF + `"C:\Users\Me\b.txt"`). Network items give UNC paths, and library items give the real filesystem path. Folders get no trailing backslash.
- shortcut: Ctrl+Shift+C → **⌥⌘C** (Finder "Copy as Pathname"; works in both presets) and **⇧⌘C** in the Windows preset (in the Finder preset ⇧⌘C = Go › This Mac/Computer).
- mac: `NSPasteboard.general.clearContents(); setString(joined, forType: .string)`. The format is set in Settings › Copy as Path: **"Quoted (Windows style)"** (default, `"/Users/me/a.txt"`), **"Plain"** (Finder style), **"Shell-escaped"** (`/Users/me/My\ File.txt`, via a POSIX-quote routine), **"File URL"** (`file:///…`), with "Abbreviate home as ~" optional. The separator is LF (`\n`), with an option for CRLF. The ⌥ alternate in the menu is "Copy as Pathname (unquoted)". For SMB volumes there is an extra alternate "Copy as UNC Path" (`\\server\share\…`, derived from `volumeURLForRemountingKey`).
- design: File › Copy as Path, the context menu (compact top level, as in Windows 11), and the address bar menu.
- feasibility: full
- priority: P0

**CMD-213 — Send to › Documents**
- windows: Sends the items to the Documents folder (drop semantics).
- shortcut: none.
- mac: Copies to `~/Documents` (see the CMD-209 setting).
- design: Send To ▸ Documents.
- feasibility: full
- priority: P1

**CMD-214 — Include in library ▸**
- windows: The classic folder menu submenu lists the existing libraries (Camera Roll, Documents, Music, Pictures, Saved Pictures, Videos, user libraries) and **"Create new library"**. Non-indexed network folders are refused ("This network location can't be included because it is not indexed.").
- shortcut: none.
- mac: `LibraryStore.add(folderBookmark, to: library)`. There is no indexing requirement (a Mac improvement; network folders are enumerated live).
- design: The context menu (classic block) "Include in Library ▸".
- feasibility: full (app-level)
- priority: P2

**CMD-215 — Restore previous versions**
- windows: Opens Properties › **Previous Versions**: "Previous versions come from File History or from restore points." A list "File versions"/"Folder versions" (Name, Date modified, Location), buttons **[Open ▾]** (Open, Open in File History) and **[Restore ▾]** (Restore, Restore to…), and the empty state "There are no previous versions available."
- shortcut: none.
- mac: Sources: (1) **NSFileVersion** (`NSFileVersion.otherVersionsOfItem(at:)`) for documents with autosave versions (TextEdit, Pages …). Open = Quick Look of `version.url`, Restore = `version.replaceItem(at:options:)`, Restore to… = copy `version.url`. Full, with no privileges needed. (2) **Time Machine** backups: `tmutil listbackups -m` + `tmutil machinedirectory`; item paths inside the backup volume (`/Volumes/<TM>/<date>.previous/<volume>/<path>` for APFS backups). This **requires Full Disk Access**; restore copies from the backup or runs `tmutil restore`. (3) Local APFS snapshots (`tmutil listlocalsnapshots /`): mounting needs root (`mount_apfs -s`), so it is partial or needs a helper.
- design: Properties › Previous Versions tab (the PROP area) and the context menu "Restore Previous Versions…" (opens that tab).
- feasibility: partial
- priority: P2

**CMD-216 — Send to › Mail recipient**
- windows: Creates a MAPI mail with the attachments (the image resize dialog applies, see CMD-101).
- shortcut: none.
- mac/design: CMD-101.
- feasibility: full
- priority: P2

**CMD-217 — Send to › Fax recipient**
- windows: Windows Fax and Scan.
- shortcut: none.
- mac: Not applicable.
- design: Omit it.
- feasibility: not-applicable
- priority: P2

**CMD-218 — Send to › Bluetooth device**
- windows: Starts the "Bluetooth File Transfer" wizard (pick a device, then send).
- shortcut: none.
- mac: Primary: AirDrop (`NSSharingService(named: .sendViaAirDrop)`), labelled "AirDrop". Secondary: open with `/System/Applications/Utilities/Bluetooth File Exchange.app` if present (OBEX; partial).
- design: Send To ▸ AirDrop, with Bluetooth File Exchange as an ⌥ alternate if the app exists.
- feasibility: partial (Bluetooth OBEX via the legacy utility)
- priority: P2

**CMD-219 — Add to Favorites / Remove from Favorites (files, Windows 11 22H2+)**
- windows: Adds the file to the **Favorites** section of Home (it replaced "Pin to Quick access" for files). Files pinned in Office/OneDrive also appear there.
- shortcut: none.
- mac: `FavoritesStore` (bookmarks), shown in the Home view.
- design: The context menu (compact top level for files), File › Add to Favorites (the title toggles).
- feasibility: full
- priority: P1

**CMD-220 — Send to › Removable / optical / network drives**
- windows: Each connected removable drive (for example "USB Drive (E:)") is a target, and the files are copied to its root. Optical drives go to the burn staging area.
- shortcut: none.
- mac: Copy to the volume root through the FILE engine.
- design: Send To ▸ <Volume name> (with the volume icon).
- feasibility: full
- priority: P1

**CMD-221 — Create shortcut**
- windows: Classic menu. It creates `<name> - Shortcut.lnk` in the same folder, selected and in rename mode. If the folder is not writable (for example a drive in This PC or a protected folder): "Windows can't create a shortcut here. Do you want the shortcut to be placed on the desktop instead?" [Yes] [No]. Several items get one shortcut each.
- shortcut: none (the Alt-drag / Ctrl+Shift-drag gesture does the same) → **⌃⌘A** (Finder "Make Alias").
- mac: Aliases (`bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`) or symlinks per the setting. The writability check uses `FileManager.isWritableFile(atPath:)`, with the Desktop fallback using the same dialog text adapted to Mac. Undoable.
- design: File › Create Shortcut (⌃⌘A), and the context menu (classic block).
- feasibility: full
- priority: P1

**CMD-222 — Give access to ▸ (Remove access / Specific people… / Advanced sharing…)**
- windows: The classic menu (and the Win10 Share tab). Drives show "Advanced sharing…" (the Sharing tab of drive Properties). See CMD-106.
- feasibility: partial
- priority: P2

**CMD-223 — Pin to Start / Unpin from Start**
- windows: Pins folders, drives, libraries, apps and shortcuts to the Start menu.
- shortcut: none.
- mac: Not applicable (macOS 26 "Apps" launcher has no user pinning of folders). The closest analog is **Add to Dock** (CMD-171, partial), which is offered instead under the name "Add to Dock".
- design: Omit "Pin to Start". "Add to Dock" appears for apps and folders (P2).
- feasibility: not-applicable (replaced by Add to Dock, partial)
- priority: P2

**CMD-224 — Pin to taskbar / Unpin from taskbar**
- windows: For executables and shortcuts.
- mac/design: CMD-171 (Add to Dock).
- feasibility: partial
- priority: P2

**CMD-225 — Unpin from Quick access / Remove from Quick access**
- windows: "Unpin from Quick access" removes a pinned folder. "Remove from Quick access" on a **frequent** folder hides it from the frequent list permanently.
- shortcut: none.
- mac: `QuickAccessStore.unpin(url)`; `FrequencyStore.exclude(url)`.
- design: The context menu of Quick access items and Home tiles.
- feasibility: full
- priority: P0

**CMD-226 — Remove from Recent (Home › Recent files)**
- windows: Removes the entry from the Recent list (it does not delete the file).
- shortcut: none. In Home, the Delete key acts on the real file (it moves it to the Recycle Bin), so "Remove from Recent" is available only from the menu. MacExplorer keeps the same split.
- mac: `RecentStore.exclude(url)`. Our own recents are complemented by a Spotlight query `kMDItemLastUsedDate > $time.today(-30)` (like Finder Recents); exclusion only hides the item in MacExplorer.
- design: The context menu in Home › Recent.
- feasibility: full
- priority: P1

**CMD-227 — Scan with Microsoft Defender…**
- windows: The classic menu (files, folders, drives). It runs a Defender custom scan and shows the result in Windows Security ("No current threats").
- shortcut: none.
- mac: There is no public antivirus API (XProtect is not invocable). Offer **"Check Security…"** (P2), a sheet showing: the **quarantine** attribute (`getxattr("com.apple.quarantine")` → agent, date, origin URL; `kMDItemWhereFroms`), the **Gatekeeper assessment** (`/usr/sbin/spctl --assess --type open --context context:primary-signature -vv` for documents, `--type execute` for apps), the **code signature** (`SecStaticCodeCreateWithPath` + `SecStaticCodeCheckValidity` + `SecCodeCopySigningInformation`: Team ID, signing authority, notarization via `spctl` output "source=Notarized Developer ID"), and "Remove quarantine…" (with a warning). If a known scanner CLI exists (ClamAV `clamscan`), a "Scan with ClamAV" button runs it.
- design: The context menu (classic block) "Check Security…".
- feasibility: partial
- priority: P2

**CMD-228 — Share (context menu) / Nearby sharing**
- windows: The Share icon in the modern icon row (files only) opens the share sheet with **Nearby sharing** (Bluetooth/Wi-Fi to nearby PCs).
- mac/design: CMD-007; Nearby sharing → AirDrop.
- feasibility: full
- priority: P1

**CMD-229 — Send to My Phone (Phone Link)**
- windows: 2025: sends the file to the paired Android/iPhone via Phone Link.
- shortcut: none.
- mac: AirDrop to the user's own iPhone covers it (NSSharingService). There is no API to target a specific paired phone, so it is partial.
- design: Covered by Share › AirDrop. There is no separate item.
- feasibility: partial
- priority: P2

**CMD-230 — Print (context menu)**
- windows: The classic menu (files with a print verb). The 2026 Insider build brings Print into the modern menu.
- mac/design: CMD-104.
- feasibility: partial
- priority: P2

**CMD-231 — Set as desktop background (context menu)**
- windows: The modern and classic menu for images.
- mac/design: CMD-020.
- feasibility: partial
- priority: P2

**CMD-232 — Rotate right / Rotate left (context menu)**
- windows: The modern and classic menu for images (and "Manage file ▸" in 2025 Insider builds).
- mac/design: CMD-021.
- feasibility: full
- priority: P1

**CMD-233 — Extract All… (context menu)**
- windows: Zip (and, in 24H2+, 7z, rar, tar and friends).
- mac/design: CMD-022.
- feasibility: full
- priority: P1

**CMD-234 — Mount / Burn disc image (context menu)**
- windows: ISO/IMG/VHD(X).
- mac/design: CMD-026, CMD-173.
- feasibility: full / partial
- priority: P1

**CMD-235 — Run as administrator / Troubleshoot compatibility / Run as different user**
- windows: Executables, shortcuts to executables, and scripts (Run as administrator); "Run as different user" only with Shift.
- mac/design: CMD-172.
- feasibility: not-applicable / partial
- priority: P2

**CMD-236 — Cloud provider items (OneDrive ▸: Always keep on this device / Free up space / View online / Version history / Share / Manage access)**
- windows: OneDrive-synced items show status overlays (cloud = online-only, green check outline = available, solid green = always kept) and menu items. In 2025 Insider builds they sit under the provider's submenu.
- shortcut: none.
- mac: iCloud Drive and File Provider domains (OneDrive, Dropbox, Google Drive and Box on macOS all use File Provider). Status comes from `URLResourceValues.ubiquitousItemDownloadingStatus` (`.notDownloaded` / `.downloaded` / `.current`), `ubiquitousItemIsDownloading`, `ubiquitousItemIsUploading` and `ubiquitousItemHasUnresolvedConflicts`. **"Download Now"** = `FileManager.startDownloadingUbiquitousItem(at:)` (it also works for File Provider items). **"Remove Download"** ("Free up space") = `FileManager.evictUbiquitousItem(at:)`. **"Keep Downloaded"** (pinning, Finder macOS 15+) has no public client API, so it is partial. Provider-specific actions (View online, Version history) are File Provider custom actions that only Finder shows; the fallback is "Show in <Provider> app" (open the provider app) or "Reveal in Finder" so that Finder's menu is available.
- design: The context menu "iCloud ▸" / "<Provider> ▸" submenu with Download Now / Remove Download, and status overlays (the VIEW area).
- feasibility: partial
- priority: P2

**CMD-237 — Always available offline (network files, Offline Files)**
- windows: The classic menu on network shares and mapped drives; it syncs the items to a local cache (the Sync Center).
- shortcut: none.
- mac: Not applicable (macOS has no Offline Files/CSC).
- design: Omit it and document it.
- feasibility: not-applicable
- priority: P2

**CMD-238 — Map network drive… / Disconnect network drive… / Disconnect (context menu)**
- windows: The context menu of This PC, Network, network computers and shares ("Map network drive…"), and of mapped drives ("Disconnect").
- mac/design: CMD-150, CMD-151. The mapped volume menu gets "Disconnect" (= unmount).
- feasibility: partial / full
- priority: P1

**CMD-239 — Drive verbs (Format… / Eject / Turn on BitLocker / Unlock drive / Open AutoPlay… / Open as Portable Device)**
- windows: The context menu of drives (see section 10).
- mac/design: CMD-160 (Format), CMD-027 (Eject), CMD-157 (Encrypt), CMD-161 (AutoPlay). Open as Portable Device (MTP) is not-applicable (ImageCaptureCore `ICDeviceBrowser` covers cameras and iPhones; a PANE/NAV area topic).
- feasibility: partial
- priority: P1 (Eject P0)

**CMD-240 — Customize this folder…**
- windows: The classic background menu opens Properties › **Customize**: "What kind of folder do you want?" **Optimize this folder for:** [General items / Documents / Pictures / Music / Videos], ☐ **Also apply this template to all subfolders**; **Folder pictures**: "Choose a file to show on this folder icon." [Choose File…] [Restore Default]; **Folder icons**: "Change the folder icon. If you change the icon, it will no longer show a preview of the folder's contents." [Change Icon…].
- shortcut: none.
- mac: The template goes to the VIEW area's per-folder settings (with a recursive flag). The folder picture is an app-level thumbnail override (stored in our database, since Finder has no folder pictures). The folder icon is `NSWorkspace.shared.setIcon(image, forFile: path, options: [])`, which writes the `Icon\r` file and the custom-icon Finder flag, so Finder shows it too. Restore Default calls `setIcon(nil, …)`. Icon picking uses the image `NSOpenPanel`, or an SF Symbol rendered to an icon.
- design: Properties › Customize tab, and the background context menu "Customize This Folder…".
- feasibility: full
- priority: P2

**CMD-241 — Refresh**
- windows: The classic background menu "Refresh" (the Windows 11 modern desktop menu also has it; in File Explorer folders it is in the classic block), F5 or Ctrl+R. It re-reads the folder, re-evaluates thumbnails and overlays, and keeps the selection.
- shortcut: F5, Ctrl+R → **⌘R**, **F5**.
- mac: FSEvents keeps views live anyway (FILE/VIEW area). Refresh forces a re-enumeration (`contentsOfDirectory(at:includingPropertiesForKeys:)`), invalidates the thumbnail cache entries for the folder, and restores the selection by URL.
- design: View › Refresh (⌘R), and the background context menu "Refresh" (top level in MacExplorer, because Mac users lack a visible refresh button).
- feasibility: full
- priority: P0

**CMD-242 — Background menu: Paste / Paste shortcut / Undo <action> / Redo <action>**
- windows: Classic background block: "Paste", "Paste shortcut", "Undo Rename  Ctrl+Z", "Redo …  Ctrl+Y". In the modern background menu, Paste appears when the clipboard holds files, and Undo/Redo appear with the action name.
- mac/design: CMD-005, CMD-065, CMD-013.
- feasibility: full
- priority: P0

**CMD-243 — Background menu: New ▸**
- windows: See CMD-002 (Folder, Shortcut, types).
- feasibility: full
- priority: P0

**CMD-244 — Background menu: View ▸ / Sort by ▸ / Group by ▸**
- windows: The same items as the command bar View/Sort menus. "Group by ▸" includes **(None)** and **More…** (Choose Details); Sort by ▸ includes **Ascending / Descending** and **More…**.
- mac/design: CMD-010, CMD-009, CMD-125, CMD-286.
- feasibility: full
- priority: P0

**CMD-245 — Properties (context menu)**
- windows: Always the last item (Alt+Enter). With nothing selected (background) it shows the folder's properties.
- mac/design: CMD-016. The position is configurable (CMD-194).
- feasibility: full
- priority: P0

**CMD-246 — Icon row commands (Cut / Copy / Paste / Rename / Share / Delete)**
- windows: The Windows 11 modern menu shows these as icons (Paste only when the target is a folder or background, Share only for files). Hover tooltips carry shortcuts. From Aug 2026 they can be shown as text.
- mac/design: CMD-003 to CMD-008. In MacExplorer they are text items by default, with an optional icon row (CMD-190).
- feasibility: full
- priority: P0

**CMD-247 — Empty Recycle Bin (context menu of the Recycle Bin)**
- windows: On the Recycle Bin icon (desktop, navigation pane, This PC) and on the Recycle Bin background.
- mac/design: CMD-023.
- feasibility: full / partial
- priority: P0

**CMD-248 — Restore (context menu of items in the Recycle Bin)**
- windows: Restores the selected items to their original location.
- mac/design: CMD-024.
- feasibility: partial
- priority: P0

**CMD-249 — AI actions ▸ / Ask Copilot (context menu)**
- mac/design: CMD-030.
- feasibility: partial
- priority: P2

**CMD-250 — Open in Terminal (context menu)**
- mac/design: CMD-028.
- feasibility: full
- priority: P1

**CMD-251 — Edit (classic verb)**
- mac/design: CMD-075.
- feasibility: full
- priority: P2

**CMD-252 — Preview (legacy image verb)**
- windows: Windows 7/8 era: "Preview" opened Windows Photo Viewer. It is still present where Photo Viewer associations exist.
- shortcut: none → **Space** (Quick Look).
- mac: `QLPreviewPanel.shared().makeKeyAndOrderFront(nil)` with our `QLPreviewPanelDataSource`/`Delegate` (the PANE area).
- design: The context menu "Quick Look "<name>"" (Finder wording) and File › Quick Look (Space; also ⌘Y is Redo in the Windows preset, so Quick Look stays on Space).
- feasibility: full
- priority: P0

**CMD-253 — Install verbs (fonts, certificates, packages, drivers)**
- windows: Font files: **Install**, **Install for all users** (admin), and in Win11 "Show more options › Install". `.inf`: Install. `.msi`: Install / Repair / Uninstall. `.cer/.crt`: Install Certificate. `.msix/.appx`: Install (App Installer).
- shortcut: none.
- mac: Fonts: copy to `~/Library/Fonts` ("Install") or to `/Library/Fonts` ("Install for All Users", needs admin via the helper or an Apple Events-free privileged copy), or register with `CTFontManagerRegisterFontURLs(_:.persistent, true)`. First validate with `CTFontManagerCreateFontDescriptorsFromURL`. `.pkg/.mpkg`: open with Installer.app. Certificates (`.cer/.crt/.p12/.pem`): open with Keychain Access (`NSWorkspace.open`), which shows its import UI. `.mobileconfig`: open, which hands it to System Settings. msi/inf/msix are not-applicable.
- design: The context menu "Install Font" / "Install Font for All Users…" and "Open with Installer".
- feasibility: partial
- priority: P2

**CMD-254 — Script verbs (Run with PowerShell, Edit, Merge (.reg), Open with Code, Git Bash Here)**
- windows: `.ps1` → "Run with PowerShell"; `.bat/.cmd` → Open, Edit, Print, Run as administrator; `.reg` → Merge; third parties add "Open with Code" and "Git Bash Here".
- shortcut: none.
- mac: `.sh/.zsh/.command/.tool` → **"Run in Terminal"** (for `.command`, `NSWorkspace.open` runs it in Terminal; for others `open -a Terminal <script>` after checking the executable bit, or `Terminal` + `zsh <script>`). Warn if the script is quarantined. "Open with Code" and similar come from Custom Actions (CMD-195). `.reg` is not-applicable.
- design: The context menu for scripts.
- feasibility: partial
- priority: P2

**CMD-255 — Media verbs (Play, Add to play queue, Play with Media Player, Add to Media Player play queue)**
- mac/design: CMD-148/149.
- feasibility: partial
- priority: P2

**CMD-256 — "Show more options" item (itself)**
- mac/design: CMD-191. The compact style's "More Options ▸" submenu.
- feasibility: full
- priority: P0

**CMD-257 — Mac-native context menu additions (not in Windows, expected by Mac users)**
- windows: n/a (Windows has partial analogs: the Preview pane and Properties).
- shortcut: Quick Look Space, Duplicate ⌘D, Make Alias ⌃⌘A, Get Info ⌘I.
- mac: **Quick Look "<name>"** (Space); **Tags** (a color tag row using a custom `NSMenuItem.view`, reading and writing `URLResourceValues.tagNames`; plus "Tags…" for the editor); **Duplicate** (`name - Copy` Windows naming, see CMD-374); **Show in Finder** (it must target Finder explicitly, because `NSWorkspace.activateFileViewerSelecting` may route to MacExplorer once it is the default file viewer: send Finder the `reveal` Apple Event, or run `/usr/bin/open -R -b com.apple.finder <path>`); **Show Package Contents** (bundles); **Quick Actions ▸** (CMD-195); **Services ▸** (the system services for file URLs via `NSServicesMenuRequestor`); **Import from iPhone ▸** (Continuity Camera, background menu); **Convert Image…** and **Create PDF** (ImageIO/PDFKit, Finder Quick Action parity, P2).
- design: Mac additions go in their own separator group, which can be hidden in Settings › Context Menu ("Show Mac additions").
- feasibility: full
- priority: P1

### 10. Context menus per target (Windows 11 24H2/25H2 modern menu, classic menu, Mac proposal)

Notation: `[icons: …]` = the Windows 11 icon row; `|` = separator; `▸` = submenu; *(cond)* = shown only when the condition holds. The Mac proposal shows the **Compact** style (CMD-190). The "More Options ▸" submenu contains the classic-only items. App extensions (7-Zip, VS Code, OneDrive …) are left out of the Windows lists unless they are built into Windows.

**CMD-270 — Single file (for example `.txt`, `.docx`, `.pdf`)**
- windows (modern): `[icons: Cut, Copy, Rename, Share, Delete]` · **Open** (Enter) · Open with ▸ · *(text)* Edit in Notepad · *(2025)* Ask Copilot · *(eligible types)* AI actions ▸ · Add to Favorites · Compress to ▸ (ZIP File, 7z File, TAR File, Additional options) · Copy as path (Ctrl+Shift+C) · Properties (Alt+Enter) | *(OneDrive)* OneDrive ▸ | Show more options (Shift+F10). The 2025 grouped variant moves Compress to and Copy as path into **Manage file ▸**, and the 2026 variant adds optional Send to, Create shortcut and Print.
- windows (classic): **Open** · Print · Edit | Open with ▸ | Share | Scan with Microsoft Defender… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: see the individual commands.
- mac: `ContextMenuBuilder` target kind `.file(UTType)`.
- design (Mac compact): **Open** · Open With ▸ · Edit with <Editor> *(if configured)* · Quick Look "<name>" | Cut · Copy · Rename · Duplicate | Share ▸ · Compress to ▸ · Copy as Path · Add to Favorites | *(AI)* Intelligence ▸ | Tags row · Tags… | Quick Actions ▸ | More Options ▸ (Print…, Send To ▸, Create Shortcut, Give Access To ▸, Restore Previous Versions…, Check Security…, Show in Finder) | Move to Recycle Bin | **Properties**.
- feasibility: full
- priority: P0

**CMD-271 — Multiple files**
- windows: The same menu with these differences. **Open** opens every item (it is hidden above 15 items, see CMD-196). **Open with** is available only if all files share a type. **Rename** renames all as `Base (n)`. **Compress to** creates one archive named after the right-clicked item. **Properties** shows combined properties. **Set as desktop background** (images) creates a slideshow. **Share** takes all the files. **Copy as path** copies all paths (CRLF). Mixed files and folders: the folder-only verbs are hidden.
- shortcut: n/a
- mac: The builder evaluates the conditions across the selection (the intersection of capabilities).
- design: As CMD-270, with count-aware titles ("Open 5 Items", "Compress 5 Items to ▸", "Move 5 Items to Recycle Bin"). Finder convention.
- feasibility: full
- priority: P0

**CMD-272 — Folder**
- windows (modern): `[icons: Cut, Copy, Rename, Delete]` (no Share for folders) · **Open** · Open in new tab · Open in new window · Pin to Quick access · Pin to Start · Compress to ▸ · Copy as path · Properties | Open in Terminal | Show more options.
- windows (classic): **Open** · Open in new window · *(tabs)* Open in new tab · Pin to Quick access · Open in Terminal | Scan with Microsoft Defender… | Give access to ▸ | Restore previous versions · Include in library ▸ · Pin to Start | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: see the individual commands.
- mac: Target kind `.folder`.
- design (Mac compact): **Open** · Open in New Tab · Open in New Window | Cut · Copy · Paste Into Folder *(if the clipboard holds files)* · Rename · Duplicate | Pin to Quick Access · Share ▸ · Compress to ▸ · Copy as Path | Open in Terminal | Tags row | Quick Actions ▸ | More Options ▸ (Send To ▸, Create Shortcut, Include in Library ▸, Give Access To ▸, Restore Previous Versions…, Customize This Folder…, Show in Finder) | Move to Recycle Bin | **Properties**. Paste into a folder via its context menu is a Windows feature (the classic menu shows "Paste" on folders when the clipboard holds files); keep it.
- feasibility: full
- priority: P0

**CMD-273 — Folder background (empty area of a folder view)**
- windows (modern): *(clipboard has files)* `[icons: Paste]` · View ▸ · Sort by ▸ · Group by ▸ | *(undo available)* Undo <action> (Ctrl+Z) · *(redo)* Redo <action> (Ctrl+Y) | New ▸ | Properties | Open in Terminal | Show more options.
- windows (classic): View ▸ · Sort by ▸ · Group by ▸ · Refresh | Customize this folder… | Paste · Paste shortcut · Undo <action> (Ctrl+Z) | Open in Terminal | Give access to ▸ | New ▸ | Properties.
- shortcut: see the individual commands.
- mac: Target kind `.background(folderURL)`. Invoked on a right-click in empty space (`collectionView.indexPathForItem(at:) == nil`); this also clears the selection, as in Windows.
- design (Mac): View ▸ · Sort By ▸ · Group By ▸ · Refresh | Paste · Paste Shortcut · Move Item Here *(⌥)* | Undo <action> · Redo <action> | New ▸ · New Folder | Open in Terminal | Import from iPhone ▸ *(Continuity)* | Customize This Folder… · Show View Options (⌘J) | Properties.
- feasibility: full
- priority: P0

**CMD-274 — Drive / volume (internal, in This PC and the navigation pane)**
- windows (modern): the icon row shows only the applicable icons (Copy, and Rename for the volume label) · **Open** · Open in new tab · Open in new window · Pin to Quick access · Pin to Start · *(non-system drive)* Format… · Properties | Open in Terminal | Show more options.
- windows (classic): **Open** · Open in new window · Pin to Quick access · *(supported)* Turn on BitLocker / Manage BitLocker · Open as Portable Device | Scan with Microsoft Defender… | Give access to ▸ (Advanced sharing…) | Restore previous versions · Include in library ▸ · Pin to Start | Format… | Copy | Create shortcut · Rename | Properties.
- shortcut: F2 renames the label.
- mac: Target kind `.volume(URL)` with `URLResourceValues`: `volumeIsRootFileSystem`, `volumeIsInternal`, `volumeIsEjectable`, `volumeIsRemovable`, `volumeIsReadOnly`, `volumeSupportsRenaming` (`volumeSupportsRenamingKey`), `volumeLocalizedFormatDescription`, and the BSD name from `DADiskCreateFromVolumePath`.
- design (Mac): **Open** · Open in New Tab · Open in New Window | Pin to Quick Access | Rename… *(if volumeSupportsRenaming)* | *(not the boot volume)* Format… · *(APFS external)* Encrypt "<name>"… · Check for Errors… (First Aid, `diskutil verifyVolume`) | *(ejectable)* Eject "<name>" (⌘E) | Open in Terminal | Copy as Path · Create Shortcut on Desktop | **Properties**. The boot volume ("Macintosh HD") offers no Format/Eject.
- feasibility: full (BitLocker, Portable Device: partial / not-applicable, see CMD-157, CMD-239)
- priority: P0

**CMD-275 — Removable drive (USB stick, SD card, external disk) / optical drive**
- windows: As CMD-274 plus **Eject** (modern and classic), **Open AutoPlay…** (classic), BitLocker To Go ("Turn on BitLocker"), and for optical drives "Eject", "Erase this disc" and "Burn to disc".
- shortcut: none.
- mac: As CMD-274 with `volumeIsEjectable`/`volumeIsRemovable`. Optical: DiscRecording (CMD-163).
- design (Mac): As CMD-274 plus Eject (bold position after Open, as in Finder's sidebar habit), Open AutoPlay…, and Format… (the Windows Format dialog).
- feasibility: full (AutoPlay/burn: partial)
- priority: P0

**CMD-276 — Network location (mapped drive, network share, network computer, Network root)**
- windows: **Mapped drive**: Open · Open in new tab · Open in new window · Pin to Quick access · Disconnect · Pin to Start · Properties | Show more options (classic adds: Always available offline, Restore previous versions, Include in library, Copy, Create shortcut, Rename). **Network share folder** (`\\server\share`): Open · Open in new window · **Map network drive…** · Always available offline · Pin to Quick access · Copy as path · Properties. **Network computer** (`\\server`): Open · Open in new window · **Map network drive…** · Pin to Quick access · Pin to Start · Create shortcut · Properties. **Network (root)**: Map network drive… · Disconnect network drive… · Open in new tab · Open in new window · Pin to Quick access · Properties (→ Network and Sharing Center).
- shortcut: none.
- mac: Mounted SMB/AFP/NFS/WebDAV volumes (`volumeIsLocal == false`, `volumeURLForRemountingKey`), Bonjour hosts (`NWBrowser` results) and saved network locations.
- design (Mac): **Mounted share**: Open · Open in New Tab/Window · Pin to Quick Access | Map Network Drive (Reconnect at Login) *(toggle)* | Copy Address (`smb://…`) · Copy as UNC Path | Disconnect | Properties. **Host**: Open (browse shares) · Connect As… (`kNAUIOptionForceUI`) · Map Network Drive… · Screen Sharing *(if `_rfb._tcp`)* · Open Device Webpage *(if `_http._tcp`)* · Properties. **Network root**: Connect to Server… (⌘K) · Map Network Drive… · Disconnect Network Drive… · Network Settings….
- feasibility: partial (see CMD-150ff)
- priority: P1

**CMD-277 — Shortcut (`.lnk`, Finder alias, symlink)**
- windows (modern): `[icons: Cut, Copy, Rename, Share, Delete]` (Share is offered when the target is a file) · **Open** · **Open file location** · *(target exe)* Run as administrator · Pin to Start · Copy as path · Properties (the Shortcut tab: Target, Start in, Shortcut key, Run (Normal window / Minimized / Maximized), Comment, [Open File Location] [Change Icon…] [Advanced…]) | Show more options.
- windows (classic): **Open** · Open file location · Run as administrator · Troubleshoot compatibility · Pin to Start · Pin to taskbar | Scan… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: none.
- mac: `URLResourceValues.isAliasFile`, `isSymbolicLink`. Resolve for Open. A broken alias shows "Fix Alias…" (`NSOpenPanel` to pick a new target, then rewrite the bookmark).
- design (Mac): **Open** · Open File Location (⌥⌘R) · *(broken)* Fix Alias… | Cut · Copy · Rename · Duplicate | … | Properties (the Shortcut tab: Target (read-only path + [Change Target…]), [Open File Location], [Change Icon…]; "Start in", "Shortcut key" and "Run" are not-applicable for aliases).
- feasibility: full (.lnk from Windows volumes: partial)
- priority: P1

**CMD-278 — Executable (`.exe`) / Mac application bundle / script**
- windows (modern): **Open** · **Run as administrator** · Pin to Start · Pin to taskbar · Compress to ▸ · Copy as path · Properties (Compatibility tab, Digital Signatures tab, Details) | Show more options (Troubleshoot compatibility, Run as different user (Shift), Scan…, Give access to ▸, Send to ▸ …).
- windows (classic): **Open** · Run as administrator · Troubleshoot compatibility · Pin to Start | Scan… | Give access to ▸ | Pin to taskbar · Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: none.
- mac: `.app` bundles (`isApplicationKey`), Unix executables (`isExecutableKey` + `UTType.unixExecutable`), and scripts (`UTType.shellScript`, `.pythonScript` …).
- design (Mac): **App**: **Open** · Show Package Contents · *(universal, Apple Silicon)* Open using Rosetta (P2, see CMD-172) · Add to Dock (P2) | Cut · Copy · Rename · Duplicate | Compress to ▸ · Copy as Path | Check Security… (signature/notarization) | Move to Recycle Bin (uninstall) | Properties. **Script/CLI**: Run in Terminal · Run in Terminal as Administrator (sudo in Terminal) · Edit with <Editor> · ….
- feasibility: partial (elevation, compatibility: not-applicable)
- priority: P1

**CMD-279 — Image file (`.jpg`, `.png`, `.heic`, …)**
- windows (modern, 24H2/25H2): `[icons]` · **Open** · Open with ▸ (Photos, Paint, Snipping Tool, …) · Edit with Photos · Edit with Paint · Edit with Clipchamp · *(2025)* Ask Copilot · AI actions ▸ (Visual search with Bing, Blur background with Photos, Erase objects with Photos, Remove background with Paint) · **Set as desktop background** · **Rotate right** · **Rotate left** · Add to Favorites · Compress to ▸ · Copy as path · Properties (the Details tab: Dimensions, Resolution, Camera, GPS …) | Show more options. The 2025 grouped variant has **Manage file ▸** (Compress to, Copy as path, Rotate right, Rotate left, Set as desktop background).
- windows (classic): **Open** · Set as desktop background · Edit · Print · Rotate right · Rotate left | Cast to Device ▸ | Open with ▸ | Scan… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: none.
- mac: `UTType.image` conformance; rotation/wallpaper per CMD-020/021; AI per CMD-030.
- design (Mac): **Open** · Open With ▸ · Edit with Preview · Quick Look | Rotate Left · Rotate Right · Set as Desktop Picture | Intelligence ▸ (Remove Background, Blur Background, Look Up) | Convert Image… · Create PDF | … standard block … | Properties.
- feasibility: full (AI partial, wallpaper partial)
- priority: P1

**CMD-280 — Zip archive (and, in 24H2+, `.7z/.rar/.tar*`)**
- windows (modern): `[icons]` · **Open** (browses into the archive like a folder) · Open in new tab · Open in new window *(zip is a "Compressed (zipped) Folder")* · **Extract All…** · Open with ▸ · Pin to Start · Compress to ▸ · Copy as path · Properties | Show more options.
- windows (classic): **Open** · Open in new window · **Extract All…** · Open with ▸ · Pin to Start | Scan… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: none.
- mac: The ARCH area (listing via `bsdtar -tvf`, extraction via `ditto`/`bsdtar`).
- design (Mac): **Open** (browse inside, as in Windows) · Open in New Tab · Extract All… · Extract Here (bonus) · Extract To ▸ | Open With ▸ (Archive Utility, …) | … | Properties.
- feasibility: full
- priority: P1

**CMD-281 — Navigation pane background (empty area of the tree)**
- windows: Checkable items: **Show libraries**, **Show all folders**, **Expand to open folder** (the same as Folder Options › Navigation pane). Windows 11 builds that hide Gallery or Home need the registry; there is no menu toggle for them.
- shortcut: Ctrl+Shift+E runs "expand to current folder" once (CMD-316).
- mac: `NSOutlineView` `menu(for:)` when the row is -1.
- design (Mac): Show Libraries · Show All Folders · Expand to Open Folder | Show Home · Show Gallery · Show Network · Show Recycle Bin (MacExplorer adds visibility toggles for each root, like Finder's Sidebar settings) | Customize Navigation Pane… (opens Settings).
- feasibility: full
- priority: P1

**CMD-282 — Disk image (`.iso`, `.img`, `.vhd`, `.vhdx`; Mac `.dmg`, `.sparsebundle`)**
- windows (modern): **Mount** (bold, the default for ISO) · Open with ▸ · Compress to ▸ · Copy as path · Properties | Show more options.
- windows (classic): **Mount** · Burn disc image · Open with ▸ | Scan… | Give access to ▸ | Restore previous versions | Send to ▸ | Cut · Copy | Create shortcut · Delete · Rename | Properties.
- shortcut: none.
- mac: `hdiutil attach` / `hdiutil burn` / `hdiutil verify`. VHD/VHDX are not-applicable (they are shown with a disabled Mount and the tooltip "macOS cannot mount VHD images").
- design (Mac): **Mount** (bold) · Open With ▸ · Verify · Burn Disc Image… *(burner present)* | … | Properties.
- feasibility: full (VHD: not-applicable)
- priority: P1

**CMD-283 — Recycle Bin (the Recycle Bin object in the navigation pane, on Home, or in This PC)**
- windows (modern): **Open** · Open in new tab · Open in new window · Pin to Quick access · Pin to Start · **Empty Recycle Bin** · Properties | Show more options.
- windows (classic): **Open** · Pin to Quick access · **Empty Recycle Bin** · Pin to Start | Create shortcut | Rename | Properties.
- shortcut: none.
- mac: A virtual location aggregating `~/.Trash` and `/Volumes/*/.Trashes/<uid>`.
- design (Mac): **Open** · Open in New Tab · Open in New Window · Pin to Quick Access | Empty Recycle Bin… (⇧⌘⌫) | Properties (the Recycle Bin settings pane).
- feasibility: full (FDA required for listing, see CMD-023)
- priority: P0

**CMD-284 — Items in the Recycle Bin**
- windows (modern): `[icons: Cut, Delete]` · **Restore** · Properties | Show more options. Classic: **Restore** | Cut | Delete | Properties. **Double-click shows Properties** (files in the bin cannot be opened; Properties shows Origin, Date Deleted, Size). Delete here = permanent (with confirmation). Cut + Paste elsewhere = restore to a chosen location. The Details columns are **Name, Original Location, Date Deleted, Size, Item type, Date modified**.
- shortcut: Delete (in the bin: permanent delete with confirmation) → Windows preset: **⌦ / ⌘⌫ = Delete Permanently…** (with confirmation), and **Restore** has no default key. Finder-compatible preset: ⌘⌫ = Restore (Finder "Put Back"), ⌥⌘⌫ = Delete Immediately.
- mac: The original location comes from CMD-024. Properties shows "Original location" and "Date deleted" (Finder does not track the deletion date; use our index or the file's `kMDItemDateAdded` of the trashed item, i.e. `addedToDirectoryDateKey`, as a good approximation).
- design (Mac): **Restore** · Restore To… | Quick Look | Cut | Delete Permanently… | Properties. Double-click = Properties (Windows) by default, with a setting to open with Quick Look instead.
- feasibility: partial (the original location for Finder-trashed items)
- priority: P0

**CMD-285 — Column headers (Details view)**
- windows: Right-click a column header: **Size column to fit** · **Size all columns to fit** | a checkable list of the most relevant columns for the folder type (for example Name (always on, disabled), Date modified, Type, Size, Date created, Authors, Tags, Title…) | **More…** (opens Choose Details, CMD-286). Header interactions: click = sort by that column (a second click reverses; the sort arrow is shown at the top of the header), drag = reorder, drag the divider = resize, double-click the divider = size to fit, and hover shows the ▾ **filter dropdown** (CMD-292).
- shortcut: Ctrl+Plus = size all columns to fit → **⌃=**.
- mac: `NSTableView.headerView.menu` built dynamically, `NSTableColumn.isHidden`, `sizeToFit`, and `tableView(_:sortDescriptorsDidChange:)`. The column set per folder template belongs to the VIEW area.
- design (Mac): Size Column to Fit · Size All Columns to Fit | columns ✓ | More… | Reset Columns to Default (Mac bonus).
- feasibility: full
- priority: P0

**CMD-286 — "Choose Details" dialog**
- windows: Title **"Choose Details"**, text "Select the details you want to display for the files in this folder.", a **Details:** checklist of **all** properties (about 300), [Move Up] [Move Down] [Show] [Hide], "Width of selected column (in pixels): [ ]", [OK] [Cancel].
- shortcut: none.
- mac: A sheet listing all supported columns: filesystem keys plus Spotlight attributes (`kMDItemAuthors`, `kMDItemTitle`, `kMDItemPixelWidth/Height`, `kMDItemDurationSeconds`, `kMDItemAlbum`, `kMDItemComposer`, `kMDItemCodecs`, `kMDItemVersion`, `kMDItemWhereFroms`, `kMDItemKeywords`, `kMDItemFNumber`, `kMDItemExposureTimeSeconds` …), from the VIEW area's column catalogue. A search field (Mac bonus), Move Up/Down (or drag), Show/Hide (checkbox), and a width field in points.
- design: The Windows layout with Mac controls.
- feasibility: full
- priority: P1

**CMD-287 — Navigation pane items**
- windows: **Home**: Open in new tab · Open in new window. **Gallery**: Open in new tab · Open in new window. **Quick access pinned folder**: Open · Open in new tab · Open in new window · **Unpin from Quick access** · Pin to Start · Copy as path · Properties · Open in Terminal | Show more options (pins can be reordered by drag). **This PC**: Open in new tab · Open in new window · Pin to Quick access · Pin to Start · **Map network drive…** · **Disconnect network drive…** · **Add a network location** · Properties (→ Settings › System › About) | Show more options (Manage). **Network**: Map network drive… · Disconnect network drive… · Open in new tab/window · Pin to Quick access · Properties. **Libraries** root: New ▸ Library; a library item: Open · Open in new tab/window · **Don't show in navigation pane** · Set save location ▸ · Optimize library for ▸ · Properties. **OneDrive**: Open · Settings · View online · Always keep on this device · Free up space · Properties. **Drives**: as CMD-274/275. **Recycle Bin** (if shown): as CMD-283.
- shortcut: none.
- mac: Each sidebar node type has a `MenuSpec`.
- design: Mirrors Windows with the Mac wording from section 16.
- feasibility: full (OneDrive: partial)
- priority: P0

**CMD-288 — Address bar and breadcrumb segments**
- windows: Right-click a **breadcrumb segment** (it acts on that folder) or the empty bar (it acts on the current folder): **Copy address** (puts the *folder item* on the clipboard, so pasting in Explorer copies the folder, and pasting in a text field gives its path), **Copy address as text** (path only), **Edit address** (Ctrl+L). Windows 10 adds **Delete history**. Other interactions: the **› chevron** after a segment opens a dropdown of that folder's subfolders; the **leftmost chevron/icon** shows the hidden (collapsed) ancestors and root locations; the **▾ at the right end** (or F4) shows typed-path history; **drag-and-drop onto a segment** moves or copies into that folder (it regressed in 23H2 and was restored in 2024); **middle-click a segment** opens it in a new tab (Aug 2026); and from Aug 2026 paths with quotes and double backslashes are accepted.
- shortcut: Ctrl+L / Alt+D / F4 → **⌘L** (Edit Address), **⇧⌘G** (Go to Folder, which focuses the same field), **F4** (history dropdown).
- mac: A custom breadcrumb view (NAV area). Its `menu(for:)` gives: **Copy Address** (`writeObjects([folderURL as NSURL])` + a string, so ⌘V in a file view copies the folder and in a text field pastes the path), **Copy Address as Text** (plain path, or quoted per the CMD-212 setting), **Edit Address** (⌘L), and Mac bonuses **Open in New Tab**, **Open in New Window**, **Open in Terminal**, **Show in Finder**, **Clear History**. Drop target per segment via `NSDraggingDestination` with spring-loading (CMD-406).
- design: Every segment is a drop target and has a context menu.
- feasibility: full
- priority: P0

**CMD-289 — Tabs**
- windows: Right-click a tab: **Close tab** · **Close other tabs** · **Close tabs to the right** · **Duplicate tab** (build 22631.3958+). The **+** button creates a new tab (at Home, or at the "Open File Explorer to" location). Tabs can be dragged to reorder, dragged out to create a new window, and dragged into another window to merge. Hovering a dragged file over a tab switches to it. **Middle-click** on a tab closes it. Overflow shows scroll arrows.
- shortcut: Ctrl+T, Ctrl+W, Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+1…9 (CMD-317ff).
- mac: A custom tab strip (TABS area) or native `NSWindow` tabbing. Native tabbing gives "Close Tab", "Close Other Tabs" and "Move Tab to New Window" for free, and the TABS area makes the final decision.
- design (Mac): New Tab · Duplicate Tab | Close Tab · Close Other Tabs · Close Tabs to the Right | Move Tab to New Window | Copy Address · Pin to Quick Access | Reopen Closed Tab (⇧⌘T; a Mac bonus, since Windows lacks it).
- feasibility: full
- priority: P0

**CMD-290 — Group headers (grouped views)**
- windows: Clicking a group header **selects all items in the group**. The chevron collapses or expands the group. Right-click a group header: **Collapse group** / **Expand group**, **Collapse all groups**, **Expand all groups**. The keyboard can focus a header: ← collapses, → expands.
- shortcut: ← / → on a focused header → the same; Mac bonus ⌥-click on a chevron = all groups (Finder/NSOutlineView convention).
- mac: `NSCollectionView` section headers with a disclosure button (VIEW area), or `NSTableView` group rows.
- design (Mac): Collapse Group · Collapse All Groups · Expand All Groups | Select All in Group | Group By ▸.
- feasibility: full
- priority: P1

**CMD-291 — Home items (Quick access tiles, Favorites, Recent, Recommended) and section headers**
- windows: **Recent file**: Open · Open with ▸ · **Open file location** · **Remove from Recent** · **Add to Favorites** · Share · Copy as path · Properties | Show more options. **Favorite**: … · **Remove from Favorites**. **Quick access tile (pinned)**: Open · Open in new tab/window · **Unpin from Quick access** · …. **Frequent folder**: **Pin to Quick access** · **Remove from Quick access**. **Recommended** (24H2+/25H2, business and consumer): Open · Open file location · Remove. Section headers collapse (the state persists from Aug 2026).
- shortcut: none.
- mac: HomeView data sources (NAV/HOME area).
- design: Mirrors Windows.
- feasibility: full
- priority: P1

**CMD-292 — Column header filter dropdown (Details view)**
- windows: Hovering a column header shows ▾. The dropdown lists **checkbox buckets**: Name "0 – 9", "A – H", "I – P", "Q – Z"; Date columns a **calendar** (select a date or range) plus buckets such as "A long time ago", "Earlier this year", "Last week", "Earlier this week", "Yesterday", "Today"; Size "Empty (0 KB)" … "Gigantic (> 4 GB)"; Type one entry per type. A filtered column shows a ✓ in its header, and the filter also appears in the search box and address bar (Win10: as a search-style crumb).
- shortcut: none.
- mac: A custom `NSTableHeaderCell` with a hover ▾ button → `NSMenu` with checkbox items (`state`), plus an embedded `NSDatePicker` in a menu item view for dates. The resulting predicate combines with the search (VIEW/SRCH area).
- design: The header ▾ appears on hover, as in Windows.
- feasibility: full
- priority: P2

**CMD-293 — Search result items**
- windows: The file/folder menu plus **Open file location** (files) / **Open folder location** (folders). The Folder column shows the parent path.
- shortcut: none.
- mac/design: CMD-206 plus the standard menus.
- feasibility: full
- priority: P1

**CMD-294 — Items inside a zip (browsing a Compressed Folder)**
- windows: Open (extracts to a temp folder and opens), **Extract** (Compressed Folder Tools "Extract To"), Cut, Copy, Delete (rewrites the archive), Rename (supported by the classic zip folder handler for entries), Properties. Pasting into the zip adds files.
- shortcut: none.
- mac: The ARCH area. Copy/drag-out use `NSFilePromiseProvider` (extract on drop/paste). Delete and add rewrite the archive via `bsdtar`/`zip` (P2).
- design (Mac): Open · Quick Look · Extract To ▸ | Copy | Delete from Archive… | Properties.
- feasibility: partial (in-archive editing P2)
- priority: P1

**CMD-295 — Window title bar / tab strip empty area and toolbar background**
- windows: Right-clicking the title bar or empty tab-strip area shows the **system window menu** (Restore, Move, Size, Minimize, Maximize, Close). Double-click maximizes or restores.
- shortcut: Alt+Space → n/a.
- mac: The system handles it (a double-click on the title bar zooms or minimizes per System Settings). Right-clicking the toolbar gives the native toolbar menu (Icon and Text, Icon Only, Text Only, Customize Toolbar…).
- design: Native behaviour. Double-click on the empty tab strip opens a new tab (Safari/Finder convention, Mac bonus).
- feasibility: not-applicable (the system window menu) / full (the toolbar menu)
- priority: P2

### 11. Keyboard shortcuts: official Microsoft list, "File Explorer keyboard shortcuts" (every row)

The wording in the *windows* column is Microsoft's (support.microsoft.com, "Keyboard shortcuts in Windows", section "File Explorer keyboard shortcuts"), with clarifications in brackets. In the *mac* column, "list" means the file list (collection/table view) has focus; ⌫ and ↩ act only when no text field is being edited.

| id | name | windows | shortcut (Win → Mac) | mac | design / conflicts | feasibility | priority |
|---|---|---|---|---|---|---|---|
| CMD-300 | Focus address bar (Alt+D) | "Select the address bar." (it selects the full path text for editing) | Alt+D → **⌘L**, also **⇧⌘G** | Switch the breadcrumb to edit mode, `selectText(nil)` | ⌥D would type "∂" (Option-letter shortcuts break text input), so it is not used. ⌘L is the Safari convention. | full | P0 |
| CMD-301 | Properties (Alt+Enter) | "Display properties for the selected item." | Alt+Enter → **⌘I**, **⌥↩** | PROP window | ⌘I = Finder Get Info (no conflict) | full | P0 |
| CMD-302 | Back (Alt+Left / Backspace) | "Navigate to the previous folder." | Alt+← / Backspace → **⌘[**, **⌘←** (list), **⌫** (list, Windows preset) | `NavigationHistory.back()` | ⌥← is word navigation in text, so it is not used. Plain ⌫ is harmless in Finder, so there is no conflict. | full | P0 |
| CMD-303 | Create shortcut by drag (Alt+drag) | "Create a shortcut to the original file in that location." | Alt+drag → **⌥⌘-drag** | Drop handler maps `NSDragOperation.link` to alias creation | Finder convention (⌥⌘-drag = Make Alias) | full | P1 |
| CMD-304 | Preview pane (Alt+P) | "Show or hide the preview pane." | Alt+P → **⇧⌘P** | Toggle the preview `NSSplitViewItem` | ⇧⌘P = Finder "Show Preview" (same meaning) | full | P0 |
| CMD-305 | Forward (Alt+Right) | "View the next folder." | Alt+→ → **⌘]**, **⌘→** (list) | `NavigationHistory.forward()` | Finder/Safari convention | full | P0 |
| CMD-306 | Details pane (Alt+Shift+P) | "Show or hide the details pane." | Alt+Shift+P → **⌥⌘I** | Toggle the inspector split item | ⌥⌘I = Finder "Show Inspector" (same meaning) | full | P0 |
| CMD-307 | Up one level (Alt+Up) | "Move up a level in the folder path." | Alt+↑ → **⌘↑** | Navigate to the parent and **select the folder we came from** (Windows behaviour) | Finder convention | full | P0 |
| CMD-308 | Move focus without selecting + toggle (Ctrl+Arrow+Space) | "Select multiple individual items." (Ctrl+arrows move the focus rectangle without changing the selection; Ctrl+Space toggles the focused item) | Ctrl+arrows, Ctrl+Space → **⌥+arrows**, **⌥Space** | A custom focus index in the view controller, a dashed focus ring on the focused item, and toggling `selectionIndexPaths` | ⌃+arrows = Mission Control/Spaces (**system**), ⌃Space = input source (**system**), ⌘+arrows = navigation, so ⌥ is used | full | P1 |
| CMD-309 | Delete to Recycle Bin (Ctrl+D / Delete) | "Delete the selected item and move it to the Recycle Bin." | Delete, Ctrl+D → **⌦**, **⌘⌫** | CMD-008 | ⌘D is Finder "Duplicate" and stays Duplicate (CMD-374). An option in the Windows preset maps ⌘D to delete (default off). | full | P0 |
| CMD-310 | Focus search box (Ctrl+E / Ctrl+F) | "Select the search box." | Ctrl+E, Ctrl+F → **⌘F** (+ F3) | Focus the toolbar `NSSearchToolbarItem` | ⌘E = Finder "Eject" and stays Eject. The Windows preset option "⌘E focuses search" is default off. | full | P0 |
| CMD-311 | Focus address bar (Ctrl+L) | "Focus on the address bar." | Ctrl+L → **⌘L** | As CMD-300 | none | full | P0 |
| CMD-312 | Copy by drag (Ctrl+drag) | "Create a copy in that location." | Ctrl+drag → **⌥-drag** | The dragging source reports `.copy` when ⌥ is held (the system shows a green "+" badge) | ⌃-drag on Mac is a secondary click and cannot be used. ⌥-drag = copy is the Finder convention. | full | P0 |
| CMD-313 | Icon size by wheel (Ctrl+scroll) | "Change the size and appearance of file and folder icons." (continuous sizes; it walks through Details → List → Small → Medium → Large → Extra large, with intermediate sizes) | Ctrl+wheel → **⌘-scroll**, **pinch**, **⌘+ / ⌘−**, **⌘0** (default size) | `scrollWheel(with:)` with `.command` and `magnify(with:)`; the icon size is a continuous 16…256 pt value mapped to modes | ⌃-scroll = Accessibility Zoom when enabled (**system**) | full | P1 |
| CMD-314 | New window (Ctrl+N) | "Open a new window." (it opens at the current folder) | Ctrl+N → **⌘N** | `WindowManager.newWindow(at: current)` | Finder convention | full | P0 |
| CMD-315 | View mode (Ctrl+Shift+1…8) | "Change the view style." 1 Extra large icons, 2 Large icons, 3 Medium icons, 4 Small icons, 5 List, 6 Details, 7 Tiles, 8 Content | Ctrl+Shift+1…8 → **⌃⇧1…⌃⇧8** (Mac extra: ⌃⇧9 Columns) | View-mode switch | ⇧⌘3/4/5 are **system** screenshots, so ⇧⌘digit cannot be used; the literal ⌃ is kept (policy rule 3). The Finder preset uses ⌘1…⌘4 = Icons/Details/Columns/Gallery. | full | P0 |
| CMD-316 | Expand tree to current folder (Ctrl+Shift+E) | "Expands all folders from the tree in the navigation pane." (it expands the tree so that the current folder is visible and selected) | Ctrl+Shift+E → **⇧⌘E** | `NSOutlineView.expandItem` along the path + `scrollRowToVisible` | ⇧⌘E has no Finder binding | full | P1 |
| CMD-317 | Go to tab n (Ctrl+1…9) | "Move to that tab number." | Ctrl+1…9 → **⌘1…⌘9** | `TabController.select(index:)` | Finder uses ⌘1–4 for view modes (Finder conflict). Safari uses ⌘1…9 for tabs. In the Finder preset, tab-by-number is unbound, because ⌃1…9 are the system "Switch to Desktop n" shortcuts when enabled. | full | P0 |
| CMD-318 | Size all columns to fit (Ctrl+Plus) | "Resize all columns to fit text." | Ctrl+(numpad)+ → **⌃=** (⌃+) | CMD-127 | ⌘+ is zoom (icon size), and ⌥⌘= is Accessibility Zoom (**system**), so the literal ⌃ is used | full | P1 |
| CMD-319 | New folder (Ctrl+Shift+N) | "Create a new folder." | Ctrl+Shift+N → **⇧⌘N** | CMD-002 | Finder convention | full | P0 |
| CMD-320 | Previous tab (Ctrl+Shift+Tab) | "Move to the previous tab." | → **⌃⇧Tab**, **⇧⌘[** | TabController | macOS standard for tabs (Ctrl stays literal) | full | P0 |
| CMD-321 | New tab (Ctrl+T) | "Open a new tab and switch to it." | Ctrl+T → **⌘T** | A new tab at the "Open new tabs to" location (Home by default) | Finder/Safari convention | full | P0 |
| CMD-322 | Close tab (Ctrl+W) | "Closes the active tab." (the last tab closes the window) | Ctrl+W → **⌘W** | TabController | Standard | full | P0 |
| CMD-323 | Next tab (Ctrl+Tab) | "Move to the next tab." | → **⌃Tab**, **⇧⌘]** | TabController | Standard | full | P0 |
| CMD-324 | End | "Scroll to the bottom of the active window." (in the list it also selects the last item) | End → **End** (fn+→) | `keyDown` handling of `NSEndFunctionKey`: select the last item and scroll | Cocoa's default End only scrolls; the Windows semantics are implemented. ⌘↓ = Open, so it cannot be reused. | full | P1 |
| CMD-325 | Rename (F2) | "Rename the selected item." | F2 → **F2** (fn+F2) | CMD-006 | In the Finder preset ↩ also renames | full | P0 |
| CMD-326 | Search (F3) | "Search for a file or folder." | F3 → **F3**, **⌘F** | Focus search | F3 is Mission Control on Apple keyboards without fn; ⌘F is always available | full | P1 |
| CMD-327 | Address bar (F4) | "Select the address bar to change the current path." (it also drops down the address history) | F4 → **F4** | Edit mode + open the history dropdown | F4 is Launchpad/Spotlight without fn | full | P1 |
| CMD-328 | Refresh (F5) | "Refresh the window." | F5 → **F5**, **⌘R** | CMD-241 | ⌘R = Finder "Show Original" (Finder conflict; Show Original moves to ⌥⌘R) | full | P0 |
| CMD-329 | Cycle focus (F6) | "Cycle through elements in the window." (navigation pane → address bar → command bar → file list → search, and so on) | F6 → **F6**, **Tab / ⇧Tab** | `NSWindow.selectNextKeyView` with a defined `nextKeyView` loop | ⌃F6 = system "focus floating window"; plain F6 is fine | full | P1 |
| CMD-330 | Full screen (F11) | "Maximize or minimize the active window." (Explorer: full-screen toggle) | F11 → **⌃⌘F**, **Globe+F** | `window.toggleFullScreen(nil)` | F11 = **system** "Show Desktop" | full | P1 |
| CMD-331 | Home | "Scroll to the top of the active window." (in the list it also selects the first item) | Home → **Home** (fn+←) | As CMD-324 | — | full | P1 |
| CMD-332 | Left arrow (tree) | "Collapse the current selection (if it's expanded)." (on a collapsed node it moves to the parent) | ← → **←** | `NSOutlineView` native | — | full | P0 |
| CMD-333 | Right arrow (tree) | "Display the current selection (if it's collapsed)." (on an expanded node it moves to the first child) | → → **→** (⌥→ expands recursively) | `NSOutlineView` native | — | full | P0 |
| CMD-334 | Extend selection (Shift+arrows) | "Select multiple items." | Shift+arrows → **⇧+arrows** | Native table/collection behaviour | — | full | P0 |
| CMD-335 | Permanent delete (Shift+Delete) | "Permanently delete the selected item without moving it to the Recycle Bin." (with a confirmation dialog) | Shift+Delete → **⌥⌘⌫**, **⇧⌦** | CMD-008 | ⌥⌘⌫ = Finder "Delete Immediately" | full | P0 |
| CMD-336 | Context menu (Shift+F10) | "Display the context menu for the selected item." (Win11: the classic "Show more options" menu) | Shift+F10 → **⇧F10**, **⌃↩** | `popUp(positioning:at:in:)` at the focused item | — | full | P1 |
| CMD-337 | Move by drag (Shift+drag) | "Move it to that location." | Shift+drag → **⌘-drag** (also ⇧-drag) | The source forces `.move` while ⌘ or ⇧ is held | Finder uses ⌘-drag = move across volumes; ⇧ is accepted for Windows muscle memory | full | P0 |
| CMD-338 | Extended menu (Shift+right-click) | "Display the Show more options context menu." | Shift+right-click → **⇧-right-click**, **⌥-right-click** | CMD-191/192 | ⌥ is the Mac convention for "more options" | full | P1 |
| CMD-339 | Open Explorer (Win+E) | "Open File Explorer." | Win+E → global hotkey **⌃⌥⌘E** (configurable), Dock click, Spotlight | CMD-430 | ⌘E cannot be global | partial | P1 |

### 12. Keyboard shortcuts: Microsoft "general" list entries relevant to Explorer, and undocumented Explorer keys

| id | name | windows | shortcut (Win → Mac) | mac | design / conflicts | feasibility | priority |
|---|---|---|---|---|---|---|---|
| CMD-340 | Cut | "Cut the selected item." | Ctrl+X → **⌘X** | CMD-003 | — | full | P0 |
| CMD-341 | Copy | "Copy the selected item." | Ctrl+C, Ctrl+Insert → **⌘C**, ⌃Help | CMD-004 | The Insert key is Help (`NSHelpFunctionKey`) on PC keyboards attached to a Mac | full | P0 |
| CMD-342 | Paste | "Paste the selected item." | Ctrl+V, Shift+Insert → **⌘V**, ⇧Help | CMD-005 | — | full | P0 |
| CMD-343 | Undo | "Undo an action." | Ctrl+Z → **⌘Z** | CMD-013 | — | full | P0 |
| CMD-344 | Select all | "Select all items in a document or window." | Ctrl+A → **⌘A** | CMD-015 | — | full | P0 |
| CMD-345 | Refresh | "Refresh the active window." | Ctrl+R, F5 → **⌘R**, F5 | CMD-241 | Finder conflict (⌘R = Show Original) | full | P0 |
| CMD-346 | Redo | "Redo an action." | Ctrl+Y → **⇧⌘Z**, **⌘Y** | CMD-013 | ⌘Y = the legacy Finder Quick Look (Finder conflict); Quick Look = Space | full | P0 |
| CMD-347 | Close document/tab | "Close the active document (in apps that are full-screen and let you have multiple documents open at the same time)." | Ctrl+F4 → **⌘W** | TabController | — | full | P1 |
| CMD-348 | Close window | "Close the active item, or exit the active app." | Alt+F4 → **⇧⌘W** (window), **⌘Q** (app) | `performClose` | Like Finder, MacExplorer keeps running without windows when it is the default file viewer (`applicationShouldTerminateAfterLastWindowClosed` = false) | full | P0 |
| CMD-349 | Cancel | "Stop or leave the current task." (cancel rename, drag, menu, search, folder loading, cut marker) | Esc → **⎋** | Responder `cancelOperation(_:)` | — | full | P0 |
| CMD-350 | Menu bar focus | "Activate the Menu bar in the active app." | F10 → **⌃F2** (system) | Handled by the system (Keyboard navigation setting) | n/a in the app | not-applicable | P2 |
| CMD-351 | Open selected item (Enter) | Enter opens files and folders (the default verb); not in Microsoft's list | Enter → **↩** (Windows preset), **⌘↓**, **⌘O** | CMD-200 | Finder uses ↩ for rename; the Finder preset follows Finder (↩ = rename). **Setting: "Return key: Open (Windows) / Rename (Finder)"**. | full | P0 |
| CMD-352 | Window menu | "Open the shortcut menu for the active window." | Alt+Space → none | — | macOS has no window system menu | not-applicable | P2 |
| CMD-353 | App switching | Alt+Tab, Alt+Esc | → **⌘Tab**, ⌘` (system) | — | System | not-applicable | P2 |
| CMD-354 | Screenshot | PrtScn | → ⇧⌘3/4/5 (system) | — | System | not-applicable | P2 |
| CMD-355 | Copy as path | Ctrl+Shift+C (Windows 11, shown in the modern menu) | → **⌥⌘C** (+ **⇧⌘C** in the Windows preset) | CMD-212 | ⇧⌘C = Finder "Computer" (the Finder preset keeps it) | full | P0 |
| CMD-356 | Help | F1 opens a web search for Explorer help | F1 → **⌘?**, F1 | CMD-043 | F1 is brightness without fn | full | P1 |
| CMD-357 | Ribbon toggle | Ctrl+F1 minimises or expands the ribbon (Win10) | → none (optional ribbon panel) | CMD-047 | — | partial | P2 |
| CMD-358 | KeyTips | Alt / F10 shows ribbon KeyTips (Alt+F, Alt+H, Alt+S, Alt+V, then letters) | → Help menu search (⌘?) | CMD-049 | — | not-applicable | P2 |
| CMD-359 | Expand all below (tree) | Numpad `*` expands all subfolders under the selected tree node | Num * → **Num \***, **⌥→** | `NSOutlineView.expandItem(_:expandChildren: true)` (the enumeration is lazy and capped at N levels to avoid huge trees) | — | full | P2 |
| CMD-360 | Expand/collapse (tree) | Numpad `+` / `−` expand or collapse the selected node | → **Num +/−**, →/← | `expandItem`/`collapseItem` | Numpad key codes 69/78 | full | P2 |
| CMD-361 | Expand/collapse all groups | Ctrl+Numpad `+` / `−` expand or collapse all groups in grouped views (reported by third parties; in Details view Ctrl+Plus sizes columns) | → **⌃⌘→** (expand all groups), **⌃⌘←** (collapse all groups) | VIEW area | ⌃⌘arrows are not used by the system (macOS window tiling uses Globe+⌃+arrows) | full | P2 |
| CMD-362 | Page navigation | ↑/↓/PageUp/PageDown move the selection; Ctrl+Home/End jump to the first/last item | → **↑/↓**, **fn+↑/↓** (Page Up/Down move the selection, Windows semantics), **Home/End** | `keyDown` handling | Cocoa's default PageUp/Down only scrolls; the Windows semantics are implemented | full | P1 |
| CMD-363 | Type-to-select | Typing characters selects the first item whose name starts with them (incremental, resets after a short pause). Folder Options › "When typing into list view: Automatically type into the Search Box / Select the typed item in the view". | letters → **letters** | `NSTableView` type-select (`tableView(_:typeSelectStringFor:row:)`) and a custom buffer for `NSCollectionView` with a 1 s timeout; localized case-insensitive prefix compare | Mode setting from the SET area | full | P0 |
| CMD-364 | Space | Space selects the focused item (Ctrl+Space toggles it) | Space → **Space = Quick Look** (Mac convention), **⌥Space** = toggle the focused item | QLPreviewPanel (PANE area) | Deliberate deviation: Mac users rely on Space for Quick Look, and Windows' Space-select is rarely used. Documented in help. | full | P0 |
| CMD-365 | Extend to start/end | Shift+Home / Shift+End / Shift+PageUp/PageDown extend the selection | → **⇧Home / ⇧End / ⇧PageUp / ⇧PageDown** (fn variants) | `keyDown` handling | — | full | P1 |
| CMD-366 | Menu (Application) key | Opens the modern context menu for the focused item | Menu key → **⌃↩**, **⇧F10**; a PC Menu key is mapped if the keyboard delivers `kVK_ContextualMenu` (keycode 0x6E) | `keyDown` keyCode check | Many Mac keyboards lack the key | partial | P2 |
| CMD-367 | Rename-mode keys | Enter = commit, Esc = cancel, **Tab = commit and rename the next item, Shift+Tab = previous**, Ctrl+A = select all text, Ctrl+←/→ = word jump, Ctrl+Backspace = delete a word, Home/End | → **↩ / ⎋ / ⇥ / ⇧⇥**, ⌘A, ⌥←/→, ⌥⌫, ⌘←/→ | The field editor with `control(_:textView:doCommandBy:)` for `insertTab:`/`insertBacktab:` | Mac-native text keys replace the Ctrl ones | full | P0 |
| CMD-368 | Address bar keys | Enter = go; Esc = revert and leave; F4/Alt+↓ = history dropdown; ↓ = suggestions; Tab = accept autocomplete; Ctrl+Backspace = delete the previous path segment; typing **`cmd`**, **`powershell`** or **`wt`** + Enter opens that shell in the current folder; `shell:` names (for example `shell:sendto`) and environment variables (`%APPDATA%`) are accepted; URLs open in the browser | → ↩, ⎋, F4/⌥↓, ↓, ⇥, ⌥⌫; **`terminal`/`cmd`/`sh`** + ↩ opens Terminal at the folder; `~`, `$HOME`, `file://`, `smb://`, `\\server\share`, Windows-style `%USERPROFILE%` → home; aliases such as `shell:sendto`, `shell:desktop`, `shell:downloads` map to Mac folders | NAV area parser | A useful parity feature | full | P1 |
| CMD-369 | Search box keys | Enter/typing runs the search, Esc clears it (a second Esc returns to the folder), ↓ moves into suggestions | → ↩, ⎋, ↓ | `NSSearchField` | — | full | P1 |
| CMD-370 | Open in new window/tab (keyboard) | Ctrl+Enter opens the selected folder in a new window (undocumented, long-standing); middle-click opens it in a new tab | → **⌘↩** (new tab), **⌥⌘↩** (new window) | CMD-204 | Free combinations | full | P1 |
| CMD-371 | Mouse back/forward buttons | XButton1/XButton2 = Back/Forward | → mouse buttons 4/5 (`otherMouseDown`, `buttonNumber` 3/4), **two-finger swipe** left/right (trackpad) | `NSEvent.trackSwipeEvent(options:…)` for swipes | Mac bonus: the swipe gesture | full | P1 |
| CMD-372 | Properties by Alt+double-click | Alt+double-click opens Properties | → **⌥-double-click** (Windows preset) | CMD-016 | Finder uses ⌥-double-click = open and close the source window (Finder preset keeps it) | full | P2 |
| CMD-373 | Click selection modifiers | Ctrl+click toggles, Shift+click selects a range, Ctrl+Shift+click adds a range, and a rubber band with Ctrl adds | → **⌘-click**, **⇧-click**, **⌘⇧-click**, **⌘-drag rubber band** | Native plus a custom anchor for ⌘⇧ | ⌃-click = context menu on Mac | full | P0 |
| CMD-374 | Duplicate (Mac-only) | n/a in Windows (Windows duplicates via Ctrl+C, Ctrl+V → `name - Copy`) | → **⌘D** | Copy in place with Windows naming `name - Copy.ext`, `name - Copy (2).ext`; undoable | Finder uses "name copy" naming; MacExplorer uses Windows naming (setting) | full | P1 |
| CMD-375 | Reopen closed tab (Mac bonus) | Not available in Windows File Explorer | → **⇧⌘T** | TabController keeps a closed-tab stack (URL + history + view state) | Finder uses ⇧⌘T for "Show/Hide Tab Bar"; our tab bar is always visible, as in Windows | full | P2 |
| CMD-376 | Duplicate tab | Context menu only (no documented shortcut) | → none (assignable) | TabController | — | full | P1 |
| CMD-377 | Mac standard app shortcuts | n/a | **⌘, ⌘H ⌥⌘H ⌘M ⌘Q ⌘?** | Standard AppKit | Required by HIG | full | P0 |
| CMD-378 | Finder "Go" shortcuts (Mac bonus) | n/a (Windows uses Win+E or the address bar) | **⇧⌘H** Home folder, **⇧⌘D** Desktop, **⇧⌘O** Documents, **⌥⌘L** Downloads, **⇧⌘A** Applications, **⇧⌘U** Utilities, **⇧⌘I** iCloud Drive, **⇧⌘K** Network, **⇧⌘R** AirDrop (share panel), **⇧⌘F** Recents, **⇧⌘L** Library, **⇧⌘C** This Mac (Finder preset), **⌘K** Connect to Server, **⇧⌘G** Go to Folder | Navigation | Finder muscle memory for Mac users | full | P1 |
| CMD-379 | "Open File Explorer to" start location | Win+E, a new window and the + tab open **Home** (default) or **This PC** (Folder Options setting; 24H2+ also allows a custom folder in some builds) | → ⌘N / ⌘T / the global hotkey use Settings › General › "Open new windows and tabs to: Home / This Mac / <folder>" | SET area | — | full | P0 |

### 13. Mouse and modifier gestures (drag and drop, clicks, hover)

| id | name | windows | shortcut (Win → Mac) | mac | design / conflicts | feasibility | priority |
|---|---|---|---|---|---|---|---|
| CMD-400 | Double-click | Opens a file with its default app and navigates into a folder. Folder Options "Single-click to open an item (point to select)" switches to hover-select / single-click-open with underlined titles ("Underline icon titles consistent with my browser / only when I point at them"). | double-click → double-click | `NSClickGestureRecognizer`/`mouseDown` with `clickCount == 2`; the single-click mode uses tracking areas for hover-select | SET area owns the mode | full | P0 |
| CMD-401 | Right-button drag (drop menu) | Dragging with the right mouse button shows a menu at the drop point: **Copy here**, **Move here**, **Create shortcuts here**, **Cancel** (the default effect in bold; archives and apps may add items such as "Extract here"). | right-drag → right-drag (mouse). Trackpads have no right-drag, so they get an equivalent: holding **⌃⌥** when the drop happens shows the same menu (plus a Setting "Always ask what to do on drop") | `rightMouseDragged` → `beginDraggingSession`, with a custom pasteboard flag `com.macexplorer.drag.askOnDrop`; on drop an `NSMenu.popUp(positioning:at:in:)` with the same items | A Windows feature Mac users lack; clean on a mouse | partial (trackpads have no right-drag) | P1 |
| CMD-402 | Ctrl+Shift+drag | Creates a shortcut at the target (like Alt+drag). | Ctrl+Shift+drag → **⌥⌘-drag** | Link operation → alias | Finder convention | full | P1 |
| CMD-403 | Drop onto a program | Dropping files onto an `.exe`/shortcut opens them with that program ("Open with <app>" tooltip). | → drop onto an `.app` in the list or sidebar | Highlight only if `NSWorkspace.shared.urlsForApplications(toOpen:)` contains the app for all the files (otherwise ⌥⌘ forces it, Finder-like), then `NSWorkspace.open(urls, withApplicationAt:)` | Finder behaves the same | full | P1 |
| CMD-404 | Drop onto an archive | Dropping onto a `.zip` copies the files into it. | → the same | ARCH area (bsdtar append/rewrite) | — | partial | P2 |
| CMD-405 | Drop onto the Recycle Bin | Recycles the files (Shift = permanent delete with confirmation). | → drop onto the sidebar/Home Recycle Bin, **⌥** = delete permanently (with confirmation) | CMD-008 | — | full | P0 |
| CMD-406 | Hover during drag (spring-loading) | Hovering over a navigation-pane folder expands it and then opens it. Hovering over a **tab** switches to it. Hovering over a taskbar button restores that window. Hovering over breadcrumb segments allows a drop there. | → hover (the system spring-loading delay), plus **Space** during a drag = open immediately (Finder) | `NSSpringLoadingDestination` on outline rows, folder items, tab items and breadcrumb segments; `springLoadingActivated(_:draggingInfo:)` | Respects the system "Spring-loading delay" (Accessibility › Pointer Control) | full | P1 |
| CMD-407 | Drop targets in the window chrome | The breadcrumb segment, the navigation pane nodes, Quick access pins (a drop onto the pin area between items **pins** a folder) and the Home "Quick access" area (pins). | → the same | `NSDraggingDestination` everywhere; pin insertion uses `NSOutlineView` drop-on-gap | Tabs: a drop onto a tab header moves/copies into that tab's folder (Mac bonus) | full | P1 |
| CMD-408 | Rubber-band (marquee) selection | Dragging in empty space draws a selection rectangle, Ctrl adds to the selection, and it auto-scrolls near the edges. In Details view it starts outside the name text ("Full row select" is off in Details view since Windows 7; the marquee starts in empty columns). | → drag in empty space, **⌘-drag** adds (toggles) | `NSCollectionView` native rubber band; for `NSTableView` a custom marquee overlay | — | full | P0 |
| CMD-409 | Slow click to rename | Clicking the **name** of an already-selected item (not a double-click) enters rename after a delay. | → the same (Finder does this too) | Detect a second single click beyond `NSEvent.doubleClickInterval` on the text field area | — | full | P1 |
| CMD-410 | Hover infotip | Hovering shows a tooltip: "Type: Text Document / Size: 1.23 KB / Date modified: 04.05.2026 10:11"; for folders "Date created, Size, Folders: …, Files: …" (computed lazily). Folder Options: "Show pop-up description for folder and desktop items", "Display file size information in folder tips". | → hover | `NSView.addToolTip(_:owner:userData:)` + `view(_:stringForToolTip:point:userData:)`, with the folder size computed asynchronously (capped) | SET area toggles | full | P1 |
| CMD-411 | Middle-click | On a folder: open in a new (background) tab. On a tab: close it. From Aug 2026 also on address segments and Home. | → middle-click; **⌘-click on a tab** = no-op (Safari uses ⌘-click for links only) | `otherMouseDown` with `buttonNumber == 2` | Finder conflict: none | full | P1 |
| CMD-412 | Cancel drag | Esc cancels an in-progress drag, and so does pressing the right button during a left drag. | → **⎋** | Native `NSDraggingSession` cancellation on Esc | — | full | P1 |
| CMD-413 | Drag feedback text | The drag image shows a caption: "+ Copy to Documents", "→ Move to Documents", "Create link in Documents", "Open with Notepad", with a count badge. | → system badges (+, alias arrow) plus our caption in our own windows | The destination draws a floating caption layer near the cursor in `draggingUpdated(_:)`; the system count badge is automatic (`numberOfValidItemsForDrop`) | Captions are shown only over MacExplorer windows | partial | P2 |
| CMD-414 | Drag to and from other apps (virtual files) | Accepts `CFSTR_FILEDESCRIPTOR/FILECONTENTS` (Outlook attachments, browser images) and provides the shell data object. | → the same | **Receive**: `NSFilePromiseReceiver` (Mail, Photos, Safari) + file URLs + raw image/text data (create `Dropped image.png` / `Dropped text.txt`). **Send**: file URLs; `NSFilePromiseProvider` for virtual items (archive entries, search results inside archives). | — | full | P0 |
| CMD-415 | Default drop effect rules | Same volume = **move**, different volume = **copy**. Dragging an **.exe** defaults to **create shortcut** (verify on 25H2). The effect shows in the caption. Modifiers override (Ctrl = copy, Shift = move, Alt or Ctrl+Shift = link). | → the same rules; ⌥ = copy, ⌘ (or ⇧) = move, ⌥⌘ = alias; apps (`.app`) follow Finder rules (move/copy, no alias default) | `draggingSourceOperationMask` + a volume comparison via `URLResourceValues.volumeIdentifier` | Deviation for apps documented | full | P0 |
| CMD-416 | Open in new tab or window by click | Middle-click = new tab (see CMD-411). | → **⌘-double-click** = new tab (Finder), **⌥⌘-double-click** = new window | CMD-204 | — | full | P1 |
| CMD-417 | Trackpad gestures (Mac bonus) | n/a (Windows precision touchpad: pinch = zoom icons) | pinch = icon size, two-finger swipe = back/forward, force click = Quick Look/Look Up, two-finger double-tap = smart zoom (no-op) | `magnify(with:)`, `trackSwipeEvent`, `pressureChange(with:)`/`quickLook(with:)` | Mac-native expectations | full | P1 |
| CMD-418 | Touch: long-press / press-and-hold = right-click | Touchscreens | → n/a | — | Macs have no touchscreens | not-applicable | P2 |

### 14. Windows key, taskbar and shell-integration shortcuts related to Explorer

| id | name | windows | shortcut (Win → Mac) | mac | design / conflicts | feasibility | priority |
|---|---|---|---|---|---|---|---|
| CMD-430 | Win+E | "Open File Explorer." A new window at the "Open File Explorer to" location (Home by default). | Win+E → **global hotkey, default ⌃⌥⌘E** (configurable, can be turned off) | Carbon `RegisterEventHotKey` (still supported; needs **no** Accessibility/Input Monitoring permission) → `WindowManager.newWindow(at: startLocation)` + `NSApp.activate()`. The app must be running, so offer Settings › General › "Open MacExplorer at login" (`SMAppService.mainApp.register()`). Alternative: a Services menu entry "New MacExplorer Window" with an `NSKeyEquivalent` (the user can set a global shortcut in System Settings › Keyboard › Shortcuts › Services). | ⌘E / ⌥⌘E conflict with app shortcuts system-wide; ⌃⌥⌘E is rarely used | partial (requires the app to run) | P1 |
| CMD-431 | Taskbar jump list for File Explorer | Right-clicking the Explorer taskbar button shows **Pinned** (Quick access pins), **Frequent** (frequent folders), "File Explorer", "Unpin from taskbar", "Close window / Close all windows". Win+Alt+number opens it from the keyboard. | → the **Dock menu** (right-click the Dock icon) | `NSApplicationDelegate.applicationDockMenu(_:)` returns: Pinned ▸ items, Frequent ▸ items, (separator) New Window, New Tab; the Dock adds Options/Show All Windows/Hide/Quit and the window list automatically | Mirrors the jump list | full | P1 |
| CMD-432 | Win+R (Run) with paths | The Run box opens folders or paths in Explorer (`C:\Temp`, `shell:sendto`, `%TEMP%`, `.`, `..`, `\\server`). | → **⇧⌘G** (inside the app); an optional global "Go to Folder…" hotkey (P2) | Address bar parser (CMD-368) | — | partial | P2 |
| CMD-433 | Win+X Quick Link menu › File Explorer | The power-user menu entry opens Explorer. | → n/a | — | System menu | not-applicable | P2 |
| CMD-434 | Win+S / Win+Q (search) | Windows Search (files, apps, web). | → **⌘Space** (Spotlight, system) | Spotlight "reveal" (⌘↩ in Spotlight results) opens **Finder**; with MacExplorer as the default viewer (CMD-443) some apps route to it, but Spotlight does not | — | not-applicable | P2 |
| CMD-435 | Win+D / Win+M (desktop) | Show the desktop / minimise all. | → F11 / ⌘F3 (system); ⌥⌘H / ⌘M in the app | — | System | not-applicable | P2 |
| CMD-436 | Win+. (emoji) in rename and address fields | The emoji panel in text fields. | → **⌃⌘Space / Globe+E** (system; works in our `NSTextField`s automatically) | — | — | full | P2 |
| CMD-437 | Win+V (clipboard history) | Shows the clipboard history (pinned items, and files are not included). | → system clipboard history of macOS 26 Spotlight (if enabled) | Our pasteboard writes appear there automatically; nothing is needed | — | not-applicable | P2 |
| CMD-438 | Win+arrows (Snap) | Snaps Explorer windows to halves or quarters; Snap Layouts on hovering maximise. | → macOS window tiling (Globe+⌃+arrows, the Window › Move & Resize menu, hovering the green button) | Automatic for resizable `NSWindow`; add the standard Window menu | — | full | P1 |
| CMD-439 | Win+number / Shift+click (new instance) | Win+1 activates the pinned Explorer; Shift+click or Win+Shift+number opens a new window. | → Dock click (activate; with no open window MacExplorer opens a new one via `applicationShouldHandleReopen`), and a new window via the Dock menu › New Window | CMD-431 | — | partial | P2 |
| CMD-440 | Win+Ctrl+F | "Search for PCs (if you're on a network)." (Active Directory) | → n/a | — | Domain feature | not-applicable | P2 |
| CMD-441 | Win+Pause | "Display the System Properties dialog box." (Settings › About) | → n/a in the app; Tools › System ▸ About This Mac | CMD-155 | — | partial | P2 |
| CMD-442 | Win+PrtScn / Win+Shift+S | Saves a screenshot to `Pictures\Screenshots` / Snipping Tool. | → ⇧⌘3 / ⇧⌘5 (system) | Optional: a "Screenshots" location in the sidebar pointing to the folder in `com.apple.screencapture location` (read with `UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")`, default ~/Desktop) | — | not-applicable | P2 |
| CMD-443 | Explorer as the system file manager (Finder replacement) | Explorer *is* the shell: folder opens from any app (ShellExecute on a folder), "Show in folder" (SHOpenFolderAndSelectItems), Win+E, desktop icons, Open/Save dialogs (common item dialogs use the Explorer namespace). | → MacExplorer registers as the default file viewer | (1) **`NSFileViewer`** user default: `defaults write -g NSFileViewer -string <bundle id>` (via `CFPreferencesSetAppValue("NSFileViewer", bundleID, kCFPreferencesAnyApplication)`). AppKit's `NSWorkspace.activateFileViewerSelecting` / `selectFile(_:inFileViewerRootedAtPath:)` in many apps then route to MacExplorer, which must handle the `kAEOpenDocuments`/reveal Apple Events and `application(_:open:)`. (2) The **LaunchServices default handler for folders**: `LSSetDefaultRoleHandlerForContentType("public.folder" as CFString, .viewer, bundleID as CFString)` (deprecated, still functional), so `open ~/Documents` and double-clicked folders in other apps open in MacExplorer. (3) The Info.plist declares `CFBundleDocumentTypes` for `public.folder`, `public.directory`, `public.volume` (`LSHandlerRank = Alternate`). **Not replaceable**: the Desktop and its icons, the Dock's Finder icon, Spotlight reveal, the system Open/Save panels (`NSOpenPanel` is always Finder-based), AirDrop receiving (it opens Downloads in Finder), and Finder itself (it must keep running for the desktop). | App menu › "Make MacExplorer the Default File Browser…" with a sheet explaining what changes, plus "Restore Finder as Default" | partial | P0 |

### 15. Dialog box shortcuts (Microsoft list) and how MacExplorer dialogs honour them

| id | name | windows | shortcut (Win → Mac) | mac | design / conflicts | feasibility | priority |
|---|---|---|---|---|---|---|---|
| CMD-450 | F4 in dialogs | "Display the items in the active list." (opens a combo box) | F4 → **Space** or **↓** on a focused popup (with Full Keyboard Access), ⌥↓ | Native `NSPopUpButton`/`NSComboBox` | — | full | P2 |
| CMD-451 | Ctrl+Tab / Ctrl+Shift+Tab in tabbed dialogs | "Move forward/back through tabs." (Properties dialog tabs) | → **⌃Tab / ⌃⇧Tab** | Native `NSTabView`/`NSTabViewController` (toolbar-style tabs in the Properties window get custom handling) | — | full | P1 |
| CMD-452 | Ctrl+1…9 in tabbed dialogs | "Move to that tab number." | → **⌘1…⌘9** in the Properties window | `performKeyEquivalent` in the Properties window | — | full | P2 |
| CMD-453 | Tab / Shift+Tab | "Move forward/back through options." | → **⇥ / ⇧⇥** (all controls with Full Keyboard Access on; otherwise text fields and lists only, the macOS default) | The key-view loop | System setting | full | P1 |
| CMD-454 | Alt+underlined letter | "Perform the command (or select the option) that goes with that letter." | → n/a; Return = default button, ⎋ / ⌘. = cancel, ⌘D = "Don't Save"-style secondary buttons where applicable | `NSButton.keyEquivalent` | Mac dialogs have no mnemonics | not-applicable | P2 |
| CMD-455 | Spacebar on a check box | "Select or clear the check box if the active option is a check box." | → **Space** (with Full Keyboard Access) | Native | — | full | P2 |
| CMD-456 | Backspace in Open/Save dialogs | "Open a folder one level up if a folder is selected in the Save As or Open dialog box." | → **⌘↑** (system `NSOpenPanel`) | System panel | Only our own folder pickers are custom; the system panels behave natively | full | P2 |
| CMD-457 | Arrow keys in option groups | "Select a button if the active option is a group of option buttons." | → **arrows** (Full Keyboard Access) | Native radio groups | — | full | P2 |
| CMD-458 | Enter / Esc in dialogs | Enter = the default button, Esc = Cancel. In conflict dialogs: "Replace", "Skip" and "Compare" are selectable by arrows and Enter. | → **↩ / ⎋** | `NSAlert` / sheets with `keyEquivalent = "\r"` and `"\u{1b}"` | — | full | P0 |

### 16. Proposed Mac menu bar (every command, with conflict-free shortcuts, Windows preset)

Principles: standard Mac menus in HIG order (App, File, Edit, View, Go, Tools, Window, Help). Windows terminology is used for command names ("Recycle Bin", "Properties", "Shortcut", "Quick access", "This Mac" for "This PC"), and Settings can switch to Finder terminology ("Trash", "Get Info", "Alias"). Every item binds to a `CommandID` from the registry (CMD-000), so the context menu, toolbar and Dock menu share titles, icons, enablement and shortcuts. Context-dependent items (Mount, Extract, Rotate, Restore…) stay in the menu and are **disabled** rather than hidden, as the HIG recommends, except for large type-specific groups, which are submenus that are disabled as a whole. `⌥` marks an alternate item (`isAlternate`) shown while Option is held.

**CMD-500 — MacExplorer (application) menu**
- About MacExplorer
- Check for Updates… *(only if an updater is bundled)*
- —
- Settings… **⌘,** *(Folder Options: General, View, Search, plus Recycle Bin, Context Menu, Keyboard, Editors, Network, AutoPlay, AI Actions, Privacy)*
- Make MacExplorer the Default File Browser… / Restore Finder as Default *(CMD-443)*
- —
- Empty Recycle Bin… **⇧⌘⌫** · ⌥ Empty Recycle Bin **⌥⇧⌘⌫** *(no confirmation)*
- —
- Services ▸
- —
- Hide MacExplorer **⌘H** · Hide Others **⌥⌘H** · Show All
- —
- Quit MacExplorer **⌘Q**
- feasibility: full · priority: P0

**CMD-501 — File menu**
- New Window **⌘N** · New Tab **⌘T** · New Folder **⇧⌘N** · New Folder with Selection **⌃⌘N**
- New ▸ Folder · Shortcut… · Symbolic Link… | Bitmap image · Compressed (zipped) Folder · Rich Text Document · Text Document · *(installed apps)* Microsoft Word Document, Microsoft Excel Worksheet, Microsoft PowerPoint Presentation, Pages/Numbers/Keynote Document · *(user templates)* … | *(in Libraries)* Library | Open Templates Folder…
- —
- Open **⌘O** *(also ↩, ⌘↓)* · ⌥ Open and Close Window
- Open in New Tab **⌘↩** · Open in New Window **⌥⌘↩**
- Open With ▸ *(apps…, App Store…, Choose Another App…)* · ⌥ Always Open With ▸
- Edit with <Editor>
- Open in Terminal
- Quick Look "<name>" **Space**
- Open File Location **⌥⌘R**
- —
- Close Tab **⌘W** · Close Window **⇧⌘W** · ⌥ Close All **⌥⌘W**
- —
- Properties **⌘I** *(also ⌥↩)*
- Rename **F2** · Batch Rename… *(P2)*
- Duplicate **⌘D**
- Create Shortcut **⌃⌘A**
- Copy as Path **⌥⌘C** (Windows preset also **⇧⌘C**) · ⌥⇧ Copy as Pathname (Unquoted) **⌥⇧⌘C** · Copy as UNC Path *(SMB only)*
- Pin to Quick Access / Unpin from Quick Access **⌃⌘T**
- Add to Favorites / Remove from Favorites
- Include in Library ▸ *(libraries…, Create New Library…)*
- —
- Compress to ▸ ZIP File · 7z File · TAR File | Additional Options…
- Extract All… · Extract To ▸ *(Desktop, Documents, Downloads, recent…, Choose Folder…)*
- Mount · Eject "<name>" **⌘E** · Burn to Disc… · Burn Disc Image…
- —
- Share ▸ *(system share menu: AirDrop, Mail, Messages, Notes…)*
- Send To ▸ *(Compressed (zipped) folder, Desktop (create shortcut), Documents, Mail recipient, AirDrop, <volumes>, user entries…, — Customize Send To…)*
- Give Access To ▸ *(Remove Access, Specific People…, Advanced Sharing…)*
- Print… **⌘P**
- —
- Move to Recycle Bin **⌘⌫** *(also ⌦)* · ⌥ Delete Permanently… **⌥⌘⌫** *(also ⇧⌦)*
- Restore *(Recycle Bin)* · Restore To… 
- Restore Previous Versions…
- Remove Properties…
- Check Security…
- —
- Image ▸ Rotate Left · Rotate Right · Set as Desktop Picture · Convert Image… · Create PDF
- Play ▸ Play · Play All · Add to Music Playlist…
- Intelligence ▸ Summarize · Create FAQ · Remove Background · Blur Background · Look Up *(shown only with Apple Intelligence)*
- Quick Actions ▸ *(Shortcuts, Automator, Custom Actions)*
- Install Font / Install Font for All Users… *(fonts only)*
- feasibility: full (items marked partial in their CMD entries stay partial) · priority: P0

**CMD-502 — Edit menu**
- Undo <Action> **⌘Z** · Redo <Action> **⇧⌘Z** *(also ⌘Y)*
- —
- Cut **⌘X** · Copy **⌘C** · Paste **⌘V** · ⌥ Move Item Here **⌥⌘V** · Paste Shortcut **⌃⌘V**
- Copy To ▸ *(recent destinations…, Choose Folder…)* · Move To ▸ *(recent destinations…, Choose Folder…)*
- —
- Select All **⌘A** · Select None **⌥⌘A** · Invert Selection **⌥⇧⌘A**
- —
- Find ▸ *(CMD-503)*
- —
- Show Clipboard
- *(system-added: AutoFill, Start Dictation…, Emoji & Symbols ⌃⌘Space)*
- feasibility: full · priority: P0

**CMD-503 — Edit › Find submenu (Search Tools)**
- Search **⌘F** *(also F3)*
- Search In ▸ This Mac · Current Folder · All Subfolders · Custom…
- Search Options ▸ Date Modified ▸ (Today … Last year) · Kind ▸ (…) · Size ▸ (Empty … Gigantic) · Other Properties ▸ (Type, Name, Folder path, Tags…)
- Advanced Options ▸ ☐ File Contents · ☐ System Files · ☐ Zipped (Compressed) Folders | Change Indexed Locations…
- Recent Searches ▸ *(…, Clear Search History)*
- Save Search…
- Close Search **⎋**
- feasibility: full · priority: P1

**CMD-504 — View menu**
- Extra Large Icons **⌃⇧1** · Large Icons **⌃⇧2** · Medium Icons **⌃⇧3** · Small Icons **⌃⇧4** · List **⌃⇧5** · Details **⌃⇧6** · Tiles **⌃⇧7** · Content **⌃⇧8** · Columns **⌃⇧9** *(Mac extra)*
- —
- Compact View
- Zoom In **⌘+** · Zoom Out **⌘−** · Actual Size **⌘0** *(icon size, also ⌘-scroll and pinch)*
- —
- Sort By ▸ Name **⌃⌥⌘1** · Date Modified **⌃⌥⌘2** · Type **⌃⌥⌘3** · Size **⌃⌥⌘4** · Date Created **⌃⌥⌘5** · Tags **⌃⌥⌘6** · Date Added **⌃⌥⌘7** · *(template columns…)* | Ascending · Descending | More…
- Group By ▸ (None) **⌃⌘0** · Name **⌃⌘1** · Date Modified **⌃⌘2** · Type **⌃⌘3** · Size **⌃⌘4** · Date Created **⌃⌘5** · Tags **⌃⌘6** · *(…)* | Ascending · Descending | More… | Collapse All Groups **⌃⌘←** · Expand All Groups **⌃⌘→**
- Columns ▸ *(checkable columns…)* | Choose Details…
- Size All Columns to Fit **⌃=**
- —
- Navigation Pane ▸ Show Navigation Pane **⌃⌘S** | Expand to Open Folder · Show All Folders · Show Libraries | Expand Tree to Current Folder **⇧⌘E**
- Preview Pane **⇧⌘P**
- Details Pane **⌥⌘I**
- —
- Show ▸ Item Check Boxes · File Name Extensions · Hidden Items **⇧⌘.** · Protected System Files
- Hide Selected Items / Unhide Selected Items
- —
- Refresh **⌘R** *(also F5)*
- Slide Show **⌥⌘Y**
- —
- Show Ribbon Panel *(P2)*
- Show Status Bar **⌘/**
- Hide Toolbar **⌥⌘T** · Customize Toolbar…
- View Options… **⌘J** *(per-folder: "Apply to all folders of this type" = the Folder Options "Apply to Folders" / "Reset Folders" buttons)*
- —
- Enter Full Screen **⌃⌘F** *(system-provided)*
- feasibility: full · priority: P0

**CMD-505 — Go menu**
- Back **⌘[** *(also ⌘← and ⌫ in the list)* · Forward **⌘]** *(also ⌘→)* · Up / Enclosing Folder **⌘↑** · Enclosing Folder in New Tab **⌃⌘↑**
- —
- Home **⌥⇧⌘H** *(the Explorer start page)* · Gallery · This Mac *(Finder preset ⇧⌘C)* · Libraries · Network **⇧⌘K** · Recycle Bin **⇧⌘B**
- —
- Home Folder **⇧⌘H** · Desktop **⇧⌘D** · Documents **⇧⌘O** · Downloads **⌥⌘L** · Pictures · Music · Movies · Applications **⇧⌘A** · Utilities **⇧⌘U** · iCloud Drive **⇧⌘I** · Recents **⇧⌘F** · AirDrop **⇧⌘R** · ⌥ Library **⇧⌘L**
- —
- Recent Folders ▸ *(…, Clear Menu)* · Frequent Folders ▸ · History ▸ *(back/forward list of the current tab = the Windows "Recent locations" ▾ next to Forward)*
- —
- Go to Folder… **⇧⌘G** · Edit Address **⌘L** *(also F4, which opens the history)*
- Connect to Server… **⌘K**
- feasibility: full · priority: P0

**CMD-506 — Tools menu (Windows-specific tools not covered by the standard menus)**
- Map Network Drive… · Disconnect Network Drive… · Add a Network Location…
- —
- Open in Terminal *(current folder)*
- —
- Drive ▸ Rename… · Format… · Encrypt… / Decrypt… · Check for Errors… · Clean Up… · Eject **⌘E** · Open AutoPlay…
- Disk Image ▸ Mount · Verify · Burn…
- —
- Libraries ▸ New Library… · Manage Library… · Set Save Location ▸ · Optimize Library For ▸ · Show in Navigation Pane · Change Icon… · Restore Settings
- —
- Customize This Folder…
- Custom Actions ▸ *(…, Edit Custom Actions…)*
- —
- System ▸ System Settings… · About This Mac · Applications *(Uninstall or change a program)* · Disk Utility · Activity Monitor · Network Settings… · Printers & Scanners… · Sharing Settings…
- —
- Clear History…
- Folder Options… *(opens Settings; an entry point for Windows users)*
- design: A Tools menu is acceptable in Mac apps (for example Microsoft Office for Mac and BBEdit have one) and keeps Windows-only functions out of File/View.
- feasibility: partial (see the individual CMD entries) · priority: P1

**CMD-507 — Window menu**
- Minimize **⌘M** · ⌥ Minimize All **⌥⌘M** · Zoom · *(system: Fill, Center, Move & Resize ▸, Full Screen Tile ▸)*
- —
- Show Previous Tab **⌃⇧Tab** *(also ⇧⌘[)* · Show Next Tab **⌃Tab** *(also ⇧⌘])* · Go to Tab 1…9 **⌘1…⌘9**
- New Tab **⌘T** · Duplicate Tab · Reopen Closed Tab **⇧⌘T**
- Close Other Tabs · Close Tabs to the Right
- Move Tab to New Window · Merge All Windows · Show All Tabs **⇧⌘\\** *(if native tabbing is used)*
- —
- Bring All to Front · *(window list)*
- feasibility: full · priority: P0

**CMD-508 — Help menu**
- *(system search field: finds any menu command, which replaces the ribbon KeyTips)*
- MacExplorer Help **⌘?** *(also F1)*
- Keyboard Shortcuts *(a window listing all bindings of the active preset, searchable and printable)*
- Coming from Windows *(explains the Mac deviations: Space = Quick Look, ⌘D = Duplicate, ⌘E = Eject, the ⌃ keys for view modes)*
- What's New · Report an Issue… · Acknowledgements *(third-party licences, for example libarchive)*
- feasibility: full · priority: P1

**CMD-509 — Dock menu**
- See CMD-431: Pinned ▸ · Frequent ▸ · New Window · New Tab *(+ the system items)*.
- feasibility: full · priority: P1

**CMD-510 — Default toolbar and command bar layout (Windows 11 order)**
- windows: Title bar with tabs → address row (Back, Forward, Up, Refresh, the "Recent locations" ▾, the breadcrumb address bar, search) → command bar (New ▾ | Cut Copy Paste Rename Share Delete | Sort ▾ | View ▾ | *contextual* | … ‖ Details).
- mac: `NSToolbar` identifiers for **every** command (so Customize Toolbar can offer them all, replacing the Win10 QAT). The default set follows the Windows order. There are two layout options for the NAV/TABS areas to decide: (A) a unified `NSToolbar` holding navigation + address + search, with the command bar as an `NSTitlebarAccessoryViewController` (`layoutAttribute = .bottom`, our own lightweight customisation UI); (B) the `NSToolbar` holds the command bar (native customisation and overflow), and the address row is a titlebar accessory. Recommendation: **(B)**, because customisation and overflow come for free and the address bar is a full-width view better hosted in an accessory.
- design: Icon-only items get tooltips with the Mac shortcut, and ▾ items are `NSMenuToolbarItem`s. The contextual items appear between View ▾ and More ▾. Details is at the trailing edge. The toolbar context menu offers Icon and Text / Icon Only / Text Only / Customize Toolbar….
- feasibility: full · priority: P0

**CMD-511 — Context menu default layout (Mac compact style)**
- See CMD-190 and CMD-270 to CMD-295. Summary of the group order used everywhere: **Open group** (Open, Open With, Open in New Tab/Window, Edit with, Quick Look) | **Clipboard and edit group** (Cut, Copy, Paste, Rename, Duplicate) | **Organise and share group** (Share, Compress to, Copy as Path, Pin/Favorites) | **Type-specific group** (Extract, Mount, Eject, Rotate, Set as Desktop Picture, Play, Install) | **Intelligence** | **Tags** | **Quick Actions** | **More Options ▸** (Send To, Create Shortcut, Include in Library, Give Access To, Restore Previous Versions, Check Security, Print, Customize This Folder, Show in Finder) | **Move to Recycle Bin** | **Properties**.
- feasibility: full · priority: P0

### 17. Shortcut conflict audit (Windows preset)

System-reserved combinations that MacExplorer **never** binds: ⌘Space, ⌥⌘Space (Spotlight/Finder search), ⌃Space / ⌃⌥Space (input sources), ⌘Tab / ⌘` (app and window switching), ⌘H / ⌥⌘H / ⌘M / ⌘Q (standard app), ⌥⌘Esc (Force Quit), ⇧⌘3/4/5/6 and ⌃⇧⌘3/4 (screenshots), ⌃⌘Q (lock screen), ⇧⌘Q / ⌥⇧⌘Q (log out), ⌥⌘D (Dock hiding), ⌃↑/↓/←/→ and ⌃1…9 (Mission Control/Spaces), F11 (Show Desktop), F3/F4 without fn (Mission Control/Launchpad), ⌥⌘8 and ⌥⌘=/− (Accessibility Zoom), ⌥⌘F5 (Accessibility shortcuts), ⌃F2…⌃F8 (keyboard navigation), ⌘F5 (VoiceOver), ⌃⌘Space / Globe+E (emoji), ⌃⌘D (Look Up), ⇧⌘/ (Help search), ⌃⌘F / Globe+F (full screen, used only for full screen), and Globe+⌃+arrows (window tiling).

**CMD-520 — Complete binding table (Windows preset)**

| Mac key | Command | Windows origin | Conflict status |
|---|---|---|---|
| ⌘A / ⌥⌘A / ⌥⇧⌘A | Select All / Select None / Invert Selection | Ctrl+A / – / – | none (⌥⌘A = Finder Deselect All) |
| ⌃⌘A | Create Shortcut | Create shortcut | Finder "Make Alias" (same meaning) |
| ⇧⌘A · ⇧⌘D · ⇧⌘O · ⌥⌘L · ⇧⌘U · ⇧⌘I · ⇧⌘K · ⇧⌘R · ⇧⌘F · ⇧⌘L · ⇧⌘H | Go to Applications / Desktop / Documents / Downloads / Utilities / iCloud Drive / Network / AirDrop / Recents / Library / Home folder | – | Finder (same meaning) |
| ⌥⇧⌘H | Go › Home (start page) | Home | none |
| ⇧⌘B | Go › Recycle Bin | – | none |
| ⌘C / ⌘X / ⌘V | Copy / Cut / Paste | Ctrl+C / X / V | none |
| ⌥⌘C (+⇧⌘C) / ⌥⇧⌘C | Copy as Path / … Unquoted | Ctrl+Shift+C | ⇧⌘C = Finder "Computer" (Finder preset restores it) |
| ⌥⌘V / ⌃⌘V | Move Item Here / Paste Shortcut | – / Paste shortcut | ⌥⌘V = Finder (same meaning) |
| ⌘D | Duplicate | – (Ctrl+D = delete is **not** mapped) | Finder (same meaning) |
| ⌘E | Eject | – (Ctrl+E = search is **not** mapped) | Finder (same meaning) |
| ⇧⌘E | Expand Tree to Current Folder | Ctrl+Shift+E | none |
| ⌘F / F3 | Search | Ctrl+F / Ctrl+E / F3 | none |
| ⇧⌘G / ⌘L / F4 | Go to Folder / Edit Address / Address history | Alt+D / Ctrl+L / F4 | none |
| ⌘I / ⌥↩ / ⌥-double-click | Properties | Alt+Enter / Alt+double-click | ⌥-double-click = Finder "open and close window" (Finder preset restores it) |
| ⌥⌘I | Details Pane | Alt+Shift+P | Finder "Show Inspector" (same meaning) |
| ⇧⌘P | Preview Pane | Alt+P | Finder "Show Preview" (same meaning) |
| ⌃⌘S | Navigation Pane | – | Finder "Show Sidebar" (same meaning) |
| ⌘J | View Options | – | Finder (same meaning) |
| ⌘K | Connect to Server / Map drive | – | Finder (same meaning) |
| ⌘N / ⌘T / ⇧⌘N / ⌃⌘N | New Window / New Tab / New Folder / New Folder with Selection | Ctrl+N / Ctrl+T / Ctrl+Shift+N / – | Finder (same meaning) |
| ⇧⌘T | Reopen Closed Tab | – | Finder "Show Tab Bar" (the tab bar is always visible) |
| ⌘W / ⇧⌘W / ⌥⌘W | Close Tab / Window / All | Ctrl+W, Ctrl+F4 / Alt+F4 / – | none |
| ⌘1…⌘9 | Go to Tab n | Ctrl+1…9 | Finder view modes (Finder preset restores them) |
| ⌃⇧1…⌃⇧9 | View modes | Ctrl+Shift+1…8 | none (⇧⌘3/4/5 are system screenshots, hence ⌃) |
| ⌃⌘0…⌃⌘7 | Group By | – | Finder (same meaning) |
| ⌃⌥⌘1…⌃⌥⌘7 | Sort By | – | Finder (same meaning) |
| ⌃⌘← / ⌃⌘→ | Collapse / Expand All Groups | Ctrl+Numpad −/+ | none |
| ⌃= | Size All Columns to Fit | Ctrl+Plus | none |
| ⌘+ / ⌘− / ⌘0 | Icon size | Ctrl+wheel | none |
| ⌘[ / ⌘] / ⌘← / ⌘→ / ⌫ | Back / Forward | Alt+← / Alt+→ / Backspace | none (⌘←/→ and ⌫ only in the list) |
| ⌘↑ / ⌃⌘↑ | Up / Enclosing Folder in New Tab | Alt+↑ | Finder (same meaning; Finder opens a window) |
| ⌘↓ / ↩ / ⌘O | Open | Enter | ↩ = Finder rename (Finder preset restores it) |
| ⌘↩ / ⌥⌘↩ | Open in New Tab / New Window | Ctrl+Enter / middle-click | none |
| ⇧⌘[ / ⇧⌘] / ⌃Tab / ⌃⇧Tab | Previous / Next Tab | Ctrl+Shift+Tab / Ctrl+Tab | none |
| ⌘R / F5 | Refresh | Ctrl+R / F5 | Finder "Show Original" (moved to ⌥⌘R) |
| ⌥⌘R | Open File Location / Show Original | Open file location | none |
| ⌘⌫ / ⌦ | Move to Recycle Bin | Delete / Ctrl+D | Finder (same meaning) |
| ⌥⌘⌫ / ⇧⌦ | Delete Permanently | Shift+Delete | Finder "Delete Immediately" (same meaning) |
| ⇧⌘⌫ / ⌥⇧⌘⌫ | Empty Recycle Bin (with / without confirmation) | – | Finder (same meaning) |
| ⌘Z / ⇧⌘Z / ⌘Y | Undo / Redo / Redo | Ctrl+Z / – / Ctrl+Y | ⌘Y = Finder Quick Look (legacy) |
| Space / ⌥Space | Quick Look / Toggle focused selection | Space / Ctrl+Space | Space-select deviation (documented) |
| ⌥ + arrows | Move focus without selecting | Ctrl+arrows | none |
| ⇧⌘. | Hidden Items | – | Finder (same meaning) |
| ⌘/ / ⌥⌘T | Status Bar / Toolbar | – | Finder (same meaning) |
| ⌥⌘Y | Slide Show | – | Finder Quick Look slideshow (same meaning) |
| ⌘P | Print | – | none |
| ⌃⌘T | Pin to Quick Access | – | Finder "Add to Sidebar" (same meaning) |
| ⌃⌘F | Full screen | F11 | standard |
| F2 / F6 / ⇧F10 / ⌃↩ / F1 | Rename / Cycle focus / Context menu / Context menu / Help | F2 / F6 / Shift+F10 / Menu key / F1 | F-keys need fn on Apple keyboards |
| Home / End / Page Up / Page Down | First / Last item, page selection | the same | fn+arrows on laptops |
| ⎋ | Cancel | Esc | none |
| ⌘, / ⌘? | Settings / Help | Options / F1 | standard |
| ⌃⌥⌘E (global) | New MacExplorer window | Win+E | none known (global, configurable) |

- feasibility: full · priority: P0

### Sources

Pages fetched and read for this research:

- Microsoft Support, "Keyboard shortcuts in Windows" (the File Explorer, general, Windows logo key, dialog box, taskbar and virtual desktop sections; the source of the verbatim wording in section 11): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Microsoft Support, "File Explorer in Windows": https://support.microsoft.com/en-us/windows/experience/fileexplorer/file-explorer-in-windows
- Windows Insider Blog, "Improving File Explorer & Context Menu: faster, simpler, and more customizable" (17 Aug 2026): https://blogs.windows.com/windows-insider/2026/08/17/improving-file-explorer-context-menu-faster-simpler-and-more-customizable/
- Windows Latest, "First look: Microsoft reducing UI clutter in Windows 11, starting with right-click menu" (the Manage file flyout, build 26220.7271): https://www.windowslatest.com/2025/11/24/first-look-microsoft-reducing-ui-clutter-in-windows-11-starting-with-right-click-menu/
- Pureinfotech, "How to create ZIP, TAR, and 7z archival format files on Windows 11" (the Compress to menu, Create Archive wizard options): https://pureinfotech.com/windows-11-create-7-zip-tar-archive-files/
- Pureinfotech, "How to manage tabs on File Explorer for Windows 11" (tab context menu, middle-click, drag behaviour): https://pureinfotech.com/use-tabs-file-explorer-windows-11/
- Winaero, "File Explorer keyboard shortcuts every Windows 10 user should know" (F2 then Tab rename, Ctrl+F1, view-mode keys): https://winaero.com/file-explorer-keyboard-shortcuts-every-windows-10-user-should-know/
- WebNots, "Keyboard Shortcuts for File Explorer in Windows 11" (cross-check only; it contains errors, for example it lists Ctrl+D as "pin", so it was not relied on): https://www.webnots.com/keyboard-shortcuts-for-file-explorer-in-windows-11/
- Dummies, "File Explorer Ribbon Tabs in Windows 10" (tab and group inventory): https://www.dummies.com/article/technology/computers/operating-systems/windows/windows-10/file-explorer-ribbon-tabs-in-windows-10-141113/
- GitHub, Maxaubert/Prism PR #197 (address bar context menu items: Copy address, Copy address as text, Edit address): https://github.com/Maxaubert/Prism/pull/197

Pages known only from search result summaries (the page itself was not opened or was blocked):

- Windows Forum, "Windows 11 Insider Build 26220.7271: Context Menu Flyouts and Explorer Preload": https://windowsforum.com/threads/windows-11-insider-build-26220-7271-context-menu-flyouts-and-explorer-preload.391253/
- Pocket-lint, "Windows 11 is finally getting the context menu PC users deserve": https://www.pocket-lint.com/windows-11-context-menu-improvements/
- Neowin, "Windows 11 22H2 and 23H2 will soon let you create TAR and 7Z archives": https://www.neowin.net/news/windows-11-22h2-and-23h2-will-soon-let-you-create-tar-and-7z-archives/
- Windows Latest, "Windows 11 KB5037002 tests a new duplicate tabs feature in File Explorer": https://www.windowslatest.com/2024/04/30/windows-11-kb5037002-tests-a-new-duplicate-tabs-feature-in-file-explorer/
- Windows Experience Blog, "New experiences currently rolling out for Windows 11" (AI actions, Summarize, Settings › Apps › Actions), Oct 2025: https://blogs.windows.com/windowsexperience/2025/10/16/new-experiences-currently-rolling-out-for-windows-11/
- Windows Insider Blog, Build 26100.3902 Release Preview (AI actions): https://blogs.windows.com/windows-insider/2025/04/10/releasing-windows-11-build-26100-3902-to-the-release-preview-channel/
- BleepingComputer, "Microsoft testing new AI features in Windows 11 File Explorer": https://www.bleepingcomputer.com/news/microsoft/microsoft-testing-new-ai-features-in-windows-11-file-explorer/
- BetaNews, "Microsoft is giving the Open With dialog a great new design in Windows 11": https://betanews.com/article/microsoft-is-giving-the-open-with-dialog-a-great-new-design-in-windows-11/
- TechRadar, "Windows 11 update is finally redesigning the 'Open With' option" (Just once / Always): https://www.techradar.com/news/windows-11-update-finally-makes-opening-files-in-other-apps-easier
- How-To Geek, "How to Copy File and Folder Paths on Windows 11" (Copy as path, Ctrl+Shift+C, quotes): https://www.howtogeek.com/how-to-copy-file-and-folder-paths-on-windows-11/
- IntoWindows, "Keyboard shortcuts to change File Explorer view in Windows 10/11": https://www.intowindows.com/keyboard-shortcuts-to-change-file-explorer-view-in-windows-10/
- Winaero, "Windows 11 restores file drag-n-drop onto address bar in File Explorer": https://winaero.com/windows-11-restores-file-drag-n-drop-onto-address-bar-in-file-explorer/
- Windows Latest, "Windows 11 File Explorer address bar is finally getting drag and drop": https://www.windowslatest.com/2024/03/31/windows-11-file-explorer-address-bar-is-finally-getting-drag-and-drop/
- Windows Central, "How to use Search correctly on Windows 11" (Search options menu): https://www.windowscentral.com/software-apps/windows-11/how-to-use-search-correctly-on-windows-11
- Pureinfotech, "How to disable Home's Recommended section in File Explorer for Windows 11" (Home Filter button, Recommended): https://pureinfotech.com/disable-recommended-restore-quick-access-explorer-windows-11/
- Pureinfotech, "How to map network drive on Windows 11" (See more › Map network drive): https://pureinfotech.com/map-network-drive-windows-11/
- Windows 11 Forum, "Expand or Collapse Group in File Explorer in Windows 11" (group header menu, numpad keys): https://www.elevenforum.com/t/expand-or-collapse-group-in-file-explorer-in-windows-11.6518/
- Wikipedia, "File Explorer" and "Features new to Windows 11" (history of the ribbon, command bar, tabs, Home, Gallery): https://en.wikipedia.org/wiki/File_Explorer , https://en.wikipedia.org/wiki/Features_new_to_Windows_11

Everything else (ribbon button inventory, classic menu order, dialog texts, Mac API choices) comes from the author's own knowledge of Windows 10/11 and the macOS SDK. It should be checked against a live Windows 11 25H2 system during the implementation phase.

Notes on verification: where a behaviour could not be confirmed against a live 25H2 system or an official page (marked "verify" in the text: the Esc-cancels-cut behaviour, Ctrl+Enter opening a new window, the default "create shortcut" drop effect for .exe files, the exact Home "Filter" categories, and the exact Send To drop semantics), the Mac design takes the conservative option and makes it configurable. Mac API names follow the macOS 26 SDK. System Settings pane URL identifiers (`x-apple.systempreferences:…`) change between macOS releases and must be verified on the target OS.
