# Research: File operations, clipboard, drag and drop, undo (prefix OPS)

This file lists every Windows File Explorer behaviour for **moving data around**: cut/copy/paste, "Copy as path", Move to/Copy to/Send to, drag and drop (default effects, modifier keys, right-drag menu, drop targets), the copy engine and its progress dialog, name-collision and folder-merge dialogs, error dialogs, delete and Recycle Bin behaviour, rename, New folder / New item templates, shortcuts, undo/redo and the selection commands. It covers Windows 11 up to the 2025/2026 builds (24H2, 25H2 and the 2026 Insider context-menu work) and the Windows 10 ribbon-era commands that still matter (Home tab: Copy path, Paste shortcut, Move to, Copy to, Select none, Invert selection). Each entry maps the Windows behaviour to a concrete macOS 26+ / Swift 6 / AppKit + SwiftUI implementation for MacExplorer, a non-sandboxed Finder replacement.

Some Mac facts in this file were checked on the research machine (macOS 27.0, build 26A428, APFS, Swift 6.3.3). A small probe program tested `copyfile(3)`, `clonefile`, `FileManager`, `renamex_np` and `trashItem`. The results are quoted where they matter, marked **(probed)**. Entries marked **(verify)** come from memory, observation or secondary sources. Check them on a real Windows 11 25H2 machine, or on the target macOS, before the acceptance list is final. Windows UI strings are US English unless noted; German strings are given only where they are well known. Features that Windows does not have, but that a Mac user expects next to them, are marked **Mac extension**.

Conventions used below:
- "Mac shortcut" uses ⌘ (Command), ⌥ (Option), ⌃ (Control), ⇧ (Shift), ⌫ (Delete/Backspace), ⌦ (forward delete, fn+⌫ on laptops). Ctrl maps to ⌘ unless noted.
- Function keys: on Mac laptops F2 etc. need fn unless "Use F1, F2, etc. keys as standard function keys" is on. Every F-key command therefore also needs a menu item and a non-F-key alternative.
- Every command lives in the menu bar (Edit/File menus). This is Mac HIG, and it also lets users rebind any command through System Settings > Keyboard > Keyboard Shortcuts > App Shortcuts, which is how Windows commands without a default shortcut (Select none, Invert selection, Move to, Copy to) become bindable.
- File commands are implemented as responder-chain actions (`copy(_:)`, `cut(_:)`, `paste(_:)`, `delete(_:)`, `selectAll(_:)`, `undo`/`redo` via `UndoManager`) on the file-list view controller. When a text field (address bar, search box, rename editor) is first responder, the same keys act on text, exactly like Windows.
- Identifiers such as pasteboard types are written as `<bundle-id>.xxx`. Take the bundle id from the project; never derive it from the user, e-mail or machine.

---

### 1. Clipboard: cut, copy, paste

#### OPS-001 · Copy items to the clipboard
- **id:** OPS-001
- **name:** Copy (Ctrl+C)
- **windows:** Copies the *selected items* (not their contents) as a shell data object: CF_HDROP (list of full paths), CFSTR_SHELLIDLIST (PIDLs), and `Preferred DropEffect` = DROPEFFECT_COPY (with DROPEFFECT_LINK allowed). The files themselves are untouched. Works in the file list, in the navigation pane (copies the selected tree folder) and on search results (items from many folders). Available from the Ctrl+C key, from the Windows 11 command bar "Copy" icon, from the context-menu icon row (Cut, Copy, Paste, Rename, Share, Delete) and from the Windows 10 Home tab (Clipboard group). Ctrl+Insert also works. With nothing selected the command is disabled. The copy replaces any earlier clipboard content, which also ends an earlier cut (see OPS-003).
- **shortcut:** Win `Ctrl+C`, `Ctrl+Insert` · Mac `⌘C` (Finder uses the same). Optional `⌃Insert`/Help key on PC keyboards (P2).
- **mac:** `NSPasteboard.general.clearContents()`, then `writeObjects(urls as [NSURL])`. `NSURL` conforms to `NSPasteboardWriting` and writes `public.file-url` items, one per file, which Finder, Mail, Terminal and other apps accept. Also write a private marker item type `<bundle-id>.preferred-drop-effect` with the value `copy` (a declared UTType in Info.plist `UTExportedTypeDeclarations`) so our own paste can tell copy from cut. Remember `NSPasteboard.general.changeCount` after writing (needed by OPS-003). Resolve search-result items to real URLs; for virtual locations (Trash view, archives) write file URLs of the real backing items.
- **design:** Edit > Copy (⌘C). The menu title shows the object, like Finder: "Copy “Report.pdf”" / "Copy 3 Items". Toolbar button (SF Symbol `doc.on.doc`) and context-menu item. When the first responder is a text field, the key copies text instead (standard responder chain).
- **feasibility:** full
- **priority:** P0

#### OPS-002 · Cut items (mark for move)
- **id:** OPS-002
- **name:** Cut (Ctrl+X) with ghosted items
- **windows:** Places the same data object as Copy but with `Preferred DropEffect` = DROPEFFECT_MOVE. Nothing moves yet. The cut items are drawn **ghosted** (semi-transparent icon, same look as hidden items) in every Explorer window that shows them, including the navigation pane. The move happens only when the user pastes (OPS-004). The files stay in place if the user never pastes. The clipboard formats are documented: "If this was a cut operation then the preferred effect would be set to DROPEFFECT_MOVE". The target reports back with CFSTR_PERFORMEDDROPEFFECT / CFSTR_PASTESUCCEEDED ("delete-on-paste").
- **shortcut:** Win `Ctrl+X` (`Shift+Delete` is a cut only in text boxes; in the file list it is permanent delete) · Mac `⌘X`. Finder has no file cut; ⌘X in Finder works only for text. This is a core user requirement.
- **mac:** Write file URLs as in OPS-001 plus the marker item `<bundle-id>.preferred-drop-effect = move`. Keep an app-wide `ClipboardController` (`@MainActor`, observable) holding the cut set (file reference identity via `URLResourceValues.fileResourceIdentifierKey` plus the standardized path) and the `changeCount` we wrote. List, icon and tree cells observe it and draw ghosted items at `alphaValue = 0.5`, the same treatment as hidden files (VIEW area). Items dragged or moved away by other means leave the cut set (FSEvents update, OPS-003).
- **design:** Edit > Cut (⌘X), toolbar and context menu (`scissors`). Ghosting matches Windows. On a Mac, a dimmed icon reads naturally as "pending" (Finder dims items that are being copied or are hidden).
- **feasibility:** full
- **priority:** P0

#### OPS-003 · Cut-state lifecycle
- **id:** OPS-003
- **name:** When the ghosted cut state ends
- **windows:** The cut state ends when: (a) the cut is pasted, after which the clipboard is emptied and Paste becomes disabled; (b) anything else is copied or cut, in Explorer or in any other app (the clipboard content changes); (c) the source items disappear. Pressing Esc does **not** cancel a cut in Explorer **(verify)**. If the items were never pasted, nothing happens to them. A cut is not lost when the Explorer window closes, because the data lives on the system clipboard.
- **shortcut:** none
- **mac:** macOS has no pasteboard-changed notification. Poll `NSPasteboard.general.changeCount` (reading it never triggers the pasteboard privacy alert, OPS-012) on a 0.5 s timer while a cut is pending, and also on `NSApplication.didBecomeActiveNotification`. If the count differs from the stored value, clear the cut set and un-ghost. After a successful paste of a cut, call `clearContents()` (Windows parity) and clear the set. Our FSEvents watcher drops items that vanish. Stop the timer when no cut is pending.
- **design:** Optional **Mac extension** (P2): Esc in the file list cancels a pending cut when Esc has no other job there (no rename, no drag, no search to clear). This is a deliberate deviation, so it is off by default.
- **feasibility:** full
- **priority:** P0

#### OPS-004 · Paste
- **id:** OPS-004
- **name:** Paste (Ctrl+V): move or copy according to the clipboard
- **windows:** Pastes the clipboard's file objects into a **target folder**:
  - Ctrl+V in the file list pastes into the **currently open folder**, even when a subfolder is selected **(verify)**.
  - "Paste" in the context menu of a *folder item* (file list or navigation pane) pastes **into that folder**. "Paste" on the background pastes into the current folder.
  - Ctrl+V with focus in the navigation pane pastes into the selected tree folder.

  A cut clipboard (DROPEFFECT_MOVE) performs a **move**: a rename on the same volume, copy+delete across volumes. After it the clipboard is emptied. A copy clipboard performs a **copy** and the clipboard stays, so the user can paste again elsewhere. Pasting a cut into the folder it came from does nothing. Pasting a folder into itself or its subfolder raises "The destination folder is a subfolder of the source folder." (OPS-064). Name collisions go to the conflict dialog (OPS-059). Afterwards the pasted items are **selected** and scrolled into view (OPS-011). Paste is disabled (greyed) when the clipboard holds no file objects. It is also disabled in read-only locations (This PC root, search results, Recycle Bin view).
- **shortcut:** Win `Ctrl+V`, `Shift+Insert` · Mac `⌘V`. Also accept Finder's `⌥⌘V` ("Move Item Here"): it always moves, whatever the marker says. This keeps Finder muscle memory: copy in Finder with ⌘C, then move with ⌥⌘V in MacExplorer.
- **mac:** On paste, read `readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])` and our marker type. Move when the marker is `move` *and* the pasteboard `changeCount` still matches the cut we wrote; otherwise copy. The operation runs through the shared copy engine (OPS-041 and following). Compute the target folder from the responder: file list, background, folder item or tree node. Validate the Paste menu item cheaply with `NSPasteboard.general.availableType(from: [.fileURL])`, or with the `detect…` APIs if pasteboard privacy becomes enforced (OPS-012). Also accept file promises (OPS-007).
- **design:** Edit > Paste (⌘V). The title shows what will happen: "Paste Item" / "Paste 3 Items"; "Move Item Here" appears when ⌥ is held (Finder's alternate menu item via `isAlternate`). Toolbar and context menu (`doc.on.clipboard`).
- **feasibility:** full
- **priority:** P0

#### OPS-005 · Paste a copy into the same folder
- **id:** OPS-005
- **name:** Same-folder copy creates "name - Copy"
- **windows:** Copying and pasting items into the folder that already contains them (or Ctrl+drag within the same folder) never raises a conflict. Each copy gets a new name by the rule in OPS-006: `Report.docx` becomes `Report - Copy.docx`, then `Report - Copy (2).docx`, `Report - Copy (3).docx` and so on. Folders: `Photos` becomes `Photos - Copy`. A cut pasted into its own folder is a no-op, with no dialog.
- **shortcut:** `Ctrl+C` then `Ctrl+V` · Mac `⌘C` then `⌘V`, or ⌘D Duplicate (OPS-021)
- **mac:** In the copy engine, if source parent == destination folder (same `fileResourceIdentifier` of the parent) and the operation is a copy, generate a name with OPS-006 instead of raising a conflict. On APFS use `clonefile` / `copyfile(COPYFILE_CLONE)`, so the copy is instant and takes no space.
- **design:** Use Windows naming, not Finder's ("Report copy.docx", "Report copy 2.docx"). The naming must be localized (OPS-006).
- **feasibility:** full
- **priority:** P0

#### OPS-006 · Copy-name generation algorithm
- **id:** OPS-006
- **name:** Naming rule for "- Copy", "- Copy (n)" and "(n)" suffixes
- **windows:** Rules as observed in Windows 7 through 11 **(verify exact edge cases)**:
  - The suffix is inserted before the **last** extension: `archive.tar.gz` becomes `archive.tar - Copy.gz`. Names without an extension: `README` becomes `README - Copy`.
  - The first copy is ` - Copy`. Later copies use ` - Copy (n)` with the **lowest free n ≥ 2**.
  - Copying a copy nests: `Report - Copy.docx` becomes `Report - Copy - Copy.docx`.
  - "Keep both" in a conflict (OPS-061) uses ` (n)` with the lowest free n ≥ 2 (`photo (2).jpg`). The Windows 7 dialog said: "The file you are copying will be renamed 'filename (2).JPG'".
  - New items use ` (n)`: `New folder (2)` (OPS-095).
  - Shortcuts use ` - Shortcut` (OPS-101).
  - Localized: German Windows uses ` - Kopie`, ` - Kopie (2)`, `Neuer Ordner`, ` - Verknüpfung`.
- **shortcut:** none
- **mac:** One pure, unit-testable `UniqueNameGenerator` (`Sendable` struct) with strategies `.copySuffix`, `.numbered`, `.shortcutSuffix`. Inputs: base name, extension split (Mac rule: a leading-dot name such as `.gitignore` is a base name with no extension; `.tar.gz` counts as a single extension only when it is a known double extension (P2 option; default is the Windows last-dot rule)), existing-name probe, localized suffix strings from the string catalog. Rules:
  - Probe with the file system: `lstat` / `access` in the destination, not string compares, because APFS is case- and normalization-insensitive by default (probed: `volumeSupportsCaseSensitiveNames = false`).
  - Truncate the base name so the result stays ≤ 255 UTF-8 bytes (`NAME_MAX`, probed). Truncate on grapheme-cluster boundaries.
  - Race-safe creation: create with `O_EXCL` / `RENAME_EXCL` / `COPYFILE_EXCL`, and retry the next number on `EEXIST`.
- **design:** The suffixes come from the app's string catalog. English: " - Copy", " - Copy (%d)", " (%d)", " - Shortcut". German: " - Kopie", " - Kopie (%d)", " (%d)", " - Verknüpfung". Other languages fall back to English.
- **feasibility:** full
- **priority:** P0

#### OPS-007 · Paste or drop "virtual" file contents
- **id:** OPS-007
- **name:** Pasting file contents that are not files yet (CFSTR_FILEDESCRIPTOR / CFSTR_FILECONTENTS)
- **windows:** Sources such as Outlook attachments, items inside ZIP folders, phones (MTP) and some browsers provide CFSTR_FILEDESCRIPTOR + CFSTR_FILECONTENTS: names plus streams, with no path yet. Paste or drop into Explorer writes them as real files and goes through the normal conflict handling. Microsoft calls these formats "the preferred way to transfer Shell objects that are not stored as file-system files".
- **shortcut:** `Ctrl+V` / drop
- **mac:** The macOS equivalent is **file promises**. Read `NSFilePromiseReceiver` objects from the pasteboard (`readObjects(forClasses: [NSFilePromiseReceiver.self])`) or from the drop (`registerForDraggedTypes(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })`). Call `receivePromisedFiles(atDestination:options:operationQueue:reader:)` into a staging folder on the destination volume (`FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: dest, create: true)`). Then move the files into place through the conflict pipeline. This covers Mail attachments, Photos, Safari images and the Messages app. Show progress while the promises are fulfilled.
- **design:** Invisible to the user; it simply works like a paste or drop.
- **feasibility:** full
- **priority:** P1

#### OPS-008 · Paste raw clipboard data as a new file (Mac extension)
- **id:** OPS-008
- **name:** "Paste as new file" for images, text and URLs
- **windows:** Not built into Explorer. Pasting a bitmap or text into a folder does nothing, and Paste stays disabled. (PowerToys "Advanced Paste" adds it, but that is not Explorer.)
- **shortcut:** none in Windows · Mac: menu only, or ⌥⇧⌘V **(verify no conflict)**.
- **mac:** When the pasteboard has `public.png`/`public.tiff`, `public.utf8-plain-text`, `public.rtf` or `public.url` but no file URLs, offer "Paste as New File". It creates `Pasted Image.png` (ImageIO `CGImageDestination`), `Pasted Text.txt`, `Pasted Text.rtf` or `<title>.webloc`, with unique names from OPS-006, and enters rename mode. It only runs on the explicit menu command, so it counts as user-originated paste for pasteboard privacy.
- **design:** Edit > Paste as New File. Hidden when nothing suitable is on the pasteboard. Default on, because it does not change Windows semantics (plain ⌘V stays file-only).
- **feasibility:** full
- **priority:** P2

#### OPS-009 · Paste shortcut
- **id:** OPS-009
- **name:** Paste shortcut
- **windows:** Windows 10 Home tab > Clipboard > "Paste shortcut", and the classic context menu of the folder background ("Paste shortcut", under "Show more options" on Windows 11). It creates `.lnk` shortcuts to every clipboard item in the target folder, named `<name> - Shortcut` (OPS-101). It works for both copy and cut clipboards, does not consume a cut, and has no default key.
- **shortcut:** none in Windows · Mac: menu only (bindable). `⌃⌘A` is Finder "Make Alias" for the selection, so do not reuse it here.
- **mac:** For each clipboard URL create a Finder alias in the target: `url.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`. Symbolic links are an option (OPS-101). Name with OPS-006 `.shortcutSuffix`. Register undo.
- **design:** Edit > Paste Shortcut. The German menu item is "Verknüpfung einfügen".
- **feasibility:** full
- **priority:** P1

#### OPS-010 · Clipboard interoperability with Finder and other apps
- **id:** OPS-010
- **name:** Cut/copy/paste between MacExplorer, Finder and other apps
- **windows:** Explorer's formats are system-wide: a cut in Explorer can be pasted by any shell-aware app (for example Total Commander), and file copies can be pasted into Outlook (attachments), editors and so on.
- **shortcut:** —
- **mac:** Behaviour to implement and document:
  - Copy in MacExplorer, paste in Finder/Mail/Slack: works, because we write standard file URLs.
  - Copy in Finder, paste in MacExplorer: copies; ⌥⌘V moves.
  - Cut in MacExplorer, paste in Finder with ⌘V: Finder **copies**, because Finder ignores our marker. The ghosting stays until the pasteboard changes. With ⌥⌘V in Finder it moves. There is no API to make Finder honour a cut.
  - Pasting a copied file into a text field: most Mac apps paste the file name, path or the file itself; nothing to do.
  - No standard cut marker exists on macOS. Other file managers (Path Finder, ForkLift) use private types, which we may read as a P2 courtesy if they are documented.
- **design:** The user documentation explains the Finder limitation in one sentence.
- **feasibility:** partial (a cut is honoured only by MacExplorer itself; macOS has no system-wide cut semantics)
- **priority:** P0

#### OPS-011 · Selection after paste, drop and create
- **id:** OPS-011
- **name:** Newly pasted, dropped or created items become the selection
- **windows:** After paste or drop into the open folder, Explorer selects the new items and scrolls the first one into view. After New folder / New item it selects the item and starts rename (OPS-095). After undo, restored items are selected **(verify)**.
- **shortcut:** —
- **mac:** The copy engine reports produced URLs per operation. The view model of every tab showing the destination folder selects them after the FSEvents-driven refresh has included them. Match by resolved path, then scroll with `scrollRowToVisible` / `scrollToItems(at:scrollPosition:)`. Only the tab that started the operation moves its selection; other tabs just refresh.
- **design:** Same as Windows and Finder.
- **feasibility:** full
- **priority:** P1

#### OPS-012 · Pasteboard privacy compliance (Mac-specific)
- **id:** OPS-012
- **name:** Avoid macOS pasteboard access alerts
- **windows:** Not applicable (Windows has no clipboard privacy prompt for Explorer).
- **shortcut:** —
- **mac:** Since macOS 15.4 `NSPasteboard.accessBehavior` exists (`.default`, `.ask`, `.alwaysAllow`, `.alwaysDeny`). Apple's documentation says the General pasteboard asks upon programmatic access, but access that is "user originated and paste related" is always allowed. The enforcement was previewed but, according to reports, not switched on by default in macOS 26 **(verify on each release)**. Design so it never triggers:
  - Read pasteboard *contents* only inside the user's Paste / Paste Shortcut / drop actions.
  - Use `changeCount` (does not alert) for cut tracking.
  - Use `detect…` methods, `availableType(from:)` or `types` for menu validation. Test with the developer preview default `EnablePasteboardPrivacyDeveloperPreview` which types are safe.
- **design:** No UI; a test case in CHECK.md must verify that no alert appears during normal use.
- **feasibility:** full
- **priority:** P1

#### OPS-013 · Clipboard content from search results and libraries
- **id:** OPS-013
- **name:** Copy/cut from search results, libraries and virtual views
- **windows:** Items copied from a search result or library view are copied flat into the destination; items with the same name from different source folders collide with each other and raise the conflict dialog. A cut from a search result moves the items out of their many source folders.
- **shortcut:** —
- **mac:** The copy engine accepts sources from many parents. It detects collisions *between sources* before the start, as well as collisions with the destination, and routes them to the same conflict dialog. The Spotlight search view (SEARCH area) provides real URLs.
- **design:** —
- **feasibility:** full
- **priority:** P1

---

### 2. Copy path

#### OPS-014 · Copy as path
- **id:** OPS-014
- **name:** Copy as path (Ctrl+Shift+C)
- **windows:** Windows 11 context menu "Copy as path" (in 2026 Insider builds it moves into the new "Manage file" flyout, and the label may change). Command bar "…" (See more) > "Copy path". Windows 10 Home tab > "Copy path", and Shift+right-click "Copy as path". Ctrl+Shift+C has worked since 22H2. It puts the full path of each selected item on the clipboard as **text**, always wrapped in double quotes, even without spaces: `"C:\Users\Alex\Documents\Report.docx"`. With several items: one quoted path per line (CRLF). Folders have no trailing backslash. Library items resolve to their real path; network items use the UNC path.
- **shortcut:** Win `Ctrl+Shift+C` · Mac `⌥⌘C` (Finder's "Copy … as Pathname", so muscle memory works). `⇧⌘C` is Finder's "Go to Computer", which the NAV area uses for "This Mac"; it is **not** used for copy path by default. The user can rebind it.
- **mac:** `NSPasteboard.general` gets `setString(joined, forType: .string)`, text only (like Windows), joined with "\n" (LF is Mac convention). Formats (Preferences > "Copy as path format"):
  - **Quoted** (default, Windows parity): `"/Users/alex/My File.txt"`.
  - **Plain** (Finder style).
  - **Shell-escaped**: single-quoted with `'\''`, safe for zsh even with `$`, backticks and quotes.
  - **file:// URL** (`url.absoluteString`).

  Order = view order of the selection. Resolve symlinks? No: copy the path as displayed (Windows copies the item path, not the link target).
- **design:** Context menu "Copy as Path" and Edit > "Copy as Path" (⌥⌘C). A submenu "Copy Path As ▸" offers the other formats (P2), and holding ⌥ shows it, like Finder's ⌥-alternates. German: "Als Pfad kopieren".
- **feasibility:** full
- **priority:** P0

#### OPS-015 · Copy address from the address bar
- **id:** OPS-015
- **name:** Address bar "Copy address" / "Copy address as text"
- **windows:** Right-clicking the address bar (breadcrumb) offers "Copy address" (copies the folder as a file object, pasteable as a folder copy) and "Copy address as text" (plain path, no quotes), plus "Edit address". Clicking into the address bar shows the full path text, which can be selected and copied. (Owned by the NAV/address-bar area; listed here for the clipboard formats.)
- **shortcut:** `Alt+D`/`Ctrl+L` then `Ctrl+C` · Mac `⌘L` then `⌘C`
- **mac:** "Copy Address" writes the folder URL as `NSURL` (file object) *and* the plain path string; "Copy Address as Text" writes only the string.
- **design:** Breadcrumb context menu (see the NAV research file).
- **feasibility:** full
- **priority:** P1

#### OPS-016 · Copy name and other path variants (Mac extension)
- **id:** OPS-016
- **name:** Copy name / copy parent path / copy relative path
- **windows:** Explorer has no "Copy name" (users use F2 + Ctrl+C). PowerToys adds some variants.
- **shortcut:** none
- **mac:** Submenu entries write strings: "Copy Name", "Copy Name without Extension", "Copy Parent Folder Path", "Copy Path Relative to Home (~/…)".
- **design:** Inside "Copy Path As ▸" (P2). Holding ⌥ in the context menu reveals it.
- **feasibility:** full
- **priority:** P2

---

### 3. Move to, Copy to, Send to, Duplicate

#### OPS-017 · Move to
- **id:** OPS-017
- **name:** Move to (folder picker with recent destinations)
- **windows:** Windows 10 ribbon Home tab > Organize > "Move to ▾". The drop-down lists recent or frequent destinations (initially Desktop, Documents, Downloads, Music, Pictures, Videos, OneDrive, then folders the user recently moved or copied to), then "Choose location…". "Choose location…" opens the modal "Move Items" dialog: text "Select the place where you want to move '<name>'. Then click the Move button.", a folder tree rooted at Desktop / This PC, a "Make New Folder" button, and "Move" / "Cancel" **(verify exact strings)**. The classic Windows XP/7 Edit menu had "Move To Folder…". Windows 11's command bar and modern context menu have **no** Move to. It survives only in the Windows 10 ribbon, or through registry-added context-menu entries.
- **shortcut:** none (ribbon access keys `Alt, H, M`) · Mac: menu only (bindable). Suggestion for the plan: `⌃⌥⌘M`, which is unused by Finder and the system **(verify)**.
- **mac:** Edit > "Move To ▸" submenu:
  - Most-recently-used destinations (persist up to 10 in `UserDefaults` as bookmark data, so moved/renamed folders keep resolving; drop entries that no longer resolve).
  - Standard folders (Desktop, Documents, Downloads, Pictures, Music, Movies, iCloud Drive if present).
  - Separator, then "Choose Location…".

  Choose Location uses `NSOpenPanel`: `canChooseDirectories = true`, `canChooseFiles = false`, `canCreateDirectories = true` (gives a "New Folder" button), `prompt = "Move"`, `message = "Select the place where you want to move “<name>”. Then click the Move button."`. It runs as a sheet on the browser window. The operation then runs through the copy engine as a move.
- **design:** Available in the Edit menu, context menu ("Move To ▸"), and as an optional toolbar item. A **Mac extension** beyond Windows 11 (it restores the Windows 10 ribbon feature).
- **feasibility:** full
- **priority:** P1

#### OPS-018 · Copy to
- **id:** OPS-018
- **name:** Copy to (folder picker with recent destinations)
- **windows:** Same as OPS-017 with "Copy to ▾", "Copy Items" dialog, "Copy" button. Shares the recent-destination list with Move to **(verify: separate or shared list)**.
- **shortcut:** none · Mac: menu only, suggested `⌃⌥⌘C` **(verify)**.
- **mac:** As in OPS-017 with a copy operation. Use one shared MRU list (`RecentDestinationsStore`).
- **design:** Edit > "Copy To ▸".
- **feasibility:** full
- **priority:** P1

#### OPS-019 · Recent destinations list
- **id:** OPS-019
- **name:** MRU of move/copy destinations
- **windows:** The Move to / Copy to drop-downs remember recently used destination folders.
- **shortcut:** —
- **mac:** `RecentDestinationsStore` (actor): bookmark data plus display name, max 10, deduplicated by resolved path. Updated by Move To/Copy To, and optionally (P2) by any paste or drop. Includes a "Clear Recent Destinations" menu item.
- **design:** —
- **feasibility:** full
- **priority:** P2

#### OPS-020 · Send to
- **id:** OPS-020
- **name:** Send to submenu
- **windows:** The classic context menu (Windows 11: "Show more options" > "Send to") lists: "Bluetooth device", "Compressed (zipped) folder", "Desktop (create shortcut)", "Documents", "Fax recipient", "Mail recipient", then removable drives and network locations. Users add their own targets to the `shell:sendto` folder. Shift+right-click shows extra targets **(verify)**. Sending to a drive copies. "Desktop (create shortcut)" creates a shortcut. "Compressed (zipped) folder" creates a ZIP next to the items. The 2026 Insider context-menu settings page can hide or show built-in commands such as "Send to".
- **shortcut:** none
- **mac:** "Send To ▸" submenu:
  - "Compressed (zipped) Folder": ARCHIVE area; `ditto -c -k --sequesterRsrc --keepParent` or libarchive.
  - "Desktop (Create Shortcut)": alias on `~/Desktop`.
  - "Documents": copy.
  - "Mail Recipient": `NSSharingService(named: .composeEmail)` with the file URLs.
  - "AirDrop" (Mac replacement for "Bluetooth device"): `NSSharingService(named: .sendViaAirDrop)`.
  - Mounted removable and network volumes: `FileManager.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])` filtered by `volumeIsRemovableKey`/`volumeIsLocalKey`.
  - User targets: aliases in `~/Library/Application Support/<AppName>/SendTo/`, with a "Customize…" item that opens that folder.
  - "Fax recipient": not applicable.
- **design:** Context menu only, like Windows. Show the volume icon next to each drive target.
- **feasibility:** partial (Fax and Bluetooth have no direct equivalent; AirDrop replaces Bluetooth)
- **priority:** P1

#### OPS-021 · Duplicate (Mac extension)
- **id:** OPS-021
- **name:** Duplicate in place
- **windows:** Explorer has no Duplicate command. Users press Ctrl+C, Ctrl+V or Ctrl+drag within the folder, which gives the "- Copy" naming (OPS-005). **Note:** Windows `Ctrl+D` means *Delete* (move to Recycle Bin), not duplicate.
- **shortcut:** Mac `⌘D` (Finder "Duplicate"). Deliberately **not** mapped to delete, because a Mac user pressing ⌘D would lose files. Windows' `Ctrl+D` delete is dropped on purpose (documented conflict).
- **mac:** Copy engine, destination = source parent, naming = OPS-006 `.copySuffix` (Windows "- Copy" names, not Finder's "copy"). `COPYFILE_CLONE` on APFS makes it instant.
- **design:** File > Duplicate (⌘D), context menu.
- **feasibility:** full
- **priority:** P1

---

### 4. Drag and drop

#### OPS-022 · Default drop effect
- **id:** OPS-022
- **name:** Default operation when dragging without modifiers
- **windows:** Rule unchanged since 1989 (Raymond Chen, "Will dragging a file result in a move or a copy?"):
  - Source and destination **on the same drive**: **move**.
  - **Different drives**: **copy**.
  - Network shares, CD/DVD and other read-only sources always copy.
  - Dragging items from system folders such as Control Panel, or dropping onto the Start menu or toolbars, creates **shortcuts**.
  - Dragging a program file (`.exe`) creates a shortcut by default in many cases **(verify on 25H2)**.

  A source can override the default through `Preferred DropEffect` in the data object. The Recycle Bin as target always means delete.
- **shortcut:** —
- **mac:** In `draggingUpdated(_:)`, compute the default for the current target folder:
  - `sameVolume` = source and destination `URLResourceValues.volumeIdentifierKey` are equal (not string prefixes, because of APFS firmlinks between the System and Data volumes).
  - Same volume gives `.move`; otherwise `.copy`.
  - Sources on read-only volumes (`volumeIsReadOnlyKey`) give `.copy`.
  - Application bundles dragged from `/Applications` to a folder: Windows-like `.link` is possible, but Finder moves or copies apps. **Decision for the plan:** follow the volume rule. Program shortcuts are created explicitly with an alias.
  - Dropping onto the Trash target gives delete (OPS-033).
  - For drags from other apps, honour `draggingSourceOperationMask`, for example copy-only sources such as Mail.
- **design:** Same result as Finder, which also moves on the same volume and copies across volumes. Mac users therefore see no difference here.
- **feasibility:** full
- **priority:** P0

#### OPS-023 · Modifier keys while dragging
- **id:** OPS-023
- **name:** Force copy, move or link with modifier keys
- **windows:** `Ctrl` gives copy ("Create a copy in that location"), `Shift` gives move ("Move it to that location"), `Alt` or `Ctrl+Shift` gives a shortcut ("Create a shortcut to original file"). Modifiers can be pressed or released during the drag; the feedback updates live. Esc cancels the drag.
- **shortcut:** Win `Ctrl` / `Shift` / `Alt` (or `Ctrl+Shift`) · Mac default (macOS convention, Apple docs for `draggingSourceOperationMask`): `⌥` = copy, `⌘` = move, `⌥⌘` = link/alias. **Conflict:** the Windows *Alt* key is the Mac *Option* key, but it means copy on a Mac and shortcut on Windows.
- **mac:** Preference "Drag modifier keys":
  - **macOS** (default): ⌥ copy, ⌘ move, ⌥⌘ alias.
  - **Windows**: ⌘ copy (Ctrl→⌘ mapping), ⇧ move, ⌥ or ⌘⇧ alias.

  For drags inside our app, the source returns `true` from `ignoreModifierKeys(for:)` so AppKit does not narrow the mask. The destination reads `NSEvent.modifierFlags` in `draggingUpdated` and returns the operation. The system cursor badge follows the returned `NSDragOperation` (green "+" for copy, curved arrow for link, none for move). For drags that leave our app, the macOS convention always applies, because other apps (Finder) decide.
- **design:** Default to Mac conventions, because the user drags between MacExplorer, Finder and other apps and one rule must hold everywhere. Offer the Windows scheme for switchers. Document both in the Help.
- **feasibility:** full (the Windows scheme applies inside MacExplorer only)
- **priority:** P0

#### OPS-024 · Drop description label and cursor badges
- **id:** OPS-024
- **name:** "Move to X" / "Copy to X" / "Create link in X" feedback
- **windows:** Since Vista the drag image carries a *drop description* (DROPDESCRIPTION, CFSTR_DROPDESCRIPTION): a small label next to the cursor with an icon and text. The texts are "Move to ⸢folder⸥" and "Copy to ⸢folder⸥", and they change live when Ctrl is pressed (Old New Thing, 2021-05-13). "Create link in ⸢folder⸥" is used for links and "Open with ⸢App⸥" over programs. Over an invalid target the "no" cursor shows without text **(verify exact strings)**. Cursor icons: plus for copy, right arrow for move, curved arrow for link. The drag image shows a thumbnail stack with a count badge.
- **shortcut:** —
- **mac:** macOS cannot attach text to the system drag cursor. Inside our windows:
  1. Return the correct `NSDragOperation`, so the system badge is correct.
  2. Show a small floating label: a borderless, non-activating `NSPanel` at `.floating` level, following `NSEvent.mouseLocation` from `draggingUpdated`, hidden on `draggingExited`, `draggingEnded` and `concludeDragOperation`. Its text is "Move to Documents" / "Copy to Documents" / "Make Alias in Documents" / "Open with Preview", with SF Symbols `arrow.right`, `plus`, `arrow.turn.up.right` and `app`.
  3. The status bar shows the same text.

  Over other apps only the system badge appears.
- **design:** Style the label like a macOS tooltip or HUD (vibrancy, rounded, small system font), appearing about 16 pt below and right of the pointer. It can be turned off in Preferences.
- **feasibility:** partial (label only over MacExplorer windows)
- **priority:** P1

#### OPS-025 · Right-button drag menu
- **id:** OPS-025
- **name:** Right-drag: choose Copy here / Move here / Create shortcuts here / Cancel
- **windows:** Dragging with the **right** mouse button and releasing shows a menu at the drop point: "Copy here", "Move here", "Create shortcuts here", separator, "Cancel". The **bold** entry is the default that a left-drag would perform (from OPS-022 and `Preferred DropEffect`). Shell extensions can add entries, for example 7-Zip, or "Extract here" for archives. The operation runs only after a choice; Cancel or Esc does nothing.
- **shortcut:** right-drag · Mac: right-drag with a mouse; on a trackpad there is no right-drag, so offer the alternative preference "⌃-drag shows drop menu" **(verify it does not conflict with ⌃ link semantics in the chosen modifier scheme)**.
- **mac:** Start a dragging session from `rightMouseDragged(with:)` with `beginDraggingSession(with:event:source:)` (AppKit allows starting from the right-drag event). Record `isRightButtonDrag` in the app-wide drag context. In `performDragOperation`, return `true` quickly, then `DispatchQueue.main.async` to show an `NSMenu` at the drop location with `popUp(positioning:at:in:)`: "Copy Here", "Move Here", "Make Alias Here", separator, "Cancel". Mark the default item with bold (`attributedTitle`), and run the choice through the copy engine. Only drags that start in MacExplorer can be right-drags. External drags carry no button information.
- **design:** macOS menu styling. Wording: English "Copy Here", "Move Here", "Create Shortcuts Here" (Windows wording, title case) or "Make Alias Here" (Finder wording). **Decision for the plan:** "Create Shortcuts Here" matches the Windows terms used everywhere else in the app. German: "Hierher kopieren", "Hierher verschieben", "Verknüpfungen hier erstellen", "Abbrechen".
- **feasibility:** partial (mouse only; trackpads need the ⌃ alternative; only drags that start in MacExplorer)
- **priority:** P1

#### OPS-026 · Drop onto folders and items in the file view
- **id:** OPS-026
- **name:** Drop targets in the content area
- **windows:** Dropping on **empty space** targets the current folder. Dropping **onto a folder item** targets that folder, and the folder highlights while hovered. Dropping onto a *file* item targets the current folder, except for programs (OPS-031) and archives (OPS-032). In Details view the whole row is the target. Dropping onto the item being dragged, or onto a selected item of the same drag, is refused. Explorer does **not** spring-open folders in the content area when hovering.
- **shortcut:** —
- **mac:**
  - NSTableView/NSOutlineView (Details): `validateDrop` with `setDropRow(_:dropOperation: .on)` for folder rows, and retarget to the table (`setDropRow(-1, dropOperation: .on)`) for file rows and empty space. Draw the highlight with `draggingDestinationFeedbackStyle = .regular` for rows, and a custom whole-view highlight (focus-ring style) when the whole folder is the target.
  - NSCollectionView (Icons/Tiles): `validateDrop(_:proposedIndexPath:dropOperation:)` with `.on` for folders.
  - Aliases and symlinks that point to folders act as those folders (`URL.resolvingSymlinksInPath`, `URL(resolvingAliasFileAt:)`).
  - Packages (`isPackageKey`) are files, not targets. Exception: application bundles, see OPS-031.
- **design:** Optional **Mac extension** "Spring-loaded folders in the file list": hover, then the folder opens. It follows the system setting `com.apple.springing.enabled` / `com.apple.springing.delay` (global defaults) and defaults to *off* for Windows parity.
- **feasibility:** full
- **priority:** P0

#### OPS-027 · Drop onto breadcrumb segments
- **id:** OPS-027
- **name:** Drag files onto address-bar breadcrumb segments
- **windows:** Windows 10 allowed dropping onto any breadcrumb segment to move or copy into that ancestor folder. Early Windows 11 (22H2 Moment 4) lost it. It was restored in builds 22621/22631.3668 (KB5037853, Release Preview May 2024) and is present in 24H2/25H2. The segment highlights on hover. The same default and modifier rules apply.
- **shortcut:** —
- **mac:** Each breadcrumb segment view is an `NSDraggingDestination` for `.fileURL` and file promises. It highlights on `draggingEntered`, and its folder URL is the target. Optional spring-loading (hover, then navigate) via `NSSpringLoadingDestination`, off by default, because Windows does not navigate on hover.
- **design:** Highlight in the macOS selection style (accent-tinted capsule).
- **feasibility:** full
- **priority:** P1

#### OPS-028 · Drop onto navigation pane items, with auto-expand
- **id:** OPS-028
- **name:** Navigation pane as drop target
- **windows:** Tree folders, drives, Quick access/Home entries, libraries, network locations and the Recycle Bin accept drops, and the hovered node highlights. Hovering over a collapsed node **auto-expands** it after a short delay, and the tree auto-scrolls near the top/bottom edges. Dropping a *folder* onto the Quick access header or empty space pins it. Dropping *files* there is not possible (TheWindowsClub).
- **shortcut:** —
- **mac:** `NSOutlineView` data source: `outlineView(_:validateDrop:proposedItem:proposedChildIndex:)` returning an operation for folder nodes with `childIndex = NSOutlineViewDropOnItemIndex`. NSOutlineView auto-expands hovered items during a drag when the drop targets the item **(verify on macOS 26; otherwise implement with a 1.0 s hover timer via `NSSpringLoadingDestination`)**. Pinning when a folder is dropped between Quick access items: `proposedChildIndex >= 0` inside the Quick access section (NAV area). Trash node gives delete (OPS-033).
- **design:** Standard macOS sidebar drop highlight (rounded selection-style highlight).
- **feasibility:** full
- **priority:** P0

#### OPS-029 · Drop onto tabs
- **id:** OPS-029
- **name:** Hover a drag over a tab to switch to it, and drop onto a tab
- **windows:** While dragging files, hovering over an inactive Explorer tab activates it after a short delay, so the user can drop into that tab's folder **(verify on 25H2)**. Dropping directly on a tab header targets that tab's folder **(verify)**. Tab reorder and tear-out drags are separate (TAB area).
- **shortcut:** —
- **mac:** The tab strip views register for file types. `NSSpringLoadingDestination` on each tab: `springLoadingActivated` selects the tab. A drop on the tab header runs the operation into that tab's folder. Use the system spring-loading delay.
- **design:** Same as Finder's and Safari's spring-loaded tabs.
- **feasibility:** full
- **priority:** P1

#### OPS-030 · Drag onto another window / taskbar button
- **id:** OPS-030
- **name:** Bring a hidden window forward during a drag
- **windows:** Hovering a drag over an app's taskbar button brings that window to the front, so the user can drop into it.
- **shortcut:** —
- **mac:** Mac equivalents are system features: Mission Control while dragging (the F3 key, or a hot corner), Exposé, and dragging onto Dock icons (drops onto the MacExplorer Dock icon open the items). Nothing to build except: our Dock icon's drop opens dropped folders in new tabs (`application(_:open:)`).
- **design:** —
- **feasibility:** not-applicable (handled by macOS window management)
- **priority:** P2

#### OPS-031 · Drop onto programs and executables
- **id:** OPS-031
- **name:** Dropping files on an app opens them with that app
- **windows:** Dropping files onto an `.exe` or program shortcut launches the program with the files as command-line arguments. The label shows "Open with ⸢App⸥". Dropping onto a batch file runs it with the paths as arguments.
- **shortcut:** —
- **mac:** For `.app` bundles in the file list or tree:
  - Validate with `NSWorkspace.shared.urlsForApplications(toOpen:)` per URL, or LaunchServices `LSCanURLAcceptURL(item, app, .all, .default, &accepts)`.
  - Highlight only if all items can be opened (⌥⌘ forces "open anyway", as in Finder).
  - Perform with `NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())`.

  Unix executables and shell scripts (`isExecutableKey` and not a package): P2 option "Run script with dropped files as arguments". Always behind a confirmation dialog, run via `Process`, with output in a small sheet. Off by default for security.
- **design:** The label reads "Open with <App>" (OPS-024).
- **feasibility:** full for apps; partial for scripts
- **priority:** P1

#### OPS-032 · Drop onto archives
- **id:** OPS-032
- **name:** Dropping files onto a ZIP adds them to the archive
- **windows:** Explorer treats a `.zip` as a "Compressed (zipped) Folder": dropping files onto it copies them *into* the archive, with a progress dialog and a conflict prompt when a name exists. Newer formats (7z, TAR, via libarchive since 24H2) are read-only in Explorer **(verify: creation via "Compress to" only)**.
- **shortcut:** —
- **mac:** Cross-reference: ARCHIVE area. Implementation: `/usr/bin/zip -r -u <archive> <names>` run from the items' parent (keeps relative names), or libarchive-based rewrite. Only for `.zip`. Other formats refuse the drop.
- **design:** Label "Copy to <archive>.zip".
- **feasibility:** partial (update-in-place only for ZIP)
- **priority:** P2

#### OPS-033 · Drop onto Trash, drives and special targets
- **id:** OPS-033
- **name:** Special drop targets (Recycle Bin, drives, desktop)
- **windows:** Dropping onto the Recycle Bin (desktop icon or navigation item) deletes (recycles) the items. Shift+drop deletes permanently, with a confirmation. Dropping onto a drive copies into its root (different drive). Dropping onto "Desktop" moves or copies by the drive rule. Dropping onto a printer prints (legacy).
- **shortcut:** —
- **mac:**
  - Trash node in the sidebar, and the Dock Trash: when our drag ends on the Dock Trash (`draggingSession(_:endedAt:operation:)` with `.delete`), macOS moves the files to the Trash **(verify who performs the move; refresh either way)**. Our sidebar Trash target performs the OPS-075 delete; with ⌥ (Mac) or ⇧ (Windows scheme) it performs OPS-076, with confirmation.
  - Volumes: copy into the root.
  - Ejectable volumes dragged to Trash: eject (DRIVES area).
  - Printers: not applicable.
- **design:** Trash highlight like Finder's.
- **feasibility:** full (printers not applicable)
- **priority:** P1

#### OPS-034 · Drag from MacExplorer to other apps
- **id:** OPS-034
- **name:** Drag out: files for Finder, Mail, editors, Terminal, browsers
- **windows:** Dragging files out of Explorer gives other apps CF_HDROP and SHELLIDLIST data (attachments in mail, uploads in browsers and so on).
- **shortcut:** —
- **mac:** Each dragged item is an `NSDraggingItem` with `NSURL` as its `NSPasteboardWriting`. Terminal inserts escaped paths automatically. Browsers upload. Mail attaches. Source mask: `[.copy, .move, .link, .generic, .delete]` for `.outsideApplication`, and everything for `.withinApplication`. When the session ends with `.move` done by another app (for example Finder moving the files), refresh via FSEvents; no delete-on-paste logic is needed on macOS, because the target performs the move.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-035 · Drag into MacExplorer from other apps
- **id:** OPS-035
- **name:** Drops of files, promises, URLs and text from other apps
- **windows:** Files from other apps are copied or moved by the drive rule. Virtual files (Outlook, ZIP) are written out (OPS-007). A URL dragged from a browser creates an Internet shortcut (`.url` named after the page title). Plain text drops are not accepted (the old "Scrap" files were removed after XP) **(verify)**.
- **shortcut:** —
- **mac:** Register `.fileURL`, file-promise types, `.URL` and `.string`:
  - File URLs: normal copy engine.
  - Promises: OPS-007.
  - Web URL: create a `.webloc` (plist `{URL: string}`) named after `NSPasteboard` `public.url-name` or the host.
  - Text: **Mac extension** P2, create a `.txt` ("Text Clipping" is Finder's `.textClipping`; a plain `.txt` is more useful).
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-036 · Multi-item drag image with count badge
- **id:** OPS-036
- **name:** Drag image
- **windows:** The drag image is a translucent stack of the first thumbnails with a blue count badge ("3") for several items.
- **shortcut:** —
- **mac:** Give each `NSDraggingItem` its icon or thumbnail frame (`imageComponentsProvider`). Set `session.draggingFormation = .pile`, which makes AppKit draw the stacked pile with the system count badge automatically for several items. Set `animatesToStartingPositionsOnCancelOrFail = true`. Destinations inside our app may set `draggingFormation = .list` over the Details view (Finder behaviour).
- **design:** System look (the same as Finder).
- **feasibility:** full
- **priority:** P1

#### OPS-037 · Autoscroll, drag threshold and cancel
- **id:** OPS-037
- **name:** Autoscroll during drag, drag threshold, Esc
- **windows:** Hovering near the edge of a scrollable view scrolls it. A drag starts only after the mouse moves past the system drag threshold (SM_CXDRAG/SM_CYDRAG, default 4 px). Raymond Chen recommends raising the threshold rather than adding confirmations against accidental drags. Esc cancels, and the image snaps back.
- **shortcut:** `Esc`
- **mac:** Table and outline views autoscroll during drags. For the collection view, call `autoscroll(with:)` on the clip view from `draggingUpdated`, or implement a timer **(verify built-in behaviour)**. Threshold: AppKit's default drag start; for custom views compare the distance ≥ 4 pt before calling `beginDraggingSession`. Esc cancel is handled by the system.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-038 · Drags within the same folder
- **id:** OPS-038
- **name:** Dragging items within their own folder
- **windows:** A plain drag within the same folder onto empty space does nothing (in Icons view with Auto arrange off, it repositions icons). Ctrl+drag within the folder creates copies with the "- Copy" names (OPS-005). Alt+drag creates "- Shortcut" items.
- **shortcut:** `Ctrl`/`Alt` + drag
- **mac:** In `validateDrop`, if target folder == source folder: return `[]` (no badge) for move, and `.copy` / `.link` for copy / alias modifiers, which create copies or aliases in place. Free icon positioning is the VIEW area.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-039 · Invalid drop targets
- **id:** OPS-039
- **name:** Refused drops
- **windows:** Explorer refuses, with the "no" cursor: dropping a folder onto itself or its own descendant, dropping onto read-only locations (This PC root, search results, optical media without burning), and targets that don't accept the data. Dropping onto a folder without write permission is allowed at first and then fails with "Destination Folder Access Denied" (OPS-066) **(verify)**.
- **shortcut:** —
- **mac:** Return `[]` from `validateDrop`:
  - When the target is equal to or inside any dragged folder (compare resolved paths plus `fileResourceIdentifier`).
  - For read-only volumes (`volumeIsReadOnlyKey`).
  - For virtual views.

  Allow drops onto folders without write access. The engine then offers the admin path (OPS-066).
- **design:** No badge, and no highlight.
- **feasibility:** full
- **priority:** P0

#### OPS-040 · Drag Tray (share while dragging)
- **id:** OPS-040
- **name:** Windows 11 "Drag Tray" share targets
- **windows:** Windows 11 (2025 Insider, then 24H2/25H2 servicing) shows a "Drag Tray" at the top edge of the screen while a local file is dragged. The tray offers share targets (apps, Phone Link devices), and dropping on one shares the file **(verify details; knowledge, not re-checked in this session)**.
- **shortcut:** —
- **mac:** No system equivalent. Optional: a drop target "Share…" in the MacExplorer toolbar that opens `NSSharingServicePicker` for the dropped files. The regular Share command is in the SHARE area.
- **design:** Low value on a Mac, where Share is in the toolbar and context menu.
- **feasibility:** partial
- **priority:** P2

---

### 5. Copy engine, progress dialog and operation management

#### OPS-041 · Progress dialog: compact view
- **id:** OPS-041
- **name:** File operation progress window ("Fewer details")
- **windows:** Windows 8 and later show **one** progress window for all running operations (they used to be separate floating dialogs). This design is unchanged in Windows 10/11. Operations that finish in under about 1 s show no dialog **(verify threshold)**. Each operation row shows:
  - A header, for example "Copying 120 items from ⸢Downloads⸥ to ⸢Documents⸥". The source and destination names are **clickable links** that open those folders. Other verbs: "Moving …", "Deleting …", or "Discovering items…" and "Calculating…" before the totals are known.
  - The percentage text "45% complete".
  - A green progress bar.
  - Pause (II) and Cancel (X) buttons on the right.

  The window title shows the percentage ("45% complete"). A "More details" chevron sits at the bottom. The window closes itself when all operations finish. The 2025 Insider builds added dark-mode rendering for these dialogs: the bar is blue in dark mode, yellow when paused, red on error.
- **shortcut:** —
- **mac:** A single app-wide `FileOperationsWindowController`: an `NSPanel`, `.titled`, `.closable`, utility style off, not floating, `hidesOnDeactivate = false`, containing SwiftUI. The model is `FileOperationCenter` (`@MainActor @Observable`) with `[FileOperation]`. Each operation is an actor running on a background executor, publishing throttled progress (≤ 10 UI updates per second). Show the window only when an operation is still running after 1.0 s (avoids flashing). The title is "45% complete" for one operation and "2 operations – 37%" for several **(wording decision)**. Source and destination are `Link`-style buttons that open a new tab.
- **design:** Mac look: standard window with SwiftUI rows, `ProgressView(value:)` using the accent colour (not Windows green), and SF Symbols `pause.fill` / `play.fill` / `xmark.circle.fill`. Window > "File Operations" reopens it. There is no default shortcut: ⌥⌘L is Finder's Go > Downloads, which the NAV area will likely reuse. Closing the window **hides** it; the operations continue (Finder behaviour). A toolbar activity button (circular progress, like Safari downloads) appears in browser windows while operations run.
- **feasibility:** full
- **priority:** P0

#### OPS-042 · Progress dialog: "More details" view
- **id:** OPS-042
- **name:** Expanded progress with speed graph
- **windows:** "More details" expands each operation with:
  - An **area graph of transfer speed** whose x-axis is *percent complete* (not time), with a horizontal line and the label "Speed: 85.3 MB/s".
  - "Name: ⸢current file⸥".
  - "Time remaining: About 2 minutes" (or "Calculating…").
  - "Items remaining: 42 (3.2 GB)".

  "Fewer details" collapses it. The expanded or collapsed state is **sticky**: it is remembered for later operations (Windows 8 blog).
- **shortcut:** —
- **mac:**
  - Sample throughput every 250 ms from bytes-copied deltas (`COPYFILE_STATE_COPIED` in the `copyfile` data callback) and smooth with an EMA.
  - Swift Charts `AreaMark` + `LineMark` over (percent, MB/s), plus a `RuleMark` for the current speed.
  - Time remaining = remaining bytes / smoothed rate, rounded to Windows-like phrases through a localized formatter ("About 5 seconds", "About 2 minutes", "About 1 hour and 5 minutes"). Show "Calculating…" for the first 2 s or while discovery runs.
  - Sizes via `ByteCountFormatter` (`countStyle = .file`, decimal like Finder).
  - Persist the disclosure state in `UserDefaults`.
- **design:** A disclosure button "More Details" / "Fewer Details" with a chevron at the bottom. The graph uses the accent colour with 30% fill.
- **feasibility:** full
- **priority:** P1

#### OPS-043 · Several concurrent operations in one window
- **id:** OPS-043
- **name:** Stacked operations
- **windows:** Every new copy, move or delete started while others run is added as a new row in the same window. Each row has its own pause and cancel buttons, and conflicts in one operation do not block the others (Windows 8 design goals). There is no automatic queue: operations run in parallel (OPS-047).
- **shortcut:** —
- **mac:** `FileOperationCenter` runs operations concurrently (each on its own task, I/O on a dedicated serial `DispatchQueue` per operation, because `copyfile` is blocking). A conflict or error sheet belongs to its row; other operations continue. With many rows, use a scrollable `List` and cap the window height at about 60% of the screen.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-044 · Pause, resume and cancel
- **id:** OPS-044
- **name:** Pause/Resume and Cancel semantics
- **windows:** Pause stops the transfer. The bar turns yellow and the text becomes "Paused - 45% complete" **(verify)**. Resume continues where it stopped. Pausing some jobs speeds up the rest (Windows 8 blog). Cancel stops at once: items already copied **stay**, and the partially written file is removed. For a cut or move, items already moved stay at the destination. Cancel does not ask for confirmation.
- **shortcut:** —
- **mac:**
  - Pause: the `copyfile` status callback (`COPYFILE_STATE_STATUS_CB`, invoked per write for `COPYFILE_COPY_DATA`/`COPYFILE_PROGRESS`, and at `COPYFILE_START`/`FINISH` per item) blocks on a condition variable while paused.
  - Cancel: the callback returns `COPYFILE_QUIT`. That aborts, and `errno = ECANCELED` for the data stage (man copyfile). Then unlink the partial destination file. Clones cannot be paused mid-file (they are instant).
  - Deletes: the `removefile` callbacks (`REMOVEFILE_STATE_STATUS_CALLBACK`) return `REMOVEFILE_STOP`.
  - Register undo only for the completed part.
- **design:** Paused rows show a yellow or orange progress tint (`.tint(.orange)`) and the text "Paused – 45% complete". Cancel uses `xmark.circle.fill`, no confirmation (Windows parity).
- **feasibility:** full
- **priority:** P0

#### OPS-045 · Taskbar progress
- **id:** OPS-045
- **name:** Progress on the taskbar button
- **windows:** The Explorer taskbar button fills green with the overall progress (ITaskbarList3): yellow when paused, red on error or waiting for a conflict decision.
- **shortcut:** —
- **mac:**
  - Dock tile: `NSApp.dockTile.contentView` = a custom view drawing the app icon plus a progress bar along the bottom (like the Safari download bar), then `display()` (≤ 2 per second). `badgeLabel` = number of operations waiting for user input (conflicts or errors). Bar colours: accent (running), orange (paused), red (needs attention).
  - `NSApp.requestUserAttention(.informationalRequest)` when a conflict needs a decision while the app is inactive.
- **design:** Standard Mac pattern (Safari/Finder downloads).
- **feasibility:** full
- **priority:** P1

#### OPS-046 · Discovery and pre-flight checks
- **id:** OPS-046
- **name:** "Discovering items" / "Calculating" and free-space check
- **windows:** Before copying, Explorer enumerates the sources ("Discovering items…"), sums the sizes, and checks free space on the destination. If the space is short, it shows "There is not enough space on ⸢Volume⸥. ⸢X GB⸥ is needed to copy these items. Delete or move files so you have enough space." with "Try again" / "Cancel" **(verify exact text)**. It also checks for FAT32's 4 GB file limit (OPS-069). Time remaining shows "Calculating…" until enough data exists.
- **shortcut:** —
- **mac:**
  - Discovery: `FileManager.enumerator(at:includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isUbiquitousItemKey], options: [], errorHandler:)`, or an `fts`/`getattrlistbulk` walker for speed. It runs in the same operation, streaming totals to the UI.
  - Free space: `volumeAvailableCapacityForImportantUsageKey` (includes purgeable space) against the sum of `totalFileAllocatedSize`. Skip the check when the copy will be an APFS clone on the same volume (`volumeSupportsFileCloningKey`), because clones use no space until modified. Moves within a volume also skip it.
  - Max file size: `volumeMaximumFileSizeKey` (probed: APFS reports 2^55−1, FAT32 reports 4 GiB−1).
- **design:** Pre-flight failures appear as a sheet on the progress row (OPS-065 style).
- **feasibility:** full
- **priority:** P0

#### OPS-047 · Parallelism and queueing
- **id:** OPS-047
- **name:** Concurrent operations vs queue
- **windows:** Explorer runs all operations **concurrently** and has no automatic queue ("Not implemented: automatic queue based on physical disk conflicts", Windows 8 blog). Users pause jobs by hand to prioritise. Within one operation, files are copied one after another.
- **shortcut:** —
- **mac:** Default: concurrent operations; sequential files within an operation (predictable order, same as Windows). **Mac extension** (P2) preference: "Queue operations that use the same disk". Operations whose source or destination share a physical device (`volumeIdentifier`, or the whole-disk BSD name via DiskArbitration `DADiskCopyWholeDisk`) wait in a queue, shown as "Waiting…" with a "Start now" button.
- **design:** —
- **feasibility:** full
- **priority:** P2

#### OPS-048 · Network interruption handling
- **id:** OPS-048
- **name:** Auto-pause and resume on network loss
- **windows:** Since Windows 8, copy jobs to or from network locations **pause** when the connection changes or drops. They resume automatically when it returns, including after switching between wired and Wi-Fi, and across standby.
- **shortcut:** —
- **mac:**
  - On `ENETDOWN`, `ENETUNREACH`, `ETIMEDOUT`, `ENOTCONN`, `EIO` or `ESTALE` for sources or destinations on `smbfs`, `afpfs`, `nfs` or `webdav` (`statfs.f_fstypename`, or `volumeTypeNameKey`), put the operation in "Waiting for network" instead of failing.
  - Watch `NWPathMonitor` and `NSWorkspace.didMountNotification` / `didUnmountNotification`. On reconnect (re-mount with the same URL, or `NetFSMountURLAsync` if we mounted it), restart the current file from zero, or from its offset via `fcopyfile` on opened descriptors (P2), and continue.
  - A "Retry now" / "Cancel" choice appears after 60 s.
- **design:** The row text reads "Waiting for network…" with a spinner.
- **feasibility:** partial (resuming depends on the share re-mounting at the same path)
- **priority:** P1

#### OPS-049 · Sleep prevention and quit protection
- **id:** OPS-049
- **name:** Keep the Mac awake and protect running operations
- **windows:** Explorer's copy engine keeps the system from idle sleep while copying **(verify)**. Operations belong to explorer.exe, so closing the window does not stop them.
- **shortcut:** —
- **mac:**
  - While any operation runs: `ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled, .automaticTerminationDisabled], reason: "Copying files")`.
  - `applicationShouldTerminate(_:)` returns `.terminateLater` and shows an alert: "3 file operations are still in progress. If you quit now, they will be stopped." with the buttons [Quit Anyway] [Cancel]. Cancel is the default; "Quit Anyway" uses the destructive style.
  - Closing browser windows never stops operations.
- **design:** HIG-compliant alert with verbs as button titles.
- **feasibility:** full
- **priority:** P0

#### OPS-050 · Completion notifications and sounds
- **id:** OPS-050
- **name:** Notify when long operations finish
- **windows:** No completion sound by default. The dialog simply closes. Error and conflict dialogs play the default system sound. The Recycle Bin has "Empty Recycle Bin" sound events **(verify)**.
- **shortcut:** —
- **mac:** **Mac extension**:
  - `UNUserNotificationCenter` local notification ("Copied 1,204 items to Documents", "Copy failed: 3 items were skipped") when an operation longer than 10 s finishes while MacExplorer is not active. Ask for authorization lazily the first time. The notification action "Show" opens the destination.
  - Sounds: play the Finder "move to trash" sound when items are trashed (`/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/move to trash.aif`, present on macOS 27 (probed); load by path with a fallback to silence), and "empty trash.aif" for emptying the Trash. Play them only when the global default `com.apple.sound.uiaudio.enabled` is true ("Play user interface sound effects"). Use `NSSound.beep()` on errors.
- **design:** Preferences > General > "Notify when long operations finish" (default on).
- **feasibility:** full
- **priority:** P2

#### OPS-051 · Progress visible to other apps
- **id:** OPS-051
- **name:** Publish per-file progress (Finder progress overlays)
- **windows:** Explorer shows in-progress state only in its own dialog. Partially copied files look normal.
- **shortcut:** —
- **mac:** **Mac extension**: for each top-level destination item, create `Progress(totalUnitCount: bytes)` with `kind = .file`, `fileOperationKind = .copying` (or `.moving`, `.downloading`), and `setUserInfoObject(destURL, forKey: .fileURLKey)`. Set `isCancellable = true` with a `cancellationHandler` that cancels our operation, then call `publish()` and `unpublish()` when done. Finder then shows a progress bar and a cancel (x) button on the destination item.
- **design:** Matches what Finder users expect.
- **feasibility:** full
- **priority:** P2

#### OPS-052 · Dialog theming
- **id:** OPS-052
- **name:** Light/dark rendering of operation dialogs
- **windows:** Windows 11 rendered copy, move and delete dialogs light-only until the 2025 Insider builds (26100.5061 / KB5064081 and the 26200/26220 series) added dark mode for the compact and expanded progress views, conflict dialogs and error dialogs.
- **shortcut:** —
- **mac:** Automatic with AppKit and SwiftUI semantic colours. No work beyond using semantic colours (`Color.accentColor`, `.secondary`, `NSColor.windowBackgroundColor`). Supports Liquid Glass materials on macOS 26 where appropriate.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-053 · Move and copy mechanics
- **id:** OPS-053
- **name:** Same-volume move, cross-volume move, copy, clone
- **windows:**
  - A move on the same volume is a **rename** (instant; NTFS permissions are kept).
  - A move across volumes is **copy then delete the source**, item by item. A source folder is deleted only after all its contents moved, so skipped items keep their folder.
  - A copy uses CopyFile2. On ReFS/Dev Drive volumes Windows 11 24H2 uses **block cloning** for copies **(knowledge; verify)**.
- **shortcut:** —
- **mac:**
  - Same volume (equal `volumeIdentifier`): `renamex_np(src, dst, RENAME_EXCL)`. Atomic, and fails with `EEXIST` instead of overwriting (probed: `EEXIST` onto an existing file, success on a case-only rename). A conflict then goes to OPS-059.
  - Cross volume: copy the item (below), verify, then `unlink` / `removefile` the source per item. On error, keep the source.
  - Copy: per file `copyfile(src, dst, state, COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_EXCL | COPYFILE_NOFOLLOW_SRC)` (clone on APFS, fallback copy with progress callbacks; progress callbacks are not called for clones). `COPYFILE_DATA_SPARSE` keeps sparse files sparse.
  - Walk directories ourselves (openat-based, OPS-057), creating directories with `mkdir` and applying directory metadata (times, flags, ACL) **after** their contents are copied (as `COPYFILE_RECURSE_DIR_CLEANUP` does).
  - `FileManager.copyItem` is not used: it has no progress, pause or conflict hooks.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-054 · Metadata preservation
- **id:** OPS-054
- **name:** Timestamps, attributes, permissions and extended metadata on copy and move
- **windows:**
  - Copy: *Date modified* is kept; *Date created* becomes the time of the copy; *Date accessed* is now.
  - Attributes (read-only, hidden, archive) are copied.
  - NTFS permissions: a copy **inherits** the destination folder's permissions. A move within the same volume **keeps** its permissions. A move to another volume inherits (Microsoft KB 310316).
  - Alternate data streams (including Mark-of-the-Web `Zone.Identifier`) are copied between NTFS volumes. If the destination (FAT) can't hold them, Explorer asks "Are you sure you want to copy this file without its properties?" / "The file '⸢x⸥' has properties that can't be copied to the new location.", with [Yes] [Skip] [Cancel] and "Do this for all current items" **(verify)**.
- **shortcut:** —
- **mac:**
  - `COPYFILE_ALL` = DATA + STAT (mode, flags, mtime/atime) + XATTR (Finder info, tags, resource forks, quarantine) + ACL.
  - **Probed:** on macOS 27, `copyfile(COPYFILE_ALL)` sets the copy's **creation date equal to its modification date**, so the original creation date is lost. `clonefile`, `COPYFILE_CLONE` and `FileManager.copyItem` (clone) keep it. After a non-clone copy, set `creationDate` explicitly (`URLResourceValues.creationDate`, or `setattrlist(ATTR_CMN_CRTIME)`) **before** restoring the `uchg` flag.
  - **Decision:** keep both dates (Finder behaviour). A Preferences option (P2) "Give copies a new creation date (Windows behaviour)" is available.
  - Ownership becomes the current user (no root).
  - ACLs are copied (Finder-like; differs from Windows inheritance). Document this.
  - Non-Mac destinations (`msdos`, `exfat`, some `smbfs`): xattrs are written as AppleDouble `._name` files by the system. Option (P2) "Don't create ._ files on non-Mac volumes": drop `COPYFILE_XATTR`, and then show the Windows-style "copy without its properties?" prompt when tags or resource forks would be lost.
  - Quarantine: keep it (Mark-of-the-Web parity).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-055 · Encryption loss warning
- **id:** OPS-055
- **name:** Copying EFS-encrypted files to non-encrypting destinations
- **windows:** EFS-encrypted files copied to FAT or network destinations prompt "Confirm Encryption Loss — Are you sure you want to copy this file without encryption?" with "Do this for all current items".
- **shortcut:** —
- **mac:** macOS has no per-file encryption (FileVault and APFS encryption are per volume). Optional P2 warning when copying from an encrypted volume (`volumeIsEncryptedKey`) to an unencrypted removable volume, off by default.
- **design:** —
- **feasibility:** not-applicable (no per-file encryption on macOS; optional volume-level warning)
- **priority:** P2

#### OPS-056 · Links, packages, hard links, sparse and special files
- **id:** OPS-056
- **name:** Copying non-regular items
- **windows:** `.lnk` shortcuts are ordinary files and are copied as files. Explorer copying a directory symbolic link or junction copies the **target's contents** **(verify)**. Hard links become independent files.
- **shortcut:** —
- **mac:**
  - Symlinks: copied **as links** (`COPYFILE_NOFOLLOW_SRC`), the Finder behaviour. **Decision:** follow Finder, and document it.
  - Aliases: ordinary files.
  - Packages (`.app`, `.rtfd`, `.pages`, `.photoslibrary`): copied as directories but **presented as one item**. Counts and conflicts treat a package as a file, never merged (see OPS-062).
  - Hard links: become separate files (as with Windows). A P2 option keeps link groups within one operation via an inode map.
  - Sparse files: `COPYFILE_DATA_SPARSE`.
  - FIFOs, sockets and device nodes: skip with an error row "⸢name⸥ is a special file and can't be copied."
  - Firmlinked system paths: resolved normally.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-057 · Long path and long name handling
- **id:** OPS-057
- **name:** Paths beyond system limits
- **windows:** Explorer is still limited to MAX_PATH (260 characters) even when `LongPathsEnabled` is set. Deep copies fail with "Destination Path Too Long" (OPS-068). NTFS component names can have up to 255 UTF-16 units.
- **shortcut:** —
- **mac:**
  - `NAME_MAX` = 255 **bytes** in UTF-8 per component (probed, `pathconf`). HFS+ counts 255 UTF-16 units.
  - `PATH_MAX` = 1024 for absolute-path syscalls (probed), but APFS trees can be deeper. The engine uses **descriptor-relative** traversal (`openat`, `fstatat`, `mkdirat`, `renameatx_np`, `unlinkat`, `fcopyfile` on open fds), so no absolute path is ever passed to the kernel and there is no PATH_MAX limit. `removefile` supports `REMOVEFILE_ALLOW_LONG_PATHS`.
  - Name generation truncates to ≤ 255 bytes (OPS-006).
  - Only a destination component longer than the destination's `pathconf(_PC_NAME_MAX)` (for example FAT's 255 UTF-16 units, or SMB server limits) is an error.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-058 · Cloud placeholder files
- **id:** OPS-058
- **name:** Copying or moving online-only (dataless) files
- **windows:** Copying OneDrive "online-only" (Files On-Demand) files downloads them first. Moving within the same OneDrive is a rename. Deleting OneDrive files may warn that they will be removed from all devices **(verify wording)**.
- **shortcut:** —
- **mac:**
  - iCloud Drive and File Provider domains: dataless files (`URLResourceValues.ubiquitousItemDownloadingStatusKey` = `.notDownloaded`, `fileContentIdentifier`) are downloaded when read. The engine shows a "Downloading from ⸢provider⸥…" phase for them. Trigger `FileManager.startDownloadingUbiquitousItem(at:)`, observe with `NSMetadataQuery` (ubiquitous scopes) or file coordination, then copy.
  - Use `NSFileCoordinator` (`coordinate(readingItemAt:options: .forUploading…)`, or writing with `.forMoving`) for items in File Provider domains, so providers see moves and renames correctly.
  - Moves within the same domain: rename. Deleting from iCloud Drive: trash via `FileManager.trashItem`, which the provider syncs.
- **design:** —
- **feasibility:** partial (behaviour of third-party File Provider domains varies)
- **priority:** P1

---

### 6. Name conflicts and folder merge

#### OPS-059 · "Replace or Skip Files" dialog
- **id:** OPS-059
- **name:** Simple conflict resolution dialog
- **windows:** When files being copied or moved collide with existing names, Windows 8 and later show **one** batched dialog, titled "Replace or Skip Files":
  - Header: "Copying ⸢n⸥ items from ⸢Source⸥ to ⸢Destination⸥" (links).
  - Main instruction: "The destination has ⸢n⸥ files with the same names", or for one file "The destination already has a file named '⸢name⸥'" **(verify)**.
  - Three command-link options:
    - "Replace the files in the destination" (singular: "Replace the file in the destination").
    - "Skip these files" (singular: "Skip this file").
    - "Let me decide for each file" (singular: "Compare info for both files"). Access key Alt+L.
  - A "More details" toggle.

  Design intent, from the "Designing the Windows 8 file name collision experience" blog: one-click bulk "Replace all" / "Skip all", with a secondary detailed dialog. There is no "Keep both" at this level; it is only available through the detailed dialog (Old New Thing 2019-06-04). The dialog is attached to its operation. Other operations keep running.
- **shortcut:** Win: access keys Alt+R / Alt+S / Alt+L **(verify R and S)**. Closing the dialog (X or Esc) cancels the operation **(verify)**. Mac: ⌘R, ⌘S and ⌘L as key equivalents on the three buttons. There is deliberately no default button, so Return does nothing, which avoids accidental data loss. Esc means "Stop", which cancels the operation.
- **mac:** A SwiftUI sheet attached to the progress window (the window is shown if hidden; if the app is inactive, bounce the Dock with `requestUserAttention`). The conflict list comes from the engine: the engine pre-scans the top level, and nested conflicts found during folder merges are batched per operation (continue the non-conflicting items while waiting, like Windows). The options are three large buttons with SF Symbols: `arrow.triangle.2.circlepath` (Replace), `arrow.uturn.forward` (Skip), `list.bullet.rectangle` (Let me decide).
- **design:** Mac styling with Windows wording. German **(verify)**: "Dateien ersetzen oder überspringen", "Die Dateien im Ziel ersetzen", "Diese Dateien überspringen", "Für jede Datei einzeln entscheiden". **Do not copy Finder's** "An item named X already exists… [Keep Both] [Stop] [Replace]" per-file alert; Windows' batch approach is the requirement.
- **feasibility:** full
- **priority:** P0

#### OPS-060 · "File Conflicts" detailed dialog
- **id:** OPS-060
- **name:** Let me decide for each file / Compare info for both files
- **windows:** A second dialog, titled "⸢n⸥ File Conflicts":
  - Question: "Which files do you want to keep?"
  - Hint: "If you select both versions, the copied file will have a number added to its name."
  - Two columns with header checkboxes, "Files from ⸢Source⸥" and "Files already in ⸢Destination⸥". Clicking a header selects the whole column.
  - One block per conflict: the file name as a header, then for each side a **checkbox**, a **thumbnail**, the **date/time** on one line, and the **size**. The **newer** date and the **larger** size are shown in **bold** (no adjectives such as "newer").
  - No row is preselected. A row with neither box checked is **skipped**. Only the source box means replace. Only the destination box means keep the existing file. Both boxes mean **keep both** (OPS-061).
  - Footer checkbox: "Skip ⸢n⸥ files with the same date and size".
  - Buttons: "Continue" and "Cancel".
  - Interactions: the click target covers the checkbox, the thumbnail and the text. Double-clicking a thumbnail **opens the file**. Right-clicking a thumbnail shows the **standard context menu**. Hovering shows the full path. The blue Source/Destination names are links that open the folders.
  - The list is virtualized; it is designed for thousands of conflicts and technically supports millions.
- **shortcut:** Space toggles the focused checkbox · Mac same.
- **mac:**
  - SwiftUI sheet with a `List` (lazy) of `ConflictRow` models (`Sendable` struct: source/destination URL, size, modification date).
  - Thumbnails from `QLThumbnailGenerator.shared.generateBestRepresentation(for: .init(fileAt:size: CGSize(48,48), scale:, representationTypes: .thumbnail))`, cached, requested only for visible rows.
  - Bold for the newer/larger value.
  - Header toggles are tri-state (`Toggle` with mixed state, or `NSButton` `allowsMixedState`).
  - Footer toggle counts pairs with equal size and equal modification date (1 s tolerance for FAT's 2 s resolution).
  - Double-click opens with `NSWorkspace.open`. A context menu reuses the app's item menu. `.help(path)` shows tooltips. The folder links open a new tab.
- **design:** Resizable sheet, minimum 560×420 pt. "Continue" is the default button (Return). "Cancel" uses Esc.
- **feasibility:** full
- **priority:** P0

#### OPS-061 · Keep both naming
- **id:** OPS-061
- **name:** "Keep both" renames the incoming file with (n)
- **windows:** When both versions are kept, the **incoming** file gets ` (n)` before the extension with the lowest free n ≥ 2: `photo.jpg` becomes `photo (2).jpg`, then `photo (3).jpg`. The existing file is untouched. For a move, the source is moved under the new name.
- **shortcut:** —
- **mac:** `UniqueNameGenerator.numbered` (OPS-006). Create with `COPYFILE_EXCL` / `RENAME_EXCL` and retry on `EEXIST`.
- **design:** Windows naming, not Finder's ("photo 2.jpg").
- **feasibility:** full
- **priority:** P0

#### OPS-062 · Folder merge and "Confirm Folder Replace"
- **id:** OPS-062
- **name:** Copying a folder onto an existing folder of the same name
- **windows:**
  - **Merge**, never replace: the contents are combined, and only colliding *files* raise OPS-059.
  - Windows 8 and later merge **silently**, because the Folder Options > View setting **"Hide folder merge conflicts"** is **checked by default** (registry `HKCU\…\Explorer\Advanced\HideMergeConflicts` = 1).
  - When unchecked, the "Confirm Folder Replace" dialog appears for each colliding folder, with both folders' details and "Do this for all current items". Message: "This destination already contains a folder named '⸢name⸥'." followed by "If any files have the same names, you will be asked whether you want to replace those files." and "Do you still want to move or copy the folder?" **(wording verify)**. Buttons: [Yes] [Skip] [Cancel] (the button set and the "Do this for all current items" checkbox are confirmed).
  - The setting does not affect file conflicts.
- **shortcut:** —
- **mac:**
  - Merge recursively in the engine: when the destination directory exists, descend and continue.
  - Preference "Hide folder merge conflicts" (Folder Options area), default **on**. When off, show a sheet with the Windows text and both folders' icons, created and modified dates, and [Yes] [Skip] [Cancel] plus "Do this for all current items".
  - **Packages are never merged:** a package conflict is treated as a file conflict. Neither are directories whose destination is a file or the other way round (OPS-063).
  - **Never use Finder's semantics**: Finder's "Replace" on a folder deletes the existing folder's contents, and Finder offers Merge only with ⌥ held.
- **design:** Document this difference in the Help ("MacExplorer merges folders like Windows").
- **feasibility:** full
- **priority:** P0

#### OPS-063 · File/folder type collision
- **id:** OPS-063
- **name:** A file and a folder with the same name
- **windows:** A folder and a file cannot share a name in one directory. Creating or renaming into such a collision shows "There is already a file with the same name as the folder name you specified. Specify a different name." (or the reverse) **(verify exact variants)**. During copy the item is reported as a conflict that cannot be merged **(verify)**.
- **shortcut:** —
- **mac:** The engine detects a type mismatch (`lstat` kinds differ) and offers only [Skip] / [Keep Both] / [Cancel] in a dedicated sheet, never Replace-by-merge. Replace is allowed for file-onto-file only. Folder-onto-file replace is allowed only in the detailed dialog when explicitly chosen, and moves the replaced item to the Trash.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-064 · Same source and destination; destination inside source
- **id:** OPS-064
- **name:** Self-referential operations
- **windows:**
  - Copying a folder into itself or a descendant shows an "Interrupted Action" dialog: "The destination folder is a subfolder of the source folder." with [Skip] [Cancel] **(verify title)**.
  - Moving an item into the folder it is already in: nothing happens.
  - Copying a file onto itself through a different path (a symlink) shows "The source and destination file names are the same." **(verify)**.
  - Case-sensitivity: copying `a.txt` and `A.txt` from a case-sensitive source into a case-insensitive destination causes a conflict between the sources.
- **shortcut:** —
- **mac:** Before start, check each source against the destination by resolved path and `fileResourceIdentifier` (catches symlinks, firmlinks and hard links). Moves into the same parent are dropped silently. Descendant targets give the Windows text with [Skip] [Cancel]. Case and normalization collisions: the file system detects them (`EEXIST` with `COPYFILE_EXCL`), and they are routed to OPS-059.
- **design:** —
- **feasibility:** full
- **priority:** P0

---

### 7. Errors during operations

#### OPS-065 · Error dialog framework
- **id:** OPS-065
- **name:** Try Again / Skip / Cancel with "Do this for all current items"
- **windows:** Errors pause the affected operation and show an "Interrupted Action"-style dialog attached to the progress window:
  - A title (for example "File Access Denied").
  - The item with icon or thumbnail, name, type, size and date.
  - A message.
  - Buttons [Try Again] [Skip] [Cancel].
  - A **"Do this for all current items"** checkbox when more items remain.
  - "More details"/"Fewer details".
  - Unknown errors show "An unexpected error is keeping you from copying the file. If you continue to receive this error, you can use the error code to search for help with this problem." and "Error 0x8007…: ⸢system message⸥" **(verify)**.
- **shortcut:** access keys (T, S) · Mac ⌘T / ⌘S **(verify free)**, Esc = Cancel.
- **mac:**
  - `OperationError` enum mapped from POSIX `errno` / `NSError` (`NSCocoaErrorDomain`, `NSPOSIXErrorDomain`) to a Windows-style category (see OPS-066 to OPS-074).
  - A SwiftUI sheet per operation row, with thumbnail via QuickLook and "Do this for all current items" storing a per-operation policy per error category.
  - "More Details" shows the domain, code, `localizedDescription` and the full path.
  - Skipped items are collected into a final summary ("3 items were skipped") with a "Show" list.
- **design:** HIG: button titles are verbs, and "Try Again" is the default. Keep Windows' wording for titles and messages, with Mac terms (Trash, not Recycle Bin; Mac, not PC).
- **feasibility:** full
- **priority:** P0

#### OPS-066 · Access denied and administrator elevation
- **id:** OPS-066
- **name:** File/Folder/Destination Access Denied (UAC "Continue")
- **windows:**
  - "Destination Folder Access Denied — You need permission to perform this action", or "You'll need to provide administrator permission to copy to this folder" with a **[Continue]** button with the UAC shield (elevates), plus [Skip] [Cancel].
  - "File Access Denied — You require permission from ⸢principal⸥ to make changes to this file".
  - "Folder Access Denied".
  - Try Again re-attempts after the user fixes the permissions.
- **shortcut:** —
- **mac:**
  - `EACCES`/`EPERM` on POSIX permissions: show the Windows-style dialog. **[Continue]** (admin) runs the item through a **privileged helper**: `SMAppService.daemon(plistName:)` registered on first use, the user approves it in System Settings > General > Login Items & Extensions, the helper talks over XPC with code-signing requirement checks, and each elevation is authorized with `AuthorizationCreate` for a custom right (Touch ID capable). The helper runs only the same copy, move, delete or rename primitives, with path validation.
  - **SIP-protected** paths (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`; `SF_RESTRICTED` flag): no Continue button. Message: "“⸢name⸥” can't be modified because it's protected by macOS."
  - **App Management** (macOS 13+): writing inside another developer's `.app` gives `EPERM`. Message: "MacExplorer was prevented from modifying apps on your Mac" with a button to open System Settings > Privacy & Security > App Management.
- **design:** The shield icon is replaced by the Mac lock icon (`lock.fill`) on "Continue".
- **feasibility:** partial (elevation needs the helper and one-time user approval; SIP paths are impossible)
- **priority:** P1

#### OPS-067 · File in use
- **id:** OPS-067
- **name:** "File In Use" / "Folder In Use"
- **windows:** Windows locks open files, so move, delete and rename fail with "File In Use — The action can't be completed because the file is open in ⸢App⸥. Close the file and try again." [Try Again] [Cancel]. For folders: "Folder In Use — The action can't be completed because the folder or a file in it is open in another program.". The owning app is named through the Restart Manager.
- **shortcut:** —
- **mac:** POSIX lets open files be renamed, moved and unlinked, so this is rare. Handle `EBUSY` (mount points, busy volumes) and `ETXTBSY`. Name the owning process with libproc `proc_listpidspath(PROC_ALL_PIDS, 0, path, PROC_LISTPIDSPATH_EXCLUDE_EVTONLY, …)` + `proc_name` → "The action can't be completed because the file is open in Preview." Optional P2: warn before *permanently* deleting a file that an app currently has open.
- **design:** —
- **feasibility:** partial (the macOS file semantics differ; locking errors seldom happen)
- **priority:** P2

#### OPS-068 · Path or name too long
- **id:** OPS-068
- **name:** "Destination Path Too Long" / "Source Path Too Long"
- **windows:**
  - "Destination Path Too Long — The file name(s) would be too long for the destination folder. You can shorten the file name and try again, or try a location that has a shorter path." [Try Again] [Skip] [Cancel].
  - "The source file name(s) are larger than is supported by the file system. Try moving to a location which has a shorter path name, or try renaming to shorter name(s) before attempting this operation." [Skip] [Cancel] **(verify)**.
- **shortcut:** —
- **mac:** Only reachable on `ENAMETOOLONG` for a component that exceeds the destination's `_PC_NAME_MAX` (non-APFS targets), because of OPS-057. Show the Windows text, plus a **Mac extension** button [Rename…] that lets the user type a shorter name inline.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-069 · Destination full; file too large for the file system
- **id:** OPS-069
- **name:** Out of space and FAT32 4 GB limit
- **windows:**
  - Not enough space (pre-flight or mid-copy): "There is not enough space on ⸢Volume⸥. ⸢Size⸥ is needed to copy these items. Delete or move files so you have enough space." [Try Again] [Cancel] **(verify)**.
  - Files over 4 GB to FAT32: "File Too Large — The file '⸢name⸥' is too large for the destination file system." [Skip] [Cancel] **(verify)**.
- **shortcut:** —
- **mac:** Pre-flight with `volumeAvailableCapacityForImportantUsageKey` and `volumeMaximumFileSizeKey` (OPS-046). Mid-copy `ENOSPC` and `EDQUOT` give the space dialog with [Try Again] (after the user frees space; APFS purgeable space may free up by itself). `EFBIG` gives File Too Large. Offer a [Show in Storage Settings] extra button (`x-apple.systempreferences:com.apple.settings.Storage` **(verify URL)**).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-070 · Source item missing
- **id:** OPS-070
- **name:** "Item Not Found"
- **windows:** "Item Not Found — Could not find this item. This is no longer located in ⸢folder⸥. Verify the item's location and try again." [Try Again] [Skip] [Cancel] **(verify)**. Typical after a cut whose source was moved meanwhile, or with stale views.
- **shortcut:** —
- **mac:** `ENOENT` on a source. Same dialog. When pasting a stale cut, check existence before starting and offer the dialog per missing item.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-071 · Read-only or write-protected destination
- **id:** OPS-071
- **name:** Write-protected media
- **windows:** "The disk is write-protected. Remove the write-protection or use another disk." [Try Again] [Cancel] **(verify)**. Optical media go to the burn flow.
- **shortcut:** —
- **mac:** `EROFS`, or `volumeIsReadOnlyKey`: "The volume “⸢name⸥” is read-only." NTFS volumes are mounted read-only by macOS, so explain: "macOS can read NTFS volumes but can't write to them." Drops onto read-only volumes are refused up front (OPS-039).
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-072 · Privacy (TCC) denials (Mac-specific)
- **id:** OPS-072
- **name:** Files & Folders / Full Disk Access / removable and network volume permissions
- **windows:** Not applicable (Controlled Folder Access is the nearest equivalent and rarely on).
- **shortcut:** —
- **mac:**
  - Non-sandboxed apps still need TCC consent for Desktop, Documents, Downloads, iCloud Drive, removable volumes and network volumes. The first access triggers the system prompt. Other apps' protected data (Mail, Messages, Safari, other users' Library) needs **Full Disk Access**.
  - Denials surface as `EPERM` (not `EACCES`) for paths under protected roots. Map these to: "MacExplorer doesn't have permission to access “⸢folder⸥”." with [Open Privacy Settings] (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`, or `…?Privacy_FilesAndFolders` **(verify current URL scheme on macOS 26)**) [Skip] [Cancel].
  - Onboarding offers to grant Full Disk Access (a Finder replacement needs it).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-073 · Names invalid on the destination file system (Mac-specific)
- **id:** OPS-073
- **name:** Characters or names the destination volume doesn't accept
- **windows:** On NTFS and FAT, Windows forbids `\ / : * ? " < > |` and names such as CON, PRN, AUX, NUL, COM1–9 and LPT1–9. This rarely matters in Explorer itself, because such names can't exist locally.
- **shortcut:** —
- **mac:** Mac names can contain `? * " < > | \` and trailing dots, which FAT, exFAT, NTFS and SMB servers reject (`EINVAL` or `EILSEQ`). Pre-flight: when the destination `volumeTypeName` or `statfs.f_fstypename` is `msdos`, `exfat`, `ntfs` or `smbfs`, validate the names. Offer [Rename Automatically] (replace with `_`), [Skip] or [Cancel], with "Do this for all current items".
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-074 · Unexpected errors
- **id:** OPS-074
- **name:** Generic I/O errors with an error code
- **windows:** The "An unexpected error is keeping you from copying the file…" dialog with "Error 0x⸢code⸥: ⸢text⸥" and [Try Again] [Skip] [Cancel].
- **shortcut:** —
- **mac:** Map any other errno/NSError to the same dialog: "An unexpected error is keeping you from copying the file." + "Error ⸢code⸥ (⸢POSIX name⸥): ⸢strerror⸥". `EIO` also suggests "The disk may be damaged. Try First Aid in Disk Utility." Log to the unified log (`Logger(subsystem: <bundle-id>, category: "fileops")`).
- **design:** —
- **feasibility:** full
- **priority:** P0

---

### 8. Delete

#### OPS-075 · Delete to the Recycle Bin
- **id:** OPS-075
- **name:** Delete (Del / Ctrl+D) moves to the Recycle Bin
- **windows:**
  - `Delete` or `Ctrl+D` moves the selected items to the Recycle Bin of their volume ("Delete and move to Recycle Bin"). Also available from the command bar trash icon, the context-menu icon row, and the Windows 10 Home tab "Delete ▾" (Recycle / Permanently delete / Show recycle confirmation).
  - No confirmation by default since Windows 8 (OPS-077).
  - A progress row appears for large sets ("Deleting ⸢n⸥ items").
  - Undoable (Ctrl+Z restores the items, OPS-109).
  - The selection moves to the next item after the deleted one **(verify)**.
- **shortcut:** Win `Delete`, `Ctrl+D` · Mac `⌘⌫` (Finder "Move to Trash") and `⌦` (forward delete, Windows' Del key). `⌘D` is deliberately **not** delete (OPS-021 conflict note). `⌫` alone is *Back* in Windows 10 navigation (NAV area), not delete.
- **mac:**
  - `FileManager.default.trashItem(at:resultingItemURL:)` per item on the operation queue. Probed: returns `~/.Trash/<name>` on the boot volume; other volumes use `/Volumes/X/.Trashes/<uid>/`. Keep `resultingItemURL` for undo.
  - Alternatively `NSWorkspace.shared.recycle(_:completionHandler:)` (batch, gives a mapping).
  - Whether Finder's "Put Back" works for items trashed through `FileManager` must be **verified on macOS 26+**. If it doesn't, MacExplorer's own Trash view (RECYCLE area) restores from its own records: an xattr `<bundle-id>.origin` on the trashed item plus a small store.
  - Play the Finder trash sound (OPS-050, OPS-082).
  - After deletion, select the item that followed the first deleted one.
- **design:** File > "Move to Trash" (⌘⌫). Mac terminology is "Trash" (German "Papierkorb", which conveniently matches Windows' German "Papierkorb").
- **feasibility:** full
- **priority:** P0

#### OPS-076 · Permanent delete
- **id:** OPS-076
- **name:** Shift+Delete deletes without the Recycle Bin
- **windows:** `Shift+Delete` ("Permanently delete without Recycle Bin") **always** asks, regardless of the confirmation setting:
  - One file: "Are you sure you want to permanently delete this file?"
  - One folder: "…this folder?"
  - Several: "Are you sure you want to permanently delete these ⸢n⸥ items?"

  The dialog shows the icon or thumbnail, the name, and for files the type, size and date modified, with [Yes] [No]. It is not undoable, and it does not clear the undo history **(verify)**.
- **shortcut:** Win `Shift+Delete` · Mac `⌥⌘⌫` (Finder "Delete Immediately") and `⇧⌦`.
- **mac:**
  - `removefile(path, state, REMOVEFILE_RECURSIVE | REMOVEFILE_ALLOW_LONG_PATHS)`, with `REMOVEFILE_STATE_STATUS_CALLBACK` for progress and cancel (`REMOVEFILE_STOP`) and `REMOVEFILE_STATE_ERROR_CALLBACK` to route errors to OPS-065.
  - Descriptor-relative variant for deep trees.
  - Locked items: OPS-081.
- **design:** NSAlert: message "Are you sure you want to permanently delete “⸢name⸥”?" / "…these ⸢n⸥ items?", informative "You can't undo this action." (Finder wording), file icon via `NSWorkspace.shared.icon(forFile:)`, buttons [Delete] (`hasDestructiveAction = true`) [Cancel] (default: Cancel for safety). HIG uses verbs, not Yes/No.
- **feasibility:** full
- **priority:** P0

#### OPS-077 · "Display delete confirmation dialog" setting
- **id:** OPS-077
- **name:** Confirm moves to the Recycle Bin
- **windows:** Recycle Bin Properties > "Display delete confirmation dialog" is **off by default** since Windows 8. The Windows 10 ribbon has "Show recycle confirmation". When on:
  - "Are you sure you want to move this file to the Recycle Bin?" (for a folder: "this folder"; for several: "Are you sure you want to move these ⸢n⸥ items to the Recycle Bin?"), with details and [Yes] [No].
  - System files add a warning ("If you remove this file, Windows or another program may no longer work correctly.") **(verify)**.
- **shortcut:** —
- **mac:** Preference (Settings > General, and in the Trash properties sheet): "Display delete confirmation dialog", default **off**. NSAlert "Are you sure you want to move “⸢name⸥” to the Trash?" [Move to Trash] [Cancel].
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-078 · Items that can't be recycled
- **id:** OPS-078
- **name:** Too big for the Recycle Bin / volumes without a Recycle Bin
- **windows:**
  - If an item exceeds the Recycle Bin's maximum size for its volume: "This file is too big to recycle. Do you want to permanently delete it?" (folder and multi-item variants, with "Do this for all current items") **(verify)**.
  - Network shares and removable media without a Recycle Bin delete **permanently**, with the permanent-delete confirmation ("Are you sure you want to permanently delete this file?").
  - The Recycle Bin setting "Don't move files to the Recycle Bin. Remove files immediately when deleted." makes every delete permanent (still confirmed).
- **shortcut:** —
- **mac:** macOS has no Trash size limit. `trashItem` fails (`NSFeatureUnsupportedError`, `EPERM`, or `ENOTSUP`) on volumes without Trash support: many SMB shares, read-only volumes, some FAT volumes. Then show: "“⸢name⸥” can't be moved to the Trash. Do you want to delete it immediately?" / "You can't undo this action." with [Delete] (destructive) [Skip] [Cancel] and "Do this for all current items". This is Windows' too-big dialog, adapted.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-079 · Recycle Bin settings per volume
- **id:** OPS-079
- **name:** Maximum size and "Remove files immediately" per location
- **windows:** Recycle Bin Properties lists each volume ("Recycle Bin Location") with "Custom size: Maximum size (MB)" or "Don't move files to the Recycle Bin. Remove files immediately when deleted.", plus "Display delete confirmation dialog". (Owned by the RECYCLE area; listed here because it drives delete behaviour.)
- **shortcut:** —
- **mac:** No size limit on macOS, so that field is not applicable. "Remove files immediately when deleted" per volume is a MacExplorer preference keyed by `volumeUUIDStringKey`. Emptying the Trash automatically after 30 days is the Finder setting `FXRemoveOldTrashItems` (RECYCLE area).
- **design:** —
- **feasibility:** partial (no Trash size limit on macOS)
- **priority:** P2

#### OPS-080 · Delete progress and discovery
- **id:** OPS-080
- **name:** Progress for large deletes
- **windows:** Deleting many items shows the progress window ("Deleting ⸢n⸥ items from ⸢folder⸥", "Discovering items…") with pause and cancel. Recycling large trees can be slow because Explorer enumerates everything first.
- **shortcut:** —
- **mac:** Trash moves are one rename per top-level item, so they are fast and need no discovery. Show a progress row only after 1 s. Permanent deletes use the `removefile` status callback count against the discovered total. Both are cancellable; items already deleted stay deleted.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-081 · Deleting read-only, locked, system or hidden items
- **id:** OPS-081
- **name:** Special attributes on delete
- **windows:**
  - Read-only files can be recycled. Permanent deletion of read-only files may ask for extra confirmation **(verify on 25H2)**.
  - System files: warning (OPS-077).
  - Files without permission: OPS-066.
  - Hidden items inside folders are deleted with the folder.
- **shortcut:** —
- **mac:**
  - "Locked" (`UF_IMMUTABLE`, `uchg`, `URLResourceValues.isUserImmutableKey`) is the Mac equivalent of read-only. The delete fails with `EPERM`. Ask (Finder wording): "“⸢name⸥” is locked. Do you want to move it to the Trash anyway?" [Continue] [Stop], with "Apply to all". On Continue, clear `uchg` with `chflags` (owner only), then trash or delete.
  - `SF_IMMUTABLE` (`schg`) and `SF_RESTRICTED` (SIP) cannot be cleared by the user; admin via the helper where possible, otherwise a "protected by macOS" error.
  - Hidden files (dot files, `UF_HIDDEN`) are deleted with their folder, as in Windows.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-082 · Delete feedback sound
- **id:** OPS-082
- **name:** Sound when items go to the Trash
- **windows:** Deleting to the Recycle Bin has no sound by default. The "Empty Recycle Bin" sound plays when emptying **(verify)**.
- **shortcut:** —
- **mac:** Finder plays "move to trash.aif" when trashing and "empty trash.aif" when emptying (paths probed on macOS 27, OPS-050). Honour the "Play user interface sound effects" setting.
- **design:** A Mac user expects the sound; it is quiet and follows the system setting.
- **feasibility:** full
- **priority:** P2

---

### 9. Rename

#### OPS-083 · Start rename
- **id:** OPS-083
- **name:** Entering rename mode
- **windows:** Ways to start renaming the focused or selected item in place:
  - `F2`.
  - A slow second click on an already selected item's name.
  - The context-menu icon "Rename".
  - The command bar "Rename" icon.
  - The Windows 10 Home tab "Rename".

  The same works in the navigation pane (folders, drive labels via This PC) and in all views. For several selected items F2 edits the focused one and applies the name to all (OPS-091).
- **shortcut:** Win `F2` · Mac `F2` (fn+F2 on laptops) **and** a preference "Return key: Open item (Windows) / Rename (Finder)". Default **Open** for Windows parity; rename via F2, the menu or a slow click. Document it.
- **mac:**
  - Details view: `NSTableView.editColumn(_:row:with:select:)` on the name column (view-based cell `NSTextField`, `isEditable` toggled on demand).
  - Icons view: an overlay `NSTextField` in the collection item.
  - Tree: `NSOutlineView` edit.
  - The slow click uses the double-click interval plus a hover delay (Finder-like: a click on the name of the selected item after `NSEvent.doubleClickInterval`, and not a drag).
  - Volume rename: DiskArbitration `DADiskRename` (DRIVES area).
- **design:** File > Rename (F2), and context menu "Rename". Finder's Return-to-rename is available through the preference.
- **feasibility:** full
- **priority:** P0

#### OPS-084 · Initial text selection
- **id:** OPS-084
- **name:** Name selected without the extension
- **windows:** With extensions **visible**, rename selects only the base name up to the **last** dot (`Report.final.docx` selects "Report.final"). With extensions hidden, the whole visible name is selected and the extension is kept. For folders, the whole name is selected. A 2023 Windows 11 regression selected the whole name at times; the intended behaviour is base name only.
- **shortcut:** —
- **mac:** After the editor starts, `(textField.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: 0, length: (base as NSString).length))`. Use the NSString (UTF-16) length. Per-file hidden extensions (`URLResourceValues.hasHiddenExtension`) and the global "Show all filename extensions" (`AppleShowAllExtensions` / our own setting) decide what is shown. Leading-dot names (`.env`) select everything.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-085 · Commit, cancel, Tab to next item
- **id:** OPS-085
- **name:** Enter / Esc / click away / Tab / Shift+Tab
- **windows:**
  - `Enter` commits.
  - Clicking elsewhere or losing focus commits.
  - `Esc` cancels and restores the old name.
  - **`Tab` commits and starts renaming the next item** in view order. `Shift+Tab` does the same for the previous item.
  - An unchanged or empty name reverts silently **(verify empty-name behaviour)**.
  - Undo inside the edit box works for text (Ctrl+Z).
- **shortcut:** `Enter`, `Esc`, `Tab`, `Shift+Tab` · Mac `↩`, `⎋`, `⇥`, `⇧⇥` (and `⌘.` = cancel)
- **mac:** `NSTextFieldDelegate` `control(_:textView:doCommandBy:)`: intercept `insertTab:` and `insertBacktab:` to commit and then `editColumn` on the next or previous row (collection view: next index path). `cancelOperation:` restores the old name. `controlTextDidEndEditing` with `NSTextMovement` handles focus loss (commit). Text undo inside the editor uses a **separate** UndoManager (see OPS-111).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-086 · Invalid characters
- **id:** OPS-086
- **name:** Tooltip for forbidden characters
- **windows:** Typing a forbidden character is **rejected**: the character isn't inserted, a beep sounds, and a balloon tooltip under the edit box says "A file name can't contain any of the following characters:" followed by `\ / : * ? " < > |`. The balloon hides after a few seconds or on the next valid key.
- **shortcut:** —
- **mac:**
  - APFS/HFS+ forbid `:` at the POSIX layer (Finder maps `/` in names to `:` on disk) and NUL.
  - Reject `/`, `:` and NUL on Mac volumes. On `msdos`, `exfat`, `ntfs` or `smbfs` destinations, reject the full Windows set (OPS-073).
  - Implement in `control(_:textView:shouldChangeTextIn:replacementString:)`: strip invalid characters from typed or pasted text, beep (`NSSound.beep()`), and show an `NSPopover` (`.transient`, auto-close after 5 s) anchored to the editor: "A file name can't contain any of the following characters:" + the list for that volume.
  - Enforce the 255-byte limit (OPS-057) with a message "The name is too long."
- **design:** The popover replaces the Windows balloon. German: "Ein Dateiname darf keines der folgenden Zeichen enthalten:" **(verify)**.
- **feasibility:** full
- **priority:** P0

#### OPS-087 · Trailing dots and spaces, reserved names, empty names
- **id:** OPS-087
- **name:** Name normalisation rules
- **windows:**
  - Trailing spaces and periods are removed silently, and leading spaces are trimmed **(verify leading)**.
  - Reserved device names (CON, PRN, AUX, NUL, COM0–9, LPT0–9, with or without extension) give "The specified device name is invalid." **(verify)**.
  - Names consisting only of an extension (`.htaccess`) are allowed in current Windows. Old versions said "You must type a file name.".
- **shortcut:** —
- **mac:**
  - macOS allows trailing spaces and dots. Trim only **leading/trailing whitespace and newlines** (a Finder-like, safe choice); keep trailing dots unless the destination is a Windows file system (OPS-073).
  - Reserved names: validate only on Windows file systems.
  - An empty name after trimming reverts to the old name.
  - Names starting with a dot: OPS-093.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-088 · Extension change warning
- **id:** OPS-088
- **name:** Confirm changing a file's extension
- **windows:** When a rename changes the extension (visible extensions), a dialog titled "Rename" asks "If you change a file name extension, the file might become unusable. Are you sure you want to change it?" [Yes] [No]. No returns to the edit **(verify: reverts or keeps editing)**. Adding an extension to a file without one also asks.
- **shortcut:** —
- **mac:** Compare the old and new `pathExtension` case-insensitively. If they differ and the old one was non-empty (or the new one non-empty), show an NSAlert with the Windows text and buttons [Use “.⸢new⸥”] [Keep “.⸢old⸥”]. These are Finder's button semantics, which is better HIG than Yes/No. Finder's own preference key `FXEnableExtensionChangeWarning` is Finder-only; MacExplorer has its own preference "Show warning before changing an extension" (default on, Folder Options area).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-089 · Name conflict on rename
- **id:** OPS-089
- **name:** Renaming to an existing name
- **windows:**
  - Files: the "Rename File" dialog says "There is already a file with the same name in this location." and asks "Do you want to rename '⸢old⸥' to '⸢new (2)⸥'?" with both files' details, [Yes] [No] **(verify on 25H2; some sources report Windows 11 appends the number automatically)**.
  - Folders: renaming a folder to the name of an existing sibling folder shows the "Confirm Folder Replace" / merge prompt; [Yes] merges the contents (then file conflicts go to OPS-059).
- **shortcut:** —
- **mac:** Rename with `renameatx_np(…, RENAME_EXCL)`. On `EEXIST`:
  - Files: ask with the Windows text [Rename to “⸢new (2)⸥”] [Cancel], where Cancel returns to the editor with the text still selected.
  - Folders: ask "A folder named “⸢x⸥” already exists. Do you want to merge the folders?" [Merge] [Cancel]; Merge runs a move-merge operation with the conflict UI. Packages are not merged.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-090 · Case-only rename
- **id:** OPS-090
- **name:** Changing only the letter case
- **windows:** Renaming `report.txt` to `Report.txt` works directly on NTFS (case-preserving, case-insensitive).
- **shortcut:** —
- **mac:** Works: probed on APFS case-insensitive. `renamex_np(RENAME_EXCL)` succeeded for a case-only change, as did `FileManager.moveItem` and `URLResourceValues.name`. Detect the "same item" case (`fileResourceIdentifier` of the destination equals the source) so it is not treated as a conflict. Unicode normalization-only changes (NFC ↔ NFD) are no-ops on APFS; treat them as unchanged.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-091 · Rename several items at once
- **id:** OPS-091
- **name:** Multi-item rename with (1), (2), …
- **windows:** With several items selected, F2 edits the focused item. After Enter, **all** selected items get the typed base name plus ` (n)`, numbered from **(1)** in the current **view order** (sort order): "Page (1).jpg", "Page (2).jpg", … (Microsoft Q&A: "Page (1)", "Page (2)"). Each item keeps its **own extension**. With extensions visible, if the user types a different extension, it applies to all **(verify)**. Numbers already taken are skipped **(verify)**. Ctrl+Z undoes the whole batch in one step. There are no options for padding or a start number (that is what PowerToys PowerRename is for).
- **shortcut:** `F2` · Mac `F2`
- **mac:** Collect the selection in view order, generate names with `UniqueNameGenerator` (` (n)` from 1; skip numbers that collide with names outside the selection), and rename in two phases to avoid collisions inside the selection (A→temp, then temp→final, all with `RENAME_EXCL`). Register **one** undo group ("Undo Rename").
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-092 · Rename with hidden extensions
- **id:** OPS-092
- **name:** Extension kept when hidden
- **windows:** With "File name extensions" hidden, the rename box shows the name without its extension. The extension is kept automatically, and typing `name.txt` results in `name.txt.txt` (a classic Windows pitfall).
- **shortcut:** —
- **mac:** Same rule: when the extension is hidden (globally, or per file via `hasHiddenExtension`), append the old extension to the typed name. **Mac extension** (P2): if the typed name ends in the same hidden extension, don't double it (Finder behaviour). It is off in strict Windows mode.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-093 · Names beginning with a dot (Mac-specific)
- **id:** OPS-093
- **name:** Hidden-name warning
- **windows:** Not applicable (a leading dot has no special meaning in Windows).
- **shortcut:** —
- **mac:** macOS hides dot-names. Finder asks: "Are you sure you want to use a name that begins with a dot “.”? The system uses these names for hidden files." [Cancel] [Use “.”]. Mirror it, and add "The item will be hidden unless hidden items are shown." (VIEW area toggle).
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-094 · Batch rename dialog (Mac extension)
- **id:** OPS-094
- **name:** Finder-style "Rename ⸢n⸥ Items…"
- **windows:** Not in Explorer (PowerToys PowerRename covers it).
- **shortcut:** none
- **mac:** Sheet with the modes Replace Text / Add Text (before/after) / Format (name + index or counter or date, start number, digit padding). Live preview table. Validation and two-phase rename as in OPS-091, with one undo group.
- **design:** File > "Rename ⸢n⸥ Items…" when several items are selected. Mac users expect it from Finder.
- **feasibility:** full
- **priority:** P2

---

### 10. New folder and New item

#### OPS-095 · New folder
- **id:** OPS-095
- **name:** New folder (Ctrl+Shift+N)
- **windows:**
  - Creates "New folder" in the current folder.
  - If that name exists: "New folder (2)", "New folder (3)" and so on, using the lowest free number ≥ 2.
  - The new folder is selected, scrolled into view and **put straight into rename mode** with the whole name selected. Esc keeps "New folder"; Enter commits the typed name.
  - Where it lives: command bar "New ▾" > Folder, the background context menu "New > Folder", the navigation-pane context menu "New" (modern menu since 24H2), and the Windows 10 Home tab "New folder".
  - Undoable ("Undo New").
  - German: "Neuer Ordner", "Neuer Ordner (2)".
- **shortcut:** Win `Ctrl+Shift+N` · Mac `⇧⌘N` (the same as Finder's New Folder; no conflict)
- **mac:** `mkdirat(dirfd, name, 0o777)` (umask applies), looping over the names from OPS-006 on `EEXIST`. Then select it and begin editing (OPS-083). If the parent isn't writable, go to OPS-066 (admin path). In the tree, create inside the right-clicked node and expand it.
- **design:** File > New Folder (⇧⌘N), the toolbar "New" menu, and context menus.
- **feasibility:** full
- **priority:** P0

#### OPS-096 · New item submenu (ShellNew templates)
- **id:** OPS-096
- **name:** New ▸ document templates
- **windows:** Command bar "New ▾" and the background context menu "New ▸" list, after Folder and Shortcut, the templates registered under `HKCR\.ext\ShellNew`:
  - A typical Windows 11: "Bitmap image", "Contact", "Rich Text Format" (removed together with WordPad in 24H2 **(verify)**), "Text Document", "Compressed (zipped) Folder".
  - With Office: "Microsoft Word Document", "Microsoft Excel Worksheet", "Microsoft PowerPoint Presentation", "Microsoft Access Database", "Microsoft Publisher Document".

  A ShellNew entry can be `NullFile` (empty file), `FileName` (copy a template file), `Data` (literal bytes) or `Command` (run a command). The items are sorted alphabetically after Folder and Shortcut **(verify order)**. The created file enters rename mode with the base name selected.
- **shortcut:** none (keyboard: context-menu key, then W for "New") · Mac: menu only.
- **mac:** A `NewItemTemplateRegistry` with built-in templates:
  - "Text Document" (`.txt`, empty).
  - "Rich Text Document" (`.rtf`, minimal `{\rtf1}` via `NSAttributedString` RTF data).
  - "Compressed (zipped) Folder" (`.zip`, the 22-byte empty end-of-central-directory record `PK\x05\x06` + 18 zero bytes).
  - "Image" (`.png`, 1×1 white via ImageIO; a 0-byte `.bmp` would not open in Preview. This is a deliberate deviation).
  - "Contact" (`.vcf`, a minimal vCard 3.0).
  - "Markdown Document" (`.md`, **Mac extension**).
  - Office documents when the apps are installed (`NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Word")` etc.): ship minimal valid blank `.docx`/`.xlsx`/`.pptx` templates made for the project.
  - Pages/Numbers/Keynote when installed: ship blank documents created with those apps **(verify format stability)**.
  - User templates: every file in `~/Library/Application Support/<AppName>/Templates/`, displayed by file name without extension (this replaces `ShellNew FileName`).

  After creation, select the file and start rename with the base name selected.
- **design:** A "New" toolbar pull-down (`plus` symbol) and File > New ▸. The first entries are "Folder" and "Shortcut…", then a separator and the templates. There is a "Customize Templates…" item at the bottom.
- **feasibility:** partial (Pages/Numbers/Keynote blanks depend on shipping template files; there is no generic ShellNew `Command` for security reasons)
- **priority:** P1

#### OPS-097 · Template default names
- **id:** OPS-097
- **name:** "New Text Document.txt" naming
- **windows:** The file name is "New " + the type's friendly name: "New Text Document.txt", "New Rich Text Document.rtf", "New Bitmap image.bmp", "New Compressed (zipped) Folder.zip", "New Microsoft Word Document.docx", "New Microsoft Excel Worksheet.xlsx", "New Microsoft PowerPoint Presentation.pptx", "New Contact.contact". Collisions add " (2)" and up. German: "Neues Textdokument.txt" **(verify others)**.
- **shortcut:** —
- **mac:** Names come from the string catalog per template ("New Text Document", "New Rich Text Document", "New Image", "New Compressed (zipped) Folder", "New Contact", "New Markdown Document", "New Microsoft Word Document", …). The numbering comes from OPS-006.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-098 · User-defined templates
- **id:** OPS-098
- **name:** Adding custom New items
- **windows:** Via the registry (`ShellNew` with `FileName` pointing to `%WINDIR%\ShellNew` or the user's Templates folder); there is no UI.
- **shortcut:** —
- **mac:** Templates folder (OPS-096) watched with FSEvents. "Customize Templates…" opens it in a new tab. A folder template (a directory in Templates) is copied recursively, which lets users create project skeletons (a **Mac extension**).
- **design:** —
- **feasibility:** full
- **priority:** P2

#### OPS-099 · New in navigation pane and background menus
- **id:** OPS-099
- **name:** Create items without opening the folder
- **windows:** The navigation-pane context menu has "New ▸" (promoted to the modern menu in 24H2), so a folder can be created inside any tree node without navigating to it. The folder-background context menu has "New ▸".
- **shortcut:** —
- **mac:** The tree context menu includes "New Folder" and "New ▸" targeting the clicked node. The node expands and the new child enters rename mode in the tree.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-100 · New folder with selection (Mac extension)
- **id:** OPS-100
- **name:** Move the selection into a new folder
- **windows:** Not built in (PowerToys feature requests exist).
- **shortcut:** Mac `⌃⌘N` (Finder "New Folder with Selection")
- **mac:** Create "New Folder With Items" (Finder name; localized), move the selection into it in one undo group, and start rename.
- **design:** File > New Folder with Selection (⌃⌘N).
- **feasibility:** full
- **priority:** P2

---

### 11. Shortcuts (aliases and links)

#### OPS-101 · Create shortcut
- **id:** OPS-101
- **name:** Create shortcut (context menu, Alt-drag)
- **windows:** "Create shortcut" (classic context menu; the 2026 settings page can show it in the modern menu) creates `⸢name⸥ - Shortcut.lnk` in the **same folder** (the `.lnk` extension is always hidden; German " - Verknüpfung"). Alt+drag or right-drag "Create shortcuts here" creates it in the target. If the folder isn't writable: "Windows can't create a shortcut here. Do you want the shortcut to be placed on the desktop instead?" [Yes] [No]. Shortcuts show an arrow overlay.
- **shortcut:** none by default (Alt+drag) · Mac `⌃⌘A` (Finder "Make Alias")
- **mac:**
  - **Alias** (default): `let data = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)` then `try URL.writeBookmarkData(data, to: aliasURL)`. It survives moves of the target, and Finder treats it as an alias **(verify the kIsAlias flag is set automatically)**.
  - Name: `⸢name⸥ - Shortcut` (Windows naming; Finder uses "⸢name⸥ alias"). A preference offers Finder naming.
  - Unwritable folder: offer `~/Desktop` with the Windows text.
  - Arrow badge: macOS draws the alias arrow automatically in `NSWorkspace` icons.
- **design:** File > "Create Shortcut" (⌃⌘A). The German menu title is "Verknüpfung erstellen".
- **feasibility:** full
- **priority:** P1

#### OPS-102 · Create Shortcut wizard
- **id:** OPS-102
- **name:** New > Shortcut wizard
- **windows:** A two-page wizard titled "Create Shortcut":
  1. "What item would you like to create a shortcut for?" with the text "This wizard helps you to create shortcuts to local or network programs, files, folders, computers, or Internet addresses.", then "Type the location of the item:" [text box] [Browse…] and "Click Next to continue." [Next] [Cancel].
  2. "What would you like to name the shortcut?" with "Type a name for this shortcut:" [text box], then "Click Finish to create the shortcut." [Finish] [Cancel].

  An invalid location gives "Windows cannot find '⸢x⸥'. Make sure you typed the name correctly, and then try again." URLs create Internet shortcuts (`.url`) **(verify strings)**.
- **shortcut:** —
- **mac:** A two-step SwiftUI sheet:
  - Step 1: a path or URL field with path completion (reuse the address-bar completer), and [Browse…] via `NSOpenPanel` (files and folders).
  - Step 2: a name field prefilled with the target's display name.
  - Output: a file path gives an alias (OPS-101); an `http(s)` URL gives a `.webloc` (plist `{ URL = "…"; }`); `smb://`, `afp://`, `ftp://`, `vnc://` give an `.inetloc` **(verify Finder's choice per scheme)**.
  - Validation: `FileManager.fileExists` or `URL(string:)` with a scheme.
- **design:** Mac wizard style (sheet with Back/Next/Finish).
- **feasibility:** full
- **priority:** P1

#### OPS-103 · Internet shortcuts
- **id:** OPS-103
- **name:** `.url` ↔ `.webloc`
- **windows:** `.url` Internet Shortcut files are created by dropping links from browsers or with the wizard. They open in the default browser.
- **shortcut:** —
- **mac:**
  - Create `.webloc` files.
  - **Open existing `.url` files** (for example on SMB shares from Windows users): parse the INI `[InternetShortcut] URL=` and open it with `NSWorkspace.open`.
  - Windows `.lnk` files on shares: parse the Shell Link binary format, resolve `LocalBasePath` or the UNC path mapped to a mounted share, and navigate or open. P2, and belongs to the OPEN area.
- **design:** —
- **feasibility:** partial (`.lnk` target mapping works only when the share is mounted)
- **priority:** P2

#### OPS-104 · Symbolic and hard links (Mac extension)
- **id:** OPS-104
- **name:** Make Symbolic Link / Hard Link
- **windows:** Explorer cannot create symbolic links, junctions or hard links (`mklink` in a command prompt only).
- **shortcut:** none
- **mac:**
  - "Create Symbolic Link": `FileManager.createSymbolicLink(at:withDestinationURL:)`, with a relative path when the link and target share a parent tree (option).
  - "Create Hard Link" (files only, same volume): `linkat`.
  - Both live in the "Create Shortcut As ▸" submenu (⌥ alternate of Create Shortcut).
- **design:** A power-user submenu, hidden unless ⌥ is held.
- **feasibility:** full
- **priority:** P2

#### OPS-105 · Shortcut name and extension handling
- **id:** OPS-105
- **name:** Shortcut naming edge cases
- **windows:** With extensions visible, a shortcut to `a.txt` is named `a.txt - Shortcut` (the extension stays in the base). Several shortcuts to the same target give "⸢name⸥ - Shortcut (2)" **(verify)**.
- **shortcut:** —
- **mac:** Aliases have no extension on macOS. The name is the target's full display name + " - Shortcut", then " - Shortcut (2)"… (OPS-006).
- **design:** —
- **feasibility:** full
- **priority:** P2

---

### 12. Undo and redo

#### OPS-106 · Undo
- **id:** OPS-106
- **name:** Undo (Ctrl+Z)
- **windows:** `Ctrl+Z` undoes the last file operation: rename, move, copy, delete (to the Recycle Bin), new item, paste. Access:
  - Keyboard.
  - The folder-background context menu shows "Undo ⸢Operation⸥ Ctrl+Z" (for example "Undo Rename", "Undo Delete", "Undo Copy", "Undo Move", "Undo New").
  - The Windows 11 command bar "…" menu has "Undo".
  - The Windows 10 Quick Access Toolbar has Undo and Redo buttons.

  The history is **shared by all Explorer windows** (one explorer.exe process, including the desktop) and lost when Explorer restarts. There is no visible history list.
- **shortcut:** Win `Ctrl+Z` · Mac `⌘Z`
- **mac:** `FileOperationUndoCoordinator` (`@MainActor`) owns **one app-wide `UndoManager`**, returned by every browser window's delegate `windowWillReturnUndoManager(_:)`. Each completed operation registers an inverse closure (`registerUndo(withTarget:handler:)`) that enqueues an inverse `FileOperation` in the engine, with progress and conflicts, and calls `setActionName(_:)` (see OPS-108). Operations register only after completion, or only their completed part.
- **design:** Edit > "Undo ⸢Operation⸥" (⌘Z). Also in the background context menu, like Windows: "Undo Rename".
- **feasibility:** full
- **priority:** P0

#### OPS-107 · Redo
- **id:** OPS-107
- **name:** Redo (Ctrl+Y)
- **windows:** `Ctrl+Y` redoes the last undone operation ("Redo ⸢Operation⸥ Ctrl+Y" in the context menu). A new operation clears the redo history.
- **shortcut:** Win `Ctrl+Y` · Mac `⇧⌘Z` (standard). **Conflict:** `⌘Y` is Quick Look in Finder. MacExplorer's preview uses Space and the preview pane, so offer `⌘Y` as an *optional* alias for Redo (preference, default off).
- **mac:** `UndoManager` redo, fed by inverse-of-inverse registration.
- **design:** Edit > "Redo ⸢Operation⸥" (⇧⌘Z).
- **feasibility:** full
- **priority:** P0

#### OPS-108 · Undo action names
- **id:** OPS-108
- **name:** Descriptive menu titles
- **windows:** "Undo Rename", "Undo Move", "Undo Copy", "Undo Delete", "Undo New", "Redo Delete" … (German: "Umbenennen rückgängig machen" etc. **(verify)**).
- **shortcut:** —
- **mac:** `setActionName` with localized names: "Rename", "Move", "Copy", "Move to Trash", "New Folder", "Create Shortcut", "Duplicate". `UndoManager` builds "Undo Move" / "Redo Move" automatically and localizes the prefix (German "Widerrufen: Bewegen" style from the system **(verify)**).
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-109 · Undo semantics per operation
- **id:** OPS-109
- **name:** What undo does for each operation
- **windows:**
  - Rename: rename back. A multi-rename is one step.
  - Move: move back.
  - Copy: **delete the copies**, which is reportedly a *permanent* deletion; users report data loss after accidental Ctrl+Z (PowerToys issue #16337).
  - Delete to Recycle Bin: restore from the Recycle Bin.
  - Permanent delete: not undoable.
  - New folder or item: delete it.
  - Undo cannot restore files that were *replaced* during a copy.
- **shortcut:** —
- **mac:** **Safer than Windows**:
  - Copy: move the copies to the **Trash**, not a permanent delete. If a copy was modified since the operation (content modification date changed), ask first.
  - Delete: move back from the stored `resultingItemURL`. If that item is gone (Trash emptied), show "Can't undo because the item is no longer in the Trash."
  - Move: move back, with conflict handling.
  - New item: trash it if it is unchanged; otherwise ask.
  - Replace: when a copy replaces a destination file, the replaced original is **moved to the Trash** instead of being unlinked. Implementation: copy to a temporary name in the destination directory, `renamex_np(RENAME_SWAP)` with the existing file, then trash the swapped-out original. The swap is atomic, and undo can bring the original back.
  - Permanent deletes are not registered. They don't clear the stack.
- **design:** The deviations (Trash instead of permanent delete, and restorable replaced files) are deliberate and documented. They are strictly safer.
- **feasibility:** full
- **priority:** P0

#### OPS-110 · Undo validation and confirmations
- **id:** OPS-110
- **name:** Undo safety checks
- **windows:** If the items have changed since, undo may fail with "Item Not Found" or act on stale state. Windows asks for confirmation for some undos (for example "Are you sure you want to permanently delete this file?" when undoing a copy **(verify; reports differ)**).
- **shortcut:** —
- **mac:** Before running an inverse, validate that each item still exists at the recorded URL with the same `fileResourceIdentifier` (or inode + creation date). If any are missing or changed: "Can't undo “⸢Move⸥” because some items were moved, renamed or deleted." [Undo Remaining] [Cancel]. No confirmation for undos that only trash or move.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-111 · Undo history scope and depth
- **id:** OPS-111
- **name:** Shared, session-only history with bounded depth
- **windows:** The history is shared by all windows for the life of the Explorer process. Its depth is undocumented (third-party claims: 100 actions per session **(unverified)**). Admin-elevated operations may not be undoable.
- **shortcut:** —
- **mac:**
  - `levelsOfUndo = 100` (preference).
  - Not persisted across launches.
  - **Rename editors and address or search fields must not write into the shared file undo stack**: the window returns the shared manager, and a text field's field editor uses the window's undo manager by default. Give editing text fields their own `UndoManager` through a custom field editor (`windowWillReturnFieldEditor(_:to:)` returning an `NSTextView` subclass that overrides `undoManager`).
  - Operations performed through the privileged helper are undoable only through the helper (P2); otherwise register nothing and say so in the summary.
- **design:** —
- **feasibility:** full
- **priority:** P1

---

### 13. Selection commands

#### OPS-112 · Select all
- **id:** OPS-112
- **name:** Select all (Ctrl+A)
- **windows:** Selects every item in the current view, including hidden items only when they are shown, and group contents in grouped views. It is in the command bar "…" menu and the Windows 10 Home tab (Select group). In the navigation pane Ctrl+A does nothing.
- **shortcut:** Win `Ctrl+A` · Mac `⌘A`
- **mac:** `selectAll(_:)` on the table, outline or collection view. Respect filters (the Filter/search box).
- **design:** Edit > Select All.
- **feasibility:** full
- **priority:** P0

#### OPS-113 · Select none
- **id:** OPS-113
- **name:** Select none
- **windows:** Command bar "…" > "Select none", and Windows 10 Home tab > "Select none". There is no default shortcut (clicking empty space also clears the selection).
- **shortcut:** none in Windows · Mac `⌥⌘A` (Finder "Deselect All")
- **mac:** `deselectAll(_:)`.
- **design:** Edit > "Select None" (Windows wording) or "Deselect All" (Finder wording). **Decision:** "Select None" with ⌥⌘A.
- **feasibility:** full
- **priority:** P1

#### OPS-114 · Invert selection
- **id:** OPS-114
- **name:** Invert selection
- **windows:** Command bar "…" > "Invert selection", and Windows 10 Home tab. It deselects the selected items and selects all others. There is no default shortcut (it was in the Windows XP/7 Edit menu).
- **shortcut:** none · Mac: none by default (bindable via App Shortcuts). Every obvious choice conflicts (⇧⌘I is iCloud Drive, ⌥⌘I is Inspector, ⌃⌘A is Make Alias).
- **mac:** Compute the complement of `selectedRowIndexes` / `selectionIndexPaths` over the visible (filtered) items.
- **design:** Edit > Invert Selection.
- **feasibility:** full
- **priority:** P1

#### OPS-115 · Item check boxes
- **id:** OPS-115
- **name:** Select with check boxes
- **windows:** View > Show > "Item check boxes" shows a checkbox on hover or selection for each item, which makes multi-select possible without Ctrl. There is a "select all" checkbox in the Details header. (Owned by the VIEW area.)
- **shortcut:** —
- **mac:** See the VIEW research file. Selection logic is shared with OPS-112 to OPS-114.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-116 · Keyboard selection model
- **id:** OPS-116
- **name:** Ctrl+Space, Shift+arrows, Ctrl+arrows (focus without selection)
- **windows:** `Shift+arrow` extends the selection. `Ctrl+arrow` moves the *focus* without changing the selection. `Ctrl+Space` toggles the focused item. `Shift+Home/End` selects to the ends. (Owned by the NAV/keyboard area.)
- **shortcut:** Mac: `⇧`-arrows extend. `⌘`-arrow is taken by navigation (⌘↑ is the parent folder), so "focus without selection" needs `⌃`-arrows **(verify against Mission Control ⌃←/⌃→ system shortcuts; conflict)**.
- **mac:** See the NAV research file.
- **design:** —
- **feasibility:** partial (system shortcut conflicts on ⌃-arrows)
- **priority:** P2

---

### 14. Attributes and special items during operations

#### OPS-117 · Hidden and system files in operations
- **id:** OPS-117
- **name:** Hidden and protected items are part of every operation
- **windows:** Copies, moves and deletes of folders include hidden and system files (`desktop.ini`, `Thumbs.db`), even when they are not displayed. The item counts in the progress dialog include them.
- **shortcut:** —
- **mac:** Include dot files, `UF_HIDDEN` items and `.DS_Store` (Finder copies them too). Count them. Optional (P2): skip `.DS_Store` and `._*` files when copying to non-Mac volumes ("Don't copy Mac metadata files to other systems").
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-118 · Read-only attribute vs Locked
- **id:** OPS-118
- **name:** Read-only files in copy, move and rename
- **windows:** The read-only attribute is copied with the file. Read-only files can be moved and renamed on NTFS. Overwriting a read-only file in a conflict "Replace" asks for confirmation **(verify)**.
- **shortcut:** —
- **mac:**
  - Locked (`uchg`) blocks rename, move and delete. Offer "Unlock and continue" (OPS-081 wording) for move and rename as well.
  - POSIX write-protected files (no `w` bit) can still be renamed or moved by the owner of the directory. Overwriting them in a Replace needs `unlink` + copy (not an in-place write).
  - Apply `uchg` last when copying.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-119 · Packages and bundles (Mac-specific)
- **id:** OPS-119
- **name:** Treat bundles as single items
- **windows:** Not applicable (Windows has no bundles).
- **shortcut:** —
- **mac:** `URLResourceValues.isPackageKey` (also `NSWorkspace.shared.isFilePackage(atPath:)`). A package shows as one item, counts as one, conflicts as a file (replace, skip or keep both, never merge), renames as a file (extension semantics), and its size is summed recursively for progress. "Show Package Contents" is in the OPEN area.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-120 · Quarantine and Mark of the Web
- **id:** OPS-120
- **name:** Download-origin markers survive copies
- **windows:** The `Zone.Identifier` ADS (Mark of the Web) is copied with the file between NTFS volumes, so SmartScreen and Office Protected View still apply.
- **shortcut:** —
- **mac:** Preserve `com.apple.quarantine` (copied by `COPYFILE_XATTR`, and settable via `COPYFILE_STATE_QUARANTINE`). Don't strip it in our copies. Removing quarantine is only offered in the Properties/Security area with an explicit command.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-121 · Operations on volumes and network locations
- **id:** OPS-121
- **name:** Copying to and from removable, network, FTP, MTP and archive locations
- **windows:**
  - Explorer copies to and from USB drives, SMB shares, WebDAV, FTP sites (writable in Explorer), MTP phones and cameras (Windows Portable Devices), and ZIP folders.
  - All go through the same progress dialog and conflict dialogs.
- **shortcut:** —
- **mac:**
  - USB, SMB, AFP, NFS and WebDAV are mounted file systems, so the same engine applies (OPS-048 for network loss).
  - FTP: Finder is read-only and there is no API; NETWORK area (P2, custom client).
  - MTP (Android): not supported by macOS. P2 via a bundled libmtp (LGPL, dynamic linking) behind a virtual location.
  - iPhone and cameras: ImageCaptureCore (`ICDeviceBrowser`, `ICCameraDevice.requestDownloadFile`) as a virtual source.
  - ZIP: ARCHIVE area.

  All sources feed the same `FileOperation` pipeline through a `FileSource` protocol (real FS vs virtual).
- **design:** —
- **feasibility:** partial (FTP write and MTP need custom protocol code)
- **priority:** P2

---

### 15. Where the commands live (command surfaces)

#### OPS-122 · Windows 11 command bar and Windows 10 ribbon Home tab
- **id:** OPS-122
- **name:** Toolbar placement of file commands
- **windows:**
  - **Windows 11 command bar**, left to right: "New ▾" (Folder, Shortcut, templates), then the icon buttons Cut, Copy, Paste, Rename, Share, Delete, then "Sort ▾", "View ▾", and "…" (See more).
  - The "…" menu contains: Undo, "Pin to Quick access", "Select all", "Select none", "Invert selection", Properties, Options. With a selection, it also contains items such as "Copy path" and "Compress to ZIP file" **(verify per build)**.
  - **Windows 10 Home tab** groups:
    - Clipboard: Pin to Quick access, Copy, Paste, Cut, Copy path, Paste shortcut.
    - Organize: Move to ▾, Copy to ▾, Delete ▾ (Recycle, Permanently delete, Show recycle confirmation), Rename.
    - New: New folder, New item ▾, Easy access ▾.
    - Open: Properties ▾, Open ▾, Edit, History.
    - Select: Select all, Select none, Invert selection.
  - The Windows 10 Quick Access Toolbar can add Undo, Redo, Delete, Properties, New folder and Rename.
- **shortcut:** —
- **mac:** `NSToolbar` (customizable, `allowsUserCustomization = true`) with the items New (pull-down), Cut, Copy, Paste, Rename, Share (`NSSharingServicePickerToolbarItem`), Delete, Sort, View, and More (…). The customization palette offers Move To, Copy To, Copy Path, Paste Shortcut, Undo, Redo, Select All/None/Invert, New Folder and Duplicate, so Windows 10 ribbon users can rebuild their layout.
- **design:** Default set = the Windows 11 command bar order, in Mac toolbar style (icon-only, labels in the overflow menu). Items are enabled or disabled by responder validation (`NSToolbarItemValidation`).
- **feasibility:** full
- **priority:** P0

#### OPS-123 · Context-menu placement
- **id:** OPS-123
- **name:** File-operation entries in context menus
- **windows:**
  - The Windows 11 modern menu starts with an **icon row**: Cut, Copy, (Paste when applicable), Rename, Share, Delete. It moved to the top in 23H2.
  - Below it: Open, Open with ▸, Compress to ▸ (ZIP File, 7z File, TAR File, Additional options; 24H2), Copy as path, Properties, provider items, "Show more options" (the classic menu with Send to, Create shortcut, Cut/Copy/Delete/Rename as text).
  - The 2026 Insider build moves Compress to, Copy as path, Rotate and Set as desktop background into a **"Manage file"** flyout (name may change) and cloud-provider items into per-provider submenus. It adds a Settings > Personalization > Context Menu page. There, users can show the main commands (Cut, Copy, Paste, Rename, Delete, Share) **inline as text** instead of icons, hide built-in commands (Send to, Create shortcut, and the new Print), control app extensions, and move Properties to the bottom.
  - Background menu: View ▸, Sort by ▸, Group by ▸, Undo ⸢op⸥, Paste, Paste shortcut (classic), New ▸, Properties, Open in Terminal, Show more options.
- **shortcut:** —
- **mac:** `NSMenu` built per context. The Mac cannot show an icon row natively in NSMenu, but macOS 14+ supports **palette menu sections** (`NSMenu.presentationStyle = .palette` for a submenu shown inline, with `NSMenuItem` images). Use a palette section for Cut/Copy/Paste/Rename/Share/Delete **(verify palette menus suit command buttons; fallback: a custom view item via `NSMenuItem.view`)**, and a preference "Show main commands as text" (the 2026 Windows option). "Show More Options" is not needed (a single full menu), but a preference "Compact context menu" can mimic the grouping ("Manage File ▸"). (The CONTEXT-MENU area has the full ordering.)
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-124 · Menu bar Edit menu
- **id:** OPS-124
- **name:** Classic Edit menu
- **windows:** Windows XP/Vista/7 Explorer had an Edit menu (Alt shows the menu bar): Undo, Cut, Copy, Paste, Paste Shortcut, Copy To Folder…, Move To Folder…, Select All, Invert Selection. Windows 10/11 Explorer has no menu bar.
- **shortcut:** —
- **mac:** The Mac menu bar is mandatory. Edit menu order:
  1. Undo ⌘Z, Redo ⇧⌘Z
  2. Cut ⌘X, Copy ⌘C, Copy as Path ⌥⌘C, Paste ⌘V (⌥ alternate: Move Item Here ⌥⌘V), Paste Shortcut, Paste as New File
  3. Move To ▸, Copy To ▸
  4. Select All ⌘A, Select None ⌥⌘A, Invert Selection
  5. system items (AutoFill, Start Dictation, Emoji & Symbols)

  File menu: New Window, New Tab, New Folder ⇧⌘N, New Folder with Selection ⌃⌘N, New ▸, Open, …, Rename F2, Duplicate ⌘D, Create Shortcut ⌃⌘A, Move to Trash ⌘⌫, Delete Immediately ⌥⌘⌫, Send To ▸.
- **design:** Standard Mac menu structure; the Windows command names are kept.
- **feasibility:** full
- **priority:** P0

---

### 16. Keyboard shortcut summary for this area

| Command | Windows | Mac (proposed) | Notes / conflicts |
|---|---|---|---|
| Copy | Ctrl+C, Ctrl+Insert | ⌘C | — |
| Cut | Ctrl+X | ⌘X | Finder has no file cut; ours is MacExplorer-only (OPS-010) |
| Paste | Ctrl+V, Shift+Insert | ⌘V | — |
| Move item here (Finder compat) | — | ⌥⌘V | Always moves |
| Paste shortcut | — (ribbon) | menu only | ⌃⌘A is taken by Create Shortcut |
| Paste as new file | — | menu only | Mac extension |
| Copy as path | Ctrl+Shift+C | ⌥⌘C | ⇧⌘C = "Go to Computer/This Mac" (NAV) |
| Move to / Copy to | — (ribbon) | menu only (suggested ⌃⌥⌘M / ⌃⌥⌘C) | verify free |
| Duplicate | — | ⌘D | Windows Ctrl+D = delete; not mapped |
| Delete to Trash | Delete, Ctrl+D | ⌘⌫, ⌦ | ⌫ alone = Back (NAV) |
| Delete permanently | Shift+Delete | ⌥⌘⌫, ⇧⌦ | Always confirmed |
| Rename | F2 | F2 (fn+F2), optional ↩ | Preference "Return key: Open / Rename" |
| Rename next / previous | Tab / Shift+Tab (in editor) | ⇥ / ⇧⇥ | — |
| Cancel rename | Esc | ⎋, ⌘. | — |
| New folder | Ctrl+Shift+N | ⇧⌘N | Same as Finder |
| New folder with selection | — | ⌃⌘N | Mac extension |
| Create shortcut (alias) | — (Alt-drag) | ⌃⌘A | Finder "Make Alias" |
| Undo | Ctrl+Z | ⌘Z | — |
| Redo | Ctrl+Y | ⇧⌘Z (optional ⌘Y) | ⌘Y = Quick Look in Finder |
| Select all | Ctrl+A | ⌘A | — |
| Select none | — | ⌥⌘A | Finder "Deselect All" |
| Invert selection | — | menu only | Bindable via App Shortcuts |
| Drag: force copy | Ctrl | ⌥ (macOS scheme) / ⌘ (Windows scheme) | OPS-023 |
| Drag: force move | Shift | ⌘ (macOS scheme) / ⇧ (Windows scheme) | OPS-023 |
| Drag: link | Alt, Ctrl+Shift | ⌥⌘ (macOS scheme) / ⌥ or ⌘⇧ (Windows scheme) | OPS-023 |
| Drag menu | right-drag | right-drag, optional ⌃-drag | OPS-025 |
| Cancel drag | Esc | ⎋ | — |
| File operations window | — | Window menu only | ⌥⌘L = Finder Go > Downloads |

---

### 17. Architecture notes for the plan (derived from the entries above)

- **`FileOperationEngine`** (Swift package target, no UI dependencies, fully unit-testable):
  - `FileOperation` actor with the kinds copy, move, trash, delete, rename, create, link and the inverse ops.
  - Descriptor-relative traversal (`openat` family), per-file `copyfile`/`fcopyfile` with clone and status callback, `renameatx_np` (`RENAME_EXCL`, `RENAME_SWAP`), `removefile`.
  - Conflict and error callbacks as `async` requests to a `FileOperationDelegate` (UI) that return policies.
  - Pause via a condition variable, cancel via `COPYFILE_QUIT`.
  - Throttled `AsyncStream<OperationProgress>`.
- **`UniqueNameGenerator`**: pure and localized (OPS-006, OPS-061, OPS-095, OPS-101).
- **`ClipboardController`**: cut set, marker type, `changeCount` polling, file promises (OPS-001 to OPS-013).
- **`DragDropCoordinator`**: default effect, modifier schemes, right-drag menu, floating label, spring-loading (OPS-022 to OPS-040).
- **`FileOperationCenter` + `FileOperationsWindow`**: SwiftUI progress, conflicts and errors, Dock tile, notifications, sleep assertion, quit guard (OPS-041 to OPS-052, OPS-059 to OPS-074).
- **`FileOperationUndoCoordinator`**: one app-wide `UndoManager`, separate field-editor undo (OPS-106 to OPS-111).
- **`PrivilegedHelper`** (`SMAppService` daemon + XPC): elevation for the "Continue" path (OPS-066), feature-flagged.
- **Tests:**
  - Engine tests run against temporary APFS directories and also a RAM-disk/`hdiutil`-created **case-sensitive APFS**, **FAT32/exFAT** and **HFS+** image, to cover name rules, case, AppleDouble, 4 GiB limits (sparse files), long paths (> 1024 bytes), locked files, symlinks, packages, cancellation mid-file (large sparse file), conflicts (every Replace/Skip/Keep-both combination), folder merge and undo round-trips.
  - UI tests (XCUITest) cover ⌘X/⌘V ghosting, the conflict sheets and rename Tab navigation.

### 18. Open verification items (collected)

1. Exact Windows 11 25H2 strings: "Replace or Skip Files" singular/plural, "Confirm Folder Replace" message, "Item Not Found", "not enough space", "File Too Large", "Destination Path Too Long", "Paused - x% complete", the progress title with several operations, the Move Items / Copy Items dialog text, the Create Shortcut wizard text, German strings.
2. Whether Ctrl+V with a folder selected pastes into the current folder (believed yes) and whether Esc cancels a pending cut (believed no).
3. Rename conflict behaviour on Windows 11 (prompt with "(2)" vs automatic numbering) and multi-rename extension handling.
4. The Windows undo depth and whether undoing a copy prompts.
5. Dragging `.exe` files: default link or move on 25H2. Drop-on-tab hover-switch.
6. macOS: Finder "Put Back" for items trashed via `FileManager.trashItem`; the NSOutlineView built-in drag auto-expand; the collection-view autoscroll during drag; `writeBookmarkData` setting the alias flag; `.inetloc` vs `.webloc` per scheme; System Settings URL schemes on macOS 26+; the pasteboard-privacy enforcement state per release; that ⌃⌥⌘M and ⌃⌥⌘C are free; palette `NSMenu` suitability for the context-menu icon row.
7. **Probed facts (macOS 27.0, APFS):**
   - `copyfile(COPYFILE_ALL)` does not keep the creation date; clone and `FileManager.copyItem` do.
   - `renamex_np(RENAME_EXCL)` returns `EEXIST` onto an existing file and succeeds for case-only renames.
   - `FileManager.moveItem` and `URLResourceValues.name` also handle case-only renames.
   - `trashItem` returns `~/.Trash/<name>`.
   - `NAME_MAX` = 255, `PATH_MAX` = 1024.
   - The APFS test volume is case-insensitive, supports cloning, and has max file size 2^55−1.
   - Finder sounds exist at `/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/{move to trash,empty trash}.aif` and `…/dock/drag to trash.aif`.

---

### Sources

Some secondary pages could not be fetched (HTTP 403) and were used only through their search-result summaries. These are: Ten Forums, Eleven Forum, Winaero, Neowin, Windows Forum, Pureinfotech and the PowerToys issue. Their statements are marked **(verify)** where they matter.

Microsoft documentation and blogs:
- Keyboard shortcuts in Windows (File Explorer section, drag modifiers): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Shell Clipboard Formats (CF_HDROP, CFSTR_PREFERREDDROPEFFECT, CFSTR_PERFORMEDDROPEFFECT, CFSTR_PASTESUCCEEDED, CFSTR_FILEDESCRIPTOR/FILECONTENTS, DragWindow/DROPDESCRIPTION): https://learn.microsoft.com/en-us/windows/win32/shell/clipboard
- Designing the Windows 8 file name collision experience: https://learn.microsoft.com/en-us/archive/blogs/b8/designing-the-windows-8-file-name-collision-experience
- Improving our file management basics: copy, move, rename, and delete (Windows 8): https://learn.microsoft.com/en-us/archive/blogs/b8/improving-our-file-management-basics-copy-move-rename-and-delete
- Permissions when you copy and move files (KB 310316): https://learn.microsoft.com/en-us/troubleshoot/windows-client/windows-security/permissions-on-copying-moving-files
- Windows Insider Blog, "Improving File Explorer & Context Menu: faster, simpler, and more customizable" (2026-08-17): https://blogs.windows.com/windows-insider/2026/08/17/improving-file-explorer-context-menu-faster-simpler-and-more-customizable/
- The Old New Thing, "In the file copy conflict dialog, what happened to the option to copy the new file with a numeric suffix?": https://devblogs.microsoft.com/oldnewthing/20190604-00/?p=102539
- The Old New Thing, "Will dragging a file result in a move or a copy?": https://devblogs.microsoft.com/oldnewthing/20041112-00/?p=37323
- The Old New Thing, "Drag/drop effects: The little drop information box": https://devblogs.microsoft.com/oldnewthing/20210513-00/?p=105212
- The Old New Thing, "Adding a confirmation dialog to every drag/drop operation does not solve the problem": https://devblogs.microsoft.com/oldnewthing/20130821-00/?p=3443
- Microsoft Q&A, rename to an existing name on Windows 11: https://learn.microsoft.com/en-us/answers/questions/4182211/how-to-rename-file-to-name-of-existing-one-with-re
- Microsoft Q&A, renaming multiple folders ("folder (1)", "folder (2)"): https://learn.microsoft.com/en-us/answers/questions/3766459/re-name-multiple-folders-to-same-name
- Microsoft Q&A, renaming files all at once ("Page (1)", "Page (2)"): https://learn.microsoft.com/en-us/answers/questions/4026114/how-to-rename-files-all-at-once-in-a-particular-or

Reviews and secondary sources:
- Windows Latest, context menu reduction / "Manage file" flyout (2025-11-24): https://www.windowslatest.com/2025/11/24/first-look-microsoft-reducing-ui-clutter-in-windows-11-starting-with-right-click-menu/
- Windows Latest, "New" in the navigation-pane modern context menu (2024-10-08): https://www.windowslatest.com/2024/10/08/windows-11-file-explorers-modern-context-will-finally-let-you-quickly-create-shortcuts/
- WinCentral, build 26340.9212 context menu: https://thewincentral.com/windows-11-insider-build-26340-9212-file-explorer-context-menu/
- How-To Geek, copying file and folder paths on Windows 11: https://www.howtogeek.com/how-to-copy-file-and-folder-paths-on-windows-11/
- NinjaOne, managing file name conflicts in Windows 11: https://www.ninjaone.com/blog/how-to-manage-file-name-conflicts-in-windows-11/
- TheWindowsClub, drag and drop in Windows 11 explained: https://www.thewindowsclub.com/windows-explorer-drag-and-drop
- Winaero / Neowin, drag-and-drop to address-bar breadcrumbs restored (KB5037853): https://winaero.com/the-ability-to-drag-n-drop-files-to-explorer-address-bar-is-now-in-release-preview/ , https://www.neowin.net/news/windows-11-file-explorer-finally-gets-fixes-for-broken-drag-and-drop-in-the-address-bar/
- Windows Forum, dark mode for file-operation dialogs in Insider builds: https://windowsforum.com/threads/windows-11-dark-mode-now-applies-to-file-operation-dialogs-in-insider-preview.378229/
- Ten Forums / Eleven Forum / NinjaOne, "Hide folder merge conflicts" (HideMergeConflicts): https://www.tenforums.com/tutorials/89182-show-hide-folder-merge-conflicts-windows-10-a.html , https://www.elevenforum.com/t/enable-or-disable-folder-merge-conflicts-in-windows-11.6738/ , https://www.ninjaone.com/blog/hide-windows-10-folder-merge-conflicts/
- Confirm Folder Replace dialog text sample ("This destination already contains a folder named …", "Do this for all current items", Yes/Skip/Cancel): https://groups.google.com/g/comp.mobile.android/c/0AK6D9YuROo/
- Geek Rewind, Undo and Redo in Windows 11 File Explorer: https://geekrewind.com/how-to-use-undo-and-redo-in-windows-11-file-explorer/
- PowerToys issue #16337, accidental undo/redo in Explorer: https://github.com/microsoft/PowerToys/issues/16337
- Pureinfotech, creating ZIP, 7z and TAR archives in Windows 11: https://pureinfotech.com/windows-11-create-7-zip-tar-archive-files/
- Blackbaud KB, "Windows can't create a shortcut here…": https://kb.blackbaud.com/articles/Article/60227
- Ask Leo, the extension change warning: https://askleo.com/what_does_if_you_change_a_file_name_extension_the_file_may_become_unusable_mean/

Apple and macOS:
- NSDraggingInfo `draggingSourceOperationMask` (Option = copy, Command = move, Option+Command = link): https://developer.apple.com/documentation/appkit/nsdragginginfo/draggingsourceoperationmask
- NSPasteboard.AccessBehavior (macOS 15.4+): https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum
- FileManager `trashItem(at:resultingItemURL:)`: https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)
- Michael Tsai, Pasteboard Privacy Preview in macOS 15.4 (and the comments on the macOS 26 status): https://mjtsai.com/blog/2025/05/12/pasteboard-privacy-preview-in-macos-15-4/
- Lapcat Software, the effects of macOS pasteboard privacy on apps: https://lapcatsoftware.com/articles/2025/5/3.html
- Local man pages on macOS 27.0: `copyfile(3)` (COPYFILE_CLONE, COPYFILE_EXCL, COPYFILE_DATA_SPARSE, status callback stages, COPYFILE_QUIT/ECANCELED, no progress callbacks for clones) and `removefile(3)` (REMOVEFILE_ALLOW_LONG_PATHS, status and error callbacks).
- Local probe program (Swift 6.3.3, macOS 27.0 APFS): behaviour of copyfile/clonefile/FileManager/renamex_np/trashItem as listed in section 18.
