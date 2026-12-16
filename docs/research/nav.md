# Research: Navigation, Address Bar and History (area prefix NAV)

This document catalogues every navigation-related behaviour of Windows File Explorer (Windows 11 up to 24H2/25H2 and the 2026 quality updates, plus the Windows 7/10 behaviours that users still rely on) and maps each one to a concrete macOS 26 implementation for MacExplorer (Swift 6, AppKit + SwiftUI, non-sandboxed). It covers the address bar in breadcrumb and edit mode, what can be typed into it, autosuggest and typed-path history, the Back/Forward/Up/Refresh buttons, the per-tab history model, keyboard focus and type-ahead, mouse and trackpad navigation, window and tab titles, the start location, navigation-pane sync, jump lists and recent locations, and error handling when locations change or vanish. Where Windows behaviour could not be verified against a primary source it is marked **(unverified)**, so the plan can treat it as a design decision rather than a fact.

**Conventions used below**

- "Win:" is the Windows shortcut. "Mac:" is the proposed MacExplorer shortcut. Mapping rule: Ctrl becomes Cmd; Alt becomes Option only when that does not collide with text editing or macOS system shortcuts. When a Finder shortcut exists for the same action, the Finder shortcut is the primary binding and the Windows-derived one is an alias.
- Function keys on Mac keyboards need fn (or the System Settings option "Use F1, F2, etc. keys as standard function keys"). Every F-key binding therefore also gets a Cmd-based alias.
- "Location" means either a real file-system folder or a virtual location (This Mac, Quick Access/Home page, Gallery, Network, Trash, Recents, search results, iCloud Drive root and so on). See NAV-001.
- Priorities: P0 = core, must be perfect; P1 = standard; P2 = extended or rare.

**Index**

| ID | Feature | Prio | Feasibility |
|---|---|---|---|
| NAV-001 | Unified location model | P0 | full |
| NAV-002 | Namespace hierarchy and parent rules | P0 | full |
| NAV-003 | Display names vs. parsing names | P0 | full |
| NAV-004 | True-case canonicalisation of typed paths | P1 | full |
| NAV-005 | Symlinks, aliases and shortcuts during navigation | P1 | full |
| NAV-006 | Packages and bundles (Mac-specific) | P1 | full |
| NAV-007 | Archive paths inside the address bar | P2 | partial |
| NAV-008 | Firmlinks and system path normalisation (Mac-specific) | P0 | full |
| NAV-009 | Cloud and File Provider roots in the path | P1 | full |
| NAV-010 | Breadcrumb segments | P0 | full |
| NAV-011 | Location icon at the left edge of the address bar | P1 | full |
| NAV-012 | Chevron subfolder dropdown per segment | P0 | full |
| NAV-013 | Root chevron / namespace root dropdown | P1 | full |
| NAV-014 | Overflow collapse for long paths | P0 | full |
| NAV-015 | Click empty area to edit | P0 | full |
| NAV-016 | Middle-click / Cmd-click on a segment opens a new tab | P1 | full |
| NAV-017 | Address bar and segment context menu | P1 | full |
| NAV-018 | Copy address / Copy address as text / Copy as path | P0 | full |
| NAV-019 | Drag and drop onto breadcrumb segments | P0 | full |
| NAV-020 | Dragging the location icon or a segment out | P2 | full |
| NAV-021 | Cloud status indicator in the address bar | P2 | partial |
| NAV-022 | Loading indicator and stop | P1 | full |
| NAV-030 | Entering edit mode | P0 | full |
| NAV-031 | Edit-mode text content | P0 | full |
| NAV-032 | Commit, cancel and alternate commits | P0 | full |
| NAV-033 | Input normalisation | P0 | full |
| NAV-034 | Text editing keys in the address field | P1 | full |
| NAV-035 | Paste and Go (enhancement) | P2 | full |
| NAV-036 | Optional "always show text path" mode | P2 | full |
| NAV-040 | Absolute paths | P0 | full |
| NAV-041 | Relative paths | P0 | full |
| NAV-042 | Environment variables | P1 | full |
| NAV-043 | shell: commands | P1 | partial |
| NAV-044 | CLSID / ::{GUID} locations | P2 | partial |
| NAV-045 | Namespace display names as input | P1 | full |
| NAV-046 | Typing a file path opens the file | P1 | full |
| NAV-047 | Typing a program name launches it in the current folder | P1 | partial |
| NAV-048 | Typing URLs | P1 | partial |
| NAV-049 | UNC paths and network addresses | P1 | partial |
| NAV-050 | search-ms: and app-specific URIs | P2 | partial |
| NAV-051 | Input resolution order | P0 | full |
| NAV-052 | "Can't find" error | P0 | full |
| NAV-053 | Windows-style drive-letter paths (optional) | P2 | partial |
| NAV-060 | AutoSuggest dropdown while typing | P0 | full |
| NAV-061 | Inline AutoComplete (Append Completion) | P2 | full |
| NAV-062 | Typed-path history (TypedPaths MRU) | P1 | full |
| NAV-063 | History dropdown button and F4 | P1 | full |
| NAV-064 | Deleting address-bar history and clearing Explorer history | P1 | full |
| NAV-065 | AutoSuggest on/off setting | P2 | full |
| NAV-066 | Tab completion in the address field (optional) | P2 | full |
| NAV-070 | Back button | P0 | full |
| NAV-071 | Forward button | P0 | full |
| NAV-072 | Up button | P0 | full |
| NAV-073 | Refresh | P0 | full |
| NAV-074 | Recent locations list (history menu) | P1 | full |
| NAV-075 | Button states and tooltips | P1 | full |
| NAV-076 | Go menu (Mac menu bar) | P0 | full |
| NAV-077 | Open in Terminal for the current folder | P1 | full |
| NAV-080 | Per-tab navigation history semantics | P0 | full |
| NAV-081 | View-state restoration on Back/Forward/Up | P0 | full |
| NAV-082 | History entries for search results and virtual locations | P1 | full |
| NAV-083 | History on duplicate tab, move tab and restart | P1 | full |
| NAV-084 | History entries whose location has disappeared | P1 | full |
| NAV-090 | Keyboard shortcut map (navigation) | P0 | full |
| NAV-091 | Backspace = Back | P0 | full |
| NAV-092 | F6 / Tab focus cycling | P1 | full |
| NAV-093 | Type-ahead find in the item list | P0 | full |
| NAV-094 | Keyboard navigation inside the item list | P0 | full |
| NAV-095 | Keyboard access to the breadcrumb bar | P1 | full |
| NAV-100 | Mouse Back/Forward buttons | P0 | full |
| NAV-101 | Trackpad and Magic Mouse swipe navigation (Mac-specific) | P1 | full |
| NAV-102 | Opening folders: same window, new tab, new window | P1 | full |
| NAV-110 | Window and tab title; "Display the full path in the title bar" | P1 | full |
| NAV-111 | Tab tooltip with full path | P1 | full |
| NAV-112 | Window title with tab count | P2 | full |
| NAV-113 | Title-bar proxy icon and path menu (Mac-specific) | P1 | full |
| NAV-120 | "Open File Explorer to" start location | P0 | full |
| NAV-121 | New window / new tab start locations | P0 | full |
| NAV-122 | Global hotkey (Win+E) | P1 | full |
| NAV-123 | External open requests, default folder handler, CLI | P1 | partial |
| NAV-124 | Restore previous folder windows at logon | P1 | full |
| NAV-125 | Open file location / reveal and select | P1 | full |
| NAV-130 | Expand navigation pane to current folder | P1 | full |
| NAV-131 | Navigation pane selection sync | P1 | full |
| NAV-140 | Jump list (Dock menu) | P1 | full |
| NAV-141 | Recent folders | P1 | full |
| NAV-142 | Frequent-folder tracking | P1 | full |
| NAV-150 | "Location is not available" | P0 | full |
| NAV-151 | Access denied and privacy (TCC) | P0 | partial |
| NAV-152 | Current folder deleted, renamed or moved externally | P0 | full |
| NAV-153 | Volume ejected or unmounted while open | P0 | full |
| NAV-154 | Slow or unreachable locations (async navigation) | P1 | full |
| NAV-155 | Broken shortcut or alias target | P1 | full |
| NAV-160 | Accessibility of navigation controls | P1 | full |
| NAV-161 | Localisation of navigation strings and localised input | P1 | full |
| NAV-170 | Control Panel and other Windows-only virtual folders | P2 | not-applicable |
| NAV-171 | "Mobile device" start location | P2 | not-applicable |
| NAV-172 | Explorer address bar inside common file dialogs | P2 | not-applicable |
| NAV-173 | Libraries in the path | P2 | partial |
| NAV-174 | Taking over "Reveal in Finder" from other apps | P1 | partial |

---

### 1. Location model and path foundations

#### NAV-001 — Unified location model
- **Windows:** Explorer navigates the shell namespace, not just the file system. Every location is an item ID list (PIDL) rooted at the virtual Desktop. File-system folders, drives, UNC shares and virtual folders (This PC, Home/Quick access, Gallery, Network, Recycle Bin, Libraries, Control Panel, search results, ZIP folders, phones) share the same navigation machinery: address bar, history, Up, tabs.
- **Shortcut:** none.
- **Mac:** Model a `Location` value type (Sendable, Codable, Hashable), for example `enum Location { case folder(URL), case thisMac, case quickAccess, case gallery, case network(host: String?), case trash, case recents, case search(SearchQuery, scope: Location), case archive(URL, innerPath: String), case iCloudRoot }`. Store file-system locations as file URLs and keep a bookmark (`URL.bookmarkData(options: [.withoutImplicitSecurityScope])`) so history entries survive renames. All navigation (address bar, buttons, sidebar, history, state restoration) goes through one `NavigationController.navigate(to:options:)` per tab.
- **Design:** Invisible to users. It is what makes Back/Forward, Up, breadcrumbs and "Copy address" behave consistently for virtual locations.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-002 — Namespace hierarchy and parent rules
- **Windows:** The namespace defines each location's parent, which Up and the breadcrumb use. Windows 10 rules: `C:\Users\me\Documents` → `C:\Users\me` → `C:\Users` → `C:\` → This PC → Desktop (the root; Up is disabled there). `\\server\share` → `\\server` → Network → Desktop. Recycle Bin, Quick access/Home, Network, Libraries and This PC are children of Desktop. The breadcrumb for `C:\Users` reads `This PC > Local Disk (C:) > Users`.
- **Shortcut:** none.
- **Mac:** Implement `parent(of:)`:
  - `/Users/me/Documents` → `/Users/me` → `/Users` → `/` (shown as the boot volume name, e.g. "Macintosh HD") → **This Mac** → no parent (Up disabled).
  - `/Volumes/USB/x` → `/Volumes/USB` → **This Mac**. The `/Volumes` folder is skipped, just as Windows goes from a drive root to This PC. Detect volume roots with `URLResourceValues.isVolume` / `.volumeURLKey`.
  - Network volumes: optionally show `Network › SERVER › share › …`, derived from `URLResourceValues.volumeURLForRemounting` (e.g. `smb://server/share`). Then Up from the share root goes to the server node, and Up from the server node goes to Network.
  - iCloud Drive: `…/Mobile Documents/com~apple~CloudDocs/x` → iCloud Drive root → This Mac (see NAV-009).
  - Virtual roots (Quick Access, Gallery, Recents, Trash, Network) have no parent, so Up is disabled. This is a deliberate Mac decision: Windows goes to Desktop, but on the Mac the Desktop is an ordinary folder, not the namespace root.
  - Search results: Up goes to the search scope folder (design decision).
- **Design:** Breadcrumb for a local folder: `This Mac › Macintosh HD › Users › me › Documents`, mirroring `This PC › Local Disk (C:) › …`. Overflow collapse (NAV-014) keeps long paths usable.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-003 — Display names vs. parsing names
- **Windows:** Breadcrumb segments show display names: localised names from `desktop.ini` (e.g. "Benutzer" for `Users` on German Windows) and drive labels ("Local Disk (C:)"). Edit mode shows the parsing path (`C:\Users`). Virtual folders show their display name in both modes ("This PC", "Recycle Bin").
- **Shortcut:** none.
- **Mac:** Segment labels come from `URLResourceValues.localizedName` (for example `Applications` → "Programme", `Desktop` → "Schreibtisch" on a German system) or `FileManager.default.displayName(atPath:)`. Volume roots use `.volumeLocalizedNameKey`. Edit mode always shows the real POSIX path (`/Applications`). Hide the ".app" extension only if the item-list setting for extensions is off. Refresh names on locale change (`NSLocale.currentLocaleDidChangeNotification`).
- **Design:** Matches Finder, whose path bar also shows localised names.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-004 — True-case canonicalisation of typed paths
- **Windows:** Paths are case-insensitive. Typing `c:\windows\system32` navigates, and the breadcrumb then shows the on-disk case (`Windows > System32`).
- **Shortcut:** none.
- **Mac:** APFS and HFS+ are usually case-insensitive but case-preserving, and some volumes are case-sensitive. After resolving a typed path, open it with `open(path, O_EVTONLY)` and call `fcntl(fd, F_GETPATH, buf)` to obtain the on-disk case, or match each component against `contentsOfDirectory` names with `.caseInsensitive` compare. On case-sensitive volumes (`URLResourceValues.volumeSupportsCaseSensitiveNames == true`), try the exact case first and fall back to a unique case-insensitive match.
- **Design:** The breadcrumb and title always show the true on-disk case.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-005 — Symlinks, aliases and shortcuts during navigation
- **Windows:** Opening a `.lnk` shortcut to a folder navigates to the target path; the address bar then shows the target. Opening a symbolic link or junction to a folder keeps the link path in the address bar (for example `C:\Users\me\Link\sub`), and Up goes to the logical parent.
- **Shortcut:** none.
- **Mac:**
  - Finder aliases (`URLResourceValues.isAliasFile`) and Windows-style shortcuts: resolve with `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`, retrying without `.withoutMounting` when the user explicitly opens the alias, then navigate to the target (Windows `.lnk` semantics).
  - Symlinks (`.isSymbolicLink`): navigate using the **logical** path and do not call `resolvingSymlinksInPath()` for display; Up returns to the logical parent (Windows symlink/junction semantics). Detect loops by limiting depth or tracking inode/device pairs.
  - A broken target leads to NAV-155.
- **Design:** Offer "Show Original" in the context menu for aliases and symlinks (Finder parity).
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-006 — Packages and bundles (Mac-specific)
- **Windows:** No direct equivalent; every folder can be entered.
- **Shortcut:** Mac: Finder's "Show Package Contents" has no default shortcut. Propose Option-double-click or the context menu.
- **Mac:** Detect packages with `URLResourceValues.isPackage` or `NSWorkspace.shared.isFilePackage(atPath:)`. Double-clicking or typing a path to a package (`.app`, `.bundle`, `.rtfd`, `.photoslibrary`) opens it with its application; "Show Package Contents" navigates inside. A typed path that ends with `/` after the package name (for example `/Applications/Safari.app/`), or that continues into the package (`…/Safari.app/Contents`), navigates inside.
- **Design:** Breadcrumb segments inside a package show the package's icon and name. Chevron dropdowns never list package contents unless the user is already inside the package.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-007 — Archive paths inside the address bar
- **Windows:** ZIP files behave like folders. `C:\x\archive.zip\folder` can be typed, appears in the breadcrumb and supports Up/Back. Windows 11 23H2+ also browses other formats (7z, RAR, TAR) through libarchive, and ZIP creation now covers more formats.
- **Shortcut:** none.
- **Mac:** A `Location.archive(URL, innerPath:)` backed by libarchive (bundled) or `bsdtar -tf` through `Process` for listing, with extraction on demand. Path parsing: when a path component is a regular file with an archive UTI (`public.zip-archive`, `org.7-zip.7-zip-archive`, `public.tar-archive`, `com.rarlab.rar-archive`), the rest of the path is treated as an inner path. This area overlaps with the archive research; here it matters only that path parsing, breadcrumb, Up and history support archive locations.
- **Design:** A breadcrumb segment for an archive uses the archive's icon.
- **Feasibility:** partial. Browsing is read-only unless write support is built separately; performance depends on the format.
- **Priority:** P2.

#### NAV-008 — Firmlinks and system path normalisation (Mac-specific)
- **Windows:** No equivalent (compare `C:\Documents and Settings` junctions, which are hidden).
- **Shortcut:** none.
- **Mac:** Since macOS 10.15 the data volume is mounted at `/System/Volumes/Data`, with firmlinks (`/Users`, `/Applications`, `/Library`, etc.). Normalise any `/System/Volumes/Data/…` path that also exists through a firmlink back to the user-facing path; the firmlinks are listed in `/usr/share/firmlinks`. Keep `/tmp` → `/private/tmp`, `/var` → `/private/var` and `/etc` → `/private/etc` as the path the user typed (logical path), but treat them as equal when comparing history entries (compare `URLResourceValues.fileResourceIdentifier` or `volumeIdentifier` + inode).
- **Design:** Users never see `/System/Volumes/Data` in breadcrumbs unless they navigate there explicitly.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-009 — Cloud and File Provider roots in the path
- **Windows:** OneDrive appears as a root ("OneDrive - Personal") with its own breadcrumb root, instead of `C:\Users\me\OneDrive`. Windows 11 23H2 shows sync status and quota in the address bar (NAV-021).
- **Shortcut:** Mac: ⇧⌘I goes to iCloud Drive (Finder).
- **Mac:** iCloud Drive lives at `~/Library/Mobile Documents/com~apple~CloudDocs`. Show it as a root labelled "iCloud Drive", and show app containers such as `~/Library/Mobile Documents/com~apple~Pages/Documents` under their app name (the `localizedName` resource value provides it). File Provider domains live at `~/Library/CloudStorage/<Provider>-<Account>`; show them as roots named with `FileManager.displayName(atPath:)`, enumerate them with `NSFileProviderManager.getDomainsWithCompletionHandler`, and use `NSFileProviderManager(for:)?.getUserVisibleURL(for:)`. Accessing iCloud Drive from a non-sandboxed app can trigger a TCC prompt (NAV-151).
- **Design:** Breadcrumb `iCloud Drive › Projects` instead of the physical path. Edit mode still shows the physical path, like Windows edit mode shows `C:\Users\me\OneDrive\Projects`.
- **Feasibility:** full.
- **Priority:** P1.

---

### 2. Address bar — breadcrumb mode

#### NAV-010 — Breadcrumb segments
- **Windows:** Introduced in Vista. The address bar shows the location as clickable segments separated by chevrons: `[icon] › This PC › Local Disk (C:) › Users › me`. Clicking a segment navigates to it and adds a history entry. The last segment is the current folder; clicking it creates no new history entry (per BreadcrumbBar guidance; Windows re-navigates, so it acts like a refresh). Hovering highlights a segment. Windows 11 23H2 rebuilt the address bar in WinUI 3 (XAML BreadcrumbBar).
- **Shortcut:** none.
- **Mac:** A custom AppKit control (`BreadcrumbBarView: NSView`) hosted in a flexible `NSToolbarItem`. `NSPathControl` cannot provide per-segment chevron menus, Windows-style overflow or an edit mode. Build it from lightweight segment views: an `NSButton` with `bezelStyle = .accessoryBarAction` or custom drawing with `NSTrackingArea` hover, plus `NSMenu` popups. Segment titles come from NAV-003, icons from `NSWorkspace.shared.icon(forFile:)` at 16 pt (first segment only, as in Windows). Update on every navigation and on rename (NAV-152).
- **Design:** It sits in the unified toolbar between the Up/Refresh buttons and the search field, with a capsule background matching macOS 26 toolbar controls (Liquid Glass). Use SF Symbols `chevron.right` for separators and system fonts. Keep a minimum width of 200 pt; the item grows to fill space.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-011 — Location icon at the left edge of the address bar
- **Windows:** A small icon of the current location sits left of the first segment. Clicking it switches to edit mode with the whole path selected. In Windows 10, dragging it creates a shortcut to the current folder (for example on the desktop) or pins it to Quick access.
- **Shortcut:** none.
- **Mac:** An `NSImageView` subclass implementing `NSDraggingSource`. A click enters edit mode (NAV-030); a drag starts an `NSDraggingSession` with an `NSPasteboardItem` holding the folder's file URL. Return `[.link, .copy]` from `draggingSession(_:sourceOperationMaskFor:)` and exclude `.move`, so dropping into another folder never moves the current folder by accident (Windows defaults to creating a shortcut here). This is the same gesture as the title-bar proxy icon (NAV-113).
- **Design:** Use the Mac folder icon of the location (custom folder icons included).
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-012 — Chevron subfolder dropdown per segment
- **Windows:** Each separator chevron is a button. Clicking the chevron after a segment opens a dropdown listing that segment's subfolders (folders only, no files), sorted by name, with icons. The subfolder that is part of the current path is shown in **bold** (Windows 7/10; unverified in the WinUI address bar). Hidden folders appear only when "Hidden items" is on. The list scrolls when long. Clicking an item navigates there; the chevron rotates to point down while open (Windows 10). Right after the location icon, the first chevron lists the namespace root (NAV-013). A chevron is shown after the last segment when the current folder has subfolders.
- **Shortcut:** Win: none by default; the arrow keys work inside the open list and Esc closes it. Mac: arrow keys, Return, Esc, and type-select inside the menu (native `NSMenu`).
- **Mac:** Build an `NSMenu` on demand. Enumerate with `FileManager.default.contentsOfDirectory(at:includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey, .localizedNameKey, .isAliasFileKey, .isSymbolicLinkKey], options: showHidden ? [] : [.skipsHiddenFiles])` on a background task, keep directories that are not packages, and include symlinks and aliases to directories. Sort with `localizedStandardCompare` (Finder-like numeric sorting, the equivalent of Windows' logical `StrCmpLogicalW`). Mark the in-path child with a bold `attributedTitle`. Show `NSMenu` with `popUp(positioning:at:in:)` under the chevron. Menu items carry the URL in `representedObject` and a 16 pt icon (`NSWorkspace.shared.icon(forFile:)`, cached). For folders with thousands of subfolders, show the first 1,000 items and then an "All items in Folder…" row that navigates there. Holding ⌘ while choosing opens the folder in a new tab, and middle-clicking an item does the same (NAV-016). Show a "Loading…" placeholder if enumeration takes more than 150 ms; network folders enumerate asynchronously.
- **Design:** A native menu gives vibrancy, scrolling, keyboard support and VoiceOver for free. Replace the chevron with `chevron.down` while the menu is open.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-013 — Root chevron / namespace root dropdown
- **Windows:** The first chevron (right of the location icon) lists top-level namespace items: Home/Quick access, Gallery, OneDrive, This PC, Libraries (if shown), Network, Control Panel, Recycle Bin, the user profile folder and Desktop. When the path overflows (NAV-014), Windows 10 lists the collapsed ancestors at the top of this same dropdown, above a separator.
- **Shortcut:** none.
- **Mac:** An `NSMenu` containing collapsed ancestors (if any), a separator, then: Quick Access, Recents, Gallery (if implemented), This Mac, the Home folder (user name), Desktop, Documents, Downloads, iCloud Drive (if signed in), Applications, Network, Trash, and mounted volumes (`FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])`).
- **Design:** Mirrors the Finder sidebar order so Mac users recognise it.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-014 — Overflow collapse for long paths
- **Windows:** When the segments do not fit, the leftmost ancestors collapse first. Windows 7/10 show a `«` chevron at the left whose dropdown lists the hidden ancestors (plus the namespace root, NAV-013). The Windows 11 WinUI address bar shows an ellipsis (`…`) button whose flyout lists the collapsed nodes; users reported that flyout was initially very short (about 1.5 visible items). The current folder is never collapsed. When the current folder name alone is too long, it is truncated.
- **Shortcut:** none.
- **Mac:** Measure segments with `NSAttributedString.size()` in `layout()`; collapse from the left until the rest fits, keeping at least the last segment. Truncate the last segment with a middle ellipsis (`lineBreakMode = .byTruncatingMiddle`). The overflow button (SF Symbol `ellipsis` or `chevron.left.2`) opens an `NSMenu` of collapsed ancestors in hierarchy order (root first), followed by the root items from NAV-013. Recalculate on window resize and when the toolbar changes (`NSWindow.didResizeNotification`, `viewDidEndLiveResize`).
- **Design:** Keep the menu at a normal height (do not copy the Windows 11 undersized flyout).
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-015 — Click empty area to edit
- **Windows:** Clicking empty space to the right of the last segment (or on the location icon) switches to edit mode with the full path selected. Clicking a segment or chevron navigates instead.
- **Shortcut:** see NAV-030.
- **Mac:** Hit-test in `mouseDown(with:)`: a click outside segment, chevron and overflow frames swaps the breadcrumb for an `NSTextField` in edit mode (NAV-031) and calls `selectText(nil)`. A double-click on a segment label also enters edit mode (the first click navigates, so on the Mac the double-click action is only a convenience).
- **Design:** Use the I-beam cursor over the empty area (`NSCursor.iBeam` via `addCursorRect`) so the affordance is visible.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-016 — Middle-click / Cmd-click on a segment opens a new tab
- **Windows:** Windows 11 opens a folder in a new tab on middle-click. The 2026 File Explorer update extended middle-click to the Address Bar and to folders on the Home page. Ctrl+click on a navigation-pane folder also opens a new tab.
- **Shortcut:** Win: middle-click. Mac: middle-click (`otherMouseUp`, `buttonNumber == 2`), ⌘-click (Safari/Finder convention); ⌥⌘-click opens a new window.
- **Mac:** Handle `otherMouseUp(with:)` and check `event.modifierFlags.contains(.command)` in segment and menu actions (`NSApp.currentEvent`). Open the tab in the background unless ⇧ is held, matching Safari's default ("⌘-click opens a link in a new tab"; ⇧⌘-click brings it to front).
- **Design:** Document it in the tooltip: "⌘-click to open in a new tab".
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-017 — Address bar and segment context menu
- **Windows:** Right-clicking the address bar in breadcrumb mode (a segment or empty space) opens a menu. Windows 10 items: **Copy address**, **Copy address as text**, **Edit address**, **Delete history**. On a segment, "Copy address" applies to that segment's location (unverified for the WinUI address bar). In edit mode the standard text-box menu appears (Undo, Cut, Copy, Paste, Delete, Select All). Windows 11 builds may also show "Open in new tab"/"Open in new window" (unverified).
- **Shortcut:** Win: Shift+F10 / the Menu key with the address bar focused. Mac: ⌃-click, right-click or two-finger click.
- **Mac:** An `NSMenu` built per clicked target: Open in New Tab, Open in New Window, separator, Copy Address, Copy Address as Text, Edit Address, separator, Show in Enclosing Folder (for segments other than the current one), Get Info, separator, Delete Address Bar History. Edit mode uses the field editor's standard menu plus a "Paste and Go" item (NAV-035).
- **Design:** Use Mac title case ("Copy Address as Text") and localise through a String Catalog.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-018 — Copy address / Copy address as text / Copy as path
- **Windows:**
  - *Copy address* puts the location on the clipboard as a shell item. Pasting into Explorer copies the folder itself; pasting into a text field pastes the path.
  - *Copy address as text* puts only the plain path (`C:\Users\me\Documents`).
  - *Copy as path* (context menu for items; since Windows 11 22H2 also **Ctrl+Shift+C**) copies the selected items' full paths in double quotes, one per line for multiple items.
  - In edit mode, Ctrl+C copies the selected path text.
- **Shortcut:** Win: Ctrl+Shift+C (Copy as path). Mac: ⌥⌘C "Copy as Pathname" (Finder). ⇧⌘C is Finder's "Computer", so it goes to This Mac; offer a setting that swaps these two for Windows muscle memory.
- **Mac:** Copy address: `NSPasteboard.general.clearContents()`, then `writeObjects([folderURL as NSURL])`, which writes `public.file-url` and a string representation, plus an explicit `.string` holding the POSIX path. Copy address as text: `.string` only. Copy as path: quoted POSIX paths joined with `\n`; a setting controls whether quotes are added (Windows adds them, Finder does not; default: Windows style with quotes, since this is a Windows clone). With no selection, ⌥⌘C copies the current folder's path. For virtual locations, "Copy address as text" copies the display name ("Trash").
- **Design:** Ties into the app-wide pasteboard model for Cut/Copy/Paste, so the paste result is consistent with ⌘C on the folder itself.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-019 — Drag and drop onto breadcrumb segments
- **Windows:** Files can be dropped onto a breadcrumb segment to move or copy them to that ancestor folder. The feature was removed with the 23H2 WinUI address bar and restored in Insider build 22635.3420 (29 March 2024) and publicly with KB5037853 (29 May 2024). Standard drop rules apply: same volume = move, different volume = copy; Ctrl forces copy, Shift forces move, Alt creates a shortcut. The segment highlights as a drop target, with the usual "Move to X"/"Copy to X" tooltip.
- **Shortcut:** Win: Ctrl (copy), Shift (move), Alt (link). Mac: ⌥ (copy), ⌘ (move), ⌥⌘ (make alias), the Finder conventions; the drag tooltip shows the resulting action.
- **Mac:** Each segment view calls `registerForDraggedTypes([.fileURL])` and implements `draggingEntered/Updated`, returning `.move`/`.copy`/`.link` from `draggingSourceOperationMask`, the modifier state and the result of comparing `URLResourceValues.volumeIdentifier` between source and destination. `performDragOperation` hands off to the shared file-operation engine, which handles conflicts, progress and undo. Spring-loading: hovering over a segment during a drag for `NSSpringLoadingHighlight` time (system spring-loading delay, `UserDefaults` key `com.apple.springing.delay`) navigates to that segment; implement `NSSpringLoadingDestination`. This goes beyond Windows but is expected on the Mac. Hovering a chevron during a drag opens its subfolder menu (drop into a menu item) — P2.
- **Design:** Highlight with a rounded accent-colour fill. Show the badge (+ for copy, curved arrow for alias) through the drag image's operation cursor.
- **Feasibility:** full.
- **Priority:** P0 (drag between locations is a key workflow).

#### NAV-020 — Dragging the location icon or a segment out
- **Windows:** Windows 10 allows dragging the address-bar icon (NAV-011) or a segment to the desktop (creates a shortcut) or to Quick access (pins it). The WinUI address bar may not support this (unverified).
- **Shortcut:** none.
- **Mac:** Segments are `NSDraggingSource`s (same rules as NAV-011: `.link`/`.copy` only). Dropping on the sidebar's Quick Access/Favorites section pins the folder; dropping into a text field (Terminal, editor) inserts the path, because the `public.file-url` also provides a string.
- **Design:** Start a drag only after a 3 pt movement threshold so clicks still navigate.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-021 — Cloud status indicator in the address bar
- **Windows:** Windows 11 23H2+ shows OneDrive sync status and a storage-quota flyout inside the address bar for OneDrive folders.
- **Shortcut:** none.
- **Mac:** For iCloud Drive and File Provider locations, read `URLResourceValues.ubiquitousItemDownloadingStatus`, `.ubiquitousItemIsUploading` and `.ubiquitousItemIsDownloading`, and the domain via `NSFileProviderManager`. There is no public API for iCloud quota; show a link to "Manage iCloud Storage" (`x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings`) instead. Third-party provider quotas are not available.
- **Design:** A small cloud SF Symbol (`icloud`, `icloud.and.arrow.up`) at the trailing end of the address bar; clicking it shows a popover with status.
- **Feasibility:** partial (no quota API).
- **Priority:** P2.

#### NAV-022 — Loading indicator and stop
- **Windows:** Windows 7/10 fill the address bar with a green progress bar while a folder enumerates; Windows 11 23H2 replaced it with an animation in the tab. Navigation is asynchronous: the user can navigate elsewhere while a slow network folder loads.
- **Shortcut:** Win: Esc cancels while the address bar is focused (unverified). Mac: ⌘. and Esc stop loading (Mac standard for cancel).
- **Mac:** Enumerate in a Swift concurrency `Task` per navigation; cancel it on the next navigation or on Stop. Show an indeterminate progress indicator (a spinning `NSProgressIndicator` in the tab, or a thin progress line under the address bar) if loading takes more than 300 ms. While loading, swap the Refresh button for Stop (`xmark`), as Safari does.
- **Design:** Keep items streaming into the list as they arrive (incremental enumeration with `FileManager.enumerator` or `getattrlistbulk` batches) so large folders feel instant.
- **Feasibility:** full.
- **Priority:** P1.

---

### 3. Address bar — edit mode

#### NAV-030 — Entering edit mode
- **Windows:** Ctrl+L and Alt+D select the address bar (edit mode, whole path selected). F4 selects the address bar and opens its dropdown list (Microsoft: "Select the address bar to change the current path"). Clicking empty space (NAV-015), clicking the location icon (NAV-011) or choosing "Edit address" (NAV-017) also enters edit mode. Tab/F6 into the address bar focuses it.
- **Shortcut:** Win: Ctrl+L, Alt+D, F4. Mac: **⌘L** (primary; Safari "Open Location"; modern Finder uses ⌃⌘A for Make Alias, so ⌘L is free), **⇧⌘G** (Finder "Go to Folder", aliased to the same action), **F4** (fn+F4; also opens the history dropdown, NAV-063). ⌥D is not used, because Option+letter types characters (⌥D = "∂") and HIG discourages Option-only key equivalents.
- **Mac:** Actions `focusAddressBar(_:)` and `showAddressHistory(_:)` in the responder chain (Go menu items with key equivalents). Swap in the `NSTextField`, `window.makeFirstResponder(field)`, `field.currentEditor()?.selectAll(nil)`.
- **Design:** In edit mode the field shows a focus ring and the chevron segments disappear, as in Windows.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-031 — Edit-mode text content
- **Windows:** Edit mode shows the parsing path of the current location (`C:\Users\me\Documents`), or the display name for virtual folders ("This PC", "Recycle Bin", "Network", "Quick access"/"Home", "Control Panel\All Control Panel Items"). The text is fully selected.
- **Shortcut:** none.
- **Mac:** Show the POSIX path (`/Users/me/Documents`) for file-system locations and the localised display name for virtual ones ("This Mac", "Trash", "Network", "Quick Access", "Recents", "iCloud Drive"). Search results show the query URI (NAV-050). An optional setting abbreviates the home folder as `~` (off by default for Windows parity).
- **Design:** Use a monospaced-digit system font. Do not use full monospace: Windows uses the UI font.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-032 — Commit, cancel and alternate commits
- **Windows:** Enter navigates, or opens/launches (NAV-046/047/048). The Windows 10 "Go to" arrow button (→) replaces the Refresh button while editing. Esc restores the breadcrumb and the original path; if the dropdown is open, the first Esc closes it and the second restores the path. Clicking elsewhere (focus loss) also reverts. After a failed navigation (NAV-052) the typed text remains in edit mode so it can be corrected.
- **Shortcut:** Win: Enter, Esc. Mac: Return = go; Esc = cancel; **⌘Return** = open in new tab (Safari convention); **⌥⌘Return** = open in new window; **⌥Return** = when the path is a file, reveal and select it in its folder instead of opening it.
- **Mac:** Handle `control(_:textView:doCommandBy:)` for `insertNewline:`, `cancelOperation:`, and `insertNewlineIgnoringFieldEditor:` (⌥Return); read modifier flags from `NSApp.currentEvent`. Revert on `controlTextDidEndEditing` if the end reason was not a commit. Show a trailing "Go" button (`arrow.right`) while editing (Windows 10 parity) that commits on click.
- **Design:** Mac users expect Esc to cancel, which matches Windows.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-033 — Input normalisation
- **Windows:** The address bar tolerates surrounding spaces, forward slashes (`C:/Users`), trailing backslashes and, since the May 2026 quality update, paths wrapped in quotation marks (`"C:\Users\user"`) and paths with doubled backslashes (`C:\\Users\\user`). `file:///C:/Users/...` URLs are accepted.
- **Shortcut:** none.
- **Mac:** Before resolution:
  1. Trim whitespace and newlines (pasted text often ends with `\n`).
  2. Strip one pair of surrounding `"…"`, `'…'`, `“…”` or `„…“` quotes.
  3. Decode `file://` URLs (`URL(string:)?.isFileURL`) and percent-encoding.
  4. Collapse repeated `/` (but not `//` inside `smb://` style schemes).
  5. Unescape shell escapes (`\ ` → space) when the path does not exist as typed but does after unescaping. Paths copied from Terminal have them.
  6. Treat backslashes as separators only for UNC input (NAV-049) or the optional drive-letter mode (NAV-053); `\` is a legal file-name character on macOS.
  7. Expand `~` and `~user` (`NSString.expandingTildeInPath`; `FileManager.default.homeDirectory(forUser:)`).
  8. Remove a trailing `/` except for `/`.
  9. Resolve `.` and `..` logically (`URL.standardized`) without resolving symlinks.
- **Design:** Pasting a path from any source (Terminal, Xcode, Slack, Windows-style quoted copy-as-path) just works.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-034 — Text editing keys in the address field
- **Windows:** Standard edit control: Home/End, Shift+arrows, Ctrl+Left/Right (word jump), Ctrl+Backspace (delete the previous word; in shell autocomplete edits this stops at `\`, unverified), Ctrl+A select all, Ctrl+Z undo, and the Unicode/IME context-menu entries.
- **Shortcut:** Mac: native `NSTextView` field editor bindings: ⌥← / ⌥→ word, ⌘← / ⌘→ line start/end, ⌥⌫ delete word, ⌘⌫ delete to start, ⌘A, ⌘Z.
- **Mac:** Use a custom field editor (`windowWillReturnFieldEditor(_:to:)`) whose word-boundary logic treats `/` as a boundary, so ⌥⌫ deletes one path component at a time (`selectionRange(forProposedRange:granularity:)` override, or a handled `deleteWordBackward:` command in `doCommandBy`).
- **Design:** Keep all standard macOS text services (Look Up, Services, dictation).
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-035 — Paste and Go (enhancement)
- **Windows:** No "Paste and go" in File Explorer; the equivalent is Ctrl+L, Ctrl+V, Enter.
- **Shortcut:** Mac: proposed ⇧⌘V inside the address field is not standard. Offer the context-menu item only, plus a Go menu item "Go to Path in Clipboard" (⌃⌘G proposal, unassigned in Finder; confirm in the plan).
- **Mac:** Read `NSPasteboard.general.string(forType: .string)` or a `public.file-url`, normalise it (NAV-033), then resolve (NAV-051). Enable the item only if the pasteboard holds text or a file URL.
- **Design:** Safari has "Paste and Go" in its address-field context menu; Mac users will recognise it.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-036 — Optional "always show text path" mode
- **Windows:** There is no setting; users keep asking for one (forum workarounds). Windows only offers the full path in the title bar (NAV-110).
- **Shortcut:** none.
- **Mac:** Setting "Address bar style: Breadcrumbs (default) / Text path". In text mode the field always shows the editable path and does not swap views.
- **Design:** In Settings > General.
- **Feasibility:** full.
- **Priority:** P2.

---

### 4. Address bar — what can be typed (input resolution)

#### NAV-040 — Absolute paths
- **Windows:** `C:\Users`, `D:`, `C:` (goes to the drive root; strictly, the last directory used on that drive), `\\server\share` (NAV-049), `\\?\C:\…` long-path prefix.
- **Shortcut:** none.
- **Mac:** Absolute POSIX paths (`/Users/me`, `/Volumes/USB`); `~`; `~user`. Check existence and type with `FileManager.fileExists(atPath:isDirectory:)` plus resource values (`.isDirectoryKey`, `.isPackageKey`, `.isAliasFileKey`).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-041 — Relative paths
- **Windows:** Input is resolved relative to the current folder when it is not absolute: typing `System32` while in `C:\Windows` opens `C:\Windows\System32`; `..` goes up; `..\..` goes up two levels; `.` stays (acts as refresh); `\` goes to the root of the current drive; `sub\deeper` works.
- **Shortcut:** none.
- **Mac:** `URL(fileURLWithPath: input, relativeTo: currentFolderURL).standardized`. `/` means the file-system root, not the root of the current volume. Add `./` and `../` forms. From a virtual location (This Mac, Trash), relative input resolves against the Home folder, which is Terminal's behaviour and a reasonable default. Also resolve a bare child name by its **localised** name ("Programme" typed inside `/` finds `/Applications`) if no literal match exists.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-042 — Environment variables
- **Windows:** `%VAR%` tokens are expanded before navigation: `%USERPROFILE%`, `%HOMEPATH%`, `%APPDATA%`, `%LOCALAPPDATA%`, `%TEMP%`/`%TMP%`, `%WINDIR%`/`%SYSTEMROOT%`, `%PROGRAMFILES%`, `%PROGRAMFILES(X86)%`, `%PROGRAMDATA%`, `%PUBLIC%`, `%ONEDRIVE%`, `%USERNAME%`, etc. Unknown variables are left literally, which then leads to "can't find".
- **Shortcut:** none.
- **Mac:** Expand both `%VAR%` (Windows habit) and `$VAR` / `${VAR}` (Unix habit). Sources: `ProcessInfo.processInfo.environment` (the launchd environment of a GUI app), optionally merged with the user's login-shell environment read once in the background (`/bin/zsh -l -i -c 'env -0'` with a timeout), so variables from `.zprofile` work. Windows-name aliases map to Mac equivalents:

  | Windows variable | Mac expansion |
  |---|---|
  | `%USERPROFILE%`, `%HOMEPATH%`, `%HOME%` | `~` (`FileManager.default.homeDirectoryForCurrentUser`) |
  | `%APPDATA%` | `~/Library/Application Support` |
  | `%LOCALAPPDATA%` | `~/Library/Application Support` (option: `~/Library`) |
  | `%TEMP%`, `%TMP%` | `NSTemporaryDirectory()` (per-user `$TMPDIR` under `/var/folders/…`) |
  | `%WINDIR%`, `%SYSTEMROOT%` | `/System` |
  | `%PROGRAMFILES%`, `%PROGRAMFILES(X86)%` | `/Applications` |
  | `%PROGRAMDATA%`, `%ALLUSERSPROFILE%` | `/Library/Application Support` |
  | `%PUBLIC%` | `/Users/Shared` |
  | `%ONEDRIVE%` | the OneDrive File Provider root, if present |
  | `%USERNAME%` | `NSUserName()` |
  | `%COMPUTERNAME%` | `Host.current().localizedName` |

- **Design:** Autosuggest (NAV-060) shows the expansion as a secondary line ("→ /Users/me/Library/Application Support").
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-043 — shell: commands
- **Windows:** `shell:<CanonicalName>` opens a known folder, and works in the address bar, Run and shortcuts. The names come from `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FolderDescriptions\{GUID}\Name`. They are case-insensitive, and some contain spaces (`shell:My Music`, `shell:Common Startup`). `shell:::{CLSID}` opens virtual folders (NAV-044). Sub-paths are allowed (`shell:Downloads\sub`).
- **Shortcut:** none.
- **Mac:** Parse `shell:` (case-insensitive) plus a name up to the first `\` or `/`, look it up in a table, and append the remainder. Proposed mapping (the Mac-specific names are additions):

  | shell: name | Mac target |
  |---|---|
  | `Desktop`, `ThisPCDesktopFolder` | `~/Desktop` |
  | `Downloads` | `~/Downloads` |
  | `Personal`, `Documents`, `DocumentsLibrary` | `~/Documents` |
  | `My Music`, `MusicLibrary` | `~/Music` |
  | `My Pictures`, `PicturesLibrary` | `~/Pictures` |
  | `My Video`, `VideosLibrary` | `~/Movies` |
  | `Profile`, `UsersFilesFolder` | `~` |
  | `UserProfiles` | `/Users` |
  | `Public`, `Common Documents` | `/Users/Shared` |
  | `AppData` | `~/Library/Application Support` |
  | `Local AppData` | `~/Library/Application Support` (see NAV-042) |
  | `Cache`, `InternetCache` | `~/Library/Caches` |
  | `Fonts` | `~/Library/Fonts` (`/Library/Fonts` for `Common Fonts`, a Mac-only name) |
  | `ProgramFiles`, `ProgramFilesX86`, `AppsFolder`, `Common Programs` | `/Applications` |
  | `UserProgramFiles` | `~/Applications` |
  | `Windows` | `/System` |
  | `System`, `SystemX86` | `/System/Library` |
  | `Startup`, `Common Startup` | `~/Library/LaunchAgents` / `/Library/LaunchAgents` (no Login Items folder exists on the Mac; also offer "Open Login Items Settings…") |
  | `SendTo` | MacExplorer's own "Send To" folder (`~/Library/Application Support/MacExplorer/SendTo`) |
  | `Templates` | MacExplorer's "New" templates folder |
  | `Recent` | Recents (virtual) |
  | `RecycleBinFolder` | Trash (virtual; physical `~/.Trash` plus per-volume `.Trashes`) |
  | `MyComputerFolder` | This Mac (virtual) |
  | `NetworkPlacesFolder` | Network (virtual) |
  | `Libraries` | Libraries/Quick Access (see NAV-173) |
  | `Screenshots` | Screenshot location: `defaults read com.apple.screencapture location` (`UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")`), default `~/Desktop` |
  | `Camera Roll`, `SavedPictures` | `~/Pictures` |
  | `OneDrive` | OneDrive File Provider root, if present |
  | `iCloudDrive` (Mac-only) | iCloud Drive root |
  | `Utilities` (Mac-only) | `/Applications/Utilities` (plus `/System/Applications/Utilities`) |
  | `Library` (Mac-only) | `~/Library` |
  | `ControlPanelFolder` | Opens System Settings (NAV-170) |
  | `Favorites`, `Links` | Quick Access (pinned) |
  | `Searches` | Saved searches folder (MacExplorer or `~/Library/Saved Searches`) |
  | `History`, `Cookies`, `Quick Launch`, `PrintersFolder`, `ConnectionsFolder`, `ChangeRemoveProgramsFolder` | not applicable → "can't find" error with a hint |

- **Design:** Autosuggest lists shell: names after the user types `shell:` (completion list).
- **Feasibility:** partial (Windows-only folders have no Mac target).
- **Priority:** P1.

#### NAV-044 — CLSID / ::{GUID} locations
- **Windows:** `shell:::{20D04FE0-3AEA-1069-A2D8-08002B30309D}` or just `::{20D04FE0-3AEA-1069-A2D8-08002B30309D}` opens This PC. Other common ones: Recycle Bin `{645FF040-5081-101B-9F08-00AA002F954E}`, Network `{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}`, Home `{f874310e-b6b7-47dc-bc84-b9e6b38f5903}`, Quick access `{679f85cb-0220-4080-b29b-5540cc05aab6}`, Gallery `{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}`, and the "God Mode" All Tasks folder `{ED7BA470-8E54-465E-825C-99712043E01C}`.
- **Shortcut:** none.
- **Mac:** A static table maps those GUIDs to the Mac virtual locations (This Mac, Trash, Network, Quick Access, Gallery). Other GUIDs produce the "can't find" error.
- **Design:** Power-user feature; not shown in the UI.
- **Feasibility:** partial (only locations with a Mac equivalent).
- **Priority:** P2.

#### NAV-045 — Namespace display names as input
- **Windows:** Typing the display name of a top-level namespace item navigates to it: "This PC", "Recycle Bin", "Control Panel", "Network", "Desktop", "Documents", "Downloads", "Pictures", "Music", "Videos", "Home"/"Quick access", "Gallery", "Libraries", "OneDrive". On localised Windows the localised names work ("Papierkorb", "Dieser PC").
- **Shortcut:** none.
- **Mac:** Case- and diacritic-insensitive match (`compare(_:options: [.caseInsensitive, .diacriticInsensitive])`) against the English names and the current UI language's names of: This Mac, Quick Access, Recents, Gallery, Network, Trash, iCloud Drive, AirDrop (opens the AirDrop window, NAV-076), Applications, Utilities, Desktop, Documents, Downloads, Movies, Music, Pictures, Home, Library, and mounted volume names. Include the Windows synonyms "This PC", "Computer", "Recycle Bin", "Videos" and "Home". A name collision with a child of the current folder is resolved by NAV-051 (the child wins).
- **Design:** Makes Windows-trained users productive immediately.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-046 — Typing a file path opens the file
- **Windows:** Entering a path to a file opens it with its default program (ShellExecute). The Explorer window stays at its current location, and the typed path is added to typed-path history.
- **Shortcut:** Win: Enter. Mac: Return opens; ⌥Return reveals the file and selects it in its folder instead (NAV-032).
- **Mac:** `NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())`. For files with no default app, show the Mac "choose application" flow (NAV-048 fallback). Quarantine and Gatekeeper prompts are handled by the system.
- **Design:** After opening, revert the address bar to breadcrumb mode for the current folder.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-047 — Typing a program name launches it in the current folder
- **Windows:** When the input is not a location, Explorer tries to run it through App Paths and `PATH` lookup, with the current folder as the working directory. `cmd` opens Command Prompt in the current folder and `powershell` opens PowerShell there. `wt` opens Windows Terminal, but in the user's home folder unless the profile sets `startingDirectory` to `.` or the user types `wt -d .`. `notepad`, `calc`, `control`, `mspaint`, `code .` etc. also work. Arguments are allowed (`cmd /k dir`).
- **Shortcut:** none.
- **Mac:** Split input into command and arguments (shell-style tokenisation). Resolution:
  1. Built-in aliases: `cmd`, `powershell`, `pwsh`, `wt`, `terminal`, `term`, `bash`, `zsh`, `sh` → the user's preferred terminal (setting; default Terminal `com.apple.Terminal`, detect iTerm2 `com.googlecode.iterm2`, Ghostty `com.mitchellh.ghostty`, Warp `dev.warp.Warp-Stable`) opened at the current folder with `NSWorkspace.shared.open([folderURL], withApplicationAt: terminalURL, configuration:)`. Unlike Windows, `wt` also opens in the current folder, since that is what users want.
  2. Windows-app aliases: `notepad` → TextEdit, `calc` → Calculator, `control` → System Settings, `taskmgr` → Activity Monitor, `mspaint` → Preview, `explorer` → a new MacExplorer window, `regedit` → not applicable.
  3. An application by name: search `/Applications`, `/System/Applications`, `/System/Applications/Utilities`, `~/Applications` and `/Applications/Utilities` for `<name>.app` (case-insensitive, localised display names included), or run a Spotlight `NSMetadataQuery` with `kMDItemContentType == "com.apple.application-bundle" && kMDItemDisplayName ==[cd] name`. Launch with `NSWorkspace.shared.openApplication(at:configuration:)`, passing the current folder as a document if the app declares it can open folders, and forwarding arguments via `OpenConfiguration.arguments`.
  4. A command-line tool found in `PATH` (login-shell `PATH`, NAV-042): run it inside the preferred terminal. Write a temporary executable `.command` file (`cd -- '<folder>' && <command>`), `chmod 0700`, and open it with Terminal. This avoids Apple Events and their Automation TCC prompt. As an option, GUI-launching CLIs such as `code .` can run detached via `Process` with `currentDirectoryURL` set to the folder.
- **Design:** Show "Run “<cmd>” in Terminal" as the top autosuggest row when the input matches a tool, so users can see what Return will do.
- **Feasibility:** partial (Windows-only programs have no equivalent; CLI commands need a terminal window).
- **Priority:** P1.

#### NAV-048 — Typing URLs
- **Windows:** `http://`/`https://` URLs (and bare `www.` hosts) open in the default browser, and Explorer stays put. `ftp://host` browses the FTP site inside Explorer as a folder (legacy, still present). Other registered protocols (`mailto:`, `ms-settings:`, `search-ms:`) are passed to their handlers.
- **Shortcut:** none.
- **Mac:**
  - `http(s)://` and inputs matching `^www\.` → `NSWorkspace.shared.open(url)`.
  - `smb://`, `afp://`, `nfs://`, `cifs://`, `webdav://`/`davs://` → mount with `NetFSMountURLAsync` (NetFS.framework; `kNAUIOptionKey: kNAUIOptionAllowUI` lets the system show the credentials dialog), then navigate to the returned mount point (NAV-049).
  - `ftp://` → macOS no longer ships an FTP file system; hand the URL to the default handler (`NSWorkspace.shared.open`) and show a note that FTP browsing is not built in. FTP/SFTP browsing belongs to the Network research.
  - `vnc://` → Screen Sharing. `x-apple.systempreferences:` → System Settings. Any other scheme → `NSWorkspace.shared.urlForApplication(toOpen:)`; open it if a handler exists, otherwise show the "can't find" error.
  - `macexplorer://` → internal (NAV-123).
- **Design:** —
- **Feasibility:** partial (in-app FTP folder browsing is out of scope for NAV).
- **Priority:** P1.

#### NAV-049 — UNC paths and network addresses
- **Windows:** `\\server\share\path` opens the share, authenticating if needed. `\\server` (or `\\192.168.1.10`) lists the server's shares. `\\` alone makes autosuggest list network computers. An unreachable server gives "Windows can't find '\\server'. Check the spelling and try again."
- **Shortcut:** Mac: ⌘K "Connect to Server" (Finder) opens a Mac-style connect sheet with history; see the Network research.
- **Mac:** Convert `\\server\share\sub\dir` into `smb://server/share` plus the inner path `sub/dir`, with backslashes converted. If the share is already mounted (compare `volumeURLForRemounting` of mounted volumes), navigate directly; otherwise mount with `NetFSMountURLAsync(url, nil, user, password, openOptions, mountOptions, …)` and navigate to `mountpoint + innerPath`. For `\\server` alone: navigate to a virtual `Network › server` location that lists shares, obtained with `/usr/bin/smbutil view -g //server` (guest) or `smbutil view //user@server` through `Process`, parsing the "Share / Type / Comments" table. Local-network privacy on macOS 15+: `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`_smb._tcp`) in Info.plist for `NWBrowser` discovery. Mounted network volumes need the Network Volumes TCC consent (`NSNetworkVolumesUsageDescription`).
- **Design:** Show a progress sheet "Connecting to “server”…" with Cancel while mounting.
- **Feasibility:** partial (share enumeration relies on smbutil; no SMB change notifications, so refresh relies on polling).
- **Priority:** P1.

#### NAV-050 — search-ms: and app-specific URIs
- **Windows:** `search-ms:query=report&crumb=location:C:\Users\me` opens a search results view scoped to a location. Such URIs appear in history for searches, and saved searches are `.search-ms` files.
- **Shortcut:** none.
- **Mac:** Support `macexplorer://search?query=…&scope=<percent-encoded path>` and accept `search-ms:` with the `query` and `crumb=location:` parameters (location converted as in NAV-049/053). Resolves to `Location.search`, handled by the Search area (`NSMetadataQuery` / Spotlight).
- **Design:** Edit mode on a search-results page shows the `macexplorer://search?...` URI so it can be copied and reused.
- **Feasibility:** partial (Windows query syntax is only partly translatable).
- **Priority:** P2.

#### NAV-051 — Input resolution order
- **Windows:** Microsoft does not document the order; observed behaviour is: environment expansion → absolute path / URL / `shell:` / `::{}` → path relative to the current folder → namespace display names → App Paths / `PATH` programs → error.
- **Shortcut:** none.
- **Mac:** Deterministic pipeline, unit-tested with a table of inputs:
  1. Normalise (NAV-033).
  2. Expand variables (NAV-042).
  3. Scheme URLs (`scheme://` or a known `scheme:`) → NAV-048/050; `shell:` → NAV-043; `::{` → NAV-044; `\\` → NAV-049.
  4. Absolute path (`/`, `~`) → NAV-040. If the path is a file → NAV-046.
  5. Relative path that exists under the current folder → NAV-041.
  6. Virtual/known location names → NAV-045.
  7. Program names → NAV-047.
  8. `www.`/domain-like input with a known TLD → browser.
  9. Error → NAV-052.
- **Design:** The first autosuggest row always previews what Return will do ("Open folder…", "Open with TextEdit", "Run in Terminal", "Open in Safari").
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-052 — "Can't find" error
- **Windows:** Modal message box titled "File Explorer": **"Windows can't find '<input>'. Check the spelling and try again."** with an OK button. After it closes, the address bar stays in edit mode with the input so it can be corrected. The same message appears for unreachable UNC servers.
- **Shortcut:** Return/Esc dismiss.
- **Mac:** A window-modal `NSAlert` sheet (`beginSheetModal(for:)`), style `.warning`. messageText: “MacExplorer can’t find “<input>”.” informativeText: “Check the spelling and try again.” Suggested German: „MacExplorer kann „<input>“ nicht finden.“ / „Überprüfen Sie die Schreibweise und versuchen Sie es erneut.“ When a close match exists (a case-insensitive or Levenshtein ≤ 2 match among siblings), add a "Go to “<suggestion>”" button (enhancement). Keep the field in edit mode with the text selected. Log the failure with `os.Logger` (category "navigation").
- **Design:** A sheet rather than an app-modal alert, because the error belongs to one window.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-053 — Windows-style drive-letter paths (optional)
- **Windows:** Native `C:\…` paths.
- **Shortcut:** none.
- **Mac:** Optional compatibility setting (off by default): `C:\` maps to the boot volume `/`; other letters map to mounted volumes in the order shown in This Mac, or to letters the user assigns (Settings). Backslashes become `/`. Useful when pasting paths from Windows VMs or documentation.
- **Design:** Settings > Advanced > "Interpret Windows drive letters in the address bar".
- **Feasibility:** partial (no stable drive-letter concept on macOS).
- **Priority:** P2.

---

### 5. Autosuggest and typed-path history

#### NAV-060 — AutoSuggest dropdown while typing
- **Windows:** On by default. As you type, a dropdown under the address bar lists (a) the children of the folder typed so far (after `C:\Us`: `C:\Users`) that match the partial last component, and (b) matching entries from typed-path history. Up/Down select an entry (the text updates to it), Enter navigates, and Esc closes the list. Clicking an entry navigates. The May 2026 update fixed the dropdown so it reliably closes after an item is chosen. Middle-clicking an entry opens it in a new tab (2026).
- **Shortcut:** Win: Up/Down, Enter, Esc. Mac: ↑/↓, Return, Esc, ⌘Return (new tab). ⌥↓ opens the list without typing (macOS combo-box convention).
- **Mac:** A borderless child window (`NSPanel`, `.nonactivatingPanel`, `NSVisualEffectView` with `.menu` material) anchored under the field and holding an `NSTableView` of suggestions (icon, name, dimmed full path, and a "History" or "Folder" badge). Key events reach it through `control(_:textView:doCommandBy:)` (`moveUp:`, `moveDown:`, `insertNewline:`, `cancelOperation:`). Suggestions are computed on a background `Task`, debounced by about 80 ms and cancelled on the next keystroke: list the parent directory once, cache it, and filter by case- and diacritic-insensitive prefix; merge history matches, deduplicate and cap at about 12 rows. Show folders before files (Windows also suggests files). Hidden items appear only when "Hidden items" is on or when the typed partial component starts with `.`.
- **Design:** Looks like Safari's address-field suggestions. VoiceOver announces the number of suggestions (`NSAccessibility.post(element:notification: .announcementRequested)`).
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-061 — Inline AutoComplete (Append Completion)
- **Windows:** Off by default. The setting is "Use inline AutoComplete in File Explorer and Run Dialog" (Internet Options > Advanced), stored in `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoComplete` as `Append Completion` = `yes`/`no`. When on, the best match is appended to the typed text as selected text; Right arrow or Enter accepts it.
- **Shortcut:** Win: Right arrow / Enter accepts. Mac: → or Return accepts; typing on replaces the selected completion.
- **Mac:** After each keystroke that inserts characters (not after deletes), if the top suggestion has the typed text as a prefix, append the remainder and select it via the field editor's `setSelectedRange`. Setting: "Complete addresses inline" (default off).
- **Design:** Settings > Address Bar.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-062 — Typed-path history (TypedPaths MRU)
- **Windows:** Paths typed or pasted into the address bar and committed with Enter are stored most-recent-first in `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths` as `url1` … `url25` (maximum 25; the oldest are dropped). Navigation by clicking is not recorded. Re-entering an existing path moves it to the top. The list is shared by all Explorer windows.
- **Shortcut:** none.
- **Mac:** Store up to 25 normalised entries (`[String]`, most recent first) in the app's settings store (UserDefaults suite or a JSON file in `~/Library/Application Support/MacExplorer`), shared by all windows and tabs (`@MainActor` store with change notifications). Record only successful commits of typed or pasted text, including launches and URLs, as Windows does. Store the user's input form (e.g. `%APPDATA%`, `~/x`), and deduplicate case-insensitively by resolved target.
- **Design:** Privacy toggle (NAV-064).
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-063 — History dropdown button and F4
- **Windows:** A down-arrow button at the right end of the address bar opens the typed-path history list; F4 does the same from anywhere in the window. Windows 11's new address bar keeps this dropdown; one 22H2 Q&A thread reports it also showing paths of other open tabs.
- **Shortcut:** Win: F4. Mac: F4 (fn+F4), ⌥↓ in the field, or a click on the trailing `chevron.down` button.
- **Mac:** The same suggestion panel as NAV-060, showing only history entries (plus, as a Mac addition, a "Recent Folders" section from NAV-141) until the user types.
- **Design:** Place the trailing button inside the address capsule.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-064 — Deleting address-bar history and clearing Explorer history
- **Windows:** The address bar's context-menu item "Delete history" clears typed paths. Folder Options > General > Privacy > "Clear File Explorer history" [Clear] clears recent files, frequent folders, jump lists and typed paths. The Windows 8/10 ribbon File menu had "Delete history ▸" with separate entries for recent places and address-bar history (unverified wording). Privacy toggles: "Show recently used files", "Show frequently used folders", "Show files from Office.com".
- **Shortcut:** none.
- **Mac:** "Delete Address Bar History" (context menu); Settings > Privacy > "Clear MacExplorer History…" (confirmation alert: typed paths, recent folders, frequent folders, Dock recent items via `NSDocumentController.shared.clearRecentDocuments(nil)`); per-entry removal in the dropdown with ⌫ or a hover ⓧ (an enhancement; Windows offers no per-entry removal).
- **Design:** The confirmation alert names what will be cleared.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-065 — AutoSuggest on/off setting
- **Windows:** `HKCU\…\Explorer\AutoComplete\AutoSuggest` = `yes` (default) / `no`. Turning it off stops the dropdown; stored history remains.
- **Shortcut:** none.
- **Mac:** Setting "Show suggestions while typing" (default on).
- **Design:** Settings > Address Bar.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-066 — Tab completion in the address field (optional)
- **Windows:** Undocumented. Shell autocomplete only uses Tab to pick suggestions when `SHACF_USETAB` is passed, which is not the default (Raymond Chen). Tab normally moves focus out of the address bar. Whether Explorer's own address bar cycles suggestions with Tab is unverified.
- **Shortcut:** Mac: Tab (only when the setting is on and a suggestion list is open).
- **Mac:** Setting "Tab completes paths like Terminal" (default off): completes the longest common prefix and a second Tab cycles through candidates. When off, Tab keeps normal key-view behaviour (NAV-092).
- **Design:** Terminal users will appreciate it; the default keeps Windows parity.
- **Feasibility:** full.
- **Priority:** P2.

---

### 6. Navigation buttons and menus

#### NAV-070 — Back button
- **Windows:** Left-arrow button, leftmost in the header. Goes to the previous location in the tab's history and restores its view state (NAV-081). Disabled when there is no history. Tooltip (Windows 10 wording): "Back to <FolderName> (Alt + Left Arrow)". Also triggered by Alt+Left, Backspace (in the item list or navigation pane, not in text fields) and mouse button 4.
- **Shortcut:** Win: Alt+Left, Backspace, mouse XButton1. Mac: **⌘[** (Finder/Safari primary), **⌫** (Delete key, NAV-091), **⌥←** Windows-compatibility alias (only when no text field is first responder), mouse button 4, two-finger swipe right (NAV-101).
- **Mac:** A toolbar item. Use `NSToolbarItemGroup` with back/forward segments, or separate `NSToolbarItem`s like the Windows layout. Action `goBack(_:)` in the tab's `NavigationController`, with `validateUserInterfaceItem` for the enabled state. The history menu is NAV-074.
- **Design:** SF Symbol `chevron.left` (Finder style) or `arrow.left` (Windows style); choose `arrow.left` for Windows likeness in a native toolbar button.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-071 — Forward button
- **Windows:** Right-arrow button next to Back. Tooltip "Forward to <FolderName> (Alt + Right Arrow)". Disabled when there is no forward history.
- **Shortcut:** Win: Alt+Right, mouse XButton2. Mac: **⌘]**, ⌥→ (alias), mouse button 5, two-finger swipe left.
- **Mac:** As NAV-070, with `goForward(_:)`.
- **Design:** `arrow.right`.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-072 — Up button
- **Windows:** Up-arrow button (removed in Vista and 7, where only Alt+Up remained; restored in Windows 8 and kept in Windows 11). Navigates to the parent per NAV-002, adds a history entry, and selects and scrolls to the folder you came from. Tooltip (Windows 10): 'Up to "<Parent>" (Alt + Up Arrow)'. Disabled at the namespace root.
- **Shortcut:** Win: Alt+Up. Mac: **⌘↑** (Finder "Enclosing Folder"), ⌥↑ (alias). ⌃⌘↑ opens the parent in a new window (Finder parity).
- **Mac:** `goUp(_:)`: `navigate(to: parent, selecting: currentLocation)`.
- **Design:** `arrow.up`.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-073 — Refresh
- **Windows:** Refresh button. In Windows 10 it sat at the right end of the address bar and became a "Go to" arrow while editing; Windows 11 moved it left, next to Up. F5 and Ctrl+R refresh, as does "Refresh" in the background context menu (restored to the new Windows 11 context menu in 2026). A refresh re-enumerates, keeps selection and scroll position, and creates no history entry. Tooltip (Windows 10): 'Refresh "<Folder>" (F5)'.
- **Shortcut:** Win: F5, Ctrl+R. Mac: **⌘R** (browser convention; conflicts with Finder's ⌘R "Show Original", which moves to the context menu and ⌥⌘R, to be confirmed in the plan), F5 (fn+F5).
- **Mac:** Re-enumerate the current location, call `URL.removeAllCachedResourceValues()` on cached URLs, regenerate thumbnails lazily and keep the selection by file resource identifier. Live updates normally come from FSEvents (`FSEventStreamCreate` with `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot`), so Refresh matters mainly for network volumes (SMB does not report remote changes through FSEvents), FUSE/File Provider edge cases and stale metadata.
- **Design:** `arrow.clockwise`; it turns into Stop (`xmark`) while loading (NAV-022). Put "Refresh" in the View menu (like Safari's "Reload Page") and in the background context menu.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-074 — Recent locations list (history menu)
- **Windows:** Windows 7–10 have a small "Recent locations" down-arrow right of Forward. Its list is the tab's travel log: forward entries above, the current one marked with a check, back entries below (a bounded list of about 10 entries, count unverified). Windows 11 removed the arrow; users report the click-and-hold list on Back was gone after the November 2023 update, and a forum answer says right-clicking Back shows the path chain rather than true branch history (unverified).
- **Shortcut:** none.
- **Mac:** Provide all three native Mac gestures: click-and-hold (about 0.5 s) or right-click on Back shows the back list (most recent first), the same on Forward shows the forward list, and an optional toolbar item "Recent Locations" (`chevron.down`, Windows 10 style) shows the combined list with the current entry checked (`NSControl.StateValue.on`). Build the menus from history entries (icon + display name, full path as `toolTip`). Choosing an entry jumps directly and moves the history cursor without truncating. ⌘-choosing opens that entry in a new tab.
- **Design:** Safari and Finder use click-and-hold; Windows 10 users get the explicit chevron via Customize Toolbar.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-075 — Button states and tooltips
- **Windows:** Buttons are disabled when their action is not possible; tooltips name the destination and the shortcut (Windows 10 wording in NAV-070–073).
- **Shortcut:** —
- **Mac:** `toolTip` updated on every navigation, localised, for example "Back to Downloads (⌘[)", "Forward to Documents (⌘])", "Up to “me” (⌘↑)", "Refresh “Downloads” (⌘R)". German: "Zurück zu „Downloads“ (⌘[)", "Vorwärts zu „Dokumente“ (⌘])", "Nach oben zu „me“ (⌘↑)", "„Downloads“ aktualisieren (⌘R)". Enabled state via `NSToolbarItemValidation`. Give every button an `accessibilityLabel` ("Back") and `accessibilityHelp` (the destination).
- **Design:** Toolbar "Customize Toolbar…" supports Icon/Text modes; labels are Back, Forward, Up, Refresh, Recent Locations, Address, Search.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-076 — Go menu (Mac menu bar)
- **Windows:** No menu bar. The equivalent functions are spread over the navigation pane, `shell:` commands and shortcuts.
- **Shortcut:** Mac (Finder-compatible key equivalents):

  | Item | Shortcut |
  |---|---|
  | Back | ⌘[ |
  | Forward | ⌘] |
  | Enclosing Folder | ⌘↑ |
  | Quick Access / Home page | proposal ⌥⇧⌘H — confirm no conflict; do NOT use ⇧⌘Q (Log Out) or ⌥⌘H (Hide Others) |
  | Recents | ⇧⌘F |
  | Documents | ⇧⌘O |
  | Desktop | ⇧⌘D |
  | Downloads | ⌥⌘L |
  | Home | ⇧⌘H |
  | This Mac (Computer) | ⇧⌘C |
  | AirDrop | ⇧⌘R (opens the system AirDrop window via `NSSharingService(named: .sendViaAirDrop)`; no public API exists for an AirDrop browsing view) |
  | Network | ⇧⌘K |
  | iCloud Drive | ⇧⌘I |
  | Applications | ⇧⌘A |
  | Utilities | ⇧⌘U |
  | Recent Folders ▸ | — (NAV-141) |
  | Go to Address… | ⌘L / ⇧⌘G |
  | Connect to Server… | ⌘K |

- **Mac:** Standard `NSMenu` in the main menu, with actions sent through the responder chain to the key window's active tab.
- **Design:** Finder users keep their habits; Windows users get discoverable menus.
- **Feasibility:** full (AirDrop is partial).
- **Priority:** P0.

#### NAV-077 — Open in Terminal for the current folder
- **Windows:** Windows 11: "Open in Terminal" in the folder-background context menu. Windows 8/10 ribbon File menu: "Open command prompt" / "Open Windows PowerShell ▸ (as administrator)" for the current folder. Typing `cmd`/`powershell` in the address bar (NAV-047).
- **Shortcut:** none by default. Mac: proposed ⌃⌥⌘T (configurable).
- **Mac:** `NSWorkspace.shared.open([currentFolderURL], withApplicationAt: preferredTerminalURL, configuration: .init())`. File menu: "Open in Terminal". An "as administrator" variant is not applicable (point users to `sudo`).
- **Design:** File menu and background context menu.
- **Feasibility:** full.
- **Priority:** P1.

---

### 7. Navigation history model

#### NAV-080 — Per-tab navigation history semantics
- **Windows:** Each window, and since the 22H2 tabs each tab, has its own travel log. Navigating (segment click, double-click, typing, Up, sidebar click) pushes the current entry onto the back stack and **clears the forward stack**. Back/Forward move the cursor without clearing. Refresh adds no entry, nor does navigating to the location already shown (unverified for all paths; true for Refresh and the current segment). Opening a folder in a new tab starts a fresh history in that tab.
- **Shortcut:** —
- **Mac:** `struct NavigationHistory { var back: [HistoryEntry]; var current: HistoryEntry; var forward: [HistoryEntry] }` with a cap (for example 100 entries per direction; the oldest are dropped). Pure-value logic, fully unit-testable: `push`, `goBack`, `goForward`, `jump(to:)`, `replaceCurrent` (used when the current folder is renamed or moved, NAV-152). Entries compare equal by resolved location identity (NAV-008).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-081 — View-state restoration on Back/Forward/Up
- **Windows:** Going Back or Forward restores the previous folder with the item you entered selected and focused and the scroll position restored. After Up, the child folder you came from is selected and scrolled into view. View mode and sort come from per-folder view settings, not from history.
- **Shortcut:** —
- **Mac:** Each `HistoryEntry` stores `selection` (file resource identifiers), `focusedItem`, `scrollOffset` (`NSClipView.bounds.origin`, relative to the first visible item's identity so it survives changes) and the expanded outline rows if the view supports them. On restore, apply after the first enumeration batch has loaded; if the item no longer exists, select the nearest neighbour by sort position. After Up, select the child the user came from (`scrollRowToVisible` / `scrollToItems(at:scrollPosition: .centeredVertically)`).
- **Design:** Makes keyboard-driven browsing (⌘↓, ⌘[) as smooth as on Windows.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-082 — History entries for search results and virtual locations
- **Windows:** Running a search navigates to a search-results location (a `search-ms:` URI), so Back returns to the folder. Virtual folders (This PC, Recycle Bin, Home, Gallery) are normal history entries.
- **Shortcut:** —
- **Mac:** `Location.search` entries store the query and scope. When returning to them, re-run the query rather than storing results. Typing more characters in the search field replaces the current search entry (`replaceCurrent`) instead of pushing one per keystroke; only the first search from a folder pushes an entry.
- **Design:** Pressing Esc in the search field or clearing it goes back to the scope folder. The Search research decides the exact rule; the history primitive is shown here.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-083 — History on duplicate tab, move tab and restart
- **Windows:** Windows 11 tabs offer "Duplicate tab" and, since 2024, "Move tab to new window" / dragging a tab out. Whether history travels with them is unverified. "Restore previous folder windows at logon" restores locations, not history (unverified).
- **Shortcut:** —
- **Mac:** Design decisions: Duplicate Tab copies the full history (Safari behaviour); moving a tab to another window keeps its history (it is the same tab object). State restoration (`NSWindowRestoration`, `encodeRestorableState(with:)`) persists the history of each tab, capped at 20 entries per direction, as Codable data with bookmarks, so history survives relaunch (NAV-124).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-084 — History entries whose location has disappeared
- **Windows:** Going Back to a deleted folder shows an error ("Location is not available" or "can't find") and stays put (unverified in detail).
- **Shortcut:** —
- **Mac:** On Back/Forward, resolve the entry's bookmark (`URL(resolvingBookmarkData:options: [.withoutUI, .withoutMounting], bookmarkDataIsStale:)`). If the folder moved, navigate to the new path and update the entry. If it is gone, show a brief non-blocking banner under the address bar ("“X” no longer exists.") and move the cursor one step further in the same direction, or stay put if none remains. Unmounted volumes (a network share, for example) offer "Reconnect" (NAV-150).
- **Design:** Avoids a modal alert that blocks rapid Back presses.
- **Feasibility:** full.
- **Priority:** P1.

---

### 8. Keyboard navigation and focus

#### NAV-090 — Keyboard shortcut map (navigation)
- **Windows (from Microsoft Support, File Explorer section):** Alt+D select address bar; Ctrl+L focus address bar; F4 select address bar to change path; Alt+Left / Backspace previous folder; Alt+Right next folder; Alt+Up up one level; F5 refresh; F6 cycle elements; Ctrl+N new window; Ctrl+T new tab; Ctrl+W close tab (closes the window if only one tab); Ctrl+Tab / Ctrl+Shift+Tab next/previous tab; Ctrl+E / Ctrl+F search box; F3 search; Ctrl+Shift+E expand all folders to the selected one in the navigation pane; Home/End top/bottom; Left/Right arrow collapse/expand in the tree; Shift+F10 context menu; Win+E open File Explorer; F11 full screen. Also: Ctrl+R refresh, Ctrl+Shift+C copy as path.
- **Shortcut (Mac mapping):**

  | Action | Windows | Mac primary | Mac alias | Conflict notes |
  |---|---|---|---|---|
  | Edit address | Ctrl+L, Alt+D | ⌘L | ⇧⌘G | none (Finder uses ⌃⌘A for Make Alias) |
  | Address history | F4 | F4 (fn) | ⌥↓ in field | F4 is a media key by default |
  | Back | Alt+Left, Backspace | ⌘[ | ⌫, ⌥← | ⌥← = word-left in text fields, so the alias applies only outside text |
  | Forward | Alt+Right | ⌘] | ⌥→ | as above; in outline views ⌥→ is "expand all", so the alias is off there |
  | Up | Alt+Up | ⌘↑ | ⌥↑ | — |
  | Refresh | F5, Ctrl+R | ⌘R | F5 (fn) | Finder ⌘R = Show Original → moved |
  | Stop loading | (Esc) | ⌘. | Esc | — |
  | Focus cycle | F6 / Shift+F6 | F6 / ⇧F6 (fn) | Tab / ⇧Tab | ⌃F6 is a macOS system shortcut (floating window) — avoid |
  | New window | Ctrl+N | ⌘N | — | — |
  | New tab | Ctrl+T | ⌘T | — | — |
  | Close tab | Ctrl+W | ⌘W | — | — |
  | Next/prev tab | Ctrl+Tab / Ctrl+Shift+Tab | ⌃Tab / ⌃⇧Tab | ⇧⌘] / ⇧⌘[ | — |
  | Expand nav pane to current | Ctrl+Shift+E | ⇧⌘E | — | not used by Finder (verify) |
  | Copy as path | Ctrl+Shift+C | ⌥⌘C | (setting: ⇧⌘C) | ⇧⌘C = Go to Computer in Finder |
  | Open File Explorer | Win+E | configurable global hotkey (suggest ⌥⌘E) | — | global hotkey conflicts are user-specific |
  | Context menu | Shift+F10 / Menu key | ⇧F10 (fn) | ⌃-click | — |
  | Full screen | F11 | ⌃⌘F | fn+F / 🌐F | window area |

- **Mac:** Main-menu key equivalents for the primaries (discoverable, localisable). Aliases through `performKeyEquivalent`/`keyDown` overrides in the content views, checking `window.firstResponder is NSText` so text editing is never broken. Setting "Windows keyboard compatibility" (default on) turns the aliases on or off.
- **Design:** Include a Keyboard Shortcuts help page (Help menu) listing both columns.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-091 — Backspace = Back
- **Windows:** Since Vista, Backspace in the item list or navigation pane goes back (in XP it went up). In text fields it deletes characters. Microsoft's shortcut table lists "Alt+Left arrow / Backspace: Navigate to the previous folder."
- **Shortcut:** Win: Backspace. Mac: ⌫ (the key labelled "delete" is the Windows Backspace).
- **Mac:** In the item list and sidebar, `keyDown` with `keyCode == 51` (kVK_Delete) and no modifiers calls `goBack(_:)`. Forward delete ⌦ (fn+⌫, `kVK_ForwardDelete` 117) = Windows Delete = move to Trash (item-operations area). ⌘⌫ also moves to Trash (Finder habit). Setting "Delete key (⌫) in file list: Go back (Windows) / Move to Trash / Do nothing"; default "Go back".
- **Design:** The setting protects Mac users who expect ⌫ to do nothing.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-092 — F6 / Tab focus cycling
- **Windows:** F6 / Shift+F6 cycle through the main areas. Microsoft's Windows 11 order: Tabs area → Navigation pane → Content pane → Details pane (if shown) → Status bar. Tab moves between elements within the toolbar/app bar, including the Add-tab button and the address/search boxes. Windows 10 also cycles the address bar and search box.
- **Shortcut:** Win: F6, Shift+F6, Tab, Shift+Tab. Mac: F6 / ⇧F6 (fn), Tab / ⇧Tab. With macOS "Keyboard navigation" off (`NSApp.isFullKeyboardAccessEnabled == false`), Tab only visits text fields and lists, which is standard Mac behaviour.
- **Mac:** Regions: tab bar → toolbar buttons → address bar → search field → sidebar → content → preview/details pane → status bar. F6 calls `window.makeFirstResponder(nextRegion.preferredFirstResponder)`; Tab uses a proper `nextKeyView` chain (`window.autorecalculatesKeyViewLoop = false`, set explicitly). Draw a focus ring on the focused region (`focusRingType = .exterior`).
- **Design:** Required for accessibility and for Windows keyboard users.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-093 — Type-ahead find in the item list
- **Windows:** With focus in the item list (any view), typing selects and focuses the first item (in display order) whose name starts with the typed characters, case-insensitively. Characters typed within about one second (unverified; tied to system timing) extend the prefix; after the pause a new search starts. Repeating the same single character cycles through items beginning with it. Space is part of the prefix only while a search is in progress (otherwise Ctrl+Space toggles selection). Folder Options > View > "When typing into list view": **"Select the typed item in the view"** (default) or "Automatically type into the Search Box". The navigation pane tree has type-ahead too.
- **Shortcut:** —
- **Mac:** One shared `TypeSelectEngine` used by all views (details `NSTableView`/`NSOutlineView`, icons/tiles/content `NSCollectionView`, which has no built-in type-select, and the sidebar), so behaviour is identical. Buffer keystrokes (`event.charactersIgnoringModifiers`) and reset after 1.0 s (configurable constant). Match against the displayed name (extension shown or hidden, localised names) with `range(of:options: [.anchored, .caseInsensitive, .diacriticInsensitive])`. For a repeated single character, search from after the focused item and wrap around. Scroll the match into view. Space: if the buffer is empty, Space goes to Quick Look/preview (Mac convention, decided in the preview area); otherwise it is appended. Implement the Windows option "Automatically type into the Search Box" (route the keystroke to the search field and make it first responder). Disable the built-in `NSTableView.allowsTypeSelect` to avoid double handling.
- **Design:** Invisible feature; optionally show the typed prefix briefly in the status bar (P2).
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-094 — Keyboard navigation inside the item list
- **Windows:** Arrow keys move focus/selection; Shift+arrows extend; Ctrl+arrows move focus without selecting (Ctrl+Space toggles); Home/End first/last item; PgUp/PgDn page; Enter opens the selection (folders navigate, files open); Alt+Enter Properties; F2 rename; Ctrl+A select all; in the navigation tree Left collapses or goes to the parent and Right expands or goes to the first child. Numeric keypad `*` expands all under the selected tree node, `+` expands, `-` collapses.
- **Shortcut:** Mac: arrows/⇧-arrows (native); Home/End (fn+←/→ on laptops) → first/last item, not just scroll; Page Up/Down (fn+↑/↓); **Return opens** (Windows) and ⌘↓ opens (Finder); F2 renames (Windows) and a setting maps Return to Rename (Finder). ⌘I Get Info; ⌥⌘I / Alt+Enter mapping per the Properties area.
- **Mac:** Override `keyDown`/`moveUp:`/`moveDown:` etc. in the views. `NSTableView`'s Home/End only scroll by default, so override `scrollToBeginningOfDocument:`/`scrollToEndOfDocument:` to also move the selection (Windows parity). `insertNewline:` → `openSelection(_:)`.
- **Design:** Cross-reference: item-operations and views research own the details; navigation relies on Return and ⌘↓ opening folders in place (with modifiers per NAV-102).
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-095 — Keyboard access to the breadcrumb bar
- **Windows:** The breadcrumb is not keyboard-traversable segment by segment; keyboard users go to edit mode (Alt+D/Ctrl+L/F4). With a screen reader, the WinUI BreadcrumbBar exposes its items.
- **Shortcut:** Mac: with Full Keyboard Access, Tab reaches the address bar; ←/→ move between segments, Space/Return activate, ↓ opens the chevron menu, Return on empty space enters edit mode.
- **Mac:** Make segment views `acceptsFirstResponder` only when `NSApp.isFullKeyboardAccessEnabled` is on, with an `NSAccessibility` role `.button` per segment and `.menuButton` per chevron; the container has `.group` with the label "Address".
- **Design:** An accessibility improvement beyond Windows.
- **Feasibility:** full.
- **Priority:** P1.

---

### 9. Mouse and trackpad navigation

#### NAV-100 — Mouse Back/Forward buttons
- **Windows:** The side buttons XButton1 (Back) and XButton2 (Forward) navigate the window's history anywhere over the window.
- **Shortcut:** Mouse button 4/5.
- **Mac:** `NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp)` scoped to MacExplorer windows, or an `otherMouseUp(with:)` override in the window's content view: `buttonNumber == 3` → Back, `buttonNumber == 4` → Forward, sent to the tab under the cursor. Vendor utilities (Logi Options+, SteerMouse) may instead send ⌘[ / ⌘], which NAV-090 already covers.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-101 — Trackpad and Magic Mouse swipe navigation (Mac-specific)
- **Windows:** Precision-touchpad three-finger swipes are system gestures (task view), not Explorer navigation.
- **Shortcut:** Two-finger swipe (trackpad) / one-finger swipe (Magic Mouse) left/right, per System Settings > Trackpad > More Gestures > "Swipe between pages".
- **Mac:** In the content view's `scrollWheel(with:)`: if `NSEvent.isSwipeTrackingFromScrollEventsEnabled`, `event.phase == .began` and horizontal delta dominates (and the view is not horizontally scrollable at that edge), call `event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: canGoForward ? -1 : 0, max: canGoBack ? 1 : 0) { amount, phase, isComplete, stop in … }` and animate a snapshot slide (Safari-like). Three-finger swipes arrive as `swipe(with:)` (`deltaX` ±1) when the user has configured them for page navigation.
- **Design:** Expected on the Mac; Finder only supports it partially.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-102 — Opening folders: same window, new tab, new window
- **Windows:** Double-click or Enter on a folder navigates in place. Folder Options > General > "Browse folders": "Open each folder in the same window" (default) or "Open each folder in its own window". Ctrl+double-click opens in a new window (with the setting reversed, in the same window). Windows 11: middle-click or Ctrl+click (navigation pane) opens in a new tab; context menu "Open in new tab" / "Open in new window". "Click items as follows": single-click to open (underline on hover or always) vs. double-click (default).
- **Shortcut:** Mac: double-click/Return/⌘↓ → same tab; **⌘-double-click** or ⌘Return/⌘⌥↓ → new tab (Finder: ⌘-double-click opens a new tab when "Open folders in tabs instead of new windows" is on); ⌥⌘-double-click → new window; middle-click → new tab; ⌃⌘↓ → new window.
- **Mac:** Settings for "Browse folders" (same window / own window), "Open folders in new tab by default when ⌘ is held" (on), and "Click items: single/double" (a Windows feature; single-click mode requires hover underline via `NSTrackingArea`). Handle `NSTableView.doubleAction` with `NSApp.currentEvent?.modifierFlags`.
- **Design:** Cross-reference: the Tabs research owns tab creation; this is the navigation entry point.
- **Feasibility:** full.
- **Priority:** P1.

---

### 10. Titles

#### NAV-110 — Window and tab title; "Display the full path in the title bar"
- **Windows:** The tab label (and window title) shows the current folder's display name ("Downloads", "Local Disk (C:)", "This PC"). The option "Display the full path in the title bar" (Folder Options > View > Advanced settings; default off; also under Settings > System > For developers > File Explorer as "Show full path in title bar") shows the full path (`C:\Users\me\Downloads`) in the tab label and title. Virtual folders show their name either way.
- **Shortcut:** —
- **Mac:** `NSWindow.title` = the display name of the active tab's location; with native tabs, each tab's title comes from its window's title (`NSWindowTab.title` / `.attributedTitle` can override). With the setting on, the title is the POSIX path, and a sub-option "Abbreviate home folder with ~" keeps it short. Alternatively put the full path in `NSWindow.subtitle` (macOS 11+) while the title stays the folder name — a Mac-native variant worth offering: "Title shows: Folder name / Full path / Folder name with path as subtitle".
- **Design:** Settings > View.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-111 — Tab tooltip with full path
- **Windows:** Hovering a tab shows a tooltip with the full path (useful when the label is truncated).
- **Shortcut:** —
- **Mac:** `NSWindowTab.toolTip = fullPath` for native tabs, or a tooltip on the custom tab view.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-112 — Window title with tab count
- **Windows:** The taskbar and Alt+Tab show "<Folder> and N more tabs - File Explorer" for multi-tab windows (unverified wording).
- **Shortcut:** —
- **Mac:** Mission Control, the Window menu and ⌘` use `NSWindow.title`; keep it as the active folder. Optionally set the window title in the Window menu to "Downloads (+2 tabs)"; macOS's own Window menu already lists tabs individually for native tabbing, so this is optional.
- **Design:** Do not clutter the visible title bar.
- **Feasibility:** full.
- **Priority:** P2.

#### NAV-113 — Title-bar proxy icon and path menu (Mac-specific)
- **Windows:** No equivalent.
- **Shortcut:** ⌘-click (or right-click) the window title → path menu; drag the proxy icon.
- **Mac:** Set `NSWindow.representedURL = currentFolderURL` (nil for virtual locations). macOS then provides the proxy icon, ⌘-click path popup and drag-out automatically. On macOS 26 the proxy icon appears on hover, depending on the "Show window title icons" accessibility setting. Implement `window(_:shouldPopUpDocumentPathMenu:)` to customise the menu if needed, and `window(_:shouldDragDocumentWith:from:with:)` to restrict the drag to copy/link (NAV-011).
- **Design:** Free native polish that Mac users expect from a file manager.
- **Feasibility:** full.
- **Priority:** P1.

---

### 11. Start location and opening windows

#### NAV-120 — "Open File Explorer to" start location
- **Windows:** Folder Options > General > "Open File Explorer to:" — **Home** (default on Windows 11; "Quick access" on Windows 10), **This PC**, **OneDrive** (personal; since build 22593, only when signed in) and, with a paired Android phone, a mobile-device entry. A hidden registry value can make it open to Downloads. It applies to Win+E, the taskbar icon and new tabs.
- **Shortcut:** —
- **Mac:** Setting "New windows and tabs open: Quick Access (default) / This Mac / Home folder / Desktop / Documents / Downloads / iCloud Drive / Other folder…" (an `NSOpenPanel` for folder choice, stored as a bookmark). A missing folder falls back to Quick Access.
- **Design:** Settings > General, top item, as in Finder's "New Finder windows show:".
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-121 — New window / new tab start locations
- **Windows:** Ctrl+N opens a new window at the **current folder** (unverified for all builds); Ctrl+T and the + button open a new tab at the "Open File Explorer to" location; launching Explorer or Win+E opens a new window at the start location.
- **Shortcut:** Win: Ctrl+N, Ctrl+T, Win+E. Mac: ⌘N, ⌘T, global hotkey (NAV-122).
- **Mac:** ⌘N → new window at the current location (Windows parity; Finder opens the start location instead), with the setting "New window opens: Current folder / Start location". ⌘T → start location (setting: same). Dock icon click with no windows open → new window at the start location (`applicationShouldHandleReopen(_:hasVisibleWindows:)`).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-122 — Global hotkey (Win+E)
- **Windows:** Win+E opens a new File Explorer window from anywhere.
- **Shortcut:** Mac: configurable global hotkey, suggested ⌥⌘E (check for conflicts in the plan), off until the user confirms in onboarding.
- **Mac:** Carbon `RegisterEventHotKey` (still supported; needs no Accessibility or Input Monitoring permission, unlike `NSEvent.addGlobalMonitorForEvents`). The handler activates the app (`NSApp.activate()`) and opens a new window at the start location, or brings the frontmost window forward (setting).
- **Design:** Settings > General > "Global shortcut to open a new window" with a shortcut recorder control.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-123 — External open requests, default folder handler, CLI
- **Windows:** `explorer.exe <path>`, `explorer /select,<file>` (open the parent and select the file), `explorer /e,<path>`, `explorer /root,<path>`, and `explorer shell:Downloads`. Explorer is the system handler for folders, so every "Open folder" or "Show in folder" from other apps lands in it.
- **Shortcut:** —
- **Mac:**
  - Info.plist `CFBundleDocumentTypes` with `LSItemContentTypes = ["public.folder", "public.directory"]`, `CFBundleTypeRole = Viewer` and `LSHandlerRank = Default`, handled in `application(_:open:)` (a new tab or window per setting).
  - An optional "Make MacExplorer the default folder viewer" button that calls `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: .folder)` (macOS 12+; the system may ask the user to confirm).
  - URL scheme `macexplorer://open?path=<enc>&select=<enc>&newWindow=1` (`CFBundleURLTypes`), handled via `application(_:open:)`.
  - A CLI shim `macexplorer` installed by `make install` into `/usr/local/bin`: `macexplorer [path]`, `macexplorer --select <file>`, `macexplorer --new-window`, implemented with `open -b <bundle-id> 'macexplorer://…'`.
  - Taking over "Reveal in Finder" from other apps is NAV-174.
- **Design:** Onboarding explains the Finder-replacement options honestly: the desktop and some system flows stay with Finder.
- **Feasibility:** partial (Finder cannot be fully replaced).
- **Priority:** P1.

#### NAV-124 — Restore previous folder windows at logon
- **Windows:** Folder Options > View > "Restore previous folder windows at logon" (default off). Windows 11 builds reopen the windows (and tabs) that were open at shutdown.
- **Shortcut:** —
- **Mac:** Use native state restoration: set `window.isRestorable = true`, give each window an `NSWindowRestoration` class (`restoreWindow(withIdentifier:state:completionHandler:)`), and encode tabs, locations and history (NAV-083). This respects the system "Reopen windows when logging back in" and "Close windows when quitting an app" settings. The app setting "Reopen folders from last session" is on by default, because Finder behaves that way.
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-125 — Open file location / reveal and select
- **Windows:** "Open file location" in the context menu of search results, Recent/Home items and shortcuts (for shortcuts: the target's folder). It navigates to the parent folder and selects the item. `explorer /select,` does the same.
- **Shortcut:** Win: none by default. Mac: Finder uses ⌘R for "Show in Enclosing Folder" in search results and "Show Original" for aliases. Because ⌘R is Refresh here (NAV-073), use ⌥⌘R, to be confirmed in the plan.
- **Mac:** `navigate(to: .folder(parent), selecting: [item])` in the current tab (⌘ held: new tab).
- **Design:** Context menu item "Open File Location" (Windows wording) or "Show in Enclosing Folder" (Finder wording); choose Windows wording for the clone.
- **Feasibility:** full.
- **Priority:** P1.

---

### 12. Navigation pane synchronisation

#### NAV-130 — Expand navigation pane to current folder
- **Windows:** Folder Options > View > Navigation pane > "Expand to open folder" (default off): when on, the tree always expands to and selects the current folder. When off, the tree background context menu offers "Expand to current folder", and Ctrl+Shift+E does it too. Related options: "Show all folders" (tree shows Desktop-rooted hierarchy), "Show libraries", "Show availability status".
- **Shortcut:** Win: Ctrl+Shift+E. Mac: ⇧⌘E (proposal).
- **Mac:** On navigation (if the option is on) or on the command: compute the ancestor chain, expand it in the sidebar `NSOutlineView` with `expandItem(_:)` from the top down (loading children asynchronously), then `selectRowIndexes` and `scrollRowToVisible`.
- **Design:** The Navigation Pane research owns the pane; this item is the navigation-triggered sync.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-131 — Navigation pane selection sync
- **Windows:** When the current location is a root shown in the pane (Home, This PC, a pinned folder, a drive), that item is highlighted; otherwise nothing is selected unless "Expand to open folder" is on.
- **Shortcut:** —
- **Mac:** After each navigation, find the sidebar item whose location equals the current one (resource identity comparison) and select it without sending an action. Otherwise deselect (or select the nearest expanded ancestor if NAV-130 is on).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

---

### 13. Recent locations and jump lists

#### NAV-140 — Jump list (Dock menu)
- **Windows:** Right-clicking the File Explorer taskbar button shows a jump list: **Pinned** (the Quick access pinned folders) and **Frequent** (frequently used folders), then "File Explorer", "Unpin from taskbar" and "Close window". Items can be pinned to or removed from the list, and dragging a folder onto the taskbar icon pins it. The list honours the privacy settings.
- **Shortcut:** —
- **Mac:** `NSApplicationDelegate.applicationDockMenu(_:)` returns an `NSMenu`: "New Window", "New Tab", separator, "Pinned" header (Quick Access pins), "Frequent" header (top 10 frecency folders, NAV-142), and the open windows (macOS adds those itself). Also call `NSDocumentController.shared.noteNewRecentDocumentURL(folderURL)` on navigation, so the Dock's native "Recent" list and a File > "Open Recent" menu fill automatically; this works because `public.folder` is a declared document type (NAV-123).
- **Design:** The Dock menu is the Mac analogue of the jump list.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-141 — Recent folders
- **Windows:** Recent folders feed Home/Quick access and the jump list. Windows 7 also had a "Recent places" navigation-pane item; `shell:Recent` holds shortcuts to recent items.
- **Shortcut:** —
- **Mac:** Go menu > "Recent Folders ▸": the last 10 distinct folders navigated to, most recent first, plus "Clear Menu" (Finder parity). Stored per user in the app settings store (bookmarks); not recorded when "Show recently used folders" is off (privacy).
- **Design:** Finder has the same submenu, so Mac users know where to look.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-142 — Frequent-folder tracking
- **Windows:** Explorer tracks folder usage (through AutomaticDestinations/jump-list data) and shows "Frequent folders" in Home/Quick access and the jump list. Folder Options: "Show frequently used folders" (default on).
- **Shortcut:** —
- **Mac:** On each navigation into a file-system folder, record `(bookmark, visitCount, lastVisit)` and rank by a frecency score (for example visits × exp(−age/14 days)). Exclude the start location, volume roots and temporary directories (optional). Consumers: Quick Access page (Home research), Dock menu, autosuggest boost (NAV-060).
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

---

### 14. Errors and live location changes

#### NAV-150 — "Location is not available"
- **Windows:** Opening a location on a disconnected drive, missing disc or unreachable network path shows the dialog **"Location is not available"**: "<path> is unavailable. If the location is on this PC, make sure the device or drive is connected or the disc is inserted, and then try again. If the location is on a network, make sure you're connected to the network or Internet, and then try again. If the location still can't be found, it might have been moved or deleted." A variant reads "<path> is not accessible. Access is denied."
- **Shortcut:** —
- **Mac:** An `NSAlert` sheet. Title: “Location is not available”. Text: ““<path>” is unavailable. If the location is on this Mac, make sure the device or drive is connected or the disc is inserted, and then try again. If the location is on a network, make sure you’re connected to the network or internet, and then try again. If the location still can’t be found, it might have been moved or deleted.” Buttons: OK; plus "Reconnect" for a known network volume (remount from its `volumeURLForRemounting`, stored with the bookmark) and "Try Again". Detect through `ENOENT` on a path whose volume is missing, or `URL(resolvingBookmarkData:)` failing with a volume-not-found error.
- **Design:** Keep the original location in history, so Back/Forward still work.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-151 — Access denied and privacy (TCC)
- **Windows:** Entering a folder without NTFS permission (as administrator) shows "You don't currently have permission to access this folder. Click Continue to permanently get access to this folder." with [Continue] (UAC shield) and [Cancel]. After Cancel or failure: "You have been denied permission to access this folder. To gain access to this folder you will need to use the security tab." (with a link to the Security tab).
- **Shortcut:** —
- **Mac:** Two distinct causes:
  1. **POSIX/ACL** (`EACCES`): alert "You don't currently have permission to access “<name>”." with [Get Info] (opens the Sharing & Permissions section of the Properties area) and [OK]. "Continue to permanently get access" corresponds to changing permissions with admin rights, which requires a privileged helper (`SMAppService.daemon` + XPC) and belongs to the Permissions area. Mark it partial.
  2. **TCC privacy** (`EPERM` "Operation not permitted" on protected locations): even non-sandboxed apps trigger consent prompts for Desktop, Documents, Downloads, iCloud Drive, removable volumes and network volumes. Info.plist needs `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription` and `NSNetworkVolumesUsageDescription`. Mail, Messages, Safari data, Time Machine and other users' data need Full Disk Access, which cannot be requested programmatically. Onboarding explains it and opens `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`. Detect Full Disk Access heuristically by attempting to read a protected path (for example `~/Library/Safari/Bookmarks.plist` or `/Library/Application Support/com.apple.TCC/TCC.db`). For a denied location, the alert offers [Open Privacy Settings]. Never prompt during background prefetch (chevron menus, autosuggest, frequent-folder refresh): skip TCC-protected paths there and access them only on explicit navigation.
- **Design:** Show an in-content placeholder ("MacExplorer needs permission to show this folder" + button) instead of an empty list.
- **Feasibility:** partial (admin elevation needs a helper; Full Disk Access requires a manual user step).
- **Priority:** P0.

#### NAV-152 — Current folder deleted, renamed or moved externally
- **Windows:** Explorer watches the open folder (SHChangeNotify / ReadDirectoryChangesW). If it is renamed or moved elsewhere, the window follows it: address bar and title update. If it is deleted, the window navigates to the parent folder (older Windows versions closed the window; unverified for all builds).
- **Shortcut:** —
- **Mac:** For the current folder of every tab, open `open(path, O_EVTONLY)` and create `DispatchSource.makeFileSystemObjectSource(fileDescriptor:eventMask: [.rename, .delete, .revoke], queue:)`. On `.rename`: call `fcntl(fd, F_GETPATH)` to get the new path, then update the location, breadcrumb, title and history (`replaceCurrent`). On `.delete`/`.revoke`: walk up to the nearest existing ancestor and navigate there with `replaceCurrent` semantics, and show a banner "“X” was deleted." FSEvents with `kFSEventStreamCreateFlagWatchRoot` (`kFSEventStreamEventFlagRootChanged`) serves as a backup. `O_EVTONLY` descriptors do not block volume unmount. Items inside the folder update through the item-list watcher (Views area).
- **Design:** Non-modal; never lose the user's tab.
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-153 — Volume ejected or unmounted while open
- **Windows:** Removing a USB drive or disconnecting a share while it is open sends the Explorer window to This PC (or shows it as unavailable).
- **Shortcut:** —
- **Mac:** Observe `NSWorkspace.shared.notificationCenter` `didUnmountNotification` and `willUnmountNotification` (`userInfo[NSWorkspace.volumeURLUserInfoKey]`), or DiskArbitration `DARegisterDiskDisappearedCallback` for surprise removal. Every tab whose location is on that volume navigates to This Mac with `replaceCurrent`, and history entries for the volume stay, so Back can offer "Reconnect" (NAV-150). On `willUnmount`, release every open descriptor, enumerator and Quick Look/thumbnail request on that volume. Otherwise the eject fails with "The disk “X” wasn't ejected because one or more programs may be using it."
- **Design:** —
- **Feasibility:** full.
- **Priority:** P0.

#### NAV-154 — Slow or unreachable locations (async navigation)
- **Windows:** Navigation to slow network paths is asynchronous. The UI stays responsive, the loading animation shows, and the user can go elsewhere; the 2026 performance work reduced freezes during navigation.
- **Shortcut:** Mac: ⌘. / Esc to stop.
- **Mac:** Never touch the file system on the main actor. Resolve and stat on a background executor with a timeout (for example 10 s for network volumes, detected via `URLResourceValues.volumeIsLocal == false`). The address bar and history update immediately (optimistic), content shows a spinner, and on timeout the "Location is not available" flow (NAV-150) runs with [Try Again].
- **Design:** Swift 6 strict concurrency: file-system work lives in an `actor`/`nonisolated` async function; the UI state is `@MainActor`.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-155 — Broken shortcut or alias target
- **Windows:** A `.lnk` whose target is missing shows "Problem with Shortcut": "The item '<name>' that this shortcut refers to has been changed or moved, so this shortcut will no longer work properly. Do you want to delete this shortcut?" [Yes] [No], or searches for the target first ("Windows is searching for <name>…" with [Browse…]).
- **Shortcut:** —
- **Mac:** If alias resolution fails, show an alert (Finder style with Windows semantics): “The alias “<name>” can’t be opened because the original item can’t be found.” Buttons: [Delete Alias] (moves the alias to the Trash), [Fix Alias…] (`NSOpenPanel` to pick a new target, then rewrite with `URL.writeBookmarkData(_:to:)` using `.suitableForBookmarkFile` bookmark data), [OK]. For a broken symlink: "The item “<name>” points to “<target>”, which can't be found."
- **Design:** —
- **Feasibility:** full.
- **Priority:** P1.

---

### 15. Accessibility and localisation

#### NAV-160 — Accessibility of navigation controls
- **Windows:** Narrator reads the address bar, breadcrumb items, buttons (with names and states), the tab list and panes. F6 moves between regions (NAV-092).
- **Shortcut:** —
- **Mac:** VoiceOver: the breadcrumb container has `accessibilityRole(.group)` and label "Address"; each segment is a `.button` with label = display name and `accessibilityHelp` "Path component 3 of 5"; each chevron is `.menuButton` labelled "Subfolders of <name>". The edit field is `.textField` labelled "Address". Back/Forward/Up/Refresh have labels and a help string with the destination. Announce navigation completion ("Downloads, 42 items") with `NSAccessibility.post(element:notification: .announcementRequested, userInfo:)`. Support Reduce Motion (no swipe animation) and Increase Contrast (segment separators).
- **Design:** Test with the Accessibility Inspector; add UI tests that query elements by accessibility identifier.
- **Feasibility:** full.
- **Priority:** P1.

#### NAV-161 — Localisation of navigation strings and localised input
- **Windows:** All navigation strings are localised; virtual-folder names are localised and can be typed in the local language ("Papierkorb", "Dieser PC").
- **Shortcut:** —
- **Mac:** Keep all strings in `Localizable.xcstrings` (String Catalog) with English (the development language and fallback) and German. The UI language follows the system (`Bundle.main.preferredLocalizations`) with English as fallback. Localise virtual names: This Mac / Dieser Mac, Quick Access / Schnellzugriff, Recents / Zuletzt benutzt, Trash / Papierkorb, Network / Netzwerk, Gallery / Galerie, Home / Benutzerordner. Use system-provided folder names via `localizedName` (Desktop/Schreibtisch, Documents/Dokumente), never hard-coded. The input parser accepts English and current-language names (NAV-045) and the Windows English synonyms. Use proper typographic quotes per locale (English “…”, German „…“) via String Catalog variants.
- **Design:** Check label widths for German in breadcrumb, tooltips and menus (German strings run about 30% longer).
- **Feasibility:** full.
- **Priority:** P1.

---

### 16. Not applicable or partial (Windows-only)

#### NAV-170 — Control Panel and other Windows-only virtual folders
- **Windows:** Control Panel (`Control Panel\All Control Panel Items`), Programs and Features, Network Connections, Printers, "God Mode" and Homegroup are browsable namespace folders.
- **Shortcut:** —
- **Mac:** Map "Control Panel"/`control`/`shell:ControlPanelFolder` to opening System Settings (`NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)`), "Printers" to `x-apple.systempreferences:com.apple.Print-Scan-Settings.extension`, and "Programs and Features" to /Applications (or the app-uninstall research). No in-app browsing.
- **Design:** —
- **Feasibility:** not-applicable (no Mac namespace equivalent; handled by launching System Settings).
- **Priority:** P2.

#### NAV-171 — "Mobile device" start location
- **Windows:** "Open File Explorer to" can target a paired Android phone (Settings > Bluetooth & devices > Mobile devices > "Show mobile device in File Explorer").
- **Shortcut:** —
- **Mac:** There is no public API for browsing iPhone or Android storage (Finder's iPhone integration uses private frameworks; Android needs MTP through a third-party library such as libmtp over USB with IOKit/`IOUSBHost`). Out of scope for NAV; the Devices research can evaluate MTP.
- **Design:** —
- **Feasibility:** not-applicable.
- **Priority:** P2.

#### NAV-172 — Explorer address bar inside common file dialogs
- **Windows:** Open/Save dialogs embed the Explorer address bar, history and breadcrumbs.
- **Shortcut:** —
- **Mac:** `NSOpenPanel`/`NSSavePanel` are system-owned (they run out of process); third-party apps cannot replace them system-wide. MacExplorer's own dialogs (for example "Move to…", "Copy to…") should reuse the breadcrumb and address-bar component.
- **Design:** —
- **Feasibility:** not-applicable (system panels cannot be replaced).
- **Priority:** P2.

#### NAV-173 — Libraries in the path
- **Windows:** Libraries (Documents, Music, Pictures, Videos) aggregate several folders; the path shows `Libraries > Documents` and Up goes to Libraries. They are hidden by default in Windows 11 ("Show libraries" option).
- **Shortcut:** —
- **Mac:** If the Libraries feature is implemented (as virtual aggregated locations, `Location.library(id)`), the breadcrumb shows `Libraries › <Name>`, and entering a member folder switches to its real path. Otherwise `shell:Libraries` falls back to Quick Access.
- **Design:** The Libraries research decides whether to implement it.
- **Feasibility:** partial.
- **Priority:** P2.

#### NAV-174 — Taking over "Reveal in Finder" from other apps
- **Windows:** Explorer is the only shell file manager; `/select` requests always go to it.
- **Shortcut:** —
- **Mac:** Apps call `NSWorkspace.activateFileViewerSelecting(_:)` / `selectFile(_:inFileViewerRootedAtPath:)` or send Apple Events to Finder. The global default `NSFileViewer` (`defaults write -g NSFileViewer -string <MacExplorer bundle id>`) is honoured by NSWorkspace, so Cocoa apps route "Reveal" to the named app. Alternative file managers use it; the behaviour on macOS 26 needs verification. MacExplorer must then handle the reveal Apple Event (`kAEMiscStandards`/`kAEReveal`, via `NSAppleEventManager.shared().setEventHandler`) and `application(_:open:)`, selecting the items. Apps that script Finder directly ("tell application Finder to reveal") still go to Finder. Offer the `NSFileViewer` setting as an opt-in in Settings, with a clear revert button.
- **Design:** Explain the limits honestly in onboarding and documentation.
- **Feasibility:** partial.
- **Priority:** P1.

---

### Sources

- Microsoft Support — Keyboard shortcuts in Windows (File Explorer section): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Microsoft Support — Use a screen reader to explore and navigate File Explorer (F6 regions, Tab, Alt+Left/Right): https://support.microsoft.com/en-us/windows/use-a-screen-reader-to-explore-and-navigate-file-explorer-in-windows-e7d3a548-87dd-459f-a991-9fde3f7ce927
- Microsoft Support — File Explorer in Windows ("Open File Explorer to", Up button, Home): https://support.microsoft.com/en-us/windows/experience/fileexplorer/file-explorer-in-windows
- Windows Insider Blog — Build 22635.3420 (drag and drop between breadcrumbs): https://blogs.windows.com/windows-insider/2024/03/29/announcing-windows-11-insider-preview-build-22635-3420-beta-channel/
- Windows Insider Blog — Improving File Explorer & Context Menu (Aug 2026: address bar input handling, middle-click new tab from the Address Bar and Home): https://blogs.windows.com/windows-insider/2026/08/17/improving-file-explorer-context-menu-faster-simpler-and-more-customizable/
- Windows Insider Blog — Windows quality update: May (2026) (quotes and double backslashes in paths, suggestion dropdown reliability): https://blogs.windows.com/windows-insider/2026/05/29/windows-quality-update-may/
- Windows Insider Blog — Windows quality: an update on the commitment we made in March (July 2026): https://blogs.windows.com/windows-insider/2026/07/31/windows-quality-an-update-on-the-commitment-we-made-in-march/
- Winaero — Windows 11 restores file drag-n-drop onto address bar: https://winaero.com/windows-11-restores-file-drag-n-drop-onto-address-bar-in-file-explorer/
- Winaero — Windows 11 open File Explorer to This PC, OneDrive or Downloads: https://winaero.com/windows-11-open-file-explorer-to-this-pc-or-downloads/
- Winaero — Enable Auto Completion in File Explorer (Append Completion / AutoSuggest registry): https://winaero.com/enable-auto-completion-in-file-explorer-in-windows-10/
- NinjaOne — Enable or disable AutoSuggest in Explorer address bar and Run dialog: https://www.ninjaone.com/blog/how-to-enable-or-disable-autosuggest-in-windows/
- PCWorld — How to move files using Windows Explorer's file paths (KB5037853, drag onto breadcrumbs, Ctrl copies): https://www.pcworld.com/article/2509556/to-copy-files-using-the-path-in-explorer.html
- Microsoft Learn — BreadcrumbBar control (overflow ellipsis flyout, current-item click guidance): https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/breadcrumbbar
- Microsoft Q&A — New explorer layout breadcrumbs path dropdown window too small (three-dot overflow vs. down-arrow history dropdown): https://learn.microsoft.com/en-us/answers/questions/82ddc8e1-3f7c-4939-9ece-22852dc36af0/new-explorer-layout-breadcrumbs-path-dropdown
- Microsoft Q&A — Windows 11 22H2 address bar drop down shows other open tabs: https://learn.microsoft.com/en-us/answers/questions/4095086/windows-11-pro-22h2-explorer-address-bar-drop-down?page=3
- Microsoft Q&A — See previously visited folders in the new Windows 11 File Explorer (click-and-hold Back list removed): https://learn.microsoft.com/en-us/answers/questions/5258163/how-can-i-set-up-favourite-folders-and-see-previou
- Microsoft Q&A — Location is not available (dialog text): https://learn.microsoft.com/en-us/answers/questions/5689303/location-is-not-available-x-d-new-folderdesktop-cu
- Microsoft Q&A — "Windows can't find '\\192.168.4.21'. Check the spelling and try again.": https://learn.microsoft.com/en-us/answers/questions/4185816/windows-cant-find-192-168-4-21-check-the-spelling
- Microsoft Learn — KNOWNFOLDERID reference (known folder default paths): https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid
- The Old New Thing — Why can't you use the Tab key to select items from the auto-complete drop-down? (SHACF_USETAB): https://devblogs.microsoft.com/oldnewthing/20061109-01/?p=29073
- Pureinfotech — How to show full path on File Explorer ("Display the full path in the title bar"): https://pureinfotech.com/show-full-path-file-explorer-windows-10/
- How-To Geek — How to copy file and folder paths on Windows 11 (Ctrl+Shift+C, quoted paths): https://www.howtogeek.com/how-to-copy-file-and-folder-paths-on-windows-11/
- Wikipedia — File Explorer (breadcrumb since Vista, Up button history, tabs Oct 2022, 23H2 XAML header): https://en.wikipedia.org/wiki/File_Explorer
- GitHub microsoft/terminal issue #4647 — typing "wt" in the address bar opens in the home folder, cmd works (search-result summary): https://github.com/microsoft/terminal/issues/4647
- Forensafe — Typed Paths (TypedPaths url1…url25, max 25 entries; search-result summary): https://forensafe.com/blogs/typedpaths.html
- Eleven Forum (search-result summaries only; pages returned 403): shell command list https://www.elevenforum.com/t/list-of-windows-11-shell-commands-for-shell-folder-shortcuts.1080/ ; full path in address bar https://www.elevenforum.com/t/show-full-path-in-file-explorer-address-bar-in-windows-11.11038/ ; full path in title bar https://www.elevenforum.com/t/turn-on-or-off-display-full-path-in-title-bar-of-file-explorer-in-windows-11.3585/
- Windows Insider Blog — Android phone in File Explorer (mobile device option context): https://blogs.windows.com/windows-insider/2024/07/25/ability-to-access-your-android-phone-in-file-explorer-begins-rolling-out-to-windows-insiders/
