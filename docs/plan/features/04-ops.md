[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.4 File operations, clipboard, drag and drop, rename, delete, new items, undo

This area specifies everything that moves, creates, renames or removes data: cut/copy/paste with Windows semantics on the macOS pasteboard, Copy as Path, Move To/Copy To, drag and drop (default effects, modifiers, drop menu, drop targets), the copy engine with its File Operations window, conflicts and folder merge, error handling (including damaged media, cloud providers and descriptor exhaustion), crash-safe publishing with a journal and recovery, delete and Trash operations, inline and batch rename, New Folder / New item templates, alias and link creation, and undo/redo. Behaviour follows Windows File Explorer; presentation, shortcuts and terminology follow the decision log (D-01…D-31), Appendix A (Command IDs, shortcuts), Appendix B (setting keys) and Appendix C (property keys, size formatting). Where the research proposed something the decision log or a catalog replaced, the entry states the binding result and names the superseded proposal in *Notes*. All writing goes through `ExplorerOperations.FileOperationEngine` jobs; UI packages only present state from `ExplorerModel` and answer the engine's async `ConflictResolver`/`ErrorResolver` requests through `DialogPresenting`.

Common rules for every entry in this section:

- **Sizes** in every operation text follow `view.sizeUnits` (binary by default) and the adaptive algorithm of Appendix C §C.4.2 (D-02); dates follow Appendix C §C.4.3 (D-22).
- **Wording**: one vocabulary per language (D-12; no terminology mode, Appendix B §B.6): English "Trash", "item/items", "alias"; German „Papierkorb“, „Objekt/Objekte“, „Alias“, informal „du“, curly quotes („…“ / “…”), U+2026 with a no-break space before it in German menu titles. Button titles are verbs unless an entry keeps a Windows [Yes]/[No].
- **Strings** live in the String Catalog of the package that shows them (plan §8), with plural variations for counts and positional placeholders when a string has more than one.
- **Read-only locations** (Home with its Recent section, This Mac, Network, Trash, search results, Gallery, archives on read-only volumes) disable Paste, New and drops; commands on items still work where the item is real. There is no separate Recents location: `go.recents` (⇧⌘F) opens Home with the Recent section focused (NAV-076, PANE-046).
- **Logging**: `Logger(subsystem: "de.macexplorer", category: "ops")`, paths with `privacy: .private` (plan §4.7).
- **Tests** never touch the user's real Trash, home folders or settings; volume-specific behaviour is tested on `hdiutil` images (APFS, case-sensitive APFS, HFS+, exFAT, FAT32) created by the tests.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| OPS-001 | Copy items to the clipboard | P0 | full | ExplorerModel |
| OPS-002 | Cut items (mark for move) | P0 | full | ExplorerModel |
| OPS-003 | Cut-state lifecycle | P0 | full | ExplorerModel |
| OPS-004 | Paste | P0 | full | ExplorerCommands |
| OPS-005 | Paste a copy into the same folder | P0 | full | ExplorerOperations |
| OPS-006 | Copy-name generation algorithm | P0 | full | ExplorerCore |
| OPS-007 | Paste or drop file promises | P1 | partial | ExplorerModel |
| OPS-008 | Paste as New File | P2 | full | ExplorerCommands |
| OPS-009 | Paste Alias (Windows "Paste shortcut") | P1 | full | ExplorerCommands |
| OPS-010 | Clipboard interoperability with Finder and other apps | P0 | partial | ExplorerModel |
| OPS-011 | Selection after paste, drop and create | P1 | full | ExplorerModel |
| OPS-012 | Pasteboard privacy compliance | P1 | full | ExplorerModel |
| OPS-013 | Copy/cut from search results and virtual views | P1 | full | ExplorerOperations |
| OPS-014 | Copy as Path | P0 | full | ExplorerCommands |
| OPS-015 | Copy address from the address bar | — | — | → NAV-018 |
| OPS-016 | Copy name and other path variants | P2 | full | ExplorerCommands |
| OPS-017 | Move To | P1 | full | ExplorerCommands |
| OPS-018 | Copy To | P1 | full | ExplorerCommands |
| OPS-019 | Recent destinations list | P2 | full | ExplorerStores |
| OPS-020 | Send To submenu | — | — | → DEV-142 |
| OPS-021 | Duplicate | P1 | full | ExplorerCommands |
| OPS-022 | Default drop effect | P0 | full | ExplorerModel |
| OPS-023 | Modifier keys while dragging | P0 | full | ExplorerModel |
| OPS-024 | Drop description label and cursor badges | P1 | partial | ExplorerDesign |
| OPS-025 | Drop menu (secondary-button drag) | P1 | partial | ExplorerDesign |
| OPS-026 | Drop onto folders and items in the content area | P0 | full | ExplorerBrowserUI |
| OPS-027 | Drop onto breadcrumb segments | — | — | → NAV-019 |
| OPS-028 | Drop onto navigation pane nodes, with auto-expand | — | — | → PANE-026 |
| OPS-029 | Drop onto tabs | — | — | → TAB-029 |
| OPS-030 | Drag onto another window / taskbar button | P2 | n/a | App |
| OPS-031 | Drop onto applications | P1 | full | ExplorerBrowserUI |
| OPS-032 | Drop onto archives | P2 | partial | ExplorerBrowserUI |
| OPS-033 | Drop onto Trash, volumes and special targets | P1 | full | ExplorerChromeUI |
| OPS-034 | Drag from MacExplorer to other apps | P0 | full | ExplorerBrowserUI |
| OPS-035 | Drag into MacExplorer from other apps | P1 | full | ExplorerModel |
| OPS-036 | Multi-item drag image with count badge | P1 | full | ExplorerBrowserUI |
| OPS-037 | Autoscroll, drag threshold and cancel | P1 | full | ExplorerBrowserUI |
| OPS-038 | Drags within the same folder | P1 | full | ExplorerModel |
| OPS-039 | Invalid drop targets | P0 | full | ExplorerModel |
| OPS-040 | Drag Tray (share while dragging) | — | — | → DEV-140 |
| OPS-041 | File Operations window: compact view | P0 | full | ExplorerDialogsUI |
| OPS-042 | File Operations window: More details | P1 | full | ExplorerDialogsUI |
| OPS-043 | Several concurrent operations | P0 | full | ExplorerOperations |
| OPS-044 | Pause, resume and cancel | P0 | full | ExplorerOperations |
| OPS-045 | Dock tile progress | P1 | full | ExplorerDialogsUI |
| OPS-046 | Discovery and pre-flight checks | P0 | full | ExplorerOperations |
| OPS-047 | Parallelism and queueing | P2 | full | ExplorerOperations |
| OPS-048 | Network interruption handling | P1 | partial | ExplorerOperations |
| OPS-049 | Sleep prevention and quit protection | P0 | full | App |
| OPS-050 | Completion notifications and sounds | P2 | full | ExplorerModel |
| OPS-051 | Progress visible to other apps | P2 | full | ExplorerOperations |
| OPS-052 | Dialog theming | P1 | full | ExplorerDialogsUI |
| OPS-053 | Move and copy mechanics | P0 | full | ExplorerOperations |
| OPS-054 | Metadata preservation | P0 | full | ExplorerOperations |
| OPS-055 | Encryption loss warning | P2 | n/a | ExplorerOperations |
| OPS-056 | Links, packages, hard links, sparse and special files | P1 | full | ExplorerOperations |
| OPS-057 | Long path and long name handling | P1 | full | ExplorerOperations |
| OPS-058 | Cloud placeholder (dataless) files | P1 | partial | ExplorerOperations |
| OPS-059 | "Replace or Skip Files" dialog | P0 | full | ExplorerDialogsUI |
| OPS-060 | "File Conflicts" detailed dialog | P0 | full | ExplorerDialogsUI |
| OPS-061 | Keep both naming | P0 | full | ExplorerCore |
| OPS-062 | Folder merge and "Confirm Folder Replace" | P0 | full | ExplorerOperations |
| OPS-063 | File/folder type collision | P1 | full | ExplorerOperations |
| OPS-064 | Same source and destination; destination inside source | P0 | full | ExplorerOperations |
| OPS-065 | Error dialog framework | P0 | full | ExplorerDialogsUI |
| OPS-066 | Access denied and administrator elevation | P1 | partial | ExplorerOperations |
| OPS-067 | File in use | P2 | partial | ExplorerOperations |
| OPS-068 | Path or name too long | P1 | full | ExplorerOperations |
| OPS-069 | Destination full; file too large for the file system | P0 | full | ExplorerOperations |
| OPS-070 | Source item missing | P0 | full | ExplorerOperations |
| OPS-071 | Read-only or write-protected destination | P1 | full | ExplorerOperations |
| OPS-072 | Privacy (TCC) denials | P0 | full | ExplorerOperations |
| OPS-073 | Names invalid on the destination file system | P1 | full | ExplorerCore |
| OPS-074 | Unexpected errors | P0 | full | ExplorerDialogsUI |
| OPS-075 | Move to Trash | P0 | full | ExplorerOperations |
| OPS-076 | Delete Permanently | P0 | full | ExplorerOperations |
| OPS-077 | "Display delete confirmation dialog" setting | P1 | full | ExplorerCommands |
| OPS-078 | Items that can't be moved to the Trash | P0 | full | ExplorerOperations |
| OPS-079 | Recycle Bin settings per volume | — | — | → DEV-101 |
| OPS-080 | Delete progress and discovery | P1 | full | ExplorerOperations |
| OPS-081 | Deleting locked, protected or hidden items | P1 | full | ExplorerOperations |
| OPS-082 | Delete feedback sound | P2 | full | ExplorerModel |
| OPS-083 | Start rename | P0 | full | ExplorerBrowserUI |
| OPS-084 | Initial text selection | P0 | full | ExplorerBrowserUI |
| OPS-085 | Commit, cancel, Tab to next item | P0 | full | ExplorerBrowserUI |
| OPS-086 | Invalid characters | P0 | full | ExplorerDesign |
| OPS-087 | Name normalisation rules | P1 | full | ExplorerCore |
| OPS-088 | Extension change warning | P0 | full | ExplorerModel |
| OPS-089 | Name conflict on rename | P1 | full | ExplorerModel |
| OPS-090 | Case-only rename | P1 | full | ExplorerOperations |
| OPS-091 | Rename several items at once | P1 | full | ExplorerModel |
| OPS-092 | Rename with hidden extensions | P1 | full | ExplorerModel |
| OPS-093 | Names beginning with a dot | P1 | full | ExplorerModel |
| OPS-094 | Batch Rename dialog | P2 | full | ExplorerDialogsUI |
| OPS-095 | New Folder | P0 | full | ExplorerCommands |
| OPS-096 | New item submenu (templates) | P1 | partial | ExplorerOperations |
| OPS-097 | Template default names | P1 | full | ExplorerOperations |
| OPS-098 | User-defined templates | P2 | full | ExplorerOperations |
| OPS-099 | New in the navigation pane and background menus | P1 | full | ExplorerChromeUI |
| OPS-100 | New Folder with Selection | P2 | full | ExplorerCommands |
| OPS-101 | Create Alias | P1 | full | ExplorerOperations |
| OPS-102 | New Alias wizard | P1 | full | ExplorerDialogsUI |
| OPS-103 | Internet shortcuts | P2 | partial | ExplorerOperations |
| OPS-104 | Symbolic and hard links | P2 | full | ExplorerOperations |
| OPS-105 | Alias name edge cases | P2 | full | ExplorerCore |
| OPS-106 | Undo | P0 | full | ExplorerModel |
| OPS-107 | Redo | P0 | full | ExplorerModel |
| OPS-108 | Undo action names | P1 | full | ExplorerModel |
| OPS-109 | Undo semantics per operation | P0 | full | ExplorerOperations |
| OPS-110 | Undo validation and confirmations | P1 | full | ExplorerOperations |
| OPS-111 | Undo history scope and depth | P1 | full | ExplorerModel |
| OPS-112 | Select all | — | — | → VIEW-188 |
| OPS-113 | Select none | — | — | → VIEW-189 |
| OPS-114 | Invert selection | — | — | → VIEW-190 |
| OPS-115 | Item check boxes | — | — | → VIEW-191 |
| OPS-116 | Keyboard selection model | — | — | → VIEW-186 |
| OPS-117 | Hidden and system files in operations | P1 | full | ExplorerOperations |
| OPS-118 | POSIX read-only vs Locked | P1 | full | ExplorerOperations |
| OPS-119 | Packages and bundles as single items | P0 | full | ExplorerOperations |
| OPS-120 | Quarantine survives copies | P1 | full | ExplorerOperations |
| OPS-121 | Operations on removable, network, device and archive locations | P2 | partial | ExplorerOperations |
| OPS-122 | Command bar placement of file commands | — | — | → CMD-001 |
| OPS-123 | Context-menu placement of file commands | — | — | → CMD-190 |
| OPS-124 | Menu bar Edit menu | — | — | → CMD-502 |
| OPS-G001 | Name and path fields never change what the user types | P0 | full | ExplorerDesign |
| OPS-G002 | Paste, drop and dictation into name fields | P1 | full | ExplorerDesign |
| OPS-G003 | Text-service menus and the Tab key in name fields | P1 | full | ExplorerDesign |
| OPS-G004 | Verbatim-input tests | P0 | full | ExplorerDesign |
| OPS-G005 | Temp-then-rename publishing | P0 | full | ExplorerOperations |
| OPS-G006 | Rename capabilities per volume (FAT32 swap trap) | P0 | full | ExplorerOperations |
| OPS-G007 | Replace without data loss on every file system | P0 | full | ExplorerOperations |
| OPS-G008 | Durability barriers | P0 | full | ExplorerOperations |
| OPS-G009 | Operation journal | P0 | full | ExplorerOperations |
| OPS-G010 | Recovery at relaunch | P0 | full | ExplorerOperations |
| OPS-G011 | Temp and backup naming and hygiene | P1 | full | ExplorerOperations |
| OPS-G012 | Resume interrupted copies | P2 | partial | ExplorerOperations |
| OPS-G013 | Finder busy and in-progress markers | P2 | full | ExplorerFileSystem |
| OPS-G014 | Detect a source that changed while being copied | P1 | full | ExplorerOperations |
| OPS-G015 | "File Changed While Copying" dialog and policy | P1 | full | ExplorerDialogsUI |
| OPS-G016 | Busy items: downloads and files being written | P1 | full | ExplorerOperations |
| OPS-G017 | Consistency warnings for open databases and libraries | P2 | partial | ExplorerOperations |
| OPS-G018 | Raise the soft descriptor limit at launch | P0 | full | App |
| OPS-G019 | Central descriptor budget | P0 | full | ExplorerCore |
| OPS-G020 | Bounded descriptors in the copy engine | P1 | full | ExplorerOperations |
| OPS-G021 | EMFILE and ENFILE handling | P0 | full | ExplorerOperations |
| OPS-G022 | Descriptor stress test | P0 | full | App |
| OPS-G023 | Cloud provider detection for operations | P1 | full | ExplorerSystem |
| OPS-G024 | Offline writes are "waiting to upload", not errors | P1 | full | ExplorerModel |
| OPS-G025 | Post-copy upload monitoring and deferred errors | P1 | partial | ExplorerSystem |
| OPS-G026 | Provider error catalogue | P1 | partial | ExplorerOperations |
| OPS-G027 | Names, sizes and items that providers reject or exclude | P2 | partial | ExplorerCore |
| OPS-G028 | Provider-side renames and conflict copies | P2 | partial | ExplorerModel |
| OPS-G029 | Classification of read, write and device errors | P0 | full | ExplorerOperations |
| OPS-G030 | "Can't read from the source file or disk" | P0 | full | ExplorerDialogsUI |
| OPS-G031 | "The file or directory is corrupted and unreadable" | P1 | full | ExplorerDialogsUI |
| OPS-G032 | Device removed or not ready during an operation | P0 | full | ExplorerOperations |
| OPS-G033 | Smaller-block retries, rescue copy, escalation | P1 | full | ExplorerOperations |
| OPS-G034 | End-of-operation summary of skipped and failed items | P1 | full | ExplorerDialogsUI |
| OPS-G035 | String Catalog architecture | P0 | full | ExplorerCore |
| OPS-G036 | Terminology glossary | P0 | full | ExplorerCore |
| OPS-G037 | German and English style rules | P0 | full | ExplorerCore |
| OPS-G038 | Message catalogue for the OPS area | P0 | full | ExplorerDialogsUI |
| OPS-G039 | Inconsistencies across the research files | P1 | full | ExplorerCore |
| OPS-G040 | String-coverage and localization tests | P0 | full | ExplorerCore |
| OPS-G041 | Verification procedure for unverified strings | P1 | full | ExplorerCore |

#### 6.4.1 Clipboard: cut, copy, paste

**OPS-001 · Copy items to the clipboard** — `P0` · `full` · owner: ExplorerModel(FileClipboard)
- Behaviour: `edit.copy` (⌘C) puts the *selected items* (never their contents) on the general pasteboard and replaces any earlier content, which also ends an earlier cut (OPS-003). Works in the item list (all layouts, Home, This Mac tiles that are real folders, search results with items from many folders), in the navigation pane (the selected tree folder) and in the Trash view (the real trashed files). Disabled with nothing selected and while only virtual items are selected (Network hosts, the This Mac root). Titles are count-aware: "Copy" / "Copy “%@”" / "Copy %lld Items", German „Kopieren“ / „„%@“ kopieren“ / „%lld Objekte kopieren“. Feedback: the status bar shows "3 items copied" / „3 Objekte kopiert“ for 2 s and VoiceOver announces the same text at medium priority (A11Y-G027). When a text field (rename, address, search) is first responder, ⌘C copies text (nil-targeted `copy:`, Appendix A §1.3 rule 10).
- Mac implementation: `NSPasteboard.general.clearContents()`, then `writeObjects(urls as [NSURL])` (one `public.file-url` item per file, readable by Finder, Mail, Terminal and every other app), plus one private item of the exported type `de.macexplorer.MacExplorer.preferred-drop-effect` (declared in `UTExportedTypeDeclarations`) with the value `copy`. `FileClipboard` stores the `changeCount` returned after writing. Search-result and Trash items resolve to their real URLs; archive entries are written as file promises (DEV-081). Command bar item 3 and the [CLIP] block of the context menus (Appendix A §5.1, §6.1). `⌃Help`/Ctrl+Insert is not bound by default (Appendix A §7 #58).
- Notes: Finder uses the same key and the same pasteboard representation, so copies interoperate both ways (OPS-010).

**OPS-002 · Cut items (mark for move)** — `P0` · `full` · owner: ExplorerModel(FileClipboard)
- Behaviour: `edit.cut` (⌘X) writes the same pasteboard content as Copy but marks it as a move; nothing moves until Paste (OPS-004). Cut items are drawn **ghosted at 50 % opacity** (the same treatment as hidden items, plan §5.3, VIEW-141) in every window, tab, layout and in the navigation pane, and their accessibility label gains "cut" / „ausgeschnitten“. If the user never pastes, the items stay where they are. Titles: "Cut" / "Cut “%@”" / "Cut %lld Items", German „Ausschneiden“ / „„%@“ ausschneiden“ / „%lld Objekte ausschneiden“. Feedback: "3 items cut" / „3 Objekte ausgeschnitten“ in the status bar (2 s) and as a VoiceOver announcement (A11Y-G027). Cut is disabled for items that cannot be moved (items on read-only volumes, locked volumes, virtual items).
- Mac implementation: file URLs as in OPS-001 plus the marker value `move`. `FileClipboard` (`@MainActor @Observable`) holds the cut set — file identity as `fileResourceIdentifierKey` plus the standardized path — and the `changeCount` it wrote. `ItemIconView` (ExplorerDesign) and the tree cells observe `FileClipboard.cutSet` through `ObservationTracker` and set `alphaValue = 0.5`. Items that disappear (FSEvents change sets) leave the cut set.
- Notes: Finder has no file cut; this is a core requirement (plan §1.1). Other apps see an ordinary copy (OPS-010).

**OPS-003 · Cut-state lifecycle** — `P0` · `full` · owner: ExplorerModel(FileClipboard)
- Behaviour: the cut state (ghosting and the "move" meaning of Paste) ends when (a) the cut is pasted — the pasteboard is then cleared and Paste becomes disabled; (b) anything else is written to the pasteboard, by MacExplorer or any other app; (c) a cut item disappears (only that item leaves the set); (d) the user presses ⎋ in the item list or navigation tree while no rename, drag, open infotip or search is active (Appendix A §3.1: the first ⎋ cancels the pending cut; the file URLs stay on the pasteboard and a later Paste copies). Closing windows does not end a cut; quitting MacExplorer does (after relaunch the ownership check fails and Paste copies). When the cut ends because another app changed the pasteboard and MacExplorer is active, VoiceOver hears "Cut cancelled. The clipboard changed." / „Ausschneiden aufgehoben. Die Zwischenablage wurde geändert.“ at low priority.
- Mac implementation: macOS has no pasteboard-changed notification: while a cut is pending, a 0.5 s timer and `NSApplication.didBecomeActiveNotification` compare `NSPasteboard.general.changeCount` with the stored value (reading `changeCount` never triggers the pasteboard privacy alert, OPS-012); a difference clears the cut set. The timer runs only while a cut is pending. ⎋ sets `FileClipboard.cutCancelled`, which makes Paste copy without touching the pasteboard.
- Notes: Windows keeps a cut on Esc; ⎋-cancels-cut is the catalog's deliberate Mac addition (Appendix A §3.1, supersedes the research's "off by default" option).

**OPS-004 · Paste** — `P0` · `full` · owner: ExplorerCommands(ClipboardCommandHandler)
- Behaviour: `edit.paste` (⌘V) pastes the file items on the pasteboard into a **target folder**: ⌘V in the item list → the open folder, even when a subfolder is selected; context menu of a folder item or navigation-pane node ("Paste Into Folder" / „In Ordner einsetzen“) → that folder; folder background → the open folder; ⌘V with focus in the navigation tree → the selected node. A **move** happens when the marker is `move`, the pasteboard `changeCount` still equals the value MacExplorer wrote and the cut was not cancelled; after it the pasteboard is cleared. Otherwise a **copy** happens and the pasteboard stays, so the user can paste again. `edit.moveItemHere` (⌥⌘V, Option alternate "Move Item Here" / „Objekt hierher bewegen“, count variant "Move %lld Items Here") always moves, whatever the marker says (Finder muscle memory for items copied in Finder). Pasting a cut into the folder it came from does nothing (no dialog). Destination inside a source → OPS-064; name collisions → OPS-059 to OPS-063; a write-only destination (drop box) shows the NAV-G022 warning first when `files.warnBeforeDropBox` is on; a stale cut whose sources are gone → OPS-070 per missing item. Afterwards the new items are selected (OPS-011). Paste is disabled when the pasteboard holds no file URLs or file promises, and in read-only locations. Titles: "Paste" / "Paste %lld Items" / "Paste Into Folder", German „Einsetzen“ / „%lld Objekte einsetzen“ / „In Ordner einsetzen“ (Appendix A; see Open issues on „Einsetzen“).
- Mac implementation: validation reads only `NSPasteboard.general.types` / `availableType(from: [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes)`; the contents are read only inside the paste action (OPS-012): `readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])` plus the marker. File promises are not received by a paste: AppKit receives them only while a drag is performed, so a paste of promises reports "Nothing to paste" (OPS-007). The handler builds a `FileOperationJob` (move or copy) for the engine; the target comes from `CommandContext` (clicked item, focused view, selection). With a text field first responder, ⌘V pastes text.
- Notes: Windows `Shift+Insert` is not bound by default (Appendix A §7 #58). Dependencies: OPS-005, OPS-011, OPS-013, OPS-053, OPS-059.

**OPS-005 · Paste a copy into the same folder** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: copying items into the folder that already contains them (Copy + Paste, ⌥-drag within the folder, `file.duplicate`) never raises a conflict: each copy gets a generated name (OPS-006). Windows style (`files.copyNaming = windows`, default): `Report.docx` → `Report - Copy.docx` → `Report - Copy (2).docx` → `Report - Copy (3).docx`; folders: `Photos` → `Photos - Copy`. German: `Report - Kopie.docx`, `Report - Kopie (2).docx`. Finder style (`files.copyNaming = finder`): `Report copy.docx`, `Report copy 2.docx` / German `Report Kopie.docx`, `Report Kopie 2.docx`. A cut pasted into its own folder is a no-op.
- Mac implementation: the engine detects "source parent == destination" by the parent's `fileResourceIdentifier` and asks `NameGenerator` (`.copySuffix`) for the name; on APFS the copy is a clone (`fclonefileat`/`COPYFILE_CLONE`), instant and space-free (OPS-053).
- Notes: Windows naming by default, Finder naming as the setting (plan §5.8).

**OPS-006 · Copy-name generation algorithm** — `P0` · `full` · owner: ExplorerCore(NameGenerator)
- Behaviour: one pure generator with the strategies `.copySuffix` (copies), `.numbered` (keep both, new items), `.aliasSuffix` (aliases, D-11). Rules:
  - Files and packages (`.copySuffix`, `.numbered`): the suffix goes before the **last** extension (`archive.tar.gz` → `archive.tar - Copy.gz`); a name whose only dot is the leading one (`.gitignore`) has no extension (`.gitignore - Copy`); names without an extension get the suffix at the end (`README - Copy`). Ordinary folders are never split (`v1.2` → `v1.2 - Copy`).
  - Aliases (`.aliasSuffix`): the suffix is appended after the **full** name, extension included, for files, packages and folders alike (`Report.pdf` → `Report.pdf - Alias`, like Windows `Report.pdf - Shortcut`; `archive.tar.gz` → `archive.tar.gz - Alias`); the alias has no extension of its own (OPS-009, OPS-101, OPS-105, D-11).
  - Windows style: first copy ` - Copy`, then ` - Copy (n)` with the **lowest free n ≥ 2**; copying a copy nests (`Report - Copy - Copy.docx`). Keep both and new items use ` (n)`, lowest free n ≥ 2 (`photo (2).jpg`, `New folder (2)`). Aliases use ` - Alias`, then ` - Alias (n)` (D-11).
  - Finder style (`files.copyNaming = finder`): ` copy`, then ` copy n` (n ≥ 2); keep both ` n`; aliases ` alias`, ` alias n`. German: ` Kopie`, ` Kopie n`, ` Alias`.
  - Localized suffixes from the ExplorerCore catalog: English ` - Copy`, ` - Copy (%lld)`, ` (%lld)`, ` - Alias`; German ` - Kopie`, ` - Kopie (%lld)`, ` (%lld)`, ` - Alias`. Other languages fall back to English.
  - The result never exceeds 255 UTF-8 bytes (`NAME_MAX`): the base name is truncated on grapheme-cluster boundaries, never the suffix or the extension.
- Mac implementation: `NameGenerator` is a `Sendable` struct with an injected existence probe. The engine's probe uses the file system (`fstatat` in the destination directory), never string comparison, because APFS is case- and normalization-insensitive by default. Creation is race-safe: `O_EXCL` / `RENAME_EXCL` / `COPYFILE_EXCL` (or the placeholder method of OPS-G006), retrying with the next number on `EEXIST`. Generated names are built in display space and pass `NameValidator` (a generated name containing `:` is refused, NAV-G005).
- Notes: the research's optional "known double extension" rule is not adopted (Windows last-dot rule only). Used by OPS-005, OPS-061, OPS-091, OPS-095, OPS-097, OPS-100, OPS-101, OPS-105.

**OPS-007 · Paste or drop file promises** — `P1` · `partial` · owner: ExplorerModel(DragPasteboard)
- Behaviour: content that is not a file yet (Mail attachments, Photos, Safari images, Messages, archive entries dragged from another app) is written as real files into the target folder by a **drop**, with the same conflict handling, progress row and selection as a normal copy. Nothing is shown when a promise resolves in under 1 s. File promises cannot be pasted: Paste with only promises on the pasteboard receives nothing and reports "Nothing to paste" / „Nichts zum Einsetzen“ (status bar and beep).
- Mac implementation: register `NSFilePromiseReceiver.readableDraggedTypes` for drops and read the `NSFilePromiseReceiver` objects inside `performDragOperation`. `receivePromisedFiles(atDestination:options:operationQueue:reader:)` must be called while the drag is performed (`prepareForDragOperation`/`performDragOperation`/`concludeDragOperation`); AppKit raises `NSInternalInconsistencyException` otherwise, which is why promises on the general pasteboard cannot be received. Receiving begins synchronously into a staging folder on the destination volume (`FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)`); a move job from staging into the destination then runs through the conflict pipeline once the files are there. Staging folders are removed after the job (also after a cancelled job and by OPS-G010 recovery).
- Notes: Windows equivalent CFSTR_FILEDESCRIPTOR/CFSTR_FILECONTENTS, which Windows also accepts from the clipboard. Feasibility partial: macOS has no public way to receive promises outside a drag.

**OPS-008 · Paste as New File** — `P2` · `full` · owner: ExplorerCommands(ClipboardCommandHandler)
- Behaviour: `edit.pasteAsNewFile` ("Paste as New File" / „Als neue Datei einsetzen“; Edit menu and folder background menu, menu only) is shown only when the pasteboard holds no file URLs but an image (`public.png`, `public.tiff`), plain text, RTF or a web URL. It creates `Pasted Image.png`, `Pasted Text.txt`, `Pasted Text.rtf` or an internet shortcut named after the page title or host (OPS-103); German `Eingefügtes Bild.png`, `Eingefügter Text.txt`, `Eingefügter Text.rtf`. Names are made unique with OPS-006 `.numbered`; the new file is selected and enters rename mode. Plain ⌘V stays file-only (Windows semantics).
- Mac implementation: ImageIO `CGImageDestination` (PNG), `Data` for text, `NSAttributedString` RTF data; runs as a create job (undo "Paste" removes it to the Trash, OPS-109). Reading the pasteboard contents happens only in this explicit command (OPS-012).
- Notes: not in Explorer (PowerToys Advanced Paste). ⌥⇧⌘V stays Paste and Match Style for text fields (Appendix A §7 #43), so the command has no default key.

**OPS-009 · Paste Alias (Windows "Paste shortcut")** — `P1` · `full` · owner: ExplorerCommands(ClipboardCommandHandler)
- Behaviour: `edit.pasteAlias` (⌃⌘V; "Paste Alias" / „Alias einsetzen“; Edit menu and folder background menu) creates one alias per pasteboard item in the target folder, named with the alias style of `files.copyNaming` (`Report.pdf - Alias`, Finder style `Report.pdf alias`; D-11). Works for copy and cut pasteboards and does **not** consume a cut. `files.aliasKind = symbolicLink` makes symbolic links instead. Undoable ("Paste Alias").
- Mac implementation: for each URL `bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)` (OPS-101) or `createSymbolicLink(at:withDestinationURL:)`; one create job, one undo group.
- Notes: the research's "menu only" is superseded by Appendix A (⌃⌘V, CMD-065). ⌃⌘A stays Create Alias for the selection.

**OPS-010 · Clipboard interoperability with Finder and other apps** — `P0` · `partial` · owner: ExplorerModel(FileClipboard)
- Behaviour (documented in the user guide, "Cut and paste with Finder"):
  - Copy in MacExplorer → paste in Finder, Mail, Slack, Terminal: works (standard file URLs).
  - Copy in Finder → ⌘V in MacExplorer copies; ⌥⌘V moves.
  - Cut in MacExplorer → ⌘V in Finder: Finder **copies** (it ignores the marker); the ghosting stays until the pasteboard changes. ⌥⌘V in Finder moves.
  - Pasting a copied file into a text field of another app pastes whatever that app reads (name, path or file); nothing to do.
- Mac implementation: only standard `public.file-url` items plus the private marker are written; the marker is never interpreted from other writers (a Finder copy never becomes a move by ⌘V).
- Notes: partial because macOS has no system-wide cut semantics; there is no API to make Finder honour a cut. Private markers of other file managers are not read (no documented format).

**OPS-011 · Selection after paste, drop and create** — `P1` · `full` · owner: ExplorerModel(SelectionModel)
- Behaviour: after a paste or drop into the open folder, the tab that started the operation selects the new items and scrolls the first one into view; other tabs showing the destination only refresh. After New Folder / new item / Paste as New File / Duplicate the item is selected and (for new items) enters rename mode (OPS-095). After Undo of a move or of Move to Trash, the restored items are selected in the tab that invoked Undo if it shows their folder.
- Mac implementation: the engine reports the produced URLs per job; `TabModel` waits until the watcher-driven `FolderContents` update contains them (match by resolved path, then file identity) and applies the selection with `scrollRowToVisible` / `scrollToItems(at:scrollPosition:)`. A selection change by the user in the meantime wins (the pending selection is dropped).
- Notes: Windows and Finder behave the same.

**OPS-012 · Pasteboard privacy compliance** — `P1` · `full` · owner: ExplorerModel(FileClipboard)
- Behaviour: normal use never triggers the macOS pasteboard access alert: pasteboard **contents** are read only inside user-originated Paste, Move Item Here, Paste Alias, Paste as New File and drop actions; menu, command-bar and context-menu validation and the cut tracking never read contents.
- Mac implementation: validation uses `types`, `availableType(from:)` and the `detect…` APIs; cut tracking uses `changeCount`. `NSPasteboard.accessBehavior` (macOS 15.4+) is logged at launch. The hosted test suite runs with the default `EnablePasteboardPrivacyDeveloperPreview` on and fails if an access alert would be shown.
- Notes: Windows has no clipboard privacy prompt. Enforcement state per macOS release is to be re-checked each release.

**OPS-013 · Copy/cut from search results and virtual views** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: items copied or cut from search results, a library, a tag view, Home (Recent, Favorites) or the Trash view are real files from many folders. They are pasted **flat** into the destination; items with the same name from different source folders collide **with each other** and go to the same conflict dialog as collisions with the destination (OPS-059). A cut from search results moves the items out of their many source folders.
- Mac implementation: a job accepts sources with different parents; pre-flight builds the destination name set of all sources (case- and normalization-folded according to the destination volume's `volumeSupportsCaseSensitiveNames`) and reports source-vs-source and source-vs-destination collisions in one batch. Search results supply real URLs (SEARCH area).
- Notes: same as Windows.

#### 6.4.2 Copy path

**OPS-014 · Copy as Path** — `P0` · `full` · owner: ExplorerCommands(ClipboardCommandHandler)
- Behaviour: `edit.copyAsPath` ("Copy as Path" / „Als Pfad kopieren“) puts the full POSIX path (NAV-G003) of every selected item on the pasteboard as **text only**, one path per line (LF), in view order; folders have no trailing slash; symlinks and aliases are copied as displayed (not resolved); search-result, library and Trash items give their real paths. Format `files.copyAsPath.format`: `quoted` (default, Windows parity: `"/Users/alex/My File.txt"`, quotes even without spaces), `plain`, `shellEscaped` (single-quoted, `'` written as `'\''`, safe in zsh with `$`, backticks and quotes), `fileURL` (`url.absoluteString`). `files.copyAsPath.abbreviateHome` (default off) writes `~/…`. The Option alternate `edit.copyAsPathUnquoted` (⌥⇧⌘C, "Copy as Pathname (Unquoted)") writes the plain form once. Feedback: "Path copied" / „Pfad kopiert“, "3 paths copied" / „3 Pfade kopiert“ (status bar and VoiceOver, A11Y-G027). Disabled with nothing selected (the folder's own path is `address.copyAddressAsText`, NAV-018).
- Mac implementation: `NSPasteboard.general.clearContents()` + `setString(_:forType: .string)`; formatting in a pure `PathListFormatter` (ExplorerCore) unit-tested for every format. Shortcuts per Appendix A: Windows preset ⇧⌘C plus hidden ⌥⌘C; Finder preset ⌥⌘C (⇧⌘C = Go ▸ This Mac there). Placement: Edit menu, [ORGANIZE-FILE] block of context menus, command bar "…" menu with a selection.
- Notes: writing text replaces a pending cut (OPS-003 (b)). The research's ⌥⌘C-only binding is superseded by Appendix A §7 #10. SMB `Copy as UNC Path` is `edit.copyAsUNCPath` (CMD-276, NETWORK area).

**OPS-015 · Copy address from the address bar** → specified in Navigation and address bar: NAV-018 (`address.copyAddress` writes the folder as a file URL plus its path string; `address.copyAddressAsText` writes only the path).

**OPS-016 · Copy name and other path variants** — `P2` · `full` · owner: ExplorerCommands(ClipboardCommandHandler)
- Behaviour: the submenu `edit.copyPathAsMenu` ("Copy Path As" / „Pfad kopieren als“, Edit menu and "More Options" in context menus) offers `edit.copyName` ("Copy Name" / „Namen kopieren“), `edit.copyNameWithoutExtension` („Namen ohne Erweiterung kopieren“), `edit.copyParentPath` ("Copy Parent Folder Path" / „Pfad des übergeordneten Ordners kopieren“) and `edit.copyHomeRelativePath` ("Copy Path Relative to Home" / „Pfad relativ zum Benutzerordner kopieren“, `~/…`; outside the home folder the absolute path). Several items → one line each in view order. Names are display names (a `/` in a Finder name stays `/`).
- Mac implementation: text-only pasteboard writes through `PathListFormatter`.
- Notes: Mac extension (Explorer has no Copy Name).

#### 6.4.3 Move To, Copy To, Send To, Duplicate

**OPS-017 · Move To** — `P1` · `full` · owner: ExplorerCommands(EditCommandHandler)
- Behaviour: `edit.moveTo` ("Move To" / „Verschieben nach“) is a dynamic submenu: up to 10 recent destinations (OPS-019), then Desktop, Documents, Downloads, Music, Pictures, Movies (localized names), separator, `edit.moveToFolder` ("Move to Folder…" / „In Ordner verschieben …“). Choosing an entry moves the selection there through the engine (conflicts, progress, undo). "Move to Folder…" opens a folder picker sheet on the browser window: message "Select the place where you want to move “%@”. Then click the Move button." / „Wähle den Ort aus, an den du „%@“ verschieben möchtest. Klicke dann auf „Verschieben“.“ (plural: "…move these %lld items…" / „…diese %lld Objekte…“), prompt button "Move" / „Verschieben“, a New Folder button; Cancel does nothing. Disabled with no movable selection. Destinations that are the source folder are disabled in the list.
- Mac implementation: `NSOpenPanel` as a sheet with `canChooseDirectories = true`, `canChooseFiles = false`, `canCreateDirectories = true`, `prompt`, `message`; the chosen URL is recorded in `RecentDestinationsStore`. No default shortcut (suggested ⌃⇧⌘M, Appendix A §7 #37); assignable in *Settings ▸ Keyboard*; addable to the command bar via `view.customizeCommandBar`.
- Notes: Windows 11 has no Move to (Windows 10 ribbon feature); restored as a Mac extension. The research's ⌃⌥⌘M suggestion is superseded (VoiceOver namespace, Appendix A §1.3 rule 5).

**OPS-018 · Copy To** — `P1` · `full` · owner: ExplorerCommands(EditCommandHandler)
- Behaviour: as OPS-017 with `edit.copyTo` ("Copy To" / „Kopieren nach“) and `edit.copyToFolder` ("Copy to Folder…" / „In Ordner kopieren …“): message "Select the place where you want to copy “%@”. Then click the Copy button." / „Wähle den Ort aus, an den du „%@“ kopieren möchtest. Klicke dann auf „Kopieren“.“, prompt "Copy" / „Kopieren“. Copying into the source folder is allowed and uses copy naming (OPS-005).
- Mac implementation: same component and panel; one shared recent-destination list with Move To. No default shortcut (suggested ⌃⇧⌘C).
- Notes: shared list chosen (Windows behaviour unverified).

**OPS-019 · Recent destinations list** — `P2` · `full` · owner: ExplorerStores(RecentDestinationsStore)
- Behaviour: remembers the last 10 destinations of Move To, Copy To and Extract To (`archive.extractToMenu`), most recent first, deduplicated by resolved path; entries whose bookmark no longer resolves (folder deleted, volume gone for good) are dropped when the menu is built; moved or renamed folders keep resolving. Cleared by *Clear History…* (`tools.clearHistory`, Appendix B §B.1.4).
- Mac implementation: actor with base directory injection; file `~/Library/Application Support/MacExplorer/recent-destinations.json` (versioned JSON, atomic write) holding bookmark data plus display name; unmounted volumes are kept but shown disabled with the volume name.
- Notes: updating the list from ordinary paste/drop is not done (keeps the list meaningful). Store missing from Appendix B §B.3.4 → Open issues.

**OPS-020 · Send To submenu** → specified in Share and devices: DEV-142 (`share.sendToMenu`; its copy, alias and ZIP targets run as engine jobs of this area: OPS-053, OPS-101, DEV-086).

**OPS-021 · Duplicate** — `P1` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: `file.duplicate` (⌘D; "Duplicate" / „Duplizieren“; File menu and [CLIP] block) copies every selected item into its own folder with copy naming (OPS-005/OPS-006), selects the copies, and registers one undo step ("Duplicate"). Disabled in read-only locations and for items on read-only volumes.
- Mac implementation: engine copy job with destination = source parent; APFS clone makes it instant.
- Notes: Windows `Ctrl+D` (= delete) is deliberately **not** mapped (Appendix A §7 #3): a Mac user pressing ⌘D would lose files.

#### 6.4.4 Drag and drop

**OPS-022 · Default drop effect** — `P0` · `full` · owner: ExplorerModel(DropPolicy)
- Behaviour: a drag without modifiers **moves** when source and destination are on the same volume and **copies** across volumes (Windows and Finder agree). Sources on read-only volumes always copy. Application bundles follow the same volume rule (no Windows-style "create shortcut" default; aliases to apps are made explicitly with ⌥⌘ or the drop menu). A drop on a Trash target means Move to Trash (OPS-033). For drags from other apps, the source's `draggingSourceOperationMask` limits the result (copy-only sources such as Mail give copy). The drop caption shows the effect (OPS-024).
- Mac implementation: `DropPolicy.operation(for:sources:target:modifiers:)` is a pure function used by every destination (item views, breadcrumb, navigation pane, tabs, command bar Trash item). "Same volume" compares `URLResourceValues.volumeIdentifierKey` values, never path prefixes (APFS firmlinks between the System and Data volumes); read-only comes from `volumeIsReadOnlyKey`.
- Notes: dependencies OPS-023, OPS-039. Windows' system-folder "create shortcut" defaults have no Mac counterpart.

**OPS-023 · Modifier keys while dragging** — `P0` · `full` · owner: ExplorerModel(DropPolicy)
- Behaviour: macOS modifiers (plan §5.8, Appendix A §3.5): ⌥ = copy, ⌘ = move, ⇧ = move (Windows Shift), ⌥⌘ = create alias (`file.createAlias`). Modifiers may be pressed or released during the drag; the badge and caption update live; the modifiers **at the moment of the drop** decide, and the caption shown just before the drop always matches the performed operation. Drags that leave MacExplorer follow the destination app's rules.
- Mac implementation: for drags started in MacExplorer, `draggingSession(_:sourceOperationMaskFor:)` returns every allowed operation and AppKit narrows the mask; destinations compute the result in `draggingUpdated(_:)` (caption) and again in `performDragOperation(_:)` from `draggingSourceOperationMask` plus `NSEvent.modifierFlags` for ⇧ (A11Y-G111); both calls go through the same `DropPolicy` function. The system cursor badge follows the returned `NSDragOperation` (plus = copy, curved arrow = link, none = move). No-modifier alternative: `keyboard.alwaysAskOnDrop` (OPS-025).
- Notes: the Windows modifier scheme (Ctrl copy, Alt link) is not offered as a setting (Appendix B §B.6): ⌥ means copy on the Mac, documented in the help ("Coming from Windows").

**OPS-024 · Drop description label and cursor badges** — `P1` · `partial` · owner: ExplorerDesign(DropDescriptionPanel)
- Behaviour: while a drag hovers a valid MacExplorer target, a small label next to the pointer says what the drop will do: "Move to “%@”" / „Nach „%@“ verschieben“, "Copy to “%@”" / „Nach „%@“ kopieren“, "Create Alias in “%@”" / „Alias in „%@“ erstellen“, "Open with %@" / „Öffnen mit %@“, "Move to Trash" / „In den Papierkorb legen“, "Copy to “%@”" for archives. Over an invalid target no label and no badge appear. The status bar shows the same text. Setting `files.drag.showDropDescription` (default on); size `accessibility.dragLabelSize` (follows pointer size or large).
- Mac implementation: a borderless, non-activating `NSPanel` at `.floating` level with vibrancy and a rounded shape, positioned 16 pt below and right of `NSEvent.mouseLocation`, updated from `draggingUpdated`, hidden on `draggingExited`, `draggingEnded` and `concludeDragOperation`; SF Symbols `arrow.right`, `plus`, `arrow.turn.up.right`, `app`, `trash`. Label text and the performed operation come from the same `DropPolicy` result (unit-tested equality).
- Notes: partial because macOS cannot attach text to the system drag cursor; over other apps only the system badge appears.

**OPS-025 · Drop menu (secondary-button drag)** — `P1` · `partial` · owner: ExplorerDesign(DropMenu)
- Behaviour: the drop menu appears at the drop point when (a) a drag started in MacExplorer with the secondary mouse button is released, (b) ⌃⌥ are held at the drop (trackpad alternative), or (c) `keyboard.alwaysAskOnDrop` is on (every drop). Items, Windows order: "Copy Here" / „Hierher kopieren“, "Move Here" / „Hierher bewegen“, "Create Alias Here" / „Alias hier erstellen“, "Extract Here" / „Hier extrahieren“ (`archive.extractHere`, only when archives are dragged), separator, "Cancel" / „Abbrechen“. The item a plain drop would perform (OPS-022) is **bold**. Nothing happens until a choice is made; Cancel, ⎋ or clicking outside does nothing. The menu is keyboard- and VoiceOver-accessible (standard `NSMenu`).
- Mac implementation: right-drags start from `rightMouseDragged(with:)` with `beginDraggingSession(with:event:source:)`; the drag context records `isSecondaryButtonDrag`. `performDragOperation` returns `true` at once and schedules `NSMenu.popUp(positioning:at:in:)` on the next main-queue turn; the chosen operation runs through the engine. The default item uses `attributedTitle` with the bold menu font.
- Notes: partial: secondary-button drags exist only for drags that start in MacExplorer (external drags carry no button information). The research's ⌃-drag trigger is superseded by ⌃⌥-at-drop (Appendix A §7 #32); "Create Shortcuts Here" becomes "Create Alias Here" (D-11, D-12).

**OPS-026 · Drop onto folders and items in the content area** — `P0` · `full` · owner: ExplorerBrowserUI(DropTargetController)
- Behaviour: a drop on empty space targets the open folder (the whole view shows a focus-ring-style highlight); a drop onto a **folder item** — or an alias/symlink that resolves to a folder, or a mounted volume item — targets that folder and highlights it; a drop onto a **file** item targets the open folder, except applications (OPS-031) and archives (OPS-032). In Details the whole row is the target. Packages other than apps are files. Dropping onto an item that is itself being dragged is refused. Folder items spring open on hover only with `files.drag.springLoadedFolders` (default **off**, Windows parity; trigger per `accessibility.springLoading`: follow system, off, Space bar only; Space springs at once for MacExplorer's own drags). A write-only destination (drop box) shows the NAV-G022 warning before the operation.
- Mac implementation: Details (`NSTableView`/`NSOutlineView`): `validateDrop` with `setDropRow(_:dropOperation: .on)` for folder rows and retargeting to `setDropRow(-1, dropOperation: .on)` for file rows and empty space; `draggingDestinationFeedbackStyle = .regular`. Icon layouts (`NSCollectionView`): `validateDrop(_:proposedIndexPath:dropOperation:)` with `.on` for folders. Aliases resolve with `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`; `draggingInfo.resetSpringLoading()` whenever the hovered row changes. Highlight style VIEW-145.
- Notes: dependencies OPS-022, OPS-039, NAV-G014.

**OPS-027 · Drop onto breadcrumb segments** → specified in Navigation and address bar: NAV-019 (targets, refused segments, the Trash segment and segment spring-loading gated by `files.drag.springLoadedFolders` are defined there; the operation comes from `DropPolicy` with the OPS-022/OPS-023 rules and runs as an engine job of this area).

**OPS-028 · Drop onto navigation pane nodes, with auto-expand** → specified in Navigation pane, Home, panes and Properties: PANE-026 (accepted and refused nodes), with PANE-027 (hover auto-expand, always on, collapse after the drop per Appendix B §B.6) and PANE-028 (pinning folders by dropping them between Quick access pins); tag rows add the tag instead of moving or copying (MAC-G021). Operations come from `DropPolicy` (OPS-022, OPS-023); the Trash node follows OPS-033.

**OPS-029 · Drop onto tabs** → specified in Tabs and windows: TAB-029 (hover-to-switch, always on, header drops into the tab's folder and the tab locations that refuse drops are defined there; header drops go through `DropPolicy` with the OPS-022/OPS-023 rules, a Trash tab follows OPS-033).

**OPS-030 · Drag onto another window / taskbar button** — `P2` · `n/a` · owner: App(AppDelegate)
- Behaviour: not applicable: Windows brings a window forward when a drag hovers its taskbar button; on macOS the system provides Mission Control during a drag, Exposé and Dock icons. Closest Mac alternative: drop onto the MacExplorer Dock icon — dropped folders open in new tabs of the front window, dropped files are revealed (their folder opens in a new tab with the files selected).
- Mac implementation: `application(_:open:)` in `AppDelegate`; nothing else to build. Documented in `docs/FEATURES.md`.
- Notes: —

**OPS-031 · Drop onto applications** — `P1` · `full` · owner: ExplorerBrowserUI(DropTargetController)
- Behaviour: dropping files onto an application bundle (content area, navigation pane, Home tiles) opens them with that app; the target highlights only when the app can open all dragged items; ⌥⌘ held forces "open anyway" (Finder behaviour). Caption "Open with %@" / „Öffnen mit %@“. Dropping onto shell scripts and Unix executables does **not** run them: they are treated as files (target = open folder).
- Mac implementation: validation with `LSCanURLAcceptURL(item, app, .all, .default, &accepts)` per URL (cached per drag); perform with `NSWorkspace.shared.open(urls, withApplicationAt:configuration:)`.
- Notes: the research's P2 "run script with dropped files" is not offered in 1.0 (no setting in Appendix B, security).

**OPS-032 · Drop onto archives** — `P2` · `partial` · owner: ExplorerBrowserUI(DropTargetController)
- Behaviour: dropping files onto a `.zip` item adds them to the archive (Windows "Compressed (zipped) Folder"), with progress and the conflict dialog when an entry name exists; caption "Copy to “%@”". Other archive formats refuse the drop. Inside an opened archive the drop rules of DEV-082 apply.
- Mac implementation: the drop becomes an archive-update job of the ARCHIVE write side (DEV-082), run with the items' parent as working directory so entry names stay relative.
- Notes: partial: update in place only for ZIP.

**OPS-033 · Drop onto Trash, volumes and special targets** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: a drop on the Trash node, the Home Trash tile or a Trash tab moves the items to the Trash (OPS-075); with ⌥ held it runs Delete Permanently… with its confirmation (OPS-076). A drop on a volume copies into its root (cross-volume rule). Dragging an ejectable volume to a Trash target ejects it (DRIVES area). When a drag from MacExplorer ends on the Dock's Trash, macOS moves the files; MacExplorer only refreshes. Printers are not drop targets (not applicable).
- Mac implementation: Trash targets return `.delete`/`.generic` and start a trash job; Dock Trash is detected in `draggingSession(_:endedAt:operation:)` with `.delete` (the view refreshes from FSEvents; who performs the move is verified in tests).
- Notes: dependency CMD-405.

**OPS-034 · Drag from MacExplorer to other apps** — `P0` · `full` · owner: ExplorerBrowserUI(DragSourceController)
- Behaviour: dragging items out gives other apps file URLs: Finder copies or moves, Mail attaches, browsers upload, Terminal inserts escaped paths. When another app moved the files, the view updates from the watcher; MacExplorer never deletes sources after an external drop.
- Mac implementation: one `NSDraggingItem` per item with `NSURL` as `NSPasteboardWriting`; source mask `[.copy, .move, .link, .generic, .delete]` for `.outsideApplication` and all operations for `.withinApplication`; archive entries are offered as `NSFilePromiseProvider` (DEV-081).
- Notes: no delete-on-paste logic is needed on macOS (the target performs the move).

**OPS-035 · Drag into MacExplorer from other apps** — `P1` · `full` · owner: ExplorerModel(DragPasteboard)
- Behaviour: file URLs are copied or moved by the volume rule; file promises are written out (OPS-007); a web URL dragged from a browser creates an internet shortcut named after the page title (`public.url-name`) or the host (OPS-103); dragged plain text creates a text file named like OPS-008 ("Pasted Text.txt" / „Eingefügter Text.txt“).
- Mac implementation: destinations register `.fileURL`, the file-promise types, `.URL` and `.string`; `DragPasteboard` classifies the drop in that order of preference.
- Notes: the text-file drop is a Mac extension (Windows accepts no text drops).

**OPS-036 · Multi-item drag image with count badge** — `P1` · `full` · owner: ExplorerBrowserUI(DragSourceController)
- Behaviour: the drag image is a stack of the items' icons or thumbnails with the system count badge for several items; on cancel or refusal it slides back. Over Details views inside MacExplorer the items are shown as a list.
- Mac implementation: `imageComponentsProvider` per `NSDraggingItem`, `session.draggingFormation = .pile`, `animatesToStartingPositionsOnCancelOrFail = true`; destinations set `draggingFormation = .list` over Details. Drag images scale with the pointer size (A11Y-G110).
- Notes: system look, same as Finder.

**OPS-037 · Autoscroll, drag threshold and cancel** — `P1` · `full` · owner: ExplorerBrowserUI(DragSourceController)
- Behaviour: hovering near the edge of a scrollable view scrolls it; a drag starts only after the pointer moved at least 4 pt; ⎋ cancels a drag that MacExplorer started (the image slides back and spring-loaded navigation reverts, NAV-G010).
- Mac implementation: table and outline views autoscroll natively; the collection view calls `autoscroll(with:)` on its clip view from `draggingUpdated` (verify built-in behaviour); custom views compare the distance before `beginDraggingSession`.
- Notes: Windows' threshold is 4 px (SM_CXDRAG).

**OPS-038 · Drags within the same folder** — `P1` · `full` · owner: ExplorerModel(DropPolicy)
- Behaviour: a plain drag onto the empty space of the items' own folder does nothing (no badge, no caption); ⌥ creates copies with copy naming (OPS-005); ⌥⌘ creates aliases in place (OPS-101). Dropping onto a subfolder moves as usual.
- Mac implementation: `DropPolicy` returns `[]` for move when target == source parent (by `fileResourceIdentifier`).
- Notes: free icon positioning is not a Windows 11 feature (VIEW area).

**OPS-039 · Invalid drop targets** — `P0` · `full` · owner: ExplorerModel(DropPolicy)
- Behaviour: refused with no badge and no highlight: a target equal to or inside any dragged folder; read-only volumes; virtual locations (the This Mac root, Network, search results, Gallery, tag views, and Home except its real folder items, so the Recent list refuses drops); unmounted network items. Tag views accept only the tag-adding drop of MAC-G021. Folders without write permission **accept** the drop; the engine then offers the administrator path (OPS-066). Write-only folders accept it with the NAV-G022 warning.
- Mac implementation: `validateDrop` returns `[]`; the ancestor test compares resolved paths plus `fileResourceIdentifier` (symlinks, firmlinks and hard links included); read-only from `volumeIsReadOnlyKey`.
- Notes: dependency OPS-064 (the same check again at job start).

**OPS-040 · Drag Tray (share while dragging)** → specified in Share and devices: DEV-140 (`files.drag.dropTray`, default off).

#### 6.4.5 Copy engine, File Operations window and job management

**OPS-041 · File Operations window: compact view** — `P0` · `full` · owner: ExplorerDialogsUI(FileOperationsWindowController)
- Behaviour: **one** app-wide window lists all running operations (Windows 8+ design). It appears only when an operation is still running after 1.0 s (fast operations never flash a window). Each row shows the header "Copying %lld items from “%@” to “%@”" / „%lld Objekte werden von „%@“ nach „%@“ kopiert“ (also "Moving …" / „… verschoben“, "Deleting %lld items" / „%lld Objekte werden gelöscht“, "Moving %lld items to the Trash" / „%lld Objekte werden in den Papierkorb gelegt“), with the source and destination names as links that open the folder in a new tab; "Discovering items…" / „Objekte werden ermittelt …“ and "Calculating…" / „Wird berechnet …“ until totals exist; the percentage "%@ complete" / „%@ abgeschlossen“ (formatter output, e.g. „45 %“); a progress bar in the accent colour; Pause/Resume and Cancel buttons. The window title is "File Operations" / „Dateivorgänge“ with the subtitle "45% complete" or "2 operations – 37% complete" / „2 Vorgänge – 37 % abgeschlossen“. Closing the window only hides it; operations continue; `window.fileOperations` (Window menu, toggle) shows it again. The window closes itself when every row has finished (rows with a summary stay, OPS-G034). While operations run, browser windows show an activity item in the status bar and a progress ring in the chrome (plan §5.4). Accessibility per A11Y-G012 (row = group labelled with the header; progress value description "45 percent, about 2 minutes remaining"; the window does not steal focus).
- Mac implementation: `NSPanel` (`.titled`, `.closable`, not floating, `hidesOnDeactivate = false`) hosting SwiftUI rows bound to `FileOperationCenter` (ExplorerModel, `@MainActor @Observable`, one entry per job). Jobs publish throttled `OperationProgress` snapshots (≤ 10 per second, plan §4.4). SF Symbols `pause.fill`, `play.fill`, `xmark.circle.fill`.
- Notes: accent colour instead of Windows green. No default shortcut (⌥⌘L is Go ▸ Downloads).

**OPS-042 · File Operations window: More details** — `P1` · `full` · owner: ExplorerDialogsUI(FileOperationsWindowController)
- Behaviour: the "More details" / „Mehr Details“ disclosure (collapse: "Fewer details" / „Weniger Details“) expands every row with a speed graph whose x-axis is **percent complete** (not time) and a horizontal line with "Speed: %@/s" / „Geschwindigkeit: %@/s“; "Name: %@" (current item); "Time remaining: %@" / „Verbleibende Zeit: %@“ with Windows-like rounded phrases ("About 5 seconds", "About 2 minutes", "About 1 hour and 5 minutes" / „Ungefähr 5 Sekunden“, „Ungefähr 2 Minuten“, „Ungefähr 1 Stunde und 5 Minuten“) or "Calculating…" during the first 2 s and during discovery; "Items remaining: %lld (%@)" / „Verbleibende Objekte: %lld (%@)“. The disclosure state is sticky across operations and launches (`ui.fileOperations.showMoreDetails`, default false).
- Mac implementation: throughput sampled every 250 ms from byte deltas (`COPYFILE_STATE_COPIED` in the copyfile callback) and smoothed with an exponential moving average; Swift Charts `AreaMark` + `LineMark` over (percent, bytes/s) with a `RuleMark` for the current speed, accent colour at 30 % fill; remaining time = remaining bytes ÷ smoothed rate through a localized `Duration` formatter with Windows rounding; sizes per `view.sizeUnits` (D-02).
- Notes: the research's decimal `ByteCountFormatter` is superseded by D-02.

**OPS-043 · Several concurrent operations** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: every new copy, move, trash or delete is a new row in the same window, with its own Pause and Cancel. A conflict or error sheet belongs to its row and pauses only that job; the others continue. The list scrolls; the window height is capped at 60 % of the screen.
- Mac implementation: each `FileOperationJob` runs in its own task; blocking I/O (`copyfile`, `removefile`) runs on a dedicated serial `DispatchQueue` per job wrapped in continuations (plan §4.4); per-destination-volume admission per OPS-047.
- Notes: Windows 8 design goal.

**OPS-044 · Pause, resume and cancel** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: Pause stops the transfer after the current block; the row shows "Paused – %@ complete" / „Angehalten – %@ abgeschlossen“ with an orange bar; Resume continues where it stopped. Cancel (row button) stops at once without confirmation: completed items **stay** at the destination (for moves they stay moved), the item in flight is discarded (its temp is unlinked, OPS-G005, so no partial file is ever visible). In the File Operations window ⎋ cancels the focused job (moves ask "Stop moving? Items already moved stay in “%@”." / „Bewegen stoppen? Bereits bewegte Objekte bleiben in „%@“.“ [Stop] [Continue]) and Space pauses/resumes it (Appendix A §3.3). A cancelled copy row keeps a [Resume] button while it is shown (OPS-G012). Undo is registered only for the completed part.
- Mac implementation: the `COPYFILE_STATE_STATUS_CB` callback (per write for data, at `COPYFILE_START`/`FINISH` per item) blocks on a condition variable while paused and returns `COPYFILE_QUIT` on cancel (`ECANCELED`); `removefile` callbacks return `REMOVEFILE_STOP`. APFS clones are instant and cannot be paused mid-file.
- Notes: Windows cancels without confirmation; the ⎋ confirmation for moves is the catalog's keyboard safeguard (A11Y-G012).

**OPS-045 · Dock tile progress** — `P1` · `full` · owner: ExplorerDialogsUI(DockProgressView)
- Behaviour: while operations run, the Dock icon shows a progress bar along its bottom edge with the overall progress: accent colour while running, orange when all running jobs are paused, red while a job waits for a decision or failed. The Dock badge shows the number of jobs waiting for input (conflicts, errors). When a job needs a decision while MacExplorer is inactive, the Dock icon bounces once.
- Mac implementation: `NSApp.dockTile.contentView` = app icon + bar view, `display()` at most twice per second; `badgeLabel`; `NSApp.requestUserAttention(.informationalRequest)`.
- Notes: Windows taskbar progress (ITaskbarList3) equivalent.

**OPS-046 · Discovery and pre-flight checks** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: before writing, a job enumerates its sources ("Discovering items…"), streams item and byte totals to the row, and checks: free space on the destination (not for same-volume APFS clone copies and same-volume moves); the destination's maximum file size (FAT32: 4 GiB − 1; OPS-069); names invalid on the destination file system (OPS-073) and provider rules (OPS-G027); destination inside a source (OPS-064); busy sources (OPS-G016, OPS-G017); moves out of iCloud Drive and of shared items (MAC-G041, MAC-G043); drop-box destinations (NAV-G022). Failures appear as a sheet on the row with the texts of OPS-069 and friends.
- Mac implementation: `fts`/`getattrlistbulk` walker (descriptor-relative, OPS-057) collecting `isDirectory`, `isPackage`, `isSymbolicLink`, `fileSize`, `totalFileAllocatedSize`, `isUbiquitousItem`; free space `volumeAvailableCapacityForImportantUsageKey` (includes purgeable) vs. the sum of allocated sizes; `volumeSupportsFileCloningKey`; `volumeMaximumFileSizeKey`.
- Notes: discovery and copying share one job, so cancel covers both.

**OPS-047 · Parallelism and queueing** — `P2` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: up to `files.parallelJobsPerVolume` (default 2, range 1–8) jobs run at the same time per destination volume; further jobs for that volume wait with the row text "Waiting…" / „Warten …“ and a [Start Now] button that admits them immediately. Within one job, items are processed one after another in a predictable order (sources in view order, depth-first).
- Mac implementation: admission queue per destination `volumeUUIDString` in the engine actor.
- Notes: ≠ Win (Windows runs everything at once, plan §4.4); the research's separate "queue operations on the same disk" option is covered by this setting (Appendix B §B.6).

**OPS-048 · Network interruption handling** — `P1` · `partial` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: when a source or destination on a network volume (smbfs, afpfs, nfs, webdav) fails with a network-class error (OPS-G029 `networkLost`), the job does not fail: it pauses with "Waiting for network…" / „Warten auf Netzwerk …“ and a spinner, and resumes automatically when the share is reachable again (the current file restarts from the beginning). After 60 s the row offers [Try Again] and [Cancel].
- Mac implementation: `NWPathMonitor` plus `NSWorkspace.didMountNotification`/`didUnmountNotification`; resume when the same `volumeURLForRemountingKey` is mounted again (re-mount through NetFS only if MacExplorer mounted it, DEVICES area); committed items are skipped via the journal (OPS-G009).
- Notes: partial: resuming requires the share to re-mount at the same path.

**OPS-049 · Sleep prevention and quit protection** — `P0` · `full` · owner: App(AppDelegate)
- Behaviour: while any job runs, the Mac does not idle-sleep and MacExplorer is not terminated automatically. Quitting with running jobs asks: "%lld file operations are still in progress. If you quit now, they will be stopped." / „%lld Dateivorgänge laufen noch. Wenn du MacExplorer jetzt beendest, werden sie gestoppt.“ with [Quit Anyway] (destructive) and [Cancel] (default). Quit Anyway cancels the jobs cleanly (OPS-044; journals end with status `cancelled`, so no recovery sheet appears). Closing browser windows never stops operations (`general.keepRunningWithoutWindows`).
- Mac implementation: `ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled, .automaticTerminationDisabled], reason:)` held by `FileOperationCenter`; `applicationShouldTerminate(_:)` returns `.terminateLater` and replies after the alert.
- Notes: `app.quit` lists OPS-049 (Appendix A).

**OPS-050 · Completion notifications and sounds** — `P2` · `full` · owner: ExplorerModel(FileOperationCenter)
- Behaviour: when a job that ran longer than 10 s finishes while MacExplorer is not active, a local notification says "Copied %lld items to “%@”" / „%lld Objekte nach „%@“ kopiert“ (moves, trash and delete accordingly) or "%lld items couldn't be copied" / „%lld Objekte konnten nicht kopiert werden“; its "Show" action opens the destination (or the summary, OPS-G034). Controlled by `general.notifications.operationsFinished` (default on); authorization is requested the first time a notification would be posted. Error sheets play the system alert sound. Trash sounds: OPS-082.
- Mac implementation: `UNUserNotificationCenter` through the `NotificationPresenting` contract; `NSSound.beep()` for errors.
- Notes: Mac extension (Windows only closes the dialog).

**OPS-051 · Progress visible to other apps** — `P2` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: Finder (and other apps that subscribe) show a progress bar with a cancel button on each top-level item that MacExplorer is copying or moving; cancelling there cancels the MacExplorer job.
- Mac implementation: per top-level destination item a `Progress(totalUnitCount: bytes)` with `kind = .file`, `fileOperationKind = .copying`/`.moving`, `setUserInfoObject(destinationURL, forKey: .fileURLKey)`, `isCancellable = true` with a `cancellationHandler` that cancels the job; `publish()` at start, `unpublish()` at the end. MacExplorer's own synthetic in-flight rows come from `FileOperationCenter` (OPS-G005).
- Notes: Mac extension.

**OPS-052 · Dialog theming** — `P1` · `full` · owner: ExplorerDialogsUI(FileOperationsWindowController)
- Behaviour: the File Operations window, conflict, error and delete sheets render correctly in light and dark appearance, with *Increase contrast* and *Reduce transparency*; paused rows orange, rows needing attention red, running rows accent.
- Mac implementation: semantic colours only (`Color.accentColor`, `.secondary`, `NSColor.windowBackgroundColor`); verified by `make snapshots` in light/dark and en/de.
- Notes: Windows added dark dialogs only in 2025 Insider builds.

**OPS-053 · Move and copy mechanics** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a move within one volume is an atomic rename (instant, permissions kept) that never overwrites; a move across volumes is copy → verify → delete source, per item, and a source folder is removed only after all its contents moved, so skipped items keep their folder; sources are deleted only after the durability barrier of their batch (OPS-G008). A copy clones on APFS (instant, no space) and otherwise copies data and metadata with progress. Directories are created first and get their times, flags and ACL **after** their contents.
- Mac implementation: same volume (`volumeIdentifier` equal): `renameatx_np(…, RENAME_EXCL)` where `volumeSupportsExclusiveRenaming`, otherwise the placeholder method (OPS-G006); `EEXIST` → conflict (OPS-059). Copy per file: `fclonefileat` or `fcopyfile`/`copyfile` with `COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_EXCL | COPYFILE_NOFOLLOW_SRC | COPYFILE_DATA_SPARSE` into a temp name (OPS-G005), status callbacks for progress (not called for clones). Descriptor-relative walk (`openat`, `mkdirat`, `unlinkat`, OPS-057). `FileManager.copyItem` is not used (no progress, pause or conflict hooks).
- Notes: dependencies OPS-G005 to OPS-G008.

**OPS-054 · Metadata preservation** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: copies keep the modification date **and the creation date** (Finder behaviour); `files.copiesGetNewCreationDate` (default off) gives copies the copy time as creation date (Windows). Flags (hidden, locked), POSIX mode, extended attributes (tags, Finder info, resource forks, `com.apple.quarantine`, OPS-120) and ACLs are copied; the locked flag (`uchg`) is applied last. Ownership becomes the current user. On non-Mac volumes (msdos, exfat, ntfs, some smbfs) the system stores extended attributes as `._name` files; with `files.avoidAppleDoubleFiles` on, MacExplorer copies without extended attributes and first asks, when tags or resource forks would be lost: "Are you sure you want to copy this file without its properties?" / „Möchtest du diese Datei wirklich ohne ihre Eigenschaften kopieren?“ with "The file “%@” has properties that can't be copied to the new location." [Copy Without Properties] [Skip] [Cancel] and "Do this for all current items".
- Mac implementation: `COPYFILE_ALL` (DATA + STAT + XATTR + ACL); after a non-clone copy the creation date is set explicitly (`setattrlist(ATTR_CMN_CRTIME)`) before `uchg` is restored, because `copyfile(COPYFILE_ALL)` sets creation = modification (probed on macOS 27); clones keep it natively. Without `COPYFILE_XATTR` when the AppleDouble setting is on.
- Notes: ≠ Win: ACLs are copied instead of inherited (documented); Windows gives copies a new creation date (available as the setting).

**OPS-055 · Encryption loss warning** — `P2` · `n/a` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: not applicable: Windows warns "Confirm Encryption Loss" when EFS-encrypted files go to a destination without EFS; macOS has no per-file encryption (FileVault and APFS encryption are per volume). No warning is shown in 1.0 (Appendix B has no setting for the research's optional volume-level warning). Closest Mac alternative: encrypted volumes and encrypted disk images (FileVault, `drive.newDiskImageFromFolder` with encryption).
- Mac implementation: none; documented in `docs/FEATURES.md`.
- Notes: —

**OPS-056 · Links, packages, hard links, sparse and special files** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: symbolic links are copied **as links** (Finder behaviour); aliases are ordinary files; packages are copied as one unit and presented as one item (OPS-119); hard links become independent files (as on Windows); sparse files stay sparse; FIFOs, sockets and device nodes are skipped with the row error "“%@” is a special file and can't be copied." / „„%@“ ist eine Spezialdatei und kann nicht kopiert werden.“ (listed in the summary, OPS-G034); firmlinked system paths are resolved normally.
- Mac implementation: `COPYFILE_NOFOLLOW_SRC`, `COPYFILE_DATA_SPARSE`; `lstat` type check before each item.
- Notes: Windows copies the target of directory symlinks (unverified); MacExplorer follows Finder and documents it. Preserving hard-link groups is not in 1.0.

**OPS-057 · Long path and long name handling** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: there is no total path limit: trees deeper than `PATH_MAX` (1024 bytes) copy, move and delete. A single name may have 255 UTF-8 bytes on Mac volumes; only a destination component longer than the destination's own `_PC_NAME_MAX` (for example FAT's 255 UTF-16 units, SMB servers) is an error (OPS-068). Generated names are truncated to fit (OPS-006).
- Mac implementation: descriptor-relative traversal (`openat`, `fstatat`, `mkdirat`, `renameatx_np`, `unlinkat`, `fcopyfile` on open descriptors) with the bounded descriptor stack of OPS-G020; `removefile` with `REMOVEFILE_ALLOW_LONG_PATHS`; `pathconf(_PC_NAME_MAX)` per destination volume.
- Notes: Windows Explorer is still limited to MAX_PATH (260).

**OPS-058 · Cloud placeholder (dataless) files** — `P1` · `partial` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: copying online-only files of iCloud Drive or a File Provider domain downloads them first; the row shows "Downloading from %@…" / „Wird von %@ geladen …“ for that phase. Moves within the same domain are renames. Moving out of iCloud Drive and deleting ubiquitous or shared items show the warnings of MAC-G041, MAC-G042 and MAC-G043 before anything is touched. Deleting in a cloud folder moves to the Trash, which the provider syncs.
- Mac implementation: `ubiquitousItemDownloadingStatusKey == .notDownloaded` → `FileManager.startDownloadingUbiquitousItem(at:)` and wait via `NSMetadataQuery` (ubiquitous scopes) or coordinated read; File Provider items are read with `NSFileCoordinator.coordinate(readingItemAt:options: .forUploading)` and moved with `.forMoving`; errors map through OPS-G026. Browsing never hydrates files (DEV-067); download-on-open and progress are DEV-066.
- Notes: partial: third-party File Provider behaviour varies. Dependencies OPS-G023 to OPS-G028.

#### 6.4.6 Crash safety: temp publishing, journal, recovery and resume

**OPS-G005 · Temp-then-rename publishing** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: the engine never writes data under a final name. Every regular file, symbolic link, alias file and package is created under a hidden temp name (OPS-G011) in the destination directory, filled, flushed (OPS-G008) and then published atomically under its final name. A crash, forced shutdown or power loss therefore never leaves a truncated file that looks complete; Cancel just unlinks the temp. Ordinary (non-package) folders are created directly under their final name, so the destination fills visibly as on Windows. Destination views show a dimmed synthetic row with the final name and a circular progress ring for every top-level item in flight; the temp itself never appears in any listing.
- Mac implementation: per item (1) `openat(dirfd, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW)` / `mkdirat` for packages / `symlinkat`, journaling `(st_dev, st_ino)`; (2) data + metadata (`fcopyfile` with `COPYFILE_ALL`, creation-date fix-up, `uchg` last); (3) flush; (4) publish with `renameatx_np(dirfd, temp, dirfd, final, RENAME_EXCL)` where `volumeSupportsExclusiveRenaming`, else the placeholder method (OPS-G006); (5) journal `committed`. APFS clones use `fclonefileat(srcfd, dirfd, final, CLONE_NOFOLLOW | CLONE_ACL)` directly (one transaction; `EEXIST` on collision; verify atomic visibility with a crash test); packages are cloned file by file into a temp-named package directory (directory `clonefile` is discouraged). Cloud destinations (OPS-G023): the temp lives in `FileManager.url(for: .itemReplacementDirectory, …, appropriateFor: destination)` (same volume, outside the synced tree) and the final move runs inside `NSFileCoordinator.coordinate(writingItemAt:options: .forReplacing)`; if that directory is on another volume, the in-directory temp is used. Synthetic rows come from `FileOperationCenter` and are merged by `FolderContents`.
- Notes: refines OPS-044 (cancel) and OPS-053.

**OPS-G006 · Rename capabilities per volume (FAT32 swap trap)** — `P0` · `full` · owner: ExplorerOperations(VolumeCapabilities)
- Behaviour: `RENAME_SWAP` and `RENAME_EXCL` are used only on volumes that advertise them. Probed matrix: APFS swap + exclusive; HFS+ exclusive only; exFAT neither (`ENOTSUP` even for a new name); FAT32 neither advertised, and `RENAME_SWAP` **returns success while really overwriting the destination** (data loss); SMB and other network file systems are read at runtime. On volumes without exclusive rename, publishing uses the **placeholder method**: `openat(dirfd, final, O_CREAT | O_EXCL, 0600)` claims the name (0-byte placeholder, journaled with `(dev, ino)`), then `renameat(temp → final)` replaces only that own placeholder; a crash in between leaves a journaled 0-byte placeholder that recovery removes after checking size 0 and inode.
- Mac implementation: `URLResourceValues.volumeSupportsSwapRenaming` / `.volumeSupportsExclusiveRenaming` (= `VOL_CAP_INT_RENAME_SWAP` / `…_EXCL`), cached per `volumeUUIDString`.
- Notes: a regression test fails if `RENAME_SWAP` is ever attempted on msdos. Corrects the research's unconditional swap in OPS-109 (OPS-G039 #20).

**OPS-G007 · Replace without data loss on every file system** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: "Replace the file in the destination" never destroys the original before the new file is complete, and the replaced original goes to the **Trash** so Undo can bring it back (OPS-109). At every instant either the original or the complete new file is reachable. Folder-onto-file and file-onto-folder replaces (OPS-063) use the same backup method.
- Mac implementation: APFS: write temp → `renameatx_np(temp, final, RENAME_SWAP)` → journal `swap` → `trashItem` the old file (now under the hidden temp name), or unlink it on volumes without a Trash. Other volumes (backup method): write temp A → `rename(final → B)` where B is a fresh hidden `.bak` name (OPS-G011) checked with `fstatat` → journal `backup{B}` → publish A to final → trash or unlink B. Recovery (OPS-G010): final missing and B present → rename B back; final present with the journaled new inode and B present → trash B.
- Notes: Windows overwrites in place (a crash leaves a damaged file).

**OPS-G008 · Durability barriers** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: sources of a cross-volume move are deleted only after their copies are durable on the destination device; a copy to a removable, external or network volume reports **done** only after a final flush, so the user may unplug the drive when the row finishes (the row shows "Finishing…" / „Wird abgeschlossen …“ during the flush). A move of 10 000 small files to a USB stick needs about 40 flushes, not 10 000.
- Mac implementation: cross-volume moves in batches closing at 256 files, 256 MB or 2 s: `fsync` per finished file; at batch end one `fcntl(F_FULLFSYNC)` on a destination descriptor plus the changed destination directories; journal `batchDurable` (journal file `F_FULLFSYNC`); delete the batch's sources; journal `sourceDeleted` (`F_BARRIERFSYNC`). Copies: one `F_FULLFSYNC` at the end when `volumeIsRemovable`, `volumeIsEjectable` or `!volumeIsInternal`. Internal APFS: `F_BARRIERFSYNC` between data and rename. Flush cost is measured by the performance tests (plan §4.9).
- Notes: the research's P2 "maximum safety (flush every file)" option is not in Appendix B and is not offered.

**OPS-G009 · Operation journal** — `P0` · `full` · owner: ExplorerOperations(OperationJournal)
- Behaviour: every mutating job (copy, move, trash, delete, rename batch, replace, create, link) writes an append-only journal while it runs, so an interruption can be finished or rolled back (OPS-G010), resumed (OPS-G012) and summarized (OPS-G034). The journal is deleted when the job ends cleanly; journals of failed or interrupted jobs stay until recovery resolves them, at most 30 days, after which recovery offers to delete them.
- Mac implementation: `~/Library/Application Support/MacExplorer/Operations/<operation-uuid>.journal`, JSON Lines. Header `{op, kind, createdAt, appVersion, host, destination: {volumeUUID, bookmarkData, path}, sources: [{volumeUUID, bookmarkData, path}]}`; records `begin{item, relPath, tempName, tempDevIno}`, `placeholder{name, devIno}`, `committed{finalName, size, mtimeNs, devIno, sourceSize, sourceMtimeNs, sourceDevIno}`, `backup{name}`, `batchDurable{n}`, `sourceDeleted{relPath}`, `skipped{relPath, reason}`, `end{status}`. `F_BARRIERFSYNC` after appends, `F_FULLFSYNC` after commit records; buffered writes flushed at the OPS-G008 barriers (≈ 200 bytes per record). Volumes are identified by `volumeUUIDString`; on FAT/exFAT (synthesized inodes) identity falls back to relative path + size + mtime. Two-phase renames (OPS-091, OPS-094) are journaled too. The base directory is injectable for tests.
- Notes: Windows keeps no journal (a crashed cross-volume move leaves silent duplicates).

**OPS-G010 · Recovery at relaunch** — `P0` · `full` · owner: ExplorerOperations(OperationRecovery)
- Behaviour: at launch, after window restoration, a background task processes journals without `end`. It silently removes only what cannot hold user data and is listed in the journal: temps whose inode matches, 0-byte placeholders, and resolves backups per OPS-G007. A final name that exists with the temp's inode counts as committed. Everything else is presented in **one** window-modal sheet on the frontmost window (a notification if the app was launched in the background): title "Interrupted Operations" / „Unterbrochene Vorgänge“; message "MacExplorer quit while %lld file operations were running." / „MacExplorer wurde beendet, während %lld Dateivorgänge liefen.“; one line per job, e.g. "Moving 120 items from “Downloads” to “Backup”: 80 moved, 40 still in “Downloads”." Buttons for a move: [Finish Move] / „Bewegen abschließen“ (default; deletes sources of committed items after re-checking size and mtime, keeps both where they differ) · [Undo Move] / „Bewegen widerrufen“ (deletes committed copies that still match the journal) · [Decide Later] / „Später entscheiden“. For a copy: [Resume Copy] / „Kopieren fortsetzen“ (OPS-G012) · [Keep Partial Copy] / „Unvollständige Kopie behalten“ · [Delete Partial Copy] / „Unvollständige Kopie löschen“. Trash, permanent-delete and rename batches are reported with [Show] and [OK] ("Moving 50 items to the Trash stopped after 20 items."); interrupted rename batches are finished automatically. Journals of unmounted volumes stay pending ("Waiting for “%@”") and are processed on `didMountNotification`. The undo history is not rebuilt.
- Mac implementation: `OperationRecovery` actor reading `OperationJournal` files; the sheet is `RecoverySheet` in ExplorerDialogsUI via `DialogPresenting`. Temp cleanup never deletes by name pattern alone (another Mac may be writing into the same SMB folder).
- Notes: Windows has no recovery.

**OPS-G011 · Temp and backup naming and hygiene** — `P1` · `full` · owner: ExplorerOperations(OperationJournal)
- Behaviour: temps are named `.mx-<8 base32 chars of the operation id>-<6 base32 chars counter>.tmp` (23 bytes; backups end in `.bak`): independent of the original name (never overflows `NAME_MAX`), valid on FAT, exFAT, NTFS and SMB, unique per operation. They are hidden (leading dot plus `UF_HIDDEN`). MacExplorer views never list temps of active or journaled operations, even with hidden items shown; unknown matching names (for example from another Mac) are shown dimmed with the tooltip "Temporary file of a MacExplorer operation" / „Temporäre Datei eines MacExplorer-Vorgangs“. Temps older than 60 s get the Time Machine exclusion xattr `com.apple.metadata:com_apple_backup_excludeItem`.
- Mac implementation: name generation in the engine; the set of active/journaled temp names is published by `FileOperationCenter` and filtered in `FolderContents` (ExplorerModel), because ExplorerFileSystem does not know operations.
- Notes: —

**OPS-G012 · Resume interrupted copies** — `P2` · `partial` · owner: ExplorerOperations(OperationRecovery)
- Behaviour: an interrupted or cancelled copy can be resumed: sources are walked again, items whose committed destination still matches the journal (size, mtime, inode) are skipped, leftover temps are deleted and incomplete files restart from byte 0; conflicts are checked again only for items not yet committed. Entry points: [Resume Copy] in the recovery sheet (OPS-G010), [Keep Resumable Copy] / „Fortsetzungsfähige Kopie behalten“ in the device-disconnected sheet (OPS-G032, resumes automatically on reconnect), the [Resume] button of a cancelled copy row (OPS-044), and a "Resume Copy" command on a folder that carries MacExplorer's partial-copy badge "Partial copy" / „Unvollständige Kopie“. Folders left by Finder's own resumable copy show "Partial copy (Finder)" and offer "Resume in Finder", which selects the folder in Finder (the user then chooses Finder's File ▸ Resume Copy).
- Mac implementation: the journal link is the xattr `de.macexplorer.MacExplorer.partial-copy` = operation id on the top-level destination folder; Finder's case via its resumable-copy xattr (exact name to verify) and `NSWorkspace.activateFileViewerSelecting`. Continuing from a flushed offset is not in 1.0.
- Notes: partial: Finder's resumable copies can only be handed back to Finder. The "Resume Copy" and "Resume in Finder" commands are missing from Appendix A (Open issues).

**OPS-G013 · Finder busy and in-progress markers** — `P2` · `full` · owner: ExplorerFileSystem(ItemAttributes)
- Behaviour: items that another app is still creating are recognised as **busy**, drawn dimmed with a progress badge and fed into the busy-item pre-flight (OPS-G016): FinderInfo file type `'bzy '`…`'bzy?'`, creation date = `kMagicBusyCreationDate` (0x4F3AFDB0 s after 1904-01-01), extended Finder flag `kExtendedFlagObjectIsBusy` (0x0080, bytes 24–25 of FinderInfo), or type `'brok'` with creator `'MACS'` (Finder copies in progress; verify). While MacExplorer fills an ordinary destination folder under its final name, it sets `kExtendedFlagObjectIsBusy` on that top-level folder and clears it at the end or during recovery; it never sets it on sources.
- Mac implementation: `ItemAttributes` parses `com.apple.FinderInfo` (32 bytes) and the creation date; the write side is part of the engine's folder creation.
- Notes: Finder's reaction to the flag on MacExplorer's folders is to be verified.

#### 6.4.7 Changing and busy sources

**OPS-G014 · Detect a source that changed while being copied** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: after copying a file's data, the engine checks that the source did not change meanwhile: a different size, mtime or ctime on the open descriptor, a byte count different from the size at the start (truncation, growth, short reads, revoked descriptors), or a different inode at the path (atomic save replaced it). A changed source triggers OPS-G015; for cross-volume moves a changed source is **never deleted** (its journal entry keeps `sourceDeleted` unset). Same-volume moves are renames and need no check; APFS clones are consistent by construction (taken at one instant from the descriptor). A change within one timestamp tick at the same size is undetectable (APFS 1 ns, SMB 100 ns, HFS+ 1 s, FAT 2 s; documented).
- Mac implementation: open the source once (`openat(…, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)`), copy from that descriptor (`fcopyfile`/`fclonefileat`), `fstat` before (`st_size`, `st_mtimespec`, `st_ctimespec`, `st_ino`, `st_dev`, `st_flags`) and after, `fstatat` on the path after, compare with the `COPYFILE_STATE_COPIED` total.
- Notes: Windows copies whatever it reads (no check).

**OPS-G015 · "File Changed While Copying" dialog and policy** — `P1` · `full` · owner: ExplorerDialogsUI(ErrorDialogs)
- Behaviour: the first detection retries automatically after 0.5 s into the same temp (nothing is shown). The second detection pauses the job and shows the OPS-065 sheet: title "File Changed While Copying" / „Datei während des Kopierens geändert“; message "“%@” changed while it was being copied. The copy might be incomplete." / „„%@“ wurde während des Kopierens geändert. Die Kopie ist möglicherweise unvollständig.“; when OPS-G016 signals match: "It looks like “%1$@” is still being downloaded or written by %2$@." / „„%1$@“ wird anscheinend noch von %2$@ geladen oder geschrieben.“; buttons [Try Again] (default) [Skip] [Keep Copy] / [Erneut versuchen] [Überspringen] [Kopie behalten]; "Do this for all current items" / „Für alle aktuellen Objekte wiederholen“. Keep Copy publishes the copy as it is, flags it "may be incomplete" in the summary (OPS-G034) and, for a move, keeps the source. Try Again restarts the file (at most 3 automatic re-reads per attempt). ⎋ / ⌘. = Cancel.
- Mac implementation: `ErrorResolver` request with class `sourceChanged`; the app name comes from `proc_listpidspath` (OPS-067).
- Notes: Mac extension in the Windows Interrupted Action layout.

**OPS-G016 · Busy items: downloads and files being written** — `P1` · `full` · owner: ExplorerOperations(BusyItemDetector)
- Behaviour: pre-flight marks a source as busy when any signal holds: a Safari `.download` package; `.crdownload` (Chromium browsers); `.part` plus a 0-byte file with the final name (Firefox); `.partial`, `.opdownload`, `.!qB`, `.!ut`; an Office owner file `~$<name>` or LibreOffice lock `.~lock.<name>#` next to it; an `NSProgress` published for the item; `ubiquitousItemIsDownloadingKey == true`; Finder busy markers (OPS-G013); open for writing by another process (checked only on demand: after OPS-G014 detected a change, or for files modified within the last 5 s). Then a sheet: "%lld items are still being downloaded or written." / „%lld Objekte werden noch geladen oder geschrieben.“ listing at most 5 names and "and %lld more" / „und %lld weitere“, buttons [Wait and Copy] (waits until progress is unpublished and size and mtime are stable for 2 s; spinner in the row) / „Warten und kopieren“, [Copy Anyway] / „Trotzdem kopieren“, [Skip These] / „Diese überspringen“. A finished Safari download renamed meanwhile leads to OPS-070.
- Mac implementation: `Progress.addSubscriber(forFileURL:withPublishingHandler:)` on the sources' parent folders during pre-flight; libproc `proc_listpidspath` then `proc_pidinfo(pid, PROC_PIDLISTFDS)` + `PROC_PIDFDVNODEPATHINFO` checking `FWRITE` (other users' processes return `EPERM` and are ignored).
- Notes: Mac extension; the busy badge is reusable by the VIEW area.

**OPS-G017 · Consistency warnings for open databases and libraries** — `P2` · `partial` · owner: ExplorerOperations(BusyItemDetector)
- Behaviour: warns before copying (i) an SQLite file (`.sqlite`, `.sqlite3`, `.db`, `.store`) without its non-empty `-wal`/`-shm` siblings: "“%1$@” has recent changes in “%2$@” that are not included." / „„%1$@“ enthält neuere Änderungen in „%2$@“, die nicht einbezogen sind.“ [Include Them] [Copy Only Selected] [Cancel]; (ii) a package open in an app (Photos and Music libraries, Mail data, Parallels `.pvm`, UTM `.utm`, VMware `.vmwarevm`): "“%1$@” is open in %2$@. A copy made while it's open might not work. Quit %2$@ first for a reliable copy." / „„%1$@“ ist in %2$@ geöffnet. Eine Kopie, die während des Öffnens erstellt wird, funktioniert möglicherweise nicht. Beende %2$@ zuerst, um eine zuverlässige Kopie zu erhalten.“ [Copy Anyway] [Skip] [Cancel]. Moves of items in use show "Some of the items you are moving are in use by another app. Moving them can cause problems with that app. Do you want to move them anyway?" / „Einige Objekte, die du bewegst, werden von einem anderen Programm verwendet. Das Bewegen kann Probleme mit diesem Programm verursachen. Möchtest du sie trotzdem bewegen?“ [Move Anyway] [Cancel].
- Mac implementation: `proc_listpidspath` on the package directory; sibling checks in pre-flight.
- Notes: partial: detection and warnings only; consistent snapshot copies would need an entitlement third-party apps cannot get.

#### 6.4.8 File-descriptor budget

**OPS-G018 · Raise the soft descriptor limit at launch** — `P0` · `full` · owner: App(main.swift)
- Behaviour: a LaunchServices-launched app starts with a soft limit of 256 open files; MacExplorer raises it before any framework work and still works correctly if raising fails (pools are sized from the actual limit). Every descriptor MacExplorer opens is close-on-exec, so child processes (`bsdtar`, `ditto`, `diskutil`, `git`) never inherit watcher descriptors. `select()`/`FD_SET` are never used (`FD_SETSIZE` = 1024).
- Mac implementation: in `main.swift` before `NSApplicationMain`: `getrlimit(RLIMIT_NOFILE)`, `rlim_cur = min(OPEN_MAX /* 10240 */, rlim_max, sysctl kern.maxfilesperproc)`, `setrlimit` (never `RLIM_INFINITY`, per `setrlimit(2)`); log initial and final values (`Logger` category `app`). Test builds accept the launch argument `-MXTestForceNOFILE 256`, which sets the soft limit to 256 instead of raising it. `make lint` forbids `select(`, `FD_SET` and `open(` without `O_CLOEXEC` in production code.
- Notes: runs from Terminal or Xcode inherit 1 048 576 and hide these bugs; see OPS-G022.

**OPS-G019 · Central descriptor budget** — `P0` · `full` · owner: ExplorerCore(DescriptorBudget)
- Behaviour: all subsystems draw descriptors from one budget, so no combination of tabs, watchers, previews, archives and copies can exhaust the process limit. With limit L (after OPS-G018), each pool is its share of L rounded down to a power of two: watchers 10 % (1024 at L = 10240, 16 at L = 256), copy engine 40 % (4096 / 64), previews and thumbnails 5 % (512 / 8), archives 5 % (512 / 8); a reserve of 64 + 10 % of L stays untouched for AppKit, logging, dyld and the stores, and the remainder is the misc pool (sockets, logs). When a pool is exhausted: the least recently activated tab loses its identity watcher (TABS-G11 fallback), the copy engine shrinks parallelism and collapses its descriptor stack, previews close the oldest document, archives close the least recently used handle; a request blocks at most 2 s, then fails with `EMFILE` semantics (OPS-G021).
- Mac implementation: an actor with pure accounting (the limit is injected by the app target); `acquire(pool)` returns a non-copyable `DescriptorToken` (`~Copyable`) that releases in `deinit`. The baseline at launch is measured with `proc_pidinfo(PROC_PIDLISTFDS)`. Debug builds assert when the process descriptor count exceeds the sum of the pools; the TABS-G11 diagnostics panel shows per-pool usage.
- Notes: FSEvents streams with `kFSEventStreamCreateFlagWatchRoot` cost (path components + 3) descriptors: VIEW-204's per-location WatchRoot streams must not be built; WatchRoot is used only on TABS-G11's per-volume streams; folder renames are detected by identity watchers and bookmark re-resolution (NAV-152).

**OPS-G020 · Bounded descriptors in the copy engine** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a job needs at most about 35 descriptors regardless of tree depth (2 per file in flight — source and temp — plus a directory stack capped at 32 levels plus 1 for the journal). Deeper trees re-open directories by relative path. A job that cannot get descriptors from the copy pool waits with "Waiting…" / „Warten …“ instead of failing.
- Mac implementation: beyond 32 levels the oldest ancestor descriptors are closed and directories re-opened with `openat(fdK, "a/b/c", O_DIRECTORY | O_NOFOLLOW)` from the deepest retained ancestor (relative paths chunked below `PATH_MAX`); each re-opened descriptor is checked against the recorded `(st_dev, st_ino)`; a mismatch (tree changed under the job) is reported as OPS-070. `getattrlistbulk` enumeration uses the same stack.
- Notes: —

**OPS-G021 · EMFILE and ENFILE handling** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: on `EMFILE` the engine first releases its cached descriptors, waits up to 2 s for a budget release, then retries up to 3 times (50, 200, 800 ms) while halving its parallelism; only then it shows the OPS-065 sheet "MacExplorer has too many files open." / „MacExplorer hat zu viele Dateien geöffnet.“ with "Close some tabs or windows, then try again." / „Schließe einige Tabs oder Fenster und versuche es dann erneut.“ [Try Again] [Skip] [Cancel]; More Details "Error 24 (EMFILE): Too many open files". Watchers degrade silently to FSEvents; previews show the preview pane's "can't preview" state with a Retry link. `ENFILE` (system table full): "Your Mac has too many files open. Quit apps you aren't using, then try again." / „Auf deinem Mac sind zu viele Dateien geöffnet. Beende Apps, die du nicht verwendest, und versuche es dann erneut.“
- Mac implementation: every `EMFILE` logs pool usage and the `proc_pidinfo` count (error level).
- Notes: Windows shows ERROR_TOO_MANY_OPEN_FILES inside the generic dialog.

**OPS-G022 · Descriptor stress test** — `P0` · `full` · owner: App(AppTests)
- Behaviour: acceptance scenario at the real default limit: MacExplorer launched with `-MXTestForceNOFILE 256` opens 50 tabs on 50 distinct folders at depths 3–12 (home volume, a mounted APFS image, a mounted FAT32 image), shows the preview pane on a PDF, browses 5 zip archives, copies 10 000 small files to the APFS image and one 400-level-deep tree to the FAT32 image while moving 2 000 files from the APFS image to the home volume (decision D-80), and meanwhile 5 folders shown by background tabs are renamed from outside the app. A second run uses the normal raised limit.
- Mac implementation: hosted E2E test `AppTests/DescriptorStressE2ETests`; assertions: no `EMFILE`/`ENFILE` shown or logged at error level; all 12 000 items copied or moved with matching checksums; process descriptor count sampled every 100 ms stays ≤ limit − 10 %; background tabs show the external renames within 2 s of activation; ejecting the images afterwards succeeds (no leak). Unit level: 1 000 `acquire` calls on a pool of 16 never exceed 16 and complete in order.
- Notes: CHECK item "Runs correctly at the default 256-descriptor limit".

#### 6.4.9 Name conflicts and folder merge

**OPS-059 · "Replace or Skip Files" dialog** — `P0` · `full` · owner: ExplorerDialogsUI(ConflictDialogs)
- Behaviour: when files being copied or moved collide with existing names, **one batched sheet** per job appears (never Finder's per-file "An item named … already exists" alert): title "Replace or Skip Files" / „Dateien ersetzen oder überspringen“; header "Copying %lld items from “%@” to “%@”" with folder links; instruction for one file "The destination already has a file named “%@”" / „Das Ziel enthält bereits eine Datei namens „%@““, for several "The destination has %lld files with the same names" / „Das Ziel enthält %lld Dateien mit denselben Namen“; three large choice buttons (singular/plural): "Replace the file in the destination" / „Die Datei im Ziel ersetzen“ (⌘R), "Skip this file" / „Diese Datei überspringen“ (⌘S), "Compare info for both files" / „Info für beide Dateien vergleichen“ for one file or "Let me decide for each file" / „Für jede Datei einzeln entscheiden“ for several (⌘L → OPS-060). There is **no default button** (↩ does nothing, avoids data loss); ⎋ stops the job (items already done stay). There is no Keep Both at this level (only in OPS-060). Other jobs keep running; the job itself continues its non-conflicting items while waiting and batches conflicts found later in folder merges.
- Mac implementation: SwiftUI sheet on the File Operations window (shown if hidden; Dock bounce if MacExplorer is inactive, OPS-045), presented through `ConflictResolver` → `DialogPresenting`; buttons with SF Symbols `arrow.triangle.2.circlepath`, `arrow.uturn.forward`, `list.bullet.rectangle`; the sheet's key equivalents win over the menu chords ⌘R/⌘S/⌘L while attached (Appendix A §3.3, §7 #66). Accessibility per A11Y-G013 (choices are buttons; help text names the file, size, date and source).
- Notes: Windows 8+ design ("Designing the Windows 8 file name collision experience").

**OPS-060 · "File Conflicts" detailed dialog** — `P0` · `full` · owner: ExplorerDialogsUI(ConflictDialogs)
- Behaviour: title "%lld File Conflicts" / „%lld Dateikonflikte“ (one: „1 Dateikonflikt“); question "Which files do you want to keep?" / „Welche Dateien möchtest du behalten?“; hint "If you select both versions, the copied file will have a number added to its name." / „Wenn du beide Versionen auswählst, wird dem Namen der kopierten Datei eine Nummer hinzugefügt.“; two columns with tri-state header check boxes "Files from %@" / „Dateien aus %@“ and "Files already in %@" / „Bereits in %@ vorhandene Dateien“. One block per conflict: the name, and per side a check box, a thumbnail, date and time, and size; the **newer** date and the **larger** size are bold (VoiceOver labels say "newer"/"larger" / „neuer“/„größer“, A11Y-G014). No row is preselected. Only the source box = replace; only the destination box = keep the existing file; both = keep both (OPS-061); neither = skip. Footer check box "Skip %lld files with the same date and size" / „%lld Dateien mit gleichem Datum und gleicher Größe überspringen“ (equal size and modification date within 1 s; 2 s on FAT). [Continue] (default, ↩) and [Cancel] (⎋). The click target covers check box, thumbnail and text; double-clicking a thumbnail opens the file; secondary click shows the item context menu; hovering shows the full path; the folder names are links (new tab). Space toggles the focused check box. A live summary under the list ("3 of 12 files will be replaced, 2 skipped") updates on each toggle. The list stays responsive with 10 000 conflicts.
- Mac implementation: resizable sheet (minimum 560 × 420 pt) with a lazy SwiftUI `List` (or `NSTableView`) of `Sendable` `ConflictRow` values (source/destination URL, size, modification date); thumbnails from `QLThumbnailGenerator.generateBestRepresentation` at 48 pt, requested only for visible rows and cached; header toggles use mixed state.
- Notes: A11Y-G014's "Continue disabled until every row has a check" conflicts with the Windows "neither = skip" rule followed here (Open issues).

**OPS-061 · Keep both naming** — `P0` · `full` · owner: ExplorerCore(NameGenerator)
- Behaviour: when both versions are kept, the **incoming** item gets ` (n)` before its extension with the lowest free n ≥ 2 (`photo.jpg` → `photo (2).jpg`, then `photo (3).jpg`); Finder style (`files.copyNaming = finder`): `photo 2.jpg`. The existing item is untouched; a moved item is moved under the new name.
- Mac implementation: `NameGenerator.numbered`, creation with `COPYFILE_EXCL`/`RENAME_EXCL` (or the placeholder method) and retry on `EEXIST`.
- Notes: Windows naming by default.

**OPS-062 · Folder merge and "Confirm Folder Replace"** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a folder copied or moved onto an existing folder of the same name is **merged**, never replaced: contents are combined and only colliding files raise OPS-059. With `view.hideFolderMergeConflicts` on (default, Windows default) the merge is silent. When off, each colliding folder shows "Confirm Folder Replace" / „Ersetzen des Ordners bestätigen“: "This destination already contains a folder named “%@”." / „Das Ziel enthält bereits einen Ordner namens „%@“.“, "If any files have the same names, you will be asked whether you want to replace those files." / „Falls Dateien denselben Namen haben, wirst du gefragt, ob du sie ersetzen möchtest.“, "Do you still want to move or copy the folder?" / „Möchtest du den Ordner trotzdem verschieben oder kopieren?“, both folders' icons with created and modified dates, [Yes] [Skip] [Cancel] / [Ja] [Überspringen] [Abbrechen] and "Do this for all current items" / „Für alle aktuellen Objekte wiederholen“. The setting does not affect file conflicts. **Packages are never merged** (a package conflict is a file conflict, OPS-119); type mismatches go to OPS-063. Finder's "Replace deletes the folder" semantics are never used; the help says "MacExplorer merges folders like Windows".
- Mac implementation: when the destination directory exists (and is not a package), the engine descends and continues; the confirmation is a `ConflictResolver` request of kind `folderMerge`.
- Notes: dependency VIEW-109.

**OPS-063 · File/folder type collision** — `P1` · `full` · owner: ExplorerOperations(ConflictResolver)
- Behaviour: a file and a folder cannot share a name. During copy or move a type mismatch offers only [Skip] [Keep Both] [Cancel] (never a merge); Replace across types is possible only in the detailed dialog when explicitly chosen, and the replaced item goes to the Trash (OPS-G007 backup method). Creating or renaming into such a collision shows "There is already a file with the same name as the folder name you specified. Specify a different name." / „Es ist bereits eine Datei mit dem Namen vorhanden, den du für den Ordner angegeben hast. Gib einen anderen Namen ein.“ (and the reverse "There is already a folder with the same name as the file name you specified." / „Es ist bereits ein Ordner mit dem Namen vorhanden, den du für die Datei angegeben hast.“).
- Mac implementation: `lstat` kinds differ → dedicated sheet kind.
- Notes: exact Windows variants to verify (OPS-G041).

**OPS-064 · Same source and destination; destination inside source** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: copying or moving a folder into itself or a descendant shows the Interrupted Action sheet "The destination folder is a subfolder of the source folder." / „Der Zielordner ist ein Unterordner des Quellordners.“ with [Skip] [Cancel]; moving an item into the folder it is already in does nothing (dropped silently); copying a file onto itself through another path (symlink, firmlink, hard link) shows "The source and destination file names are the same." / „Die Namen der Quell- und Zieldatei sind identisch.“ [Skip] [Cancel]; names that collide only by case or Unicode normalization between sources (case-sensitive source → case-insensitive destination) go to OPS-059.
- Mac implementation: before start, each source is compared with the destination by resolved path and `fileResourceIdentifier`; case/normalization collisions are also caught by `EEXIST` with `COPYFILE_EXCL`.
- Notes: —

#### 6.4.10 Errors during operations

**OPS-065 · Error dialog framework** — `P0` · `full` · owner: ExplorerDialogsUI(ErrorDialogs)
- Behaviour: an error pauses only the affected job and shows a sheet attached to its row (Windows "Interrupted Action" layout): a title (e.g. "File Access Denied"), the item with icon or thumbnail, name, type, size and date modified, a plain-language message naming the item, and [Try Again] (default, ⌘T) [Skip] (⌘S) [Cancel] (⎋); "Do this for all current items" / „Für alle aktuellen Objekte wiederholen“ when more items remain (stores a per-job policy per error class); "More details" / „Mehr Details“ with error domain, code, POSIX name, the system's localized description and the full path. Skipped items are collected for the end summary (OPS-G034). Wording: Windows titles and messages with Mac terms (Trash, Mac); German in the du form.
- Mac implementation: engine errors are mapped exactly once into `ExplorerError` (plan §4.6) plus an error class (OPS-G029); `ErrorResolver` requests carry the class and item; DialogsUI renders them. Button key equivalents per Appendix A §3.3.
- Notes: HIG: button titles are verbs; the unexpected-error text is OPS-074.

**OPS-066 · Access denied and administrator elevation** — `P1` · `partial` · owner: ExplorerOperations(PrivilegedExecutor)
- Behaviour: `EACCES`/`EPERM` from POSIX permissions show "Destination Folder Access Denied" / „Zugriff auf den Zielordner verweigert“ with "You need permission to perform this action." / „Du benötigst die Berechtigung, um diesen Vorgang auszuführen.“ and [Continue as Administrator] (lock symbol) / „Mit Administratorrechten fortfahren“, [Skip], [Cancel]; the variants "File Access Denied" / „Zugriff auf die Datei verweigert“ and "Folder Access Denied" / „Zugriff auf den Ordner verweigert“ also offer [Try Again] (after the user fixed permissions). Continue as Administrator asks for authentication (Touch ID capable) and runs the item's primitive (copy, move, delete, rename, create folder) through `PrivilegedExecutor` (D-55, DEV-204). SIP-protected paths (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`, `SF_RESTRICTED`) show no Continue button: "“%@” can't be modified because it's protected by macOS." / „„%@“ kann nicht geändert werden, da es von macOS geschützt wird.“ Writes inside another developer's app bundle blocked by App Management show "MacExplorer was prevented from modifying apps on your Mac." / „MacExplorer wurde daran gehindert, Apps auf deinem Mac zu ändern.“ with [Open Privacy & Security Settings].
- Mac implementation: `PrivilegedExecutor` (DEV-204, decision D-55: no helper daemon) runs the vetted primitive through the system authentication prompt (`NSAppleScript` "do shell script … with administrator privileges"); paths are validated and only the listed primitives exist. Elevated items are not undoable (OPS-111). Nothing is elevated without the explicit button (plan §4.10).
- Notes: partial: SIP paths are impossible, and elevated changes cannot be undone.

**OPS-067 · File in use** — `P2` · `partial` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: POSIX lets open files be renamed, moved and deleted, so this is rare. `EBUSY` (busy mount points, volumes) and `ETXTBSY` show "File In Use" / „Datei wird verwendet“: "The action can't be completed because the file is open in %@." / „Die Aktion kann nicht abgeschlossen werden, da die Datei in „%@“ geöffnet ist.“ + "Close the file and try again." / „Schließe die Datei und versuche es erneut.“ [Try Again] [Cancel]; folders: "Folder In Use" / „Ordner wird verwendet“: "The action can't be completed because the folder or a file in it is open in another app." / „… da der Ordner oder eine Datei darin in einer anderen App geöffnet ist.“ The permanent-delete confirmation (OPS-076) adds "“%1$@” is open in %2$@." when an app has the file open.
- Mac implementation: owning process via `proc_listpidspath(PROC_ALL_PIDS, 0, path, PROC_LISTPIDSPATH_EXCLUDE_EVTONLY, …)` + `proc_name`.
- Notes: partial: macOS file semantics differ from Windows locking.

**OPS-068 · Path or name too long** — `P1` · `full` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: reached only on `ENAMETOOLONG` for a component longer than the destination's `_PC_NAME_MAX` (OPS-057): "Destination Path Too Long" / „Zielpfad zu lang“: "The file name would be too long for the destination folder. You can shorten the file name and try again, or try a location that has a shorter path." / „Der Dateiname wäre für den Zielordner zu lang. Du kannst den Dateinamen kürzen und es erneut versuchen oder einen Ort mit einem kürzeren Pfad wählen.“ [Rename…] [Try Again] [Skip] [Cancel]. [Rename…] shows an inline hardened name field (OPS-G001) prefilled with the name, with a live byte counter, and continues with the shorter name. A source name too long for this system: [Skip] [Cancel].
- Mac implementation: error class `nameTooLong` → `ErrorResolver` with a rename answer.
- Notes: [Rename…] is a Mac extension.

**OPS-069 · Destination full; file too large for the file system** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: not enough space (pre-flight, or `ENOSPC`/`EDQUOT` mid-copy): "There is not enough space on “%1$@”. %2$@ is needed to copy these items. Delete or move files so you have enough space." / „Auf „%1$@“ ist nicht genügend Speicherplatz vorhanden. Zum Kopieren dieser Objekte werden %2$@ benötigt. Lösche oder bewege Dateien, damit genügend Platz frei ist.“ [Try Again] [Cancel] plus [Open Storage Settings] (APFS purgeable space may free itself). A file larger than the destination's maximum (FAT32 4 GiB − 1; pre-flight or `EFBIG`): "File Too Large" / „Datei zu groß“: "The file “%@” is too large for the destination file system." / „Die Datei „%@“ ist zu groß für das Zieldateisystem.“ [Skip] [Cancel].
- Mac implementation: `volumeAvailableCapacityForImportantUsageKey`, `volumeMaximumFileSizeKey` (OPS-046); Storage settings via `x-apple.systempreferences:com.apple.settings.Storage` (verify on macOS 26).
- Notes: sizes per D-02.

**OPS-070 · Source item missing** — `P0` · `full` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: `ENOENT` on a source (typical after a stale cut or when a folder changed under the job): "Item Not Found" / „Objekt nicht gefunden“: "Could not find this item. This is no longer located in “%@”. Verify the item's location and try again." / „Das Objekt wurde nicht gefunden. Es befindet sich nicht mehr in „%@“. Überprüfe den Speicherort und versuche es erneut.“ [Try Again] [Skip] [Cancel]. A pasted cut checks every source before starting and asks once per missing item.
- Mac implementation: error class `notFound`; also raised by the descriptor re-open identity check (OPS-G020).
- Notes: —

**OPS-071 · Read-only or write-protected destination** — `P1` · `full` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: `EROFS` or a read-only volume: "The volume “%@” is read-only." / „Das Volume „%@“ ist schreibgeschützt.“ [OK]; for NTFS volumes the informative text adds "macOS can read NTFS volumes but can't write to them." / „macOS kann NTFS-Volumes lesen, aber nicht darauf schreiben.“ Drops onto read-only volumes are refused beforehand (OPS-039) and Paste is disabled there.
- Mac implementation: `volumeIsReadOnlyKey`, `volumeTypeName`/`statfs.f_fstypename` for the NTFS text.
- Notes: dependency DEV-012.

**OPS-072 · Privacy (TCC) denials** — `P0` · `full` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: when macOS privacy protection blocks access (Desktop, Documents, Downloads, iCloud Drive, removable and network volumes, other apps' data needing Full Disk Access), the sheet says "MacExplorer doesn't have permission to access “%@”." / „MacExplorer hat keine Berechtigung, auf „%@“ zuzugreifen.“ with [Open Privacy Settings] / „Datenschutzeinstellungen öffnen“, [Skip], [Cancel]. The onboarding offers Full Disk Access (plan §4.10). MacExplorer never tries to bypass TCC.
- Mac implementation: `EPERM` (not `EACCES`) under protected roots → class `privacyDenied`; the button opens `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles` or `…?Privacy_FilesAndFolders` (verify the scheme on macOS 26) through the `PermissionsService` contract.
- Notes: Windows has no equivalent (Controlled Folder Access is the nearest).

**OPS-073 · Names invalid on the destination file system** — `P1` · `full` · owner: ExplorerCore(NameValidator)
- Behaviour: when the destination is msdos, exfat, ntfs, smbfs or webdav (or `files.windowsNameRulesEverywhere` is on), pre-flight validates names against the Windows rules: characters `\ / : * ? " < > |`, reserved device names (CON, PRN, AUX, NUL, COM0–9, LPT0–9, with or without extension), trailing dots and spaces. `files.windowsInvalidCharacters` decides: `ask` (default) shows a sheet listing the affected names with [Rename Automatically] (invalid characters become `_`, trailing dots/spaces are removed, a reserved base name gets `_` appended: `CON.txt` → `CON_.txt`) / „Automatisch umbenennen“, [Skip], [Cancel] and "Do this for all current items"; `replace` renames automatically without asking; `keep` copies the names unchanged.
- Mac implementation: `NameValidator` with per-volume `NameRules` derived from `volumeTypeName`, `volumeLocalizedFormatDescription` and `statfs.f_fstypename`; the macOS exFAT driver **accepts** these characters (NAV-G005), so MacExplorer must validate itself.
- Notes: dependencies DEV-055, NAV-G005, OPS-G027.

**OPS-074 · Unexpected errors** — `P0` · `full` · owner: ExplorerDialogsUI(ErrorDialogs)
- Behaviour: any unmapped error shows "An unexpected error is keeping you from copying the file. If you continue to receive this error, you can use the error code to search for help with this problem." / „Ein unerwarteter Fehler verhindert das Kopieren der Datei. Wenn dieser Fehler weiterhin auftritt, kannst du mit dem Fehlercode nach Hilfe suchen.“ (verb variants for moving, deleting, renaming) plus "Error %1$lld (%2$@): %3$@" (code, POSIX name, `strerror`) and [Try Again] [Skip] [Cancel]. Media, device, network, descriptor and cloud errors never land here (OPS-G021, OPS-G026, OPS-G029).
- Mac implementation: `ExplorerError.underlying(domain:code:message)`; logged at error level (`ops` category).
- Notes: —

#### 6.4.11 Damaged and disconnected media

**OPS-G029 · Classification of read, write and device errors** — `P0` · `full` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: errors are classified by errno, **phase** (data read, metadata read, write, flush) and volume state, and each class has its own dialog:

  | errno / condition | Phase | Class | Handling |
  |---|---|---|---|
  | `EIO` | source data read | readFailed | OPS-G033 retries, then OPS-G030 |
  | `EIO` | open, fstat, readdir, getattrlistbulk, readlink, getxattr | corrupt | OPS-G031 |
  | `EIO` | destination write or flush | writeFailed | one automatic retry, then "Can't write to the destination disk." / „Auf das Zielmedium kann nicht geschrieben werden.“ [Try Again] [Skip] [Cancel] |
  | `EDEVERR` | any | deviceError | OPS-G030 variant ("The request could not be performed because of an I/O device error." / „Die Anforderung konnte wegen eines E/A-Gerätefehlers nicht ausgeführt werden.“) |
  | `ENXIO`, `ENODEV`; `EBADF` on an engine descriptor when the volume is gone; read returns 0 early on a revoked vnode | any | deviceGone | OPS-G032 |
  | `EPWROFF` | any | deviceNotReady | OPS-G032 (wait) |
  | `ENOTCONN`, `ESTALE`, `ECONNRESET`, `ENETRESET`, `ETIMEDOUT` on smbfs/afpfs/nfs/webdav | any | networkLost | OPS-048, then "The specified network name is no longer available." / „Der angegebene Netzwerkname ist nicht mehr verfügbar.“ |
  | `ETIMEDOUT` on local USB or optical media | data | readFailed after a retry | OPS-G033 |
  | `EBADF` otherwise | any | internal | OPS-074 plus a fault log |
  | early EOF with the volume present | data | sourceChanged | OPS-G014 |
  | `EINTR` | any | transient | retried silently |
- Mac implementation: a pure classifier function (unit-tested per row) feeding `ExplorerError`; APFS checksum failures surface as `EIO` (no `EINTEGRITY` on macOS).
- Notes: replaces the generic OPS-074 for media errors.

**OPS-G030 · "Can't read from the source file or disk"** — `P0` · `full` · owner: ExplorerDialogsUI(ErrorDialogs)
- Behaviour: OPS-065 sheet with title "Interrupted Action" / „Unterbrochene Aktion“, message "“%1$@” can't be read from “%2$@”." / „„%1$@“ kann nicht von „%2$@“ gelesen werden.“ and informative text "The disk may be damaged. You can check it with First Aid in %@." / „Das Medium ist möglicherweise beschädigt. Du kannst es mit „Erste Hilfe“ im %@ überprüfen.“ (Disk Utility's localized name, e.g. „Festplattendienstprogramm“). [Try Again] (default) [Skip] [Cancel], "Do this for all current items", and a secondary [Open Disk Utility] that leaves the job paused. More details: "Error 5 (EIO): Input/output error", the byte offset of the failure, the attempts made (OPS-G033) and "(Finder error code -36)".
- Mac implementation: Disk Utility's name via `FileManager.default.displayName(atPath:)` for `com.apple.DiskUtility`; opened through `SystemLinks`.
- Notes: one wording per language (no terminology mode, Appendix B §B.6); the Windows sentence "Can't read from the source file or disk." is the reference.

**OPS-G031 · "The file or directory is corrupted and unreadable"** — `P1` · `full` · owner: ExplorerDialogsUI(ErrorDialogs)
- Behaviour: for class `corrupt`: "The file or directory is corrupted and unreadable." / „Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.“ plus the First Aid hint of OPS-G030 and [Check Disk…] (PANE-147 error checking, when available; otherwise [Open Disk Utility]). Skipping a corrupt folder skips its subtree; the summary lists it as "%@ – contents not copied" / „%@ – Inhalt nicht kopiert“. Three corrupt or unreadable items in a row on one device escalate (OPS-G033).
- Mac implementation: same sheet kind with class-specific texts.
- Notes: Windows 0x80070570.

**OPS-G032 · Device removed or not ready during an operation** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: when a source or destination device disappears, the job pauses (row "Waiting for “%@”…" / „Warten auf „%@“ …“), keeps its journal open and shows: "“%@” was disconnected." / „„%@“ wurde getrennt.“ with "Reconnect it to continue, or stop and keep the items copied so far." / „Schließe es wieder an, um fortzufahren, oder stoppe den Vorgang und behalte die bisher kopierten Objekte.“ and [Keep Resumable Copy] / „Fortsetzungsfähige Kopie behalten“ · [Stop] / „Stoppen“ (Stop keeps the partial copy). When a volume with the same `volumeUUIDString` mounts again, the job resumes through OPS-G012 (committed items skipped, current file restarts). Sources on a vanished source volume are untouched; recovery rules apply to moves (OPS-G010). The system's own "Disk Not Ejected Properly" notification is not duplicated.
- Mac implementation: DiskArbitration `DARegisterDiskDisappearedCallback`, `NSWorkspace.didUnmountNotification`, classes `deviceGone`/`deviceNotReady`.
- Notes: Windows only offers Try Again/Skip/Cancel.

**OPS-G033 · Smaller-block retries, rescue copy, escalation** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: retry 1 is automatic after 1 s with a 64 KiB copy block size; retry 2 happens on [Try Again] with 4 KiB. More details offers [Copy Readable Parts] / „Lesbare Teile kopieren“ (rescue copy, never automatic): 4 KiB blocks, unreadable blocks zero-filled up to a cap of 64 MiB, bad ranges listed in the summary and in the xattr `de.macexplorer.MacExplorer.damaged-ranges`, the result named "%@ (damaged).%@" / „%@ (beschädigt).%@“. Three read-failed or corrupt items in a row on the same device show: "Several items on “%@” can't be read. The disk might be failing." / „Mehrere Objekte auf „%@“ können nicht gelesen werden. Das Medium ist möglicherweise defekt.“ [Skip All Unreadable Items] [Stop] [Open Disk Utility], adding the drive's SMART status when `diskutil info -plist` reports it failing.
- Mac implementation: `copyfile_state_set(state, COPYFILE_STATE_BSIZE, …)`; rescue mode is a custom `pread` loop.
- Notes: rescue copy is a Mac extension; it reads only what the driver returns.

**OPS-G034 · End-of-operation summary of skipped and failed items** — `P1` · `full` · owner: ExplorerDialogsUI(FileOperationsWindowController)
- Behaviour: a job that ends with skipped, failed, "may be incomplete" (OPS-G015), "won't be synced" (OPS-G027) or renamed-by-provider (OPS-G028) items keeps its row with "%lld items couldn't be copied" / „%lld Objekte konnten nicht kopiert werden“ (plural variants, verb per job kind). Expanding it shows a table Name · Folder · Reason (reasons localized from OPS-G029 and OPS-G026) and the buttons [Show in MacExplorer] (a search-results-style tab of the items that still exist), [Copy List] (text; ⌘C copies the selected rows), [Save Report…] (`.txt` or `.csv` with paths, reasons, errno and the operation id) and, for media errors, [Open Disk Utility] with "Select “%@” and click First Aid." / „Wähle „%@“ aus und klicke auf „Erste Hilfe“.“ Elevated items that cannot be undone are listed here too (OPS-111). Rows are fed from the journal, so the report survives a crash. For background jobs a notification is posted (OPS-050).
- Mac implementation: summary model in `FileOperationCenter`; report writing via `NSSavePanel`.
- Notes: Windows keeps no record of skipped items.

#### 6.4.12 Cloud-provider operations

**OPS-G023 · Cloud provider detection for operations** — `P1` · `full` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: every job knows whether its sources and destination are in iCloud Drive or a File Provider domain and which provider it is; messages always name the provider ("OneDrive", "iCloud Drive").
- Mac implementation: per URL `isUbiquitousItem`, `ubiquitousItemContainerDisplayName`, path prefixes `~/Library/Mobile Documents/com~apple~CloudDocs` and `~/Library/CloudStorage/<Provider>-<Account>`, macOS 26 keys `ubiquitousItemIsSyncPausedKey` / `ubiquitousItemSupportedSyncControlsKey`; provider app bundle ids for "Open %@" (OneDrive `com.microsoft.OneDrive`, Dropbox `com.getdropbox.dropbox`, Google Drive `com.google.drivefs`, Box `com.box.desktop`; verify). `NSFileProviderManager.getIdentifierForUserVisibleFile(at:)` is not used (it is meant for the provider's own domain).
- Notes: view-side status belongs to DEV-062.

**OPS-G024 · Offline writes are "waiting to upload", not errors** — `P1` · `full` · owner: ExplorerModel(FileOperationCenter)
- Behaviour: copies into a cloud folder succeed locally even offline; the finished row then reads "Copied – waiting to upload to %@" / „Kopiert – wartet auf Upload zu %@“ (or "Copied – sync is paused for %@" / „Kopiert – Synchronisierung für %@ ist angehalten“) in a neutral style and stays collapsed in the window until the upload completes or monitoring stops (OPS-G025). A network outage never produces a red error for writes.
- Mac implementation: row state driven by the upload monitor; Finder's badge terms "Waiting to Upload" / „Auf Upload warten“ are used in the item badges (DEV-062).
- Notes: —

**OPS-G025 · Post-copy upload monitoring and deferred errors** — `P1` · `partial` · owner: ExplorerSystem(CloudUploadMonitor)
- Behaviour: after a copy or move into a cloud destination, the top-level items are watched until uploaded (poll every 5 s, backing off to 60 s; stop when everything is uploaded, after 30 minutes or at quit; folders use their own state, children are not polled). An upload error turns the row orange with "%lld items couldn't be uploaded" / „%lld Objekte konnten nicht hochgeladen werden“ and a Show list; if MacExplorer is inactive a notification is posted with the provider action ([Manage Storage…] / „Speicher verwalten …“ for quota).
- Mac implementation: reads `ubiquitousItemIsUploadedKey`, `…IsUploadingKey`, `…UploadingErrorKey`, `…IsExcludedFromSyncKey` from fresh URLs (cached values cleared); errors mapped with OPS-G026.
- Notes: partial: timing and codes depend on the provider. DEV-068 shows the same errors on the items.

**OPS-G026 · Provider error catalogue** — `P1` · `partial` · owner: ExplorerOperations(ErrorClassifier)
- Behaviour: cloud failures show provider-specific sheets (OPS-065 framework, "Do this for all current items" when more items remain, code only in More details):

  | Situation | Detection | Message (EN / DE) | Buttons |
  |---|---|---|---|
  | Storage full | `NSFileProviderError.insufficientQuota` (−1003), `NSUbiquitousFileNotUploadedDueToQuotaError` (4354) | “%1$@” couldn't be uploaded because your %2$@ storage is full. / „%1$@“ konnte nicht hochgeladen werden, da dein %2$@-Speicher voll ist. | [Manage Storage…] [OK] |
  | Signed out | `.notAuthenticated` (−1000) | %1$@ is signed out. Sign in to %1$@, then try again. / %1$@ ist abgemeldet. Melde dich bei %1$@ an und versuche es dann erneut. | [Open %@] [Skip] [Cancel] |
  | Provider not running | `.providerNotFound` (−2001), `.providerDomainNotFound` (−2013), `.applicationExtensionNotFound` (−2014) | %1$@ isn't running. Open %1$@, then try again. / %1$@ wird nicht ausgeführt. Öffne %1$@ und versuche es dann erneut. | [Open %@] [Try Again] [Skip] [Cancel] |
  | Domain disabled | `.domainDisabled` (−2011) | “%@” is not enabled. / „%@“ ist nicht aktiviert. | [Enable] (opens Login Items & Extensions ▸ File Providers) / „Aktivieren“ [Cancel] |
  | Temporarily unavailable | `.providerDomainTemporarilyUnavailable` (−2012) | automatic retries after 1, 5, 15 s, then: %@ is temporarily unavailable. / %@ ist vorübergehend nicht verfügbar. | [Try Again] [Skip] [Cancel] |
  | Server unreachable on write | `.serverUnreachable` (−1004), `NSUbiquitousFileUbiquityServerNotAvailable` (4355) | not an error: OPS-G024 | — |
  | Online-only file can't be downloaded | same codes on `…DownloadingErrorKey` | “%1$@” can't be downloaded because %2$@ can't be reached. / „%1$@“ kann nicht geladen werden, da %2$@ nicht erreichbar ist. | [Try Again] [Skip] [Cancel] |
  | Not yet uploaded by another device | `NSUbiquitousFileUnavailableError` (4353) | “%@” isn't available yet because it hasn't finished uploading from another device. / „%@“ ist noch nicht verfügbar, da es auf einem anderen Gerät noch nicht vollständig hochgeladen wurde. | [Try Again] [Skip] [Cancel] |
  | Can't be synced | `.cannotSynchronize` (−2005) | “%1$@” can't be synced by %2$@. / „%1$@“ kann von %2$@ nicht synchronisiert werden. | [Show in %@] [OK] |
  | Read-only shared folder | `EACCES`/`EPERM` and `ubiquitousSharedItemCurrentUserPermissions == .readOnly` | You can't add items to “%@” because it's shared with you as read-only. / Du kannst zu „%@“ keine Objekte hinzufügen, da der Ordner schreibgeschützt mit dir geteilt wird. | [OK] |
  | Deletion rejected | `.deletionRejected` (−1006) | %1$@ didn't allow “%2$@” to be deleted. It was restored. / %1$@ hat das Löschen von „%2$@“ nicht zugelassen. Das Objekt wurde wiederhergestellt. | [OK] |
  | Authentication needed | provider auth prompt | Authentication needed to complete this operation. / Authentifizierung ist zum Abschließen des Vorgangs erforderlich. | [Open %@] [Cancel] |
  | Anything else in `NSFileProviderErrorDomain` | — | Extension internal error. / Interner Erweiterungsfehler. | [Try Again] [Skip] [Cancel] |
- Mac implementation: on every synchronous failure on a ubiquitous item, `ubiquitousItemDownloadingErrorKey` (reads) or `…UploadingErrorKey` (writes) is read at once, because it usually holds the real cause behind a bare `EDEADLK`/`EIO`/`EPERM`; the mapping table is data in `ErrorClassifier` (unit-tested per row). `.localVersionConflictingWithServer` maps to "Extension internal error".
- Notes: partial: depends on providers returning the documented codes.

**OPS-G027 · Names, sizes and items that providers reject or exclude** — `P2` · `partial` · owner: ExplorerCore(NameValidator)
- Behaviour: when the destination is a OneDrive or SharePoint domain, pre-flight applies OneDrive's rules (characters `" * : < > ? / \ |`; leading/trailing spaces; names `.lock`, `CON`, `PRN`, `AUX`, `NUL`, `COM0`–`COM9`, `LPT0`–`LPT9`; `_vti_` anywhere; `desktop.ini`; names starting with `~$`; files over 250 GB) and shows "OneDrive can't sync some of these items" / „OneDrive kann einige dieser Objekte nicht synchronisieren“ with the reasons and [Rename Automatically] [Copy Anyway] [Skip These]. Items excluded from sync (`ubiquitousItemIsExcludedFromSyncKey`, `.excludedFromSync`, Finder badge "Ignored", `.nosync`) are no error; the summary adds "%1$lld items won't be synced by %2$@" / „%1$lld Objekte werden von %2$@ nicht synchronisiert“.
- Mac implementation: provider rule tables in `NameValidator` (OneDrive complete; other providers once their rules are verified); "Exclude from Sync" is `cloud.excludeFromSync` (DEV-064, DEV-065).
- Notes: partial: only OneDrive's rules are verified.

**OPS-G028 · Provider-side renames and conflict copies** — `P2` · `partial` · owner: ExplorerModel(FileOperationCenter)
- Behaviour: for 60 s after a copy into a cloud destination, the job follows its top-level items by identity; when the provider renames one (iCloud "name 2", Dropbox conflicted copies, `.filenameCollision`), MacExplorer updates the selection, the undo record and the summary: "%1$@ renamed “%2$@” to “%3$@” because an item with that name already exists." / „%1$@ hat „%2$@“ in „%3$@“ umbenannt, da bereits ein Objekt mit diesem Namen existiert.“ Unresolved conflicts lead to DEV-068's "Resolve Conflicts…".
- Mac implementation: FSEvents rename events matched by `fileResourceIdentifier` and inode.
- Notes: partial: only renames during the tracking window are followed.

#### 6.4.13 Delete and Trash

**OPS-075 · Move to Trash** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: `file.moveToTrash` (⌘⌫ and ⌦ in the item list and tree; command bar trash button; context-menu tail; count-aware "Move to Trash" / "Move %lld Items to Trash", German „In den Papierkorb legen“ / „%lld Objekte in den Papierkorb legen“) moves the selected items to the Trash of their volume. No confirmation unless `files.confirmTrash` is on (OPS-077). Undoable (OPS-109). After the operation the item that followed the first deleted item is selected (the previous one when the last item was deleted). A progress row appears only for operations still running after 1 s (OPS-080); the trash sound plays once (OPS-082). Items on a volume whose `files.trash.removeImmediately` entry is true, and items on removable drives with `files.trash.removableDrives = deleteImmediately` (DEVICES-G6), take the permanent-delete path with its confirmation (OPS-076). Moving ubiquitous or shared items shows MAC-G042 / MAC-G043 first. Inside the Trash, ⌘⌫/⌦ mean Delete Permanently… in the Windows preset (Appendix A §2 notes). ⌫ alone is Back (D-07); ⌘D is Duplicate (OPS-021).
- Mac implementation: `FileManager.default.trashItem(at:resultingItemURL:)` per top-level item on the job's queue; the resulting URL (boot volume `~/.Trash/<name>`, other volumes `/Volumes/X/.Trashes/<uid>/`) and the original location go into `TrashLedger` (`trash-ledger.json`, plan §4.8) for undo, restore and the Original Location column (Appendix C `originalLocation`, `dateDeleted`). Whether Finder's Put Back works for these items is verified on macOS 26+; MacExplorer's own restore uses the ledger either way (DEV-099).
- Notes: Windows Delete/Ctrl+D; Mac terms "Trash" / „Papierkorb“. Dependencies DEV-095, DEV-104.

**OPS-076 · Delete Permanently** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: `file.deletePermanently` ("Delete Permanently…" / „Endgültig löschen …“; ⌥⌘⌫ as the Option alternate of Move to Trash, ⇧⌦ in the item list; in the Trash also ⌘⌫/⌦) **always** asks (D-10): sheet "Are you sure you want to permanently delete “%@”?" / „Möchtest du „%@“ wirklich endgültig löschen?“, for several "Are you sure you want to permanently delete these %lld items?" / „Möchtest du diese %lld Objekte wirklich endgültig löschen?“, informative "You can't undo this action." / „Du kannst diese Aktion nicht widerrufen.“, the item's icon or thumbnail and, for one file, type, size and date modified; [Delete] (destructive) / „Löschen“ and [Cancel] (default) / „Abbrechen“. Not undoable; the undo history stays unchanged.
- Mac implementation: `removefile(path, state, REMOVEFILE_RECURSIVE | REMOVEFILE_ALLOW_LONG_PATHS)` with `REMOVEFILE_STATE_STATUS_CALLBACK` (progress, cancel via `REMOVEFILE_STOP`) and `REMOVEFILE_STATE_ERROR_CALLBACK` (routes errors to OPS-065); descriptor-relative variant for deep trees; locked items per OPS-081.
- Notes: Windows Shift+Delete with [Yes]/[No]; HIG verbs and Cancel as default for safety. Dependency DEV-097.

**OPS-077 · "Display delete confirmation dialog" setting** — `P1` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: `files.confirmTrash` (default **off**, Windows 8+; D-10) — toggled in *Settings ▸ Files ▸ Delete and Trash* and by `trash.showDeleteConfirmation` (File menu, checkmark). When on, Move to Trash asks "Are you sure you want to move “%@” to the Trash?" / „Möchtest du „%@“ wirklich in den Papierkorb legen?“ or "Are you sure you want to move these %lld items to the Trash?" / „Möchtest du diese %lld Objekte wirklich in den Papierkorb legen?“ with [Move to Trash] (default) / „In den Papierkorb legen“ and [Cancel]. Permanent deletion is unaffected (always confirms).
- Mac implementation: the handler asks through `DialogPresenting` before creating the job.
- Notes: Windows' extra system-file warning has no counterpart (SIP-protected items cannot be trashed at all, OPS-066). Dependency DEV-096.

**OPS-078 · Items that can't be moved to the Trash** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: when a volume has no Trash (many SMB shares, some FAT volumes, read-only media) the job asks: "“%@” can't be moved to the Trash. Do you want to delete it immediately?" / „„%@“ kann nicht in den Papierkorb gelegt werden. Möchtest du es sofort löschen?“ (plural: "These %lld items can't be moved to the Trash. Do you want to delete them immediately?" / „Diese %lld Objekte können nicht in den Papierkorb gelegt werden. Möchtest du sie sofort löschen?“), "You can't undo this action.", [Delete] (destructive) [Skip] [Cancel] (default) and "Do this for all current items". macOS has no Trash size limit, so Windows' "too big to recycle" case does not occur.
- Mac implementation: `trashItem` failing with `NSFeatureUnsupportedError`, `EPERM` or `ENOTSUP` → `ErrorResolver` request of kind `trashUnavailable`, then `removefile`.
- Notes: Windows' too-big dialog, adapted. Dependency DEV-105.

**OPS-079 · Recycle Bin settings per volume** → specified in Share and devices (Trash): DEV-101 (`trash.settings`; keys `files.trash.removeImmediately`, `files.trash.maxSizeGB`, `files.confirmTrash`; their effect on deleting is applied in OPS-075).

**OPS-080 · Delete progress and discovery** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: Move to Trash is one rename per top-level item (fast, no discovery); a row "Moving %lld items to the Trash" appears only after 1 s. Permanent deletion discovers the tree first ("Discovering items…") and shows "Deleting %lld items" with progress against the discovered total. Both are cancellable; items already deleted stay deleted, items already trashed stay in the Trash (and are undoable).
- Mac implementation: `removefile` status callback counts; trash jobs report per item.
- Notes: —

**OPS-081 · Deleting locked, protected or hidden items** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a locked item (`uchg`, the Mac counterpart of Windows read-only) asks: "“%@” is locked. Do you want to move it to the Trash anyway?" / „„%@“ ist geschützt. Möchtest du es trotzdem in den Papierkorb legen?“ (permanent delete: "…delete it anyway?" / „…trotzdem löschen?“) with [Continue] / „Fortfahren“ [Stop] / „Stoppen“ and "Do this for all current items"; Continue clears `uchg` (owner only) and proceeds. `schg` and SIP-restricted items cannot be unlocked by the user: the administrator path of OPS-066 where possible, otherwise "protected by macOS". POSIX read-only files are trashed normally. Hidden files inside folders are deleted with their folder.
- Mac implementation: `EPERM` + `isUserImmutableKey` → `ErrorResolver` kind `locked`; `chflags(path, flags & ~UF_IMMUTABLE)`.
- Notes: Finder wording for the locked prompt.

**OPS-082 · Delete feedback sound** — `P2` · `full` · owner: ExplorerModel(FileOperationCenter)
- Behaviour: moving items to the Trash plays Finder's "move to trash" sound once per operation; emptying the Trash plays "empty trash" (DEV-100). Only when `general.sounds.trash` (default on) **and** the system setting "Play user interface sound effects" (`com.apple.sound.uiaudio.enabled`) are on.
- Mac implementation: `NSSound(contentsOfFile:)` from `/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/move to trash.aif` and `…/empty trash.aif`; a missing file means silence, never an error.
- Notes: ≠ Win (silent delete); expected by Mac users.

#### 6.4.14 Rename

**OPS-083 · Start rename** — `P0` · `full` · owner: ExplorerBrowserUI(InlineRenameController)
- Behaviour: `file.rename` ("Rename" / „Umbenennen“; F2, shown as "fn F2" while the fn state is off; File menu, context menu, command bar) edits the focused item's name in place in every layout, in Home/search results where the item is real, and in the navigation-pane tree. Other ways: a slow second click on the name of an already selected item (after the double-click interval, not a drag; `accessibility.renameByClickingName`, default on); ↩ when `keyboard.returnKeyRenames` is on (Finder preset; default off, ↩ opens). With several items selected the focused one is edited and the name applies to all (OPS-091). Volumes use `file.rename` titled "Rename Volume…" (DEV-016). F2 is a no-op while an editor is open; rename is disabled in read-only locations and for items on read-only volumes.
- Mac implementation: Details: `NSTableView.editColumn(_:row:with:select:)` on the name column (view-based cell with `FileNameTextField`); icon layouts: an overlay `FileNameTextField` in the collection item; tree: `NSOutlineView` editing. All editors use the hardened field editor (OPS-G001).
- Notes: dependency CMD-409 (slow click), A11Y-G026.

**OPS-084 · Initial text selection** — `P0` · `full` · owner: ExplorerBrowserUI(InlineRenameController)
- Behaviour: with extensions shown, only the base name up to the **last** dot is selected (`Report.final.docx` → "Report.final"); with the extension hidden (globally via `view.showFileNameExtensions` off, or per file) the whole visible name is selected and the extension is kept; folders (not packages) select the whole name; names whose only dot is the leading one (`.env`) select everything.
- Mac implementation: `(textField.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: 0, length: (base as NSString).length))` (UTF-16 length); hidden state from `hasHiddenExtensionKey` and the setting.
- Notes: Windows' intended behaviour (a 2023 regression selected everything).

**OPS-085 · Commit, cancel, Tab to next item** — `P0` · `full` · owner: ExplorerBrowserUI(InlineRenameController)
- Behaviour: ↩ commits; clicking elsewhere or losing focus commits; ⎋ and ⌘. cancel and restore the old name; ⇥ commits and starts renaming the **next** item in view order, ⇧⇥ the previous one (at the last/first item the edit simply ends); an unchanged name does nothing; a name that is empty after trimming reverts silently; ⌥↩, ⌃↩, ⌥⇥ are rejected (no newline or tab in names, Appendix A §3.2). ⌃⇥ / ⌃⇧⇥ are handled by the Window menu first as `tab.next` / `tab.previous`, which commit the rename and then show the next / previous tab (TAB-013); with a single tab (both commands disabled) they insert nothing either. ⌘Z inside the editor undoes text only.
- Mac implementation: `control(_:textView:doCommandBy:)` intercepts `insertTab:`/`insertBacktab:` (commit, then `editColumn` on the next/previous row or index path) and `cancelOperation:`; `controlTextDidEndEditing` with `NSTextMovement` handles focus loss; the editor's own `UndoManager` (OPS-111).
- Notes: —

**OPS-086 · Invalid characters** — `P0` · `full` · owner: ExplorerDesign(FileNameTextField)
- Behaviour: invalid characters are **rejected while typing**: the character is not inserted, the Mac beeps and a transient popover below the field explains, closing after 5 s or on the next valid key. On APFS and HFS+ destinations `/` is allowed (stored as `:`) and `:` is rejected: "A file name can't contain a colon (:)." / „Ein Dateiname darf keinen Doppelpunkt (:) enthalten.“ On msdos, exfat, ntfs, smbfs and webdav destinations, or with `files.windowsNameRulesEverywhere` on, the full Windows set is rejected: "A file name can't contain any of the following characters:" / „Ein Dateiname darf keines der folgenden Zeichen enthalten:“ followed by only the characters invalid on that volume (`\ / : * ? " < > |`). NUL is always rejected. Pasted text is stripped of these characters with the same popover. The UTF-8 form may not exceed 255 bytes: "The name is too long." / „Der Name ist zu lang.“
- Mac implementation: `control(_:textView:shouldChangeTextIn:replacementString:)` with the `NameRules` of the item's volume (`NameValidator`, ExplorerCore); filtering runs only on committed text (`hasMarkedText() == false`, IME composition untouched); the display name goes through `posix(fromDisplay:)` before the engine renames (NAV-G005).
- Notes: NAV-G005 revises the research's "reject `/`" for Mac volumes; a generated name containing `:` is refused with "The name “%@” can't be used." / „Der Name „%@“ kann nicht verwendet werden.“

**OPS-087 · Name normalisation rules** — `P1` · `full` · owner: ExplorerCore(NameValidator)
- Behaviour: leading and trailing whitespace and newlines are trimmed; trailing dots are kept on Mac volumes and removed silently on Windows file systems (with trailing spaces), as Windows does; reserved device names (CON, PRN, AUX, NUL, COM0–9, LPT0–9, with or without extension) are refused on Windows file systems or with `files.windowsNameRulesEverywhere`: "The specified device name is invalid." / „Der angegebene Gerätename ist ungültig.“; a name that is empty after trimming reverts to the old name; names consisting only of an extension (`.htaccess`) are allowed (with OPS-093). A change only in Unicode normalization (NFC ↔ NFD) counts as unchanged.
- Mac implementation: pure `NameValidator.normalize(_:for:)` unit-tested for every rule and file system.
- Notes: Windows removes trailing dots/spaces everywhere; macOS allows them.

**OPS-088 · Extension change warning** — `P0` · `full` · owner: ExplorerModel(RenameCoordinator)
- Behaviour: when a rename changes a file's extension (case-insensitive comparison; also adding an extension to a file without one, or removing it), an alert asks "If you change a file name extension, the file might become unusable. Are you sure you want to change it?" / „Wenn du die Dateinamenerweiterung änderst, ist die Datei möglicherweise nicht mehr verwendbar. Möchtest du sie wirklich ändern?“ with [Use “.%@”] / „„.%@“ verwenden“ and [Keep “.%@”] / „„.%@“ beibehalten“. Keep commits the new base name with the old extension; ⎋ returns to the editor. Folders are exempt; packages are not. Controlled by `files.warnOnExtensionChange` (default on).
- Mac implementation: `RenameCoordinator` validates, confirms through `DialogPresenting`, then submits a rename job.
- Notes: Finder's verb buttons instead of Windows [Yes]/[No].

**OPS-089 · Name conflict on rename** — `P1` · `full` · owner: ExplorerModel(RenameCoordinator)
- Behaviour: renaming a file to an existing name asks "There is already a file with the same name in this location." / „An diesem Ort ist bereits eine Datei mit demselben Namen vorhanden.“ + "Do you want to rename “%1$@” to “%2$@”?" / „Möchtest du „%1$@“ in „%2$@“ umbenennen?“ where %2 is the keep-both name (OPS-061), with both files' details and [Rename to “%@”] / „In „%@“ umbenennen“ and [Cancel] (returns to the editor with the text selected). Renaming a folder to the name of a sibling folder asks "A folder named “%@” already exists. Do you want to merge the folders?" / „Ein Ordner namens „%@“ ist bereits vorhanden. Möchtest du die Ordner zusammenführen?“ [Merge] / „Zusammenführen“ [Cancel]; Merge runs a move-merge job with the conflict UI (OPS-062, OPS-059). Packages are never merged; file/folder mismatches use OPS-063's message.
- Mac implementation: rename with `renameatx_np(…, RENAME_EXCL)` or the placeholder method; `EEXIST` (and not the same item, OPS-090) → the prompt.
- Notes: Windows 11 behaviour (prompt vs automatic numbering) to verify.

**OPS-090 · Case-only rename** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: renaming `report.txt` to `Report.txt` works directly on case-insensitive volumes and is not a conflict.
- Mac implementation: the destination's `fileResourceIdentifier` equals the source's → same item; `renamex_np(RENAME_EXCL)` succeeds for case-only renames on APFS (probed).
- Notes: normalization-only changes are no-ops (OPS-087).

**OPS-091 · Rename several items at once** — `P1` · `full` · owner: ExplorerModel(RenameCoordinator)
- Behaviour: with several items selected, F2 edits the focused item; on commit **all** selected items get the typed base name plus ` (n)`, numbered from **(1)** in the current view order ("Page (1).jpg", "Page (2).jpg", …); each keeps its own extension; if the user typed a different extension with extensions shown, it applies to all files (not folders); numbers that collide with names outside the selection are skipped. One undo step ("Rename"). The command title is "Rename %lld Items" / „%lld Objekte umbenennen“. No padding or start number (Batch Rename, OPS-094).
- Mac implementation: names from `NameGenerator`; two-phase rename (A → temp, temp → final, all exclusive) journaled as a rename batch (OPS-G009).
- Notes: Windows behaviour for typed extensions to verify.

**OPS-092 · Rename with hidden extensions** — `P1` · `full` · owner: ExplorerModel(RenameCoordinator)
- Behaviour: when the extension is hidden (globally or per file), the editor shows the name without it and the old extension is appended to the typed name. With `files.avoidDoubleExtension` on (default), typing `name.txt` for a file with the hidden extension `.txt` gives `name.txt` (Finder behaviour); off gives `name.txt.txt` (Windows).
- Mac implementation: `hasHiddenExtensionKey` and `view.showFileNameExtensions`.
- Notes: ≠ Win default (Appendix B).

**OPS-093 · Names beginning with a dot** — `P1` · `full` · owner: ExplorerModel(RenameCoordinator)
- Behaviour: a new name starting with "." asks "Are you sure you want to use a name that begins with a dot “.”? The system uses these names for hidden files." / „Möchtest du wirklich einen Namen verwenden, der mit einem Punkt „.“ beginnt? Das System verwendet solche Namen für ausgeblendete Dateien.“ with the informative text "The item will be hidden unless hidden items are shown." / „Das Objekt wird ausgeblendet, solange ausgeblendete Objekte nicht angezeigt werden.“ and [Use “.”] / „„.“ verwenden“ [Cancel] (default; returns to the editor).
- Mac implementation: before the rename job; the toggle is `view.hiddenItems` (⇧⌘.).
- Notes: Mac-specific (Finder parity).

**OPS-094 · Batch Rename dialog** — `P2` · `full` · owner: ExplorerDialogsUI(BatchRenameSheet)
- Behaviour: `file.batchRename` ("Batch Rename…" / „Stapelumbenennung …“; File menu and the multiple-items context menu) opens a sheet with the modes Replace Text (find, replace with), Add Text (before or after the name), and Format (name + index, counter or date; start number; digit padding), and a live preview table (old name → new name) that flags invalid names and collisions; [Rename] is disabled while any row is invalid. One undo step. The last rules are remembered (`ui.batchRename.lastRules`).
- Mac implementation: `RenamePlan` (ExplorerCore) computes names; validation by `NameValidator`; execution as a journaled two-phase rename batch; every text field is a hardened `NameField` (OPS-G001).
- Notes: Mac extension (Finder "Rename…", PowerToys PowerRename).

#### 6.4.15 Name and path field integrity

**OPS-G001 · Name and path fields never change what the user types** — `P0` · `full` · owner: ExplorerDesign(FileNameFieldEditor)
- Behaviour: no MacExplorer name, path or search field ever rewrites text: no smart quotes, no dash substitution, no text replacement (`omw` stays `omw`), no autocorrection, no auto-capitalization, no double-space period, no inline prediction, no red spelling underline, no Writing Tools. Covered: inline rename (all layouts, tree, multi-rename), the Batch Rename fields, address bar edit mode, search field (including AQS text), Go to Folder, Connect to Server / Map Network Drive fields, New Folder / new item names, the New Alias wizard, the Properties name field, tag names, the Rename… field of OPS-068, Save Search name, column filter fields, archive names and the Move To/Copy To path fields. Not covered: prose fields (comments) and secure fields. IME composition passes through untouched. The help's rename page says "MacExplorer never auto-corrects file names, paths or search text." / „MacExplorer korrigiert Dateinamen, Pfade und Suchtext nie automatisch.“
- Mac implementation: one `FileNameFieldEditor: NSTextView` per window with `isFieldEditor = true`, `isRichText = false`, `importsGraphics = false`, `allowsImageEditing = false`, `isAutomaticQuoteSubstitutionEnabled`, `isAutomaticDashSubstitutionEnabled`, `isAutomaticTextReplacementEnabled`, `isAutomaticSpellingCorrectionEnabled`, `isContinuousSpellCheckingEnabled`, `isGrammarCheckingEnabled`, `isAutomaticDataDetectionEnabled`, `isAutomaticLinkDetectionEnabled`, `isAutomaticTextCompletionEnabled`, `smartInsertDeleteEnabled` all `false`, `enabledTextCheckingTypes = 0`, `inlinePredictionType = .no`, `mathExpressionCompletionType = .no`, `writingToolsBehavior = .none`, `usesFindBar = false`. Installed by `FileNameTextFieldCell`/`FileNameSearchFieldCell`/`FileNameComboBoxCell` overriding `fieldEditor(for:)`, with `windowWillReturnFieldEditor(_:to:)` as fallback; SwiftUI sheets use `NameField: NSViewRepresentable` (never a plain SwiftUI `TextField` for names or paths); debug builds re-assert the flags in `controlTextDidBeginEditing`.
- Notes: probed: the default field editor has text replacement and autocorrection on.

**OPS-G002 · Paste, drop and dictation into name fields** — `P1` · `full` · owner: ExplorerDesign(FileNameFieldEditor)
- Behaviour: pasting (⌘V, and ⌥⇧⌘V `edit.pasteAndMatchStyle` in these fields) inserts plain text only, cut at the first line break (CR, LF, U+2028, U+2029), with other control characters (U+0000–U+001F incl. TAB, U+007F) removed, never restyled and without added spaces; then OPS-086 filtering applies. Dropping file URLs onto a name field inserts nothing. Dictation is kept (same filter). AutoFill is not offered in these fields.
- Mac implementation: `FileNameFieldEditor` overrides `paste(_:)`, `pasteAsPlainText(_:)`, `pasteAsRichText(_:)`, `readSelection(from:type:)` with `readablePasteboardTypes = [.string]` and inserts via `insertText(_:replacementRange:)`; no `contentType` set.
- Notes: —

**OPS-G003 · Text-service menus and the Tab key in name fields** — `P1` · `full` · owner: ExplorerDesign(FileNameFieldEditor)
- Behaviour: while a name field is focused, the Edit ▸ Substitutions and Spelling and Grammar items are disabled (so the user sees why nothing changes and cannot switch substitutions back on for the session); Transformations (Make Upper Case, Make Lower Case, Capitalize) stay enabled. ⇥/⇧⇥ always mean rename next/previous (OPS-085) and ↩ always commits typed text; no completion is ever accepted by these keys.
- Mac implementation: `validateUserInterfaceItem(_:)` returns `false` and the actions are no-ops for `toggleAutomaticQuoteSubstitution:`, `toggleAutomaticDashSubstitution:`, `toggleAutomaticTextReplacement:`, `toggleAutomaticSpellingCorrection:`, `toggleContinuousSpellChecking:`, `toggleGrammarChecking:`, `toggleSmartInsertDelete:`, `toggleAutomaticLinkDetection:`, `toggleAutomaticDataDetection:`, `toggleAutomaticTextCompletion:`, `orderFrontSubstitutionsPanel:`, `checkSpelling:`, `showGuessPanel:`; inline predictions and math completion are off (OPS-G001).
- Notes: —

**OPS-G004 · Verbatim-input tests** — `P0` · `full` · owner: ExplorerDesign(FileNameFieldEditor)
- Behaviour: the definition of done for OPS-G001 to OPS-G003 is two test suites: typed names and paths come back byte for byte, with every macOS substitution setting forced on.
- Mac implementation: (1) `ExplorerDesignTests/FileNameFieldEditorTests` (hosted AppKit, offscreen window, run through `xcodebuild` with the launch arguments `-NSAutomaticQuoteSubstitutionEnabled YES -NSAutomaticDashSubstitutionEnabled YES -NSAutomaticTextReplacementEnabled YES -NSAutomaticSpellingCorrectionEnabled YES -NSAutomaticCapitalizationEnabled YES -NSAutomaticPeriodSubstitutionEnabled YES`): type `a--b 'c' "d"`, `omw`, `x -- y`, `"quoted"`, `It's` through `insertText(_:replacementRange:)` and expect identical `stringValue`; assert every editor flag; a **canary** types the same samples into a plain `NSTextView` and the suite is disabled by an `.enabled(if:)` trait when the canary shows no substitution (inconclusive environment, reported as skipped, never as passed). (2) `AppTests/VerbatimInputE2ETests` sends real key events (`NSApp.sendEvent`) typing `a--b 'c' "d" omw teh.  i am` into every covered field type and asserts the on-disk name (renames, new items) or the value handed to the model (path and search fields), and the absence of `NSSpellingStateAttributeName`; a paste test puts `line1\nline2\tx` on a private pasteboard and expects `line1`; a menu test expects every Substitutions item disabled while a name field is focused.
- Notes: whether synthesized events trigger capitalization and autocorrection is an Open issue (a UI-test target may be needed).

#### 6.4.16 New folder and new items

**OPS-095 · New Folder** — `P0` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: `file.newFolder` ("New Folder" / „Neuer Ordner“, ⇧⌘N; command bar "New" primary click; folder background menu; navigation-pane folder node menu = inside that node) creates "New folder" / „Neuer Ordner“ in the open folder; if the name exists, "New folder (2)", "New folder (3)" … (lowest free n ≥ 2). The folder is selected, scrolled into view and **immediately in rename mode with the whole name selected**; ⎋ keeps the default name, ↩ commits. Undo "New Folder" removes it (to the Trash, OPS-109). Disabled in read-only locations; an unwritable folder leads to OPS-066.
- Mac implementation: create job with `mkdirat(dirfd, name, 0o777)` (umask applies) looping over `NameGenerator.numbered` on `EEXIST`; then OPS-011 and OPS-083.
- Notes: default name in Windows sentence case (OPS-G037 rule 5).

**OPS-096 · New item submenu (templates)** — `P1` · `partial` · owner: ExplorerOperations(TemplateStore)
- Behaviour: `file.newMenu` ("New ▸" in the File menu, command bar "New ▾", background menu) lists `file.newFolder`, `file.newAlias` ("Alias…"), `file.newSymbolicLink` ("Symbolic Link…"), separator, then the templates merged alphabetically (Windows ShellNew order): `file.newBitmapImage` ("Bitmap Image" / „Bitmapbild“: a valid 1 × 1 white 24-bit BMP), `file.newCompressedFolder` ("Compressed (zipped) Folder" / „ZIP-komprimierter Ordner“: the 22-byte empty ZIP end-of-central-directory record), `file.newRichTextDocument` ("Rich Text Document" / „RTF-Dokument“: minimal RTF), `file.newTextDocument` ("Text Document" / „Textdokument“: empty `.txt`), and `file.newFromTemplate` entries for installed apps (Microsoft Word Document, Excel Worksheet, PowerPoint Presentation when those apps are installed; Pages, Numbers, Keynote documents when installed) and user templates (OPS-098); then `tools.newLibrary` (inside Libraries) and `file.openTemplatesFolder`. The new item is created in the open folder (or the clicked node), selected, and enters rename mode with the base name selected.
- Mac implementation: `TemplateStore` with built-in generators (ImageIO BMP, `NSAttributedString` RTF data, fixed ZIP bytes) and bundled blank OOXML/iWork files made for the project; app presence via `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` (`com.microsoft.Word`, `com.microsoft.Excel`, `com.microsoft.Powerpoint`, `com.apple.iWork.Pages`, `com.apple.iWork.Numbers`, `com.apple.iWork.Keynote`). No command-type templates (security).
- Notes: partial: iWork blanks depend on bundled files. The research's .png "Image", "Contact" (.vcf) and "Markdown Document" built-ins are not in the Appendix A New menu; users can add them as templates (Open issues).

**OPS-097 · Template default names** — `P1` · `full` · owner: ExplorerOperations(TemplateStore)
- Behaviour: the new file is named "New " + the type name: "New Text Document.txt" / „Neues Textdokument.txt“, "New Rich Text Document.rtf" / „Neues RTF-Dokument.rtf“, "New Bitmap Image.bmp" / „Neues Bitmapbild.bmp“, "New Compressed (zipped) Folder.zip" / „Neuer ZIP-komprimierter Ordner.zip“, "New Microsoft Word Document.docx" / „Neues Microsoft Word-Dokument.docx“, "New Microsoft Excel Worksheet.xlsx" / „Neues Microsoft Excel-Arbeitsblatt.xlsx“, "New Microsoft PowerPoint Presentation.pptx" / „Neue Microsoft PowerPoint-Präsentation.pptx“, "New Pages Document.pages" / „Neues Pages-Dokument.pages“, "New Numbers Spreadsheet.numbers" / „Neue Numbers-Tabelle.numbers“, "New Keynote Presentation.key" / „Neue Keynote-Präsentation.key“; collisions add " (2)" and up (OPS-006).
- Mac implementation: names from the ExplorerOperations catalog per template.
- Notes: German Windows names except „Neues Textdokument“ are unverified (OPS-G041).

**OPS-098 · User-defined templates** — `P2` · `full` · owner: ExplorerOperations(TemplateStore)
- Behaviour: every file or folder in `~/Library/Application Support/MacExplorer/Templates/` appears in New ▸, displayed by its name without extension; choosing it copies it into the target, named after the template (then " (2)" …). A folder template is copied recursively (project skeletons). `file.openTemplatesFolder` ("Open Templates Folder" / „Vorlagenordner öffnen“) and *Settings ▸ Files ▸ New items ▸ Customize Templates…* open the folder in a new tab (created on first use). The menu updates when the folder changes.
- Mac implementation: FSEvents watch on the folder; copies through the engine (clone on APFS).
- Notes: replaces Windows ShellNew `FileName` registry entries (no UI in Windows).

**OPS-099 · New in the navigation pane and background menus** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: the context menu of a folder node in the navigation pane offers `file.newFolder`, which creates the folder **inside that node** without navigating; the node expands and the new child enters rename mode in the tree. The folder background menu offers `file.newMenu` ▸ and `file.newFolder` for the open folder.
- Mac implementation: `CommandContext.clickedItem` = the node; tree editing as OPS-083.
- Notes: Appendix A §5.19 lists only New Folder for tree nodes (Windows 24H2 shows the whole New ▸ menu).

**OPS-100 · New Folder with Selection** — `P2` · `full` · owner: ExplorerCommands(FileCommandHandler)
- Behaviour: `file.newFolderWithSelection` (⌃⌘N; "New Folder with Selection (%lld Items)" / „Neuer Ordner mit Auswahl (%lld Objekte)“; File menu and multiple-items context menu) creates "New Folder With Items" / „Neuer Ordner mit Objekten“ (numbered if taken) in the open folder, moves the selected items into it as **one** undo step ("New Folder with Selection"), selects it and starts rename. Disabled in read-only and virtual locations.
- Mac implementation: one job: create folder + moves (same volume renames).
- Notes: Mac extension (Finder).

#### 6.4.17 Aliases and links

**OPS-101 · Create Alias** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: `file.createAlias` ("Create Alias" / "Create %lld Aliases", „Alias erstellen“ / „%lld Aliasse erstellen“; ⌃⌘A; ⌥⌘-drag; "Create Alias Here" in the drop menu) creates an alias for every selected item in the **same folder** (or the drop target), named with the alias style of `files.copyNaming` (D-11: `Report.pdf - Alias`, then `Report.pdf - Alias (2)`; Finder style `Report.pdf alias`; German `Report.pdf - Alias` / `Report.pdf Alias`). `files.aliasKind = symbolicLink` creates symbolic links instead. If the folder is not writable: "MacExplorer can't create an alias here. Do you want the alias to be placed on the Desktop instead?" / „MacExplorer kann hier keinen Alias erstellen. Möchtest du den Alias stattdessen auf dem Schreibtisch ablegen?“ [Yes] [No] / [Ja] [Nein]. The alias arrow badge comes from the system icon. Undo "Create Alias" moves the aliases to the Trash.
- Mac implementation: `target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)` + `URL.writeBookmarkData(_:to:)` (a test verifies that Finder recognises the file as an alias, i.e. `isAliasFileKey == true`); symlinks via `createSymbolicLink(at:withDestinationURL:)`; published through a temp name (OPS-G005).
- Notes: Windows `.lnk` creation is not applicable (plan §1.2); aliases survive moves of the target.

**OPS-102 · New Alias wizard** — `P1` · `full` · owner: ExplorerDialogsUI(NewAliasWizard)
- Behaviour: `file.newAlias` ("Alias…" / „Alias …“ in New ▸; Windows New ▸ Shortcut) opens a two-step sheet. Step 1: "What item would you like to create an alias for?" / „Für welches Objekt möchtest du einen Alias erstellen?“, "This wizard helps you to create aliases to local or network apps, files, folders, computers, or internet addresses." / „Mit diesem Assistenten erstellst du Aliasse für lokale oder Netzwerk-Apps, Dateien, Ordner, Computer oder Internetadressen.“, "Type the location of the item:" / „Gib den Speicherort des Objekts ein:“ with a path/URL field (address-bar completion) and [Browse…] / „Durchsuchen …“, [Next] / „Weiter“ [Cancel]. An invalid location: "MacExplorer can't find “%@”. Make sure you typed the name correctly, and then try again." / „MacExplorer kann „%@“ nicht finden. Überprüfe, ob du den Namen richtig eingegeben hast, und versuche es dann erneut.“ Step 2: "What would you like to name the alias?" / „Wie soll der Alias heißen?“, "Type a name for this alias:" / „Gib einen Namen für diesen Alias ein:“ prefilled with the target's display name (URLs: the host), [Back] [Finish] / „Fertigstellen“ [Cancel]. Result: a path gives an alias (OPS-101, `files.aliasKind`); an `http(s)` URL gives an internet shortcut (OPS-103); `smb://`, `afp://`, `ftp://`, `vnc://` give an `.inetloc` (verify Finder's choice per scheme).
- Mac implementation: SwiftUI sheet with hardened `NameField`s; `NSOpenPanel` for files and folders; validation `FileManager.fileExists` or `URL(string:)` with a scheme.
- Notes: Windows wizard text with Mac terms (D-11, D-12).

**OPS-103 · Internet shortcuts** — `P2` · `partial` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: internet shortcuts created by URL drops (OPS-035), Paste as New File (OPS-008) and the wizard (OPS-102) use `files.internetShortcutFormat`: `automatic` (default: `.webloc` on Mac volumes, `.url` on FAT, exFAT and SMB), `webloc` or `url`. Names come from the page title or host, sanitized by `NameValidator`. Opening existing `.url`, `.webloc`, `.inetloc` and Windows `.lnk` files is DEV-180 / DEV-181.
- Mac implementation: `.webloc` = property list `{ URL = "…"; }`; `.url` = INI `[InternetShortcut]` + `URL=…` with CRLF.
- Notes: partial: `.lnk` targets resolve only when their share is mounted (DEV-181).

**OPS-104 · Symbolic and hard links** — `P2` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: `file.newSymbolicLink` ("Symbolic Link…" / „Symbolischer Link …“ in New ▸) asks for a target (folder picker for files and folders) and creates a symbolic link in the open folder, named like an alias (D-11); the link is relative when the target lies in the link's folder or below it, otherwise absolute. `files.aliasKind = symbolicLink` makes Create Alias produce symlinks. Hard links are not created in 1.0.
- Mac implementation: `FileManager.createSymbolicLink(atPath:withDestinationPath:)`; undo moves the link to the Trash.
- Notes: Explorer cannot create links (only `mklink`); hard-link creation lacks a catalog command (Open issues).

**OPS-105 · Alias name edge cases** — `P2` · `full` · owner: ExplorerCore(NameGenerator)
- Behaviour: the target's full display name including its extension forms the base (`a.txt` → `a.txt - Alias`; aliases have no extension of their own); several aliases to the same target: `a.txt - Alias (2)`, `(3)` …; Finder style `a.txt alias`, `a.txt alias 2`; the 255-byte limit truncates the base (OPS-006).
- Mac implementation: `NameGenerator.aliasSuffix`.
- Notes: D-11 replaces the research's ` - Shortcut` / ` - Verknüpfung`.

#### 6.4.18 Undo and redo

**OPS-106 · Undo** — `P0` · `full` · owner: ExplorerModel(UndoCoordinator)
- Behaviour: `edit.undo` (⌘Z; "Undo %@" / „„%@“ widerrufen“, plain "Undo" / „Widerrufen“ when nothing is available and then disabled) undoes the last completed file operation: rename, move, copy, paste, duplicate, Move to Trash, new folder/item, alias creation, New Folder with Selection, metadata writes (D-26). After a rename of exactly one item the title also names the item in its display form: "Undo Rename “AC/DC 2.txt”" / „„Umbenennen“ von „AC/DC 2.txt“ widerrufen“ (D-77, NAV-G002); batch renames and other operations name only the action. Also in the folder background menu ("Undo Rename") and the command bar "…" menu. The history is **shared by all windows** and lives for the session. Undo runs as a normal job (progress, conflicts, errors) and selects the restored items (OPS-011). While a text field edits, ⌘Z undoes text (OPS-111).
- Mac implementation: one app-wide `UndoManager` subclass (`FileUndoManager`) owned by `UndoCoordinator`, returned by every browser window's `windowWillReturnUndoManager(_:)`; each job registers its inverse only after completion (or for its completed part) with `registerUndo(withTarget:handler:)` and `setActionName(_:)`; the inverse enqueues a `FileOperationJob` built by `UndoExecutor` (ExplorerOperations). Each record stores the volume UUIDs it touches (DEVICES-G9).
- Notes: Windows also has one shared, invisible history.

**OPS-107 · Redo** — `P0` · `full` · owner: ExplorerModel(UndoCoordinator)
- Behaviour: `edit.redo` (⇧⌘Z; hidden ⌘Y in the Windows preset per `keyboard.commandYAction = redo`; Finder preset ⌘Y = Quick Look) redoes the last undone operation ("Redo %@" / „„%@“ wiederholen“; after a one-item rename "Redo Rename “a”" / „„Umbenennen“ von „a“ wiederholen“, D-77). A new operation clears the redo history.
- Mac implementation: inverse-of-inverse registration in `UndoExecutor`.
- Notes: the research's "⌘Y optional, default off" is superseded (Appendix A §7 #9).

**OPS-108 · Undo action names** — `P1` · `full` · owner: ExplorerModel(UndoCoordinator)
- Behaviour: action names (EN / DE): Rename / Umbenennen, Move / Verschieben, Copy / Kopieren, Paste / Einsetzen (cut-paste registers Move, copy-paste Copy), Duplicate / Duplizieren, Move to Trash / In den Papierkorb legen, New Folder / Neuer Ordner, New Document / Neues Dokument, Create Alias / Alias erstellen, Paste Alias / Alias einsetzen, New Folder with Selection / Neuer Ordner mit Auswahl, Batch Rename / Stapelumbenennung, Restore / Wiederherstellen. Menu titles are exactly the catalog patterns "Undo %@" / „„%@“ widerrufen“ and "Redo %@" / „„%@“ wiederholen“ (e.g. „„In den Papierkorb legen“ widerrufen“).
- Mac implementation: `FileUndoManager` overrides `undoMenuTitle(forUndoActionName:)` and `redoMenuTitle(forUndoActionName:)` so both languages produce the catalog titles (Foundation's default German pattern differs).
- Notes: Windows German „… rückgängig machen“ is replaced by the macOS verb „widerrufen“ (OPS-G039 #12).

**OPS-109 · Undo semantics per operation** — `P0` · `full` · owner: ExplorerOperations(UndoExecutor)
- Behaviour: Rename → rename back (a multi-rename or batch rename is one step). Move → move back, with conflict handling. **Copy → the copies go to the Trash** (not permanently deleted; if a copy was modified since the operation, first "“%@” was changed after it was copied. Do you want to move it to the Trash anyway?" / „„%@“ wurde nach dem Kopieren geändert. Möchtest du es trotzdem in den Papierkorb legen?“ [Move to Trash] [Skip]). Move to Trash → put back from the recorded Trash location; if the item is no longer in the Trash: "Can't undo because the item is no longer in the Trash." / „Widerrufen nicht möglich, da das Objekt nicht mehr im Papierkorb ist.“ New folder/item, alias, duplicate → to the Trash if unchanged, otherwise ask as for copies. Replace during a copy → the replaced original (kept in the Trash by OPS-G007) is restored. New Folder with Selection → items moved back, the folder trashed if empty. Permanent deletes and elevated operations are not registered and do not clear the stack.
- Mac implementation: `UndoRecord` value types (ExplorerCore) with per-kind inverse builders; restoring from the Trash uses `TrashLedger`.
- Notes: deliberately **safer than Windows** (Windows deletes copies permanently on undo and cannot restore replaced files); documented in the user guide.

**OPS-110 · Undo validation and confirmations** — `P1` · `full` · owner: ExplorerOperations(UndoExecutor)
- Behaviour: before an inverse runs, every item must still exist at its recorded location with the same identity. If some were moved, renamed or deleted: "Can't undo “%@” because some items were moved, renamed or deleted." / „„%@“ kann nicht widerrufen werden, da einige Objekte bewegt, umbenannt oder gelöscht wurden.“ [Undo Remaining] / „Rest widerrufen“ [Cancel]. If items are on a disconnected volume, DEVICES-G9 applies ([OK] keeps the entry, [Skip This Step] discards it). Undos that only trash or move need no confirmation.
- Mac implementation: identity = `fileResourceIdentifier`, or on volumes without persistent IDs (`volumeSupportsPersistentIDs == false`) volume-relative path + size + modification date; the check runs in `validateMenuItem` before `UndoManager.undo()` pops the entry.
- Notes: —

**OPS-111 · Undo history scope and depth** — `P1` · `full` · owner: ExplorerModel(UndoCoordinator)
- Behaviour: depth `files.undoLevels` (default 100, range 10–1000); not persisted across launches (and not rebuilt after recovery, OPS-G010); shared by all browser windows. Rename, address and search fields keep their own text undo and never write into the file history; the Settings window has its own undo (Appendix B §B.1.1). Operations performed with administrator rights are not undoable; their summary says "This operation can't be undone because it needed administrator rights." / „Dieser Vorgang kann nicht widerrufen werden, da er Administratorrechte benötigt hat.“
- Mac implementation: `levelsOfUndo = files.undoLevels`; `FileNameFieldEditor` overrides `undoManager` with a private instance per editing session (a field editor would otherwise use the window's shared manager).
- Notes: Windows depth is undocumented.

#### 6.4.19 Selection commands

**OPS-112 · Select all** → specified in Views and selection: VIEW-188 (`select.all`, ⌘A).

**OPS-113 · Select none** → specified in Views and selection: VIEW-189 (`select.none`, ⌥⌘A).

**OPS-114 · Invert selection** → specified in Views and selection: VIEW-190 (`select.invert`, ⌥⇧⌘A).

**OPS-115 · Item check boxes** → specified in Views and selection: VIEW-191 (`view.itemCheckBoxes`, VIEW-083).

**OPS-116 · Keyboard selection model** → specified in Views and selection: VIEW-186 (`select.toggleFocused` ⌥Space, ⌥+arrows focus-only move; ⌃-arrows superseded, Appendix A §7 #15).

#### 6.4.20 Attributes and special items during operations

**OPS-117 · Hidden and system files in operations** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: copies, moves and deletes of folders include dot files, `UF_HIDDEN` items and `.DS_Store` even when hidden items are not shown, and the item counts include them (Windows includes `desktop.ini`/`Thumbs.db` the same way).
- Mac implementation: the walker never filters by visibility.
- Notes: the research's P2 "don't copy Mac metadata files to other systems" is limited to `files.avoidAppleDoubleFiles` (OPS-054); `.DS_Store` is always copied.

**OPS-118 · POSIX read-only vs Locked** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a **locked** item (`uchg`) blocks rename and move: MacExplorer asks "“%@” is locked. Do you want to rename it anyway?" / „„%@“ ist geschützt. Möchtest du es trotzdem umbenennen?“ (move: "…move it anyway?" / „…trotzdem bewegen?“) [Continue] [Stop], clears the flag, performs the operation and sets the flag again. POSIX write-protected files (no `w` bit) can be renamed and moved by the directory's owner without asking. Replacing a write-protected destination uses the backup method (OPS-G007), never an in-place write. Copies carry `uchg`, applied last (OPS-054).
- Mac implementation: `isUserImmutableKey`; `chflags`.
- Notes: deleting locked items is OPS-081.

**OPS-119 · Packages and bundles as single items** — `P0` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: a package (`.app`, `.rtfd`, `.pages`, `.photoslibrary`, `.download`, …) is one item everywhere: one item in counts, a file in conflicts (Replace, Skip, Keep Both; **never merged**), renamed with extension semantics (OPS-084, OPS-088), copied as one unit under a temp name (OPS-G005); its size is summed recursively for progress and free-space checks. "Show Package Contents" is `file.showPackageContents` (NAV-006).
- Mac implementation: `URLResourceValues.isPackageKey` (also `NSWorkspace.shared.isFilePackage(atPath:)`).
- Notes: Mac-specific.

**OPS-120 · Quarantine survives copies** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: the download-origin marker `com.apple.quarantine` is preserved by every copy and move (Windows Mark-of-the-Web parity); MacExplorer never strips it implicitly. Removing it is only possible with an explicit command in Properties ▸ Security (PANE area).
- Mac implementation: `COPYFILE_XATTR`; `COPYFILE_STATE_QUARANTINE` where needed.
- Notes: —

**OPS-121 · Operations on removable, network, device and archive locations** — `P2` · `partial` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: USB drives, SMB, AFP, NFS and WebDAV shares are mounted file systems and use the same engine, dialogs and progress (network loss: OPS-048). iPhone/iPad and cameras are virtual sources through ImageCaptureCore (DEV-028, DEV-029). ZIP and other archives are read by DEV-081 and written by DEV-082. FTP writing and MTP (Android) are not supported in 1.0: macOS has no writable FTP file system and no MTP support, and D-31 forbids a bundled libmtp.
- Mac implementation: all sources feed `FileOperationJob` through a `FileSource` protocol (real file system vs. virtual source with streams or promises).
- Notes: partial: FTP write and MTP are not available (NETWORK and DEVICES areas document the alternatives).

#### 6.4.21 Command surfaces

**OPS-122 · Command bar placement of file commands** → specified in Menus and commands: CMD-001 (Appendix A §6; customization via `view.customizeCommandBar` sheet, D-17, not `NSToolbar`).

**OPS-123 · Context-menu placement of file commands** → specified in Menus and commands: CMD-190 (Appendix A §5; icon row setting `files.contextMenu.clipboardCommands`, style `files.contextMenu.style`).

**OPS-124 · Menu bar Edit menu** → specified in Menus and commands: CMD-502 (Appendix A §4 Edit and File menus).

#### 6.4.22 Localization and message catalogue

**OPS-G035 · String Catalog architecture** — `P0` · `full` · owner: ExplorerCore(L10n)
- Behaviour: every user-visible string of every area comes from String Catalogs in English (development language and fallback) and German, following the system language and the per-app language setting; unsupported languages show English; `de-AT`, `de-CH`, `de-LI` show German. There is no in-app language picker (*Settings ▸ General ▸ Language* shows the current language and links to System Settings, MAC-G086). Counts use plural variations (and a separate key for zero, e.g. "No items" / „Keine Objekte“); numbers, sizes, dates, durations and percentages come from Foundation formatters with `Locale.autoupdatingCurrent`; the system's `localizedDescription` appears only in More details. Sentences are never assembled from term fragments.
- Mac implementation: plan §8: one catalog per package named after the package (`ExplorerOperations.xcstrings` → table `ExplorerOperations`), accessed through the package's `loc(_:)` helper with `bundle: .module`; semantic, area-prefixed keys (`ops.conflict.title`, `ops.error.readFailed.message`) with translator comments naming the feature ID; `defaultLocalization: "en"` in `Package.swift`; `InfoPlist.xcstrings` for usage descriptions. The glossary (OPS-G036) is committed as `Localization/Glossary.json` for the lint (OPS-G040).
- Notes: the research's terminology tables (`Terms-Windows`/`Terms-Mac`) are dropped: there is no terminology mode (PANE-168 not adopted, Appendix B §B.6, D-12).

**OPS-G036 · Terminology glossary** — `P0` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: one binding vocabulary per language (D-12: Mac terms for Mac concepts, Windows terms for Windows-only concepts, fixed choices). The glossary for this area and its neighbours:

  | Concept | English | German |
  |---|---|---|
  | The app / the computer / start page | MacExplorer / This Mac / Home | MacExplorer / Dieser Mac / Start |
  | Pinned folders / recent | Quick access / Recent | Schnellzugriff / Zuletzt verwendet |
  | Photo location | Gallery | Katalog (never „Galerie“) |
  | Deleted-items folder and its verbs | Trash · Move to Trash · Delete Permanently… · Empty Trash… · Restore | Papierkorb · In den Papierkorb legen · Endgültig löschen … · Papierkorb entleeren … · Wiederherstellen |
  | Item information | Properties… | Eigenschaften … |
  | Panes and bars | Navigation pane · Details pane · Preview pane · Address bar · Command bar | Navigationsbereich · Detailbereich · Vorschaubereich · Adressleiste · Befehlsleiste |
  | Tab / folder / item | Tab / folder / item, items | Tab / Ordner / Objekt, Objekte |
  | Link file / create it | alias / Create Alias | Alias / Alias erstellen |
  | Extension | file name extension | Dateinamenerweiterung |
  | Copy path | Copy as Path | Als Pfad kopieren |
  | Paste | Paste | Einsetzen (D-39) |
  | Move (menu verbs) | Move To · Move Item Here | Verschieben nach · Objekt hierher bewegen |
  | Undo / Redo | Undo / Redo | Widerrufen / Wiederholen |
  | Retry button | Try Again | Erneut versuchen (never „Wiederholen“, which is Redo) |
  | Skip / Cancel / Stop / Continue | Skip / Cancel / Stop / Continue | Überspringen / Abbrechen / Stoppen / Fortfahren |
  | Replace / keep both | Replace / Keep Both | Ersetzen / Beide behalten |
  | Apply to all | Do this for all current items | Für alle aktuellen Objekte wiederholen |
  | Disclosure | More details / Fewer details | Mehr Details / Weniger Details |
  | Progress window | File Operations | Dateivorgänge |
  | New folder (default name) | New folder | Neuer Ordner |
  | Hidden | Hidden items | Ausgeblendete Objekte |
  | Share / Eject / Mount | Share… / Eject / Mount | Teilen … / Auswerfen / Aktivieren |
  | Storage device | drive (Windows concept) / volume | Laufwerk / Volume |
  | Quick preview | Quick Look | Übersicht |
  | Standard folders | `URLResourceValues.localizedName` (Desktop = Schreibtisch, Applications = Programme; NAV-161) | same |
- Mac implementation: `Glossary.json` holds concept, EN, DE, forbidden variants and verification status; OPS-G040 enforces it.
- Notes: the research's two-mode glossary collapses to this single column per language. The Windows-verbatim rows (New folder, `Name - Kopie (2)`, Apply to all) were verified against public sources on 2026-10-13 (OPS-G041, sources in each concept's `notes` in `Glossary.json`); Windows' check box reads „Für alle aktuellen Elemente wiederholen“, so the German row keeps that wording with „Objekte“ (D-12) instead of the earlier proposal „Für alle aktuellen Objekte übernehmen“.

**OPS-G037 · German and English style rules** — `P0` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: binding for every catalog entry: (1) German addresses the user with „du“; Windows „Sie“ strings are rewritten, not copied. (2) Quotes: EN “…” and ‘…’, DE „…“ and ‚…‘; never ASCII quotes around placeholders. (3) EN apostrophe ’ in contractions ("can’t"). (4) Ellipsis U+2026, never "..."; German menu titles put a no-break space before it („Einstellungen …“), also progress texts („Warten auf Netzwerk …“); English has none. (5) EN menu items and buttons in title case, dialog messages in sentence case; quoted Windows names keep Windows case ("New folder"). (6) Button titles are verbs, except where an entry keeps Windows' [Yes]/[No]. (7) Positional placeholders when a string has more than one; counts always use plural variations. (8) Gender-neutral German („mit Administratorrechten“). (9) Key names as symbols (⌘ ⌥ ⌃ ⇧); German prose uses Apple's names (Befehlstaste, Wahltaste, Control-Taste, Umschalttaste), never „Strg“/„Alt“. (10) Percentages and (11) sizes only from formatters (German „45 %“, „1,50 MB“); sizes follow `view.sizeUnits` (D-02).
- Mac implementation: checked by the lint of OPS-G040.
- Notes: rule 11 of the research (decimal units) is superseded by D-02.

**OPS-G038 · Message catalogue for the OPS area** — `P0` · `full` · owner: ExplorerDialogsUI(ExplorerDialogsUI.xcstrings)
- Behaviour: every string quoted in §6.4 is a catalog entry with a semantic key under `ops.` (progress: `ops.progress.copying`, `.moving`, `.deleting`, `.trashing`, `.discovering`, `.calculating`, `.percent`, `.paused`, `.timeRemaining`, `.itemsRemaining`, `.speed`, `.more`, `.fewer`, `.finishing`, `.waitingNetwork`, `.waitingVolume`, `.waiting`, `.uploadPending`; conflicts: `ops.conflict.*`, `ops.conflicts.*`, `ops.folderReplace.*`; errors: `ops.error.*` per class of OPS-065 to OPS-074 and OPS-G015 to OPS-G033; buttons: `ops.button.tryAgain`, `.skip`, `.cancel`, `.stop`, `.continue`, `.keepCopy`, `.keepResumable`, `.keepPartial`, `.resumeCopy`, `.openApp`; recovery: `ops.recovery.*`; summary: `ops.summary.*`; delete: `ops.delete.confirm.*`; rename: `ops.rename.*`; names: `ops.new.folderName`, `ops.copyName.suffix`, `.n`, `ops.aliasName.suffix`, `ops.keepBoth.n`; undo: `ops.undo.action.*`). English follows the Windows 11 wording given in the entries; German is MacExplorer's du form with D-12 terms (Objekt/Objekte). Each entry records its verification status (Windows-verified, Finder-verified, proposal) in `Glossary.json`.
- Mac implementation: strings shown by DialogsUI live in `ExplorerDialogsUI.xcstrings`; progress and name strings produced by the engine live in `ExplorerOperations.xcstrings`; the copy/alias suffixes live in `ExplorerCore.xcstrings` (plan §8: one table per package).
- Notes: the research's (W)/(M) mode variants are dropped (single vocabulary).

**OPS-G039 · Inconsistencies across the research files** — `P1` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: resolutions applied in this plan (the glossary lint prevents regressions): Preview pane German → „Vorschaubereich“ (D-40) (Appendix A/B; the research preferred „Vorschaubereich“, see Open issues); item check boxes → „Kontrollkästchen für Objekte“ (Appendix A, D-12); the Home page → „Start“, the user's folder → „Benutzerordner“; Recent → „Zuletzt verwendet“; Gallery → „Katalog“; "This PC" → "This Mac" / „Dieser Mac“; Recycle Bin vs Trash → "Trash" / „Papierkorb“ (D-12, no term mode); Properties → "Properties…" / „Eigenschaften …“ (D-12); empty search → one key `search.empty` (SEARCH area); Tab → „Tab“; item → „Objekt“ (D-12); Undo German → „widerrufen“; Try Again → „Erneut versuchen“; Paste Alias → „Alias einfügen“ (Appendix A; the research proposed „einsetzen“); „Sie“ → „du“ (also NAV-052's proposals); "..." → "…" with German spacing; ASCII quotes → curly quotes; link-file naming → "Name - Alias" (D-11); per-location WatchRoot streams → per-volume streams (OPS-G019); unconditional `RENAME_SWAP` → capability-gated (OPS-G006); Folder Options vs Settings → *Settings…* (⌘,) with the Tools-menu title "Folder Options…" (Appendix A `app.settings`).
- Mac implementation: each resolution is a forbidden-variant rule in `Glossary.json`.
- Notes: —

**OPS-G040 · String-coverage and localization tests** — `P0` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: automated checks (part of `make l10n-check` and the test suites): (1) completeness — every key has a German value in state `translated`, every plural key has `one` and `other` in en and de, no keys in `new`, `stale` or `needs_review`, no key used in code but missing in its catalog (`SWIFT_EMIT_LOC_STRINGS = YES`), no unused keys; (2) placeholder parity between en and de (same multiset of `%@`, `%lld`, positional forms); (3) fallback — a test bundle whose de table lacks a key returns English; launching with `-AppleLanguages "(fr)"` shows English menus, `(de)`, `(de-AT)`, `(de-CH)` show German, `(en-GB)` English; (4) style lint over de (no formal „Sie“ forms such as `\bSie (können|müssen|haben)\b`, `Möchten Sie`, `\bIhre?\b` outside an allowlist; „Wiederholen“ only in Redo keys; no ASCII quotes around placeholders; no "..."; German menu titles ending in … have a no-break space before it) and over en (curly apostrophes, title case in menu keys, heuristic); (5) glossary conformance (forbidden variants per concept, e.g. „Element“, „Vorschaubereich“, „Verknüpfung“); (6) pseudo-localization runs (double length and right-to-left) of the E2E suite checking that key controls do not truncate without a tooltip and that layouts mirror; (7) every TCC usage description exists in `InfoPlist.xcstrings` in en and de.
- Mac implementation: `LocalizationAudit` parses every `.xcstrings` as JSON; suites `ExplorerCoreTests/LocalizationAuditTests` and `AppTests/LocalizationE2ETests`.
- Notes: CHECK items "No missing German keys", "English fallback for unsupported languages", "German style rules pass".

**OPS-G041 · Verification procedure for unverified strings** — `P1` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: before release, every string marked as a Windows or Finder quotation but not yet verified is checked: Windows German strings against the resource tables of `windows.storage.dll.mui` and `shell32.dll.mui` on a German Windows 11 25H2 installation (plus screenshots of each dialog scenario, and the Microsoft Terminology Collection for terms, downloaded only with the user's approval); Finder, AppKit, Foundation, DesktopServices and Disk Utility terms by re-running the extraction script on each new macOS major release (`plutil -convert json` on `Finder.app/Contents/Resources/{en,de}.lproj/*.strings`, `plistlib` on the `.loctable` files) and diffing. MacExplorer writes its own sentences; system string tables are never bundled or copied. The release build fails if a string marked `windows-verbatim` still has status "unverified".
- Mac implementation: script `scripts/extract-system-terms.py` (developer tool, not shipped; `python3 -I scripts/extract-system-terms.py <out.json>`); results in `Localization/Glossary.json` (status and, per concept, the sources in `notes`); the release gate is `swift scripts/l10n-check.swift --release`, which `scripts/build.sh` runs for Release builds (`make build`, `make dmg`); procedure documented in `docs/LOCALIZATION.md`.
- Notes: —

#### Open issues

1. **Missing commands in Appendix A.** OPS-G012 needs a File-menu "Resume Copy" command and a "Resume in Finder" item for Finder partial copies; OPS-104 has no command for creating hard links (research P2). Proposed IDs `file.resumeCopy`, `file.resumeInFinder`, `file.newHardLink`; until they are catalogued, resume is reachable only from the recovery, disconnect and cancelled-row buttons, and hard links are not offered.
2. **`RecentDestinationsStore` is not in Appendix B §B.3.4**, and *Clear History…* (§B.1.4) does not list recent Move To/Copy To/Extract To destinations. OPS-019 assumes both; add the store row and the history item.
   *(Resolved by D-39/D-40: Paste = „Einsetzen“, Preview pane = „Vorschaubereich“.)*

5. **File Conflicts dialog, rows with no check box.** OPS-060 follows the Windows rule "neither box = skip"; A11Y-G014 proposes disabling Continue until every row has a check. Decide one rule (this section keeps Windows semantics and exposes the skip in the live summary).
6. **`ExplorerError` cases.** Plan §4.6 lists no cases for the error classes this area needs (`readFailed`, `corrupt`, `writeFailed`, `deviceError`, `deviceGone`, `deviceNotReady`, `networkLost`, `sourceChanged`, `tooManyOpenFiles`, `fileInUse`, `privacyDenied`, `protectedBySystem`, `fileTooLarge`, `trashUnavailable`, `cloudProvider(code)`, `specialFile`). They must be added to `ExplorerError` (preferred) or carried as a classification next to `underlying`.
7. **Synthesized key events and text checking.** OPS-G004 requires real key events for autocorrection and capitalization; the plan's E2E tests send events through `NSApp.sendEvent`. If those events do not trigger `NSSpellChecker`'s automatic corrections, a UI-test target (XCUITest) is needed for this one suite; plan §9 has none.
8. **Descriptor budget placement.** `DescriptorBudget` is placed in ExplorerCore (pure accounting, limit injected) because watchers (ExplorerFileSystem), the engine (ExplorerOperations), previews and archives all need it and service packages cannot import each other (§4.1 rule 3). §4.2 does not list it; add it to the Core responsibilities.
9. **New-menu built-ins.** The research proposed "Contact" (.vcf), "Markdown Document" (.md) and a PNG "Image"; Appendix A's New menu lists Bitmap Image, Compressed (zipped) Folder, Rich Text Document and Text Document only. OPS-096 creates a valid BMP for "Bitmap Image" and leaves Contact/Markdown to user templates; confirm or add catalog entries.
10. **⎋ cancels a pending cut** (Appendix A §3.1) deviates from Windows, where Esc keeps the cut; the research had it as an off-by-default option. Kept per the catalog; the user guide documents it.
11. **Logging category.** The research used `fileops` and `fd-budget`; plan §4.7 fixes the categories, so this section uses `ops` and `app`.
12. **Chrome drop targets are now cross-references.** OPS-027, OPS-028 and OPS-029 point to NAV-019, PANE-026 and TAB-029. Other files still need follow-ups. `check/04-ops.md` keeps full DoD blocks for the three IDs; turn them into "→ see" lines and move the checks that are unique to them (a drag-expanded node collapses after the drop, a folder dropped between pins is pinned) into PANE-027/PANE-028. TAB-029 cites "OPS-029, OPS-022" for the normal rules, which is now circular; it should cite OPS-022, OPS-023. CMD-407 (`07-menus.md`, `check/07-menus.md`) and row K7 of `10-a11y.md` could point to the owners directly. PANE-026 does not say whether mounted network-share nodes accept drops (the old OPS-028 accepted them) and does not mention tag rows (MAC-G021); confirm both there.
13. **Recents.** This section follows NAV-076, PANE-046 and `check/01-nav.md` (NAV-001): there is no Recents location, and `go.recents` opens Home with the Recent section focused. DEV-114 still describes Recents as a location of its own, and "Recents" still appears as a location in TAB-029 ("Tabs on … Recents … reject drops"), `check/04-ops.md` (OPS-039: "Drops onto … Recents are refused") and `check/08-devices.md` (DEV-114: "⇧⌘F opens Recents"). Align them.
14. **⌃⇥ in the rename field.** OPS-085 now says that ⌃⇥ / ⌃⇧⇥ commit the rename through `tab.next` / `tab.previous` (TAB-013). Appendix A §3.2 (the row "`⌥↩`, `⌃↩`, `⌥⇥`, `⌃⇥` inside the field"), `07-menus.md` (MENUS-G9: "`⌥↩`, `⌃↩`, `⌥⇥` and `⌃⇥` inside it insert nothing") and `check/04-ops.md` (OPS-085) still list ⌃⇥ as rejected.
