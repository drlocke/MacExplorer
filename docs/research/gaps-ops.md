# Research gaps: file operations (prefix OPS-G)

This file adds the file-operation features that a completeness review found missing from `ops.md`, under the IDs OPS-G001 to OPS-G041. It covers seven topics:

- name and path fields that must not auto-correct what the user types (GAP-1);
- crash and power-loss safety of running operations, with temp names, a journal, recovery and resume (GAP-2);
- sources that change while they are being copied (GAP-3);
- the file-descriptor budget (GAP-4);
- write and move errors from cloud providers (GAP-5);
- read errors on damaged or disconnected media (GAP-6);
- one central English/German message and terminology catalogue (GAP-7).

Each entry uses the `ops.md` format: Windows behaviour, shortcut, macOS implementation, Mac design, feasibility and priority.

Many facts were checked on the research machine: macOS 27.0 (build 26A428), Xcode 26.6 (17F113) and the macOS SDK that ships with it. Small probe programs tested the text system, descriptor limits, FSEvents and rename primitives on APFS, HFS+, exFAT and FAT32 disk images. Localized strings were read from the system's own tables (Finder, AppKit, Foundation, DesktopServices, Disk Utility).

The WebSearch tool was not available in this session (its budget was used up), so the Windows side was checked by fetching known Microsoft pages directly. German Windows dialog strings that no fetched page confirmed stay marked for verification.

Every string and fact carries one of these markers:

- **[V-local]**: verified on this Mac, from system files, SDK headers, man pages or a probe.
- **[V-web]**: verified on a Microsoft page fetched in this session (see Sources).
- **[K]**: known or widely reported, but not verified in this session. Verify before the acceptance list is final.
- **[P]**: MacExplorer's own proposed wording or design.

`⸢x⸥` marks a placeholder. Identifiers such as `<bundle-id>` and `<AppName>` come from the project, never from the user, the e-mail address or the machine.

---

### 0. New facts established in this session

These facts are referenced by the entries below.

1. **Text substitution in field editors** [V-local, probe `subst.swift`]. The machine had every global typing setting on: quotes, dashes, text replacement, spelling correction, capitalization, double-space period and inline prediction.
   - The **default `NSTextField` field editor** starts with smart quotes and smart dashes **off**, but text replacement **on** and automatic spelling correction **on**. Its `enabledTextCheckingTypes` is 8961, and its `smartInsertDeleteEnabled` is true.
   - Typing `omw` into a plain `NSTextField` produced **"On my way!"**, the default macOS text replacement. A file name typed there changes silently.
   - A plain `NSTextView` turned `a--b 'c' "d"` into `a—b ‚c‘ „d“`. The quote style follows the user's language (German here).
   - A hardened field editor (OPS-G001) returned every sample verbatim.
   - Typing through `insertText(_:replacementRange:)` did **not** trigger spelling correction ("teh"), capitalization or double-space period, even in a plain `NSTextView`. Those features need real key events, so they must be tested with XCUITest (OPS-G004).
2. **Descriptor limits** [V-local, probe `FDProbe.app`, launched through LaunchServices with `open`].
   - A GUI app starts with soft `RLIMIT_NOFILE` = **256** and hard = unlimited. `launchctl limit maxfiles` also shows `256 unlimited`.
   - `kern.maxfilesperproc` = 245760 and `kern.maxfiles` = 491520.
   - Raising the soft limit to 10240 (`OPEN_MAX`) works. On macOS 27.0, `setrlimit` with `RLIM_INFINITY` also returned 0, although `setrlimit(2)` still says it fails with `EINVAL` and to use `min(OPEN_MAX, rlim_max)`. Follow the man page.
   - `FD_SETSIZE` = 1024.
   - A process started from the zsh shell had a soft limit of **1048576**. Runs from Terminal, and probably from Xcode, therefore never show the 256 limit. Tests must force it (OPS-G022).
3. **Descriptor cost of watchers** [V-local, probe `fdcount.swift`].
   - An FSEvents stream without `kFSEventStreamCreateFlagWatchRoot` costs **0** descriptors.
   - An FSEvents stream **with** WatchRoot costs **(path components + 3)** descriptors while it runs: +6 for `/private/tmp` and +13 for a 10-component path. So 50 streams cost 650 descriptors, and all of them are released on invalidate.
   - A vnode `DispatchSource` costs 1 descriptor (its `O_EVTONLY` fd).
4. **Rename primitives per file system** [V-local, probes `fsprobe.swift`, `fsprobe2.swift`, `volkeys.swift`, on `hdiutil` images of 64 MB].

   | FS | `volumeSupportsSwapRenaming` | `volumeSupportsExclusiveRenaming` | `RENAME_SWAP` actual | `RENAME_EXCL` actual |
   |---|---|---|---|---|
   | apfs | true | true | swaps | works (`EEXIST` on collision) |
   | hfs | false | true | `ENOTSUP` | works |
   | exfat | false | false | `ENOTSUP` | `ENOTSUP` even for a new name |
   | msdos (FAT32) | false | false | **returns 0 but only renames: the destination's old content is destroyed and the source name disappears** | works in practice (`EEXIST`), although not advertised |

   The FAT32 row is a data-loss trap. The Replace flow in OPS-109 ("`renamex_np(RENAME_SWAP)` … then trash the swapped-out original") would permanently destroy the original on FAT32 media. See OPS-G006/OPS-G007.
5. **Durability calls** [V-local]. `fcntl(F_FULLFSYNC)` and `fcntl(F_BARRIERFSYNC)` returned 0 on APFS, HFS+, exFAT and FAT32, for files and for directory descriptors (on disk images; real USB devices need verifying). `chflags(UF_HIDDEN)` works on all four.
6. **`FileManager.url(for: .itemReplacementDirectory, …)`** [V-local].
   - For a folder on the home volume, it returned `/private/var/folders/…/T/TemporaryItems/NSIRD_<process>_<random>`.
   - For external volumes, it returned `/Volumes/⸢X⸥/.TemporaryItems/folders.<uid>/TemporaryItems/NSIRD_<process>_<random>`, at the volume root.
7. **Finder has resumable copies** [V-local, from Finder's string tables and `DesktopServicesHelper`'s strings].
   - UI strings: "Resume Copy", "Keep Resumable Copy", "Keep Partial Copy", "Copying “^0” has paused", "A partial copy of the folder “^0” has been detected. Do you want to resume the copy?".
   - Internals: a preference key `FXEnableResumableCopies`, a resumable-copy **xattr**, a Keychain-held key ("Keychain is locked, cannot create resumable copy key"), "Resumable copy doesn't match volumeUUID" and "Skipping resumable copy for uchg setting". The identifier `com.apple.finder.resumable-copy` also appears.
   - The format is private and authenticated. When the feature arrived is not verified here (reportedly macOS 13 Ventura) [K].
8. **Busy markers** in `CarbonCore/Finder.h` [V-local]:
   - `kExtendedFlagObjectIsBusy = 0x0080` ("Set if the object is marked as busy/incomplete");
   - busy file types `'bzy '` to `'bzy?'`;
   - `kMagicBusyCreationDate = 0x4F3AFDB0`, which is 1946-02-14 00:34:56 in the Mac epoch.
9. **Windows error texts** [V-web, learn.microsoft.com]:
   - ERROR_TOO_MANY_OPEN_FILES (4): "The system cannot open the file."
   - ERROR_NOT_READY (21): "The device is not ready."
   - ERROR_CRC (23): "Data error (cyclic redundancy check)."
   - ERROR_WRITE_FAULT (29): "The system cannot write to the specified device."
   - ERROR_READ_FAULT (30): "The system cannot read from the specified device."
   - ERROR_NETNAME_DELETED (64): "The specified network name is no longer available."
   - ERROR_DISK_FULL (112): "There is not enough space on the disk."
   - ERROR_IO_DEVICE (1117): "The request could not be performed because of an I/O device error."
   - ERROR_DEVICE_NOT_CONNECTED (1167): "The device is not connected."
   - ERROR_DISK_QUOTA_EXCEEDED (1295)
   - ERROR_FILE_CORRUPT (1392 = 0x570): "The file or directory is corrupted and unreadable."
   - ERROR_DISK_CORRUPT (1393): "The disk structure is corrupted and unreadable."
   - ERROR_DEVICE_REMOVED (1617): "The device has been removed."

   The `ERROR_CLOUD_FILE_*` numbers come from `winerror.h` (via Wine's copy):

   | Constant | Decimal | Hex |
   |---|---|---|
   | ERROR_CLOUD_FILE_PROVIDER_NOT_RUNNING | 362 | 0x16A |
   | ERROR_CLOUD_FILE_NOT_IN_SYNC | 377 | |
   | ERROR_CLOUD_FILE_AUTHENTICATION_FAILED | 386 | |
   | ERROR_CLOUD_FILE_NETWORK_UNAVAILABLE | 388 | |
   | ERROR_CLOUD_FILE_UNSUCCESSFUL | 389 | 0x185 |
   | ERROR_CLOUD_FILE_ACCESS_DENIED | 395 | 0x18B |
   | ERROR_CLOUD_FILE_REQUEST_CANCELED | 398 | |
   | ERROR_CLOUD_FILE_PROVIDER_TERMINATED | 404 | |
   | ERROR_CLOUD_FILE_REQUEST_TIMEOUT | 426 | 0x1AA |

   Their message texts are not on the fetched pages [K].

---

### 1. Text input integrity in name and path fields (GAP-1)

#### OPS-G001 · Name and path fields never change what the user types
- **id:** OPS-G001
- **name:** Hardened field editor for every file-name and path field
- **windows:**
  - All Explorer name and path fields are plain single-line edit controls. This covers inline rename in every view and in the navigation pane, the address bar in edit mode, the search box, and the Run, Map Network Drive, Create Shortcut and New item name fields.
  - They never rewrite characters: `a--b 'c' "d"` stays exactly as typed.
  - There are no smart quotes, no `--` → `–`/`—`, no text replacement, no auto-capitalisation and no red spelling underline.
  - Windows 11's typing options (Settings > Time & language > Typing: autocorrect and highlight misspelled words, text suggestions for the hardware keyboard, multilingual suggestions) either apply to the touch keyboard or only *offer* suggestions that the user must pick. They do not silently change text in these fields [K; verify on 25H2].
- **shortcut:** —
- **mac:**
  - **Why this is needed (probed, §0.1):** macOS applies the user's global text settings to every `NSTextView`, including the shared field editor of `NSTextField`, `NSSearchField` and `NSComboBox`. By default the field editor already has text replacement and autocorrection on, so `omw` becomes "On my way!". A user who turned smart quotes on in Edit > Substitutions (`toggleAutomaticQuoteSubstitution:` is saved per app) gets curly quotes too.
  - **`FileNameFieldEditor: NSTextView`**, one instance per window (field editors are per window), created with:
    ```swift
    isFieldEditor = true
    isRichText = false; importsGraphics = false; allowsImageEditing = false
    isAutomaticQuoteSubstitutionEnabled = false      // smart quotes
    isAutomaticDashSubstitutionEnabled = false       // "--" → "–"
    isAutomaticTextReplacementEnabled = false        // "omw" → "On my way!"
    isAutomaticSpellingCorrectionEnabled = false     // autocorrect
    isContinuousSpellCheckingEnabled = false         // red underline
    isGrammarCheckingEnabled = false
    isAutomaticDataDetectionEnabled = false
    isAutomaticLinkDetectionEnabled = false
    isAutomaticTextCompletionEnabled = false         // candidate / Touch Bar completion
    smartInsertDeleteEnabled = false                 // smart paste adds spaces
    enabledTextCheckingTypes = 0                     // bulk switch-off of all NSTextCheckingTypes
    inlinePredictionType = .no                       // macOS 14+, inline predictive text
    mathExpressionCompletionType = .no               // macOS 15+, "2+2=" completion
    writingToolsBehavior = .none                     // macOS 15+, Writing Tools ignore the field
    usesFindBar = false; isIncrementalSearchingEnabled = false
    ```
    Every property above exists in the macOS 26 SDK headers (`NSTextView.h`, `NSTextCheckingClient.h`) [V-local].
  - **Capitalisation and double-space period** have no per-view setter. They are global `NSSpellChecker` settings (`isAutomaticCapitalizationEnabled`, `isAutomaticPeriodSubstitutionEnabled`, macOS 10.12) and are applied by the text view's automatic text checking. `enabledTextCheckingTypes = 0` and autocorrection off should suppress them. This is **proven only by the XCUITest in OPS-G004**, which forces both settings on [K until that test passes].
  - **Installation, without relying on the shared editor:**
    - `FileNameTextFieldCell: NSTextFieldCell` overrides `fieldEditor(for:)` (the `NSCell` API `fieldEditorForView:`, macOS 10.8 [V-local header]) and returns the window's `FileNameFieldEditor`.
    - `FileNameSearchFieldCell: NSSearchFieldCell` and `FileNameComboBoxCell: NSComboBoxCell` do the same.
    - `FileNameTextField` sets `cellClass`, and all MacExplorer name and path fields use it or its search and combo-box siblings.
    - A fallback: `NSWindowDelegate.windowWillReturnFieldEditor(_:to:)` returns the hardened editor when the client is one of these classes (the probe used this path).
    - **SwiftUI:** sheets never use a plain SwiftUI `TextField` for names or paths. Its field editor is the default one, where text replacement stays on. Use `NameField: NSViewRepresentable`, which wraps `FileNameTextField`.
    - In debug builds, assert the flags again in `controlTextDidBeginEditing`, in case AppKit reapplies user defaults when it reuses an editor [K].
  - **Fields covered:**
    - inline rename in details, list, icons, tiles, content and compact views, the navigation-pane tree and the multi-item rename (OPS-083 to OPS-093);
    - every text field in the batch-rename sheet (OPS-094);
    - the address bar edit mode (NAV area) and the search box, including AQS text (SEARCH area);
    - the Go to Folder sheet and the Connect to Server / Map Network Drive fields (server, share, folder, user name);
    - the New folder and New item names (OPS-095 to OPS-098) and the Create Shortcut wizard (OPS-102);
    - the name field in Properties / Get Info, tag names, the "Rename…" field in the conflict and too-long dialogs (OPS-068);
    - the Save Search name, the column filter fields, archive names ("Compress to…"), and the path fields of the Move to / Copy to dialogs.
  - **Not covered, deliberately:** free-text comment fields such as Finder comments and Properties comments, which contain prose, and secure password fields (`NSSecureTextField` already applies no substitutions).
  - **IME:** marked text (Japanese, Chinese, Korean composition) passes through untouched. The invalid-character filter (OPS-086) runs only on committed text (`hasMarkedText() == false`).
- **design:** Invisible. The Help's rename page says: "MacExplorer never auto-corrects file names, paths or search text." Users keep their text replacements in every other app.
- **feasibility:** full
- **priority:** P0

#### OPS-G002 · Paste, drop and dictation into name fields
- **id:** OPS-G002
- **name:** Plain, single-line, sanitized input from the pasteboard and from drops
- **windows:** Pasting into a single-line edit control inserts plain text. Text after the first line break is dropped [K; verify on 25H2]. Nothing is restyled, and no spaces are added around the pasted word. Invalid characters raise the balloon (OPS-086).
- **shortcut:** ⌘V, ⌥⇧⌘V (Paste and Match Style) — both insert plain text here.
- **mac:**
  - `FileNameFieldEditor` overrides `paste(_:)`, `pasteAsPlainText(_:)`, `pasteAsRichText(_:)` and `readSelection(from:type:)` (drag and drop). Each one reads only `.string` (`readablePasteboardTypes = [.string]`), cuts at the first CR, LF, U+2028 or U+2029, removes other control characters (U+0000 to U+001F and U+007F, including TAB), and inserts the result with `insertText(_:replacementRange:)`. The substitutions are off (OPS-G001), and the OPS-086 filter then applies with its beep and popover.
  - File-URL drops onto a name field insert nothing.
  - Dictation arrives through `insertText` and is kept, apart from the same character filter.
  - AutoFill (Edit > AutoFill, macOS 14+) is disabled for these fields: set no `contentType`, and validate the AutoFill items off if they reach the editor [K: selector names to be checked].
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G003 · Text-service menus and the Tab key in name fields
- **id:** OPS-G003
- **name:** Substitution toggles disabled; no inline prediction to steal Tab or Return
- **windows:** There are no text-service menus. In rename, Tab commits and moves to the next item (OPS-085).
- **shortcut:** ⇥ / ⇧⇥ (rename next or previous item), ↩ (commit)
- **mac:**
  - AppKit's standard Edit > Substitutions and Edit > Spelling and Grammar submenus send toggles to the first responder, which would switch the hardened editor back on for the session. Two submenu names in German [V-local]: "Rechtschreibung und Grammatik" and "Ersetzungen einblenden".
  - `FileNameFieldEditor.validateUserInterfaceItem(_:)` returns `false` for these actions, and each toggle is overridden as a no-op:
    - `toggleAutomaticQuoteSubstitution:`, `toggleAutomaticDashSubstitution:`, `toggleAutomaticTextReplacement:`;
    - `toggleAutomaticSpellingCorrection:`, `toggleContinuousSpellChecking:`, `toggleGrammarChecking:`;
    - `toggleSmartInsertDelete:`, `toggleAutomaticLinkDetection:`, `toggleAutomaticDataDetection:`, `toggleAutomaticTextCompletion:`;
    - `orderFrontSubstitutionsPanel:`, `checkSpelling:`, `showGuessPanel:`.
  - Transformations (Make Upper Case, Make Lower Case, Capitalize) stay enabled, because the user asks for them explicitly.
  - **Tab conflict:** macOS inline predictions are accepted with Tab, and math completions can be accepted with Tab or Return. Either would break "Tab = rename next item" (OPS-085) and commit text the user never typed. Both are off (`inlinePredictionType = .no`, `mathExpressionCompletionType = .no`).
- **design:** In name fields the Substitutions items appear dimmed, which tells the user why nothing changes.
- **feasibility:** full
- **priority:** P1

#### OPS-G004 · Verbatim-input tests
- **id:** OPS-G004
- **name:** Unit and UI tests proving that typed names come back byte for byte
- **windows:** — (test requirement)
- **shortcut:** —
- **mac:**
  - **Unit test** (XCTest, hosted AppKit, needs a window-server session like any AppKit test):
    - Create an offscreen window with a `FileNameTextField`, make it first responder and type these samples character by character with `insertText(_:replacementRange:)`: `a--b 'c' "d"`, `omw`, `x -- y`, `"quoted"` and `It's`.
    - Assert `stringValue` equals the input exactly.
    - **Canary:** in the same process, type the same samples into a plain `NSTextView`. If *it* does not substitute (for example `omw` stays `omw`), the environment does not have substitutions on, and the test calls `XCTSkip("text substitution inactive: result inconclusive")` instead of passing without testing anything.
    - Run the test scheme with launch arguments that force the settings on (argument domain): `-NSAutomaticQuoteSubstitutionEnabled YES -NSAutomaticDashSubstitutionEnabled YES -NSAutomaticTextReplacementEnabled YES -NSAutomaticSpellingCorrectionEnabled YES -NSAutomaticCapitalizationEnabled YES -NSAutomaticPeriodSubstitutionEnabled YES` (plus the inline-prediction default; verify its key name).
    - Assert every `FileNameFieldEditor` flag from OPS-G001.
  - **UI test** (XCUITest, real key events, same launch arguments). For each field type, type `a--b 'c' "d" omw teh.  i am` and commit:
    - inline rename in details and icons, and multi-item rename;
    - each text field of the batch-rename sheet;
    - the address bar edit mode, the search box, Go to Folder and Connect to Server;
    - New folder, New text document, the Create Shortcut name, the Properties name and a tag name.

    Then assert:
    - for renames and new items: the name on disk is exactly the typed string (checked with `FileManager` in the test);
    - for path and search fields: the value handed to the model is exactly the typed string (checked through the accessibility value plus a test hook);
    - no red spelling underline (`NSSpellingStateAttributeName` absent from the field editor's text storage).
  - **Paste test:** put `line1\nline2\tx` on the pasteboard, paste into rename, and expect `line1`.
  - **Menu test:** with a name field focused, every Edit > Substitutions item is disabled.
- **design:** Part of CHECK.md: "Names and paths are never altered by macOS text services" (these two tests are the definition of done).
- **feasibility:** full
- **priority:** P0

---

### 2. Crash and power-loss safety of in-flight operations (GAP-2)

#### OPS-G005 · Every new destination item is written under a temp name and renamed atomically
- **id:** OPS-G005
- **name:** Temp-then-rename for files, links and packages
- **windows:**
  - CopyFile2 creates the destination under its **final name** and writes into it. Cancel deletes the partial file (OPS-044).
  - A crash, a forced shutdown or a power loss leaves a truncated or zero-filled file that looks complete (right name, sometimes the full preallocated size). Nothing is cleaned up at the next start [K; verify].
  - For USB media, Windows reduces the risk with the "Quick removal" default policy, with write caching off for removable drives since Windows 10 1809 [K; verify]. Windows users are therefore used to unplugging a stick as soon as the dialog closes (see OPS-G008).
- **shortcut:** —
- **mac:**
  - **Rule:** the engine never writes data into a final name.
  - For every regular file, symbolic link, alias file and **package** (`.app`, `.rtfd`, `.pages`, `.photoslibrary`, `.download`, … copied as a whole unit):
    1. Create it under a temp name (OPS-G011) in the destination directory: `openat(dirfd, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW)`, `mkdirat` for packages, `symlinkat` for links. Record the temp's `(st_dev, st_ino)` in the journal (OPS-G009).
    2. Copy the data and metadata into the temp: `fcopyfile`/`copyfile` with `COPYFILE_ALL`, the creation-date fix-up from OPS-054, and `uchg`/`UF_IMMUTABLE` set **last**.
    3. Flush according to OPS-G008.
    4. Publish: `renameatx_np(dirfd, temp, dirfd, final, RENAME_EXCL)` if `volumeSupportsExclusiveRenaming` is true. Otherwise use the placeholder method of OPS-G006.
    5. Journal the commit.
  - **Clones (APFS):** `fclonefileat(srcfd, dirfd, final, CLONE_NOFOLLOW | CLONE_ACL)` creates the clone in one file-system transaction, so it may target the final name directly (EEXIST on collision) [K: atomic visibility; verify with a crash test]. `clonefile` on directories is "strongly discouraged" (`man clonefile` [V-local]), so packages are cloned file by file inside a temp-named package directory.
  - **Ordinary folders** (not packages) are created directly under their final name, so the destination fills visibly as it does on Windows. Their times, flags and ACL are applied after their contents (OPS-053). Optionally they carry the Finder busy flag while the operation runs (OPS-G013).
  - **Cloud destinations** (File Provider domains, iCloud Drive; detected by OPS-G023):
    - the temp goes into `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destinationFolder, create: true)` instead (probed: on the home volume this is `/private/var/folders/…/TemporaryItems/NSIRD_…`, on the same APFS volume as `~/Library/CloudStorage` and `~/Library/Mobile Documents`), so the provider never uploads a half-written file;
    - the final step moves the finished item in, inside `NSFileCoordinator.coordinate(writingItemAt: final, options: .forReplacing)`;
    - if that directory is not on the destination volume, fall back to the in-directory temp.
  - **Cancel** now just unlinks the temp, and no partial file is ever visible. This refines OPS-044.
  - **Visible progress:** destination views show a synthetic row for each in-flight top-level item. The row has the final name, is dimmed, carries a circular progress ring and comes from `FileOperationCenter` state. The temp itself is filtered out of every listing (OPS-G011).
- **design:** A Windows user still "sees the file arriving". A crash leaves no fake-complete file behind.
- **feasibility:** full
- **priority:** P0

#### OPS-G006 · Rename capabilities per volume (and the FAT32 swap trap)
- **id:** OPS-G006
- **name:** Never use RENAME_SWAP or RENAME_EXCL unless the volume advertises them
- **windows:** — (NTFS and FAT behave predictably under MoveFileEx and ReplaceFile)
- **shortcut:** —
- **mac:**
  - For every destination volume, read `URLResourceValues.volumeSupportsSwapRenaming` and `.volumeSupportsExclusiveRenaming`, which equal `VOL_CAP_INT_RENAME_SWAP` / `VOL_CAP_INT_RENAME_EXCL` from `getattrlist` [V-local]. Cache them per `volumeUUIDString`.
  - **Probed matrix (§0.4):**
    - APFS: swap and exclusive both work.
    - HFS+: exclusive only.
    - exFAT: neither (`ENOTSUP`, even for a rename to a new name).
    - FAT32 (msdos): neither is advertised, and **`RENAME_SWAP` returns success while really doing a plain overwrite**.
    - SMB and other network file systems: take the keys at runtime [K].
  - **Exclusive publish on volumes without `RENAME_EXCL`** (the placeholder method):
    1. `openat(dirfd, final, O_CREAT | O_EXCL, 0600)` claims the name atomically and leaves a 0-byte placeholder.
    2. Journal the placeholder's `(dev, ino)`.
    3. `renameat(temp → final)` replaces **our own** placeholder.

    A crash between the steps leaves a journaled 0-byte placeholder, which recovery removes after checking its size (0) and inode (OPS-G010). Without this method a plain `rename` could silently overwrite an item that appeared in the meantime.
  - **Swap:** only when `volumeSupportsSwapRenaming == true`; otherwise use the backup method of OPS-G007.
  - A unit test runs the whole publish and replace matrix against `hdiutil` images of APFS, case-sensitive APFS, HFS+, exFAT and FAT32. It includes a regression test that fails if `RENAME_SWAP` is ever attempted on msdos.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G007 · Replace without data loss on every file system
- **id:** OPS-G007
- **name:** Crash-safe "Replace the file in the destination"
- **windows:** Replace overwrites the destination file in place, with the incoming data written over the old name. A crash in the middle leaves a damaged file, and the original is gone [K].
- **shortcut:** —
- **mac:**
  - The OPS-109 decision stays: the replaced original goes to the **Trash**, so the replace can be undone.
  - **APFS:**
    1. Write the new data to a temp (OPS-G005).
    2. `renameatx_np(temp, final, RENAME_SWAP)`: final now holds the new data and the temp name holds the old file.
    3. Journal the swap.
    4. `trashItem` the old file (now under the temp name, which is hidden), or unlink it if the volume has no Trash.
  - **All other volumes (backup method):**
    1. Write the new data to temp A.
    2. `rename(final → backup)`, where the backup is a fresh hidden name B from OPS-G011, checked with `fstatat` for non-existence first (B's name contains 64 random bits).
    3. Journal the backup.
    4. Publish temp A to final with `rename`. The name is free now: we just moved the original away.
    5. Trash or unlink B.
  - **Recovery (OPS-G010):**
    - If final is missing and B exists, B is renamed back.
    - If final exists and is the new file (inode matches the journal) and B still exists, B is trashed.
    - At every instant either the original or the complete new file is reachable under the final name or B.
  - **Folder-onto-file and file-onto-folder replaces** (OPS-063) use the same backup method with directories.
- **design:** Replace looks the same to the user on every volume. The difference lies only in how the original is kept safe until the end.
- **feasibility:** full
- **priority:** P0

#### OPS-G008 · Durability barriers before deleting sources and before "done"
- **id:** OPS-G008
- **name:** fsync, F_FULLFSYNC and batching
- **windows:** A cross-volume move deletes each source right after its copy [K]. Durability comes from the "Quick removal" policy (no write cache on removable drives [K]) and from NTFS journaling of metadata.
- **shortcut:** —
- **mac:**
  - macOS caches writes to external drives, and `fsync` does not flush the drive's own cache. Only `fcntl(F_FULLFSYNC)` does [K; Apple's `fsync(2)` man page]. It works on APFS, HFS+, exFAT and FAT32 (probed on images, §0.5).
  - **Cross-volume move, in batches.** A batch closes at 256 files, 256 MB or 2 s, whichever comes first:
    1. `fsync(fd)` on each file when it finishes. This writes that file's OS-buffered data. `F_FULLFSYNC` on one file alone does not push other files' dirty pages.
    2. At the end of the batch: one `F_FULLFSYNC` on a destination descriptor, plus `F_FULLFSYNC` on the destination directories whose entries changed. This flushes the drive cache for everything fsynced before.
    3. Write the journal record "batch durable" (and `F_FULLFSYNC` the journal file).
    4. Only then delete that batch's sources.
    5. Write the journal record "sources deleted" (`F_BARRIERFSYNC` is enough).
  - **Copies:** one `F_FULLFSYNC` barrier at the end, before the row reports **done**, when the destination is removable, external or a network volume (`volumeIsRemovableKey`, `volumeIsEjectableKey`, `volumeIsInternalKey == false`). After "done" the user may unplug the drive as they would on Windows, and data is only at risk if they ignore the system's own "Disk Not Ejected Properly" warning.
  - **Internal APFS:** `F_BARRIERFSYNC` (ordering only) is enough between the data and the rename. `F_FULLFSYNC` is used only at move commit points.
  - **Cost control:** batching keeps a move of 10k small files to a USB stick at 40 flushes, not 10 000. Measure the cost in the performance tests. A P2 option "Maximum safety (flush every file)" exists for flaky media.
- **design:** Invisible. The final flush is part of the operation's time, and the row shows "Finishing…" while it runs [P].
- **feasibility:** full
- **priority:** P0

#### OPS-G009 · Operation journal (write-ahead log)
- **id:** OPS-G009
- **name:** Persistent journal of every mutating operation
- **windows:** None. Explorer keeps no operation journal, and after a crash a cross-volume move leaves **silent duplicates**: items that were copied but whose sources were never deleted [K].
- **shortcut:** —
- **mac:**
  - **Location:** `~/Library/Application Support/<AppName>/Operations/<operation-uuid>.journal`, where `<AppName>` comes from the bundle. The format is JSON Lines, append-only, one file per operation. `F_BARRIERFSYNC` follows every append, and `F_FULLFSYNC` follows each commit record.
  - **Header:** `{op, kind (copy | move | trash | delete | rename-batch | replace | create | link), createdAt, appVersion, host}`. The destination is recorded as `{volumeUUID, bookmarkData, path}`, and each source root as `{volumeUUID, bookmarkData, path}`.
  - **Item records:**
    - `begin{item, relPath, tempName, tempDevIno}`
    - `placeholder{name, devIno}`
    - `committed{finalName, size, mtimeNs, devIno, sourceSize, sourceMtimeNs, sourceDevIno}`
    - `backup{name}` (OPS-G007)
    - `batchDurable{n}`
    - `sourceDeleted{relPath}`
    - `skipped{relPath, reason}`
    - `end{status}`
  - **Identity:** volumes are identified by `volumeUUIDStringKey`, because mount paths change. On FAT and exFAT, inode numbers are synthesized and may change across mounts [K]. There, identity falls back to (relative path, size, mtime).
  - **Two-phase renames** (OPS-091 multi-rename, OPS-094 batch rename) are journaled too. A crash between the A→temp and temp→final phases would otherwise leave files with hidden temp names.
  - **Retention:** the journal is deleted when the operation ends cleanly (`end` written and fsynced). Journals of failed or interrupted operations stay until recovery (OPS-G010) resolves them. They are capped at 30 days, and then offered for deletion.
  - **Cost:** a record is about 200 bytes, so 10k items make about 2 MB. Writes are buffered and flushed at the barrier points of OPS-G008.
  - The journal also feeds the "Resume" action (OPS-G012) and the skipped-items summary (OPS-G034).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G010 · Recovery at relaunch
- **id:** OPS-G010
- **name:** Finish or roll back interrupted operations; clean up temps
- **windows:** No equivalent. After a crash the user finds duplicates or partial files and has to sort them out by hand [K].
- **shortcut:** —
- **mac:**
  - **At launch,** after window restoration, a background task scans `Operations/` for journals without `end`.
  - **Temp cleanup:** only names listed in a journal are deleted, never "everything that matches the pattern". Another Mac running MacExplorer may be writing its own temps into the same SMB folder.
    - A `begin` without `committed`: remove the temp if it exists and its inode matches.
    - A 0-byte placeholder: remove it.
    - A `backup`: restore or trash it according to OPS-G007.
  - **Committed but unrecorded:** a record says `begin` but the final name exists with the temp's inode. The rename happened before the journal write, so the item is treated as committed.
  - **Cross-volume move, per item:**
    - Only `begin`: nothing was moved and the source is intact.
    - `committed` without `sourceDeleted`: an unresolved duplicate.
    - `sourceDeleted`: done.
  - **The sheet** (window-modal on the frontmost window; a notification if the app is launched in the background) [P]:
    - EN: title "Interrupted Operations". Message: "MacExplorer quit while ⸢1⸥ file operation was running." Per operation: "Moving 120 items from “Downloads” to “Backup”: 80 moved, 40 still in “Downloads”."
    - Buttons for a move: [Finish Move] (the default: it deletes the sources of the committed items, but first re-checks that each source still matches the journal's size and mtime, and keeps both where it does not) · [Undo Move] (deletes the committed copies after checking that they match the journal; the sources are intact) · [Decide Later].
    - Buttons for a copy: [Resume Copy] (OPS-G012) · [Keep Partial Copy] · [Delete Partial Copy]. "Resume Copy" and "Keep Partial Copy" use Finder's terms [V-local EN/DE: "Kopieren fortsetzen", "Unvollständige Kopie behalten"].
    - Trash, permanent delete and rename batches are reported with a single "Show" and [OK]: "Moving 50 items to the Trash stopped after 20 items." Each item is atomic, so no repair is needed apart from finishing the rename batch.
  - **Unmounted volumes:** a journal whose volume is not mounted stays pending ("Waiting for “⸢Volume⸥”") and is processed again on `NSWorkspace.didMountNotification`.
  - **Undo:** after recovery, the undo history is not rebuilt (OPS-111 keeps undo in memory only).
- **design:** One compact sheet, not one alert per item. Nothing is deleted without the user choosing an action, except journaled temps and placeholders that cannot hold user data.
- **feasibility:** full
- **priority:** P0

#### OPS-G011 · Temp and backup naming and hygiene
- **id:** OPS-G011
- **name:** Short, hidden, collision-free temp names that no view shows
- **windows:** n/a (Explorer uses final names)
- **shortcut:** —
- **mac:**
  - **Name:** `.mx-⸢8 base32 chars of the operation id⸥-⸢6 base32 chars counter⸥.tmp` (27 bytes). Backups use `.bak` instead of `.tmp`.
    - It is independent of the original name, so names near `NAME_MAX` never overflow.
    - It uses only characters valid on FAT, exFAT, NTFS and SMB.
    - The random operation id adds 40 bits of entropy per operation, and the counter is unique within it.
  - **Hidden:** the leading dot hides it from `ls` and Finder, and `chflags(UF_HIDDEN)` hides it from Finder and from Windows clients on SMB [K for SMB mapping] (UF_HIDDEN probed on all four local file systems).
  - **Not listed:** MacExplorer views filter `.mx-*.tmp` and `.mx-*.bak` names that match an active or journaled operation, even when hidden items are shown. Unknown matching names (for example from another Mac) are shown dimmed with the tooltip "Temporary file of a MacExplorer operation" [P].
  - **Excluded from indexing and backups:** temps live for seconds to minutes, so exclusion attributes are not worth the cost, with one exception. Temps that last longer than 60 s, such as huge files, get the `com.apple.metadata:com_apple_backup_excludeItem` xattr, which Time Machine honours [K].
  - Cloud temps use the replacement directory outside the synced tree (OPS-G005).
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G012 · Resume interrupted copies
- **id:** OPS-G012
- **name:** "Resume Copy" after cancel, disconnect or crash
- **windows:** No resume. After a network drop (OPS-048) the copy resumes by itself, but after a cancel or a crash the user must copy again and pick "Skip" for existing files [K].
- **shortcut:** —
- **mac:**
  - **Finder parity (verified in the macOS 27 Finder, §0.7):**
    - File > "Resume Copy" (`N158.1`, DE "Kopieren fortsetzen") on a partially copied folder.
    - An offer when the same copy starts again: "A partial copy of the folder “^0” has been detected. Do you want to resume the copy?" (DE "Der Ordner „^0“ wurde nur teilweise kopiert. Möchtest du den Kopiervorgang fortsetzen?").
    - On disconnect: "You can keep a resumable copy and reconnect “^0” to finish copying, or stop the process and keep a partial copy.", with [Keep Resumable Copy] (DE "Fortsetzungsfähige Kopie behalten") and [Keep Partial Copy] (DE "Unvollständige Kopie behalten").
    - Finder stores its state in an authenticated xattr, with a Keychain key and a volume-UUID check. The format is private.
  - **MacExplorer's own resume uses its journal (OPS-G009):**
    - Re-walk the sources.
    - Skip items whose committed destination still matches the journal (size, mtime, inode).
    - Delete leftover temps and restart incomplete files from byte 0. A P2 option continues from the last flushed offset, but only after comparing a SHA-256 of the prefix, because `fcopyfile` has no offset API.
    - Re-check conflicts only for items not yet committed.
    - Entry points: the recovery sheet (OPS-G010), the "Keep Resumable Copy" button of the disconnect and cancel dialogs (OPS-G032, OPS-044), and File > "Resume Copy" on a folder that carries a MacExplorer partial-copy badge.
    - The journal link is stored in an xattr `<bundle-id>.partial-copy` = operation id.
  - **Finder's partial copies:** if Finder's resumable xattr is present (exact xattr name to verify; §0.7), show a "Partial copy (Finder)" badge and a "Resume in Finder" item. That item selects the folder in Finder with `NSWorkspace.activateFileViewerSelecting`, and the user then chooses Finder's File > Resume Copy. There is no API to trigger Finder's resume.
- **design:** Cancel dialogs for large copies offer [Keep Resumable Copy] next to [Stop]. The default stays Windows' "Cancel keeps what was copied" (OPS-044).
- **feasibility:** partial (Finder's own resumable copies can only be handed back to Finder)
- **priority:** P2

#### OPS-G013 · Finder busy and in-progress markers
- **id:** OPS-G013
- **name:** Recognise items that another app is still creating; optionally mark our own
- **windows:** n/a
- **shortcut:** —
- **mac:**
  - **Read:** an item is **busy** when any of these holds:
    - its `com.apple.FinderInfo` has file type `'bzy '` to `'bzy?'`;
    - its creation date equals `kMagicBusyCreationDate` (0x4F3AFDB0 seconds after 1904-01-01);
    - its extended Finder flags (bytes 24–25 of the 32-byte FinderInfo) contain `kExtendedFlagObjectIsBusy` (0x0080) [all three V-local, `Finder.h`];
    - it has type `'brok'` and creator `'MACS'`, which Finder sets on files it is still copying (their creation date is shown as 24 Jan 1984) [K; verify].
  - Busy items are drawn dimmed with a progress badge. They feed OPS-G016 ("still being written").
  - **Write (P2):** while MacExplorer fills an ordinary destination folder under its final name (OPS-G005), it sets `kExtendedFlagObjectIsBusy` on that top-level folder and clears it at the end or in recovery. Finder then treats the folder as incomplete [K: Finder's reaction; verify]. Never set it on the user's source items.
- **design:** —
- **feasibility:** full
- **priority:** P2

---

### 3. Sources that change during the copy (GAP-3)

#### OPS-G014 · Detect a source that changed while it was being copied
- **id:** OPS-G014
- **name:** Before/after identity and size checks on every source file
- **windows:**
  - Explorer copies whatever bytes it reads. There is no "changed during copy" check or message [K; verify].
  - If a writer holds the file open without read sharing, the copy fails with "File In Use" (OPS-067).
  - Browsers write downloads with read sharing (Chrome and Edge use `.crdownload`, Firefox uses `.part`), so Explorer silently copies an incomplete download [K].
- **shortcut:** —
- **mac:**
  - Open the source once (`openat(…, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)`) and copy from that descriptor (`fcopyfile` or `fclonefileat`), so the checks apply to the same inode.
  - **Before the copy:** `fstat` records `st_size`, `st_mtimespec`, `st_ctimespec`, `st_ino`, `st_dev` and `st_flags`.
  - **After the data copy,** the source counts as **changed** if any of these holds:
    - `fstat` on the same fd shows a different size, mtime or ctime;
    - the bytes copied differ from the size at the start (the `COPYFILE_STATE_COPIED` total, or our own byte count). This catches truncation, growth, short reads and revoked descriptors that return EOF;
    - `fstatat` on the path shows a different inode. The file was replaced by an atomic save, so the copy is of an old version.
  - **Resolution limits:** mtime has nanosecond resolution on APFS, 100 ns on SMB, 1 s on HFS+ and 2 s on FAT. A change within one tick at the same size cannot be detected, which is acceptable and documented.
  - **Clones:** the clone is taken at one instant from the fd, so it is consistent by construction and skips the check. A file being written is still stale: if the "busy" heuristics apply (OPS-G016), ask first.
  - **Moves:**
    - Same-volume moves are renames and need no check.
    - For cross-volume moves, a changed source is **never deleted**. It is reported (OPS-G015), and the source's journal entry keeps `sourceDeleted` unset.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G015 · "The file changed while it was being copied" dialog and policy
- **id:** OPS-G015
- **name:** Retry once automatically, then ask
- **windows:** No equivalent (Mac extension). It uses the Windows Interrupted Action layout (OPS-065).
- **shortcut:** Esc = Cancel; ⌘. = Cancel
- **mac:**
  - **First detection:** retry automatically once after 0.5 s into the same temp (the temp is truncated and rewritten). Nothing is shown to the user.
  - **Second detection:** pause the operation and show the sheet from the OPS-065 framework, with the item's icon, name, size and date.

    | Part | EN [P] | DE (du form) [P] |
    |---|---|---|
    | Title | File Changed While Copying | Datei während des Kopierens geändert |
    | Message | “⸢name⸥” changed while it was being copied. The copy might be incomplete. | „⸢name⸥“ wurde während des Kopierens geändert. Die Kopie ist möglicherweise unvollständig. |
    | Hint when the name matches OPS-G016 | It looks like “⸢name⸥” is still being downloaded or written by ⸢App⸥. | „⸢name⸥“ wird anscheinend noch von ⸢App⸥ geladen oder geschrieben. |
    | Buttons | [Try Again] (default) [Skip] [Keep Copy] | [Erneut versuchen] [Überspringen] [Kopie behalten] |
    | Checkbox | Do this for all current items | Für alle aktuellen Elemente übernehmen |

    The finder helper `proc_listpidspath`, from OPS-067, supplies ⸢App⸥.
  - **Keep Copy** publishes the copy as it is. It is flagged in the final summary (OPS-G034) as "may be incomplete", and for a move the source is kept (both exist).
  - **Try Again** restarts the file. If a growing log keeps changing, the user ends the loop with Keep Copy.
  - Each Try Again is capped at 3 automatic re-reads.
- **design:** A Windows-style dialog for a situation Windows does not detect. The Help explains why it appears (downloads, logs, open databases).
- **feasibility:** full
- **priority:** P1

#### OPS-G016 · Busy items: downloads in progress and files being written
- **id:** OPS-G016
- **name:** Pre-flight detection of items that are not finished yet
- **windows:** No detection. Partial downloads have their own extensions and are copied like any file [K].
- **shortcut:** —
- **mac:** An item in the selection is **busy** if any of the following holds.

  | Signal | Producer | Source |
  |---|---|---|
  | package with extension `.download` | Safari: document type "Safari download", `LSTypeIsPackage` | [V-local, Safari Info.plist] |
  | `.crdownload` | Chrome, Edge, Brave, Opera, Vivaldi, Arc (Chromium) | [K] |
  | `.part`, plus a 0-byte file with the final name | Firefox | [K] |
  | `.partial`, `.opdownload`, `.!qB`, `.!ut` | legacy Edge, legacy Opera, qBittorrent, µTorrent | [K] |
  | sibling `~$⸢name⸥`, or `.~lock.⸢name⸥#` | Microsoft Office owner file, LibreOffice lock (the document is open) | [K] |
  | an `NSProgress` published for the item | apps that publish file progress (Safari downloads; our own OPS-051) | `Progress.addSubscriber(forFileURL:withPublishingHandler:)` [V-local header, macOS 10.9]. Subscribe for the selection's parent folders during pre-flight and treat the item as busy until unpublished |
  | `ubiquitousItemIsDownloadingKey == true` | a cloud download in progress | [V-local header] |
  | Finder busy markers | Finder and installers | OPS-G013 |
  | open for writing by another process | any | libproc: `proc_listpidspath` for the path, then `proc_pidinfo(pid, PROC_PIDLISTFDS)` and `PROC_PIDFDVNODEPATHINFO`, checking `fi_openflags & FWRITE`. Run it only on demand (after OPS-G014 detects a change, or for files modified within the last 5 s). Processes of other users return `EPERM` and are ignored |

  - **Pre-flight sheet** when busy items are found (Mac extension) [P]: "⸢n⸥ items are still being downloaded or written." Buttons: [Wait and Copy] waits until the progress is unpublished and the size and mtime are stable for 2 s, with a spinner in the row; [Copy Anyway]; [Skip These].
  - A `.download` package whose download finished is renamed by Safari, so the selection's URL may become invalid. OPS-070 (Item Not Found) then applies.
- **design:** The sheet lists at most 5 names with "and ⸢n⸥ more". The busy badge also appears in views (the VIEW area can reuse it).
- **feasibility:** full
- **priority:** P1

#### OPS-G017 · Consistency warnings for open databases and libraries
- **id:** OPS-G017
- **name:** SQLite WAL files, photo, music and mail libraries, running VMs
- **windows:** None. Files that are open with sharing are copied inconsistently without a warning [K].
- **shortcut:** —
- **mac:**
  - **SQLite:** when a file ending in `.sqlite`, `.db`, `.sqlite3` or `.store` is copied **without** its non-empty `-wal`/`-shm` siblings, warn: "“x.sqlite” has recent changes in “x.sqlite-wal” that are not included." [Include Them] [Copy Only Selected] [Cancel] [P].
  - **Packages open in an app** (`proc_listpidspath` on the package directory): Photos library, Music library, Mail, Parallels `.pvm`, UTM `.utm`, VMware `.vmwarevm`. Warn "“⸢name⸥” is open in ⸢App⸥. A copy made while it's open might not work. Quit ⸢App⸥ first for a reliable copy." [Copy Anyway] [Skip] [Cancel] [P].
  - Finder has a comparable warning for moves, PE84 [V-local]: "Some of the items you are moving are in use by another application. Moving the items can cause problems with the application using them. Are you sure you want to move these items?" (DE "Einige Objekte, die du bewegst, werden von einem anderen Programm verwendet. …").
  - APFS snapshots would give consistent copies, but they need an entitlement that third-party apps cannot get (`com.apple.developer.vfs.snapshot`) [K]. Not planned.
- **design:** —
- **feasibility:** partial (only detection and warnings; there is no consistent-snapshot copy)
- **priority:** P2

---

### 4. File-descriptor budget (GAP-4)

This section builds on **TABS-G11** in `gaps-tabs.md`, which owns the watcher hub (deduplication, tiers, per-volume streams, the 1 024-descriptor watcher budget and diagnostics). It adds new probe results, the copy engine, previews and archives, the handling of `EMFILE`, and the combined stress test.

#### OPS-G018 · Raise the soft descriptor limit at launch
- **id:** OPS-G018
- **name:** setrlimit(RLIMIT_NOFILE) before any framework work
- **windows:** n/a. Windows handle limits are far higher (about 16 million per process) [K].
- **shortcut:** —
- **mac:**
  - **Probed (§0.2):** a LaunchServices-launched app starts with soft 256 and hard unlimited. The limit can be raised to 10240.
  - In `main.swift`, before `NSApplicationMain`: `getrlimit`, then `rlim_cur = min(OPEN_MAX /*10240*/, rlim_max, kern.maxfilesperproc)`, then `setrlimit`. `RLIM_INFINITY` is never used: `setrlimit(2)` still says it is rejected, even though the macOS 27 probe accepted it.
  - Log the initial and final values (`Logger`, category `fd-budget`).
  - If the call fails (MDM restrictions, sandboxed test hosts), `DescriptorBudget` (OPS-G019) sizes its pools from the **actual** limit, and the app must work correctly at 256. This is tested in OPS-G022.
  - Child processes (`Process` for `bsdtar`, `ditto`, `diskutil`) inherit the raised limit, which is harmless. Every descriptor MacExplorer opens uses `O_CLOEXEC`, so children never inherit hundreds of watcher fds. Whether Foundation's `Process` closes inherited fds by itself is not verified [K], so `O_CLOEXEC` is the rule.
  - **No `select()`:** `FD_SETSIZE` is 1024 (probed), and descriptors above it corrupt `fd_set`. Forbid `select` and `FD_SET` with a lint rule and audit dependencies. Use kqueue, Dispatch or `poll`.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G019 · Central descriptor budget across all subsystems
- **id:** OPS-G019
- **name:** `DescriptorBudget` pools, with watchers degrading to FSEvents
- **windows:** n/a
- **shortcut:** —
- **mac:**
  - **Probed costs (§0.3):**
    - vnode `DispatchSource`: 1 descriptor.
    - FSEvents stream: 0 descriptors, **but (path components + 3) with `kFSEventStreamCreateFlagWatchRoot`**.
    - **Consequence for VIEW-204:** its "one FSEvents stream per open location with `…WatchRoot`" must not be implemented as written. At 50 tabs of depth 6 it costs about 450 descriptors, more than the whole default limit. Use WatchRoot only on TABS-G11's **per-volume** streams, whose root is the mount point (about 4–6 descriptors each). Detect renames of individual folders with the identity watchers and bookmark re-resolution (NAV-152, TABS-G11).
  - **`DescriptorBudget` (actor).** Limit L = the soft limit after OPS-G018. Reserve 64 + 10 % of L for AppKit, logging, SQLite and dyld (a CLI baseline was 3 fds; measure the app's baseline at launch with `proc_pidinfo(PROC_PIDLISTFDS)`). The pools:

    | Pool | Share of L | Cap at L = 10240 | Cap at L = 256 | Users |
    |---|---|---|---|---|
    | watchers | 10 % | 1024 (TABS-G11) | 16 | identity vnode sources, network content watchers |
    | copy engine | 40 % | 4096 | 64 | per operation: source and temp fds per file in flight, directory fd stack (OPS-G020), 1 journal fd |
    | previews and thumbnails | 5 % | 512 | 8 | PDFKit documents, ImageIO sources opened by URL, AVAsset readers kept in process [K: which of these keep fds open; measure] |
    | archives | 5 % | 512 | 8 | libarchive handles for browsing zips (LRU of open handles) |
    | misc | the rest | — | — | the app's own SQLite stores (db, wal, shm), sockets, logs |

  - **Tokens:** `acquire(pool)` returns a non-copyable `DescriptorToken` (`~Copyable` struct) that releases in `deinit`. When a pool is exhausted:
    - watchers: the least recently activated tab loses its identity watcher (TABS-G11 fallback);
    - copy engine: parallelism shrinks, and the fd stack collapses;
    - previews: the oldest document closes;
    - archives: the LRU handle closes.

    A request blocks at most 2 s before failing with `EMFILE` semantics (OPS-G021).
  - **Diagnostics:** the TABS-G11 panel also shows the per-pool usage. Debug builds assert when the process fd count exceeds the sum of the pools.
- **design:** Invisible.
- **feasibility:** full
- **priority:** P0

#### OPS-G020 · Bounded descriptors in the copy engine
- **id:** OPS-G020
- **name:** Directory-fd stack cap and bounded parallelism
- **windows:** n/a
- **shortcut:** —
- **mac:**
  - OPS-057's descriptor-relative traversal (`openat`) keeps **one fd per directory level**, so a 400-level tree held 400 fds. The stack is capped at 32 levels.
  - Beyond 32, the engine closes the oldest ancestor fds and re-opens directories by a relative path from the deepest retained ancestor: `openat(fdK, "a/b/c", O_DIRECTORY | O_NOFOLLOW)`, with each relative path chunked below `PATH_MAX` (1024).
  - Symlinks are never followed during re-opening. Each re-opened fd is checked against the recorded `(st_dev, st_ino)` to detect a tree that was changed under the operation. On a mismatch, report OPS-070.
  - Per file in flight: 2 fds (the source and the temp). OPS-047 runs files within one operation sequentially, so an operation needs about 2 + 32 + 1 (journal) fds.
  - Parallel **operations** request from the copy pool. When it is exhausted, a new operation waits with the row text "Waiting…". It does not fail.
  - Directory enumeration (`getattrlistbulk`) holds one fd per directory being read, taken from the same stack.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G021 · EMFILE and ENFILE handling
- **id:** OPS-G021
- **name:** Back off first, then a clear message
- **windows:** ERROR_TOO_MANY_OPEN_FILES (4) "The system cannot open the file." [V-web]. It appears rarely, and inside the generic "An unexpected error…" dialog (OPS-074) [K].
- **shortcut:** —
- **mac:**
  - **Engine** on `EMFILE`:
    1. Release its own cached fds (collapse the fd stack).
    2. Wait for a budget release, up to 2 s.
    3. Retry up to 3 times with 50, 200 and 800 ms delays, halving the parallelism.
    4. Only then show the error.
  - **Watchers** on `EMFILE` degrade to FSEvents without showing anything.
  - **Previews** on `EMFILE` show the preview pane's "can't preview" state with a Retry link.
  - **Message** (sheet in the OPS-065 framework) [P]:
    - EN: "MacExplorer has too many files open." / "Close some tabs or windows, then try again." [Try Again] [Skip] [Cancel].
    - DE: „MacExplorer hat zu viele Dateien geöffnet.“ / „Schließe einige Tabs oder Fenster und versuche es dann erneut.“ [Erneut versuchen] [Überspringen] [Abbrechen].
    - More Details: "Error 24 (EMFILE): Too many open files".
  - **`ENFILE`** (the system-wide table `kern.maxfiles` = 491520 is full): EN "Your Mac has too many files open. Quit apps you aren't using, then try again." / DE „Auf deinem Mac sind zu viele Dateien geöffnet. Beende Apps, die du nicht verwendest, und versuche es dann erneut.“ [P].
  - Every `EMFILE` logs the pool usage and the `proc_pidinfo` count, so leaks can be diagnosed from sysdiagnose logs.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G022 · Descriptor stress test
- **id:** OPS-G022
- **name:** 50 tabs + 10k-file copy + previews at the real 256 limit
- **windows:** — (test requirement)
- **shortcut:** —
- **mac:**
  - Runs from Xcode, Terminal or `xcodebuild` inherit a soft limit of 1048576 (probed from zsh), which hides every bug in this area. The UI test therefore launches the app with the launch argument `-MXTestForceNOFILE 256`. The app then sets `rlim_cur = 256` **instead of raising it** (test builds only).
  - **Run 2** repeats with the normal raise.
  - **Scenario:**
    1. Open 50 tabs on 50 distinct folders at depths 3 to 12, spread over the home volume, a mounted APFS image and a mounted FAT32 image.
    2. Show the preview pane on a PDF in the active tab, and browse 5 zip archives.
    3. Start a copy of 10 000 small files plus one 400-level-deep tree to the FAT32 image, and at the same time a move of 2 000 files from the image to the home volume.
    4. During the copy, rename 5 folders that background tabs show, from outside the app (`FileManager` in the test runner).
  - **Assertions:**
    - no `EMFILE`/`ENFILE` error is shown or logged at error level;
    - all 12 000 items are copied or moved, and their contents are verified with checksums from the runner;
    - the process fd count, sampled every 100 ms with `proc_pidinfo`, stays at or below the limit minus 10 %;
    - background tabs show the external renames within 2 s of being activated;
    - ejecting the images afterwards is not blocked, so no fd leaked.
  - **Also a unit-level test:** 1 000 `acquire` calls on a pool of 16 never exceed 16 and all complete in order.
- **design:** CHECK.md item "Runs correctly at the default 256-descriptor limit".
- **feasibility:** full
- **priority:** P0

---

### 5. Cloud-provider write and move errors (GAP-5)

This section complements DEV-062 (status icons), DEV-066 (downloads), DEV-067 (hydration safety) and DEV-068 (sync errors and conflicts). The DEV entries cover what the views show. The entries here cover what **operations** do and say.

#### OPS-G023 · Know when a destination or source is in a cloud provider
- **id:** OPS-G023
- **name:** Provider detection for operation logic and messages
- **windows:** Explorer knows OneDrive and other Cloud Files API sync roots (cfapi). It names the provider in errors and shows its status icons [K].
- **shortcut:** —
- **mac:**
  - **Per URL:**
    - `URLResourceValues.isUbiquitousItem`;
    - `ubiquitousItemContainerDisplayName` ("the name of this item's container as displayed to users" [V-local header]);
    - path prefixes `~/Library/Mobile Documents/com~apple~CloudDocs` (iCloud Drive) and `~/Library/CloudStorage/⸢Provider⸥-⸢Account⸥` (File Provider domains; PANE and DEV areas);
    - macOS 26 keys `ubiquitousItemIsSyncPausedKey` and `ubiquitousItemSupportedSyncControlsKey` [V-local header].
  - **Provider app, for "Open ⸢Provider⸥":** a table from folder prefix to bundle id: OneDrive `com.microsoft.OneDrive`, Dropbox `com.getdropbox.dropbox`, Google Drive `com.google.drivefs`, Box `com.box.desktop` [K]. iCloud opens System Settings > ⸢Apple Account⸥ > iCloud [K: URL scheme to verify].
  - `NSFileProviderManager.getIdentifierForUserVisibleFile(at:)` is documented for the provider's **own** domain [V-local header comment]. MacExplorer is not the provider, so it must not rely on this.
- **design:** Messages always name the provider ("OneDrive", "iCloud Drive"), as Windows names OneDrive.
- **feasibility:** full
- **priority:** P1

#### OPS-G024 · Offline writes are "queued for upload", not errors
- **id:** OPS-G024
- **name:** Copies into a cloud folder succeed locally; say that the upload is pending
- **windows:**
  - Copying into a OneDrive folder while offline succeeds. The files show the "Sync pending" state, and OneDrive shows "OneDrive processing changes" or a paused state [V-web: the OneDrive status list].
  - The Explorer copy dialog knows nothing about the upload [K].
- **shortcut:** —
- **mac:**
  - Writes into replicated File Provider domains and iCloud Drive land on local disk first. The provider uploads later, so the copy itself normally **succeeds while offline**.
  - MacExplorer reports success. The finished row then changes to "Copied – waiting to upload to ⸢iCloud Drive⸥" [P] (DE „Kopiert – wartet auf Upload zu ⸢iCloud Drive⸥“), using Finder's own badge terms [V-local]: "Waiting to Upload" (DE "Auf Upload warten"), "Uploading" (DE "Hochladen …").
  - The row stays in the File Operations window, collapsed, until the upload completes or the monitor stops (OPS-G025).
  - If sync is paused (`ubiquitousItemIsSyncPaused`, macOS 26), the row reads "Copied – sync is paused for ⸢Provider⸥" [P]. Windows equivalent: "OneDrive paused" [V-web].
- **design:** Never show a red error because the network is down. Show a neutral pending state.
- **feasibility:** full
- **priority:** P1

#### OPS-G025 · Post-copy upload monitoring and deferred errors
- **id:** OPS-G025
- **name:** Watch the copied items until they are uploaded; surface quota and sign-in problems
- **windows:**
  - OneDrive reports these problems itself: a red X means "A red circle with a white cross means that a file or folder can't be synced." It also shows "OneDrive account full, locked or frozen" and "OneDrive not signed in" [V-web].
  - When the account is full, "you won't be able to upload, edit, or sync new files" [V-web].
- **shortcut:** —
- **mac:**
  - After a copy or move into a cloud destination, a lightweight monitor per operation polls the top-level copied items. It clears cached values first, or reads them from fresh URLs.
  - Keys polled: `ubiquitousItemIsUploaded`, `ubiquitousItemIsUploading`, `ubiquitousItemUploadingError` and `ubiquitousItemIsExcludedFromSync` [V-local header].
  - Timing: every 5 s, backing off to 60 s. It stops once everything is uploaded, after 30 minutes, or when the app quits. (For folders the child items are not polled; the folder's own state is used.)
  - An upload error (an `NSError`) is mapped with OPS-G026. The row turns orange and shows "⸢n⸥ items couldn't be uploaded" with a "Show" list. If the app is inactive, a local notification is posted with the provider's action button ([Manage Storage…] for quota).
  - DEV-068 shows the same errors on the items in the views. This entry makes sure they reach the user who started the operation.
- **design:** Same as Finder's badges, but the user who started the copy is told.
- **feasibility:** partial (how quickly errors surface, and how they are coded, depends on each provider)
- **priority:** P1

#### OPS-G026 · Provider error catalogue (mapping table)
- **id:** OPS-G026
- **name:** NSFileProviderError / NSCocoaError ubiquity codes → Windows reference → MacExplorer alert
- **windows:**
  - Explorer shows cloud errors in the Interrupted Action / "An unexpected error…" dialog (OPS-065, OPS-074), with codes such as 0x8007016A "The cloud file provider is not running.", 0x80070185 "The cloud operation was unsuccessful.", 0x8007018B "Access to the cloud file is denied." and 0x800701AA "The cloud operation was not completed before the time-out period expired."
  - The **numbers** are [V-web / winerror.h]. The **texts** are [K].
- **shortcut:** Esc = Cancel
- **mac:**
  - **How errors arrive:**
    1. synchronously as errno or `NSError` from our file calls (for example a read of a dataless file that cannot be materialized, or a write into a disabled or read-only domain);
    2. asynchronously through `ubiquitousItemUploadingErrorKey` / `ubiquitousItemDownloadingErrorKey` (OPS-G025).
  - For every synchronous failure on a ubiquitous item, read `ubiquitousItemDownloadingErrorKey` (reads) or `…UploadingErrorKey` (writes) at once. It usually holds the real `NSFileProviderErrorDomain` cause behind a bare errno such as `EDEADLK`, `EIO` or `EPERM` [K: the exact errno per provider; verify].
  - The Finder texts are [V-local] in EN and DE. The MacExplorer texts are [P], German in the du form.

  | Situation | Detection | Windows reference | MacExplorer message (EN) | DE | Buttons |
  |---|---|---|---|---|---|
  | Storage full | `NSFileProviderError.insufficientQuota` (−1003); `NSUbiquitousFileNotUploadedDueToQuotaError` (4354) | OneDrive "account full" [V-web]; ERROR_DISK_QUOTA_EXCEEDED (1295) [V-web number] | “⸢name⸥” couldn't be uploaded because your ⸢iCloud⸥ storage is full. · Finder: "Insufficient space to complete this operation (quota limit reached)." | „⸢name⸥“ konnte nicht hochgeladen werden, da dein ⸢iCloud⸥-Speicher voll ist. · Finder: „Zu wenig Speicher, um diesen Vorgang abzuschließen (Kontingentgrenze erreicht).“ | [Manage Storage…] (Finder "Speicher verwalten …") [OK] |
  | Signed out / not authenticated | `.notAuthenticated` (−1000) | "OneDrive not signed in" [V-web]; ERROR_CLOUD_FILE_AUTHENTICATION_FAILED (386) | ⸢OneDrive⸥ is signed out. Sign in to ⸢OneDrive⸥, then try again. · Finder: "“^0” is signed out." | ⸢OneDrive⸥ ist abgemeldet. Melde dich bei ⸢OneDrive⸥ an und versuche es dann erneut. · Finder: „„^0“ ist abgemeldet.“ | [Open ⸢OneDrive⸥] / [Sign In…] (Finder "Anmelden …") [Skip] [Cancel] |
  | Provider not running or not installed | `.providerNotFound` (−2001), `.providerDomainNotFound` (−2013), `.applicationExtensionNotFound` (−2014) | 0x8007016A ERROR_CLOUD_FILE_PROVIDER_NOT_RUNNING (362) | ⸢OneDrive⸥ isn't running. Open ⸢OneDrive⸥, then try again. | ⸢OneDrive⸥ wird nicht ausgeführt. Öffne ⸢OneDrive⸥ und versuche es dann erneut. | [Open ⸢OneDrive⸥] [Try Again] [Skip] [Cancel] |
  | Domain disabled by the user | `.domainDisabled` (−2011) | — | Finder: "“^0” is not enabled. To access “^0” click Enable." | Finder: „„^0“ ist nicht aktiviert. Um auf „^0“ zuzugreifen, klicke auf „Aktivieren“.“ | [Enable] (Finder "Aktivieren"; opens System Settings > General > Login Items & Extensions > File Providers [K: URL]) [Cancel] |
  | Temporarily unavailable | `.providerDomainTemporarilyUnavailable` (−2012) | — | Retry automatically (1, 5, 15 s); then: ⸢Provider⸥ is temporarily unavailable. | ⸢Provider⸥ ist vorübergehend nicht verfügbar. | [Try Again] [Skip] [Cancel] |
  | Server unreachable (write) | `.serverUnreachable` (−1004); `NSUbiquitousFileUbiquityServerNotAvailable` (4355) | "Sync pending" | **Not an error:** pending state (OPS-G024) | — | — |
  | Server unreachable (read of an online-only file) | the same codes on `…DownloadingErrorKey` | 0x800701AA ERROR_CLOUD_FILE_REQUEST_TIMEOUT (426); ERROR_CLOUD_FILE_NETWORK_UNAVAILABLE (388) | “⸢name⸥” can't be downloaded because ⸢iCloud Drive⸥ can't be reached. · Finder: "Could not connect to the server." / "The operation can’t be completed because “^0” needs to be downloaded." | „⸢name⸥“ kann nicht geladen werden, da ⸢iCloud Drive⸥ nicht erreichbar ist. · Finder: „Verbindung zum Server konnte nicht hergestellt werden.“ / „Der Vorgang konnte nicht abgeschlossen werden, da das Objekt „^0“ geladen werden muss.“ | [Try Again] [Skip] [Cancel] |
  | Not yet uploaded by another device | `NSUbiquitousFileUnavailableError` (4353) ("the item has not been uploaded to iCloud by the other devices yet" [V-local header]) | ERROR_CLOUD_FILE_NOT_IN_SYNC (377) | “⸢name⸥” isn't available yet because it hasn't finished uploading from another device. | „⸢name⸥“ ist noch nicht verfügbar, da es auf einem anderen Gerät noch nicht vollständig hochgeladen wurde. | [Try Again] [Skip] [Cancel] |
  | Can't be synced | `.cannotSynchronize` (−2005) (the system stops retrying until the item, the OS or the extension changes [V-local header]) | red X "can't be synced" [V-web]; 0x80070185 ERROR_CLOUD_FILE_UNSUCCESSFUL (389) | “⸢name⸥” can't be synced by ⸢Provider⸥. | „⸢name⸥“ kann von ⸢Provider⸥ nicht synchronisiert werden. | [Show in ⸢Provider⸥] [OK] |
  | Read-only shared folder | `EACCES`/`EPERM` and `ubiquitousSharedItemCurrentUserPermissions == .readOnly` [V-local header] | 0x8007018B ERROR_CLOUD_FILE_ACCESS_DENIED (395) | You can't add items to “⸢folder⸥” because it's shared with you as read-only. | Du kannst zu „⸢folder⸥“ keine Objekte hinzufügen, da der Ordner schreibgeschützt mit dir geteilt wird. | [OK] |
  | Deletion rejected (a move out of, or delete in, the cloud) | `.deletionRejected` (−1006) | — | ⸢Provider⸥ didn't allow “⸢name⸥” to be deleted. It was restored. | ⸢Provider⸥ hat das Löschen von „⸢name⸥“ nicht zugelassen. Das Objekt wurde wiederhergestellt. | [OK] |
  | Authentication prompt needed | Finder CS203/CS207 | — | Finder: "Authentication needed to complete this operation." | Finder: „Authentifizierung ist zum Abschließen des Vorgangs erforderlich.“ | [Open ⸢Provider⸥] [Cancel] |
  | Provider internal error | anything else in `NSFileProviderErrorDomain`; Finder CS206 | 0x80070185 | Finder: "Extension internal error." + code in More Details | Finder: „Interner Erweiterungsfehler.“ | [Try Again] [Skip] [Cancel] |
  | Version conflict (macOS 26 sync controls) | `.localVersionConflictingWithServer` (−2015) | — | Only relevant if MacExplorer pauses sync. It does not for copies; mapped to "Provider internal error" | — | — |
  | "Upload blocked" (Office) | — | Office Upload Center "Upload blocked" [K] | n/a (appears in Office apps, not in the file manager) | — | — |

  - Every row has "Do this for all current items" when more items remain. More Details shows the `NSError` domain, the code and the `localizedDescription`, which macOS already localizes.
- **design:** Windows names the provider and gives a code. MacExplorer names the provider and gives an action button, and shows the code only in More Details.
- **feasibility:** partial (the mapping depends on providers returning the documented codes)
- **priority:** P1

#### OPS-G027 · Names, sizes and items that the provider rejects or excludes
- **id:** OPS-G027
- **name:** Provider pre-flight rules and "won't be synced" results
- **windows:**
  - OneDrive and SharePoint reject these characters: `" * : < > ? / \ |`.
  - They reject leading and trailing spaces, and the names `.lock`, `CON`, `PRN`, `AUX`, `NUL`, `COM0`–`COM9` and `LPT0`–`LPT9`.
  - They reject `_vti_` anywhere in a name, `desktop.ini`, and any name starting with `~$`.
  - They sync files of up to **250 GB**.
  - Case-sensitive volumes are not supported on macOS, and the character rules also apply on macOS.

  All of this is [V-web, "Restrictions and limitations in OneDrive and SharePoint"].
- **shortcut:** —
- **mac:**
  - **Pre-flight** when the destination is a OneDrive or SharePoint domain (OPS-G023): apply the rules above (extending OPS-073). Show "OneDrive can't sync some of these items" with a list of reasons, and the buttons [Rename Automatically] (characters replaced by `_`, spaces trimmed) [Copy Anyway] [Skip These] [P].
  - Other providers get rule tables once their documentation is checked. Dropbox, for example, ignores `.DS_Store`, `desktop.ini`, `Icon\r` and `~$*` [K].
  - **Excluded from sync:**
    - `ubiquitousItemIsExcludedFromSyncKey`, macOS 11.3, **read-write**: "locally on disk but won't be available on the server" [V-local header];
    - the provider's `.excludedFromSync` (−2010) [V-local header];
    - Finder's badge "Ignored" (DE "Ignoriert") [V-local];
    - iCloud's `.nosync` name suffix convention [K].

    Excluded items are no error. The operation summary adds "⸢n⸥ items won't be synced by ⸢Provider⸥" [P].
  - Optional context-menu item "Exclude from Sync" / "Include in Sync", which writes that key (P2, coordinated with DEV-064/065).
- **design:** —
- **feasibility:** full (OneDrive rules); partial (other providers)
- **priority:** P2

#### OPS-G028 · Provider-side renames and conflict copies
- **id:** OPS-G028
- **name:** Follow items that the provider renames after the copy
- **windows:** OneDrive resolves collisions from two devices by keeping both, adding the computer name ("name-⸢PC⸥.ext") [K].
- **shortcut:** —
- **mac:**
  - iCloud Drive renames a colliding item to "⸢name⸥ 2" [K], Dropbox creates "⸢name⸥ (⸢Device⸥'s conflicted copy ⸢date⸥)" [K], and a provider may report `.filenameCollision` (−1001) [V-local header].
  - For up to 60 s after a copy into a cloud destination, the operation tracks its top-level items by file identity (`fileResourceIdentifier` and inode) through FSEvents rename events.
  - When the provider renames one, MacExplorer updates the selection, the undo records (OPS-109) and the operation summary: "⸢iCloud Drive⸥ renamed “Report.pdf” to “Report 2.pdf” because an item with that name already exists." [P]
  - **Unresolved conflicts:** `ubiquitousItemHasUnresolvedConflictsKey` [V-local header] leads to DEV-068's "Resolve Conflicts…" (`NSFileVersion.unresolvedConflictVersionsOfItem(at:)`).
- **design:** —
- **feasibility:** partial (only renames that happen while the tracker runs are followed)
- **priority:** P2

---

### 6. Damaged and disconnected media (GAP-6)

#### OPS-G029 · Classification of read, write and device errors
- **id:** OPS-G029
- **name:** errno → error class → dialog (replaces the generic OPS-074 for media errors)
- **windows:** Explorer shows specific messages for media errors: "Can't read from the source file or disk." and, inside the unexpected-error dialog, "Error 0x80070570: The file or directory is corrupted and unreadable." or "Error 0x80070017: Data error (cyclic redundancy check)." [the message texts are V-web; the dialog framing is K].
- **shortcut:** —
- **mac:** The classifier looks at the errno, the **phase** (data read, metadata read, write, flush) and the volume state (mounted, network, removable).

  | errno / condition | Phase | Class | Windows reference (EN [V-web], DE [K]) | Handling |
  |---|---|---|---|---|
  | `EIO` (5) | source data read | **readFailed** | ERROR_CRC 23 "Data error (cyclic redundancy check)." / „Datenfehler (CRC-Prüfung).“; ERROR_READ_FAULT 30 "The system cannot read from the specified device." | OPS-G030 after the retries of OPS-G033 |
  | `EIO` | open, fstat, readdir, getattrlistbulk, readlink, getxattr (metadata) | **corrupt** | ERROR_FILE_CORRUPT 1392 "The file or directory is corrupted and unreadable." / „Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.“ | OPS-G031 |
  | `EIO` | destination write or flush | **writeFailed** | ERROR_WRITE_FAULT 29 "The system cannot write to the specified device." / „Das System kann auf das angegebene Gerät nicht schreiben.“ | "Can't write to the destination disk." [P], retry once, then [Try Again] [Skip] [Cancel] |
  | `EDEVERR` (83) | any | **deviceError** | ERROR_IO_DEVICE 1117 "The request could not be performed because of an I/O device error." / „Die Anforderung konnte wegen eines E/A-Gerätefehlers nicht ausgeführt werden.“ | OPS-G030 variant |
  | `ENXIO` (6), `ENODEV` (19) | any | **deviceGone** | ERROR_DEVICE_REMOVED 1617 "The device has been removed." / „Das Gerät wurde entfernt.“; ERROR_DEVICE_NOT_CONNECTED 1167 "The device is not connected." | OPS-G032 |
  | `EPWROFF` (82) | any | **deviceNotReady** | ERROR_NOT_READY 21 "The device is not ready." / „Das Gerät ist nicht bereit.“ | OPS-G032 (wait) |
  | `EBADF` (9) on a descriptor the engine opened | any | if the volume is gone (`statfs` fails, or it is missing from `getfsstat`): **deviceGone**; otherwise an internal bug: OPS-074 plus a fault log | — | OPS-G032 or OPS-074 |
  | read returns 0 before the expected size | data | the device is gone (revoked vnode) → **deviceGone**; otherwise **changed** (OPS-G014) | — | — |
  | `ENOTCONN` (57), `ESTALE` (70), `ECONNRESET`, `ENETRESET`, `ETIMEDOUT` on smbfs, afpfs, nfs or webdav | any | **networkLost** | ERROR_NETNAME_DELETED 64 "The specified network name is no longer available." / „Der angegebene Netzwerkname ist nicht mehr verfügbar.“ | OPS-048 (wait for the network), then this message |
  | `ETIMEDOUT` on local USB or optical media | data | **readFailed** after a retry | ERROR_SEM_TIMEOUT 121 "The semaphore timeout period has expired." [V-web] | OPS-G033 |
  | `EINTR` | any | transient | — | retry without telling the user |

  macOS has no `EINTEGRITY` (checked against `sys/errno.h` [V-local]). APFS metadata checksum failures surface as `EIO` [K].
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G030 · "Can't read from the source file or disk"
- **id:** OPS-G030
- **name:** Specific read-error dialog with a Disk Utility hint
- **windows:**
  - An Interrupted Action dialog with the item, the text "Can't read from the source file or disk." and [Try Again] [Skip] [Cancel] [K; verify on 25H2].
  - Windows XP's wording was "Cannot read from the source file or disk." [K].
  - The German Windows wording is not verified. The proposal „Aus der Quelldatei bzw. vom Quelldatenträger kann nicht gelesen werden.“ is [P].
- **shortcut:** Esc = Cancel
- **mac:**
  - Uses the OPS-065 framework: the item row (icon, name, size, date).
  - **Terminology mode "Windows"** (PANE-168): title "Interrupted Action" (DE „Unterbrochene Aktion“ [K]); message "Can't read from the source file or disk." (DE [P] above).
  - **Mac mode** [P]: "“⸢name⸥” can't be read from “⸢Volume⸥”." / DE „„⸢name⸥“ kann nicht von „⸢Volume⸥“ gelesen werden.“
  - **Both modes, informative text** [P]: "The disk may be damaged. You can check it with First Aid in ⸢Disk Utility⸥." / DE „Das Medium ist möglicherweise beschädigt. Du kannst es mit „Erste Hilfe“ im ⸢Festplattendienstprogramm⸥ überprüfen.“ The app's name comes from `FileManager.default.displayName(atPath:)` for `com.apple.DiskUtility` (German name „Festplattendienstprogramm“, "First Aid" = „Erste Hilfe“ [V-local, Disk Utility tables]).
  - **Buttons:** [Try Again] (default) [Skip] [Cancel] and "Do this for all current items". A secondary [Open Disk Utility] leaves the operation paused.
  - **More Details:** "Error 5 (EIO): Input/output error", the byte offset of the failure, and the attempts made (OPS-G033).
  - **Finder reference for the same condition** [V-local]: "The Finder can’t complete the operation because some data in “^0” can’t be read or written. (Error code -36)" / DE „Der Finder konnte diesen Vorgang nicht abschließen, da einige Daten in „^0“ nicht gelesen oder geschrieben werden konnten. (Fehler: -36)“. Mac users know this as "error -36", so show "(Error code -36)" in Mac mode's More Details.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G031 · "The file or directory is corrupted and unreadable"
- **id:** OPS-G031
- **name:** Metadata-level corruption message (0x80070570 equivalent)
- **windows:** "Error 0x80070570: The file or directory is corrupted and unreadable." appears inside the unexpected-error dialog [the text is V-web, 1392; the framing is K]. German „Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.“ [K]. Windows suggests chkdsk elsewhere.
- **shortcut:** —
- **mac:**
  - This is shown when OPS-G029 classifies **corrupt** (EIO on metadata calls).
  - EN "The file or directory is corrupted and unreadable." (Windows wording, used in both modes). DE „Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.“ The same First Aid hint as OPS-G030 follows.
  - Skipping a corrupt **folder** skips its subtree. The summary (OPS-G034) lists it as "⸢folder⸥ – contents not copied".
  - Three or more corrupt or read-failed items on the same device in a row lead to the escalation in OPS-G033.
  - A File Explorer-style "Scan and fix" is PANE-147 (Error checking via `diskutil verifyVolume` / `repairVolume`). The dialog links to it as [Check Disk…] when PANE-147 is available, and otherwise to Disk Utility.
- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G032 · Device removed or not ready during an operation
- **id:** OPS-G032
- **name:** Pause, wait for the same volume, resume
- **windows:** Unplugging a USB drive during a copy gives "The device is not ready." or "The device has been removed." [K for the dialog; the texts are V-web]. The user picks Try Again, Skip or Cancel, and nothing resumes by itself [K].
- **shortcut:** —
- **mac:**
  - **Detect:** DiskArbitration `DARegisterDiskDisappearedCallback`, `NSWorkspace.didUnmountNotification`, and the classes deviceGone and deviceNotReady of OPS-G029.
  - **Behaviour:**
    - The operation pauses. Its row reads "Waiting for “⸢Volume⸥”…" [P] (DE „Warten auf „⸢Volume⸥“ …“).
    - The journal stays open, and partial temps are recorded (OPS-G009).
    - A sheet [P]:
      - EN: "“⸢Volume⸥” was disconnected." / "Reconnect it to continue, or stop and keep the items copied so far."
      - DE: „„⸢Volume⸥“ wurde getrennt.“ / „Schließe es wieder an, um fortzufahren, oder stoppe den Vorgang und behalte die bisher kopierten Objekte.“
      - Buttons: [Keep Resumable Copy] (DE „Fortsetzungsfähige Kopie behalten“, Finder's term [V-local]) · [Stop]. Stop means keep the partial copy, like Finder's "Keep Partial Copy".
  - **Reconnect:** when a volume with the same `volumeUUIDString` mounts again, the operation resumes through OPS-G012. Committed items are skipped, and the current file restarts.
  - **Moves:** sources on a vanished source volume are untouched, and destinations on a vanished destination volume are unknown until reconnect. Recovery rules apply (OPS-G010).
  - The system's own "Disk Not Ejected Properly" notification appears as well. MacExplorer does not duplicate it.
- **design:** Windows-like wording in the Windows terminology mode ("The device has been removed."), and volume names in Mac mode.
- **feasibility:** full
- **priority:** P0

#### OPS-G033 · Retry with a smaller block size; rescue copy; escalation
- **id:** OPS-G033
- **name:** Bounded automatic retries for flaky media
- **windows:** No automatic retries beyond the driver's own. Try Again repeats the whole file [K].
- **shortcut:** —
- **mac:**
  - **Retry 1**, automatic after 1 s: the same file with a smaller copy block size, `copyfile_state_set(state, COPYFILE_STATE_BSIZE, 64 KiB)` [V-local, `man copyfile`: "Get or set the copy blocksize"]. Some USB bridges and SD readers time out on large reads [K].
  - **Retry 2:** only when the user clicks Try Again. It uses a 4 KiB block size.
  - **Rescue copy (P2, off by default):** More Details offers [Copy Readable Parts]. A custom `pread` loop reads 4 KiB blocks, fills unreadable blocks with zeros (up to a cap of 64 MiB), records the bad ranges in the summary and in an xattr `<bundle-id>.damaged-ranges` on the copy, and names the result "⸢name⸥ (damaged).⸢ext⸥" [P]. This is a Mac extension; nothing like it exists on Windows.
  - **Escalation:** three read-failed or corrupt items in a row on the same device lead to a sheet [P]:
    - EN: "Several items on “⸢Volume⸥” can't be read. The disk might be failing." DE: „Mehrere Objekte auf „⸢Volume⸥“ können nicht gelesen werden. Das Medium ist möglicherweise defekt.“
    - Buttons: [Skip All Unreadable Items] [Stop] [Open Disk Utility].
    - It adds the drive's SMART status when `diskutil info -plist ⸢bsd⸥` reports it as failing [K: key name `SMARTStatus`; verify].
- **design:** —
- **feasibility:** full (retries, escalation); partial (rescue mode reads only what the driver returns)
- **priority:** P1

#### OPS-G034 · Summary of skipped and failed items; Disk Utility link
- **id:** OPS-G034
- **name:** One end-of-operation report instead of lost information
- **windows:** Explorer shows errors one at a time. Once the user picks Skip, nothing records what was skipped, and no summary appears at the end [K].
- **shortcut:** ⌘C in the list copies the selected rows
- **mac:**
  - When an operation ends with skipped, failed, "may be incomplete" (OPS-G015), "won't be synced" (OPS-G027) or renamed-by-provider (OPS-G028) items, its row stays and shows "⸢n⸥ items couldn't be copied" (plural variants).
  - The row expands to a table: Name · Folder · Reason. Reasons are localized from OPS-G029 and G026.
  - Buttons: [Show in MacExplorer] (a search-results style tab of the listed items that still exist), [Copy List] (text), [Save Report…] (a `.txt` or `.csv` report with paths, reasons, errno and the operation id).
  - [Open Disk Utility] is added when a reason is a media error. There is no public API to preselect a disk or start First Aid, so the hint says "Select “⸢Volume⸥” and click First Aid." (DE „Wähle „⸢Volume⸥“ aus und klicke auf „Erste Hilfe“.“) [P].
  - Rows are fed from the journal (OPS-G009), so the report survives a crash too.
- **design:** It lives in the File Operations window. For long background operations, a notification is posted (OPS-050).
- **feasibility:** full
- **priority:** P1

---

### 7. Central EN/DE message and terminology catalogue (GAP-7)

#### OPS-G035 · String Catalog architecture
- **id:** OPS-G035
- **name:** One localization system for all areas: tables, keys, terminology tables, fallback
- **windows:** Windows localizes by MUI resource DLLs per language (for example `%SystemRoot%\System32\de-DE\shell32.dll.mui` and `windows.storage.dll.mui`). A language missing a resource falls back to en-US [K].
- **shortcut:** —
- **mac:**
  - **Catalogs:** `Localizable.xcstrings` per module. Swift Package targets use `defaultLocalization: "en"` in `Package.swift`, and resources `.process("Resources")`, looked up through `bundle: .module`.
  - **Terminology:** `Terms-Windows.xcstrings` and `Terms-Mac.xcstrings` (identical key sets) hold everything that differs by the PANE-168 terminology mode. `InfoPlist.xcstrings` holds the TCC usage descriptions and `CFBundleDisplayName`.
  - **Keys** are semantic and area-prefixed: `ops.conflict.title`, `ops.error.readFailed.message`, `nav.goto.notFound.title`. Every lookup passes an English `defaultValue` and a translator comment:
    ```swift
    String(localized: "ops.conflict.title", defaultValue: "Replace or Skip Files",
           table: "Localizable", bundle: .module,
           comment: "Title of the batch name-collision dialog (OPS-059)")
    ```
    `defaultValue` guarantees an English result at runtime, even if a German entry is missing. Without it, a semantic key would show the raw key.
  - **Terminology lookup:** `Terminology.string(_ key:)` picks `Terms-Windows` or `Terms-Mac` from the current mode. When the mode changes, menus and visible views update live through an observable setting, with no relaunch.
  - **No sentence composition:** never build sentences from term fragments. German case and gender break them ("in den Papierkorb legen" vs "Papierkorb entleeren"). Sentences that contain a mode-dependent term exist **whole** in both terminology tables.
  - **Language:**
    - The UI follows the system language and the per-app language set in System Settings > General > Language & Region > Applications.
    - `CFBundleDevelopmentRegion = en`. Localizations: en, de. More can be added without code changes.
    - An unsupported language shows English. `de-AT`, `de-CH` and `de-LI` use German [K: Bundle language matching; verify de-CH].
    - There is no in-app language picker (Mac convention). Settings > General shows "Language: follows macOS" with a button that opens the per-app language setting [P].
  - **Plurals:** String Catalog plural variations (`one` / `other` for en and de) for every count string. Zero gets its own key ("No items").
  - **Formatters:** numbers, sizes, dates, durations and percentages use `Locale.autoupdatingCurrent` through Foundation formatters (`ByteCountFormatter`, `Date.FormatStyle`, `Duration.UnitsFormatStyle`, `.percent`), never string concatenation.
  - **System error text** (`localizedDescription`) is already localized by macOS. It is shown only in More Details.
  - **The glossary** (OPS-G036) is committed as data, `Localization/Glossary.json`, and read by the lint tests (OPS-G040).
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G036 · Terminology glossary (Windows, Finder, MacExplorer)
- **id:** OPS-G036
- **name:** One verified term list with both terminology modes
- **windows:** See the table.
- **shortcut:** —
- **mac:**
  - All Finder German terms are [V-local] (macOS 27 Finder, AppKit and Foundation tables) unless marked otherwise. Windows German terms are [V-web] where a Microsoft German support page confirmed them in this session, and otherwise [K].
  - "Windows mode" and "Mac mode" are the PANE-168 settings. Entries marked **decision** need confirming in PLAN.md.
  - General rule used below: **system verbs and standard macOS commands keep the Mac term in both modes** (Edit menu, Undo, Paste, Settings, Try Again), and **Explorer concepts follow the mode**.

  | Concept | Windows EN | Windows DE | Finder EN | Finder DE | MacExplorer Windows mode (EN / DE) | MacExplorer Mac mode (EN / DE) |
  |---|---|---|---|---|---|---|
  | The file manager | File Explorer | Datei-Explorer [V-web] | Finder | Finder | MacExplorer / MacExplorer | same |
  | The computer | This PC | Dieser PC [V-web] | Computer (Go menu) | Computer | **This Mac / Dieser Mac** (decision: the device is a Mac; PANE-168's "This PC" conflicts) | This Mac / Dieser Mac |
  | Start page | Home | Start [V-web] | — | — | Home / Start | Home / Start |
  | User's home folder | (user folder) | Benutzerordner [K] | Home (Go menu) | Benutzerordner | ⸢user name⸥ / ⸢user name⸥ (`localizedName`) | same |
  | Pinned folders | Quick access | Schnellzugriff [V-web] | Favorites (sidebar) | Favoriten [K] | Quick access / Schnellzugriff | Favorites / Favoriten |
  | Pin / Unpin | Pin to Quick access / Unpin from Quick access | An Schnellzugriff anheften / Von Schnellzugriff lösen [V-web] | Add to Sidebar | Zur Seitenleiste hinzufügen | Pin to Quick access / An Schnellzugriff anheften | Add to Sidebar / Zur Seitenleiste hinzufügen |
  | Recent items | Recent (files) | Zuletzt verwendet(e Dateien) [V-web] | Recents | Zuletzt benutzt | Recent / Zuletzt verwendet | Recents / Zuletzt benutzt |
  | Photo location | Gallery | Katalog [K] | — (Finder's *view* "as Gallery" = „Als Galerie“) | — | Gallery / Katalog | Gallery / Katalog (never „Galerie“, which is Finder's view name) |
  | Deleted-items folder | Recycle Bin | Papierkorb [K] | Trash | Papierkorb | Recycle Bin / Papierkorb (PANE-168 default decision) | Trash / Papierkorb |
  | Delete to it | Delete | Löschen [V-web] | Move to Trash | In den Papierkorb legen | Delete / Löschen | Move to Trash / In den Papierkorb legen |
  | Delete permanently | Permanently delete | Endgültig löschen [K] | Delete Immediately… | Sofort löschen … | Permanently Delete / Endgültig löschen | Delete Immediately… / Sofort löschen … |
  | Empty it | Empty Recycle Bin | Papierkorb leeren [K] | Empty Trash | Papierkorb entleeren | Empty Recycle Bin / Papierkorb leeren | Empty Trash / Papierkorb entleeren |
  | Restore from it | Restore | Wiederherstellen [K] | Put Back | Zurücklegen | Restore / Wiederherstellen | Put Back / Zurücklegen |
  | Item information | Properties | Eigenschaften [V-web] | Get Info | Informationen | Properties / Eigenschaften | Get Info / Informationen |
  | Right pane 1 | Details pane | Detailbereich [V-web] | — | — | Details pane / Detailbereich | Details pane / Detailbereich |
  | Right pane 2 | Preview pane | Vorschaubereich [V-web, Windows 11] (Windows 10: Vorschaufenster [K]) | Preview | Vorschau („„Vorschau“ ausblenden“) | Preview pane / Vorschaubereich | Preview / Vorschau |
  | Left pane | Navigation pane | Navigationsbereich [V-web] | Sidebar | Seitenleiste | Navigation pane / Navigationsbereich | Sidebar / Seitenleiste |
  | Path field | Address bar | Adressleiste [V-web] | (Path bar, a different control) | Pfadleiste | Address bar / Adressleiste | Address bar / Adressleiste |
  | Top bar | Command bar | Befehlsleiste [V-web] | Toolbar | Symbolleiste | Toolbar / Symbolleiste (it is an `NSToolbar`) | same |
  | Tab | Tab | Registerkarte [V-web] | Tab | Tab („Neuer Tab“) | Tab / Tab (TABS decision) | same |
  | A file-system object | item | Element [V-web] | item | Objekt | item / Element | item / Objekt |
  | Extension | file name extension | Dateinamenerweiterung [V-web] | filename extension | Suffix („Alle Dateinamensuffixe einblenden“) | extension / Dateinamenerweiterung | extension / Suffix |
  | Link file | shortcut | Verknüpfung [K] | alias | Alias | Shortcut / Verknüpfung | Alias / Alias |
  | Create it | Create shortcut | Verknüpfung erstellen [K] | Make Alias | Alias erzeugen | Create Shortcut / Verknüpfung erstellen | Make Alias / Alias erzeugen |
  | Reveal | Open file location | Dateispeicherort öffnen [K] | Show in Enclosing Folder | In übergeordnetem Ordner anzeigen | Open File Location / Dateispeicherort öffnen | Show in Enclosing Folder / In übergeordnetem Ordner anzeigen |
  | Copy path | Copy as path | Als Pfad kopieren [K] | Copy as Pathname | Als Pfadname kopieren | Copy as Path / Als Pfad kopieren | Copy as Pathname / Als Pfadname kopieren |
  | Compress | Compress to ZIP file | In ZIP-Datei komprimieren [K] | Compress | Komprimieren | Compress to ZIP File / In ZIP-Datei komprimieren | Compress / Komprimieren |
  | Paste | Paste | Einfügen [V-web] | Paste | Einsetzen | **Paste / Einsetzen** (system verb) | same |
  | Paste an item | — | — | Paste Item | Objekt einsetzen | Paste Item / Element einsetzen | Paste Item / Objekt einsetzen |
  | Move | Move (to) | Verschieben [K] | Move | Bewegen („Objekte hierherbewegen“) | Move / Verschieben | Move / Bewegen |
  | Undo | Undo | Rückgängig [K] | Undo | Widerrufen („%@ widerrufen“) | **Undo / Widerrufen** (system verb) | same |
  | Redo | Redo | Wiederholen [K] | Redo | Wiederholen | Redo / Wiederholen | same |
  | Retry button | Try Again | **Wiederholen** [K] | Try Again | Erneut versuchen | **Try Again / Erneut versuchen** (both modes: „Wiederholen“ is Redo on the Mac) | same |
  | Skip / Cancel | Skip / Cancel | Überspringen / Abbrechen [K] | Skip / Cancel | Überspringen / Abbrechen | same | same |
  | Continue (elevation) | Continue | Weiter [K] | Continue | Fortfahren [K] | Continue / Fortfahren | same |
  | Replace / Keep both | Replace / (both check boxes) | Ersetzen / beide [K] | Replace / Keep Both | Ersetzen / Beide behalten (AppKit) | Replace / Ersetzen; Keep Both / Beide behalten | same |
  | Apply to all | Do this for all current items | [K, exact text unverified] | Apply to All | Für alle | Do this for all current items / Für alle aktuellen Elemente übernehmen [P] | Apply to All / Für alle |
  | Disclosure | More details / Fewer details | Mehr Details / Weniger Details [K] | — | — | same as Windows | same |
  | Progress window | (file operation dialog) | — | Show Progress Window | Fortschrittsfenster einblenden | File Operations / Dateivorgänge [P] | Progress / Fortschritt [P] |
  | New folder | New folder | Neuer Ordner [K] | New Folder | Neuer Ordner | New Folder / Neuer Ordner | same |
  | Rename | Rename | Umbenennen [V-web] | Rename | Umbenennen | same | same |
  | Hidden | Hidden items | Ausgeblendete Elemente [V-web] | invisible | unsichtbar (FI16) | Hidden items / Ausgeblendete Elemente | Hidden Files / Unsichtbare Dateien [P] |
  | Check boxes | Item check boxes | Element-Kontrollkästchen [V-web] | — | — | Item Check Boxes / Element-Kontrollkästchen | same |
  | Options | Folder Options (dialog), "Ordner- und Suchoptionen ändern" | Ordner- und Suchoptionen [V-web] | Settings… | Einstellungen … | Settings… / Einstellungen … (⌘,), pane "Folder Options / Ordneroptionen" | Settings… / Einstellungen … |
  | Quick preview | — (PowerToys Peek) | — | Quick Look | Schnellansicht | Quick Look / Schnellansicht | same |
  | Storage device | drive / disk | Laufwerk / Datenträger [K] | volume / disk | Volume / Medium | Drive / Laufwerk | Volume / Volume |
  | Eject | Eject | Auswerfen [K] | Eject | Auswerfen | same | same |
  | Network connect | Map network drive | Netzlaufwerk verbinden [K] | Connect to Server… | Mit Server verbinden … | Map Network Drive… / Netzlaufwerk verbinden … | Connect to Server… / Mit Server verbinden … |
  | Share | Share (Win 11) | Teilen [K]; Freigeben (Win 10) [V-web] | Share… | Teilen … | Share… / Teilen … | same |
  | Selection | Select all / Select none / Invert selection | Alles auswählen / Nichts auswählen / Auswahl umkehren [K] | Select All / Deselect All | Alles auswählen / Auswahl aufheben | Select All / Alles auswählen; Select None / Nichts auswählen; Invert Selection / Auswahl umkehren | Deselect All / Auswahl aufheben for "Select none" |
  | Context menu | context menu, "Show more options" | Kontextmenü, „Weitere Optionen anzeigen“ [V-web] | shortcut menu | Kontextmenü [K] | same as Windows | same |
  | Kind column | Type | Typ [K] | Kind | Art | Type / Typ | Kind / Art |
  | Tags | Tags | Markierungen [K] | Tags | Tags | Tags / Tags (they are Finder tags) | same |
  | Duplicate | — | — | Duplicate | Duplizieren | Duplicate / Duplizieren | same |
  | Standard folders | Desktop, Documents, Downloads, Pictures, Music, Videos | Desktop, Dokumente, Downloads, Bilder, Musik, Videos [K] | Desktop, Documents, Downloads, Pictures, Music, Movies | Schreibtisch, Dokumente, Downloads, Bilder [K], Musik [K], Filme [K] | **always `URLResourceValues.localizedName`** (NAV-161) | same |

- **design:** The glossary is also part of the user documentation ("Windows terms and their Mac equivalents").
- **feasibility:** full
- **priority:** P0

#### OPS-G037 · German and English style rules
- **id:** OPS-G037
- **name:** Address form, quotes, ellipsis, capitalization, placeholders
- **windows:** Microsoft German addresses the user formally („Sie“; for example „Wenn Sie die Datei ablegen…“ on the German shortcuts page [V-web]). Windows EN uses straight apostrophes [K].
- **shortcut:** —
- **mac:** These rules are binding for every catalog entry and are checked by OPS-G040.
  1. **Address form: „du“** in both terminology modes. This is a decision that agrees with NAV-G022 in `gaps-nav.md`. Evidence: macOS 27 Finder uses „Möchtest du …“ and „Du kannst …“ [V-local]. The system dialogs around the app (TCC prompts, save panels) use „du“, so „Sie“ strings next to them would read as foreign. Windows strings in „Sie“ form are rewritten, not copied.
  2. **Quotes:** EN “…” and ‘…’ (curly; Finder: “^0” [V-local]). DE „…“ and ‚…‘ [V-local]. Never ASCII quotes around placeholders.
  3. **Apostrophe:** ’ (U+2019) in EN contractions ("can’t"), as in Finder [V-local].
  4. **Ellipsis:** "…" (U+2026), never "...". German Apple style puts a **space before the ellipsis** in menu items that ask for input: „Gehe zu Ordner …“, „Mit Server verbinden …“, „Sofort löschen …“, „Einstellungen …“, „Teilen …“ [V-local]. English has no space ("Connect to Server…"). The same German spacing applies to progress texts („Warten auf Netzwerk …“).
  5. **Capitalization:** EN menu items and buttons in title case (HIG). Dialog messages in sentence case. EN Windows-mode names keep Windows' sentence case only where a string is shown as a *quotation* of Windows (for example "New folder" as the default folder name, OPS-095). DE follows normal German capitalization.
  6. **Button titles are verbs** (HIG). Windows' [Yes] / [No] become verbs where the entry says so (OPS-088). Otherwise keep "Ja" / "Nein".
  7. **Placeholders:** positional (`%1$@`, `%2$lld`) whenever a string has more than one, so German can reorder them. Counts always use plural variations.
  8. **Gender-neutral phrasing:** rephrase to avoid forms like Finder's „eines:einer Admin“ [V-local], for example „mit Administratorrechten“.
  9. **Key names in text:** use symbols (⌘ ⌥ ⌃ ⇧). German prose uses Apple's names („Befehlstaste“, „Wahltaste“, „Control-Taste“, „Umschalttaste“) [K], never "Strg" or "Alt".
  10. **Percent:** use the formatter output (`.percent` gives "45 %" with a narrow no-break space in de-DE [K: verify the exact space character]). Never hard-code "%".
  11. **Units:** `ByteCountFormatter` (decimal, `.file`), so "1,5 MB" appears in de-DE.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G038 · Message catalogue for the OPS area
- **id:** OPS-G038
- **name:** Keys, English, German, and verification status
- **windows:** English strings come from `ops.md` (Windows 11 wording) unless marked [P]. German is the MacExplorer form (du), which is identical to Windows German where Windows uses impersonal wording.
- **shortcut:** —
- **mac:**
  - (W) and (M) mark strings that differ by terminology mode. They live in `Terms-Windows` / `Terms-Mac`, and the Mac-mode German is given after "M:".
  - The status column gives the source of the German, and the English source where it matters.

  | Key | EN | DE (MacExplorer) | Status |
  |---|---|---|---|
  | ops.progress.copying (W/M, plural) | Copying %1$lld items from %2$@ to %3$@ | %1$lld Elemente werden von %2$@ nach %3$@ kopiert · M: %1$lld Objekte werden von %2$@ nach %3$@ kopiert | DE K (Windows form); Finder "Kopieren von ^0 Objekten nach „^2“" [V-local] |
  | ops.progress.moving (W/M) | Moving %1$lld items from %2$@ to %3$@ | … werden von %2$@ nach %3$@ verschoben · M: … bewegt | K / [V-local] (Finder „Bewegen“) |
  | ops.progress.deleting | Deleting %lld items | %lld Elemente werden gelöscht · M: %lld Objekte werden gelöscht | M: [V-local] Finder |
  | ops.progress.discovering | Discovering items… | Elemente werden ermittelt … | K |
  | ops.progress.calculating | Calculating… | Wird berechnet … | P (Finder: „Verbleibende Zeit berechnen …“ [V-local]) |
  | ops.progress.percent | %@ complete | %@ abgeschlossen | K |
  | ops.progress.paused | Paused – %@ complete | Angehalten – %@ abgeschlossen | P (Finder „wurde angehalten“ [V-local]) |
  | ops.progress.timeRemaining | Time remaining: %@ | Verbleibende Zeit: %@ | K |
  | ops.progress.itemsRemaining (plural) | Items remaining: %1$lld (%2$@) | Verbleibende Elemente: %1$lld (%2$@) | K |
  | ops.progress.speed | Speed: %@/s | Geschwindigkeit: %@/s | K |
  | ops.progress.more / .fewer | More details / Fewer details | Mehr Details / Weniger Details | K |
  | ops.progress.finishing | Finishing… | Wird abgeschlossen … | P (OPS-G008) |
  | ops.progress.waitingNetwork | Waiting for network… | Warten auf Netzwerk … | P |
  | ops.progress.waitingVolume | Waiting for “%@”… | Warten auf „%@“ … | P |
  | ops.progress.uploadPending | Copied – waiting to upload to %@ | Kopiert – wartet auf Upload zu %@ | P (Finder "Auf Upload warten" [V-local]) |
  | ops.conflict.title | Replace or Skip Files | Dateien ersetzen oder überspringen | K |
  | ops.conflict.header.one | The destination already has a file named “%@” | Das Ziel enthält bereits eine Datei namens „%@“ | K |
  | ops.conflict.header.other (plural) | The destination has %lld files with the same names | Das Ziel enthält %lld Dateien mit denselben Namen | K |
  | ops.conflict.replace (plural) | Replace the file / files in the destination | Die Datei / Dateien im Ziel ersetzen | K |
  | ops.conflict.skip (plural) | Skip this file / these files | Diese Datei / Diese Dateien überspringen | K |
  | ops.conflict.decide (plural) | Compare info for both files / Let me decide for each file | Info für beide Dateien vergleichen / Für jede Datei einzeln entscheiden | K |
  | ops.conflicts.title (plural) | %lld File Conflicts | %lld Dateikonflikte (one: 1 Dateikonflikt) | K |
  | ops.conflicts.question | Which files do you want to keep? | Welche Dateien möchtest du behalten? | P (du form of K) |
  | ops.conflicts.hint | If you select both versions, the copied file will have a number added to its name. | Wenn du beide Versionen auswählst, wird dem Namen der kopierten Datei eine Nummer hinzugefügt. | P (du form of K) |
  | ops.conflicts.skipSame (plural) | Skip %lld files with the same date and size | %lld Dateien mit gleichem Datum und gleicher Größe überspringen | K |
  | ops.conflicts.fromSource | Files from %@ | Dateien aus %@ | K |
  | ops.conflicts.inDestination | Files already in %@ | Bereits in %@ vorhandene Dateien | K |
  | ops.folderReplace.title | Confirm Folder Replace | Ersetzen des Ordners bestätigen | K (verify) |
  | ops.folderReplace.message | This destination already contains a folder named “%@”. | Das Ziel enthält bereits einen Ordner namens „%@“. | K |
  | ops.folderReplace.detail | If any files have the same names, you will be asked whether you want to replace those files. | Falls Dateien denselben Namen haben, wirst du gefragt, ob du sie ersetzen möchtest. | P (du form) |
  | ops.folderReplace.question | Do you still want to move or copy the folder? | Möchtest du den Ordner trotzdem verschieben oder kopieren? | P (du form) |
  | ops.doForAll (W/M) | Do this for all current items · M: Apply to All | Für alle aktuellen Elemente übernehmen · M: Für alle | P / [V-local] |
  | ops.error.interrupted.title | Interrupted Action | Unterbrochene Aktion | K |
  | ops.error.destDenied.title | Destination Folder Access Denied | Zugriff auf den Zielordner verweigert | K (Windows: „…wurde verweigert“; verify) |
  | ops.error.permission.message | You need permission to perform this action | Du benötigst die Berechtigung, um diesen Vorgang auszuführen. | P (du form of K „Sie benötigen Berechtigungen zur Durchführung dieses Vorgangs.“) |
  | ops.error.fileInUse.title | File In Use | Datei wird verwendet | K |
  | ops.error.fileInUse.message | The action can't be completed because the file is open in %@. | Die Aktion kann nicht abgeschlossen werden, da die Datei in „%@“ geöffnet ist. | K |
  | ops.error.fileInUse.hint | Close the file and try again. | Schließe die Datei und versuche es erneut. | P (du form) |
  | ops.error.notFound.title (W/M) | Item Not Found | Element nicht gefunden · M: Objekt nicht gefunden | K / P |
  | ops.error.notFound.message | Could not find this item. This is no longer located in %@. Verify the item's location and try again. | Das Element wurde nicht gefunden. Es befindet sich nicht mehr in „%@“. Überprüfe den Speicherort und versuche es erneut. | P (du form) |
  | ops.error.pathTooLong.title | Destination Path Too Long | Zielpfad zu lang | K |
  | ops.error.noSpace | There is not enough space on %1$@. %2$@ is needed to copy these items. | Auf „%1$@“ ist nicht genügend Speicherplatz vorhanden. Zum Kopieren dieser Elemente werden %2$@ benötigt. | P (EN pattern: ERROR_DISK_FULL [V-web]) |
  | ops.error.fileTooLarge.title / .message | File Too Large / The file “%@” is too large for the destination file system. | Datei zu groß / Die Datei „%@“ ist zu groß für das Zieldateisystem. | K |
  | ops.error.writeProtected | The disk is write-protected. | Der Datenträger ist schreibgeschützt. · M: Das Volume ist schreibgeschützt. | K / P |
  | ops.error.subfolder | The destination folder is a subfolder of the source folder. | Der Zielordner ist ein Unterordner des Quellordners. | K |
  | ops.error.unexpected | An unexpected error is keeping you from copying the file. If you continue to receive this error, you can use the error code to search for help with this problem. | Ein unerwarteter Fehler verhindert das Kopieren der Datei. Wenn dieser Fehler weiterhin auftritt, kannst du mit dem Fehlercode nach Hilfe suchen. | P (du form) |
  | ops.error.readFailed (W) | Can't read from the source file or disk. | Aus der Quelldatei bzw. vom Quelldatenträger kann nicht gelesen werden. | EN K, DE P |
  | ops.error.readFailed (M) | “%1$@” can't be read from “%2$@”. | „%1$@“ kann nicht von „%2$@“ gelesen werden. | P |
  | ops.error.firstAidHint | The disk may be damaged. You can check it with First Aid in %@. | Das Medium ist möglicherweise beschädigt. Du kannst es mit „Erste Hilfe“ im %@ überprüfen. | P ("Erste Hilfe" [V-local]) |
  | ops.error.corrupt | The file or directory is corrupted and unreadable. | Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar. | EN [V-web], DE K |
  | ops.error.deviceRemoved | The device has been removed. | Das Gerät wurde entfernt. | EN [V-web], DE K |
  | ops.error.deviceNotReady | The device is not ready. | Das Gerät ist nicht bereit. | EN [V-web], DE K |
  | ops.error.ioDevice | The request could not be performed because of an I/O device error. | Die Anforderung konnte wegen eines E/A-Gerätefehlers nicht ausgeführt werden. | EN [V-web], DE K |
  | ops.error.networkNameGone | The specified network name is no longer available. | Der angegebene Netzwerkname ist nicht mehr verfügbar. | EN [V-web], DE K |
  | ops.error.volumeDisconnected | “%@” was disconnected. | „%@“ wurde getrennt. | P |
  | ops.error.sourceChanged.title | File Changed While Copying | Datei während des Kopierens geändert | P |
  | ops.error.sourceChanged.message | “%@” changed while it was being copied. The copy might be incomplete. | „%@“ wurde während des Kopierens geändert. Die Kopie ist möglicherweise unvollständig. | P |
  | ops.error.tooManyFiles | MacExplorer has too many files open. | MacExplorer hat zu viele Dateien geöffnet. | P |
  | ops.error.tooManyFiles.hint | Close some tabs or windows, then try again. | Schließe einige Tabs oder Fenster und versuche es dann erneut. | P |
  | ops.button.tryAgain | Try Again | Erneut versuchen | [V-local] |
  | ops.button.skip / .cancel | Skip / Cancel | Überspringen / Abbrechen | [V-local] |
  | ops.button.stop | Stop | Stoppen | P |
  | ops.button.continue | Continue | Fortfahren | K |
  | ops.button.keepCopy | Keep Copy | Kopie behalten | P |
  | ops.button.keepResumable | Keep Resumable Copy | Fortsetzungsfähige Kopie behalten | [V-local] |
  | ops.button.keepPartial | Keep Partial Copy | Unvollständige Kopie behalten | [V-local] |
  | ops.button.resumeCopy | Resume Copy | Kopieren fortsetzen | [V-local] |
  | ops.button.openDiskUtility | Open %@ | %@ öffnen | P (the app name is localized by the system) |
  | ops.recovery.title | Interrupted Operations | Unterbrochene Vorgänge | P |
  | ops.recovery.message (plural) | MacExplorer quit while %lld file operations were running. | MacExplorer wurde beendet, während %lld Dateivorgänge liefen. | P |
  | ops.recovery.finishMove (W/M) | Finish Move | Verschieben abschließen · M: Bewegen abschließen | P |
  | ops.recovery.undoMove (W/M) | Undo Move | Verschieben widerrufen · M: Bewegen widerrufen | P |
  | ops.recovery.later | Decide Later | Später entscheiden | P |
  | ops.summary.failed (plural) | %lld items couldn't be copied | %lld Elemente konnten nicht kopiert werden · M: Objekte | P |
  | ops.delete.confirm.trash.one (W/M) | Are you sure you want to move this file to the Recycle Bin? · M: …to the Trash? | Möchtest du diese Datei wirklich in den Papierkorb verschieben? · M: …in den Papierkorb legen? | P (du form of K) |
  | ops.delete.confirm.trash.other (W/M, plural) | Are you sure you want to move these %lld items to the Recycle Bin? | Möchtest du diese %lld Elemente wirklich in den Papierkorb verschieben? | P |
  | ops.delete.confirm.permanent.one | Are you sure you want to permanently delete this file? | Möchtest du diese Datei wirklich endgültig löschen? | P |
  | ops.rename.invalidChars | A file name can't contain any of the following characters: | Ein Dateiname darf keines der folgenden Zeichen enthalten: | K |
  | ops.rename.extension.warning (W) | If you change a file name extension, the file might become unusable. Are you sure you want to change it? | Wenn du die Dateinamenerweiterung änderst, ist die Datei möglicherweise nicht mehr verwendbar. Möchtest du sie wirklich ändern? | P (du form of K) |
  | ops.rename.extension.warning (M) | Are you sure you want to change the extension from “%1$@” to “%2$@”? | Möchtest du das Suffix wirklich von „%1$@“ in „%2$@“ ändern? | [V-local] Finder RN12 |
  | ops.rename.dotName | If you use a name that begins with a dot, the item will be hidden. | Falls du einen Namen verwendest, der mit einem Punkt beginnt, wird das Objekt unsichtbar. | P (Finder FI16 [V-local] as a model) |
  | ops.new.folderName | New folder | Neuer Ordner | K / [V-local] |
  | ops.copyName.suffix / .n | ` - Copy` / ` - Copy (%lld)` | ` - Kopie` / ` - Kopie (%lld)` | K |
  | ops.shortcutName.suffix (W/M) | ` - Shortcut` · M: ` alias` | ` - Verknüpfung` · M: ` Alias` | K / [V-local term] |
  | ops.undo.copy.one / .other | Undo Copy of “%@” / Undo Copy of %lld Items | Kopieren von „%@“ widerrufen / Kopieren von %lld Elementen widerrufen · M: Objekten | [V-local] Finder CP2 |
  | ops.undo.move.other (W/M) | Undo Move of %lld Items | Verschieben von %lld Elementen widerrufen · M: Bewegen von %lld Objekten widerrufen | [V-local] Finder |

  - **Undo titles:** a subclass `FileUndoManager` overrides `undoMenuTitle(forUndoActionName:)` and `redoMenuTitle(forUndoActionName:)` and returns the full localized sentences above. Foundation's default would be "%@ widerrufen" [V-local, Undo.loctable]: correct, but "Neuer Ordner widerrufen" reads badly.
- **design:** —
- **feasibility:** full
- **priority:** P0

#### OPS-G039 · Inconsistencies found across the research files
- **id:** OPS-G039
- **name:** Items that PLAN.md must resolve (with a recommended resolution)
- **windows:** —
- **shortcut:** —
- **mac:**

  | # | Where | Inconsistency | Recommended resolution |
  |---|---|---|---|
  | 1 | views.md §18 | "Vorschaufenster" (Windows 10 term) | Windows 11 uses „Vorschaubereich“ [V-web] |
  | 2 | views.md §18 | „Kontrollkästchen für Elemente“ | Windows 11 uses „Element-Kontrollkästchen“ [V-web] |
  | 3 | nav.md NAV-161 | "Home / Benutzerordner" for Explorer's Home page | The Home *page* is „Start“ [V-web]. „Benutzerordner“ is the user's folder (Finder, [V-local]) |
  | 4 | nav.md vs panes.md | Recent: „Zuletzt benutzt“ vs „Zuletzt verwendet“ | By mode: Windows „Zuletzt verwendet“ [V-web], Mac „Zuletzt benutzt“ [V-local] |
  | 5 | nav.md vs panes.md | Gallery: „Galerie“ vs „Katalog“ | „Katalog“ for the location. „Galerie“ is Finder's *view* name |
  | 6 | panes.md intro, nav, search vs PANE-168 and tabs.md | "This Mac" vs "This PC" | "This Mac / Dieser Mac" in both modes (decision) |
  | 7 | ops.md vs menus.md | EN "Trash" (ops, about 71 uses) vs "Recycle Bin" (menus, about 70 uses) | Use the term key `term.recycleBin`, resolved by mode, and never hard-code either word |
  | 8 | many | Properties vs Get Info (both widely used) | term key, by mode |
  | 9 | views.md vs search.md | Empty search: „Es wurden keine Suchergebnisse gefunden.“ vs „Keine Elemente entsprechen den Suchkriterien.“ | One key `search.empty`. Verify the Windows 11 German string and use it |
  | 10 | tabs.md | „Tab“ vs Windows „Registerkarte“ [V-web] | Keep „Tab“ (macOS term, decision). Record it in the glossary |
  | 11 | panes.md (1 Element / 5 Elemente) vs Finder (Objekt / Objekte) | item noun | By mode (glossary) |
  | 12 | ops.md OPS-108 | „Umbenennen rückgängig machen“ (Windows) | „Umbenennen widerrufen“ / full Finder-style sentences (OPS-G038) |
  | 13 | ops.md OPS-065 and everywhere | "Try Again" in German could become „Wiederholen“ | Always „Erneut versuchen“ (it collides with Redo) |
  | 14 | ops.md OPS-009 | „Verknüpfung einfügen“ | „Verknüpfung einsetzen“ (system verb „Einsetzen“ [V-local]) |
  | 15 | nav.md NAV-052 and some proposals | „Sie“ form („Überprüfen Sie …“) | du form (OPS-G037, NAV-G022) |
  | 16 | views.md | "Wird bearbeitet..." (three dots) | „Wird bearbeitet …“ (ellipsis character, German spacing) |
  | 17 | ops.md OPS-059 and others | ASCII quotes '⸢name⸥' copied from Windows | Curly quotes by language (OPS-G037) |
  | 18 | devices.md vs ops.md, menus.md | Link-file naming: Finder "⸢name⸥ alias" vs Windows "⸢name⸥ - Shortcut" | Name by mode (OPS-G038 `ops.shortcutName.suffix`). The file is always a Finder alias |
  | 19 | VIEW-204 vs TABS-G11 | per-location FSEvents with WatchRoot | Remove it: it costs components + 3 descriptors per stream (§0.3). Use TABS-G11's per-volume streams |
  | 20 | ops.md OPS-109 | Replace via `RENAME_SWAP` unconditionally | Swap only where supported (OPS-G006/G007). On FAT32 an unconditional swap destroys the original |
  | 21 | Folder Options vs Settings | Both names used | App Settings (⌘,) with a "Folder Options" pane in Windows mode (glossary) |

- **design:** —
- **feasibility:** full
- **priority:** P1

#### OPS-G040 · String-coverage and localization tests (for CHECK.md)
- **id:** OPS-G040
- **name:** Automated checks: complete German, English fallback, consistent terms
- **windows:** —
- **shortcut:** —
- **mac:** Unit tests in a `LocalizationTests` target parse every `.xcstrings` file as JSON.
  1. **Completeness:**
     - every key has `localizations.de.stringUnit.state == "translated"`;
     - every plural key has `one` and `other` variants in en and de;
     - there are no keys in the `new`, `stale` or `needs_review` state. The Xcode build setting `SWIFT_EMIT_LOC_STRINGS = YES` extracts the keys, and the test fails on extracted keys that are missing from the catalog.
  2. **Placeholder parity:** de has the same multiset of format specifiers as en (`%@`, `%lld`, positional `%1$@`), so crashes and wrong arguments are caught.
  3. **Terminology tables:** `Terms-Windows` and `Terms-Mac` have identical key sets, and every entry is translated.
  4. **Fallback:**
     - a unit test with a test bundle whose de table lacks one key returns the English `defaultValue`;
     - a UI test launched with `-AppleLanguages "(fr)"` shows English menus;
     - `(de)`, `(de-AT)` and `(de-CH)` show German;
     - `(en-GB)` shows English.
  5. **Style lint over the de strings:**
     - the formal „Sie“ does not occur (patterns such as `\bSie (können|müssen|haben)\b`, `Möchten Sie`, `\bIhre?\b`, with an allowlist);
     - „Wiederholen“ is used only by the Redo keys;
     - no ASCII `"` or `'` around placeholders;
     - "..." does not occur;
     - German menu items that end in … have a space before it.
     - The same lint over en checks for straight apostrophes in contractions and title case in menu keys (heuristic).
  6. **Glossary conformance:** for each glossary concept, the lint checks the mode-specific tables for forbidden variants. Examples: „Element“ in Mac mode (Mac mode says „Objekt“); „Vorschaufenster“ anywhere; „Einfügen“ as a paste command.
  7. **Pseudo-localization runs** of the UI test suite, with the Xcode scheme option "Double-Length Pseudolanguage" and a right-to-left pseudolanguage. They check truncation: key controls must have `intrinsicContentSize.width` ≤ frame width, or show a tooltip. They also check that the layout mirrors.
  8. **Info.plist strings:** every TCC usage description key exists in `InfoPlist.xcstrings` with en and de.
- **design:** CHECK.md items: "No missing German keys", "English fallback for unsupported languages", "Terminology mode switches every affected string", "German style rules pass".
- **feasibility:** full
- **priority:** P0

#### OPS-G041 · Verification procedure for the [K] strings
- **id:** OPS-G041
- **name:** How to verify Windows German and Finder terms before release
- **windows:** Authoritative Windows sources:
  1. The resource strings in `C:\Windows\System32\de-DE\windows.storage.dll.mui` (the copy engine and conflict dialogs [K]) and `shell32.dll.mui` on a German Windows 11 25H2 installation. Extract them with `LoadLibraryEx(…, LOAD_LIBRARY_AS_DATAFILE)` plus `LoadString`, or a resource viewer.
  2. Screenshots of each dialog scenario on that system.
  3. The Microsoft Terminology Collection (German TBX) on learn.microsoft.com/globalization, for terms. Downloading it needs the user's approval.
- **shortcut:** —
- **mac:**
  - Finder, AppKit and Foundation terms were read in this session from the system tables with a script: `plutil -convert json` on `Finder.app/Contents/Resources/{en,de}.lproj/*.strings`, and `plistlib` on `AppKit.framework/Resources/*.loctable`, `Foundation.framework/Resources/Undo.loctable`, `DesktopServicesPriv.framework/Resources/Localizable.loctable` and the Disk Utility loctables. Re-run the script on each new macOS major release and diff the results.
  - Apple's and Microsoft's strings are used as terminology references. MacExplorer writes its own sentences in its own catalogs. It does not bundle or copy system string tables.
  - The verification results go into `Localization/Glossary.json` (status per term: verified-windows, verified-finder, proposal). OPS-G040 fails the build if a string marked `windows-verbatim` still has status K at release time.
- **design:** —
- **feasibility:** full
- **priority:** P1

---

### Sources

**Fetched in this session (Microsoft):**
- German keyboard shortcuts, File Explorer section: Adressleiste, Vorschaubereich, Detailbereich, Registerkarte, Eigenschaften, Element; "Sie" form. https://support.microsoft.com/de-de/windows/tastenkombinationen-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- German Quick access page: Schnellzugriff, An Schnellzugriff anheften, Von Schnellzugriff lösen, Start, Dieser PC, Datei-Explorer, Ordner- und Suchoptionen, Navigationsbereich, Kontextmenü, Zuletzt verwendete Dateien, Häufig verwendete Ordner. https://support.microsoft.com/de-de/windows/pin-remove-and-customize-in-quick-access-7344ff13-bdf4-9f40-7f76-0b1092d2495b
- German hidden files page: Ausgeblendete Elemente, Dateinamenerweiterungen, Element-Kontrollkästchen, Weitere Optionen anzeigen, Ausschneiden, Kopieren, Einfügen, Umbenennen, Freigeben, Löschen. https://support.microsoft.com/de-de/windows/view-hidden-files-and-folders-in-windows-97fbc472-c603-9d90-91d0-1166d1d9f4b5
- German File Explorer page: Befehlsleiste, Detailbereich, Navigationsbereich, Start, Dieser PC. https://support.microsoft.com/de-de/windows/experience/fileexplorer/file-explorer-in-windows
- German file name extensions page: Dateinamenerweiterung. https://support.microsoft.com/de-de/windows/common-file-name-extensions-in-windows-da4a4430-8e76-89c5-59f7-1cdbbc75cb01
- System error codes 0–499: ERROR_TOO_MANY_OPEN_FILES, NOT_READY, CRC, WRITE_FAULT, READ_FAULT, NETNAME_DELETED, DISK_FULL, SEM_TIMEOUT. https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--0-499-
- System error codes 1000–1299: IO_DEVICE, DEVICE_NOT_CONNECTED, NO_MEDIA_IN_DRIVE, DISK_QUOTA_EXCEEDED. https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--1000-1299-
- System error codes 1300–1699: FILE_CORRUPT 0x570, DISK_CORRUPT, DEVICE_REMOVED. https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--1300-1699-
- Fix OneDrive sync problems (status list). https://support.microsoft.com/en-us/office/fix-onedrive-sync-problems-0899b115-05f7-45ec-95b2-e4cc8c4670b2
- What do the OneDrive icons mean? https://support.microsoft.com/en-us/office/what-do-the-onedrive-icons-mean-11143026-8000-44f8-aaa9-67c985aa49b3
- Restrictions and limitations in OneDrive and SharePoint: invalid characters and names, 250 GB, macOS notes. https://support.microsoft.com/en-us/office/restrictions-and-limitations-in-onedrive-and-sharepoint-64883a5d-228e-48f5-b3d2-eb39e07630fa
- Numeric values of `ERROR_CLOUD_FILE_*` (Wine's copy of `winerror.h`). https://raw.githubusercontent.com/wine-mirror/wine/master/include/winerror.h
- Consulted but not used for wording, because Wine's texts differ from Windows': https://raw.githubusercontent.com/wine-mirror/wine/master/dlls/kernelbase/winerror.mc
- Not fetchable (HTTP 404): the German "Recover lost or deleted files" page.

**Local, on macOS 27.0 (26A428) with Xcode 26.6 (17F113):**
- SDK headers:
  - AppKit `NSTextView.h`, `NSTextCheckingClient.h` (`NSTextInputTraits`, `NSWritingToolsBehavior`), `NSSpellChecker.h` (global substitution settings), `NSCell.h` (`fieldEditorForView:`), `NSWindow.h`;
  - FileProvider `NSFileProviderError.h` (all codes), `NSFileProviderManager.h`, `NSFileProviderDomain.h`;
  - Foundation `NSURL.h` (ubiquitous keys, including `…IsExcludedFromSync`, `…IsSyncPaused`, `…SupportedSyncControls`), `NSFileManager.h` (macOS 26 sync controls), `FoundationErrors.h` (4353–4355), `NSProgress.h` (`addSubscriberForFileURL`);
  - `sys/errno.h`, `sys/resource.h` (`IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES`);
  - CarbonCore `Finder.h` (busy markers).
- Man pages: `copyfile(3)` (`COPYFILE_STATE_BSIZE`), `clonefile(2)`, `setrlimit(2)`.
- System localization tables:
  - Finder `en.lproj`/`de.lproj` (`LocalizableMerged.strings`, `Localizable.strings`, `MenuBar.strings`);
  - AppKit `MenuCommands`, `Common`, `Revisions`, `SavePanel`, `Spelling`, `FunctionKeyNames` loctables;
  - Foundation `Undo.loctable`;
  - DesktopServicesPriv `Localizable.loctable`;
  - Disk Utility `Localizable.loctable` and `InfoPlist.loctable`;
  - Safari `Info.plist` (the `.download` document type).
- Binary strings: `DesktopServicesHelper` and `Finder` (resumable copy).
- Probe programs in the scratchpad `probes/` folder: `subst.swift` (text substitution), `FDProbe.app`/`fdprobe.c` and `fd2.c` (descriptor limits), `fdcount.swift`/`fdcount2.swift` (watcher descriptor cost), `fsprobe.swift`/`fsprobe2.swift`/`volkeys.swift`/`fsync.c` (rename and flush primitives on APFS, HFS+, exFAT and FAT32 images).
- Cross-references in this research set: `ops.md` (OPS-044, 048, 053, 054, 057, 058, 059–074, 086, 091, 094, 095, 108, 109, 111), `gaps-tabs.md` (TABS-G11), `gaps-nav.md` (NAV-G022, German address form), `devices.md` (DEV-062, 064–068), `panes.md` (PANE-147, PANE-168), `views.md` (VIEW-204), `nav.md` (NAV-152, NAV-161).
