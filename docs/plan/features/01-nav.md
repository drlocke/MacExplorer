[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.1 Navigation, address bar and history

This area defines how a tab moves between locations and how the user sees and controls that: the `Location` model and its parent rules, the always-visible address bar (breadcrumb mode, edit mode, input resolution, AutoSuggest, typed-path history), Back/Forward/Up/Refresh and their menus, the per-tab history with view-state restoration and provisional (spring-loaded) hops, focus cycling and type-ahead find, window and tab titles, the start location, recent and frequent folders, and how navigation reacts to missing locations, permissions and live file-system changes. It also fixes the app-wide rule for names that contain `/` or `:` (NAV-G001–NAV-G007), which every package must follow. Behaviour follows Windows 11 File Explorer; shortcuts are the Windows preset of Appendix A (Finder-preset differences are named where they exist), settings are keys of Appendix B, property keys come from Appendix C. German strings use the informal „du“ and the D-12, D-39 and D-40 terminology (Paste = „Einsetzen“; pane and bar names „Navigationsbereich“, „Detailbereich“, „Vorschaubereich“, „Befehlsleiste“, „Adressleiste“, „Statusleiste“). Repository documentation and the in-app help are English only (D-61); German appears only in UI strings.

Conventions used in this section: *push* = a navigation that adds a history entry (NAV-080); *[L]* = a responder-level binding that never fires while a text field is first responder (Appendix A §1.4); "display form" and "POSIX form" of names and paths are defined in NAV-G001.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| NAV-001 | Unified location model | P0 | full | ExplorerCore |
| NAV-002 | Namespace hierarchy and parent rules | P0 | full | ExplorerCore |
| NAV-003 | Display names vs. parsing names | P0 | full | ExplorerFileSystem |
| NAV-004 | True-case canonicalisation of typed paths | P1 | full | ExplorerFileSystem |
| NAV-005 | Symlinks, aliases and shortcuts during navigation | P1 | full | ExplorerFileSystem |
| NAV-006 | Packages and bundles | P1 | full | ExplorerModel |
| NAV-007 | Archive paths inside the address bar | P2 | partial | ExplorerCore |
| NAV-008 | Firmlinks and system path normalisation | P0 | full | ExplorerFileSystem |
| NAV-009 | Cloud and File Provider roots in the path | P1 | full | ExplorerModel |
| NAV-G001 | One display/POSIX name rule (`FileNameCodec`) | P0 | full | ExplorerCore |
| NAV-G002 | Name surfaces use the display form (`/`) | P0 | full | ExplorerCore |
| NAV-G003 | Path surfaces use the POSIX form (`:`) | P0 | full | ExplorerCore |
| NAV-G004 | Typed paths and AutoSuggest with colon names | P0 | full | ExplorerCore |
| NAV-G005 | Rename and new-name rules for `/` and `:` | P0 | full | ExplorerCore |
| NAV-G006 | Search, type-ahead and hit highlighting with colon names | P1 | full | ExplorerSearch |
| NAV-G007 | Colon-name fixture suite and cross-surface tests | P0 | full | ExplorerFileSystem |
| NAV-010 | Breadcrumb segments | P0 | full | ExplorerChromeUI |
| NAV-011 | Location icon at the left edge of the address bar | P1 | full | ExplorerChromeUI |
| NAV-012 | Chevron subfolder dropdown per segment | P0 | full | ExplorerChromeUI |
| NAV-013 | Root chevron / namespace root dropdown | P1 | full | ExplorerChromeUI |
| NAV-014 | Overflow collapse for long paths | P0 | full | ExplorerChromeUI |
| NAV-015 | Click empty area to edit | P0 | full | ExplorerChromeUI |
| NAV-016 | Middle-click / ⌘-click on a segment opens a new tab | P1 | full | ExplorerChromeUI |
| NAV-017 | Address bar and segment context menu | P1 | full | ExplorerChromeUI |
| NAV-018 | Copy Address / Copy Address as Text / Copy as Path | P0 | full | ExplorerCommands |
| NAV-019 | Drag and drop onto breadcrumb segments | P0 | full | ExplorerChromeUI |
| NAV-020 | Dragging the location icon or a segment out | P2 | full | ExplorerChromeUI |
| NAV-021 | Cloud status indicator in the address bar | P2 | partial | ExplorerChromeUI |
| NAV-022 | Loading indicator and stop | P1 | full | ExplorerModel |
| NAV-030 | Entering edit mode | P0 | full | ExplorerChromeUI |
| NAV-031 | Edit-mode text content | P0 | full | ExplorerCore |
| NAV-032 | Commit, cancel and alternate commits | P0 | full | ExplorerChromeUI |
| NAV-033 | Input normalisation | P0 | full | ExplorerCore |
| NAV-034 | Text editing keys in the address field | P1 | full | ExplorerChromeUI |
| NAV-035 | Paste and Go | P2 | full | ExplorerCommands |
| NAV-036 | Optional "always show text path" mode | P2 | full | ExplorerChromeUI |
| NAV-040 | Absolute paths | P0 | full | ExplorerCore |
| NAV-041 | Relative paths | P0 | full | ExplorerCore |
| NAV-042 | Environment variables | P1 | full | ExplorerCore |
| NAV-043 | `shell:` commands | P1 | partial | ExplorerCore |
| NAV-044 | CLSID / `::{GUID}` locations | P2 | partial | ExplorerCore |
| NAV-045 | Namespace display names as input | P1 | full | ExplorerCore |
| NAV-046 | Typing a file path opens the file | P1 | full | ExplorerCommands |
| NAV-047 | Typing a program name launches it in the current folder | P1 | partial | ExplorerCommands |
| NAV-048 | Typing URLs | P1 | partial | ExplorerCommands |
| NAV-049 | UNC paths and network addresses | P1 | partial | ExplorerCore |
| NAV-050 | `search-ms:` and app-specific URIs | P2 | partial | ExplorerCore |
| NAV-051 | Input resolution order | P0 | full | ExplorerCore |
| NAV-052 | "Can't find" error | P0 | full | ExplorerDialogsUI |
| NAV-053 | Windows-style drive-letter paths (optional) | P2 | partial | ExplorerCore |
| NAV-060 | AutoSuggest dropdown while typing | P0 | full | ExplorerChromeUI |
| NAV-061 | Inline AutoComplete | P2 | full | ExplorerChromeUI |
| NAV-062 | Typed-path history | P1 | full | ExplorerStores |
| NAV-063 | History dropdown button and F4 | P1 | full | ExplorerChromeUI |
| NAV-064 | Deleting address-bar history and clearing MacExplorer history | P1 | full | ExplorerCommands |
| NAV-065 | AutoSuggest on/off setting | P2 | full | ExplorerChromeUI |
| NAV-066 | Tab completion in the address field (optional) | P2 | full | ExplorerChromeUI |
| NAV-070 | Back | P0 | full | ExplorerCommands |
| NAV-071 | Forward | P0 | full | ExplorerCommands |
| NAV-072 | Up | P0 | full | ExplorerCommands |
| NAV-073 | Refresh | P0 | full | ExplorerCommands |
| NAV-074 | Recent locations list (history menu) | P1 | full | ExplorerChromeUI |
| NAV-075 | Button states and tooltips | P1 | full | ExplorerChromeUI |
| NAV-076 | Go menu | P0 | full | ExplorerCommands |
| NAV-077 | Open in Terminal for the current folder | P1 | full | → DEV-128 |
| NAV-080 | Per-tab navigation history semantics | P0 | full | ExplorerCore |
| NAV-081 | View-state restoration on Back/Forward/Up | P0 | full | ExplorerModel |
| NAV-082 | History entries for search results and virtual locations | P1 | full | ExplorerModel |
| NAV-083 | History on duplicate tab, move tab and restart | P1 | full | ExplorerModel |
| NAV-084 | History entries whose location has disappeared | P1 | full | ExplorerModel |
| NAV-G010 | Spring session: revert on cancel, stay on drop | P0 | full | ExplorerModel |
| NAV-G011 | History for spring navigation (one entry or none) | P0 | full | ExplorerCore |
| NAV-G012 | Leaving the window, other tabs, other windows, navigation pane expansion | P1 | full | ExplorerModel |
| NAV-G013 | Spring-loaded Back, Forward and Up buttons | P2 | full | ExplorerChromeUI |
| NAV-G014 | Spring targets, triggers and defaults (reconciliation) | P1 | full | ExplorerModel |
| NAV-090 | Keyboard shortcut map (navigation) | P0 | full | ExplorerCore |
| NAV-091 | Backspace = Back | P0 | full | ExplorerBrowserUI |
| NAV-092 | F6 / Tab focus cycling | P1 | full | ExplorerChromeUI |
| NAV-093 | Type-ahead find in the item list | P0 | full | ExplorerBrowserUI |
| NAV-094 | Keyboard navigation inside the item list | P0 | full | → VIEW-184 |
| NAV-095 | Keyboard access to the breadcrumb bar | P1 | full | ExplorerChromeUI |
| NAV-100 | Mouse Back/Forward buttons | P0 | full | ExplorerChromeUI |
| NAV-101 | Trackpad and Magic Mouse swipe navigation | P1 | full | ExplorerBrowserUI |
| NAV-102 | Opening folders: same window, new tab, new window | P1 | full | ExplorerCommands |
| NAV-110 | Window and tab title; full path in the title bar | P1 | full | ExplorerChromeUI |
| NAV-111 | Tab tooltip with full path | P1 | full | → TAB-021 |
| NAV-112 | Window title with tab count | P2 | full | ExplorerChromeUI |
| NAV-113 | Title-bar proxy icon and path menu | P1 | partial | ExplorerChromeUI |
| NAV-120 | "Open MacExplorer to" start location | P0 | full | ExplorerModel |
| NAV-121 | New window / new tab start locations | P0 | full | ExplorerCommands |
| NAV-122 | Global hotkey (Win+E) | P1 | full | → TAB-031 |
| NAV-123 | External open requests, default folder handler, CLI | P1 | partial | → DEV-191 |
| NAV-124 | Restore previous folder windows at logon | P1 | full | → TAB-070 |
| NAV-125 | Open file location / reveal and select | P0 | full | ExplorerCommands |
| NAV-130 | Expand navigation pane to current folder | P1 | full | → PANE-021 |
| NAV-131 | Navigation pane selection sync | P1 | full | → PANE-020 |
| NAV-140 | Jump list (Dock menu) | P2 | partial | → TAB-051 |
| NAV-141 | Recent folders | P1 | full | ExplorerStores |
| NAV-142 | Frequent-folder tracking | P1 | full | ExplorerStores |
| NAV-150 | "Location is not available" | P0 | full | ExplorerModel |
| NAV-151 | Access denied and privacy (TCC) | P0 | partial | ExplorerModel |
| NAV-152 | Current folder deleted, renamed or moved externally | P0 | full | ExplorerModel |
| NAV-153 | Volume ejected or unmounted while open | P0 | full | ExplorerModel |
| NAV-154 | Slow or unreachable locations (async navigation) | P1 | full | ExplorerModel |
| NAV-155 | Broken alias or symlink target | P1 | full | ExplorerDialogsUI |
| NAV-G020 | Folder access classification (r/w/x matrix) | P0 | full | ExplorerFileSystem |
| NAV-G021 | Drop-box and no-access icon badges | P1 | full | ExplorerPreview |
| NAV-G022 | Warning before putting items into a drop box | P1 | full | ExplorerModel |
| NAV-G023 | Permission empty state instead of an error loop | P0 | full | ExplorerBrowserUI |
| NAV-G024 | Typed paths through traverse-only folders | P1 | full | ExplorerFileSystem |
| NAV-G025 | File operations into write-only folders | P1 | full | ExplorerOperations |
| NAV-G026 | List-only folders (read without search) | P2 | partial | ExplorerFileSystem |
| NAV-G030 | "Start Navigation" click sound (optional parity) | P2 | full | ExplorerSystem |
| NAV-160 | Accessibility of navigation controls | P1 | full | ExplorerChromeUI |
| NAV-161 | Localisation of navigation strings and localised input | P1 | full | ExplorerCore |
| NAV-170 | Control Panel and other Windows-only virtual folders | P2 | n/a | ExplorerCore |
| NAV-171 | "Mobile device" start location | P2 | n/a | ExplorerModel |
| NAV-172 | Explorer address bar inside common file dialogs | P2 | n/a | ExplorerChromeUI |
| NAV-173 | Libraries in the path | P2 | partial | ExplorerCore |
| NAV-174 | Taking over "Reveal in Finder" from other apps | P1 | partial | → DEV-193 |

#### 6.1.1 Location model and path foundations

**NAV-001 · Unified location model** — `P0` · `full` · owner: ExplorerCore(Location)
- Behaviour: Everything a tab can show is a `Location`: file-system folders and the virtual locations Home, Gallery, This Mac, Network, a network host, Trash, Libraries, a library, search results, an archive, a tag view, All Tags, the Applications and Utilities union folders and a camera or phone (D-52). All of them use the same machinery: address bar, history, Up, tabs, titles, Copy Address and session restore. Two locations are equal when they denote the same object. File-system locations compare by (volume identifier, file resource identifier) and fall back to the standardized POSIX path where no stable identifier exists (some network volumes). Virtual locations compare by case and payload; two tag views are equal when their tag names match case- and normalisation-insensitively (D-52). There is no separate Recents location: `go.recents` (⇧⌘F) opens Home with the Recent section focused (D-33, PANE-046).
- Mac implementation: the `Location` enum of §4.3 (`Sendable`, `Codable`, `Hashable`), including the D-52 cases `tag(TagRef)` (name + colour), `allTags`, `applications` (the union of `/Applications`, `~/Applications` and `/System/Applications`, like Finder) and `device(DeviceID)` (cameras and phones through ImageCaptureCore; DEV-028 adds the inner folder path). The Utilities union is DEV-114's. `.folder(URL)` keeps the logical URL (never `resolvingSymlinksInPath()`) plus a bookmark (`URL.bookmarkData(options: [])`, resolved with `[.withoutUI, .withoutMounting]`), so history entries and session state survive renames and moves. Every navigation request goes through `TabModel.navigate(to:options:)`. That covers the address bar, buttons, keys, mouse buttons, gestures, navigation pane, Home tiles, external requests and restoration. `NavigationOptions` carries `mode` (`.push` default, `.replaceCurrent`, `.provisional`), `selecting: [ItemID]`, `target` (`.sameTab`, `.newTab(background:)`, `.newWindow`) and `origin` (`.user`, `.programmatic`). `origin` decides whether the navigation sound (NAV-G030), Recent Folders (NAV-141) and frequent-folder tracking (NAV-142) apply. Persisted form: `TabState.location` (Appendix B B.3.3: bookmark + POSIX path, or a virtual location ID).
- Notes: iCloud Drive and File Provider roots are `.folder(URL)` with root presentation rules (NAV-009). Depends on NAV-008 (identity) and NAV-080.

**NAV-002 · Namespace hierarchy and parent rules** — `P0` · `full` · owner: ExplorerCore(Location)
- Behaviour: `parent(of:)` defines Up (NAV-072), the breadcrumb segments (NAV-010) and the overflow and root menus (NAV-013, NAV-014).
  - Local path: `/Users/me/Documents` → `/Users/me` → `/Users` → `/` (segment label = boot volume name, for example "Macintosh HD") → This Mac → none. The breadcrumb reads `This Mac › Macintosh HD › Users › me › Documents`, mirroring Windows `This PC › Local Disk (C:) › Users › …`.
  - Other volumes: `/Volumes/USB/x` → `/Volumes/USB` (volume root) → This Mac. `/Volumes` is skipped, just as Windows goes from a drive root to This PC. A user who opens `/Volumes` itself sees `This Mac › Macintosh HD › Volumes`.
  - Network volumes with `navigation.addressBar.serversUnderNetwork` = true (default): share root → `Network › <server>` (`.networkHost`, derived from `volumeURLForRemounting`, for example `smb://server/share`) → Network → none. The breadcrumb reads `Network › server › share › …`. With the setting off, the share root's parent is This Mac.
  - Cloud roots (NAV-009): child → cloud root → This Mac. The breadcrumb starts at the cloud root and does not show This Mac, the same way Windows does not show Desktop above This PC.
  - `.networkHost` → Network. `.library` → Libraries. `.archive(url, inner)` → the parent inner path; at the archive root → the folder containing the archive. `.search` → its scope location (SRCH-007).
  - `.tag` → All Tags, so the breadcrumb reads `Tags › ● Red` and the "Tags" crumb opens All Tags (SEARCH-G011, D-52).
  - `.device(id, inner)` → the parent inner path; at the device root → This Mac, where the device is listed under Devices and drives (DEV-028).
  - The Applications union has the parent chain of `/Applications` (`This Mac › Macintosh HD › Applications`); the Utilities union's parent is the Applications union (D-52, DEV-114).
  - Home, Gallery, This Mac, Network, Trash, Libraries and All Tags have no parent, so Up is disabled there.
- Mac implementation: a pure function in ExplorerCore over a `VolumeSnapshot` (volume roots from `isVolume`/`volumeURL`, boot volume name, network remount URLs, cloud roots). ExplorerModel injects the snapshot from `VolumeService` and `CloudStatusService`, so every rule is unit-tested without disks. Firmlink paths are normalised first (NAV-008).
- Notes: deviation. Windows makes Desktop the root above This PC, Home and Recycle Bin. On the Mac the Desktop is an ordinary folder, so virtual roots have no parent.

**NAV-003 · Display names vs. parsing names** — `P0` · `full` · owner: ExplorerFileSystem(FileItemFactory)
- Behaviour: Breadcrumb segments, tab and window titles, menus and alerts show display names. Edit mode, Copy Address as Text and Copy as Path show the POSIX path (NAV-G002, NAV-G003). System folders appear under their localised names in the UI language ("Programme", "Schreibtisch", "Dokumente", "Öffentlich"). Volume roots show the volume name. Virtual locations show their localised name in both modes.
- Mac implementation: the base name is `FileNameCodec.display(name)`. `URLResourceValues.localizedName` is used only for localised system folders, `.localized` bundles and apps, never on network volumes (Appendix C `name`). Volume roots use `volumeLocalizedNameKey`. The extension is hidden only when `view.showFileNameExtensions` is off (default on, D-08; VIEW-084), never because of Finder's per-file flag. The app bundle ships `de.lproj`, because localised folder names follow the bundle's localisation (NAV-G001 rule 5). Names refresh on `NSLocale.currentLocaleDidChangeNotification`.
- Notes: matches Finder's path bar. Depends on NAV-G001.

**NAV-004 · True-case canonicalisation of typed paths** — `P1` · `full` · owner: ExplorerFileSystem(PathInfo)
- Behaviour: On case-insensitive volumes a typed path whose case differs from the disk resolves, and the breadcrumb, title, history entry and edit text then show the on-disk case (`/users/ME/documents` → `/Users/me/Documents`). On case-sensitive volumes the exact case wins; otherwise a unique case-insensitive match is used. Two or more case-insensitive matches without an exact one produce the can't-find error (NAV-052).
- Mac implementation: resolution order (NAV-G024). (1) `realpath(3)`, or `open(path, O_EVTONLY)` plus `fcntl(F_GETPATH)`. Neither lists a directory, so both work below traverse-only ancestors. The case of each typed component is taken from the result component by component, and symlink components keep their link name (NAV-005). (2) Only if that fails and the parent is readable, each component is matched against the parent's listing with `.caseInsensitive` compare. Case sensitivity comes from `volumeSupportsCaseSensitiveNames`. Runs off the main actor.
- Notes: `:` has no case, so colon names are unaffected (NAV-G004).

**NAV-005 · Symlinks, aliases and shortcuts during navigation** — `P1` · `full` · owner: ExplorerFileSystem(LinkResolver)
- Behaviour: Opening a Finder alias to a folder navigates to its target, and the address bar then shows the target path (Windows `.lnk` semantics). Opening a symbolic link to a folder keeps the link path (`/Users/me/Link/sub`), and Up goes to the logical parent (`/Users/me/Link` → `/Users/me`), as with Windows symlinks and junctions. A symlink loop stops after 32 link hops, or when a (device, inode) pair repeats, and shows the can't-find error. A broken alias or link leads to NAV-155.
- Mac implementation: aliases (`isAliasFile`) resolve with `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`. If the user explicitly opened the alias and its target volume is not mounted, resolution is retried without `.withoutMounting`, which mounts a server volume through the system UI. For symlinks (`isSymbolicLink`) the logical URL is kept and never replaced for display; equality uses resource identity (NAV-001). `file.openFileLocation` (⌥⌘R, title variant "Show Original" / „Original zeigen“) opens the folder of an alias's or symlink's target with the target selected (NAV-125).
- Notes: alias properties and Fix Alias belong to DEV-177 and NAV-155.

**NAV-006 · Packages and bundles** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: A package (`.app`, `.bundle`, `.rtfd`, `.photoslibrary`, …) is an item, not a folder. Double-click, ↩ and ⌘↓ open it with its application. `file.showPackageContents` ("Show Package Contents" / „Paketinhalt zeigen“, context menu and File menu, no default shortcut) navigates inside it.
  - A typed path navigates inside the package when it ends with `/` after the package name (`/Applications/Safari.app/`) or continues inside it (`…/Safari.app/Contents`). Without the trailing slash, the typed path opens the package (NAV-046).
  - Inside a package, the breadcrumb shows the package segment with the package's icon and name.
  - Chevron menus never list packages as subfolders. The package's own chevron lists its subfolders once the user is inside it.
  - Package contents use the General items folder type (Appendix B B.4).
- Mac implementation: `URLResourceValues.isPackage` is prefetched in the listing keys, with `NSWorkspace.shared.isFilePackage(atPath:)` as the fallback. The trailing slash survives normalisation for this test (NAV-033 step 8).
- Notes: Mac-specific. OPS-119 covers file operations on packages.

**NAV-007 · Archive paths inside the address bar** — `P2` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour: With `files.archives.open` = asFolder (default), archives are browsed like read-only folders (DEV-078).
  - A path such as `~/x/archive.zip/folder` can be typed. It appears in the breadcrumb, with the archive's icon on the archive segment, and supports Back, Forward, Up and history.
  - Up from the archive root goes to the folder that contains the archive.
  - With `files.archives.open` = archiveUtility, typing the archive's own path opens it in Archive Utility, while a path that continues into the archive is still browsed.
  - Edit text: the archive's POSIX path + `/` + the inner path.
- Mac implementation: during resolution, the first component that is a regular file conforming to an archive UTType ends the file-system part, and the rest becomes `innerPath` of `Location.archive(archiveURL:innerPath:)`. The archive types are `public.zip-archive`, `org.7-zip.7-zip-archive`, `public.tar-archive`, `org.gnu.gnu-zip-tar-archive`, `com.rarlab.rar-archive` and the other types that DEV-078 lists. Entries are listed through the `ArchiveListing` protocol declared in ExplorerCore and implemented by ExplorerFileSystem `ArchiveReader` on `/usr/bin/tar` (bsdtar); no libarchive is bundled (D-37, D-53).
  - Zstandard archives are browsable only when the system bsdtar supports them; otherwise, and for encrypted 7z and RAR archives, typing a path into them shows the clear "not supported" error of DEV-078 instead of an empty folder (D-53).
  - Compressed sizes appear only where bsdtar lists them (D-53).
- Notes: partial, because browsing is read-only and speed and format coverage depend on the system bsdtar. Depends on DEV-078.

**NAV-008 · Firmlinks and system path normalisation** — `P0` · `full` · owner: ExplorerFileSystem(PathInfo)
- Behaviour: Paths that arrive from system APIs, aliases, external requests or search results under `/System/Volumes/Data/…` are shown and stored in their firmlinked, user-facing form when one exists (`/Users`, `/Applications`, `/Library`, …). A user sees `/System/Volumes/Data` only after navigating there explicitly, by typing the path or opening that folder. `/tmp`, `/var` and `/etc` keep the form the user typed (the logical path) but compare equal to `/private/tmp`, `/private/var` and `/private/etc` for history, tab reuse and selection.
- Mac implementation: the firmlink table is read from `/usr/share/firmlinks` at launch, with a built-in list as fallback. Equality uses resource identity (NAV-001).
- Notes: Mac-specific. The nearest Windows analogue is the hidden `Documents and Settings` junction.

**NAV-009 · Cloud and File Provider roots in the path** — `P1` · `full` · owner: ExplorerModel(LocationProvider)
- Behaviour: iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs`) is a root labelled "iCloud Drive", so the breadcrumb reads `iCloud Drive › Projects` instead of the physical path.
  - App containers (for example `~/Library/Mobile Documents/com~apple~Pages/Documents`) appear as children of iCloud Drive under the app's name ("Pages").
  - Every File Provider domain (`~/Library/CloudStorage/<Provider>-<Account>`, for example OneDrive, Dropbox or Google Drive) is its own root, named with its display name.
  - Edit mode and Copy as Path show the physical POSIX path.
  - Up from a cloud root goes to This Mac (NAV-002).
  - `go.iCloudDrive` (⇧⌘I) is disabled while iCloud Drive is not set up (the folder is missing).
- Mac implementation: roots come from `CloudStatusService`: `NSFileProviderManager.getDomainsWithCompletionHandler`, `NSFileProviderManager(for:)?.getUserVisibleURL(for:)` and names from `FileManager.displayName(atPath:)`. App containers are named with `localizedName`. The first access to iCloud Drive can trigger a TCC prompt (NAV-151).
- Notes: Windows shows OneDrive the same way ("OneDrive - Personal › …"). The sync status indicator is NAV-021.

#### 6.1.2 Names and paths that contain `/` or `:`

**NAV-G001 · One display/POSIX name rule (`FileNameCodec`)** — `P0` · `full` · owner: ExplorerCore(FileNameCodec)
- Behaviour: A `:` stored on disk is shown as `/` in every name the user sees, and a `/` typed into a name is stored as `:`. This is the macOS convention; it was probed on APFS, HFS+ and exFAT.
  1. `display(fromPOSIX:)` replaces every `:` with `/`, and `posix(fromDisplay:)` replaces every `/` with `:`. On a single component the two are exact inverses. A display name never contains `:`, and a POSIX component never contains `/`.
  2. Every single name shown to the user is in display form. Every path string is in POSIX form: anything typed, copied or pasted as a path, and any string with separators. A display path, which joins names for reading only, puts ` › ` between display names and never `/`.
  3. Every name that comes from the UI passes `posix(fromDisplay:)` before a URL is built. That covers the rename field, the New Folder name, batch-rename output, keep-both names and the Properties name field.
  4. Display names are never passed to `URL.appending(component:)`, `appendingPathComponent(_:)` or `URLResourceValues.name`. Probed failures: `appending(component: "AC/DC.txt")` creates the nested path `…/AC/DC.txt`, and `setResourceValues` with `name = "X/Y.txt"` fails with a misleading `NSFileNoSuchFileError`.
  5. The base display name is `display(name)`. `localizedName` replaces it only where it differs for localisation reasons (NAV-003), because `localizedName` also hides extensions: `Notes: v2.rtf` with a hidden extension gives `Notes/ v2`.
  6. Localised system folder names follow the app bundle's localisation, so the app ships `de.lproj`.
- Mac implementation: `FileNameCodec` is a pure `Sendable` value type without I/O in ExplorerCore. `FileItemFactory`, `BreadcrumbModel`, `NameValidator`, `NameGenerator`, the rename editor and the search layer all use it.
- Notes: a wrong conversion renames an item into a nested path, or the rename fails. The fixture suite is NAV-G007.

**NAV-G002 · Name surfaces use the display form (`/`)** — `P0` · `full` · owner: ExplorerCore(FileNameCodec)
- Behaviour: These surfaces always use the display form:
  - breadcrumb labels and their accessibility labels, chevron menu items and navigation pane labels
  - the Name column and the name line in every icon layout
  - tab titles and the window title in folder-name mode
  - Undo and Redo titles ("Undo Rename “AC/DC.txt”")
  - alert and conflict texts
  - Preview pane and Quick Look titles, and the Properties title and name field
  - AutoSuggest row labels
  - VoiceOver descriptions, which read "AC slash DC"
  
  Sorting and grouping compare the display string, so `AC-DC`, `AC/DC` and `ACDC` stay adjacent (Appendix C §C.4). An item whose POSIX name is exactly `:` shows as `/`, and its tooltip shows its POSIX path. There is no confusion with the root, because the root segment shows the volume name.
- Mac implementation: `NSWindow.title` is set from the codec. `setTitleWithRepresentedFilename(_:)` is never used, because it builds the title from the POSIX name (probed). `representedURL` still carries the URL (NAV-113). The Appendix C `name` property uses the codec.
- Notes: matches Finder's Name column and path bar.

**NAV-G003 · Path surfaces use the POSIX form (`:`)** — `P0` · `full` · owner: ExplorerCore(FileNameCodec)
- Behaviour: These surfaces always use `url.path(percentEncoded: false)`, so the colon stays:
  - edit-mode text
  - Copy as Path, Copy Address and Copy Address as Text
  - the full-path title mode and the path line of the tab tooltip
  - the Properties "Location" field
  - Open in Terminal, and items dragged into text fields
  - the dimmed path column of AutoSuggest
  - the `folderPath` and `path` columns (Appendix C)
  - log messages
  
  Example: Copy as Path on `in:side.md` gives `"/Users/me/Q1:Q2 Folder/in:side.md"`. In full-path mode the title reads `/Users/me/Music/AC:DC` while the breadcrumb reads `… › Music › AC/DC`. The user guide (English only, D-61) explains this in one sentence: "In paths, a colon stands for a slash in a name."
- Mac implementation: every pasteboard write of a location adds an explicit `.string`. Probed: `writeObjects([url as NSURL])` writes `public.file-url` and the URL types but no plain-text type. HFS-style paths (`CFURLCopyFileSystemPath(url, .cfurlhfsPathStyle)`) invert the mapping and are not offered.
- Notes: only the POSIX form is lossless and can be pasted into Terminal. In display form, `/Music/AC/DC` would be ambiguous.

**NAV-G004 · Typed paths and AutoSuggest with colon names** — `P0` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: A typed `/` is always a separator, and `:` is an ordinary character inside a component. So `~/Music/AC:DC` opens the folder that the breadcrumb shows as `AC/DC`, as in Finder's Go to Folder and Terminal.
  - Schemes. `word:` counts as a scheme only if `word` is on the known-scheme list: `smb`, `afp`, `nfs`, `cifs`, `ftp`, `sftp`, `http`, `https`, `file`, `vnc`, `shell`, `search-ms`, `macexplorer`, `mailto` and `x-apple.systempreferences`/`x-apple-…`. Other `word:` inputs such as `AC:DC` or `12:30 Notes` resolve as paths. Only when path resolution fails is an unknown scheme tried with its registered handler (NAV-051 step 8). A `./` prefix forces a relative path (`./shell:old`).
  - Drive letters. Only while `advanced.interpretDriveLetters` is on, and only `^[A-Za-z]:[\\/]` or a bare `^[A-Za-z]:$`, are read as a drive letter (NAV-053). Otherwise `C:` is a relative name.
  - AutoSuggest. The typed partial component is matched against POSIX names, and against localised names as in NAV-041. Each row shows the display name as its label and the POSIX path in the dimmed column. Accepting a row inserts the POSIX component plus `/` (`Q1:Q2 Folder/`).
  - Can't-find fallback. When resolution fails, the input is tried once more as a single relative component with `/` converted to `:`. If such a child exists (typically a pasted display name `AC/DC`), the NAV-052 sheet offers "Go to “AC/DC”". MacExplorer never navigates there silently, so the separator rule stays absolute.
- Mac implementation: part of the `AddressResolver` pipeline (NAV-051, steps 3 and 9).
- Notes: true-case matching (NAV-004) is unaffected.

**NAV-G005 · Rename and new-name rules for `/` and `:`** — `P0` · `full` · owner: ExplorerCore(NameValidator)
- Behaviour: This rule replaces OPS-086 for these two characters.
  1. APFS and HFS+ destinations. `/` is allowed and stored as `:`. `:` is rejected on the keystroke, with a beep and the transient popover "A file name can’t contain a colon (:)." / „Ein Dateiname darf keinen Doppelpunkt (:) enthalten.“ Pasted text has its colons stripped, with the same popover.
  2. FAT, exFAT, NTFS, SMB, WebDAV and every other non-Mac volume. The full Windows set `\ / : * ? " < > |` is rejected, and the popover lists only the characters that are invalid on that volume. MacExplorer must validate this itself, because the macOS exFAT driver accepts these characters (probed).
  3. `files.windowsNameRulesEverywhere` (default off; "Use Windows file-name rules on all volumes") applies the Windows set on every volume.
  4. Generated names are built in display space: batch rename, templates, dates such as `12:30`, "New folder (2)" and "- Copy". A generated display name that contains `:` is refused with an alert and is never converted silently. The alert reads "The name “%@” can’t be used." / „Der Name „%@“ kann nicht verwendet werden.“, with the informative text "Try using a name with fewer characters, or with no punctuation marks." / „Versuche einen Namen mit weniger Zeichen oder ohne Satzzeichen.“
  5. A rename whose POSIX name is unchanged is a no-op. The 255-byte limit (OPS-057) is checked on the POSIX UTF-8 form; `:` and `/` are one byte each, so conversion never changes the length.
- Mac implementation: a `NameRules` value per destination volume is derived from `volumeTypeName`, `volumeLocalizedFormatDescription` and `statfs.f_fstypename`. The rename editor enforces it in `control(_:textView:shouldChangeTextIn:replacementString:)`, and `NameValidator` checks it again. The name then goes through `codec.posix(fromDisplay:)` to the FileOperationEngine rename.
- Notes: deviation, because Windows forbids `/` everywhere. Finder-created names such as `AC/DC` or `2025/26 Budget` must stay typeable after a rename. OPS-086 and OPS-073 must adopt this rule.

**NAV-G006 · Search, type-ahead and hit highlighting with colon names** — `P1` · `full` · owner: ExplorerSearch(SearchEngine)
- Behaviour: Searching for `AC/DC` or for `AC:DC` finds `AC/DC.txt`, and the hit highlight covers "AC/DC" (range 0..<5 of the displayed string). Type-ahead "AC:" or "AC/" selects `AC/DC.txt`.
- Mac implementation:
  - Spotlight stores POSIX names in both `kMDItemFSName` and `kMDItemDisplayName` (probed). Terms typed in display space therefore go through `posix(fromDisplay:)` before they enter those predicates. Result names always come from the result URL through the codec, never from raw `kMDItemDisplayName`.
  - The crawler for unindexed locations matches display names directly.
  - In the search box, `word:` is an AQS property operator only when `word` is a known property keyword (the English and German lists of the SRCH area). Any other `:` inside a term is read as `/` for name matching.
  - Hit ranges are computed on the NFC-normalised displayed string (SRCH-024).
  - `TypeSelectMatcher` (ExplorerCore) maps a typed `:` to `/`, because display names never contain `:` (NAV-093).
- Notes: SRCH-024 and the Spotlight query translation in the SRCH area adopt this rule.

**NAV-G007 · Colon-name fixture suite and cross-surface tests** — `P0` · `full` · owner: ExplorerFileSystem(ColonNameFixture)
- Behaviour: a shared fixture builder creates this tree in a temporary APFS directory:
  - `AC:DC.txt`; `Q1:Q2 Folder/in:side.md` and `Q1:Q2 Folder/deeper:x/`
  - `:leading.txt`, `trailing:`, `a::b.txt` and a file named only `:`
  - `12:30 Meeting.md`, `Ratio 16:9.png` and `Reports: 2025/Summary: Final.pdf`
  - `Notes: v2.rtf` with `hasHiddenExtension = true`
  - `Café:Menü.txt`, once in NFC and once in NFD
  
  Volume-dependent rules use an exFAT image: `hdiutil create -size 8m -fs ExFAT -layout NONE`, attached with `-nobrowse -mountpoint <tmp>`. Neither step needs admin rights. FAT32 images are refused in sandboxed CI, so CI uses exFAT. The suite asserts:

  | Surface | Expected |
  |---|---|
  | Name column, breadcrumb, tab title, window title | `AC/DC.txt`, `Q1/Q2 Folder`; `/` for the item named `:` |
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
  | Codec property test | for random names containing `:` and `/`: `posix(display(x)) == x` and `display(posix(y)) == y` |
- Mac implementation: the fixture lives in a test-support module that package tests and AppTests share. A lint rule, implemented as a unit test over the source tree, flags every `appending(component:)` or `appendingPathComponent` call whose argument does not come from the codec.
- Notes: none.

#### 6.1.3 Address bar — breadcrumb mode

**NAV-010 · Breadcrumb segments** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: The address bar in row 2 (the navigation bar, §5.2; in the title-bar row while the tab bar is hidden, D-67) shows the location as clickable segments separated by chevrons: `[icon] › This Mac › Macintosh HD › Users › me`.
  - The location icon appears only before the first segment (NAV-011).
  - Hovering highlights a segment. Clicking a segment navigates there with a push (NAV-080).
  - Clicking the last (current) segment re-enumerates the folder like Refresh and adds no history entry.
  - Segment labels are display names (NAV-003, NAV-G002).
  - The bar updates on every navigation and whenever the current folder or one of its ancestors is renamed or moved (NAV-152).
  - For search results the bar shows the scope's segments plus a final "Search Results" crumb (SRCH-007). Clicking an earlier crumb leaves the search.
- Mac implementation: a custom `BreadcrumbBarView: NSView` inside the `AddressBar`, placed on the Liquid Glass chrome of the navigation bar.
  - It is neither `NSPathControl`, which has no per-segment menus, overflow or edit mode, nor an `NSToolbarItem`, because the chrome is custom (§5.2).
  - The segment model comes from `BreadcrumbModel` (ExplorerCore). Segment views are drawn by hand and use `NSTrackingArea` for hover. Separators use the SF Symbol `chevron.right`; the icon is 16 pt from `IconService`.
  - Minimum width is 200 pt. The address bar takes the flexible width, and a splitter separates it from the search field (`ui.searchField.width`, 140–600 pt, default 240).
  - The capsule background matches macOS 26 controls.
- Notes: parity with the Windows 11 23H2 XAML BreadcrumbBar.

**NAV-011 · Location icon at the left edge of the address bar** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: A 16 pt icon of the current location, including custom folder icons, sits left of the first segment.
  - Click: enters edit mode with the whole path selected (NAV-030).
  - ⌘-click: opens the path menu, which lists the current folder and each ancestor up to the root, each with its icon. Choosing an entry navigates the tab. This replaces the proxy-icon path menu, which is not visible (NAV-113).
  - Drag: drags the current folder. Dropping it into another folder creates an alias, or a copy with ⌥, and never moves it. Dropping it into a text field inserts the POSIX path.
  - Virtual locations show their icon but cannot be dragged.
- Mac implementation: an `NSImageView` subclass that implements `NSDraggingSource`. `draggingSession(_:sourceOperationMaskFor:)` returns `[.link, .copy]`, never `.move`. The pasteboard item carries `public.file-url` plus an explicit `.string` (NAV-G003). A drag starts only after 3 pt of movement.
- Notes: in Windows 10, dragging this icon created a shortcut; that default is kept.

**NAV-012 · Chevron subfolder dropdown per segment** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: Each separator chevron is a button. Clicking the chevron after a segment opens a menu of that segment's subfolders.
  - Contents: folders only, plus aliases and symlinks that point to folders; packages are excluded. Hidden folders appear only while `view.showHiddenItems` is on.
  - Order: by display name in natural order, each item with its 16 pt icon. The child that is part of the current path is shown in bold.
  - Choosing an item navigates there with a push. ⌘-choose or middle-click opens a new tab, ⌥⌘ a new window (NAV-016).
  - While the menu is open, the chevron points down.
  - A chevron after the last segment appears only when the current folder has at least one subfolder.
  - More than 1,000 subfolders: the first 1,000 are listed, then "Show All in “%@”" / „Alle in „%@“ anzeigen“, which navigates to that folder.
  - Enumeration longer than 150 ms: a disabled "Loading…" / „Wird geladen …“ row appears and is replaced in place when the list arrives.
  - Folder that is write-only, traverse-only or has no access: the menu shows one disabled item, "Contents not visible" / „Inhalt nicht sichtbar“ (NAV-G023).
  - The first chevron, right of the location icon, is the root chevron (NAV-013).
- Mac implementation:
  - `NSMenu` built on demand from `contentsOfDirectory(at:includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey, .localizedNameKey, .isAliasFileKey, .isSymbolicLinkKey], options: showHidden ? [] : [.skipsHiddenFiles])`, run on a background task. Network folders are always enumerated asynchronously.
  - Sorted with `localizedStandardCompare`; bold via `attributedTitle`; shown with `popUp(positioning:at:in:)` under the chevron. `representedObject` holds the URL, and icons are cached.
  - Only the clicked folder is enumerated: there is no deeper prefetch, and children in TCC-protected locations are listed by name but never opened (NAV-151).
  - Keyboard handling inside the menu is native: arrows, ↩, ⎋ and type-select.
- Notes: the bold in-path child is Windows 7/10 behaviour (unverified in the WinUI bar). During a drag, hovering a chevron opens its menu so the user can drop onto an item (P2, NAV-019). The chevron symbols are `chevron.right` (closed) and `chevron.down` (open).

**NAV-013 · Root chevron / namespace root dropdown** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: The first chevron opens a menu with two parts.
  1. Collapsed ancestors, when the path overflows (NAV-014), root first, followed by a separator.
  2. The top-level locations in navigation pane order: Home, Gallery, iCloud Drive and the other cloud roots, This Mac, the home folder (shown with the user name), Desktop, Documents, Downloads, Applications (the union location, D-52), the mounted volumes, Network, Libraries and Trash.
  
  The list mirrors the navigation pane: a location hidden there through its `navigation.pane.show*` key is omitted here as well. Libraries is therefore listed only when `navigation.pane.showLibraries` is on. The order is fixed; it does not follow the order of the sections the user chose for the pane (PANE-169, D-136).
- Mac implementation: volumes come from `VolumeService` (`FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])`). Titles are localised (NAV-161).
- Notes: Windows lists Home, Gallery, OneDrive, This PC, Libraries, Network, Control Panel, Recycle Bin, the profile folder and Desktop. Control Panel has no equivalent (NAV-170).

**NAV-014 · Overflow collapse for long paths** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: When the segments do not fit, ancestors collapse from the left first.
  - The current folder never collapses. If its name alone does not fit, it is truncated in the middle.
  - An overflow button (`…`) at the left edge opens a menu of the collapsed ancestors in hierarchy order (root first), followed by the root items of NAV-013. The menu uses normal menu height, not Windows 11's undersized flyout.
  - The layout is recalculated when the window resizes, the search splitter moves, panes are toggled or the text size changes.
- Mac implementation: segment widths are measured with `NSAttributedString.size()` in `layout()`. The last segment uses `lineBreakMode = .byTruncatingMiddle`. The overflow symbol is `ellipsis`. Recalculation runs on frame changes and in `viewDidEndLiveResize`.
- Notes: Windows 7/10 used a `«` chevron; Windows 11 uses `…`.

**NAV-015 · Click empty area to edit** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: A click on the empty area right of the last segment, or on the location icon, switches to edit mode with the full path selected. Clicks on segments, chevrons or the overflow button navigate or open their menus instead. Over the empty area the pointer is the I-beam. A double-click on a segment first navigates (the first click) and then enters edit mode showing the new path.
- Mac implementation: a hit test in `mouseDown(with:)` and `addCursorRect(_:cursor: .iBeam)` for the empty area. The breadcrumb is swapped for the `AddressField` (`NSTextField`), then `selectText(nil)` selects the whole path. This is one of the triggers of `address.edit`.
- Notes: Windows behaves the same.

**NAV-016 · Middle-click / ⌘-click on a segment opens a new tab** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: Middle-click or ⌘-click on a segment, or on an item of a chevron menu, opens that folder in a new tab; ⌥⌘-click opens it in a new window. The new tab becomes active (Windows, D-32) unless `general.tabs.openInBackground` is on (default off), and holding ⇧ inverts that choice. The segment tooltip shows the segment's POSIX path and a second line, "⌘-click opens in a new tab" / „⌘-Klick öffnet in einem neuen Tab“.
- Mac implementation: `otherMouseUp(with:)` with `buttonNumber == 2`. Menu actions read `NSApp.currentEvent?.modifierFlags`. The gestures route to `file.openInNewTab` and `file.openInNewWindow` (Appendix A §3.5), and tab placement follows TAB-003.
- Notes: Windows 11 extended middle-click to the address bar in 2026. The earlier "background tab" wording of Appendix A §3.5 is corrected by D-32.

**NAV-017 · Address bar and segment context menu** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: A secondary click opens the Appendix A §5.20 menu: right-click, ⌃-click, a two-finger click, or ⇧⌘M/⇧F10 while the bar has focus. The menu acts on the clicked segment's folder, or on the current folder when the empty area was clicked:
  - Open in New Tab · Open in New Window
  - Copy Address · Copy Address as Text · Edit Address
  - Open Folder Location (only on segments other than the current one) · Open in Terminal · Show in Finder · Pin to Quick Access
  - Properties…
  - Delete Address Bar History
  
  For virtual locations, commands that need a file URL are hidden or disabled by the §5.1 construction rules. Services items, when the system adds any, go at the end of the menu (D-68). In edit mode the menu is the standard text menu (Cut, Copy, Paste, Select All; spelling off; German „Ausschneiden“, „Kopieren“, „Einsetzen“, „Alles auswählen“, D-39) followed by Paste and Go.
- Mac implementation: `ContextMenuLayout` target kind "breadcrumb segment", with `CommandContext.clickedTarget` = the segment's location. German titles come from Appendix A: „Adresse kopieren“, „Adresse als Text kopieren“, „Adresse bearbeiten“, „Ordnerpfad öffnen“, „Eigenschaften …“ and „Adressleistenverlauf löschen“.
- Notes: the Windows 10 menu had Copy address, Copy address as text, Edit address and Delete history.

**NAV-018 · Copy Address / Copy Address as Text / Copy as Path** — `P0` · `full` · owner: ExplorerCommands(AddressCommands)
- Behaviour:
  - `address.copyAddress` puts the location on the pasteboard as a file item plus its POSIX path as text. Pasting into MacExplorer copies the folder (never a cut). Pasting into a text field inserts the path. For virtual locations only text is written: the localised display name, or for search results the `macexplorer://search?…` URI (NAV-050), which is also what `search.copySearchLink` copies (D-56).
  - `address.copyAddressAsText` writes text only: the POSIX path, or the display name or search URI for virtual locations.
  - `edit.copyAsPath` copies the full paths of the selected items, one per line (`\n`) in view order. With no selection it copies the current folder's path.
    - Bindings: ⇧⌘C, with ⌥⌘C as a hidden alternate. In the Finder preset it is ⌥⌘C, and ⇧⌘C is Go ▸ This Mac.
    - Format: `files.copyAsPath.format` = quoted (default, `"/Users/me/a b.txt"`), plain, shellEscaped or fileURL. `~` is used only with `files.copyAsPath.abbreviateHome` (default off). The ⌥ alternate `edit.copyAsPathUnquoted` copies without quotes once.
  - In edit mode, ⌘C copies the selected text (nil-targeted `copy:`).
- Mac implementation: `NSPasteboard.general.clearContents()`, then `writeObjects([url as NSURL])` plus `setString(path, forType: .string)`, because `writeObjects` writes no plain text (NAV-G003). The write goes through the app-wide `FileClipboard`, so a later paste behaves exactly like ⌘C on the folder, and no cut marker applies to it.
- Notes: OPS-014 uses the same `edit.copyAsPath` command in item context menus. Appendix A conflict #10 supersedes the research's ⌥⌘C primary.

**NAV-019 · Drag and drop onto breadcrumb segments** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: Items can be dropped onto any file-system segment to move or copy them into that folder. The file operation runs in the FileOperationEngine, with conflict handling, progress and undo. This entry is the only full specification of breadcrumb drops; OPS-027 points here.
  - Operation: the default and modifier rules of OPS-022 and OPS-023 apply unchanged: same volume = move, other volume = copy. ⌥ forces copy, ⌘ (or ⇧) forces move, ⌥⌘ creates an alias. A secondary-button drag, or `keyboard.alwaysAskOnDrop`, shows the drop menu (Appendix A §3.5, OPS-025).
  - Feedback: the target segment gets a rounded accent-colour highlight. With `files.drag.showDropDescription` on (default), the drop description (OPS-024) reads "Move to “%@”" / „Nach „%@“ verschieben“ or "Copy to “%@”" / „Nach „%@“ kopieren“.
  - Refused drops (no highlight):
    - a move into the folder the items are already in
    - a folder dropped on its own segment or on a segment below it
    - the virtual segments This Mac, Network, Home, Gallery, Libraries and search results
  - The Trash segment moves items to the Trash. A write-only destination shows the drop-box warning first (NAV-G022).
  - Spring-loading on segments works only while `files.drag.springLoadedFolders` is on (default off, NAV-G014). Hovering a segment for the system spring-loading delay then navigates the tab there provisionally (NAV-G010, NAV-G011). During drags that MacExplorer started, Space springs at once.
  - Collapsed and child folders (P2): hovering a chevron (NAV-012) or the overflow button (`…`, NAV-014) during a drag opens its menu, so the user can drop onto a folder listed there, including the collapsed ancestors. Collapsed ancestors are drop targets only through that menu.
- Mac implementation: segment views register with `registerForDraggedTypes([.fileURL] + file-promise types)`, and so do the chevrons and the overflow button for the P2 hover menu. `draggingEntered` and `draggingUpdated` take the operation and the caption from `DropPolicy.operation(for:sources:target:modifiers:)` (OPS-022), which compares `volumeIdentifier` values; `performDragOperation` computes it again with the modifiers at the moment of the drop (OPS-023) and hands off to `FileOperationEngine`. `NSSpringLoadingDestination` reports `.enabled` only while the setting is on.
- Notes: Windows removed segment drops with 23H2 and restored them with KB5037853 (May 2024). The research phrase "spring-loading is expected on the Mac" is superseded by NAV-G014, which makes it optional. OPS-027's P1 priority and its direct drops on the overflow folders are superseded by this entry (P0; overflow folders through the P2 hover menu).

**NAV-020 · Dragging the location icon or a segment out** — `P2` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: Segments of file-system locations are drag sources with the NAV-011 rules: they create an alias or a copy, never a move, and a text field receives the POSIX path. Dropping a segment on the navigation pane's Quick access section pins the folder (PANE-006). A drag starts only after 3 pt of movement, so clicks still navigate.
- Mac implementation: the same `NSDraggingSource` code as NAV-011 (`[.link, .copy]`, explicit `.string`).
- Notes: Windows 10 allowed this; the WinUI address bar may not (unverified).

**NAV-021 · Cloud status indicator in the address bar** — `P2` · `partial` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: For locations inside iCloud Drive or a File Provider domain, a small cloud symbol at the trailing end of the address bar shows the folder's sync state: up to date (`icloud`), uploading (`icloud.and.arrow.up`), downloading (`icloud.and.arrow.down`) or error (`exclamationmark.icloud`). Clicking it opens a popover with the state text. For iCloud Drive the popover also offers "Manage iCloud Storage…" / „iCloud-Speicher verwalten …“, which opens System Settings. VoiceOver reads "Sync status: %@" / „Synchronisierungsstatus: %@“.
- Mac implementation: `CloudStatusService` reads `URLResourceValues.ubiquitousItemDownloadingStatus`, `.ubiquitousItemIsUploading` and `.ubiquitousItemIsDownloading`, and finds the domain through `NSFileProviderManager`. The storage link is `x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings`.
- Notes: partial, because there is no public quota API for iCloud or third-party providers; Windows shows the OneDrive quota.

**NAV-022 · Loading indicator and stop** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Navigation is asynchronous. The user can navigate elsewhere while a folder loads, and the next navigation cancels the previous enumeration.
  - If loading takes longer than 300 ms, a thin indeterminate progress line appears under the address bar, the tab shows a spinner, and Refresh turns into Stop (`xmark`, "Stop" / „Stoppen“).
  - Stop (`view.stop`: ⌘.[L], ⎋[L] or the button) cancels the enumeration and keeps the items already delivered. ⎋ in the item list or tree first cancels a pending cut (D-45) and then dismisses an open infotip; only when neither applies does it stop loading (Appendix A §3.1). ⌘. and the button always stop.
  - Items stream in batches: the first has at most 500 items, then batches of 2,000 (§4.4).
- Mac implementation: `TabModel` runs one Swift `Task` per navigation, with cooperative cancellation. `DirectoryLister` delivers the batches, and a generation counter drops stale ones.
- Notes: Windows 11 animates the tab; Windows 7/10 filled the address bar with a green bar.

#### 6.1.4 Address bar — edit mode

**NAV-030 · Entering edit mode** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: Edit mode can be entered in these ways:
  - `address.edit`: ⌘L, or "Edit Address" / „Adresse bearbeiten“ in Go ▸ and in the context menu
  - a click on the empty address area or on the location icon (NAV-015)
  - `address.showHistory` (F4), which also opens the history list (NAV-063)
  
  The whole text is selected, the segments disappear, and the field shows a focus ring. While the address field edits, file commands act on the text (Appendix A §1.3 rules 9–10).
  `go.goToFolder` (⇧⌘G, "Go to Folder…" / „Gehe zum Ordner …“) opens the Finder-style Go to Folder sheet instead (D-35). The sheet has one text field that uses the same `AddressResolver` (NAV-051), the same AutoSuggest panel (completion) and the same typed-path history. ↩ goes, ⎋ cancels, and commits there are recorded in the typed-path history (NAV-062).
- Mac implementation: `window.makeFirstResponder(field)`, then `field.currentEditor()?.selectAll(nil)`. The sheet is `GoToFolderSheet` in ExplorerDialogsUI, shown through `DialogPresenting`. ⌘L is the Mac binding for both Windows chords Ctrl+L and Alt+D (D-35). ⌥D itself is not bound, because it types "∂" (Appendix A conflict #12; see Open issues).
- Notes: Windows uses Ctrl+L, Alt+D and F4.

**NAV-031 · Edit-mode text content** — `P0` · `full` · owner: ExplorerCore(BreadcrumbModel)
- Behaviour: The edit text depends on the location.
  - File-system locations: the POSIX path (`/Users/me/Documents`, colon form, NAV-G003).
  - Virtual locations: the localised name ("Home", "Gallery", "This Mac", "Network", "Trash", "Libraries", "Tags" for All Tags, "Applications", "Utilities" / „Start“, „Katalog“, „Dieser Mac“, „Netzwerk“, „Papierkorb“, „Bibliotheken“, „Tags“, „Programme“, „Dienstprogramme“).
  - Mounted network shares and hosts: the network form set by `navigation.addressBar.networkPathStyle` — url (default: `smb://server/share/sub`) or unc (`\\server\share\sub`). Both forms are always accepted as input.
  - Search results: their `macexplorer://search?…` URI (NAV-050).
  - Archives: the archive path + inner path (NAV-007).
  - Tag views: `macexplorer://search?tag=<name>` (percent-encoded); the alias `tag:<name>` is accepted as input (SEARCH-G011).
  - Devices: the device name + `/` + the inner path (DEV-028).
  
  `~` abbreviates the home folder only with `navigation.abbreviateHome` on (default off, Windows parity). The field uses the system font with monospaced digits, not a monospaced font.
- Mac implementation: `BreadcrumbModel.editText(for:settings:)` is pure and table-tested.
- Notes: Windows shows `C:\Users\me\Documents`, or the display name for virtual folders.

**NAV-032 · Commit, cancel and alternate commits** — `P0` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour:
  - ↩ goes: navigate, open or launch per NAV-051. ⌘↩ opens the result in a new tab, ⌥⌘↩ in a new window. ⌥↩ on a file path reveals and selects the file in its folder instead of opening it (NAV-125).
  - ⎋ restores the breadcrumb and the original path. If a suggestion list is open, the first ⎋ closes it and the second reverts.
  - Losing focus, for example by clicking elsewhere, reverts.
  - After a failed resolution (NAV-052) the field stays in edit mode with the input selected.
  - While editing, a trailing Go button (`arrow.right`, "Go" / „Öffnen“) replaces Refresh and commits on click.
- Mac implementation: `control(_:textView:doCommandBy:)` handles `insertNewline:`, `cancelOperation:` and `insertNewlineIgnoringFieldEditor:` (⌥↩), and reads the modifiers from `NSApp.currentEvent`. `controlTextDidEndEditing` reverts unless the end reason was a commit. ⌘↩ and ⌥⌘↩ are also W-scope bindings of `file.openInNewTab` and `file.openInNewWindow`; while the field edits they are forwarded to the address controller (Appendix A §1.4, §3.2).
- Notes: the Go button restores a Windows 10 behaviour.

**NAV-033 · Input normalisation** — `P0` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: Before resolution, the input goes through these steps in order:
  1. Trim whitespace and newlines; pasted text often ends with `\n`.
  2. Strip one pair of surrounding quotes: `"…"`, `'…'`, `“…”` or `„…“`.
  3. Decode `file://` URLs (`URL(string:)?.isFileURL`), including their percent-encoding. `file://server/share` becomes `smb://server/share` (DEV-050).
  4. Collapse repeated `/`, except the `//` after a scheme.
  5. Unescape shell escapes (`\ ` → space and similar), but only if the path does not exist as typed and does exist after unescaping. Paths copied from Terminal contain them.
  6. Treat `\` as a separator only in UNC input (NAV-049) and after a drive letter in drive-letter mode (NAV-053). A doubled `\\` also counts as one separator in those forms. Everywhere else `\` is a legal name character.
  7. Expand `~` and `~user` (`NSString.expandingTildeInPath`, `FileManager.default.homeDirectory(forUser:)`).
  8. Remove a trailing `/`, except for `/` itself. Whether one was present is remembered for the package rule (NAV-006).
  9. Resolve `.` and `..` logically (`URL.standardized`), without resolving symlinks.
- Mac implementation: a pure function in `AddressResolver`, table-tested with inputs from Terminal, Xcode, chat apps and Windows-style quoted "Copy as path" output.
- Notes: Windows (May 2026 quality update) also accepts quoted paths and doubled backslashes.

**NAV-034 · Text editing keys in the address field** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: The address field uses native macOS editing: ⌥←/⌥→ move by word, ⌘←/⌘→ move to the start or end, ⌥⌫ deletes a word, ⌘⌫ deletes to the start. ⌘A, ⌘Z and ⌘X/⌘C/⌘V work, as do Look Up, Services and dictation. `/` counts as a word boundary, so ⌥⌫ deletes one path component at a time (`/Users/me/Documents` → `/Users/me/`), matching Windows Ctrl+Backspace.
- Mac implementation: a custom field editor returned from `windowWillReturnFieldEditor(_:to:)`. `deleteWordBackward:` is handled in `doCommandBy`, and `selectionRange(forProposedRange:granularity:)` is overridden so double-click selects one component.
- Notes: none.

**NAV-035 · Paste and Go** — `P2` · `full` · owner: ExplorerCommands(AddressCommands)
- Behaviour: `address.pasteAndGo` ("Paste and Go" / „Einsetzen und öffnen“, D-12, D-39) appears in the edit-mode context menu and in Go ▸ Address Bar ▸. It reads the pasteboard text, or a file URL, normalises it (NAV-033) and resolves it (NAV-051) as if it had been typed and committed with ↩. The input is recorded in the typed-path history. The item is enabled only when the pasteboard holds text or a file URL, and it has no default shortcut.
- Mac implementation: `NSPasteboard.general.string(forType: .string)`, falling back to `readObjects(forClasses: [NSURL.self])`.
- Notes: Mac enhancement (Safari has Paste and Go). The research proposal ⌃⌘G is not adopted: Appendix A defines no binding.

**NAV-036 · Optional "always show text path" mode** — `P2` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: `navigation.addressBar.style` is breadcrumbs (default) or text: "Address bar shows: Breadcrumbs · The path as text" / „Adressleiste zeigt: Pfadsegmente · Den Pfad als Text“.
  - In text mode the bar always shows the edit text of NAV-031, without segments or chevrons. A click places the caret.
  - ↩ and ⎋ work as in NAV-032; ⎋ restores the current location's text.
  - Dropping items onto the field is refused in this mode (there are no segment targets).
- Mac implementation: `AddressBar` keeps the `AddressField` permanently visible, and focus loss restores the text instead of swapping views.
- Notes: Windows has no such option, although users often ask for one.

#### 6.1.5 Address input resolution

**NAV-040 · Absolute paths** — `P0` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: Absolute input is a POSIX path (`/…`), `~`, `~/x` or `~user/x`. A folder navigates with a push. A package follows NAV-006, a file NAV-046 and an alias NAV-005. A path that does not exist leads to NAV-052. `/` is the file-system root, shown as the boot volume. Windows forms (`C:\…`, `D:`) are recognised only in drive-letter mode (NAV-053). `\\?\` and `\\.\` prefixes are rejected with the can't-find error.
- Mac implementation: existence and kind are checked off the main actor through the injected `FileSystemAccess` protocol (D-37; `fileExists(atPath:isDirectory:)` plus the resource values `.isDirectoryKey`, `.isPackageKey` and `.isAliasFileKey` in the ExplorerFileSystem implementation).
- Notes: none.

**NAV-041 · Relative paths** — `P0` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: Input that is not absolute is resolved against the current folder: `sub`, `sub/deeper`, `./x`, `..`, `../..`.
  - `.` re-navigates to the current folder like Refresh, without a history entry.
  - From a virtual location (Home, This Mac, Trash, …) relative input resolves against the home folder. From search results it resolves against the search scope folder.
  - A bare child name with no literal match resolves by its localised name: typing "Programme" while in `/` finds `/Applications`.
- Mac implementation: `URL(fileURLWithPath: input, relativeTo: currentFolderURL).standardized`.
- Notes: in Windows, `\` means the root of the current drive; on the Mac `/` always means the file-system root.

**NAV-042 · Environment variables** — `P1` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: `%VAR%` (the Windows habit), `$VAR` and `${VAR}` (the Unix habit) are expanded before resolution. `%…%` names are case-insensitive; `$` names are case-sensitive. An unknown variable stays literal and so leads to the can't-find error. AutoSuggest shows the expansion as a secondary line, for example "→ /Users/me/Library/Application Support". A Windows name that the environment does not define maps to its Mac equivalent:

  | Windows variable | Mac expansion |
  |---|---|
  | `%USERPROFILE%`, `%HOMEPATH%`, `%HOME%` | `~` (`FileManager.default.homeDirectoryForCurrentUser`) |
  | `%APPDATA%`, `%LOCALAPPDATA%` | `~/Library/Application Support` |
  | `%TEMP%`, `%TMP%` | `NSTemporaryDirectory()` (the per-user `$TMPDIR` under `/var/folders/…`) |
  | `%WINDIR%`, `%SYSTEMROOT%` | `/System` |
  | `%PROGRAMFILES%`, `%PROGRAMFILES(X86)%` | `/Applications` |
  | `%PROGRAMDATA%`, `%ALLUSERSPROFILE%` | `/Library/Application Support` |
  | `%PUBLIC%` | `/Users/Shared` |
  | `%ONEDRIVE%` | the OneDrive File Provider root, if present (otherwise it stays unexpanded) |
  | `%USERNAME%` | `NSUserName()` |
  | `%COMPUTERNAME%` | `Host.current().localizedName` |
- Mac implementation: variables come from `ProcessInfo.processInfo.environment`, merged with the login-shell environment. The shell environment is read once in the background through the injected `ProcessRunning` protocol (ExplorerSystem `ProcessRunner`, D-37: `$SHELL -l -i -c 'env -0'`, 5 s timeout, only the NUL-separated output is parsed) and handed to the pure resolver as a value, so variables from `.zprofile` work. Real environment values always win over the table.
- Notes: none.

**NAV-043 · `shell:` commands** — `P1` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour: `shell:<Name>` is case-insensitive, and names may contain spaces (`shell:My Music`). A sub-path may follow after `/` or `\` (`shell:Downloads/sub`). After the user types `shell:`, AutoSuggest lists the names. The table is authoritative (DEV-118 duplicates part of it):

  | `shell:` name | Target |
  |---|---|
  | `Desktop`, `ThisPCDesktopFolder` | `~/Desktop` |
  | `Downloads` | `~/Downloads` |
  | `Personal`, `Documents`, `DocumentsLibrary` | `~/Documents` |
  | `My Music`, `MusicLibrary` | `~/Music` |
  | `My Pictures`, `PicturesLibrary`, `Camera Roll`, `SavedPictures` | `~/Pictures` |
  | `My Video`, `VideosLibrary` | `~/Movies` |
  | `Profile`, `UsersFilesFolder` | `~` |
  | `UserProfiles` | `/Users` |
  | `Public`, `Common Documents` | `/Users/Shared` |
  | `AppData`, `Local AppData` | `~/Library/Application Support` |
  | `Cache`, `InternetCache` | `~/Library/Caches` |
  | `Fonts` / `Common Fonts` (Mac-only name) | `~/Library/Fonts` / `/Library/Fonts` |
  | `ProgramFiles`, `ProgramFilesX86`, `AppsFolder`, `Common Programs` | `/Applications` |
  | `UserProgramFiles` | `~/Applications` |
  | `Windows` / `System`, `SystemX86` | `/System` / `/System/Library` |
  | `Startup` / `Common Startup` | `~/Library/LaunchAgents` / `/Library/LaunchAgents`; AutoSuggest adds the row "Open Login Items Settings" / „Einstellungen für Anmeldeobjekte öffnen“ (`x-apple.systempreferences:com.apple.LoginItems-Settings.extension`) |
  | `SendTo` | `~/Library/Application Support/MacExplorer/SendTo` (DEV-120) |
  | `Templates` | `~/Library/Application Support/MacExplorer/Templates` (§4.8) |
  | `Recent` | Home, Recent section focused |
  | `Favorites`, `Links` | Home, Quick access section |
  | `RecycleBinFolder` | Trash |
  | `MyComputerFolder` | This Mac |
  | `NetworkPlacesFolder` | Network |
  | `Libraries` | Libraries (NAV-173) |
  | `Searches` | the saved-search folder of `SavedSearchStore` (SRCH-089) |
  | `Screenshots` | the `location` value of the `com.apple.screencapture` defaults domain, else `~/Desktop` |
  | `OneDrive` | the first `~/Library/CloudStorage/OneDrive-*` root |
  | `iCloudDrive` (Mac-only name) | iCloud Drive root |
  | `Utilities` (Mac-only name) | `/Applications/Utilities` |
  | `Library` (Mac-only name) | `~/Library` |
  | `ControlPanelFolder` / `PrintersFolder` | opens System Settings / Printers & Scanners (NAV-170) |
  | `History`, `Cookies`, `Quick Launch`, `ConnectionsFolder`, `ChangeRemoveProgramsFolder`, unknown names; `OneDrive` without an installed provider | can't-find error (NAV-052) with the hint "This Windows folder has no equivalent on the Mac." / „Dieser Windows-Ordner hat auf dem Mac keine Entsprechung.“ |

  `shell:::{GUID}` is handled by NAV-044.
- Mac implementation: `KnownFolderTable` inside `AddressResolver` (pure). Folder URLs come from `FileManager.urls(for:in:)` where a search-path directory exists.
- Notes: partial, because Windows-only folders have no Mac target.

**NAV-044 · CLSID / `::{GUID}` locations** — `P2` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour: `shell:::{GUID}` and `::{GUID}` are case-insensitive, and the braces are required. The mapped GUIDs are:
  - `{20D04FE0-3AEA-1069-A2D8-08002B30309D}` (This PC) → This Mac
  - `{645FF040-5081-101B-9F08-00AA002F954E}` (Recycle Bin) → Trash
  - `{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}` (Network) → Network
  - `{f874310e-b6b7-47dc-bc84-b9e6b38f5903}` (Home) and `{679f85cb-0220-4080-b29b-5540cc05aab6}` (Quick access) → Home
  - `{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}` (Gallery) → Gallery
  
  Every other GUID, including God Mode `{ED7BA470-8E54-465E-825C-99712043E01C}`, produces the can't-find error. These forms are not shown in AutoSuggest.
- Mac implementation: a static table in `AddressResolver`.
- Notes: a power-user feature. It is partial because only locations with a Mac equivalent are mapped.

**NAV-045 · Namespace display names as input** — `P1` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: Typing the name of a top-level location navigates there. Matching ignores case and diacritics and compares against the English names and the current UI language's names:
  - Home / Start, plus "Quick access" / „Schnellzugriff“; "Recents" / „Zuletzt benutzt“ opens Home with the Recent section focused
  - Gallery / Katalog
  - This Mac / Dieser Mac, plus "This PC", "Computer", „Dieser PC“
  - Network / Netzwerk
  - Trash / Papierkorb, plus "Recycle Bin"
  - iCloud Drive
  - AirDrop, which opens AirDrop (DEV-139)
  - Libraries / Bibliotheken
  - Applications / Programme and Utilities / Dienstprogramme, which open the union locations of NAV-076 (D-52, DEV-114)
  - Desktop / Schreibtisch, Documents / Dokumente, Downloads, Movies / Filme (plus "Videos"), Music / Musik, Pictures / Bilder
  - the user's home folder name and Library
  - the names of mounted volumes
  
  A child of the current folder with the same name wins (NAV-051: step 5 comes before step 6).
- Mac implementation: `compare(_:options: [.caseInsensitive, .diacriticInsensitive])`. Names come from the String Catalog and from the system folders' `localizedName`.
- Notes: localised Windows accepts its local names too („Papierkorb“, „Dieser PC“).

**NAV-046 · Typing a file path opens the file** — `P1` · `full` · owner: ExplorerCommands(AddressCommands)
- Behaviour: A path to a file opens that file with its default app. The tab stays where it is, the address bar returns to breadcrumb mode, and the input is recorded in the typed-path history. ⌥↩ reveals and selects the file in its folder instead (NAV-032, NAV-125). A file without a default app opens the Choose Application sheet, whose choice applies *Just Once* by default; *Always* sets the type-wide default (D-68). Quarantine and Gatekeeper prompts come from the system.
- Mac implementation: `ApplicationService` calls `NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())`.
- Notes: Windows opens files the same way (ShellExecute).

**NAV-047 · Typing a program name launches it in the current folder** — `P1` · `partial` · owner: ExplorerCommands(AddressCommands)
- Behaviour: Input that is not a location (NAV-051 step 7) is split into a command and its arguments with shell-style tokenisation, then resolved in this order:
  1. Shell aliases. `cmd`, `powershell`, `pwsh`, `wt`, `terminal`, `term`, `bash`, `zsh` and `sh` without arguments open the terminal app set in `integrations.terminalApp` (default `com.apple.Terminal`) at the current folder. Unlike Windows, `wt` also opens in the current folder. With arguments they run as in step 4.
  2. Windows app aliases. `notepad` → TextEdit, `calc` → Calculator, `control` → System Settings, `taskmgr` → Activity Monitor, `mspaint` → Preview, and `explorer [path]` → a new MacExplorer window at the path or at the current folder. `regedit` → can't-find error with the NAV-043 hint.
  3. An app by name, case-insensitive and including localised display names. MacExplorer searches `/Applications`, `/System/Applications`, `/System/Applications/Utilities`, `/Applications/Utilities` and `~/Applications`, then runs the Spotlight query `kMDItemContentType == "com.apple.application-bundle" && kMDItemDisplayName ==[cd] name`. The app is launched with `openApplication(at:configuration:)`. The current folder is passed as a document if the app declares that it opens folders, and the arguments go through `OpenConfiguration.arguments`.
  4. A command-line tool found on the login-shell `PATH` (NAV-042). It runs in the terminal app from a temporary `.command` file (`cd -- '<folder>' && <command line>`, mode 0700, in the per-user temporary directory, removed at the next launch). This avoids Apple Events and their Automation prompt.
  
  The first AutoSuggest row previews what ↩ will do, for example "Run “%@” in Terminal" / „„%@“ im Terminal ausführen“.
- Mac implementation: `TerminalLauncher` and `ApplicationService` in ExplorerSystem.
- Notes: partial, because Windows-only programs have no equivalent and command-line tools need a terminal window. Open in Terminal itself is DEV-128.

**NAV-048 · Typing URLs** — `P1` · `partial` · owner: ExplorerCommands(AddressCommands)
- Behaviour: URLs are recorded in the typed-path history.
  - `http://`, `https://` and input that starts with `www.` open in the default browser, and the tab stays where it is (Windows).
  - `smb://`, `cifs://`, `afp://` and `nfs://` mount the share, with the progress sheet of NAV-049, and then navigate to the mount point plus the sub-path.
  - WebDAV shares are connected through Connect to Server (⌘K, DEV-044) or typed in the UNC WebDAV forms of DEV-050, because typed `http(s)` URLs always go to the browser.
  - `ftp://` goes to the default handler, and a note explains that FTP folders cannot be browsed: "MacExplorer can’t browse FTP servers. The address was opened in “%@”." / „MacExplorer kann keine FTP-Server durchsuchen. Die Adresse wurde in „%@“ geöffnet.“ Without a handler it shows the can't-find error.
  - `vnc://` opens Screen Sharing, and `x-apple.systempreferences:` opens System Settings.
  - `mailto:` and any other scheme with a registered handler go to that handler. A scheme without a handler shows the can't-find error.
  - `macexplorer://` URLs are handled internally (the §7 URL scheme: `open`, `reveal`, `search`). `search-ms:` is NAV-050.
- Mac implementation: `NSWorkspace.shared.open(_:)` and `NSWorkspace.shared.urlForApplication(toOpen:)` (`ApplicationService`). Mounting uses `NetworkMounter` (`NetFSMountURLAsync`, with the system credential UI through `kNAUIOptionKey: kNAUIOptionAllowUI`).
- Notes: partial, because in-app FTP browsing is out of scope. Windows still browses `ftp://` in Explorer (legacy).

**NAV-049 · UNC paths and network addresses** — `P1` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour:
  - `\\server\share\sub\dir` becomes `smb://server/share` plus the inner path `sub/dir`. If the share is already mounted (a mounted volume has a matching `volumeURLForRemounting`), MacExplorer navigates at once. Otherwise it mounts the share under the connection progress sheet of DEV-044, "Connecting to “%@”…" / „Verbindung zu „%@“ wird hergestellt …“ (string key `network.connecting.message`, `%@` = the server name), which has a Cancel button, and then navigates to the mount point plus the inner path.
  - `\\server`, `\\192.168.1.10` and `smb://server` go to `Network › server` (`.networkHost`), which lists the server's shares. `\\` alone makes AutoSuggest list the discovered computers.
  - Other UNC forms (admin shares, WebDAV `\\host@SSL@443\DavWWWRoot\p`, `file://server/share`) are converted as in DEV-050. `\\?\` and `\\.\` device paths show the can't-find error.
  - An unreachable server shows the can't-find sheet, "MacExplorer can’t find “\\server”." (Windows shows the same text).
  - Mounted shares are displayed as `navigation.addressBar.networkPathStyle` says (default `smb://server/share/…`); typed UNC paths are always accepted.
- Mac implementation:
  - `NetworkMounter` mounts with `NetFSMountURLAsync`, which is cancellable.
  - `network.connecting.message` is the only wording for this state. It lives in the ExplorerModel table, so this sheet, the DEV-044 sheet (ExplorerDialogsUI) and the slow-volume text of VIEWS-G263 (ExplorerModel `FolderContents`) show the same string.
  - Shares are listed with `/usr/bin/smbutil view -g //server` (guest) or `smbutil view //user@server`, run through the injected `ProcessRunning` protocol (ExplorerSystem `ProcessRunner`, D-37); the "Share / Type / Comments" table is parsed.
  - Info.plist: `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_smb._tcp`) and `NSNetworkVolumesUsageDescription`.
  - SMB sends no remote change notifications, so updates rely on Refresh (NAV-073) and on polling (DEV area).
- Notes: partial, because share enumeration depends on `smbutil`. Connect to Server (⌘K) is DEV-043 and DEV-044.

**NAV-050 · `search-ms:` and app-specific URIs** — `P2` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour: `macexplorer://search?query=<q>&scope=<percent-encoded POSIX path>` and the Windows form `search-ms:query=<q>&crumb=location:<path>` both open a search-results location (`Location.search`) for that scope. Windows paths are converted as in NAV-049 and NAV-053, and a missing scope means the current folder. In edit mode a search-results page shows its `macexplorer://search?…` URI, so it can be copied and reused. The Windows query syntax is translated by the AQS parser where possible; parts that cannot be translated stay as literal text terms.
- Mac implementation: the URI is parsed with `URLComponents`, and the search itself is `SearchEngine` (SRCH-007).
- Notes: partial, because Windows query syntax is only partly translatable.

**NAV-051 · Input resolution order** — `P0` · `full` · owner: ExplorerCore(AddressResolver)
- Behaviour: resolution is a deterministic pipeline, and the first match wins:
  1. Normalise (NAV-033).
  2. Expand variables (NAV-042).
  3. Special forms: a known-scheme URL (NAV-048, NAV-050, NAV-G004), `shell:` (NAV-043), `::{` (NAV-044), `\\` (NAV-049), a drive letter when that mode is on (NAV-053).
  4. An absolute path (`/`, `~`) (NAV-040): a file follows NAV-046, a package NAV-006, an alias NAV-005.
  5. A relative path that exists below the current folder (NAV-041).
  6. A known location name (NAV-045).
  7. A program name (NAV-047).
  8. A `www.` or domain-like input whose top-level domain is on the bundled TLD list goes to the browser. An unknown `scheme:` with a registered handler goes to that handler.
  9. The can't-find error (NAV-052), with the colon fallback of NAV-G004 and a close-match suggestion.
  
  The first AutoSuggest row always previews the action: "Open Folder" / „Ordner öffnen“, "Open with %@" / „Mit %@ öffnen“, "Run in Terminal" / „Im Terminal ausführen“ or "Open in %@" / „In %@ öffnen“ (the browser).
- Mac implementation: `AddressResolver.resolve(_:context:) async -> Resolution`. `Resolution` has the cases `.navigate(Location, selecting:)`, `.openFile(URL)`, `.launchApp(URL, arguments:)`, `.runInTerminal(command:folder:)`, `.openURL(URL)`, `.mount(URL, innerPath:)`, `.openSystemSettings(URL)` and `.notFound(suggestion:)`. File-system access goes through the injected `FileSystemAccess` protocol (D-37), so the table test runs without disks.
- Notes: Microsoft does not document the Windows order; the observed order is the same.

**NAV-052 · "Can't find" error** — `P0` · `full` · owner: ExplorerDialogsUI(NavigationAlerts)
- Behaviour: A failed resolution shows a window-modal warning sheet. The message reads "MacExplorer can’t find “%@”." / „MacExplorer kann „%@“ nicht finden.“ and the informative text "Check the spelling and try again." / „Überprüfe die Schreibweise und versuche es erneut.“
  - The sheet has an OK button; ↩ and ⎋ both dismiss it.
  - When a close match exists, a second button "Go to “%@”" / „Zu „%@“ wechseln“ navigates there. A close match is a case-insensitive match or a Levenshtein distance of at most 2 among the siblings of the last existing ancestor, or the colon fallback of NAV-G004.
  - After the sheet closes, the field stays in edit mode with the input selected.
  - The same sheet is used for unreachable UNC servers and unknown `shell:` names (with the NAV-043 hint).
  - Every failure is logged (`os.Logger`, category `nav` (D-38), the input marked `.private`).
- Mac implementation: `NSAlert` with `alertStyle = .warning`, shown with `beginSheetModal(for:)` through `DialogPresenting`.
- Notes: Windows shows a modal box titled "File Explorer": "Windows can't find '<input>'. Check the spelling and try again." The German text uses „du“ (D-12) instead of Windows' „Sie“.

**NAV-053 · Windows-style drive-letter paths (optional)** — `P2` · `partial` · owner: ExplorerCore(AddressResolver)
- Behaviour: This mode is controlled by `advanced.interpretDriveLetters` (default off; "Accept Windows drive letters in the address bar (`C:\…`)").
  - While it is on, `C:\` maps to the startup volume `/`.
  - Other letters use `advanced.driveLetters`, where the user assigns letters to volumes by UUID in Settings ▸ Advanced ▸ Compatibility (default {C: startup volume}). Unassigned letters from D: onwards go to the remaining mounted volumes in This Mac order.
  - Backslashes become `/`, and `C:` alone opens the volume root. A letter without a volume shows the can't-find error.
  - Only `^[A-Za-z]:[\\/]` and `^[A-Za-z]:$` are treated as drive letters (NAV-G004).
- Mac implementation: `AddressResolver` step 3, using the `VolumeSnapshot` of NAV-002.
- Notes: partial, because macOS has no stable drive-letter concept. The mode helps with paths pasted from Windows VMs and documentation.

#### 6.1.6 AutoSuggest and typed-path history

**NAV-060 · AutoSuggest dropdown while typing** — `P0` · `full` · owner: ExplorerChromeUI(AddressSuggestionPanel)
- Behaviour: With `navigation.addressBar.suggestions` on (default), typing opens a list under the address field.
  - Row sources:
    - children of the folder typed so far whose names start with the partial last component (case- and diacritic-insensitive; folders first, then files)
    - matching typed-path history entries
    - after `shell:` the known names, after `%` or `$` the variable names, after `\\` the discovered hosts
  - The top row previews the ↩ action (NAV-051). There are at most 12 rows, deduplicated by resolved target.
  - Each row shows an icon, the display name, the dimmed POSIX path and a badge: "History" / „Verlauf“, "Folder" / „Ordner“ or "File" / „Datei“.
  - Keys: ↓/↑ select a row and put its text into the field; ↩ goes; ⌘↩ opens the row in a new tab; ⎋ closes the list, and a second ⎋ reverts (NAV-032).
  - Mouse: a click on a row goes; a middle-click opens it in a new tab. The list always closes after a row is chosen.
  - ⌥↓ opens the list without typing, showing history (NAV-063).
  - Hidden items appear only while `view.showHiddenItems` is on or when the partial component starts with `.`.
  - Folders that cannot be listed (NAV-G023, NAV-G024) or are TCC-protected are skipped silently, so AutoSuggest never triggers a prompt. In a traverse-only folder, an existing child that the typed text names exactly is shown as the only row.
  - Frequent folders (NAV-142) rank higher among rows that match equally well.
  - VoiceOver announces "%lld suggestions" / „%lld Vorschläge“.
- Mac implementation:
  - The list is a borderless child `NSPanel` (`.nonactivatingPanel`, `NSVisualEffectView` material `.menu`) with an `NSTableView`.
  - Keys arrive through `control(_:textView:doCommandBy:)` (`moveUp:`, `moveDown:`, `insertNewline:`, `cancelOperation:`).
  - Suggestions are computed on a background `Task`, debounced by 80 ms and cancelled by the next keystroke. The parent directory is listed once and cached for the typing session.
  - The announcement uses `NSAccessibility.post(element:notification: .announcementRequested, userInfo:)`.
- Notes: the Go to Folder sheet (NAV-030) uses the same panel. The May 2026 Windows fix that makes the list close reliably is matched.

**NAV-061 · Inline AutoComplete** — `P2` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: With `navigation.addressBar.inlineCompletion` on (default off; "Complete addresses inline" / „Adressen während der Eingabe ergänzen“), each keystroke that inserts characters appends the rest of the top suggestion as selected text, provided the typed text is a prefix of it. Deletions append nothing. → or ↩ accepts the completion, typing on replaces it, and ⌫ removes it. It works independently of the suggestion list.
- Mac implementation: `setSelectedRange` on the field editor, using the same candidate computation as NAV-060.
- Notes: Windows option "Use inline AutoComplete in File Explorer and Run Dialog" (`Append Completion`, default off).

**NAV-062 · Typed-path history** — `P1` · `full` · owner: ExplorerStores(AddressHistoryStore)
- Behaviour: Successful commits of text typed or pasted into the address field, the Go to Folder sheet or Paste and Go are recorded: navigations, file opens, app launches and URLs.
  - Order and size: most recent first, at most 25 entries; the oldest entry drops out. Re-entering an existing entry moves it to the top.
  - Not recorded: failed commits, and navigation by clicks, buttons, keys, the navigation pane or the Go menu.
  - Entries keep the user's input form (`%APPDATA%`, `~/x`, `\\server\share`) and are deduplicated case-insensitively by resolved target.
  - The history is shared by all windows and tabs, and changes appear everywhere at once.
  - With `privacy.saveAddressHistory` off (default on), nothing new is recorded; existing entries stay until they are cleared (NAV-064).
- Mac implementation: `AddressHistoryStore` stores versioned JSON in `~/Library/Application Support/MacExplorer` (atomic, debounced writes, injectable base directory). ExplorerModel exposes a `@MainActor` observable facade.
- Notes: Windows `TypedPaths` `url1`…`url25`.

**NAV-063 · History dropdown button and F4** — `P1` · `full` · owner: ExplorerChromeUI(AddressSuggestionPanel)
- Behaviour: Three triggers open the suggestion panel in edit mode:
  - the trailing `chevron.down` button inside the address capsule
  - F4 (`address.showHistory`, "Show Address History" / „Adressverlauf anzeigen“; fn F4 unless standard function keys are on)
  - ⌥↓ in the field
  
  Until the user types, the panel lists the typed-path history (most recent first) and a "Recent Folders" / „Benutzte Ordner“ section (NAV-141). F4 or ⎋ closes it again, and choosing an entry goes.
- Mac implementation: the same panel as NAV-060. While the field edits, the W-scope F4 binding is forwarded to the address controller (Appendix A §3.4).
- Notes: Windows F4 and the ▾ button at the end of the address bar.

**NAV-064 · Deleting address-bar history and clearing MacExplorer history** — `P1` · `full` · owner: ExplorerCommands(AddressCommands)
- Behaviour:
  - `address.clearHistory` ("Delete Address Bar History" / „Adressleistenverlauf löschen“, in the address context menu and Go ▸ Address Bar ▸) clears the typed-path history at once, like Windows "Delete history".
  - Single entries: ⌦ on a highlighted history row, or the ⓧ button that appears on hover, removes that entry (a Mac enhancement).
  - `go.clearRecentFolders` ("Clear Menu" / „Einträge löschen“) clears Go ▸ Recent Folders.
  - `tools.clearHistory` ("Clear MacExplorer History…" / „MacExplorer-Verlauf löschen …“, also in Settings ▸ Privacy) asks for confirmation first (D-10; ⌥-click skips it), in a sheet that names what is cleared:
    - cleared: the recent-files baseline, frequent folders and their exclusions, the typed address history, the search history, Recent Folders, the Dock recents (`NSDocumentController.shared.clearRecentDocuments(nil)`) and the reopen-closed-tab stack
    - kept: pins, favorites, tags, saved searches and the history of open tabs (Appendix B B.1.4)
- Mac implementation: the commands call `AddressHistoryStore` and `RecentItemsStore`.
- Notes: Windows applies "Clear File Explorer history" without confirmation; D-10 deviates on purpose.

**NAV-065 · AutoSuggest on/off setting** — `P2` · `full` · owner: ExplorerChromeUI(AddressSuggestionPanel)
- Behaviour: `navigation.addressBar.suggestions` (default on; "Show suggestions while typing" / „Vorschläge während der Eingabe anzeigen“). When it is off, no list opens while typing. The stored history remains, and F4, ⌥↓ and the ▾ button still show it.
- Mac implementation: `AddressSuggestionPanel` observes the setting.
- Notes: Windows `HKCU\…\Explorer\AutoComplete\AutoSuggest`.

**NAV-066 · Tab completion in the address field (optional)** — `P2` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: `navigation.addressBar.tabCompletion` (default off; "Complete paths with the Tab key (like Terminal)" / „Pfade mit der Tabulatortaste ergänzen (wie im Terminal)“).
  - When it is on, ⇥ in the address field completes the longest common prefix of the matching children. A second ⇥ cycles through the candidates, ⇧⇥ cycles backwards, and ⇥ with no candidate beeps.
  - When it is off, ⇥ leaves the field through the key-view loop (NAV-092).
- Mac implementation: `insertTab:` handled in `control(_:textView:doCommandBy:)`.
- Notes: Windows does not use Tab for suggestions by default (`SHACF_USETAB`).

#### 6.1.7 Navigation buttons and menus

**NAV-070 · Back** — `P0` · `full` · owner: ExplorerCommands(GoCommands)
- Behaviour: `go.back` ("Back" / „Zurück“, symbol `chevron.backward`, leftmost in the navigation bar) moves to the previous entry in the tab's history and restores its view state (NAV-081). It is disabled when the back stack is empty. Press-and-hold or a secondary click shows the back list (NAV-074).
  - Windows preset bindings: ⌘[ (menu), ⌘←[L], ⌫[L] (NAV-091), mouse button 4 (NAV-100) and the swipe (NAV-101).
  - Finder preset bindings: ⌘[ and ⌘←[L].
  - Menus show the chord for the current layout; on a German layout ⌘[ appears as ⌘Ö (automatic key-equivalent localisation).
- Mac implementation: `NavigationButtons` (ExplorerChromeUI) are borderless glass buttons in the navigation bar, and their state comes from `CommandState`. The handler calls `TabModel.goBack()`.
- Notes: Windows Alt+←, Backspace and XButton1. ⌥← is not bound, because it moves by word in text (Appendix A conflict #11).

**NAV-071 · Forward** — `P0` · `full` · owner: ExplorerCommands(GoCommands)
- Behaviour: `go.forward` ("Forward" / „Vorwärts“, symbol `chevron.forward`) moves to the next history entry and restores its view state. Bindings: ⌘], ⌘→[L], mouse button 5 and the swipe. It is disabled when the forward stack is empty, and press-and-hold or a secondary click shows the forward list (NAV-074).
- Mac implementation: as NAV-070, with `TabModel.goForward()`.
- Notes: Windows Alt+→ and XButton2.

**NAV-072 · Up** — `P0` · `full` · owner: ExplorerCommands(GoCommands)
- Behaviour: `go.up` ("Up" / „Nach oben“, symbol `arrow.up`, ⌘↑[L] in the I, N, TS and BC scopes) navigates to `parent(of:)` (NAV-002) with a push. It then selects, focuses and centres the child the user came from. It is disabled at roots. From search results Up goes to the scope folder. `go.enclosingInNewTab` (⌃⌘↑, "Enclosing Folder in New Tab" / „Übergeordneten Ordner in neuem Tab öffnen“) opens the parent in a new tab, with the child selected.
- Mac implementation: `TabModel.navigate(to: parent, options: .init(selecting: [current item ID]))`.
- Notes: Windows Alt+↑. The research proposals are superseded by the catalog: ⌃⌘↑ opens a new tab, not a new window, and the ⌥↑ alias is dropped.

**NAV-073 · Refresh** — `P0` · `full` · owner: ExplorerCommands(ViewCommands)
- Behaviour: `view.refresh` ("Refresh" / „Aktualisieren“, symbol `arrow.clockwise`) re-enumerates the current location. It sits next to Up and is also in the View menu and the folder background context menu.
  - It keeps the selection (by item identity) and the scroll position, and adds no history entry.
  - It clears cached resource values, re-checks the access class (NAV-G023) and regenerates thumbnails lazily. For search results it re-runs the query.
  - Bindings: ⌘R and F5[H]. The Finder preset uses ⌥⌘R, because there ⌘R is Open File Location / Show Original.
  - While loading, the button is Stop (NAV-022).
- Mac implementation: `URL.removeAllCachedResourceValues()` on the cached URLs, then a new enumeration. Live updates normally arrive through FSEvents (`kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot`), so Refresh matters mostly for SMB (no remote change events), File Provider edge cases and stale metadata.
- Notes: Windows F5 and Ctrl+R.

**NAV-074 · Recent locations list (history menu)** — `P1` · `full` · owner: ExplorerChromeUI(NavigationButtons)
- Behaviour: The tab's history can be shown in three ways:
  - Press-and-hold (0.5 s) or a secondary click on Back shows the back entries, most recent first.
  - The same gestures on Forward show the forward entries.
  - Go ▸ History (`go.history`, "History" / „Verlauf“) shows the whole list: forward entries above, the current entry with a check mark, back entries below.
  
  Button menus and the Go ▸ History list show at most 15 entries per direction. Each item shows the icon and display name, and its tooltip is the POSIX path (for searches: the query and scope). Choosing an entry jumps to it directly (`jump(to:)`) and moves the cursor without truncating either stack. ⌘-choosing opens the entry in a new tab.
- Mac implementation: each button has an attached `menu` and a 0.5 s press timer. The current entry uses `NSMenuItem.state = .on`.
- Notes: Windows 7–10 had a "Recent locations" ▾ next to Forward; Windows 11 removed it. MacExplorer adds no separate ▾ control, because `go.history` is a dynamic list, which the command bar customization does not accept (Appendix A §6.4).

**NAV-075 · Button states and tooltips** — `P1` · `full` · owner: ExplorerChromeUI(NavigationButtons)
- Behaviour: Back, Forward, Up and Refresh are disabled whenever their action is impossible. Their tooltips name the destination and the effective shortcut and update on every navigation:
  - "Back to “%@” (⌘[)" / „Zurück zu „%@“ (⌘Ö)“ (German layout)
  - "Forward to “%@” (⌘])" / „Vorwärts zu „%@“ (⌘Ä)“
  - "Up to “%@” (⌘↑)" / „Nach oben zu „%@“ (⌘↑)“
  - "Refresh “%@” (⌘R)" / „„%@“ aktualisieren (⌘R)“
  
  Without a destination the tooltip is just the title and shortcut ("Back (⌘[)"). Each button's `accessibilityLabel` is its title, and its `accessibilityHelp` is the destination.
- Mac implementation: chords come from `EffectiveShortcutResolver` (Appendix A §1.6). F-keys show as "fn F5" while `com.apple.keyboard.fnState` is false.
- Notes: the navigation bar is not customizable; only the command bar is (D-17). The research's "Customize Toolbar…" does not apply.

**NAV-076 · Go menu** — `P0` · `full` · owner: ExplorerCommands(GoCommands)
- Behaviour: The Go menu ("Gehe zu") uses the layout of Appendix A §4. Every destination navigates the active tab with a push. A destination that does not exist is disabled (for example iCloud Drive when it is not set up, or a deleted standard folder).

  | Command | Destination | Windows preset key |
  |---|---|---|
  | `go.back`, `go.forward`, `go.up`, `go.enclosingInNewTab` | NAV-070–NAV-072 | ⌘[, ⌘], ⌘↑[L], ⌃⌘↑ |
  | `go.home` | Home page | ⌥⇧⌘H |
  | `go.gallery` | Gallery | — |
  | `go.thisMac` | This Mac | — (Finder preset ⇧⌘C) |
  | `go.network` | Network | ⇧⌘K |
  | `go.libraries` | Libraries | — |
  | `go.tags` ▸ | tag views | — |
  | `go.trash` | Trash | ⇧⌘B |
  | `go.homeFolder` | `~` ("Home Folder" / „Benutzerordner“) | ⇧⌘H |
  | `go.desktop`, `go.documents`, `go.downloads` | `~/Desktop`, `~/Documents`, `~/Downloads` | ⇧⌘D, ⇧⌘O, ⌥⌘L |
  | `go.pictures`, `go.music`, `go.movies` | `~/Pictures`, `~/Music`, `~/Movies` | — |
  | `go.applications`, `go.utilities`, `go.library` | `/Applications`, `/Applications/Utilities`, `~/Library` | ⇧⌘A, ⇧⌘U, ⇧⌘L |
  | `go.iCloudDrive`, `go.cloudStorage` ▸ | iCloud Drive root, File Provider roots | ⇧⌘I, — |
  | `go.recents` | Home with the Recent section focused (PANE-046) | ⇧⌘F |
  | `go.airDrop` | AirDrop (DEV-139) | ⇧⌘R |
  | `go.pinnedFolders` ▸, `go.frequentFolders` ▸, `go.recentFolders` ▸, `go.history` ▸ | Quick access pins, NAV-142, NAV-141, NAV-074 | — |
  | `go.goToFolder`, `address.edit`, `address.showHistory`, `address.menu` ▸ | NAV-030, NAV-063, NAV-018, NAV-035, NAV-064 | ⇧⌘G, ⌘L, F4 |
  | `network.connectToServer` | Connect to Server (DEV-044) | ⌘K |
- Mac implementation: `MainMenuBuilder` builds the menu from `MenuLayout`. The command registry sends each action to the key window's active tab.
- Notes: Windows has no menu bar; the Finder-compatible keys come from CMD-378.

- **NAV-077 · Open in Terminal for the current folder** → specified in Drives, devices, network, cloud and integrations: DEV-128 (command `tools.openInTerminal`, no default shortcut, terminal app `integrations.terminalApp`; address-bar aliases are NAV-047).

#### 6.1.8 Navigation history

**NAV-080 · Per-tab navigation history semantics** — `P0` · `full` · owner: ExplorerCore(NavigationHistory)
- Behaviour: Each tab has its own history with a back stack, a current entry and a forward stack.
  - Push: any navigation (segment click, double-click, typed path, Up, navigation pane, Home tile, Go menu) moves `current` onto `back` and clears `forward`.
  - Back, Forward and jumps move the cursor without clearing anything.
  - No entry is added by Refresh, by re-clicking the current segment or by navigating to the location already shown (same identity, NAV-001); these refresh instead.
  - A new tab starts with an empty history, except after Duplicate Tab (NAV-083).
  - Each direction is capped at 100 entries; the oldest drop out.
  - `replaceCurrent` updates the current entry in place. It is used when the current folder is renamed or moved (NAV-152), when a search is refined (NAV-082) and for the deleted-folder fallback.
  - The provisional primitives for spring-loading are NAV-G011.
- Mac implementation: `struct NavigationHistory: Sendable, Codable` with `push`, `goBack(n)`, `goForward(n)`, `jump(to:)`, `replaceCurrent`, `beginProvisional`, `provisionalNavigate(to:)`, `commitProvisional` and `rollbackProvisional`. `HistoryEntry` holds the location, the view state (NAV-081), the column filters and the search spec. The type is pure value logic and fully unit-tested.
- Notes: whether Windows adds an entry when navigating to the location already shown is unverified; the rule above is a decision.

**NAV-081 · View-state restoration on Back/Forward/Up** — `P0` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Leaving a location stores its selection, focused item, scroll anchor, expanded folders (Details view with disclosure triangles) and column filters in its history entry.
  - Back and Forward restore all of this once the first enumeration batch that contains the anchor has loaded.
  - If a selected item has vanished, its nearest neighbour in sort order is selected. The scroll position is restored relative to the first visible item's identity.
  - After Up, the child the user came from is selected, focused and centred.
  - Layout, sort and grouping come from the per-folder view settings (Appendix B B.4), never from history.
  - Column filters belong to the history entry, so Back and Forward restore them (Appendix B B.3.3).
- Mac implementation: `TabModel` passes the stored state to `BrowserViewController`, which applies it with `ItemID` selection, `scrollRowToVisible` or `scrollToItems(at:scrollPosition: .centeredVertically)`.
- Notes: this is what makes keyboard browsing with ⌘↓, ⌘[ and ⌘↑ feel as fluid as on Windows.

**NAV-082 · History entries for search results and virtual locations** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Virtual locations (Home, Gallery, This Mac, Network, Trash, Libraries, tag views) are normal history entries.
  - The first search from a folder pushes a `Location.search` entry. Refining it (typing more characters, changing options) replaces that entry instead of pushing one per keystroke.
  - Back returns to the scope folder with its view state, and Forward re-runs the search. Returning to a search entry re-runs the query; the Search area may show cached results first.
  - Leaving a search with ⎋ (SRCH-004) behaves like Back to the scope folder, not like a push.
- Mac implementation: `replaceCurrent` for refinements. The entry stores the `SearchRequest`.
- Notes: SRCH-007 owns the search behaviour; this entry defines only the history primitive.

**NAV-083 · History on duplicate tab, move tab and restart** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour:
  - Duplicate Tab (`tab.duplicate`) copies the full history, the cursor and the view states.
  - Moving a tab to another window (by dragging or with `tab.moveToNewWindow`) keeps its history, because it is the same tab object.
  - Session restore restores each tab's history while `general.restoreTabHistory` is on (default; "Restore the Back and Forward history of tabs" / „Verlauf „Zurück“ und „Vorwärts“ der Tabs wiederherstellen“), with at most 20 entries per direction. With the setting off, only the current entry is restored.
  - A folder opened in a new tab (⌘-click, middle-click) starts a fresh history.
- Mac implementation: `TabState.history` in `session.json` (Appendix B B.3.3), written through `SessionStore`, with bookmarks for file-system entries.
- Notes: this follows Safari; the Windows behaviour is unverified.

**NAV-084 · History entries whose location has disappeared** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: On Back, Forward or a jump, the target entry is resolved first.
  - Moved or renamed: MacExplorer navigates to the new path and updates the entry.
  - Gone: a non-blocking banner appears under the address bar for 5 s: "“%@” no longer exists." / „„%@“ ist nicht mehr vorhanden.“ The entry is removed, and the cursor moves on in the same direction past every consecutive missing entry. If no entry remains in that direction, the tab stays where it is.
  - On an unmounted volume: the entry is kept, and the NAV-150 flow with Reconnect runs instead.
- Mac implementation: `URL(resolvingBookmarkData:options: [.withoutUI, .withoutMounting], bookmarkDataIsStale:)`; a stale bookmark is refreshed.
- Notes: a banner instead of a modal alert, so rapid Back presses are not blocked. Windows shows an error (unverified).

#### 6.1.9 Spring-loaded navigation

**NAV-G010 · Spring session: revert on cancel, stay on drop** — `P0` · `full` · owner: ExplorerModel(SpringSessionCoordinator)
- Behaviour: A spring session starts with the first spring activation in a window and ends with the drag.
  - Stay on drop. When any destination in the window accepts the drop (`performDragOperation` returns true), the tab that received it keeps its sprung location, which is then committed (NAV-G011). A drop that was accepted still counts as a drop when the file operation later fails or is cancelled in the conflict dialog; the error is shown in the sprung location.
  - Revert in every other case:
    - ⎋
    - release over a target that refused the drop (`[]` from validation, the dragged item itself, a read-only or no-access folder)
    - release outside the window or in another app
    - the drag ends while the pointer is outside the window
    - the window closes during the drag
  - What revert restores: each touched tab's location and its NAV-081 view state (selection including the dragged items, focus, scroll position), the originally selected tab, and the auto-expanded navigation pane nodes. It happens without animation, or with a 150 ms cross-fade unless Reduce Motion is on.
- Mac implementation: one `@MainActor SpringSessionCoordinator` per window, which detects the end of the drag in three ways:
  1. For drags MacExplorer started: `NSDraggingSource.draggingSession(_:endedAt:operation:)`, where `operation == []` means no drop.
  2. For any drag: `performDragOperation`, `draggingExited`, `concludeDragOperation` and `draggingEnded` of every destination in the window. `NSSpringLoadingDestination.draggingEnded` is documented as "Un-spring if needed".
  3. For drags from other apps that end outside the window: a safety `Timer` in the `.common` run-loop modes checks `NSEvent.pressedMouseButtons == 0` every 100 ms.
  
  The tab's view controller is the `NSDraggingSource`, not the list view, which is swapped out when the folder changes.
- Notes: ⎋ works only for drags MacExplorer started, because keys go to the source app. This follows Finder; Windows has nothing to revert.

**NAV-G011 · History for spring navigation (one entry or none)** — `P0` · `full` · owner: ExplorerCore(NavigationHistory)
- Behaviour: Spring hops are provisional.
  - Reverted: no entry is added, and both stacks stay untouched.
  - Committed: exactly one entry is added. The origin, with its view state, goes onto the back stack, the forward stack is cleared, and the final location becomes current. Intermediate hops are dropped. Example: after A → B → B/C and a drop in B/C, Back goes to A and Up goes to B.
  - Committed with the final location equal to the origin: no entry.
  - A chain made only of spring-loaded Back or Forward hops (NAV-G013) commits as the equivalent `goBack(n)` or `goForward(n)` and keeps the forward stack. Any other hop in the chain makes the commit a single push.
  - Recent Folders (NAV-141), frequent folders (NAV-142) and the Dock recents record only the committed final location, once.
  - Provisional hops never play the navigation sound (NAV-G030).
- Mac implementation: `beginProvisional()`, `provisionalNavigate(to:)`, `commitProvisional()` and `rollbackProvisional()` on `NavigationHistory` (pure). `TabModel.navigate` with `mode: .provisional` uses them.
- Notes: after a spring-and-drop, Back returns to where the drag began.

**NAV-G012 · Leaving the window, other tabs, other windows, navigation pane expansion** — `P1` · `full` · owner: ExplorerModel(SpringSessionCoordinator)
- Behaviour:
  - Leaving the window starts a grace timer equal to the system spring-loading delay (`com.apple.springing.delay`, fallback 0.5 s). If the drag re-enters before it fires, the session continues with the same origin; otherwise the window reverts. A drag that ends outside the window reverts immediately.
  - Another MacExplorer window runs its own session. The first window reverts when its grace timer fires.
  - Tabs: hovering a tab (TAB-029) selects it provisionally. Only the tab that receives the drop commits; every other touched tab reverts, and the drop tab stays selected. A full revert selects the original tab again.
  - Navigation pane: nodes that expanded on hover during the drag are collapsed again after the drag ends, with or without a drop. This is the fixed behaviour of Appendix B B.6 (PANE-027); see Open issues.
  - Spring-loading never opens new tabs or windows.
- Mac implementation: `SpringSessionCoordinator` keeps the set of touched tabs with their origins. The navigation pane keeps AppKit's default `shouldCollapseAutoExpandedItems(forDeposited:)` behaviour (collapse).
- Notes: brushing past the window edge does not undo the user's hops.

**NAV-G013 · Spring-loaded Back, Forward and Up buttons** — `P2` · `full` · owner: ExplorerChromeUI(NavigationButtons)
- Behaviour: During a drag, hovering Back, Forward or Up for the spring delay (or a Force Click) performs a provisional hop (NAV-G011). A button does not spring while it is disabled or while its target is not a valid spring target (NAV-G014), for example a Back entry that is the Trash or a search. Hovering the buttons navigates like hovering folders, so it requires `files.drag.springLoadedFolders` and follows the trigger set in `accessibility.springLoading`.
- Mac implementation: `NSButton.isSpringLoaded = true`, which "sends action on deep-press or extended hover while dragging" (macOS 10.10.3 and later).
- Notes: a Mac extension; it lets users back out of a wrong hop without cancelling the drag.

**NAV-G014 · Spring targets, triggers and defaults (reconciliation)** — `P1` · `full` · owner: ExplorerModel(SpringSessionCoordinator)
- Behaviour: This entry reconciles NAV-019, OPS-026, OPS-027, VIEW-145, TAB-029, PANE-027 and CMD-406.
  - Global gate:
    - the system spring-loading setting `com.apple.springing.enabled` (System Settings ▸ Accessibility ▸ Pointer Control) and its delay `com.apple.springing.delay`
    - the app trigger `accessibility.springLoading`: followSystem (default), off or spaceBarOnly
    - With followSystem and the system setting off, nothing springs on hover, but a Force Click still springs wherever a destination reports `.enabled`.
  - Always on (Windows parity): hover-to-switch tabs (TAB-029) and hover-to-expand navigation pane nodes (PANE-027).
  - `files.drag.springLoadedFolders` ("Open folders while dragging over them" / „Ordner beim Ziehen darüber öffnen“, default off). When on, hovering folder items, breadcrumb segments, navigation pane items (navigate, not only expand) and the Back, Forward and Up buttons navigates the tab.
  - Space during a drag that MacExplorer started springs the target under the pointer at once (Appendix A §3.3, scope DR). This cannot work for drags from other apps, because keys go to the source app.
  - Valid spring targets: file-system folders and volumes, aliases and symlinks that point to folders, This Mac, Quick access pins, and network shares that are already mounted.
  - Not spring targets:
    - the Trash (it accepts drops only)
    - Home, Gallery and search results
    - packages (they accept drops but never spring)
    - unmounted network items (nothing is mounted during a drag)
    - write-only and no-access folders; a drop onto a write-only folder is still allowed, with the NAV-G022 warning
  - Rows and items: inside `NSTableView` and `NSCollectionView` the view itself is the destination and calls `draggingInfo.resetSpringLoading()` whenever the hovered row or item changes, so every folder gets its own full delay.
- Mac implementation: `SpringSessionCoordinator` asks every destination for its spring target, and destinations report `springLoadingBehavior` from these rules.
- Notes: one setting replaces four contradictory research defaults.

#### 6.1.10 Keyboard, focus and type-ahead

**NAV-090 · Keyboard shortcut map (navigation)** — `P0` · `full` · owner: ExplorerCore(CommandCatalog)
- Behaviour: Navigation bindings of the Windows preset. Appendix A is authoritative and this table only summarises it:

  | Action | Windows | MacExplorer (Windows preset) | Command ID |
  |---|---|---|---|
  | Edit address | Ctrl+L, Alt+D | ⌘L | `address.edit` |
  | Go to Folder sheet | Win+R | ⇧⌘G | `go.goToFolder` |
  | Address history | F4 | F4, ⌥↓[A] | `address.showHistory` |
  | Back | Alt+←, Backspace, XButton1 | ⌘[, ⌘←[L], ⌫[L], mouse button 4, swipe | `go.back` |
  | Forward | Alt+→, XButton2 | ⌘], ⌘→[L], mouse button 5, swipe | `go.forward` |
  | Up | Alt+↑ | ⌘↑[L] | `go.up` |
  | Enclosing folder in new tab | — | ⌃⌘↑ | `go.enclosingInNewTab` |
  | Refresh | F5, Ctrl+R | ⌘R, F5[H] | `view.refresh` |
  | Stop loading | Esc | ⌘.[L], ⎋[L] | `view.stop` |
  | Focus cycle | F6 / Shift+F6, Tab | F6 / ⇧F6, ⇥ / ⇧⇥ | `window.focusNextArea` / `window.focusPreviousArea` |
  | New window / new tab / close tab | Ctrl+N / Ctrl+T / Ctrl+W | ⌘N / ⌘T / ⌘W | `file.newWindow` / `tab.new` / `tab.close` |
  | Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab | ⌃⇥ / ⌃⇧⇥, ⇧⌘] / ⇧⌘[ [H] | `tab.next` / `tab.previous` |
  | Expand navigation pane to current folder | Ctrl+Shift+E | ⇧⌘E | `nav.expandToCurrentFolder` |
  | Copy as path | Ctrl+Shift+C | ⇧⌘C, ⌥⌘C[H] | `edit.copyAsPath` |
  | Open file location / show original | — | ⌥⌘R | `file.openFileLocation` |
  | Search | Ctrl+E, Ctrl+F, F3 | ⌘F, F3[H] | `search.find` |
  | Context menu | Shift+F10, Menu key | ⇧⌘M, ⇧F10[H], Menu key | `window.showContextMenu` |
  | Full screen | F11 | ⌃⌘F | `window.fullScreen` |
  | Open File Explorer from anywhere | Win+E | ⌥⌘E [G] | `app.globalNewWindow` |

  Finder-preset differences: ⌫ does nothing; ⌘R is Open File Location and Refresh moves to ⌥⌘R; ⇧⌘C is Go ▸ This Mac and Copy as Path moves to ⌥⌘C. Help ▸ Keyboard Shortcuts (`help.keyboardShortcuts`) lists every binding next to its Windows equivalent.
- Mac implementation: `CommandCatalog` and the key-binding presets in ExplorerCore. Responder-level ([L]) keys never fire while a text field is first responder (Appendix A §1.3 rule 9). Menus, tooltips and help show the effective chord for the current keyboard layout.
- Notes: the research's separate "Windows keyboard compatibility" switch is not adopted; presets and per-command overrides cover it (Appendix B B.6). The ⌥-arrow aliases are dropped (Appendix A conflict #11).

**NAV-091 · Backspace = Back** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: ⌫, the Mac key labelled "delete" that corresponds to Windows Backspace, goes back when pressed without modifiers in the item list or the navigation tree. This applies while `keyboard.deleteKeyAction` = goBack, the Windows-preset default; the Finder-preset default is nothing.
  - In text fields (rename, address, search) ⌫ always deletes text.
  - ⌫ never deletes items. *Move to Trash* is deliberately not offered for plain ⌫ (D-07). Items go to the Trash with ⌦ (fn-⌫) and, outside the Trash, with ⌘⌫ (OPS-075).
- Mac implementation: `keyDown` with `keyCode == kVK_Delete` (51) and no modifiers performs `go.back`. It is registered as the responder binding `⌫[L]` of `go.back`, so it shows in Settings ▸ Keyboard.
- Notes: Windows has done this since Vista.

**NAV-092 · F6 / Tab focus cycling** — `P1` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: F6 (`window.focusNextArea`, "Move Focus to Next Pane" / „Fokus in nächsten Bereich bewegen“) and ⇧F6 (`window.focusPreviousArea`) cycle through the window areas in this order and wrap around, skipping hidden areas:
  1. tab strip
  2. address bar
  3. search field
  4. command bar
  5. navigation pane
  6. content
  7. details or preview pane
  8. status bar
  
  The focused area shows a focus ring. ⇥ and ⇧⇥ follow the key-view loop between controls: with macOS Keyboard navigation on they reach every control; with it off they reach only text fields and lists, the macOS default. There is no ⌥⌘⇥ alternative (D-20), and ⌃F6 is left to the system.
- Mac implementation: each step calls `window.makeFirstResponder(area.preferredFirstResponder)`. The `nextKeyView` chain is set explicitly with `autorecalculatesKeyViewLoop = false`, rings use `focusRingType = .exterior`, and `NSApp.isFullKeyboardAccessEnabled` tells whether all controls are reachable.
- Notes: the Windows 11 order is Tabs → Navigation pane → Content → Details → Status bar. The Mac order adds the navigation and command bars (§5.6).

**NAV-093 · Type-ahead find in the item list** — `P0` · `full` · owner: ExplorerBrowserUI(TypeSelectController)
- Behaviour: Type-ahead works while the item list (any layout), the navigation tree or the tab strip has focus. This entry is the only full specification of type-ahead; VIEW-187 and CMD-363 point here.
  - Matching: typing printable characters selects and focuses the first item, in display order, whose displayed name starts with the typed text. The comparison ignores case and diacritics and uses the name as displayed (without a hidden extension, localised names). A typed `:` is treated as `/` (NAV-G006).
  - Start: a new or extended prefix is always searched from the first item in display order, never from the focused item (Appendix A §3.1). Repeating one character is the only exception (below).
  - Candidates: the visible items in display order. Items inside collapsed groups are skipped. In Details with expanded folders (disclosure triangles), every visible row at every level counts.
  - Timing: characters typed within `accessibility.typeAheadDelay` (default 1.0 s, range 0.5–5.0) extend the prefix; after a pause a new search starts.
  - Repeating one character cycles through the items that start with it, beginning after the focused item and wrapping around.
  - The match is scrolled into view. If nothing matches, the selection stays unchanged; the no-match feedback is A11Y-G025.
  - Space is added to the prefix only while one is being typed; otherwise Space opens Quick Look (Appendix A §3.1).
  - With `view.typingInList` = typeIntoSearchBox (VIEW-121, SRCH-006), the keystroke goes to the search field instead, which becomes first responder with the typed character.
  - Dead keys and Option characters compose (German ⌥L = `@`). Type-ahead is inactive while marked text exists.
- Mac implementation: one `TypeSelectController` serves `NSTableView`, `NSOutlineView` and `NSCollectionView`, so every layout, the navigation tree and the tab strip follow the same rules. Matching is done by `TypeSelectMatcher` (ExplorerCore) with `range(of:options: [.anchored, .caseInsensitive, .diacriticInsensitive])`. The text comes from `event.characters`, not `charactersIgnoringModifiers` (Appendix A conflict #63). `NSTableView.allowsTypeSelect = false` switches AppKit's built-in type select off, so it cannot handle keys twice. The type-select delegate methods (`tableView(_:typeSelectStringFor:row:)`, `tableView(_:nextTypeSelectMatchFromRow:toRow:for:)`) are therefore not used. Settings: `view.typingInList` (default selectTypedItem) and `accessibility.typeAheadDelay`.
- Notes: the Windows default is "Select the typed item in the view". No echo of the typed prefix is shown. VIEW-187's rule "search from the focused item downwards" and its `NSOutlineView` type-select implementation are superseded by this entry.

- **NAV-094 · Keyboard navigation inside the item list** → specified in Views, layouts, columns, sorting and grouping: VIEW-184 (arrows, Home/End and PgUp/PgDn move the selection; ↩, ⌘↓ and F2 are bound in Appendix A §3.1; Back and Up keys are NAV-070, NAV-072 and NAV-091).

**NAV-095 · Keyboard access to the breadcrumb bar** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: With Full Keyboard Access (macOS Keyboard navigation) on, F6 and ⇥ reach the breadcrumb.
  - ← and → move between segments.
  - Space or ↩ navigates to the focused segment, and ↓ opens its subfolder menu.
  - ↩ on the empty area (the last stop) enters edit mode.
  
  Without Full Keyboard Access, F6 into the address bar enters edit mode directly. ⌘L works in every case.
- Mac implementation: segment views accept first responder only while `NSApp.isFullKeyboardAccessEnabled` is true. Accessibility roles are given in NAV-160.
- Notes: this goes beyond Windows, whose breadcrumb cannot be traversed segment by segment.

#### 6.1.11 Mouse and trackpad

**NAV-100 · Mouse Back/Forward buttons** — `P0` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: Mouse button 4 goes back and button 5 goes forward anywhere over a browser window, acting on the active tab. The buttons are ignored over sheets and dialogs. Mouse utilities that send ⌘[ and ⌘] instead are covered by NAV-090.
- Mac implementation: `otherMouseUp(with:)` in the window's content view, or a local monitor (`NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp)`) limited to browser windows. AppKit numbers the buttons from 0, so `buttonNumber == 3` performs `go.back` and `buttonNumber == 4` performs `go.forward`.
- Notes: Windows XButton1 and XButton2.

**NAV-101 · Trackpad and Magic Mouse swipe navigation** — `P1` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour: With the system setting "Swipe between pages" on, a horizontal two-finger swipe on the trackpad or one-finger swipe on a Magic Mouse in the content area navigates: swiping right goes back, swiping left goes forward.
  - A Safari-like snapshot slides with the finger. The gesture can be cancelled halfway, and the slide is clamped when that stack is empty.
  - The swipe is ignored where the content scrolls horizontally and has not reached the edge in that direction.
  - With Reduce Motion (system, or `accessibility.reduceMotion` = always) the location changes without the slide.
  - Three-finger swipes that the user has configured for page navigation arrive as `swipe(with:)` and navigate directly.
- Mac implementation: in `scrollWheel(with:)`, when `NSEvent.isSwipeTrackingFromScrollEventsEnabled` is true, `phase == .began` and |deltaX| > |deltaY|, call `trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: canGoForward ? -1 : 0, max: canGoBack ? 1 : 0)`.
- Notes: Mac-specific; on Windows, touchpad swipes are system gestures.

**NAV-102 · Opening folders: same window, new tab, new window** — `P1` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: Opening a folder with a double-click, ↩, ⌘↓ or `file.open` follows `general.browseFolders`: sameWindow (default) navigates the current tab, newWindow opens each folder in its own window, and newTab in its own tab.
  - Modifiers: ⌘-double-click, ⌘↩ and middle-click open a new tab (`file.openInNewTab`). ⌥⌘-double-click and ⌥⌘↩ open a new window (`file.openInNewWindow`). While `general.browseFolders` = newWindow, ⌥⌘-double-click opens in the same tab instead (TAB-032).
  - Clicking follows `general.clickItems`: double-click (default), or single-click with the underline style of `general.singleClickUnderline` (VIEW-092).
  - The context menu offers "Open in New Tab" and "Open in New Window" (block [OPEN-FOLDER]).
  - Opening more than `files.confirmOpeningMoreThan` items (default 15) asks first (CMD-196).
- Mac implementation: `NSTableView.doubleAction` and the collection view's double-click read `NSApp.currentEvent?.modifierFlags` and produce one `OpenIntent`.
- Notes: tab placement and activation follow TAB-003, TAB-027, TAB-028, TAB-032 and TAB-033. The research proposal ⌃⌘↓ for a new window is not in the catalog and is dropped.

#### 6.1.12 Window and tab titles

**NAV-110 · Window and tab title; full path in the title bar** — `P1` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: A tab's label and the window title show the display name of the active location: "Downloads", "Macintosh HD", "This Mac" / „Dieser Mac“, and for searches the title defined in SRCH-007. The window title (`NSWindow.title`) is not drawn (§5.2); Mission Control, the Window menu, the Dock window list and VoiceOver use it.
  - `view.fullPathInTitle` ("Display the full path in the title bar and tabs" / „Vollständigen Pfad in der Titelleiste und in Tabs anzeigen“, default off) makes file-system locations show their POSIX path in colon form (NAV-G003). `~` is used only with `navigation.abbreviateHome`.
  - In full-path mode tab labels are truncated at the head, so the folder name stays visible.
  - Virtual locations show their name in both modes.
  - Window titles are disambiguated across windows (TABS-G18), and tab labels with the same name get a parent-folder suffix (TABS-G17, `general.tabs.showParentFolderForSameNames`).
- Mac implementation: the title is built with `FileNameCodec` (never `setTitleWithRepresentedFilename`, NAV-G002) and updated on navigation, on renames (NAV-152) and on locale changes.
- Notes: the research variant "folder name with the path as subtitle" is not adopted, because the window title is hidden (Appendix B B.6). TAB-019, TAB-049 and VIEW-105 use this entry's rules.

- **NAV-111 · Tab tooltip with full path** → specified in Tabs, windows and session: TAB-021 (the tooltip shows the display name plus the POSIX path in colon form, NAV-G003, and never appears during drags).

**NAV-112 · Window title with tab count** — `P2` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The window title is always the active tab's title (NAV-110) and never includes a tab count; "Downloads and 2 more tabs" does not appear anywhere. The tabs of a window are listed in its tab strip and in Window ▸ Go to Tab (`tab.selectMenu`).
- Mac implementation: `NSWindow.title` is set only from NAV-110.
- Notes: deviation. The Windows taskbar and Alt+Tab show "<Folder> and N more tabs - File Explorer" (unverified wording), but macOS has no taskbar label, and a count would clutter the Window menu.

**NAV-113 · Title-bar proxy icon and path menu** — `P1` · `partial` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The window title is not drawn, because the tab strip occupies the title-bar row (§5.2). The system proxy icon and its ⌘-click path menu are therefore not visible. The address bar's location icon provides both functions (NAV-011):
  - dragging it works like dragging the proxy icon (copy or alias only)
  - ⌘-clicking it opens the path menu: the current folder and each ancestor up to the root, with icons; choosing an entry navigates the tab
  
  `NSWindow.representedURL` is still set to the current folder (nil for virtual locations), so the system features that read it keep working: the accessibility document attribute and the Window menu.
- Mac implementation: `representedURL`, plus `window(_:shouldDragDocumentWith:from:with:)`, which limits a system proxy drag to copy or link should the system ever show the icon.
- Notes: partial, because the native title-bar affordance is replaced by the location icon (see Open issues). This is a Mac-specific feature; Windows has no proxy icon.

#### 6.1.13 Start location and opening windows

**NAV-120 · "Open MacExplorer to" start location** — `P0` · `full` · owner: ExplorerModel(AppModel)
- Behaviour: `general.startLocation` ("Open MacExplorer to:" / „MacExplorer öffnen für:“) has these values:
  - home (default, the Home page)
  - thisMac
  - homeFolder (shown with the user name)
  - desktop, documents or downloads
  - iCloudDrive
  - custom ("Other…" / „Andere …“): a folder chooser, stored in `general.startLocationFolder` as a bookmark
  
  A missing custom or standard folder, or iCloud Drive that is not set up, falls back to Home, and the fallback is logged. The start location is used by:
  - new tabs (`general.newTabOpens` = startLocation)
  - new windows (`general.newWindowOpens` = startLocation, or when no current folder exists)
  - the global shortcut
  - the Dock menu
  - `applicationShouldHandleReopen`
- Mac implementation: `StartLocationResolver` in `AppModel`. "Other…" uses an `NSOpenPanel` with `canChooseDirectories = true`.
- Notes: the Windows 11 default is Home; Windows' OneDrive option maps to iCloud Drive, and the mobile-device option is not applicable (NAV-171).

**NAV-121 · New window / new tab start locations** — `P0` · `full` · owner: ExplorerCommands(TabCommands)
- Behaviour:
  - ⌘N (`file.newWindow`) opens a new window at the current folder of the key window, because `general.newWindowOpens` = currentFolder by default (the Windows 10 behaviour). The alternative value is the start location. With no browser window open, the new window always opens at the start location.
  - ⌘T, the `+` button and a middle-click on empty tab-strip space (`tab.new`) open a new tab at the start location, because `general.newTabOpens` = startLocation by default. The alternative value is the current folder.
  - A click on the Dock icon with no visible window opens a new window at the start location (TAB-059).
  - New windows and tabs start with an empty history.
- Mac implementation: `applicationShouldHandleReopen(_:hasVisibleWindows:)` handles the Dock click, and `StartLocationResolver` resolves the location (NAV-120).
- Notes: Finder opens the start location for ⌘N; MacExplorer chooses Windows parity. See also TAB-002, TAB-030 and TAB-035.

- **NAV-122 · Global hotkey (Win+E)** → specified in Tabs, windows and session: TAB-031 (`app.globalNewWindow`, default ⌥⌘E per D-05, `general.globalShortcut.openWindow` / `.opens`; opens the NAV-120 start location; DEV-197 is the same feature).

- **NAV-123 · External open requests, default folder handler, CLI** → specified in Drives, devices, network, cloud and integrations: DEV-191 (with DEV-192 and DEV-129; `general.openExternalFoldersInNewTab`, `advanced.defaultFileManager`; requests enter through `TabModel.navigate` with `origin: .programmatic`).

- **NAV-124 · Restore previous folder windows at logon** → specified in Tabs, windows and session: TAB-070 (`general.reopenWindows`, default always; the history part is NAV-083).

**NAV-125 · Open file location / reveal and select** — `P0` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: `file.openFileLocation` (⌥⌘R; ⌘R in the Finder preset) navigates the current tab with a push to the item's parent folder, then selects the item and scrolls to it. Back returns to where the command was used, for example the search results. This entry is the only full specification of the command; SRCH-026 (search results), PANE-155 (aliases; it keeps only the remount of the target's server) and CMD-206 point here. Its title depends on the item:
  - "Open File Location" / „Dateipfad öffnen“ for files in search results, Home Recent and Favorites
  - "Open Folder Location" / „Ordnerpfad öffnen“ for folders and breadcrumb segments
  - "Show Original" / „Original zeigen“ for aliases and symlinks; it opens the target's folder with the target selected. A target on a server volume that is not mounted is mounted first (PANE-155); a broken target leads to NAV-155.
  - "Show Disk Image" / „Image zeigen“ for mounted disk images
  
  Rules:
  - The command is enabled for exactly one item: the clicked item, or a selection of one. With no item or several selected items it is disabled, and the multiple-items menu (Appendix A §5.4) does not contain it. This is the Windows rule, where "Open file location" is enabled only when one result is selected.
  - In a result's context menu it is the first item after the Open group (Appendix A §5.24).
  - ⌘-choosing or middle-clicking the menu item opens the folder in a new tab instead of the current one (placement per TAB-003).
  - The same select-and-scroll routine serves ⌥↩ in the address field (NAV-032) and reveal requests from other apps (DEV-193). Only reveal requests can carry several items: items in one folder are selected together in one tab, and items in several folders open one tab per folder, each with its items selected; the tabs are placed by the DEV-191 rules.
- Mac implementation: `TabModel.navigate(to: .folder(parent), options: .init(selecting: itemIDs))`. `CommandState` disables the command unless the `CommandContext` has exactly one target. `NSWorkspace.activateFileViewerSelecting(_:)` is never called, because it hands the request to the system file viewer (Finder).
- Notes: the clone uses the Windows wording, not Finder's "Show in Enclosing Folder". The research's ⌘R is superseded by Appendix A conflict #8. P0 instead of the research's P1, because this entry now carries SRCH-026 (P0). The earlier rule that a user selection spanning several folders opens one tab per folder is dropped for the command; it remains only for reveal requests.

#### 6.1.14 Navigation pane synchronisation

- **NAV-130 · Expand navigation pane to current folder** → specified in Navigation pane, Home, Gallery, details and preview panes, status bar, Properties: PANE-021 (`nav.expandToCurrentFolder`, ⇧⌘E).
- **NAV-131 · Navigation pane selection sync** → specified in Navigation pane, Home, Gallery, details and preview panes, status bar, Properties: PANE-020 (`navigation.pane.expandToOpenFolder`, default off; the navigation pane observes `TabModel` location changes).

#### 6.1.15 Recent and frequent locations

- **NAV-140 · Jump list (Dock menu)** → specified in Tabs, windows and session: TAB-051 (Dock menu with Pinned Folders ▸ from `go.pinnedFolders`, Frequent Folders ▸ from `go.frequentFolders`, New Window, New Tab; its folder data comes from NAV-141 and NAV-142).

**NAV-141 · Recent folders** — `P1` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: Go ▸ Recent Folders (`go.recentFolders`, "Recent Folders" / „Benutzte Ordner“) lists the last 10 distinct file-system folders the user navigated to, most recent first. Each entry shows the icon and display name, with the POSIX path as tooltip. A separator and "Clear Menu" / „Einträge löschen“ (`go.clearRecentFolders`) follow.
  - Recorded: only navigations with `origin: .user`. Not recorded: restoration, external requests and spring hops (NAV-G011), virtual locations, search results and archive contents.
  - Folders that no longer exist are removed when the menu opens.
  - Recording is gated by `privacy.showFrequentFolders`, which Appendix B also uses as the switch for Go ▸ Recent Folders.
  - Every recorded folder is also passed to `NSDocumentController.shared.noteNewRecentDocumentURL(_:)`. That fills the system Recent list of the Dock menu, which works because `public.folder` is a declared document type (§7).
  - The typed-history dropdown shows the same folders in its "Recent Folders" section (NAV-063).
- Mac implementation: bookmarks in `RecentItemsStore` (JSON, injectable base directory).
- Notes: follows Finder. Windows feeds recent folders into Home and the jump list instead.

**NAV-142 · Frequent-folder tracking** — `P1` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: Every user-initiated navigation into a file-system folder records the folder's bookmark, visit count and last visit.
  - Ranking uses the frecency score visits × exp(−age / 14 days).
  - Excluded: the start location, volume roots, temporary directories (`NSTemporaryDirectory()`, `/private/var/folders`, `/private/tmp`), package contents, and folders the user removed from the list ("Remove from List", the ⌥ variant in Go ▸ Frequent Folders). Removals persist until Clear MacExplorer History.
  - Spring hops and programmatic navigations never count.
  - With `privacy.showFrequentFolders` off (default on), nothing is recorded and every consumer shows nothing.
  - Consumers: Home's Quick access frequent tiles (PANE-042, limit `navigation.home.frequentFolderLimit` = 10), Go ▸ Frequent Folders, the Dock menu's Frequent Folders list (TAB-051) and the AutoSuggest ranking (NAV-060).
- Mac implementation: `RecentItemsStore` with frecency scoring (§4.2). The score is computed on read with an injectable clock, so tests are deterministic.
- Notes: Windows tracks usage in AutomaticDestinations; its "Show frequently used folders" option is on by default.

#### 6.1.16 Errors and live location changes

**NAV-150 · "Location is not available"** — `P0` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Opening a location whose volume is missing shows a window-modal sheet. That covers a disconnected drive, a missing disc and an unreachable share, as well as the timeout of NAV-154 and a Quick access pin whose target no longer exists (PANE-006).
  - Title: "Location is not available" / „Speicherort nicht verfügbar“ (string key `location.unavailable.title`).
  - Text: string key `location.unavailable.message`; `%@` is the location's path as edit mode shows it (NAV-031).
  - Text (English): "“%@” is unavailable. If the location is on this Mac, make sure the device or drive is connected or the disc is inserted, and then try again. If the location is on a network, make sure you’re connected to the network or internet, and then try again. If the location still can’t be found, it might have been moved or deleted."
  - Text (German): „„%@“ ist nicht verfügbar. Wenn sich der Speicherort auf diesem Mac befindet, stelle sicher, dass das Gerät oder Laufwerk angeschlossen bzw. der Datenträger eingelegt ist, und versuche es dann erneut. Wenn sich der Speicherort in einem Netzwerk befindet, stelle sicher, dass du mit dem Netzwerk oder dem Internet verbunden bist, und versuche es dann erneut. Wenn der Speicherort immer noch nicht gefunden werden kann, wurde er möglicherweise verschoben oder gelöscht.“
  - Buttons: OK (default), Try Again / „Erneut versuchen“, and, for a known network volume, Reconnect / „Erneut verbinden“. Reconnect remounts the share from the `volumeURLForRemounting` stored with the bookmark and then navigates.
  - Afterwards, a new navigation (push) is rolled back: the tab stays at its previous location with its view state, and no entry is added. A Back or Forward target keeps its history entry, and the cursor does not move, so the entry can be tried again once the volume is back.
  - Empty state instead of the sheet: when the tab has no previous location to stay at (a new tab or window opened at the missing location), or when the current location on a network volume that is still mounted stops responding (Refresh fails), the tab stays there and the content area shows the VIEW-206 empty state. It uses the same two keys and the same buttons except OK. Restored tabs on volumes that are not mounted show the "Not connected" state of TAB-070 instead.
  - These two keys are the only wording for this state. PANE-006, VIEW-206 and their checks reference them; other texts such as "This location is not available." or „Der Speicherort ist nicht verfügbar“ are not used.
- Mac implementation: `TabModel.navigate` detects the case from `ENOENT` on a path whose volume is absent, from a bookmark resolution that fails because the volume is not found, or from a pin whose bookmark and stored path both no longer resolve (PANE-006). The sheet is shown through `DialogPresenting`, and Reconnect uses `NetworkMounter`. The keys live in the ExplorerModel table, because the sheet (ExplorerDialogsUI) and the empty state (ExplorerBrowserUI) both show them and never import each other; `TabModel` hands both the same localised text.
- Notes: the text follows the Windows dialog.

**NAV-151 · Access denied and privacy (TCC)** — `P0` · `partial` · owner: ExplorerModel(TabModel)
- Behaviour: two causes are kept apart.
  1. POSIX or ACL denial (`EACCES`). A denied target folder is handled by the access classes of NAV-G020 and the non-modal placeholders of NAV-G023, never by an alert. A typed path that is blocked by an ancestor without search permission shows a sheet naming that ancestor: "You don’t have permission to access “%@”." / „Du hast keine Berechtigung für den Zugriff auf „%@“.“, with [OK] (NAV-G024). Windows' "Continue to permanently get access" means changing permissions as administrator. That lives in Properties ▸ Security (PANE area) and is not offered from navigation.
  2. Privacy (TCC, `EPERM` "Operation not permitted"). It protects Desktop, Documents, Downloads, iCloud Drive, removable volumes, network volumes, other apps' data and other users' folders.
     - An explicit navigation lets the system show its consent prompt.
     - If access is denied, the content area shows a placeholder: "MacExplorer needs permission to show this folder." / „MacExplorer benötigt eine Berechtigung, um diesen Ordner anzuzeigen.“, with [Open Privacy Settings] / „Datenschutzeinstellungen öffnen“. The button opens the matching Privacy & Security pane, or Full Disk Access (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`).
     - Background work never touches TCC-protected paths and therefore never prompts: chevron menus, AutoSuggest, frequent-folder refresh and thumbnail prefetch.
- Mac implementation:
  - Localised usage descriptions in `InfoPlist.xcstrings`: `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription` and `NSNetworkVolumesUsageDescription`.
  - `PermissionsService` probes Full Disk Access by reading a protected path such as `~/Library/Safari/Bookmarks.plist`.
  - Onboarding is DEV-199.
- Notes: partial, because administrator elevation needs a helper and Full Disk Access needs a manual step by the user.

**NAV-152 · Current folder deleted, renamed or moved externally** — `P0` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: Every tab watches its current folder.
  - Renamed or moved within the volume: the tab follows it. The breadcrumb, title, tab label, edit text and current history entry update (`replaceCurrent`), and the selection and scroll position stay.
  - Deleted, revoked or moved into a Trash folder: the tab navigates to the nearest existing ancestor (`replaceCurrent`) and shows the banner "“%@” was deleted." / „„%@“ wurde gelöscht.“ The tab is never closed.
  - Items inside the folder update through the item-list watcher (Views area).
  - Folders that cannot be watched (NAV-G023) are polled instead.
- Mac implementation:
  - `open(path, O_EVTONLY)` plus `DispatchSource.makeFileSystemObjectSource(fileDescriptor:eventMask: [.rename, .delete, .revoke], queue:)`, inside `DirectoryWatcher`.
  - On `.rename`, `fcntl(fd, F_GETPATH)` returns the new path; a new path inside a `.Trash`/`.Trashes` folder counts as a deletion.
  - FSEvents with `kFSEventStreamCreateFlagWatchRoot` (`kFSEventStreamEventFlagRootChanged`) serves as a backup.
  - `O_EVTONLY` descriptors never block an unmount.
- Notes: Windows follows renamed folders too; the behaviour on deletion is unverified for all builds.

**NAV-153 · Volume ejected or unmounted while open** — `P0` · `full` · owner: ExplorerModel(WindowModel)
- Behaviour: When a volume unmounts, whether ejected, removed without ejecting or a disconnected share, every tab that shows a location on it navigates to This Mac (`replaceCurrent`). History entries on that volume stay, so Back later offers the Reconnect flow of NAV-150. Before an unmount, MacExplorer releases every descriptor, enumerator, watcher, Quick Look request and thumbnail request on the volume. Its own open folders therefore never block an eject ("The disk “%@” wasn’t ejected because one or more programs may be using it.").
- Mac implementation: `VolumeService` observes `willUnmountNotification` (release) and `didUnmountNotification` (`userInfo[NSWorkspace.volumeURLUserInfoKey]`) on `NSWorkspace.shared.notificationCenter`, and uses DiskArbitration `DARegisterDiskDisappearedCallback` for surprise removal.
- Notes: Windows sends the window to This PC. DEV-007 relies on this rule (Appendix B B.6).

**NAV-154 · Slow or unreachable locations (async navigation)** — `P1` · `full` · owner: ExplorerModel(TabModel)
- Behaviour: The file system is never touched on the main actor.
  - When a navigation starts, the address bar, title and history update at once (optimistic), and the content shows the loading state (NAV-022).
  - Resolution and `stat` run with a timeout of 10 s on network volumes (`volumeIsLocal == false`). When the timeout expires, the optimistic navigation is rolled back and the NAV-150 sheet appears with Try Again.
  - The user can navigate elsewhere or Stop (⌘., ⎋) at any time, and the main thread is never blocked for more than 50 ms (§4.9).
- Mac implementation: file-system work runs in `nonisolated` async functions and actors, and UI state is `@MainActor` (Swift 6 strict concurrency).
- Notes: Windows' 2026 performance work also targets navigation freezes.

**NAV-155 · Broken alias or symlink target** — `P1` · `full` · owner: ExplorerDialogsUI(NavigationAlerts)
- Behaviour: Before failing, resolution tries to mount the target's server volume (NAV-005).
  - Alias: when the original can't be found, a sheet says "The alias “%@” can’t be opened because the original item can’t be found." / „Der Alias „%@“ kann nicht geöffnet werden, da das Original nicht gefunden wurde.“ Its buttons are:
    - OK (default)
    - Fix Alias… / „Alias reparieren …“ (`file.fixAlias`): a chooser picks the new target, and the alias is rewritten
    - Delete Alias / „Alias löschen“: moves the alias to the Trash, undoably
  - Broken symlink: a sheet says "The item “%@” points to “%@”, which can’t be found." / „Das Objekt „%@“ verweist auf „%@“, das nicht gefunden wurde.“, with [OK].
- Mac implementation: an `NSOpenPanel` picks the new target. The alias is rewritten with `URL.bookmarkData(options: .suitableForBookmarkFile)` plus `URL.writeBookmarkData(_:to:)`. Delete Alias runs `file.moveToTrash` on the alias.
- Notes: Windows shows "Problem with Shortcut … Do you want to delete this shortcut?" [Yes] [No]. Its target search is replaced by Fix Alias….

#### 6.1.17 Restricted folders (write-only, traverse-only, no access)

**NAV-G020 · Folder access classification (r/w/x matrix)** — `P0` · `full` · owner: ExplorerFileSystem(ItemAttributes)
- Behaviour: Every directory is classified for the current user from its read (r), write (w) and search (x) permissions:

  | r | w | x | Class | Behaviour (probed) |
  |---|---|---|---|---|
  | yes | any | yes | normal or read-only | lists normally; read-only gets no badge |
  | no | yes | yes | write-only (drop box) | listing fails (NSCocoaErrorDomain 257, POSIX 13); creating files and copying folders into it works; known child names resolve |
  | no | no | yes | traverse-only | listing fails; known children resolve through `realpath`, `stat` and resource values |
  | no | any | no | no access | everything fails with `EACCES` |
  | yes | any | no | list-only | FileManager listing fails, but `opendir`/`readdir` return the names; `stat` of each child fails (NAV-G026) |

  macOS checks x on every ancestor, and nothing bypasses it (unlike Windows' "Bypass traverse checking"). `~/Public/Drop Box` (`drwx-wx-wx+`, ACL `group:everyone deny delete`) is write-only for everyone except its owner. `EACCES` (POSIX or ACL, handled here) is kept apart from `EPERM` (TCC or SIP, NAV-151). The class drives:
  - the icon badge (NAV-G021)
  - the drop warning (NAV-G022)
  - the empty state (NAV-G023)
  - spring eligibility (NAV-G014)
  - the status bar text and the Properties permission summary
- Mac implementation: `URLResourceValues.isReadable`, `isWritable` and `isExecutable` reflect the effective user, ACLs included, and are prefetched for directories in the listing keys. The result is a `FolderAccessClass` value in ExplorerCore.
- Notes: Windows has no drop-box concept.

**NAV-G021 · Drop-box and no-access icon badges** — `P1` · `full` · owner: ExplorerPreview(IconService)
- Behaviour:
  - Write-only folders show the folder icon with a blue down-arrow badge at the lower right.
  - Traverse-only and no-access folders show a red "no entry" badge.
  - Read-only and list-only folders get no badge, and the owner's own Drop Box is a plain folder.
  - Badges appear at every size, with a small variant at 16 pt.
  - A drop box pinned in the navigation pane uses the symbol `tray.and.arrow.down`.
  - The accessibility description adds "Drop box" / „Briefkasten“ or "No access" / „Kein Zugriff“.
  - The Properties permission summary (PANE area) reads "You can only write (Drop Box)" / „Du kannst nur schreiben (Briefkasten)“ or "You have no access" / „Du hast keinen Zugriff“.
- Mac implementation: MacExplorer draws the badges itself. The system composite showed a stray document glyph, and caches keyed by type would drop per-item badges. It uses `arrow.down.circle.fill`, the badge symbol that `com.apple.drop-folder` declares, and `minus.circle.fill` in `systemRed`. The icon cache key is (content type, custom icon identity, access class).
- Notes: Finder shows badges with the same meaning.

**NAV-G022 · Warning before putting items into a drop box** — `P1` · `full` · owner: ExplorerModel(DestinationPreflight)
- Behaviour: One warning appears per operation, not per item, before any operation whose destination is write-only for the current user.
  - Triggers:
    - a drop on a folder item, a breadcrumb segment, a navigation pane node, a tab, or the drop-box placeholder
    - Paste (⌘V), Paste Into Folder, and Move Item Here (⌥⌘V)
    - Copy To and Move To
    - file promises from other apps
  - Text: "You can put items into “%@”, but you won’t be able to see them. Do you want to continue?" / „Du kannst Objekte in „%@“ ablegen, aber du wirst sie nicht sehen können. Möchtest du fortfahren?“. The comma sits outside the closing quotation mark, and `%@` is the display name (German systems show „Briefkasten“).
  - Buttons: OK (default, ↩) and Cancel (⎋).
  - The owner never sees the warning, because the folder is not write-only for them.
  - `files.warnBeforeDropBox` (default on; "Warn before putting items into drop boxes" / „Vor dem Ablegen in Briefkästen warnen“) turns the warning off.
- Mac implementation: an `NSAlert` with `.warning`.
  - For drops, `runModal()` runs inside `performDragOperation`, so Cancel returns false and the drag image slides back. If a modal alert there misbehaves on macOS 26/27, the fallback is to accept the drop as a copy, show a sheet and start the operation only after OK.
  - For Paste, Copy To and Move To, the warning is a window sheet.
- Notes: the text is Finder's (key NE55); Windows does not warn.

**NAV-G023 · Permission empty state instead of an error loop** — `P0` · `full` · owner: ExplorerBrowserUI(AccessPlaceholderView)
- Behaviour: Navigating into a write-only, traverse-only or no-access folder succeeds: it adds a history entry and updates the breadcrumb and the title. The content area then shows a non-modal placeholder and never an alert. That way Back and Forward, Refresh, restoration, file events and repeated double-clicks cannot start an alert loop.

  | Class | Title | Body | Buttons |
  |---|---|---|---|
  | write-only | "You can put items into “%@”, but you can’t see them." / „Du kannst Objekte in „%@“ ablegen, aber du kannst sie nicht sehen.“ | "Drop or paste items here to put them into this folder." / „Lege Objekte hier ab oder setze sie ein, um sie in diesen Ordner zu legen.“ | Properties… / „Eigenschaften …“, Go Back / „Zurück“ |
  | traverse-only | "You don’t have permission to see the contents of “%@”." / „Du hast keine Berechtigung, den Inhalt von „%@“ zu sehen.“ | "You can still open items inside it if you know their names. Type the path in the address bar." / „Du kannst Objekte darin trotzdem öffnen, wenn du ihre Namen kennst. Gib den Pfad in die Adressleiste ein.“ | as above |
  | no access | same title as traverse-only | "Ask the owner of this folder or an administrator for access." / „Bitte den Eigentümer dieses Ordners oder einen Administrator um Zugriff.“ | as above |

  - The write-only placeholder is a drop target for the whole content area, with the NAV-G022 warning.
  - The status bar shows "Drop box – contents hidden" / „Briefkasten – Inhalt ausgeblendet“ or "No access" / „Kein Zugriff“ instead of "0 items".
  - Refresh (⌘R, F5) re-evaluates access once. While the placeholder is visible, access is also re-checked with `stat` every 5 s and whenever the window becomes key, and a change reloads the folder.
  - The chevron menu shows "Contents not visible" (NAV-012).
  - The navigation pane node loses its disclosure triangle after the first failed enumeration, without an alert.
  - AutoSuggest and prefetch skip these folders silently.
  - A search scoped to such a folder reports "You don’t have permission to search “%@”." / „Du hast keine Berechtigung, „%@“ zu durchsuchen.“ (SRCH area).
  - Select All, Cut and Copy are disabled. Paste stays enabled in a write-only folder (NAV-G022).
  - Properties… opens the Properties window at Security (Sharing & Permissions).
- Mac implementation: `AccessPlaceholderView` (ExplorerBrowserUI), driven by the tab's `FolderAccessClass`. `open(O_EVTONLY)` fails with `EACCES` on these folders, so no watcher can attach; the failure is never reported as an error, and the 5 s re-check replaces the watcher.
- Notes: Windows shows its modal access dialog every time. Finder refuses to open such a folder: "The folder “%@” can’t be opened because you don’t have permission to see its contents."

**NAV-G024 · Typed paths through traverse-only folders** — `P1` · `full` · owner: ExplorerFileSystem(PathInfo)
- Behaviour: A typed path to a permitted child resolves as long as every ancestor grants search (x), even when an ancestor cannot be listed. This matches Windows, where "Bypass traverse checking" is granted to Everyone.
  - Case resolution never lists an ancestor (NAV-004 order).
  - The breadcrumb builds every ancestor segment from the path components, with names from resource values, which need only x. The traverse-only segment's chevron shows "Contents not visible".
  - Up from the child goes to the traverse-only folder and shows its placeholder; it never skips the folder.
  - In an unlistable folder, AutoSuggest shows an existing child (checked with `lstat`) as the only row once the typed text names it exactly. Typed-path history still suggests as usual.
  - If `bookmarkData()` fails below a traverse-only ancestor, the history entry stores the path only.
  - When an ancestor lacks x, every path below it fails with `EACCES`, and the sheet of NAV-151 names that ancestor.
- Mac implementation: `realpath`, `open(O_EVTONLY)` plus `F_GETPATH`, `lstat` and `resourceValues([.nameKey, .canonicalPathKey])`, all of which work with search permission alone (probed with `d--x------`).
- Notes: paths from colleagues, scripts or documentation open directly, as on Windows.

**NAV-G025 · File operations into write-only folders** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: The engine never needs to list the destination.
  - Collision checks and keep-both names ("file (2).txt") probe single names with `lstat`/`fileExists`, never with a listing.
  - The conflict dialog can still show the existing item's size and date, because `stat` works.
  - Copying folders into a write-only folder works.
  - After completion, the new items are neither selected nor revealed, and "Show in folder" is not offered.
  - The summary reads "Put %lld items into “%@”." / „%lld Objekte in „%@“ abgelegt.“, with String Catalog plural variations.
  - Undoing a copy deletes the created items; that needs write and search permission on the folder, which the user has. If an undo step still fails with `EACCES`, the message is "Can’t undo because the items are in a drop box." / „Widerrufen ist nicht möglich, da sich die Objekte in einem Briefkasten befinden.“
  - A move is irreversible for the user, which the NAV-G022 warning already says.
- Mac implementation: a name-probe helper in `FileOperationEngine`. `NameGenerator` receives an `exists(name)` closure instead of a directory listing.
- Notes: Windows has no drop boxes.

**NAV-G026 · List-only folders (read without search)** — `P2` · `partial` · owner: ExplorerFileSystem(DirectoryLister)
- Behaviour: A folder with r but without x lists its names through `opendir`/`readdir`. The names get generic icons and "—" in every other column (Appendix C, "Limited-access folder" template). Open, Quick Look and Preview are disabled, and the status bar shows "Limited access" / „Eingeschränkter Zugriff“. If `readdir` fails too, the no-access placeholder of NAV-G023 is shown.
- Mac implementation: `DirectoryLister` falls back to `opendir`/`readdir` when the FileManager listing fails with 257/13 and `isReadable` is true.
- Notes: partial, because item attributes cannot be read. Rare, but it avoids showing a folder that is not empty as empty.

#### 6.1.18 Navigation sound

**NAV-G030 · "Start Navigation" click sound (optional parity)** — `P2` · `full` · owner: ExplorerSystem(UISoundPlayer)
- Behaviour: `general.sounds.navigationClick` ("Play a click sound when navigating" / „Beim Navigieren einen Klickton abspielen“, default off, Settings ▸ General ▸ Notifications and sounds) turns the click on.
  - Sound: `general.sounds.navigationClickSound` is "click" (an original sound shipped with the app), one of the system alert sounds in `/System/Library/Sounds`, or Other… for a custom file.
  - Plays for navigation that the user starts in a tab:
    - opening a folder by double-click or ↩
    - committing the address bar
    - a breadcrumb, chevron or navigation pane click
    - Back, Forward or Up from any input
    - the history menu and typed paths
  - Does not play for Refresh, spring hops (NAV-G011) or programmatic navigation: restoration, following a renamed folder, AppleScript, URL-scheme and CLI requests, opening from other apps.
  - It plays at most once per 100 ms, so holding ⌘[ does not rattle.
  - It stays silent while macOS "Play user interface sound effects" is off. Settings then shows a note with a button that opens System Settings ▸ Sound; the state is read from `com.apple.sound.uiaudio.enabled` in `com.apple.systemsound`, where a missing key means on.
- Mac implementation: the sound is created once with `AudioServicesCreateSystemSoundID` and played with `AudioServicesPlaySystemSound`. `kAudioServicesPropertyIsUISound` = 1 makes it respect the UI-sounds setting and play on the alert device at alert volume; `NSSound` is not used. `UISoundPlayer` is shared with the Trash sounds (OPS-050, OPS-082). Microsoft's WAV file is not bundled, because it is copyrighted.
- Notes: Windows XP/7 played this sound by default; Windows 8 and later default to "(None)" (unverified).

#### 6.1.19 Accessibility and localisation

**NAV-160 · Accessibility of navigation controls** — `P1` · `full` · owner: ExplorerChromeUI(AddressBar)
- Behaviour:
  - VoiceOver roles and labels:
    - the breadcrumb container: role group, label "Address" / „Adresse“
    - each segment: a button labelled with its display name, help "Path component %lld of %lld" / „Pfadkomponente %lld von %lld“
    - each chevron: a menu button labelled "Subfolders of %@" / „Unterordner von %@“
    - the edit field: a text field labelled "Address"
    - Back, Forward, Up and Refresh: their titles as labels, the destination as help (NAV-075)
  - VoiceOver announces the AutoSuggest count (NAV-060). When VoiceOver is running, completing a user navigation announces "%@, %lld items" / „%@, %lld Objekte“, with plural variations.
  - Reduce Motion removes the swipe and slide animations. Increase Contrast draws segment separators and hover fills in high-contrast colours.
  - Every navigation control has an accessibility identifier for UI tests.
- Mac implementation: `NSAccessibility` roles `.group`, `.button`, `.menuButton` and `.textField`, and announcements with `NSAccessibility.post(element:notification: .announcementRequested, userInfo:)`.
- Notes: Narrator reads the same elements on Windows. Folder-content change announcements are A11Y-G022.

**NAV-161 · Localisation of navigation strings and localised input** — `P1` · `full` · owner: ExplorerCore(L10n)
- Behaviour: Every navigation string is localised in English (the development language and fallback) and German, and the language follows the system.
  - Virtual names: Home / Start, Gallery / Katalog, This Mac / Dieser Mac, Network / Netzwerk, Trash / Papierkorb, Libraries / Bibliotheken, Tags / Tags, Quick access / Schnellzugriff, Recents / Zuletzt benutzt, Home Folder / Benutzerordner (the Go menu item; the breadcrumb shows the user name), iCloud Drive / iCloud Drive.
  - System folder names always come from the system (`localizedName`: „Schreibtisch“, „Dokumente“, „Programme“ …) and are never hard-coded.
  - Quotation marks follow the locale (English “…”, German „…“), and German ellipses have a preceding space („Andere …“, D-12).
  - Input accepts English names, current-language names and the Windows synonyms (NAV-045).
  - German strings run about 30 % longer. The breadcrumb, tooltips, menus and banners must not clip in German; the snapshots are rendered in both languages.
- Mac implementation: String Catalogs per package, accessed through `loc(...)` with semantic keys (`address.cantFind.message`, …) and plural variations for counts. `make l10n-check` and `LocalizationAudit` run as tests.
- Notes: localised Windows accepts local names too.

#### 6.1.20 Not applicable or partial (Windows-only)

**NAV-170 · Control Panel and other Windows-only virtual folders** — `P2` · `n/a` · owner: ExplorerCore(AddressResolver)
- Behaviour: not applicable. macOS has no browsable Control Panel, Programs and Features, Network Connections, Printers, God Mode or Homegroup folders. The closest Mac alternative is used instead:
  - "Control Panel", `control` and `shell:ControlPanelFolder` open System Settings (`x-apple.systempreferences:`).
  - "Printers" and `shell:PrintersFolder` open Printers & Scanners (`x-apple.systempreferences:com.apple.Print-Scan-Settings.extension`).
  - "Programs and Features" opens the Applications folder.
  - There is no in-app browsing.
- Mac implementation: `Resolution.openSystemSettings(URL)`, or navigation to `/Applications`.
- Notes: the user guide lists these mappings.

**NAV-171 · "Mobile device" start location** — `P2` · `n/a` · owner: ExplorerModel(AppModel)
- Behaviour: not applicable. There is no public API for browsing iPhone or Android storage: Finder's iPhone integration uses private frameworks, and Android needs MTP. `general.startLocation` therefore has no mobile-device option. Closest Mac alternatives: importing from cameras and phones (`image.importFromDevice`, DEV-028) and Finder's device sync, which stays in Finder.
- Mac implementation: none.
- Notes: Windows shows a paired Android phone ("Show mobile device in File Explorer").

**NAV-172 · Explorer address bar inside common file dialogs** — `P2` · `n/a` · owner: ExplorerChromeUI(AddressBar)
- Behaviour: not applicable. The Open and Save panels of other apps (`NSOpenPanel`, `NSSavePanel`) are system-owned, run out of process and cannot be replaced. Closest Mac alternatives: those panels offer ⇧⌘G Go to Folder, and MacExplorer's own pickers reuse the `AddressBar` component with breadcrumb, edit mode and AutoSuggest: the Move To/Copy To folder picker, Go to Folder and Choose Application.
- Mac implementation: `AddressBar` is embeddable in DialogsUI sheets through a Model contract.
- Notes: documented as a limitation (§1.2).

**NAV-173 · Libraries in the path** — `P2` · `partial` · owner: ExplorerCore(Location)
- Behaviour: Library locations (`Location.library(id)`, DEV-107) show the breadcrumb `Libraries › <Name>`.
  - Up from a library goes to Libraries, and Libraries has no parent.
  - Opening a member folder from a library switches to that folder's real path and breadcrumb.
  - `shell:Libraries` opens Libraries; `shell:DocumentsLibrary` and the other library names open the folders listed in NAV-043.
  - Libraries stay reachable while hidden in the navigation pane (`navigation.pane.showLibraries`, default off), through Go ▸ Libraries and by typing "Libraries" / „Bibliotheken“.
- Mac implementation: parent rules as in NAV-002. Library contents come from `LibraryStore` and the library `LocationProvider`.
- Notes: partial, because the aggregated library views follow DEV-107.

- **NAV-174 · Taking over "Reveal in Finder" from other apps** → specified in Drives, devices, network, cloud and integrations: DEV-193 (`NSFileViewer`, reveal Apple Events, part of `advanced.defaultFileManager`; reveals are executed with NAV-125).

#### 6.1.21 Open issues

1. **Proxy icon (NAV-113).** The research assumed a visible title bar with the system proxy icon. §5.2 hides the window title (the tab strip is in the title-bar row), so the proxy icon and the ⌘-click path menu are not visible. This spec moves both to the address bar's location icon (NAV-011). §5.2 should state this explicitly.
2. **No Recents location.** §4.3 has no `recents` case. This spec maps `go.recents` (⇧⌘F), `shell:Recent` and typed "Recents" / „Zuletzt benutzt“ to Home with the Recent section focused, following PANE-046. Confirm this in the architecture.
3. **Middle-click tab activation.** Appendix A §3.5 says middle-click opens a "new background tab (Windows)". TAB-003 and TAB-028 say the new tab takes focus on Windows, and Appendix B `general.tabs.openInBackground` defaults to false. This spec follows Appendix B; the Appendix A wording should be corrected.
4. **Drag-expanded navigation pane nodes.** NAV-G012 proposed keeping nodes that expanded during a drag open after a drop, so they show where the items went. Appendix B B.6 fixes "collapse" (the Mac default, PANE-027). This spec follows Appendix B; decide whether NAV-G012's rule should replace it.
5. **Go to Folder.** Research NAV-030 and CMD-300 aliased ⇧⌘G to focusing the address bar. Appendix A makes `go.goToFolder` a separate command with an ellipsis, and §4.2 lists a Go to Folder dialog, so this spec defines a sheet (NAV-030). Confirm that a second input surface is wanted in addition to ⌘L.
6. **Recording gate for Recent Folders.** The research gated NAV-141 on a "Show recently used folders" switch, which does not exist. Appendix B makes `privacy.showFrequentFolders` gate Go ▸ Recent Folders too. This spec follows Appendix B, but users who hide frequent folders also lose Recent Folders; a separate key may be wanted.
7. **Components missing from §4.2.** This spec introduces `FileNameCodec`, `TypeSelectMatcher`, `KnownFolderTable` and `FolderAccessClass` (ExplorerCore); `SpringSessionCoordinator`, `DestinationPreflight` and `StartLocationResolver` (ExplorerModel); `UISoundPlayer` (ExplorerSystem); `AddressSuggestionPanel` and `NavigationButtons` (ExplorerChromeUI); `AccessPlaceholderView` and `TypeSelectController` (ExplorerBrowserUI); `NavigationAlerts` and `GoToFolderSheet` (ExplorerDialogsUI); and the shared test fixture `ColonNameFixture`. §4.2 should list them.
8. **Log category.** The research proposed a `navigation` log category; §4.7 has none, so this spec logs under `ui`. Consider adding `nav`.
9. **Overlap with the devices research.** DEV-118 (`shell:` table) and DEV-050 (UNC syntax) duplicate NAV-043 and NAV-049. The differences are `shell:Startup` (DEV-118: Login Items pane; here: LaunchAgents plus a Login Items row), `shell:OneDrive` without a provider (DEV-118: iCloud Drive; here: can't find) and typed `http(s)` (DEV-050: WebDAV; here: always the browser, as on Windows). Address resolution is owned here; DEV-118 and DEV-050 should cross-reference NAV-043 and NAV-049.
10. **Unverified platform behaviour.** Three details must be verified on macOS 26/27: a modal alert inside `performDragOperation` (NAV-G022), delivery of Space during AppKit drag tracking (NAV-G014), and whether `bookmarkData()` succeeds below a traverse-only ancestor (NAV-G024).
11. **German "Paste".** Resolved by D-39: the write-only placeholder uses „setze sie ein“, matching „Einsetzen“.
