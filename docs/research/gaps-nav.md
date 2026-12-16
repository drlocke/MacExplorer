# Research gaps: Navigation (area prefix NAV-G)

This file adds the navigation features that a completeness review found missing from `nav.md`. It covers four gaps: how names that contain `/` or `:` appear on every surface (NAV-GAP-1); what happens to spring-loaded navigation when a drag is cancelled, and how spring hops enter the history (NAV-GAP-2); write-only "Drop Box" folders and traverse-only folders (NAV-GAP-3); and Windows' "Start Navigation" click sound (NAV-GAP-4). The format follows `nav.md`. IDs use the prefix `NAV-G` in blocks of ten per gap (G001–G007, G010–G014, G020–G026, G030), so they cannot collide with `NAV-001`…`NAV-174`. Each entry records a decision where Windows and Finder differ, because the plan needs one rule and not two options.

**How facts were checked**

- **(probed)** means the behaviour was reproduced on this machine: macOS 27.0 (build 26A428), Swift 6.3.3 command-line probes on APFS, plus a temporary exFAT disk image mounted with `hdiutil attach -nobrowse -mountpoint`. All fixtures were deleted afterwards.
- **(verified)** means it was read from a primary source: Finder's own string tables (`/System/Library/CoreServices/Finder.app/Contents/Resources/{en,de}.lproj/LocalizableMerged.strings`), `SystemFolderLocalizations`, the UTType declarations in `CoreTypes.bundle`, the AppKit and AudioToolbox SDK headers, or Microsoft Learn.
- **(unverified)** means neither was possible in this pass. The web-search budget of this session ran out, so some Windows details rest on prior knowledge. Treat these as design input and check them on a clean Windows 11 24H2/25H2 install.
- Conventions as in `nav.md`: "Win:" is the Windows shortcut and "Mac:" the proposed binding. P0 = core, must be perfect; P1 = standard; P2 = extended or rare.

**Index**

| ID | Feature | Gap | Prio | Feasibility |
|---|---|---|---|---|
| NAV-G001 | One display/POSIX name rule (`FileNameCodec`) | 1 | P0 | full |
| NAV-G002 | Name surfaces use the display form (`/`) | 1 | P0 | full |
| NAV-G003 | Path surfaces use the POSIX form (`:`) | 1 | P0 | full |
| NAV-G004 | Typed paths and AutoSuggest with colon names | 1 | P0 | full |
| NAV-G005 | Rename and new-name rules for `/` and `:` (revises OPS-086) | 1 | P0 | full |
| NAV-G006 | Search, type-ahead and hit highlighting with colon names | 1 | P1 | full |
| NAV-G007 | Colon-name fixture suite and cross-surface tests | 1 | P0 | full |
| NAV-G010 | Spring session: revert on cancel, stay on drop | 2 | P0 | full |
| NAV-G011 | History for spring navigation (one entry or none) | 2 | P0 | full |
| NAV-G012 | Leaving the window, other tabs, other windows, sidebar expansion | 2 | P1 | full |
| NAV-G013 | Spring-loaded Back, Forward and Up buttons | 2 | P2 | full |
| NAV-G014 | Spring targets, triggers and defaults (reconciliation) | 2 | P1 | full |
| NAV-G020 | Folder access classification (r/w/x matrix) | 3 | P0 | full |
| NAV-G021 | Drop-box and no-access icon badges | 3 | P1 | full |
| NAV-G022 | Warning before putting items into a drop box | 3 | P1 | full |
| NAV-G023 | Permission empty state instead of an error loop | 3 | P0 | full |
| NAV-G024 | Typed paths through traverse-only folders | 3 | P1 | full |
| NAV-G025 | File operations into write-only folders | 3 | P1 | full |
| NAV-G026 | List-only folders (read without search) | 3 | P2 | partial |
| NAV-G030 | "Start Navigation" click sound (optional parity) | 4 | P2 | full |

---

### 1. Slash and colon in names (NAV-GAP-1)

#### NAV-G001 — One display/POSIX name rule (`FileNameCodec`)
- **Windows:** No equivalent. On Windows, NTFS, FAT and exFAT forbid both `/` and `:` in names (`:` separates NTFS alternate data streams), so Explorer never needs a mapping. It rejects both characters on rename (OPS-086).
- **Shortcut:** none.
- **Mac:** The POSIX layer forbids `/` because it is the path separator. The HFS heritage forbids `:` in user-facing names. macOS bridges the two by showing an on-disk `:` as `/` in user-facing names. Probed on APFS with a file stored as `AC:DC.txt`:
  - `URLResourceValues.name` returns `AC:DC.txt`.
  - `URLResourceValues.localizedName`, `FileManager.displayName(atPath:)` and the last element of `FileManager.componentsToDisplay(forPath:)` all return `AC/DC.txt`.
  - `NSPathControl` item titles show `Q1/Q2 Folder` and `in/side.md`.
  - Foundation error messages use the display form: "The file “AC/DC.txt” couldn’t be opened."
  - The same mapping appears on exFAT (probed on a disk image).

  **Rule for MacExplorer.** One pure, `Sendable` value type with no I/O: `FileNameCodec`.
  1. `display(fromPOSIX:)` replaces every `:` with `/`, and `posix(fromDisplay:)` replaces every `/` with `:`. On a single name component the two are exact inverses. A display name never contains `:`, and a POSIX component never contains `/`.
  2. **Any single name shown to the user is in display form.** Any **path string** is in **POSIX form**: text the user can type, copy or paste as a path, or any string with separators. A **display path**, which joins names for reading only, puts ` › ` between display-form names and never `/`.
  3. Every name that comes from the UI is in display space. That covers the rename field, the New Folder name, batch-rename output, "keep both" conflict names and the Properties name field. Each goes through `posix(fromDisplay:)` before a URL is built. **Never** pass a display name to `URL.appending(component:)`, `appendingPathComponent(_:)` or `URLResourceValues.name`. Probed: `appending(component: "AC/DC.txt")` produced the nested path `…/AC/DC.txt`. `setResourceValues` with `name = "X/Y.txt"` failed with a misleading `NSFileNoSuchFileError` (Code 4, "The file “rename-me.txt” doesn’t exist.").
  4. `localizedName` also hides extensions the way Finder does (probed: `Notes: v2.rtf` with the hidden-extension flag gives `localizedName` = `Notes/ v2`), and it localises system folders and apps. So the base display name is `codec.display(name)`. `localizedName` is used only when it differs from that for a reason other than the extension: localised system folders, `.localized` bundles and app names. Extension visibility is decided by VIEW-084, never by Finder's per-file flag.
  5. Localised folder names follow the **app bundle's** resolved localisation, not only the system language. Probed: a command-line tool without an `.lproj` got "Applications" and "Public" on a `de-DE` system. MacExplorer must ship `de.lproj` for "Programme" and "Öffentlich" to appear.
- **Design:** Invisible to users. It makes `AC/DC` look the same in MacExplorer, Finder, the open and save panels and the proxy-icon path menu.
- **Feasibility:** full.
- **Priority:** P0. A wrong conversion renames an item into a nested path, or the rename fails.

#### NAV-G002 — Name surfaces use the display form (`/`)
- **Windows:** Not applicable, because Windows names never contain `/` or `:`. Explorer shows display names everywhere (NAV-003).
- **Shortcut:** none.
- **Mac:** These surfaces always use the codec's display form:
  - breadcrumb segment labels and their accessibility labels (NAV-010)
  - chevron-menu items (NAV-012)
  - navigation-pane labels
  - the Name column and the name line in Icons, Tiles and Content views
  - tab titles and the window title in folder-name mode (NAV-110)
  - Undo and Redo menu titles ("Undo Rename “AC/DC.txt”")
  - alert and conflict-dialog texts
  - the title in the Preview pane and Quick Look
  - the Properties title and name field
  - AutoSuggest row labels (NAV-G004)
  - VoiceOver descriptions: the system reads "AC slash DC"

  Probed: `NSWindow.setTitleWithRepresentedFilename(_:)` builds "Q1:Q2 Folder — /private/…" from the **POSIX** name. Do not use it. Set `title` from the codec, and set `representedURL` for the proxy icon (NAV-113). The proxy icon's ⌘-click path menu is drawn by the system and shows display names, which matches the `NSPathControl` probe.

  Sort and group by the display string (`localizedStandardCompare`). The probed order `AC-DC`, `AC:DC`, `AC/DC`, `ACDC` shows that `:` and `/` sort next to each other, so sorting the display string keeps the order the user sees. Edge case: an item whose POSIX name is exactly `:` shows as `/`. There is no ambiguity with the root, because the root segment shows the volume name ("Macintosh HD", NAV-002). The item's tooltip shows its POSIX path.
- **Design:** Matches Finder's Name column and path bar.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G003 — Path surfaces use the POSIX form (`:`)
- **Windows:** "Copy as path" (Ctrl+Shift+C) and "Copy address as text" copy the parsing path (NAV-018). The title bar shows the parsing path when "Display the full path in the title bar" is on.
- **Shortcut:** Win: Ctrl+Shift+C. Mac: ⌥⌘C (NAV-018).
- **Mac:** These surfaces always use `url.path(percentEncoded: false)`, so the colon stays:
  - edit-mode text (NAV-031)
  - Copy as Path (NAV-018)
  - Copy Address and Copy Address as Text
  - the full-path title mode (NAV-110)
  - the tab tooltip (NAV-111)
  - the "Location" field in Properties
  - Open in Terminal (NAV-077)
  - dragging an item into a text field
  - the dimmed path column in AutoSuggest
  - the "Folder path" column in search results
  - log messages

  Example: Copy as Path on `in:side.md` gives `"/Users/me/Q1:Q2 Folder/in:side.md"`. Finder's "Copy … as Pathname" is believed to produce the same POSIX string (unverified).

  Probed: `NSPasteboard.writeObjects([url as NSURL])` writes `public.file-url`, `NSFilenamesPboardType` and URL types but **no** plain-text type (`string(forType: .string)` returned `nil`). Copy Address must therefore add the POSIX string explicitly. NAV-018's remark that `writeObjects` also writes a string should be corrected.

  HFS-style paths (AppleScript) invert the mapping. Probed: `CFURLCopyFileSystemPath(url, .cfurlhfsPathStyle)` returns `Macintosh HD:private:…:Q1/Q2 Folder`. This matters only if an "HFS path" copy option is ever added.
- **Design:** Only the POSIX form is lossless and can be pasted into Terminal. A display `/` inside a path would be ambiguous (`/Music/AC/DC` could also mean the folder `DC` inside `AC`). So in full-path mode the title reads `/Users/me/Music/AC:DC` while the breadcrumb reads `… › Music › AC/DC`. The help documentation explains this in one sentence: "In paths, a colon stands for a slash in a name."
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G004 — Typed paths and AutoSuggest with colon names
- **Windows:** Both `\` and `/` separate path components in the address bar (NAV-033). Names cannot contain `:`, so `C:` is always a drive.
- **Shortcut:** none.
- **Mac:** **A typed `/` is always a separator.** `:` is an ordinary character inside a component. So `~/Music/AC:DC` opens the folder that the breadcrumb shows as `AC/DC`, the same as Finder's Go to Folder and Terminal. Related rules:
  - NAV-051, step 3: `word:` counts as a scheme only if `word` is on the known-scheme list (`smb`, `afp`, `nfs`, `ftp`, `sftp`, `http`, `https`, `file`, `vnc`, `shell`, `search-ms`, `x-apple-…`). Inputs such as `AC:DC` or `12:30 Notes` fall through to path resolution. A `./` prefix forces a relative path when a child has a scheme-like name (`./shell:old`).
  - NAV-053, the optional drive-letter mode: only `^[A-Za-z]:[\\/]` or a bare `^[A-Za-z]:$` is read as a drive letter, and only while that option is on. Otherwise `C:` is a relative name.
  - AutoSuggest (NAV-060) matches the typed partial component against POSIX names, and against localised names as in NAV-041. Each row shows the **display** name as its label and the POSIX path in the dimmed path column. Accepting a row inserts the **POSIX** component (`Q1:Q2 Folder/`).
  - Can't-find fallback: when resolution fails, test the input again as one relative component with `/` converted to `:`. If such a child exists (typically because the user pasted the display name `AC/DC`), the NAV-052 sheet offers a "Go to “AC/DC”" button. It never navigates silently, so the separator rule stays absolute.
  - True-case matching (NAV-004) is unaffected, because `:` has no case.
- **Design:** The edit field is a path field and follows the path-string rule from NAV-G001.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G005 — Rename and new-name rules for `/` and `:` (revises OPS-086)
- **Windows:** Explorer rejects `\ / : * ? " < > |` on each keystroke. It beeps and shows the balloon "A file name can't contain any of the following characters:" (OPS-086).
- **Finder:** On Mac volumes Finder accepts `/` in names and stores it as `:`, and it refuses `:`. The refusal texts in Finder's string table (verified):
  - RN31 "The name “^0” can’t be used." (DE: „Der Name „^0“ kann nicht verwendet werden.“)
  - RN32 "Try using a name with fewer characters, or with no punctuation marks." (DE: „Versuche einen Namen mit weniger Zeichen oder ohne Satzzeichen.“)
  
  Whether Finder refuses on the keystroke or when the rename is committed is unverified; commit is more likely.
- **Shortcut:** none.
- **Mac: decision.** This replaces OPS-086's "reject `/`" for Mac volumes:
  1. **APFS and HFS+ destinations** (`URLResourceValues.volumeTypeName` is `apfs` or `hfs`): `/` is **allowed** and stored as `:`. `:` is **rejected** on each keystroke through the OPS-086 mechanism (beep plus a transient popover). Popover text EN: "A file name can’t contain a colon (:)." DE: „Ein Dateiname darf keinen Doppelpunkt (:) enthalten.“ Pasted text has its `:` stripped, with the same popover (OPS-086 already strips).
  2. **FAT, exFAT, NTFS, SMB, WebDAV and other non-Mac volumes** (OPS-073): reject the full Windows set, including `/` and `:`, so the files stay valid on Windows. Probed: the macOS exFAT driver **accepted** `:` `\` `*` `?` `"` `<` `|` without an error. This validation must be done by MacExplorer, because the driver will not refuse these names. OPS-073's assumption that exFAT returns `EINVAL`/`EILSEQ` needs correcting. How the driver encodes them on disk, and how Windows then shows them, is unverified.
  3. Optional setting "Use Windows file-name rules on all volumes", default off. It rejects the full Windows set everywhere, for people who share files with Windows users.
  4. Generated names are built in display space: batch rename, templates, dates such as `12:30`, "New folder (2)", "- Copy". If a generated display name contains `:`, it is refused with an RN31/RN32-style alert and is never converted silently.
  5. Rationale: users meet Finder-created names such as `AC/DC` or `2025/26 Budget`. If `/` were refused, such names could not be typed back after a rename.

  Implementation: `control(_:textView:shouldChangeTextIn:replacementString:)` with a per-volume `NameRules` value derived from `volumeTypeName`, `volumeLocalizedFormatDescription` and `statfs.f_fstypename`. The result goes through `codec.posix(fromDisplay:)` and then the file-operation engine's rename (`FileManager.moveItem(at:to:)`). The rename is a no-op when the POSIX name is unchanged. The 255-byte limit (OPS-057) is checked on the POSIX UTF-8 form; `:` and `/` are one byte each, so the length is unchanged.
- **Design:** The popover lists only the characters that are invalid on that volume.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G006 — Search, type-ahead and hit highlighting with colon names
- **Windows:** Not applicable (no such names).
- **Shortcut:** none.
- **Mac:**
  - **Spotlight stores POSIX names.** Probed with `mdls`: `kMDItemFSName` = `AC:DC.txt` **and** `kMDItemDisplayName` = `AC:DC.txt`, so neither is mapped. A query term typed in display space (`AC/DC`) is converted with `posix(fromDisplay:)` before it goes into a `kMDItemFSName` or `kMDItemDisplayName` predicate. Result names are always derived from the result URL through the codec, never from raw `kMDItemDisplayName`. `search.md` (around line 418) describes `kMDItemDisplayName` as the display name. That holds for localisation and extensions but not for `:`.
  - The crawler used for unindexed locations matches display-space names directly.
  - **Search-box syntax:** `word:` is an AQS property operator only when `word` is a known property keyword (the EN and DE lists in the SRCH area). Any other `:` inside a term is read as `/` for name matching, so `AC/DC` and `AC:DC` both find the file. How Windows treats `unknown:value` tokens is unverified.
  - **Hit highlighting** (SRCH-024): compute ranges on the exact displayed string, after NFC normalisation, and never on the POSIX name. The highlight then covers "AC/DC" in "AC/DC.txt".
  - **Type-ahead find** (NAV-093) matches display names. A typed `:` is treated as `/`, because display names never contain `:`, so both "AC:" and "AC/" select `AC/DC.txt`.
- **Design:** Users type what they see, and pasted POSIX names still match.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G007 — Colon-name fixture suite and cross-surface tests
- **Windows:** Not applicable.
- **Shortcut:** none.
- **Mac:** A shared test fixture builder creates this tree in a temporary APFS directory:
  - `AC:DC.txt`
  - `Q1:Q2 Folder/in:side.md` and `Q1:Q2 Folder/deeper:x/`
  - `:leading.txt`, `trailing:`, `a::b.txt`, and a file named only `:`
  - `12:30 Meeting.md`, `Ratio 16:9.png`
  - `Reports: 2025/Summary: Final.pdf`
  - `Notes: v2.rtf` with `hasHiddenExtension = true`
  - `Café:Menü.txt`, once in NFC and once in NFD

  For the rules that depend on the volume, it adds an exFAT image: `hdiutil create -size 8m -fs ExFAT -layout NONE`, attached with `-nobrowse -mountpoint <tmp>`. Both steps worked without admin rights in the probe. Creating a FAT32 image was refused inside the sandbox ("Operation not permitted"), so use exFAT in CI.

  Assertions (unit tests plus XCUITest):

  | Surface | Expected |
  |---|---|
  | Name column, breadcrumb, tab title, window title | `AC/DC.txt`, `Q1/Q2 Folder`, and `/` for the item named `:` |
  | Full-path title, tab tooltip, edit mode | `/…/Q1:Q2 Folder` |
  | Copy as Path | `"/…/Q1:Q2 Folder/in:side.md"`, and the pasteboard has a `.string` |
  | Typed `…/Q1:Q2 Folder` | navigates |
  | Typed `…/Q1/Q2 Folder` | can't-find sheet with a "Go to “Q1/Q2 Folder”" button |
  | AutoSuggest after `…/Q1` | row label `Q1/Q2 Folder`; accepting inserts `Q1:Q2 Folder/` |
  | Rename `AC/DC.txt` to `AC/DC Live.txt` (APFS) | on disk `AC:DC Live.txt` |
  | Typing `:` in the rename field (APFS) | rejected, colon popover |
  | Typing `/` in the rename field (exFAT) | rejected, Windows-set popover |
  | Copy conflict, Keep both | on disk `AC:DC - Copy.txt`, shown `AC/DC - Copy.txt` |
  | Search `AC/DC` and search `AC:DC` | both find `AC/DC.txt`; highlight range 0..<5 of the display string |
  | Type-ahead `AC:` | selects `AC/DC.txt` |
  | Sorting | display-string order |
  | Codec property test | for random names containing `:` and `/`, `posix(display(x)) == x` and `display(posix(y)) == y` |

  A lint rule, or a unit test over the source tree, flags calls to `appending(component:)` or `appendingPathComponent` whose argument does not come from the codec.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

---

### 2. Spring-loaded navigation and cancelled drags (NAV-GAP-2)

#### NAV-G010 — Spring session: revert on cancel, stay on drop
- **Windows:** Explorer does not navigate on hover, in the content area or on breadcrumb segments. The only hover effects during a drag are switching tabs (TAB-029) and expanding navigation-pane nodes (PANE-027). After a drag cancelled with Esc, the switched tab and the expanded nodes are believed to stay as they are (unverified). Windows has nothing to revert, so the rule below is a Mac design decision.
- **Finder:** A spring-loaded folder opens in the same window. When the drag is cancelled or leaves the window, the window returns to the folder it started in. After a drop, the window stays where the drop happened. This is common Finder behaviour that Apple does not document; verify it on macOS 26/27.
- **Shortcut:** Esc cancels the drag (AppKit handles this; it works only when MacExplorer is the drag source, because keys go to the source app).
- **Mac:** AppKit support (verified in `NSDragging.h` and `NSOutlineView.h`):
  - `NSSpringLoadingDestination.draggingEnded(_:)` is documented as "The drag & drop operation has ended. Un-spring if needed."
  - `NSOutlineView.shouldCollapseAutoExpandedItems(forDeposited:)` puts auto-expanded rows back, and "exiting the view will be treated the same as a failed drop."
  - `NSDraggingInfo.resetSpringLoading()` restarts the hover timer when the pointer moves between distinct regions of one destination.

  **Rule:**
  - A **spring session** starts at the first spring activation in a window and ends when the drag ends.
  - **Stay on drop:** when any destination in the window accepts the drop (`performDragOperation` returns `true`), the tab that received it keeps its sprung location, which is then committed (NAV-G011).
  - **Revert in every other case:**
    - Esc
    - release over a target that refused the drop: `validateDrop` returned `[]`, the pointer was over the dragged item itself, or the folder is read-only or has no access
    - release outside the window or in another app
    - the drag ends while outside the window
    - the window closes during the drag

    Revert restores each touched tab's location and its NAV-081 view state (selection, including the dragged items, plus focus and scroll position), the originally selected tab, and the sidebar's auto-expanded nodes.
  - A drop that is accepted but whose file operation later fails, or is cancelled in the conflict dialog, still counts as a drop. The window stays, and the error is shown in the sprung location.

  **Implementation:** `SpringSessionCoordinator`, `@MainActor`, one per window. It detects the end of the drag in three ways:
  1. Drags that MacExplorer started: `NSDraggingSource.draggingSession(_:endedAt:operation:)`, where `operation == []` means no drop.
  2. Any drag: `performDragOperation` in any destination of the window records `dropTab`. `draggingExited`, `concludeDragOperation` and `draggingEnded` also report to the coordinator.
  3. Safety net for drags from other apps that end outside the window: a `Timer` scheduled in the `.common` run-loop modes, so it also fires during drag tracking, checks `NSEvent.pressedMouseButtons == 0` every 100 ms while a session is active.

  The dragging source must stay alive after its folder is replaced on screen. Make the tab's view controller the `NSDraggingSource`, not the list view that is swapped out. Apply the revert with no animation, or with a 150 ms cross-fade unless Reduce Motion is on.
- **Design:** No extra UI. The revert happens silently, so a cancelled drag leaves no trace.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G011 — History for spring navigation (one entry or none)
- **Windows:** Not applicable, because Explorer has no spring navigation. A hover-switched tab adds no history, since each tab has its own history (NAV-080).
- **Shortcut:** none.
- **Mac:** Spring hops are **provisional**. They are four more pure functions on the `NavigationHistory` value type (NAV-080): `beginProvisional()`, `provisionalNavigate(to:)`, `commitProvisional()` and `rollbackProvisional()`.
  - **Reverted:** no entry. The Back and Forward stacks are untouched.
  - **Committed:** **exactly one entry**. The origin, with its view state, is pushed onto Back; Forward is cleared; the current entry becomes the final location. Intermediate hops are dropped. Example: after springing A → B → B/C and dropping in B/C, Back goes to A and Up goes to B.
  - **Committed, but the final location is the origin** (the user sprang away and back): no entry.
  - A chain made only of spring-loaded Back or Forward hops (NAV-G013) commits as the equivalent `goBack(n)` or `goForward(n)` and keeps the Forward stack. Any other kind of hop in the chain turns the commit into a single push.
  - Recent locations (NAV-074), frequent folders (NAV-142) and the Dock jump list (NAV-140) record only the committed final location, once.
  - Provisional hops play no navigation sound (NAV-G030).
- **Design:** Pressing Back after a spring-and-drop returns to where the drag began, which is what users expect.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G012 — Leaving the window, other tabs, other windows, sidebar expansion
- **Windows:** Hover over a tab switches to it (TAB-029), and hover over a navigation-pane node expands it (PANE-027). Whether either is undone on cancel is unverified.
- **Shortcut:** none.
- **Mac:**
  - **Leaving the window:** start a grace timer equal to the system spring-loading delay, `UserDefaults.standard.double(forKey: "com.apple.springing.delay")`. It was 0.5 s on the test machine (probed); fall back to 0.5 s. If the drag has not re-entered when the timer fires, revert. If it re-enters later, the session continues with the same origin. A drag that ends while outside the window reverts immediately.
  - **Another MacExplorer window:** it runs its own session. The first window reverts when its grace timer fires.
  - **Tabs:** a spring onto a tab (TAB-029) selects that tab provisionally. Only the tab that receives the drop commits. Every other touched tab reverts to its origin, and the drop tab stays selected. On a full revert, the originally selected tab is selected again.
  - **Navigation pane:** override `shouldCollapseAutoExpandedItems(forDeposited:)` to return `!deposited`. After a drop, nodes that opened during the drag stay open and show where the items went, which is Windows-like. After a cancel they collapse. PANE-027 currently keeps the AppKit default (always collapse) and should adopt this rule.
  - **Spring never opens new tabs or windows.** Finder opens temporary windows only for Desktop icons, and MacExplorer does not own the Desktop.
- **Design:** Brushing past the window edge does not undo the user's hops.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G013 — Spring-loaded Back, Forward and Up buttons (Mac extension)
- **Windows:** None.
- **Finder:** Whether the toolbar Back button springs is unverified.
- **Shortcut:** none. The trigger is a hover or a Force Click during a drag.
- **Mac:** Set `NSButton.isSpringLoaded = true` on the Back, Forward and Up toolbar buttons, or `NSSegmentedControl.isSpringLoaded` if Back and Forward are a segmented control. The header says it "sends action on deep-press or extended hover while dragging", available since macOS 10.10.3 (verified). During a spring session the action becomes a provisional hop (`.back`, `.forward` or `.up`, NAV-G011). A button does not spring when its target is not a valid spring target (NAV-G014), for example a Back entry that is the Trash or a search.
- **Design:** Lets users back out of a wrong hop without cancelling the drag.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-G014 — Spring targets, triggers and defaults (reconciliation)
- **Windows:** Only hover-to-switch tabs and hover-to-expand navigation-pane nodes.
- **Shortcut:** Mac: Space during MacExplorer's own drags springs at once (Finder habit). Key events go to the drag's source app, so Space cannot work for drags from other apps. Whether AppKit delivers Space during its drag-tracking loop needs verifying.
- **Mac:** This entry reconciles NAV-019, OPS-026, OPS-027, VIEW-145, TAB-029, PANE-027 and CMD-406, which currently disagree on defaults.
  - **Global gate:** the system setting `com.apple.springing.enabled` (1 on the test machine, probed), found in System Settings › Accessibility › Pointer Control, and the delay `com.apple.springing.delay`. When the system setting is off, nothing springs on hover. Force Click still works wherever a destination returns `.enabled` ("via Force Click release and hover timeout depending on user preferences", `NSDragging.h`).
  - **Defaults:**
    - On (Windows parity): hover-to-switch tabs (TAB-029) and hover-to-expand navigation-pane nodes (PANE-027).
    - One app setting, "Open folders while dragging (spring-loading)", **default off** (Windows parity): hover over breadcrumb segments, navigation-pane items or folder items navigates the tab. This matches OPS-026, OPS-027 and VIEW-145. NAV-019's phrase "expected on the Mac" should become "optional".
  - **Valid spring targets:** file-system folders and volumes, aliases and symlinks that point to folders, This Mac, Quick Access pins, and network shares that are already mounted.
  - **Not spring targets:**
    - the Trash (it accepts drops only)
    - Recents, Gallery and search results
    - packages (apps accept drops but never spring)
    - unmounted network items (never mount during a drag)
    - write-only and no-access folders (NAV-G020), which have nothing to show. A drop onto a write-only folder is still allowed, with the NAV-G022 warning.
  - **Rows and items:** inside `NSTableView` and `NSCollectionView`, the view itself is the destination. Call `draggingInfo.resetSpringLoading()` whenever the hovered row or item changes, so every folder gets its own full delay.
- **Design:** One setting instead of four contradictory defaults.
- **Feasibility:** full.
- **Priority:** P1.

---

### 3. Write-only and traverse-only folders (NAV-GAP-3)

#### NAV-G020 — Folder access classification (r/w/x matrix)
- **Windows:** NTFS has separate rights for "List folder / read data", "Traverse folder / execute file" and "Create files / write data". The user right "Bypass traverse checking" (`SeChangeNotifyPrivilege`) is granted to Everyone on client computers by default. So Windows does not check Traverse on intermediate folders. Microsoft Learn (verified): "It only allows the user to traverse folders to access permitted files or subfolders." Explorer has no drop-box concept. Opening a folder without List permission shows the NAV-151 dialogs.
- **Shortcut:** none.
- **Mac:** macOS always checks search permission (x) on every ancestor, and nothing bypasses it. MacExplorer classifies each directory for the current user with `URLResourceValues.isReadable`, `isWritable` and `isExecutable`. These are based on the effective user and include ACLs, and are prefetched in the enumeration keys for directories only.

  | Read | Write | Search | Class | Probed behaviour |
  |---|---|---|---|---|
  | yes | any | yes | normal or read-only | Lists normally; a read-only folder gets no badge |
  | no | yes | yes | **write-only (drop box)** | `contentsOfDirectory` fails: NSCocoaErrorDomain 257, POSIX 13 ("…because you don’t have permission to view it."). Creating files and copying folders into it works, and `fileExists` on a known child name works |
  | no | no | yes | **traverse-only** | Listing fails with 257/13. Known children still resolve through `realpath`, `stat` and `resourceValues` |
  | no | any | no | **no access** | Everything fails with `EACCES` |
  | yes | any | no | **list-only** | FileManager listing fails (257/13), but `opendir`/`readdir` return the names; `stat` of a child fails with `EACCES` (NAV-G026) |

  The probe folders used the modes `d-wx------`, `d--x------`, `d---------` and `dr--------`. The real `~/Public/Drop Box` is `drwx-wx-wx+`, with the ACL entries `group:everyone deny delete` and an owner entry carrying `file_inherit,directory_inherit` (probed). It is write-only for everyone except its owner.

  Keep `EACCES` (POSIX or ACL, handled here) apart from `EPERM` (TCC privacy or SIP, handled in NAV-151).
- **Design:** The class drives the icon badge (G021), the drop warning (G022), the empty state (G023), spring eligibility (G014), the status bar text and the Properties permission summary.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G021 — Drop-box and no-access icon badges
- **Windows:** No such badges. Windows 7 is believed to have shown a padlock overlay on private folders, which later versions dropped (unverified).
- **Shortcut:** none.
- **Mac:** Probed with `NSWorkspace.shared.icon(forFile:)`:

  | Folder | Icon |
  |---|---|
  | write-only | folder with a badge in the lower right: a blue down arrow in a white circle |
  | traverse-only and no-access | red "minus" (no entry) badge |
  | read-only and list-only | no badge |
  | the owner's own `~/Public/Drop Box` | plain folder |

  On this build the write-only composite showed a stray generic-document glyph over the folder at every size. Icon caches keyed by UTType would also drop per-item badges. So MacExplorer draws the badges itself:
  - Write-only: the base folder icon plus SF Symbol `arrow.down.circle.fill`. That is the badge symbol CoreTypes declares for the type `com.apple.drop-folder` (OSType `dbox`, verified in `CoreTypes.bundle/Contents/Info.plist`).
  - Traverse-only and no-access: `minus.circle.fill` in `systemRed`.
  - A drop box pinned in the navigation pane uses the template symbol `tray.and.arrow.down`, the declared `UTTypeSymbolName` of `com.apple.drop-folder`.
  - The icon cache key is (content type, custom-icon identity, access class).
  - Draw badges at all sizes; use the small variant at 16 pt.

  Accessibility: append "Drop box" / „Briefkasten“ (Finder key AXNODE2, verified) or "No access" to the item's accessibility description.

  Properties permission summary, from Finder's strings (verified): write-only shows "You can only write (Drop Box)" / „Du kannst nur schreiben (Briefkasten)“ (IN_S9); no access shows "You have no access" / „Du hast keinen Zugriff“ (IN_S12).
- **Design:** Same meaning as Finder's badges, and correct at every size.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G022 — Warning before putting items into a drop box
- **Windows:** No warning; Explorer is believed to copy without asking (unverified).
- **Finder:** Finder's string table has the text (key NE55, verified):
  - EN: "You can put items into “^0”, but you won’t be able to see them. Do you want to continue?"
  - DE: „Du kannst Objekte in „^0“ ablegen, aber du wirst sie nicht sehen können. Möchtest du fortfahren?“
  
  The comma sits **outside** the closing quotation mark; the wording given in the gap list had it inside. `^0` is the folder's display name. On German systems, "Drop Box" is localised to „Briefkasten“ (`SystemFolderLocalizations/de.lproj`, verified). Finder's button labels are unverified; they are probably Cancel and OK.
- **Shortcut:** Return = OK, Esc = Cancel.
- **Mac:**
  - **Triggers:** any operation whose destination is write-only for the current user:
    - dropping on a folder item, a breadcrumb segment, a navigation-pane node or a tab
    - dropping on the drop-box empty state (G023)
    - Paste (⌘V) and "Paste into folder" from the context menu
    - moving with ⌥⌘V
    - a Copy to or Move to destination
    - file promises from other apps

    The warning appears once per operation, not once per item. It does not appear for the owner, because the folder is not write-only for them.
  - **Alert:** `NSAlert` with `alertStyle = .warning`, `messageText` = the sentence above, and the buttons "OK" (default) and "Cancel".
  - **Drops:** show the alert modally (`runModal()`) inside `performDragOperation`, so that Cancel returns `false`. The source app then sees no operation and the drag image slides back. Verify on macOS 26/27 that a modal alert inside `performDragOperation` behaves. Fallback: accept the drop as a copy, show a sheet, and start the operation only after OK.
  - **Paste and Copy to / Move to:** show a sheet on the window.
  - **Suppression:** none by default (Finder parity). An optional setting "Don’t warn before putting items into drop boxes" is P2.
  - **German style:** Finder uses informal „du“, Windows uses formal „Sie“. The app must pick one for all strings. The recommendation is „du“, to match the macOS system dialogs shown next to the app. NAV-052's suggested „Überprüfen Sie …“ then needs aligning.
- **Design:** A Mac user knows this alert from Finder, and it protects Windows users who have never met a drop box.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G023 — Permission empty state instead of an error loop
- **Windows:** Opening a folder without List permission shows the modal "You don't currently have permission to access this folder." dialog every time (NAV-151).
- **Finder:** Finder refuses to open the folder and shows (key NE57, verified) "The folder “^0” can’t be opened because you don’t have permission to see its contents." DE: „Der Ordner „^0“ kann nicht geöffnet werden, da du nicht die erforderlichen Zugriffsrechte zum Anzeigen des Objektinhalts hast.“
- **Shortcut:** ⌘R / F5 re-checks access. Back / ⌘[ and the Get Info key work as usual.
- **Mac: decision.** Navigating into a write-only, traverse-only or no-access folder **succeeds**: it adds a history entry and updates the breadcrumb and the title. The content area then shows a **non-modal placeholder**. Navigating into these classes never shows an alert. That way Back/Forward, Refresh, state restoration, file-system events and repeated double-clicks cannot start an alert loop.

  | Class | Title (EN) | Body (EN) | Buttons |
  |---|---|---|---|
  | write-only | You can put items into “Drop Box”, but you can’t see them. | Drop or paste items here to put them into this folder. | Get Info, Go Back |
  | traverse-only | You don’t have permission to see the contents of “X”. | You can still open items inside it if you know their names. Type the path in the address bar. | Get Info, Go Back |
  | no access | You don’t have permission to see the contents of “X”. | Ask the owner of this folder or an administrator for access. | Get Info, Go Back |

  German, in the „du“ form: „Du kannst Objekte in „Briefkasten“ ablegen, aber du kannst sie nicht sehen.“ / „Lege Objekte hier ab oder setze sie ein, um sie in diesen Ordner zu legen.“; „Du hast keine Berechtigung, den Inhalt von „X“ zu sehen.“ / „Du kannst Objekte darin trotzdem öffnen, wenn du ihre Namen kennst. Gib den Pfad in die Adressleiste ein.“ / „Bitte den Eigentümer dieses Ordners oder einen Administrator um Zugriff.“

  - The write-only placeholder is a drop target for the whole content area; drops there show the G022 warning.
  - The status bar shows "Drop box – contents hidden" or "No access" instead of "0 items".
  - Refresh re-evaluates access once.
  - **Watching:** `open(path, O_EVTONLY)` fails with `EACCES` on these folders (probed), so a `DispatchSource` watcher cannot attach. Re-check the access class with `stat` every 5 s while the folder is visible and when the window becomes key, and reload when access changes. A watcher that fails to attach is never reported as an error.
  - The chevron menu of such a segment (NAV-012) shows one disabled item, "Contents not visible" / „Inhalt nicht sichtbar“.
  - After the first failed enumeration, the navigation-pane node shows no disclosure triangle, and no alert appears.
  - AutoSuggest and background prefetch skip these folders silently (NAV-151).
  - Search scoped to such a folder shows "You don’t have permission to search “X”." (SRCH area).
  - Select All, Cut and Copy are disabled. Paste stays enabled in a write-only folder (G022).
  - Get Info opens Properties at the Security / Sharing & Permissions section (PANE area).
- **Design:** An in-place explanation with a way out, in the style of the TCC placeholder in NAV-151.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-G024 — Typed paths through traverse-only folders
- **Windows:** Because "Bypass traverse checking" is granted to Everyone by default, a typed path to a permitted child works even when an ancestor cannot be listed (Microsoft Learn, verified).
- **Shortcut:** none.
- **Mac:** This works as long as every ancestor grants search (x). Probed with a `d--x------` folder: for a wrong-case input `KNOWN/FILE.TXT`, `realpath()` and `fcntl(F_GETPATH)` both returned the on-disk case `known/file.txt`, and `resourceValues([.nameKey, .canonicalPathKey])` worked. Listing the folder failed.
  - Resolution never needs to list an ancestor. The NAV-004 order becomes:
    1. `realpath` or `open(O_EVTONLY)` on the item plus `F_GETPATH`, neither of which lists anything;
    2. case-insensitive matching of components against a listing, only when the parent is readable.
  - The breadcrumb builds all ancestor segments from the path components. Their names come from `resourceValues`, which work with x alone. The traverse-only segment opens its G023 placeholder, and its chevron shows "Contents not visible".
  - Up (⌘↑) from the child goes to the traverse-only folder and shows its placeholder. It does not skip the folder (parent rules as in NAV-002).
  - AutoSuggest has no children to list for an unlistable folder. As soon as the typed partial component exactly names an existing child (checked with `lstat`), that child is shown as the only suggestion. Typed-path history still makes suggestions.
  - History entries and bookmarks for such children: whether `bookmarkData()` succeeds under a traverse-only ancestor needs verifying. If it fails, store the path only.
  - When an ancestor lacks x, every path below it fails with `EACCES`. Show NAV-151 and name the blocking ancestor: "You don’t have permission to access “ancestor”."
- **Design:** Paths from colleagues, scripts or documentation open directly, as on Windows.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G025 — File operations into write-only folders
- **Windows:** Not applicable.
- **Shortcut:** none.
- **Mac:** The file-operation engine must never need to list the destination:
  - Collision checks and "keep both" names ("file (2).txt") use `lstat`/`fileExists` probes by name, which work in `d-wx------` (probed). Never `contentsOfDirectory`.
  - The conflict dialog can still show the existing item's size and date, because `stat` works.
  - Copying folders works (probed: `copyItem` of a directory into `d-wx------` succeeded).
  - After completion, do not select or reveal the new items and do not offer "Show in folder". The summary reads "Put N items into “Drop Box”." / „N Objekte in „Briefkasten“ abgelegt.“
  - Undo of a copy deletes the created items, which needs write and search permission on the folder; the user has both (verify with another user's drop box). If an undo step fails with `EACCES`, report "Can’t undo because the items are in a drop box."
  - A move is irreversible for the user, which the G022 warning already says.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-G026 — List-only folders (read without search)
- **Windows:** With "Bypass traverse checking", a folder with "List folder contents" but no Traverse right can still be listed with its details (unverified).
- **Shortcut:** none.
- **Mac:** Probed with `dr--------`: FileManager listing fails (257/13), `opendir`/`readdir` returns the names, and `stat` of every child fails with `EACCES`. Decision: show the names with generic icons and "—" in every other column. Open, Quick Look and Preview are disabled, and the status bar shows "Limited access". This shows more than an empty state would, and a failed `readdir` falls back to the G023 no-access placeholder.
- **Design:** Rare, but it avoids showing an empty folder that is not empty.
- **Feasibility:** partial (item attributes cannot be read).
- **Priority:** P2.

---

### 4. Navigation sound (NAV-GAP-4)

#### NAV-G030 — "Start Navigation" click sound (optional parity)
- **Windows:** The Sound control panel (`mmsys.cpl`, Sounds tab, Program Events) lists "Start Navigation" in the File Explorer group. It is stored as `HKCU\AppEvents\Schemes\Apps\Explorer\Navigating\.Current`, with its label in `HKCU\AppEvents\EventLabels\Navigating` (exact keys unverified). Explorer plays it when a navigation starts: opening a folder, Back/Forward, the address bar, the navigation pane.
  - Windows XP (`start.wav`) and Windows Vista/7 (`Windows Navigation Start.wav`) played it by default. This is the well-known Explorer click.
  - Windows 8, 10 and 11 are believed to leave it at "(None)" in the "Windows Default" scheme, so Explorer is silent by default. `C:\Windows\Media\Windows Navigation Start.wav` still ships and can be assigned. All of this is unverified; check it on a clean 24H2/25H2 install.
  - A related event, "Complete Navigation", defaults to none (unverified).
- **Shortcut:** none.
- **Mac:**
  - **Setting:** "Play a click sound when navigating", in Settings › General › Sounds, **default off**.
  - **Sound choice:** a short **original** click shipped with the app, the alert sounds in `/System/Library/Sounds` (the test machine has Basso, Blow, Bottle, Frog, Funk, Glass, Hero, Morse, Ping, Pop, Purr, Sosumi, Submarine and Tink), or "Other…" for a custom file. Do not bundle Microsoft's WAV file, which is copyrighted.
  - **Playback:** create the sound once with `AudioServicesCreateSystemSoundID` and play it with `AudioServicesPlaySystemSound`. `kAudioServicesPropertyIsUISound` defaults to 1, which means the sound "will respect the 'Play user interface sounds effects' check box … and be silent when the user turns off UI sounds" (`AudioServices.h`, verified). It plays on the alert-sound device at alert volume. Do not use `NSSound` here. It plays as ordinary app audio on the default output device and is not documented to honour that setting (unverified).
  - **Status hint:** when UI sounds are off, Settings shows a note with a button that opens System Settings › Sound. The state is read-only from `com.apple.sound.uiaudio.enabled` in the `com.apple.systemsound` domain, where a missing key means on. The key was absent on the test machine; the key name is widely documented rather than verified here.
  - **Plays for:** navigation that the user starts in a tab: opening a folder with a double-click or Return, committing the address bar, a breadcrumb, chevron or navigation-pane click, Back/Forward/Up from any input, the history menu, and typed paths.
  - **Does not play for:** Refresh (whether Windows plays it on F5 is unverified; decision: no), spring hops (G011), and programmatic navigation (state restoration, following a folder renamed elsewhere, AppleScript or command-line requests, opening from other apps).
  - At most one click per 100 ms, so holding ⌘[ does not rattle.
  - It shares one `UISoundPlayer` with the Trash sounds (OPS-050, OPS-082).
- **Design:** Setting label EN "Play a click sound when navigating", DE „Beim Navigieren einen Klickton abspielen“. It is an opt-in for Windows 7 nostalgia and is silent by default, like current Windows and Finder.
- **Feasibility:** full.
- **Priority:** P2.

---

### Changes needed in existing entries

- **NAV-003, NAV-010, NAV-110, NAV-111, NAV-113:** use `FileNameCodec` (G001–G003). Do not use `setTitleWithRepresentedFilename`. The full-path title and the tab tooltip are POSIX.
- **NAV-004:** resolve case with `realpath`/`F_GETPATH` first and list only readable parents (G024).
- **NAV-018:** `writeObjects([NSURL])` writes no plain string (probed), so add `.string` explicitly. Copy as Path is POSIX (G003).
- **NAV-019, OPS-026, OPS-027, VIEW-145, TAB-029, PANE-027, CMD-406:** adopt the defaults and revert rules of G010–G014. PANE-027 should return `!deposited` from `shouldCollapseAutoExpandedItems(forDeposited:)`.
- **NAV-041, NAV-051, NAV-052, NAV-053, NAV-060:** colon handling in the parser and in AutoSuggest (G004).
- **NAV-052:** align the German address form („du“ or „Sie“) with the app-wide decision (G022).
- **NAV-080:** add the provisional-history primitives (G011).
- **NAV-093, SRCH-024, search.md line 418:** colon matching, highlighting on the display string, and translating queries for Spotlight (G006).
- **NAV-151:** write-only, traverse-only and no-access folders use the placeholders in G023 and never an alert. `EACCES` and `EPERM` are handled separately (G020).
- **OPS-073:** the macOS exFAT driver accepts the characters Windows forbids (probed), so MacExplorer's own pre-flight check is mandatory.
- **OPS-086:** on APFS/HFS+ allow `/` (stored as `:`) and reject `:`. The Windows set applies on non-Mac volumes (G005).
- **OPS area (naming engine, conflict handling):** probe names with `lstat`, never with a listing (G025).
- **PANE area (Security / Sharing & Permissions):** use the verified summaries "You can only write (Drop Box)" and "You have no access" (G021).

### Sources

- Microsoft Learn — Bypass traverse checking (SeChangeNotifyPrivilege; default for Everyone on client computers; "It only allows the user to traverse folders to access permitted files or subfolders"): https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/bypass-traverse-checking
- Finder string tables, macOS 27.0 (26A428), read locally: `/System/Library/CoreServices/Finder.app/Contents/Resources/en.lproj/LocalizableMerged.strings` and `…/de.lproj/LocalizableMerged.strings`. Keys used: NE55 (drop-box warning), NE57 (folder can't be opened), RN31/RN32 (name can't be used), IN_S7/IN_S8/IN_S9/IN_S12 (permission summaries), AXNODE2 ("Drop box" / „Briefkasten“).
- `/System/Library/CoreServices/SystemFolderLocalizations/de.lproj/SystemFolderLocalizations.strings` ("Drop Box" → „Briefkasten“, "Public" → „Öffentlich“).
- `/System/Library/CoreServices/CoreTypes.bundle/Contents/Info.plist`: UTType `com.apple.drop-folder` (OSType `dbox`/`sbDB`, badge symbol `arrow.down.circle.fill`, sidebar symbol `tray.and.arrow.down`).
- macOS SDK headers (Xcode, MacOSX.sdk): `AppKit/NSDragging.h` (`NSSpringLoadingDestination`, `NSSpringLoadingOptions`, `resetSpringLoading`, `draggingEnded` "Un-spring if needed"), `AppKit/NSOutlineView.h` (`shouldCollapseAutoExpandedItemsForDeposited:`), `AppKit/NSButton.h` and `AppKit/NSSegmentedControl.h` (`springLoaded`), `AppKit/NSEvent.h` (`pressedMouseButtons`), `AudioToolbox/AudioServices.h` (`kAudioServicesPropertyIsUISound`).
- Local probes (Swift 6.3.3 on macOS 27.0, APFS plus a temporary exFAT image; fixtures deleted afterwards): colon/slash display mapping, `appending(component:)` splitting, `setResourceValues` rename failure, pasteboard types written by `writeObjects`, window-title helper, HFS path style, Spotlight `mdls` names, access classification and listing errors, `realpath`/`F_GETPATH` under a traverse-only folder, `open(O_EVTONLY)` failures, NSWorkspace access badges, exFAT character acceptance, spring-loading defaults (`com.apple.springing.enabled` = 1, `com.apple.springing.delay` = 0.5).
