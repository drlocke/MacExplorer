# Research: Navigation pane, Home, Gallery, Details pane, Preview pane, Status bar, Properties (PANE)

This document catalogues every feature of Windows File Explorer (Windows 11 24H2/25H2 including the 2026 servicing updates up to KB5124010 / builds 26100.9550 and 26200.9550, plus the Windows 10 ribbon-era features that are still present) in the following areas: the **navigation pane** (left tree), **Home** (Quick access, Favorites, Recent, Recommended), **Gallery**, the **Details pane**, the **Preview pane**, the **status bar** and pop-up info tips, and the full **Properties** dialog family (files, folders, multiple items, drives, shortcuts, Recycle Bin, This PC, Network, Libraries). For each feature it gives the exact Windows behaviour, the shortcut mapping, a concrete macOS 26+ implementation (Swift 6, AppKit + SwiftUI, non-sandboxed), Mac design adaptation, feasibility and priority. Where a detail could not be verified against a primary source it is marked **(verify)**, so the implementer checks it against a real Windows 11 25H2 machine before hard-coding strings.

**Conventions**

- Shortcut notation: `Ctrl`, `Alt`, `Shift`, `Win` on Windows; `⌘` Command, `⌥` Option, `⌃` Control, `⇧` Shift, `⌫` Delete (backspace), `⌦` Forward Delete on Mac. The general mapping is Ctrl→⌘, Alt→⌥ only where ⌥ does not produce a typed character in a text field; otherwise the Finder equivalent is reused.
- Naming on Mac (recommended, localizable): "This PC" → **This Mac** (de: "Dieser Mac"), "Recycle Bin" → **Trash** (de: "Papierkorb"), "Videos" → **Movies** (the real `~/Movies` folder, displayed with `FileManager.displayName(atPath:)`), "OneDrive" → **iCloud Drive** plus every File Provider domain under `~/Library/CloudStorage`. The Windows terms Home, Gallery, Quick access, Favorites, Recent, Details pane, Preview pane, Properties are kept (German Windows uses "Start", "Katalog", "Schnellzugriff", "Favoriten", "Zuletzt verwendet", "Detailbereich", "Vorschaufenster", "Eigenschaften" **(verify)**; use them for the de localization).
- Windows' Preview pane and Details pane are **mutually exclusive** (only one right-side pane at a time). The Mac design keeps this rule by default and offers an opt-in to stack both.
- "Mac extra" marks something that Windows does not have but that a Mac user expects from Finder's Get Info or sidebar. These items fill gaps where a Windows feature has no macOS equivalent.

---

### Navigation pane: structure and root nodes

#### PANE-001: Navigation pane container
- **Windows:** A resizable tree on the left side of every Explorer window/tab. It can be shown or hidden with *View > Show > Navigation pane* (Windows 11 command bar) or *View tab > Navigation pane > Navigation pane* (Windows 10 ribbon). It is on by default. You resize it by dragging the splitter between the pane and the file list. The width is remembered per user and applies to new windows. There is a minimum width, and the pane collapses item labels with ellipsis. Each tab keeps its own scroll position and expansion state in the tree, and new tabs inherit the current expansion state.
- **Shortcut:** Windows: none by default (F6/Tab moves focus into the pane). Mac: `⌃⌘S` toggles the sidebar (standard AppKit `toggleSidebar:` key equivalent, same as Finder).
- **Mac:** `NSSplitViewController` with `NSSplitViewItem(sidebarWithViewController:)`. Set `canCollapse = true`, `minimumThickness ≈ 150`, `maximumThickness ≈ 480`, and `splitView.autosaveName = "MainSplit"` for width persistence. Store expansion state per tab in the tab model. On macOS 26 the sidebar item automatically gets the Liquid Glass floating sidebar material.
- **Design:** Mac-native source-list sidebar with vibrancy and floating glass, collapsing with the standard sidebar toolbar button. The width persists globally (like Windows) and is restored on launch. The View menu gets "Show/Hide Navigation Pane" (the de wording should say "Navigationsbereich").
- **Feasibility:** full
- **Priority:** P0

#### PANE-002: Root node order, grouping and separators (Windows 11 layout)
- **Windows:** The Windows 11 22H2+ tree top level from top to bottom: **Home**, **Gallery**, the cloud provider node(s) (e.g. "OneDrive - Personal", "OneDrive - <Organization>"), a separator, the **pinned Quick access folders** listed directly at top level with a pin glyph (default: Desktop, Downloads, Documents, Pictures, Music, Videos, then user pins in pin order), a separator, **This PC**, removable drives as their own roots, **Network**, **Linux** (only if WSL is installed), and **Libraries** (only if "Show libraries" is on). Frequent (auto-added) folders do **not** appear in the tree. They are only shown on the Home page. In 22H2 the "Quick access" node itself disappeared from the tree, which caused many user complaints. With "Show all folders" the structure changes (see PANE-013).
- **Shortcut:** n/a
- **Mac:** A tree model with section enums `.home, .gallery, .cloud([CloudRoot]), .pinned([PinnedItem]), .thisMac, .removable([Volume]), .network, .libraries, .trash`. `NSOutlineView` has `style = .sourceList`, and separators are rows with `NSOutlineViewDelegate.outlineView(_:isGroupItem:)` returning false plus a custom separator row view. Pins are stored as bookmark data (`URL.bookmarkData(options: [], includingResourceValuesForKeys: [.nameKey, .volumeURLKey], relativeTo: nil)`; the app is not sandboxed, so security-scoped bookmarks are not needed) so they survive moves and renames.
- **Design:** Keep the Windows order. Separators are thin inset lines (Mac sidebar sections normally use headers; offer both "Windows style (separators)" and "Mac style (section headers: Favorites, Locations, Cloud)" as a preference, defaulting to the Windows order with separators).
- **Feasibility:** full
- **Priority:** P0

#### PANE-003: Home node
- **Windows:** The first root. It opens the Home page (see PANE-040). The default landing page is set by *Folder Options > General > Open File Explorer to: Home | This PC | <OneDrive account>*. Home has no children and no expander. Its context menu has "Open in new tab", "Open in new window" and "Pin to Start". Home can be removed from the tree only through the registry (not a UI option).
- **Shortcut:** Windows: none official (the Alt+Home browser-style shortcut for Home is **(verify)**). Mac: `⌘⇧H` goes to the Home page (Finder uses ⌘⇧H for the user folder; offer a preference "⌘⇧H opens: Home page | Home folder"; the user folder stays reachable through Go > Home Folder `⌥⌘⇧H`).
- **Mac:** A virtual location `explorer://home` handled by the navigation model, not a filesystem URL. The address bar shows "Home" with a house SF Symbol (`house`).
- **Design:** An SF Symbol `house` icon. A preference in Settings > Navigation pane lets the user show or hide the Home node (Windows needs the registry for this; the Mac gets a real toggle).
- **Feasibility:** full
- **Priority:** P0

#### PANE-004: Gallery node
- **Windows:** The second root (Windows 11 22H2 Moment 4, build 22621.2361 and later). It opens the Gallery photo timeline (PANE-057). It has no children. The context menu has "Open in new tab" and "Open in new window". It can be hidden only through the registry.
- **Shortcut:** none (Mac: none by default, assignable; avoid `⌘⇧G`, which is Finder "Go to Folder").
- **Mac:** A virtual location `explorer://gallery`. SF Symbol `photo.on.rectangle.angled`.
- **Design:** Same position. A show/hide toggle in Settings.
- **Feasibility:** full
- **Priority:** P1

#### PANE-005: Cloud provider nodes (OneDrive)
- **Windows:** Each signed-in OneDrive account gets a root node ("OneDrive - Personal", "OneDrive - Contoso"). Other providers that register a Cloud Files sync root (Dropbox, Google Drive, iCloud for Windows) also get root nodes. Nodes expand to the sync root folder tree. Files show availability status icons (cloud outline = online-only, green outline check = locally available, solid green check = always keep on this device, sync arrows = syncing, red X = error). The folder option "Always show availability status" (default on) keeps the Status column/icons visible. The context menu adds "Always keep on this device" and "Free up space", plus OneDrive "View online", "Version history" and "Settings". The address bar in 23H2+ shows the sync status and quota flyout for OneDrive.
- **Shortcut:** none
- **Mac:** iCloud Drive root `~/Library/Mobile Documents/com~apple~CloudDocs`. File Provider domains are the subfolders of `~/Library/CloudStorage` (OneDrive-Personal, GoogleDrive-*, Dropbox, Box). Status comes from `URLResourceValues`: `isUbiquitousItem`, `ubiquitousItemDownloadingStatus` (`.current/.downloaded/.notDownloaded`), `ubiquitousItemIsDownloading`, `ubiquitousItemIsUploading`, `ubiquitousItemIsUploaded`, `ubiquitousItemHasUnresolvedConflicts`, `ubiquitousItemDownloadingError`/`UploadingError`, and `ubiquitousItemIsExcludedFromSync` (macOS 11.3+). Actions: "Download now" = `FileManager.startDownloadingUbiquitousItem(at:)` and "Remove download" (= Free up space) = `FileManager.evictUbiquitousItem(at:)`. Live status comes from `NSMetadataQuery` with `NSMetadataQueryUbiquitousDocumentsScope` for iCloud Drive and from FSEvents for File Provider folders. TCC: first access to a File Provider domain may prompt "…would like to access files managed by <provider>" (File Provider domain consent). "Always keep on this device" (pinning) has no public client API for third-party providers. For iCloud, macOS 15+ Finder has "Keep Downloaded", but there is no public API for it, so it is partial.
- **Design:** One root per provider, using the provider's icon from `NSWorkspace.shared.icon(forFile:)` on the domain folder and its display name (strip the "OneDrive-" prefix to "OneDrive - Personal"). Status glyphs use SF Symbols `icloud`, `checkmark.icloud`, `arrow.triangle.2.circlepath.icloud`, `exclamationmark.icloud`. Quota: not available (hide it).
- **Feasibility:** partial (no pin/"always keep" for third-party providers, no provider quota, no "View online")
- **Priority:** P1

#### PANE-006: Pinned Quick access folders (top-level pins)
- **Windows:** By default Desktop, Downloads, Documents, Pictures, Music and Videos are pinned. Any folder (local, network, cloud, drive root, Recycle Bin, Libraries, This PC) can be pinned through "Pin to Quick access". Pinned items show a pin glyph at the right edge of the row. Order = pin order, changeable by drag. Unpin with "Unpin from Quick access". The same list appears as tiles in the Home page Quick access section. Pinned folders that no longer exist stay listed and show an error when opened ("Location is not available").
- **Shortcut:** none (a Ctrl+Shift+… equivalent does not exist). Mac: context menu, drag, and "File > Pin to Quick access" `⌃⌘T` (Finder's "Add to Sidebar" shortcut, reused).
- **Mac:** Pins are stored as bookmark data in Application Support (`pins.json`: bookmark, custom order, added date). Resolve with `URL(resolvingBookmarkData:bookmarkDataIsStale:)` and refresh stale bookmarks. The defaults are resolved through `FileManager.default.urls(for: .desktopDirectory/.downloadsDirectory/.documentDirectory/.picturesDirectory/.musicDirectory/.moviesDirectory, in: .userDomainMask)`. TCC: Desktop, Documents and Downloads trigger consent prompts unless the app has Full Disk Access (see PANE-169). A missing target is shown dimmed with a warning badge.
- **Design:** Rows with SF Symbol folder icons (`menubar.dock.rectangle` for Desktop, `arrow.down.circle` for Downloads, `doc` for Documents, `photo` for Pictures, `music.note` for Music, `film` for Movies). The pin glyph `pin.fill` shows trailing, dimmed. A Mac user expects the Finder sidebar "Favorites" concept, and this is the same concept.
- **Feasibility:** full
- **Priority:** P0

#### PANE-007: This PC node ("This Mac") with drives
- **Windows:** "This PC" expands to all drives ("Local Disk (C:)", "DVD Drive (D:)", "USB Drive (E:)", mapped network drives "share (\\\\server) (Z:)") and, in Windows 10, also to the user folders 3D Objects, Desktop, Documents, Downloads, Music, Pictures and Videos (removed from the tree in Windows 11 22H2+). Opening This PC shows the groups "Devices and drives" and "Network locations" with capacity bars. Drive labels follow "Label (X:)". The folder option "Show drive letters" (default on) affects them, and "Hide empty drives" (default on in Windows 10+) hides empty card readers and optical drives. Folder Options *Navigation pane > Show This PC* (default on) hides the node.
- **Shortcut:** Windows: `Win+E` can open This PC if it is set as the landing page. Mac: `⌘⇧C` (Finder "Computer").
- **Mac:** The node label is the computer name (`Host.current().localizedName` or `SCDynamicStoreCopyComputerName`), or "This Mac" (preference). Children come from `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .effectiveIconKey], options: [.skipHiddenVolumes])`. The system volume shows as "Macintosh HD" (the Data volume is merged through firmlinks, so show `/`). Mount changes arrive through `NSWorkspace.shared.notificationCenter` (`didMountNotification`, `didUnmountNotification`, `didRenameVolumeNotification`) and DiskArbitration (`DARegisterDiskAppearedCallback`, `DARegisterDiskDisappearedCallback`) for unmounted-but-present media. "Show drive letters" has no macOS equivalent (not applicable). Offer an optional "Show BSD device name (disk3s1)" from `DADiskGetBSDName`. "Hide empty drives" maps to hiding devices without mounted media.
- **Design:** SF Symbol `desktopcomputer` / `laptopcomputer`, chosen from `sysctl hw.model`. Volumes use the system volume icons from `effectiveIcon`. Groups on the This Mac page: "Devices and drives", "Network locations". Ejectable volumes show a trailing eject button (a Finder convention a Mac user expects).
- **Feasibility:** full (drive letters not applicable)
- **Priority:** P0

#### PANE-008: Removable drives as separate root nodes
- **Windows:** USB sticks, SD cards and external disks appear both under This PC **and** as separate top-level nodes below This PC (e.g. "USB Drive (E:)"). They appear and disappear live on insert and remove. The context menu includes "Eject".
- **Shortcut:** Mac: `⌘E` ejects the selected volume (Finder standard).
- **Mac:** Filter the volumes with `volumeIsRemovable == true || volumeIsEjectable == true || volumeIsInternal == false`. Eject through `NSWorkspace.shared.unmountAndEjectDevice(at:)` (throws, so show a Mac-style error "The disk “X” wasn't ejected because one or more programs may be using it."), or `FileManager.default.unmountVolume(at:options: [.allPartitionsAndEjectDisk])` async. TCC: reading contents triggers the "Removable Volumes" consent unless the app has FDA.
- **Design:** Show them as roots under This Mac, with the eject button inline. A preference "Show removable drives at top level" defaults to on (Windows behaviour).
- **Feasibility:** full
- **Priority:** P0

#### PANE-009: Network node
- **Windows:** "Network" expands to discovered computers and devices (SMB/NetBIOS/WSD, media devices, printers). It requires Network discovery ("Network discovery is turned off. Network computers and devices are not visible. Click to change..." yellow info bar). Expanding a computer lists its shares. Folder option *Show Network* (default on). Context menu: "Map network drive...", "Disconnect network drive...", "Open in new window", "Pin to Quick access", "Properties" (opens Network and Sharing Center / Settings > Network & internet).
- **Shortcut:** Mac: `⌘⇧K` (Finder "Network").
- **Mac:** Discovery with `NWBrowser(for: .bonjour(type: "_smb._tcp", domain: nil), using: .tcp)`, plus `_afpovertcp._tcp`, `_nfs._tcp`, `_webdav._tcp`/`_webdavs._tcp`, `_ftp._tcp` (read-only listing), and `_device-info._tcp` for model icons (TXT `model=`). Share enumeration: `smbutil view -g //user@host` via `Process` (guest `-N`). Mount: `NetFSMountURLAsync` (NetFS.framework) with `kNAUIOptionKey: kNAUIOptionAllowUI` so the system shows the auth dialog and Keychain integration. Mounted shares appear under /Volumes and in This Mac > Network locations. TCC and Info.plist: `NSLocalNetworkUsageDescription` and `NSBonjourServices` (array of the service types) are required because macOS 15+ enforces Local Network privacy for all apps. Access to mounted shares triggers the "Network Volumes" consent unless the app has FDA.
- **Design:** SF Symbol `network`. Computers show device-type icons (`macbook`, `pc`, `externaldrive.connected.to.line.below` for NAS). "Connect to Server…" `⌘K` (Finder standard) lives next to "Map network drive…" (both open the same connect sheet with Recent Servers).
- **Feasibility:** full (NetBIOS/WSD discovery not available: SMB via Bonjour only; partial for pure-Windows networks without mDNS. Offer manual "Connect to server")
- **Priority:** P1

#### PANE-010: Linux node (WSL)
- **Windows:** When Windows Subsystem for Linux is installed, a "Linux" root with a penguin icon lists the distributions (`\\wsl.localhost\Ubuntu`). It can be pinned or hidden through the registry.
- **Shortcut:** none
- **Mac:** No equivalent (macOS is already Unix, and the root filesystem `/` is browsable). Optional mapping: a "Linux VMs / Containers" node listing mounted virtiofs/SMB shares from UTM, OrbStack or Docker Desktop if their mount points exist (`~/OrbStack`), found through generic volume enumeration. This is not a real 1:1 mapping.
- **Design:** Omit by default. Add a Settings entry "Show system root (/)" to give power users direct access to `/`, which covers the Linux-like browsing need.
- **Feasibility:** not-applicable (no WSL on macOS; system root access offered instead)
- **Priority:** P2

#### PANE-011: Libraries node
- **Windows:** Hidden by default in Windows 10/11. It is enabled with *Show libraries* (nav pane context menu or Folder Options). It lists the libraries Camera Roll, Documents, Music, Pictures, Saved Pictures and Videos, plus user-created ones. Each library aggregates multiple folders ("Library locations"), and expanding it shows those folders. Context menu: "New > Library", "Pin to Quick access", "Show in navigation pane" (toggle per library), "Properties", "Don't show in navigation pane", "Restore default libraries" (on the Libraries node).
- **Shortcut:** none
- **Mac:** App-level virtual libraries (no OS concept) stored in Application Support `libraries.json` (name, icon, `locations: [bookmark]`, `defaultSaveLocation`, `publicSaveLocation` (not applicable, single-user), `optimizeFor: general|documents|pictures|music|videos`, `showInNavigationPane: Bool`). Contents are the union of location listings (FSEvents on each root). Default libraries: Documents (~/Documents), Music (~/Music), Pictures (~/Pictures), Movies (~/Movies). "Camera Roll"/"Saved Pictures" are not applicable (no such folders by default). The Gallery uses the Pictures library locations as its default collection (PANE-058).
- **Design:** A "Libraries" root with the SF Symbol `books.vertical`. Off by default like Windows, toggled in View > Navigation pane > Show libraries.
- **Feasibility:** full (as an app-level feature)
- **Priority:** P2

#### PANE-012: Recycle Bin node
- **Windows:** Not shown in the tree by default in Windows 11. It appears with "Show all folders" or when pinned ("Pin to Quick access" on the desktop Recycle Bin). Opening it lists deleted items with the columns Name, Original Location, Date Deleted, Size, Item type, Date modified. The context menu has "Empty Recycle Bin" and "Properties". The icon reflects the empty or full state.
- **Shortcut:** Mac: `⌘⇧⌫` Empty Trash (with confirmation), `⌥⌘⇧⌫` without confirmation (Finder standard).
- **Mac:** Aggregate the user Trash `FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)` (`~/.Trash`) and per-volume Trashes `/Volumes/X/.Trashes/<uid>` (`url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false)`). TCC: listing `~/.Trash` requires **Full Disk Access** on current macOS (otherwise EPERM), so onboarding must explain this. Original Location comes from MacExplorer's own trash journal (it records the source path when it trashes through `FileManager.trashItem(at:resultingItemURL:)`) and, for items trashed by Finder, from the "put back" records (`ptbL`/`ptbN`) in `~/.Trash/.DS_Store` (parse the documented reverse-engineered DS_Store buddy-allocator format). Date Deleted = `addedToDirectoryDate` of the item inside `.Trash`. Icon: `NSImage(named: NSImage.trashEmptyName / trashFullName)`.
- **Design:** Label "Trash" (de "Papierkorb"), placed last. Preference "Show Trash in navigation pane" defaults to **on** on Mac (Mac users expect Trash visible; the Dock trash is not in the app). Windows parity mode: off unless "Show all folders" is on.
- **Feasibility:** full (FDA required)
- **Priority:** P1

#### PANE-013: "Show all folders" mode
- **Windows:** A nav pane context-menu toggle and Folder Options setting (default off). When on, the tree becomes a full shell hierarchy: **Desktop** is the root and expands to the user's folder (e.g. "Alex"), OneDrive, This PC, Libraries, Network, Control Panel, Recycle Bin and the folders located on the desktop. Home, Gallery and the pins stay above. It shows hidden folders only if "Show hidden files" is on.
- **Shortcut:** none
- **Mac:** An alternative tree model: Desktop (`~/Desktop`) root → children: user home folder (`FileManager.default.homeDirectoryForCurrentUser`), iCloud Drive, This Mac, Libraries, Network, System Settings (opens the app, since Control Panel maps to System Settings), Trash, plus the desktop subfolders. System Settings node → `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)`.
- **Design:** The toggle lives in the sidebar context menu and in Settings. Control Panel maps to a "System Settings" leaf that launches System Settings.
- **Feasibility:** full (Control Panel partial: it launches System Settings instead of embedding)
- **Priority:** P2

#### PANE-014: Mobile devices node (Android phone via Phone Link / Mobile devices)
- **Windows:** Windows 11 24H2+ with *Settings > Bluetooth & devices > Mobile devices > "Show mobile device in File Explorer"* adds a paired Android 11+ phone (Link to Windows 1.24071+) as a nav pane root with wireless file access (browse, copy, move, rename, delete, drag and drop). MTP-connected phones and cameras (USB) appear under This PC as portable devices.
- **Shortcut:** none
- **Mac:** No public API for wireless Android or iPhone file systems. Partial mapping: **ImageCaptureCore** (`ICDeviceBrowser` with `browsedDeviceTypeMask = [.camera, .local, .remote]`, `ICCameraDevice`, `requestContentsAuthorization`, `requestDownloadFile(_:options:downloadDelegate:didDownloadSelector:contextInfo:)`) gives read-only access to the camera rolls of connected iPhones, iPads, cameras and many Android phones in PTP mode, like Image Capture.app. Android MTP needs a user-space MTP implementation over IOUSBHost (libmtp-like, P2). iPhone app file sharing (Finder's Files tab) is private (MobileDevice.framework), so it is not applicable.
- **Design:** A "Devices" section with phone and camera icons. Items are read-only: offer Import (copy to a folder) and Delete where the device allows it.
- **Feasibility:** partial (photo/camera access only, via ImageCaptureCore)
- **Priority:** P2

#### PANE-015: Classic Windows 10 navigation layout (Quick access node)
- **Windows:** In Windows 10 the tree started with a "Quick access" node (star icon) that expands to pinned folders **plus** up to 10 frequent folders (no pin glyph), followed by OneDrive, This PC (with user folders), Network and optional Libraries. Clicking "Quick access" opened the page "Frequent folders" + "Recent files". Windows 11 still shows this layout if Home is disabled by policy or registry.
- **Shortcut:** none
- **Mac:** The same tree model with a `.quickAccessGroup` section containing pins + frequent folders (PANE-042).
- **Design:** Preference "Navigation pane style: Windows 11 | Windows 10 (Quick access node)". Default: Windows 11.
- **Feasibility:** full
- **Priority:** P2

#### PANE-016: Node icons, overlays and availability status
- **Windows:** Every node uses the shell icon of its target (special icons for known folders, drive-type icons, a BitLocker lock overlay on encrypted drives, a sync overlay for cloud folders, a shared overlay (people) for shared folders in Windows 7). Cloud nodes show availability status next to the name when "Always show availability status" is on (default on).
- **Shortcut:** none
- **Mac:** `URLResourceValues.effectiveIcon` / `NSWorkspace.shared.icon(forFile:)` for real icons, and SF Symbols for known locations (preference "Use colored folder icons | SF Symbols"). Overlays: iCloud status (PANE-005), `lock.fill` for encrypted volumes (`DADiskCopyDescription` → `kDADiskDescriptionMediaEncryptedKey` (verify key availability) or `diskutil apfs list -plist` → `FileVault`/`Encryption`), shared-folder badge when the folder is an SMB share point (`sharing -l` parse).
- **Design:** Sidebar SF Symbols tinted with the accent color, per the macOS HIG default. A preference allows full-color icons (Windows look).
- **Feasibility:** full
- **Priority:** P1

#### PANE-017: Showing and hiding root nodes (Show This PC, Show Network, Home, Gallery)
- **Windows:** Folder Options > View > Navigation pane has the check boxes "Always show availability status", "Expand to open folder", "Show all folders", "Show libraries", "Show network" and "Show This PC" (the last two appeared in recent 24H2/25H2 builds and are also in the empty-area context menu; they share one registry value in some builds **(verify)**). Home and Gallery can be removed only through registry tweaks.
- **Shortcut:** none
- **Mac:** `@AppStorage`/`UserDefaults` booleans per node. The sidebar re-renders on change.
- **Design:** Settings window > "Navigation pane" tab with one check box per root (Home, Gallery, Cloud, Pinned, This Mac, Removable drives at top level, Network, Libraries, Trash, Devices) plus drag-to-reorder of sections (a Mac extra).
- **Feasibility:** full
- **Priority:** P1

### Navigation pane: behaviour, keyboard, drag and drop, context menus

#### PANE-018: Lazy tree expansion and folder-only content
- **Windows:** The tree shows **folders only**. Compressed (zipped) folders also appear as expandable nodes, because Explorer treats .zip as a shell folder **(verify on 25H2)**. It never shows regular files. Children load lazily on expand, and an expander arrow is only shown if the folder has subfolders (determined asynchronously; on network paths it may initially show an arrow that disappears after enumeration). Hidden and system folders follow the "Hidden items" and "Hide protected operating system files" settings. Sorting is by name with natural (numeric-aware) ordering (StrCmpLogicalW) and is not configurable.
- **Shortcut:** none
- **Mac:** `NSOutlineViewDataSource` with lazy `outlineView(_:numberOfChildrenOfItem:)`. Enumerate in the background with `FileManager.default.contentsOfDirectory(at:includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .localizedNameKey], options: [.skipsPackageDescendants])`. Filter directories that are **not packages** (`isPackage` false: .app, .bundle, .photoslibrary are shown as files, per the Mac convention). The has-children probe uses a cheap `getattrlistbulk`/`opendir` loop that stops at the first subdirectory. Sort with `localizedStandardCompare(_:)` (Finder-like natural sort, equivalent to StrCmpLogicalW). Hidden means a dot prefix or `isHidden` (UF_HIDDEN), following the app-wide "Show hidden items" (`⌘⇧.`).
- **Design:** Packages behave as files (a Mac user expects .app not to expand). Option: "Show package contents" in the context menu. Preference "Show archives as folders in navigation pane" (default on for Windows parity) lists .zip archives as expandable nodes through the archive browsing layer (bsdtar listing, owned by the archive feature area).
- **Feasibility:** full
- **Priority:** P0

#### PANE-019: Hover-fading expand chevrons
- **Windows:** Expander chevrons (›/⌄) in the navigation pane are shown when the mouse hovers over the pane or the pane has focus, and fade out otherwise (Windows 7–10 behaviour, which carries over in Windows 11 **(verify)**). With "Expand to open folder" or "Show all folders" Windows 10 kept arrows visible **(verify)**.
- **Shortcut:** none
- **Mac:** A custom `NSOutlineView` subclass: track `NSTrackingArea` mouseEntered/Exited and animate the disclosure button alpha (the `NSOutlineViewDisclosureButtonKey` view from `outlineView(_:viewFor:item:)`/`makeView`). Also show it on keyboard focus.
- **Design:** Preference "Show disclosure triangles: Always | On hover (Windows)". Default "Always" (Mac convention: source lists only hide triangles on group rows).
- **Feasibility:** full
- **Priority:** P2

#### PANE-020: Expand to open folder
- **Windows:** Folder option, **off by default** (`NavPaneExpandToCurrentFolder = 0`). When on, navigating anywhere (address bar, double-click in the file list, Back/Forward) expands the tree to reveal and select the current folder, scrolling it into view. When off, the tree keeps its state and highlights the current folder only if it is already visible (the highlight moves to the matching pin/root when the current folder is a pin). Toggled from the nav pane empty-area context menu or Folder Options.
- **Shortcut:** none (see PANE-021 for a one-shot action)
- **Mac:** On navigation change, compute the path chain from the matching root (a pinned item wins if the path equals a pin, else the cloud root, else This Mac > volume > path components). Expand each ancestor with `expandItem(_:)`, then `selectRowIndexes` + `scrollRowToVisible`. Resolve firmlinks and symlinks with `URL.resolvingSymlinksInPath()` and use `URLResourceValues.volumeURL` to pick the volume root.
- **Design:** A View menu check item "Expand to Open Folder" plus the context-menu toggle. Default off (Windows parity).
- **Feasibility:** full
- **Priority:** P1

#### PANE-021: Expand to current folder (one-shot)
- **Windows:** `Ctrl+Shift+E` expands the tree to reveal the current folder (Microsoft support lists it as "Expand all folders from the tree in the navigation pane"; in practice it reveals the path to the current folder and expands it).
- **Shortcut:** Windows `Ctrl+Shift+E`. Mac `⌘⇧E` (not used by Finder or the system).
- **Mac:** The same reveal routine as PANE-020, plus expand the current folder itself by one level.
- **Design:** View > "Reveal in Navigation Pane" `⌘⇧E`.
- **Feasibility:** full
- **Priority:** P1

#### PANE-022: Keyboard navigation in the tree
- **Windows:** ↑/↓ move selection and **navigate the file list to the selected node immediately** (selection-follows-focus with a short delay). → expands a collapsed node or moves to the first child. ← collapses an expanded node or moves to the parent. Home/End jump to the first/last node. PgUp/PgDn page. Typing letters jumps to the next node starting with those characters (type-ahead). Enter opens (navigates) and Space selects. `Shift+F10` or the Menu key opens the context menu. F2 renames the folder. Delete deletes it (to the Recycle Bin, with confirmation depending on settings). `Ctrl+C/X/V` work on the node (copy, cut, paste into). F6/Tab cycle focus between the address bar, nav pane, file list, etc. `Alt+↑` goes to the parent of the current folder (a file list action).
- **Shortcut:** Mac mapping: arrows and type-ahead are identical. Home/End → `fn←`/`fn→` (and the Home/End keys on full keyboards). Enter → Return (opens; Mac convention would be rename, so offer the preference "Return renames (Finder) | Return opens (Windows)", default **opens**). F2 → F2 (with the fn key), plus Rename in the context menu. Delete → `⌘⌫` (Move to Trash) and `⌦`. Context menu → `⇧F10` supported, and `⌃`-click. Focus cycling: Tab/⇧Tab, and F6 supported.
- **Mac:** `NSOutlineView` subclass overriding `keyDown(with:)` for Return/F2/⌦/F6. Type-ahead is built in (NSTableView type-select via `outlineView(_:typeSelectStringFor:item:)`). Delayed navigation on selection change (≈ 150 ms debounce, matching Windows' select-to-navigate delay) keeps fast arrowing from loading every folder.
- **Design:** The full keyboard is supported. VoiceOver announces "<name>, level N, expanded/collapsed".
- **Feasibility:** full
- **Priority:** P0

#### PANE-023: Numeric keypad expand/collapse (Num *, Num +, Num −)
- **Windows:** With a tree node selected: `Num Lock + *` (numpad asterisk) expands **all** subfolders recursively below the selection, `Num +` expands the selected folder one level, `Num −` collapses it. The keys work only on the numeric keypad. A deep "expand all" can take a long time, and Windows shows a busy cursor.
- **Shortcut:** Mac: keypad `*`, `+`, `−` when a keypad exists (check `event.modifierFlags.contains(.numericPad)`). For keyboards without a keypad, `⌥→` expands all (native NSOutlineView/Finder behaviour: Option-click or Option-Right expands recursively), `→` expands, `←` collapses, and `⌥←` collapses all.
- **Mac:** `outlineView.expandItem(item, expandChildren: true)` performs a synchronous full enumeration and can freeze on deep trees. Implement a custom asynchronous breadth-first expansion with a limit (e.g. 10,000 nodes, then ask "Continue expanding?"), cancellable with Esc, with progress in the status bar.
- **Design:** The "Expand All Subfolders" context-menu item shows the shortcut `⌥→`.
- **Feasibility:** full
- **Priority:** P2

#### PANE-024: Open in new tab / new window from the tree
- **Windows:** Middle-click on a tree node opens it in a new tab (22H2+ tabs; in 2026 middle-click was also extended to the address bar and Home folders). The context menu has "Open in new tab" and "Open in new window". `Ctrl+double-click`/`Ctrl+Enter` opens a new window (Windows 10 behaviour **(verify)**).
- **Shortcut:** Mac: middle-click and `⌘`-click open in a new tab (Finder: ⌘-double-click opens a folder in a new tab). `⌘⌥`-click opens a new window.
- **Mac:** Handle `otherMouseDown` (buttonNumber 2) in the outline view, and check `NSEvent.modifierFlags` on click.
- **Design:** Context menu at the top: "Open in New Tab", "Open in New Window". A new background tab (middle-click) versus a foreground tab (⌘-click) follows the Safari convention (⌘⇧-click foreground).
- **Feasibility:** full
- **Priority:** P0

#### PANE-025: Rename, delete, new folder and clipboard operations on tree nodes
- **Windows:** F2 or "Rename" edits the node label in place (the same validation as the file list: invalid characters `\ / : * ? " < > |` give the tooltip "A file name can't contain any of the following characters: \ / : * ? " < > |"). Delete moves the folder to the Recycle Bin. `Ctrl+X/C/V` act on the node (paste goes **into** the node). Right-drag offers the menu "Copy here / Move here / Create shortcuts here / Cancel". Special nodes (Home, This PC, drives) cannot be renamed, except that drive labels can be renamed with F2 on a drive.
- **Shortcut:** F2, `⌘⌫`, `⌘X/⌘C/⌘V`, plus `⌘⇧N` new folder inside the selected node.
- **Mac:** In-place edit through `NSTextField` in the cell (`editColumn(_:row:with:select:)`). Rename uses `FileManager.moveItem(at:to:)`. macOS forbids only `/` (and `:` shows as `/` in Finder). Keep Windows-style validation optional ("Warn about names incompatible with Windows" in Settings, useful for SMB and cross-platform). Volume rename is covered in PANE-144. Clipboard uses the shared app pasteboard model (ops area).
- **Design:** The same operations as the file list. Rename is blocked for virtual nodes (menu item disabled).
- **Feasibility:** full
- **Priority:** P0

#### PANE-026: Drag and drop onto tree nodes (move/copy/link semantics)
- **Windows:** Dropping files onto a folder node: same drive → **move**, different drive → **copy**. `Shift` forces move, `Ctrl` forces copy, `Alt` (or `Ctrl+Shift`) creates a shortcut. The drag tooltip shows "+ Copy to X", "→ Move to X" or "Create link in X". Dropping onto an executable node opens with it. Dropping onto the Recycle Bin deletes. Dropping onto a drive copies to its root. Right-button drag shows the menu "Copy here / Move here / Create shortcuts here / Cancel" on drop.
- **Shortcut:** Mac modifiers (Finder convention): default same volume = move, other volume = copy; `⌥` = copy, `⌘` = move, `⌥⌘` = make alias. Right-drag has no Mac equivalent. Offer ⌃-drag to show the Windows-style drop menu (Mac extra mapping).
- **Mac:** `NSOutlineView.registerForDraggedTypes([.fileURL, .URL, NSPasteboard.PasteboardType(UTType.item.identifier)])`. In `validateDrop`, compute the operation from `info.draggingSourceOperationMask` and `NSEvent.modifierFlags`, compare volumes with `URLResourceValues.volumeIdentifier`, and call `setDropItem(_:dropChildIndex: NSOutlineViewDropOnItemIndex)`. Show the badge text through `NSDraggingInfo.draggingFormation` and a custom tooltip window, or set `numberOfValidItemsForDrop`. The file operation engine handles collisions.
- **Design:** The drop target row highlights with the Mac drop style. A custom HUD label "Move to Documents" / "Copy to USB" mirrors Windows' drag tooltip (Finder shows only a + badge, so this is an additive improvement).
- **Feasibility:** full
- **Priority:** P0

#### PANE-027: Spring-loaded expansion while dragging (hover to expand)
- **Windows:** Hovering a dragged item over a collapsed tree node for about 1 second expands it. Hovering near the top or bottom edge auto-scrolls the tree.
- **Shortcut:** none. Mac: Space bar springs immediately (Finder convention).
- **Mac:** NSOutlineView auto-expands during drags by default. Tune the delay, and collapse auto-expanded items after the drop with `outlineView(_:shouldCollapseAutoExpandedItemsForDeposited:)` returning true (Windows keeps them expanded **(verify)**; Mac default: collapse). Auto-scroll is built in.
- **Design:** Respect the system "Spring-loading" delay setting (`com.apple.springing.delay` global default).
- **Feasibility:** full
- **Priority:** P1

#### PANE-028: Pin by drag and reorder pins
- **Windows:** Dragging a folder into the pinned area of the tree (between pins) shows "Pin to Quick access" and pins it at that position. Dragging a pin up or down reorders it. Dragging a **file** onto the pinned area is not allowed (files go to Favorites on Home instead). Dropping onto a pin (not between pins) moves or copies into that folder.
- **Shortcut:** none
- **Mac:** In `validateDrop`: if `childIndex != NSOutlineViewDropOnItemIndex` and the parent is the pinned section, the operation is `.link` (pin) for external folders or `.move` (reorder) for internal pins. Use a pasteboard type `com.macexplorer.pin` for internal reorders.
- **Design:** The insertion line indicator is shown between rows (Finder sidebar behaviour, so it is familiar).
- **Feasibility:** full
- **Priority:** P1

#### PANE-029: Context menu, regular folder node
- **Windows (modern menu, 24H2):** Top icon row: Cut, Copy, Rename, Share, Delete. Then "Open in new tab", "Open in new window", "Pin to Quick access" (or "Unpin from Quick access"), "Pin to Start", "Compress to..." (ZIP/7z/TAR, 24H2+), "Copy as path", "Properties", "Open in Terminal", and "Show more options" (`Shift+F10` / Shift+right-click shows the classic menu: Expand/Collapse, Open, Open in new window, Give access to, Restore previous versions, Include in library, Send to, Cut, Copy, Delete, Rename, New > Folder, Properties).
- **Shortcut:** menu `⇧F10` or `⌃`-click. Copy as path: Windows `Ctrl+Shift+C` → Mac `⌥⌘C` (Finder "Copy as Pathname").
- **Mac:** `NSMenu` built by `menu(for:)` in the outline view. The items share the file-list command registry. "Open in Terminal" → `NSWorkspace.shared.open([url], withApplicationAt: terminalURL, configuration:)`. "Pin to Start" → not applicable (alternative: "Add to Dock" is not publicly scriptable, so omit it). "Restore previous versions" → Properties > Previous Versions (PANE-130). "Include in library" → submenu of app libraries.
- **Design:** A single Mac-style menu (no split "Show more options"; Mac menus are not truncated), grouped: Open group / Pin group / Clipboard group / Compress, Share, Copy as Path / Get Info (Properties). The Cut/Copy/Rename/Share/Delete icon row is rendered as the first menu section with SF Symbols, which fits macOS 26 context-menu style (`NSMenuItem` with image).
- **Feasibility:** full (Pin to Start not applicable)
- **Priority:** P0

#### PANE-030: Context menu, pinned folder node
- **Windows:** The same as a folder, but "Unpin from Quick access" replaces "Pin". For a pinned item whose target is missing, the menu offers "Unpin from Quick access" and "Properties". Default pins can be unpinned and re-pinned.
- **Shortcut:** none
- **Mac:** The same builder with `isPinned` state. "Reset default pins" (Mac extra, in the section header menu) restores the six defaults.
- **Design:** Also "Move Up"/"Move Down" as accessible alternatives to drag reordering (VoiceOver users).
- **Feasibility:** full
- **Priority:** P1

#### PANE-031: Context menu, drive node
- **Windows:** "Open in new tab", "Open in new window", "Pin to Quick access", "Pin to Start", "Format...", "Eject" (removable), "Properties", "Open in Terminal", "Show more options" (classic: "Turn on BitLocker"/"Manage BitLocker", "Scan with Microsoft Defender", "Give access to", "Open AutoPlay...", "Restore previous versions", "Copy", "Rename", "Format...", "Eject"). F2 renames the drive label.
- **Shortcut:** Eject: Mac `⌘E`.
- **Mac:** Format → open a sheet that calls `diskutil eraseVolume <fs> <name> <disk>` via `Process` (works for user-mounted external disks without admin in most cases; otherwise it falls back to "Open Disk Utility"). BitLocker → "Encrypt…" for external APFS via `diskutil apfs encryptVolume` (requires a password prompt), or Finder-style "Encrypt 'X'…" (partial). AutoPlay → not applicable. Scan with Defender → not applicable.
- **Design:** Mac terms: "Eject", "Erase…" (Mac name for Format; show "Format…" in Windows-terminology mode **(design decision)**), "Encrypt…", "Get Info". Destructive items go at the bottom.
- **Feasibility:** partial (BitLocker, Defender and AutoPlay not applicable)
- **Priority:** P1

#### PANE-032: Context menu, This PC node
- **Windows:** "Expand"/"Collapse", "Open in new tab", "Open in new window", "Pin to Quick access", "Map network drive...", "Disconnect network drive...", "Add a network location", "Properties" (Windows 11 opens Settings > System > About), and in the classic menu also "Manage" (Computer Management).
- **Shortcut:** none. Mac: "Connect to Server…" `⌘K`.
- **Mac:** Map network drive → the connect sheet (PANE-009) with the option "Reconnect at sign-in" (add a login item through `SMAppService.mainApp` and MacExplorer's own remount list, or instruct the user to add the share to System Settings > Login Items; partial). Disconnect → unmount the network volume. Manage → open Disk Utility / System Information.
- **Design:** The menu with Mac wording. "Map network drive" is kept as an alias label in Windows-terminology mode.
- **Feasibility:** partial (no drive letters; reconnect at login is app-managed)
- **Priority:** P1

#### PANE-033: Context menu, Network node and computers
- **Windows:** Network node: "Open in new tab/window", "Map network drive...", "Disconnect network drive...", "Pin to Quick access", "Properties" (Network and Sharing Center). Computer node: "Open", "Map network drive...", "Pin to Quick access", "Create shortcut", "Properties". Share node: "Map network drive...", "Pin to Quick access", "Always available offline" (Offline Files; not applicable).
- **Shortcut:** none
- **Mac:** As PANE-009. "Properties" on Network → open `x-apple.systempreferences:com.apple.Network-Settings.extension`.
- **Design:** "Connect As…" for a computer (Finder concept: reconnect with other credentials).
- **Feasibility:** partial (Offline Files not applicable)
- **Priority:** P2

#### PANE-034: Context menu, Recycle Bin node
- **Windows:** "Empty Recycle Bin" (confirmation: "Are you sure you want to permanently delete these N items?"), "Pin to Quick access", "Properties" (PANE-162), "Open in new tab/window".
- **Shortcut:** Mac `⌘⇧⌫`
- **Mac:** Empty: enumerate every Trash and `FileManager.removeItem(at:)`, with progress. Locked items (uchg) need their flags cleared first (`chflags(path, 0)`), and root-owned items fall back to authorization through a privileged helper or report an error.
- **Design:** "Empty Trash…" with a Mac confirmation alert ("Are you sure you want to permanently erase the items in the Trash? You can't undo this action.") in Mac terminology mode, and the Windows wording in Windows mode. Localized.
- **Feasibility:** full (FDA)
- **Priority:** P1

#### PANE-035: Context menu, Home, Gallery and cloud nodes
- **Windows:** Home: "Open in new tab", "Open in new window", "Pin to Start". Gallery: "Open in new tab", "Open in new window". OneDrive: plus "OneDrive > Settings / View online / Version history / Manage OneDrive backup", "Always keep on this device", "Free up space", "Pin to Quick access".
- **Shortcut:** none
- **Mac:** Cloud: "Download Now" (startDownloadingUbiquitousItem recursive), "Remove Download" (evictUbiquitousItem), "Open <Provider> App" (`NSWorkspace.urlForApplication(withBundleIdentifier:)` e.g. `com.microsoft.OneDrive`), "Open iCloud Settings" (`x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings`).
- **Design:** Minimal menus. Disabled items are hidden, not greyed, for virtual nodes.
- **Feasibility:** partial (provider-specific commands only as "open the provider app")
- **Priority:** P2

#### PANE-036: Context menu, empty area of the navigation pane
- **Windows:** Right-clicking empty space offers the check items "Show This PC", "Show Network", "Show libraries", "Show all folders" and "Expand to open folder" (the Windows 11 24H2+ set; Windows 10: "Show all folders", "Show libraries", "Expand to open folder" **(verify)**).
- **Shortcut:** none
- **Mac:** `NSOutlineView.menu` for clicks outside rows (check `clickedRow == -1`).
- **Design:** The same items, plus "Navigation Pane Settings…" (opens Settings > Navigation pane).
- **Feasibility:** full
- **Priority:** P1

#### PANE-037: Live updates of the tree
- **Windows:** The tree reflects folder creation, deletion and renames immediately (shell change notifications), plus drive arrival and removal, pin changes from other windows, and network share availability.
- **Shortcut:** F5 refreshes (a file-list action that also refreshes the tree).
- **Mac:** `FSEventStreamCreate` with `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot` on expanded folders (coalesced, latency 0.1 s). `DispatchSource.makeFileSystemObjectSource(fileDescriptor:eventMask: [.write, .rename, .delete], queue:)` for immediate small-scope updates. Volume notifications as in PANE-007. Pins sync across windows through a shared `@Observable` store. Network volumes do not deliver FSEvents from remote changes, so use polling (every 5–10 s while visible) for SMB.
- **Design:** Updates are animated with `NSTableView.AnimationOptions.effectFade`. Selection and expansion are preserved across updates.
- **Feasibility:** full (network changes by polling)
- **Priority:** P0

#### PANE-038: Focus cycling, accessibility and tooltips of the navigation pane
- **Windows:** F6/Tab cycles focus between the address bar, search, command bar, nav pane, file list and details/preview pane. Narrator reads "tree item, <name>, expanded, level 2". A hover tooltip on truncated names shows the full name, and for drives shows "Space free: X, Total size: Y" **(verify)**.
- **Shortcut:** F6/Tab. Mac: Tab/⇧Tab (Full Keyboard Access) and F6.
- **Mac:** `NSWindow.recalculateKeyViewLoop` / explicit `nextKeyView` chain. NSOutlineView supplies AX roles (outline, row, disclosure) automatically. Set `setAccessibilityLabel` for virtual nodes. Tooltips come from `outlineView(_:toolTipFor:rect:tableColumn:item:mouseLocation:)`.
- **Design:** Full VoiceOver support. Tooltips for truncated labels (a Mac expansion tooltip already exists: `NSTableView` expansion tool tips `allowsExpansionToolTips = true`).
- **Feasibility:** full
- **Priority:** P1

#### PANE-039: Navigation pane nodes as drag sources
- **Windows:** Tree nodes can be dragged out: dragging a folder node into the file list or another window moves or copies the folder (the same modifiers as PANE-026). Dragging it to the desktop or another app passes the folder path, and dragging a drive node creates a shortcut to the drive. Virtual nodes (Home, Gallery, This PC, Network) create shortcuts when dropped on the desktop, and otherwise the drag is refused.
- **Shortcut:** Mac modifiers as in PANE-026 (`⌥` copy, `⌘` move, `⌥⌘` alias).
- **Mac:** `outlineView(_:pasteboardWriterForItem:)` returns `url as NSURL` for real folders and volumes (NSURL conforms to `NSPasteboardWriting`), and nil for virtual nodes (or a `.webloc`-style promise for virtual locations as a P2 extra). The drag image is the node icon and label (`draggingImageComponents`). Dragging a pinned node out of the sidebar onto empty space does **not** unpin it (the Finder sidebar removes items dragged out; Windows does not, so follow Windows).
- **Design:** A standard drag image. The drop badge is shown by the destination.
- **Feasibility:** full
- **Priority:** P1

### Home page and Quick access

#### PANE-040: Home page layout and collapsible sections
- **Windows:** Home (called "Quick access" until Windows 11 build 22593 / 22H2) is a WinUI page with stacked, collapsible sections, from top to bottom: **Recommended** (only when enabled, and then it takes the place of Quick access at the top), **Quick access** (folder tiles), **Favorites** (pinned files), **Recent** (recent files list) and, with Microsoft/Entra accounts, **Shared** (files shared with you). Each section header has a chevron to collapse it. Since the 2026 updates (KB5124010, builds 26100/26200.9539+), Home **remembers the expanded or collapsed state of every section**. The section order is fixed (it cannot be reordered). The command bar on Home offers New (disabled), Cut/Copy/Paste/Rename/Share/Delete for the selection, Sort, View, Filter (Windows 11) and "See more" (…) > Options.
- **Shortcut:** Windows: `Win+E` opens Explorer on Home (default). Mac: `⌘N` opens a new window on the landing page, and `⌘⇧H` goes to Home (see PANE-003).
- **Mac:** A SwiftUI `ScrollView` with `LazyVStack` sections hosted in the content area (`NSHostingView`). Each section is a `DisclosureGroup` with its expanded state in `@AppStorage("home.section.<id>.expanded")`. It is data driven by `HomeModel` (`@Observable`).
- **Design:** Mac-styled section headers (title3 semibold, disclosure chevron at the trailing side like the Finder/Music "Show All"/"Hide" pattern). Content uses the window background, and the page works in dark mode. A Mac extra: sections can be reordered and hidden through a "Customize Home…" sheet (Windows cannot do this, but it is harmless).
- **Feasibility:** full
- **Priority:** P0

#### PANE-041: Quick access section (folder tiles)
- **Windows:** A responsive grid of tiles. Each tile has a large folder icon (with a content-peek thumbnail), the folder name, and the parent path or "Stored locally"/cloud status as a subtitle. **Pinned** folders show a pin glyph and come first in pin order. **Frequent** folders (auto-added, PANE-042) follow without a pin. Double-click opens, and middle-click opens in a new tab (2026 update). The context menu has "Open", "Open in new tab", "Open in new window", "Pin to Quick access"/"Unpin from Quick access", "Remove from Quick access" (frequent items only), "Copy as path", "Properties", "Show more options". Drag and drop: tiles are drop targets (move/copy into them), a folder dropped into the section is pinned, and tiles can be dragged to reorder pins.
- **Shortcut:** keyboard arrow navigation across the tiles. Enter opens it, and `Alt+Enter` shows Properties (Mac `⌘I`).
- **Mac:** SwiftUI `LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))])`, or an `NSCollectionView` for richer drag and drop and keyboard handling (recommended: `NSCollectionView` with `NSCollectionViewCompositionalLayout`, because it gives native type-select, rubber-band selection and `NSDraggingDestination` per item). Folder thumbnail: `NSWorkspace.shared.icon(forFile:)`. The optional content peek is produced by compositing the first two `QLThumbnailGenerator` thumbnails onto the folder icon (Windows 11 "folder peek").
- **Design:** Tiles use the macOS 26 rounded-rectangle material with hover highlight. The subtitle shows the parent path abbreviated with `~`.
- **Feasibility:** full
- **Priority:** P0

#### PANE-042: Frequent folders (auto-added) semantics
- **Windows:** Explorer tracks how often and how recently folders are opened (the "frecency" algorithm stored in the automatic destinations jump list for Explorer). The top folders not already pinned appear in Quick access automatically: up to **10** in Windows 10 Quick access. Windows 11 Home shows a larger dynamic grid of pinned + frequent **(verify the exact Windows 11 cap)**. Frequent folders are dropped when usage declines. "Remove from Quick access" hides a frequent folder permanently (until history is cleared). If an unpinned folder is still frequent, it keeps showing as frequent. Controlled by *Folder Options > General > Privacy > "Show frequently used folders"* (default on). If disabled, only pinned folders show.
- **Shortcut:** none
- **Mac:** An app-internal usage database (SQLite through a small Swift wrapper, or JSON with a debounced writer) at `~/Library/Application Support/MacExplorer/usage.sqlite`: `folderBookmark, visitCount, lastVisit, score`. Score = Σ over visits of exp(−age/half-life), with a half-life of about 7 days, recomputed on write. Record a visit when the folder is shown for at least 2 s or an item inside it is opened. Optional seeding on first launch from Finder's recent folders (`UserDefaults(suiteName: "com.apple.finder")?.array(forKey: "FXRecentFolders")`, entries with `file-bookmark` data), read-only. Exclusions are kept in a `hiddenFrequent` table.
- **Design:** A "Frequent folders limit" preference (default 10 for Windows 10 parity). Frequent items show a subtle clock badge so the difference from pins is visible (a Mac-friendly clarification).
- **Feasibility:** full
- **Priority:** P0

#### PANE-043: Pin to Quick access / Unpin from Quick access (everywhere)
- **Windows:** The context menu of any folder (file list, tree, Home, address bar breadcrumb) has "Pin to Quick access". Pinned folders show a pin in the tree and on Home. "Unpin from Quick access" removes it. The Windows 10 ribbon Home tab had a "Pin to Quick access" button. Pinning a drive, Recycle Bin, Library or network share is allowed. There is no hard cap (Windows 10 has a practical ~50 pin limit discussed in forums **(verify)**).
- **Shortcut:** none in Windows. Mac `⌃⌘T` (Finder "Add to Sidebar").
- **Mac:** A shared `PinStore` (see PANE-006) with a `pin(url:)`/`unpin(id:)` API. The menu item validates the selection (folders, volumes, virtual locations).
- **Design:** File menu "Pin to Quick Access ⌃⌘T" and the context menu. Multiple folders can be pinned at once.
- **Feasibility:** full
- **Priority:** P0

#### PANE-044: Remove from Quick access (frequent items)
- **Windows:** On a frequent (non-pinned) folder, "Remove from Quick access" hides it from the frequent list. Microsoft notes: "if you turn them back on, files you previously removed from Quick access might show up again" (turning the privacy options off and on again resets the exclusions **(verify)**).
- **Shortcut:** none
- **Mac:** Insert into `hiddenFrequent`. "Clear File Explorer history" (PANE-051) clears it.
- **Design:** Context-menu item "Remove from Quick Access". Undo is supported through `⌘Z` (UndoManager registration), a Mac extra.
- **Feasibility:** full
- **Priority:** P1

#### PANE-045: Favorites section (pinned files): Add to Favorites / Remove from Favorites
- **Windows:** "Pinned files" were renamed "Favorites" in 22H2 to align with Office/OneDrive. The context menu of any **file** has "Add to Favorites" (and "Remove from Favorites"). Favorites appear on Home as a list with the same columns as Recent (PANE-046). Office.com/OneDrive favorites also sync there when signed in with a cloud account. The section is hidden or empty when there are no favorites.
- **Shortcut:** none
- **Mac:** `FavoritesStore` with file bookmarks (survive rename and move). Missing targets show as unavailable with a "Remove" affordance. Finder tags: optionally mirror to a "Favorite" Finder tag through `NSURL.setResourceValue(_:forKey: .tagNamesKey)` (preference, default off).
- **Design:** The label is "Favorites" (de "Favoriten"). It lives in the context menu and in the File menu as "Add to Favorites". A heart or star SF Symbol `star` in lists.
- **Feasibility:** full (cloud favorites sync not applicable)
- **Priority:** P1

#### PANE-046: Recent section (recently used files list)
- **Windows:** A details-style list of recently opened files (from any app that registers recent documents, via `SHAddToRecentDocs`, plus Office.com files when signed in). Windows 10 showed up to **20** recent files. Windows 11 Home shows a scrollable list (reported as up to 25 when Office items are included **(verify)**). Columns: **Name** (icon + file name), **Date modified**, and **Location/File location** (parent folder path), plus **Activity** (people icons / "You edited this") when signed in with a Microsoft or Entra account **(verify exact column captions on 25H2)**. It is sorted by last opened time, newest first. Double-click opens the file. The context menu has "Open", "Open with", "Open file location", "Add to Favorites", "Remove from Recent", "Copy as path", "Share", "Properties". It is controlled by *Privacy > "Show recently used files"* (default on). Recent entries are searchable from the Home search box (PANE-052).
- **Shortcut:** none. Mac `⌘⇧F` (Finder "Recents") jumps to Home and focuses Recent.
- **Mac:** Spotlight: `NSMetadataQuery` with predicate `kMDItemLastUsedDate >= $time.today(-30)` (via `NSPredicate(format: "kMDItemLastUsedDate >= %@", cutoff as NSDate)`), `searchScopes = [NSMetadataQueryUserHomeScope]` (plus mounted indexed volumes), sort `kMDItemLastUsedDate` descending, exclude folders and `kMDItemContentTypeTree == "public.executable"`/apps, limit 20 to 50. It updates live (`NSMetadataQueryDidUpdate`). That is exactly what Finder "Recents" uses. Files opened from inside MacExplorer are also recorded in the app DB, which covers non-indexed volumes (network/external). Columns: Name, **Last opened** (`kMDItemLastUsedDate`), **Date modified**, **Location** (parent path), and **Activity** is omitted (no cloud activity graph) or replaced by "Opened N times" (`kMDItemUseCount`). Requires Spotlight indexing to be enabled, so there is a fallback message when `mdutil -s /` reports indexing disabled.
- **Design:** A list with a macOS table header, sortable by clicking a column (a Mac extra; Windows sorts only by recency). Items dim when the file is offline.
- **Feasibility:** full (Office.com and cloud activity not applicable)
- **Priority:** P0

#### PANE-047: Remove from Recent
- **Windows:** The context menu "Remove from Recent" (Windows 10: "Remove from Quick access") deletes the recent-items shortcut, so the item no longer appears.
- **Shortcut:** Delete on a Recent row does **not** delete the file in Windows 11 Home **(verify)**. Mac: no shortcut (never map ⌫ to this, to avoid confusion with Move to Trash).
- **Mac:** `kMDItemLastUsedDate` cannot be reset publicly, so store `(bookmark, hiddenAt)` in `hiddenRecents`. An item reappears if it is opened again later (`lastUsed > hiddenAt`), which matches Windows semantics (a new open re-adds it).
- **Design:** Context menu only. Supports multiple selection and ⌘Z undo.
- **Feasibility:** full (app-level suppression)
- **Priority:** P1

#### PANE-048: Recommended section
- **Windows:** First shown for Entra/AAD accounts as a **carousel** of recommended files with thumbnails (build 22621.2050, 2023), later extended to personal Microsoft accounts (2025). It shows files you use often, recently downloaded files, and files shared with you, with a reason line ("You opened this often", "Recently downloaded"). It is toggled by *Folder Options > General > Privacy > "Show recommended section"* and requires "Include account-based insights, recent, favorite, and recommended files". When enabled it replaces Quick access at the top of Home.
- **Shortcut:** none
- **Mac:** On-device heuristics: Spotlight `kMDItemUseCount` (high use count within 14 days), `kMDItemDownloadedDate`/`kMDItemWhereFroms` (recently downloaded files from `~/Downloads`), and files added to shared iCloud folders (`ubiquitousSharedItemCurrentUserRole`/`ubiquitousSharedItemMostRecentEditorNameComponents` resource keys for iCloud shared items). Optionally rank with FoundationModels (`LanguageModelSession`) to produce a one-line reason in the user's language (on-device, Apple Intelligence required; there is a template-string fallback).
- **Design:** A horizontal scroll carousel of cards with a QL thumbnail, name and reason. Off by default (Windows default: off for local accounts **(verify)**). The privacy toggle lives in Settings > Privacy.
- **Feasibility:** partial (no Microsoft Graph signals; local heuristics only)
- **Priority:** P2

#### PANE-049: Shared section and Activity column (cloud accounts)
- **Windows:** With a Microsoft account (consumer) or Entra ID, Home shows files shared with you (email, Teams, OneDrive) and people icons in the "Activity" column of Recommended/Favorites/Recent. Clicking a person opens a contact card.
- **Shortcut:** none
- **Mac:** iCloud Drive shared items only: `URLResourceValues.ubiquitousItemIsShared`, `ubiquitousSharedItemCurrentUserRole` (`.owner`/`.participant`), `ubiquitousSharedItemOwnerNameComponents`, `ubiquitousSharedItemMostRecentEditorNameComponents`. Spotlight query `kMDItemIsShared == 1` **(verify attribute)**, or enumerate iCloud Drive with a resource prefetch.
- **Design:** A "Shared" section shows iCloud shared files with the owner and last editor names ("Shared by Anna"). Hidden if there are none.
- **Feasibility:** partial (iCloud only; Microsoft 365 activity not applicable)
- **Priority:** P2

#### PANE-050: Privacy settings for Home
- **Windows:** *Folder Options > General > Privacy*: "Show recently used files" (default on), "Show frequently used folders" (default on), "Show files from Office.com" / later "Include account-based insights, recent, favorite, and recommended files" (default on when signed in), "Show recommended section" (24H2+), and the button "Clear File Explorer history" with the label "Clear" (PANE-051).
- **Shortcut:** none
- **Mac:** `UserDefaults` flags feeding `HomeModel`. "Include account-based insights" maps to "Include iCloud shared files".
- **Design:** Settings > "Privacy" tab with the same four toggles and the Clear button.
- **Feasibility:** full
- **Priority:** P1

#### PANE-051: Clear File Explorer history
- **Windows:** The "Clear" button in Folder Options Privacy removes the recent files list, frequent folders, typed address bar history, and search box history (not pinned items or favorites). No confirmation is shown.
- **Shortcut:** none
- **Mac:** Clears the app DB tables `visits`, `hiddenFrequent`, `addressHistory` and `searchHistory`, and sets `recentsBaseline = now`: recents with `lastUsed < baseline` are hidden, because system `kMDItemLastUsedDate` cannot be erased. Optionally clears the macOS-wide recent documents too: `NSDocumentController.shared.clearRecentDocuments(nil)` only affects our own app. System-wide clearing (Apple menu > Recent Items > Clear Menu) has no public API, so the Settings text says "History is cleared in MacExplorer. Other apps keep their own recent items."
- **Design:** A "Clear…" button with a confirmation sheet (a Mac convention for destructive actions, deviating from Windows, which has none). The confirmation can be skipped with ⌥-click.
- **Feasibility:** partial (system-wide recents cannot be purged)
- **Priority:** P1

#### PANE-052: Home search scope
- **Windows:** Searching while Home is open searches Recent and Favorites, including cloud (Office.com) items even when they are not local (22H2+), and the whole indexed library for local items **(verify)**.
- **Shortcut:** `Ctrl+E`/`Ctrl+F`/`F3` focus search → Mac `⌘F`.
- **Mac:** On Home, the search filters Recent/Favorites/Quick access by name immediately (in memory) and runs a Spotlight query `kMDItemDisplayName LIKE[cd] "*term*"` scoped to the home folder in parallel. The results show in a separate "Results" section.
- **Design:** The search field placeholder reads "Search Home". Results are grouped by section.
- **Feasibility:** full
- **Priority:** P1

#### PANE-053: Home item actions (open file location, drag out, context menus)
- **Windows:** Every Home item supports "Open file location" (navigates to the parent folder and selects the file), drag out to other folders/apps (copy by default across volumes), Share (Windows share sheet), and Properties. Folder tiles support middle-click to open a new tab (2026). Keyboard: arrows move between items and Tab moves between sections.
- **Shortcut:** "Open file location" has no Windows shortcut. Mac `⌘R` (Finder "Show Original" / "Show in Enclosing Folder" in Recents).
- **Mac:** Navigate to the parent and select the item through the file-list selection API. Drag sources use `NSFilePromiseProvider` or plain `NSURL` pasteboard writing.
- **Design:** The context menu begins with "Open", "Open With ▸", "Show in Enclosing Folder" (Mac term, with "Open file location" in Windows-terminology mode).
- **Feasibility:** full
- **Priority:** P0

#### PANE-054: Home view options, sorting and grouping
- **Windows:** On Home, the View menu (Details/List/Tiles etc.) applies only to the Recent/Favorites list in a limited way, and Sort/Group are not meaningful (fixed recency order) **(verify on 25H2)**. The Windows 10 Quick access page supported view changes for the "Recent files" group.
- **Shortcut:** none
- **Mac:** Recent/Favorites lists support Name/Last opened/Date modified/Location sorting (Mac extra). The view mode is fixed to a list for Recent and to tiles for Quick access.
- **Design:** Keep Windows' fixed layout but allow column sorting. The view switcher is disabled on Home.
- **Feasibility:** full
- **Priority:** P2

#### PANE-055: AI assistance on Home and Details (Copilot actions)
- **Windows:** 2025 builds added "AI actions" (context menu: Visual search with Bing, Blur background, Erase objects, Remove background for images; Summarize for documents with Microsoft 365 Copilot) and "Ask Microsoft 365 Copilot" hover actions for files on Home for Entra accounts **(verify exact rollout state)**.
- **Shortcut:** none
- **Mac:** FoundationModels (`SystemLanguageModel.default`, `LanguageModelSession.respond(to:)`) for "Summarize" of text, PDF (PDFKit text extraction) and Office documents (extract text through the preview pipeline), on-device only. Image actions: Vision `VNGenerateForegroundInstanceMaskRequest` for "Remove background" (writes a new PNG "<name> - background removed.png") and `VNRecognizeTextRequest` for "Copy text from image". Availability: check `SystemLanguageModel.default.availability`.
- **Design:** Context menu "AI Actions ▸" appears only when Apple Intelligence is available. Results show in the Details pane as a "Summary" section (a sheet for long text).
- **Feasibility:** partial (Apple Intelligence required; Bing visual search not applicable)
- **Priority:** P2

#### PANE-056: Landing page (Open File Explorer to)
- **Windows:** *Folder Options > General > "Open File Explorer to:"* offers Home (default), This PC, and the OneDrive account(s). It applies to `Win+E`, new windows and new tabs (`Ctrl+T` opens Home by default).
- **Shortcut:** `Win+E` → Mac: a global hotkey is optional (`⌥⌘E`, registered with `RegisterEventHotKey` from Carbon (no Accessibility permission needed); user-assignable, default off).
- **Mac:** `UserDefaults("landingLocation")` = home | thisMac | iCloudDrive | custom bookmark (a Mac extra: any folder, as in Finder "New Finder windows show").
- **Design:** Settings > General > "New windows and tabs open: [Home ▾]".
- **Feasibility:** full
- **Priority:** P1

### Gallery

#### PANE-057: Gallery view (photo timeline)
- **Windows:** Opening Gallery (22H2 build 22621.2361+, 23H2) shows all pictures and videos from the collection folders (PANE-058) in **reverse chronological order**, with **large thumbnails and no file names**. Picture tooltips appear on hover (added in build 23471). A timeline scrubber sits on the right (PANE-060). The layout matches the Photos app's "All Photos" view: a justified grid that keeps each thumbnail's aspect ratio, with date group headers (month/year) **(verify header format)**. The command bar shows the standard item commands (Cut, Copy, Rename, Share, Delete), plus **Collection** ▾, **Add phone photos**, **Sort** **(verify)**, **View** (thumbnail sizes) and "Details". Check boxes are shown on images when "Item check boxes" is enabled (build 23451). Gallery supports RTL layouts (fixed in build 23451) and preserves its scroll position when reopened.
- **Shortcut:** standard selection keys. `Ctrl+A` selects all → Mac `⌘A`. Space toggles selection with check boxes → Mac: Space shows the Quick Look preview (Mac convention; see PANE-067).
- **Mac:** `NSCollectionView` with a custom justified layout (`NSCollectionViewLayout` subclass computing rows of target height H ≈ thumbnail size, scaling each row to the full width; aspect ratios come from `CGImageSourceCopyPropertiesAtIndex` → `kCGImagePropertyPixelWidth/Height` plus the EXIF orientation, cached in the DB). Section headers group by month (`Calendar.dateComponents([.year, .month])`). Thumbnails come from `QLThumbnailGenerator.shared.generateBestRepresentation(for: .init(fileAt:size:scale:representationTypes: .thumbnail))` with an `NSCache` + disk cache (Application Support/Thumbnails, keyed by `fileResourceIdentifier` + modification date). Prefetching uses `NSCollectionViewPrefetching`.
- **Design:** Photos-app-like on macOS: rounded thumbnail corners (4 pt), no names, hover tooltip "name · date · dimensions". Selection draws an accent ring. Dark mode uses a black background option (as in Photos).
- **Feasibility:** full
- **Priority:** P1

#### PANE-058: Gallery collection sources and the "Collection" filter
- **Windows:** The sources default to the **Pictures library** locations (normally the Pictures folder, plus the OneDrive Camera Roll when Camera Roll backup is set up). The "Collection" dropdown in the command bar lists the included folders as selectable filters (an "All collections" item plus one entry per folder) to narrow the view, and it ends with "Manage collection". Subfolders of existing sources can be added to filter to a subset (e.g. desktop backgrounds, SD card imports).
- **Shortcut:** none
- **Mac:** `GalleryStore.sources: [bookmark]`, default `[~/Pictures]` (plus the Pictures library locations if Libraries are used). Content query: `NSMetadataQuery` with predicate `(kMDItemContentTypeTree == "public.image" || kMDItemContentTypeTree == "public.movie")` and `searchScopes = sources`. Fallback for unindexed volumes: a recursive `FileManager.enumerator(at:includingPropertiesForKeys: [.contentTypeKey, .creationDateKey, .contentModificationDateKey])` filtered with `UTType.conforms(to: .image/.movie)`. Exclude `.photoslibrary` packages (enumeration skips package descendants). Optional **Photos library** source through PhotoKit (`PHPhotoLibrary.requestAuthorization(for: .readWrite)`, `PHAsset.fetchAssets(with: PHFetchOptions())`, `PHCachingImageManager`). TCC: Photos permission (`NSPhotoLibraryUsageDescription`). PhotoKit items are not files, so file operations are limited to Export/Share/Open in Photos.
- **Design:** A "Collection" pop-up button in the toolbar with check marks, "All Collections", a separator, then "Manage Collection…".
- **Feasibility:** full (Photos library as an optional extra)
- **Priority:** P1

#### PANE-059: Manage collection dialog
- **Windows:** "Collection > Manage collection" opens a dialog modelled on the library locations dialog: a list of included folders with **Add…** and **Remove**, plus explanatory text that included folders stay in their original locations ("When you include a folder in the gallery, the files appear in the gallery but continue to be stored in their original locations." **(verify exact wording and dialog title)**). OK/Cancel.
- **Shortcut:** none
- **Mac:** A SwiftUI sheet with a `List` of sources (icon, name, path), "+" → `NSOpenPanel` (`canChooseDirectories = true`, `allowsMultipleSelection = true`) and "−" to remove. On OK the query restarts.
- **Design:** A Mac sheet with the +/− segmented control below the list (HIG list editing pattern) and Cancel/OK buttons.
- **Feasibility:** full
- **Priority:** P1

#### PANE-060: Timeline scrubber
- **Windows:** A vertical timeline on the right edge shows years and months as proportional marks. Hovering shows the month/year label. Clicking or dragging jumps the grid to that date. It appears once there is enough content to scroll.
- **Shortcut:** none. PgUp/PgDn scroll, Home/End jump to the newest/oldest.
- **Mac:** A custom `NSView` overlay (a trailing inset, independent of the `NSScroller`). Marks are computed from the section offsets of the layout (`layoutAttributesForSupplementaryElement`). Dragging maps y to a section index and calls `scrollToItems(at:scrollPosition: .top)`. The label bubble is an `NSTextField` in a rounded glass background. Hide the regular scroller or keep the overlay style.
- **Design:** Like the Photos app year/month scrubbing. The label bubble uses the macOS 26 glass capsule. VoiceOver exposes it as an adjustable element (`accessibilityRole = .slider` with month values).
- **Feasibility:** full
- **Priority:** P1

#### PANE-061: Thumbnail size in Gallery
- **Windows:** The View menu in Gallery offers thumbnail size choices (e.g. Extra large / Large / Medium icons **(verify exact items)**). `Ctrl+mouse wheel` changes the size continuously.
- **Shortcut:** Windows `Ctrl+wheel`. Mac: `⌘+`/`⌘−`, pinch (magnify gesture), `⌘`-scroll, and a **size slider** in the status bar (Photos/Finder icon-view convention).
- **Mac:** The layout's target row height is bound to a `@AppStorage("gallery.thumbSize")` Double (80 to 400 pt). Use `NSMagnificationGestureRecognizer` or override `magnify(with:)`. Thumbnails are regenerated at the new pixel size only when the size grows beyond the cached size.
- **Design:** A slider with small and large photo glyphs at both ends, trailing in the status bar, as in Photos.
- **Feasibility:** full
- **Priority:** P1

#### PANE-062: Gallery ordering by date taken
- **Windows:** Items are ordered by **Date taken** (EXIF DateTimeOriginal) when available, otherwise by date created/modified, newest first. The order is fixed (the sort options available in Gallery are limited **(verify)**).
- **Shortcut:** none
- **Mac:** Spotlight `kMDItemContentCreationDate` (for images it equals EXIF DateTimeOriginal when present), otherwise ImageIO `kCGImagePropertyExifDictionary[kCGImagePropertyExifDateTimeOriginal]` with `OffsetTimeOriginal`. Videos use `AVURLAsset.load(.creationDate)`, and the fallback is `creationDateKey`. Cache the date in the DB.
- **Design:** Sort menu: "Date Taken (newest first)" (default), "Date Taken (oldest first)", "Date Modified", "Name" (Mac extras).
- **Feasibility:** full
- **Priority:** P1

#### PANE-063: Videos in Gallery
- **Windows:** Video files from the collection appear in the timeline with a play glyph overlay (**(verify)** a duration overlay). Double-click plays them in the default player (Media Player).
- **Shortcut:** none
- **Mac:** `QLThumbnailGenerator` provides video poster frames. The duration comes from `kMDItemDurationSeconds` or `AVURLAsset.load(.duration)`, shown as an overlay "1:23". Hovering can autoplay a muted preview (Mac extra, off by default) using `AVPlayerLayer`.
- **Design:** An SF Symbol `play.fill` badge plus the duration capsule in the bottom right corner.
- **Feasibility:** full
- **Priority:** P2

#### PANE-064: Add phone photos
- **Windows:** The "Add phone photos" command (build 23471+) opens a web page with a QR code that guides you through setting up OneDrive Camera Roll backup on an iPhone or Android phone. Photos then appear in Gallery automatically.
- **Shortcut:** none
- **Mac:** Mac equivalents: (1) **iCloud Photos** through the PhotoKit Photos library source (PANE-058), (2) **Import from iPhone/camera** through ImageCaptureCore (`ICDeviceBrowser`, `ICCameraDevice.requestDownloadFile`) into a folder in the collection (like Image Capture), (3) Continuity Camera "Import from iPhone > Take Photo" through `NSMenuItem.importFromDeviceIdentifier` (the standard AppKit Continuity Camera menu item; images are inserted as data, which we save to `~/Pictures/Imported`).
- **Design:** A toolbar button "Add Phone Photos…" opens a sheet with three options: "Show iCloud Photos (Photos Library)", "Import from Connected iPhone or Camera", "Take Photo with iPhone". No QR code is needed.
- **Feasibility:** partial (different mechanism, same user goal)
- **Priority:** P2

#### PANE-065: Gallery commands and context menu
- **Windows:** The context menu for an image in Gallery is the standard image menu: Open, Open with, Set as desktop background, Rotate right, Rotate left, Edit (Photos/Paint), Share, Copy as path, "Open file location" **(verify availability in Gallery)**, Properties, Add to Favorites, Show more options. The command bar also has Cut/Copy/Rename/Share/Delete.
- **Shortcut:** Rotate has no Windows shortcut. On the Mac, Preview.app uses `⌘R`/`⌘L`, but `⌘R` is already taken by "Show in Enclosing Folder", so use **`⌥⌘R` rotate right** and **`⌥⌘L` rotate left** in Gallery **(design decision)**.
- **Mac:** Set desktop background: `NSWorkspace.shared.setDesktopImageURL(_:for:options:)` for each `NSScreen` (all screens, or the screen chosen in a submenu). Rotate: lossless EXIF orientation update through `CGImageDestinationCopyImageSource` with `kCGImagePropertyOrientation` metadata (JPEG/HEIC/PNG/TIFF where supported). For other formats, re-encode with a confirmation. Edit → open in Preview.app (`NSWorkspace.shared.open([url], withApplicationAt: previewURL, configuration:)`) or the user's default editor. Open file location → navigate to the parent and select.
- **Design:** Mac wording "Set Desktop Picture", "Rotate Right/Left", "Show in Enclosing Folder". Includes the Mac "Quick Actions ▸" submenu (NSServices, `NSUpdateDynamicServices`) for parity with Finder.
- **Feasibility:** full
- **Priority:** P1

#### PANE-066: Gallery live updates, cloud files and performance
- **Windows:** Live updates and filtering without a manual refresh (build 23471+). Known issues were slow thumbnails for dehydrated (online-only) cloud files and high memory with large collections. Online-only OneDrive for Business photos had to be hydrated.
- **Shortcut:** Windows F5 refreshes. On the Mac, `⌘R` is reserved for "Show in Enclosing Folder", so refresh lives in View > Refresh, with F5 kept as its key equivalent.
- **Mac:** Live `NSMetadataQuery` updates (`NSMetadataQueryDidUpdate` with added/changed/removed items). For dataless cloud files (`ubiquitousItemDownloadingStatus == .notDownloaded`), request the provider thumbnail through `QLThumbnailGenerator` (File Provider thumbnail extension; this does not hydrate the file). Show a cloud badge. Memory: cap the decoded thumbnail cache (NSCache `totalCostLimit` ≈ 256 MB) and use downsampled CGImages (`kCGImageSourceThumbnailMaxPixelSize`). Test with 100k items.
- **Design:** An offline badge on cloud-only items. Scrolling stays smooth with thumbnails placeholder-first.
- **Feasibility:** full
- **Priority:** P1

#### PANE-067: Opening Gallery items (viewer with sequence)
- **Windows:** Double-click opens the image in the default viewer (Photos), which gets the folder or gallery sequence to arrow through **(verify that the sequence is the gallery collection)**.
- **Shortcut:** Enter → open. Mac: Return opens (Windows mode) and Space opens Quick Look (Mac convention).
- **Mac:** `QLPreviewPanel.shared()` with our data source containing the whole visible Gallery sequence (the arrow keys page through the collection, like Finder). "Open" uses `NSWorkspace.shared.open(url)` with the default app.
- **Design:** Space = Quick Look over the entire collection (a strong Mac expectation). Return = open in the default app.
- **Feasibility:** full
- **Priority:** P1

#### PANE-068: Gallery in file picker dialogs
- **Windows:** The Gallery node also appears in common Open/Save dialogs (e.g. attaching a photo in any app).
- **Shortcut:** none
- **Mac:** System `NSOpenPanel` cannot be extended by third-party apps. The "Media" section in NSOpenPanel's sidebar comes from Photos. Not applicable to other apps; MacExplorer's own internal dialogs (e.g. Choose folder picture) use Gallery.
- **Design:** n/a
- **Feasibility:** not-applicable (system file dialogs cannot be customized)
- **Priority:** P2

### Details pane

#### PANE-069: Details pane toggle, placement, width and exclusivity
- **Windows:** `Alt+Shift+P`, *View > Show > Details pane*, or the "Details" button on the right of the command bar toggles the pane. It docks on the right side of the window (Windows 7 had it at the bottom). It is **mutually exclusive with the Preview pane**: turning one on turns the other off. The width is resizable by splitter, and width and state are remembered globally (applied to new windows and tabs). The 23H2 pane is a modern WinUI design. The 2026 update reorganized the properties for easier scanning and improved cloud-thumbnail reliability.
- **Shortcut:** Windows `Alt+Shift+P`. Mac **`⌥⌘I`** (Finder's live "Show Inspector", the same concept). The Windows `Alt+Shift+P` equivalent `⌥⇧P` is not used because ⌥-letter combinations type characters in text fields.
- **Mac:** A trailing `NSSplitViewItem(inspectorWithViewController:)` (macOS 14+; full-height inspector with the standard toggle behaviour and Liquid Glass on macOS 26). One inspector container hosts either `DetailsPaneController` or `PreviewPaneController` (exclusive mode) or a vertical split of both (optional "Show both" preference). The width is saved through `NSSplitView.autosaveName`.
- **Design:** A toolbar toggle button (SF Symbol `sidebar.right` / `info.circle`) and View menu items "Show Details Pane ⌥⌘I" and "Show Preview Pane ⌘⇧P" as a radio-like pair (checking one unchecks the other).
- **Feasibility:** full
- **Priority:** P0

#### PANE-070: Details pane, single file header and actions
- **Windows:** For one selected file the pane shows a **large thumbnail** (or icon), the **file name** (with extension if extensions are shown), and a row of **action buttons**: **Share** (Windows share sheet / OneDrive share), a sharing status line ("Shared with N people" / "Only you" for cloud files), and for cloud files "Copy link" and "Manage access" **(verify exact buttons on 25H2)**. The classic pane added "Open", "Properties" and a rating widget.
- **Shortcut:** none (Tab moves into the pane's buttons)
- **Mac:** Thumbnail: `QLThumbnailGenerator` at 2× pane width with `representationTypes: .thumbnail` (falling back to the icon). Share: `NSSharingServicePicker(items: [url]).show(relativeTo:of:preferredEdge:)` (AirDrop, Mail, Messages, Notes, …). iCloud collaboration: there is no public API to create an iCloud Drive share programmatically, so rely on the system share picker, which offers "Collaborate" / "Share File in iCloud" automatically for iCloud Drive URLs **(verify on macOS 26)**. Buttons: "Open", "Share", "Get Info" (Properties), and "Quick Look".
- **Design:** Inspector-style header: a thumbnail centered with shadow, the name (selectable, double-click to rename), kind + size subtitle, then a button row using macOS 26 glass buttons.
- **Feasibility:** partial (Microsoft 365 link/access management not applicable; iCloud collaboration via the share picker)
- **Priority:** P0

#### PANE-071: Details pane, properties section (core and type-specific)
- **Windows:** A "Details" block with label/value pairs. Core: **Type**, **Size**, **Location** (clickable path), **Date modified**, **Date created**, (Date accessed), **Availability/Status** for cloud files, and **Owner/Shared with** for cloud files. Type-specific values follow, e.g. images: Dimensions, Date taken, Camera; audio: Length, Bit rate, Album, Artists; documents: Authors, Pages, Word count. The values come from the Windows property system (the file type's "PreviewDetails" property list). The 2026 servicing update reorganized these for easier review.
- **Shortcut:** none
- **Mac:** One `PropertyProvider` protocol with implementations: `FileSystemProvider` (`URLResourceValues`: `localizedTypeDescription`, `fileSize`, `totalFileAllocatedSize`, `creationDate`, `contentModificationDate`, `contentAccessDate`, `addedToDirectoryDate`, `tagNames`, `labelNumber`, `isUbiquitousItem`), `SpotlightProvider` (`MDItemCreateWithURL` + `MDItemCopyAttributes` for `kMDItemPixelWidth/Height`, `kMDItemDurationSeconds`, `kMDItemAuthors`, `kMDItemNumberOfPages`, `kMDItemCodecs`, `kMDItemAudioBitRate`, `kMDItemAcquisitionMake/Model`, `kMDItemWhereFroms`, `kMDItemLastUsedDate`, `kMDItemUseCount`), `ImageIOProvider` (EXIF/GPS/IPTC/TIFF dictionaries), `AVFoundationProvider` (`AVURLAsset.load(.duration, .tracks, .commonMetadata)`), `PDFKitProvider` (`documentAttributes`, `pageCount`), and `OfficeProvider` (docProps/core.xml + app.xml read from the ZIP). Per-type field lists mirror Windows' PreviewDetails, in a table `[UTType: [PropertyKey]]`.
- **Design:** Grouped sections (General, Content, Origin, Camera, Media) in a two-column `Grid` with right-aligned secondary labels (macOS Get Info style). The Location value is a clickable path control (`NSPathControl` style) that navigates.
- **Feasibility:** full
- **Priority:** P0

#### PANE-072: Details pane, Activity section (cloud)
- **Windows:** For OneDrive/SharePoint files the modern pane lists recent activity ("Anna edited this · 2h ago", "You shared this") from Microsoft Graph.
- **Shortcut:** none
- **Mac:** iCloud only: `ubiquitousSharedItemMostRecentEditorNameComponents` + `contentModificationDate` gives "Last edited by Anna, 2 hours ago". Local activity from Spotlight `kMDItemLastUsedDate` ("You opened this yesterday") and `kMDItemDownloadedDate` ("Downloaded from example.com on …" via `kMDItemWhereFroms`). NSFileVersion versions list ("Version saved …") via `NSFileVersion.otherVersionsOfItem(at:)`.
- **Design:** An "Activity" section with a compact timeline of 3 to 5 entries.
- **Feasibility:** partial (no Microsoft Graph; local and iCloud signals only)
- **Priority:** P2

#### PANE-073: Details pane, Related files and emails
- **Windows:** For Entra (work/school) accounts the modern pane shows related files and emails (Microsoft Graph insights) **(verify availability for consumer accounts)**.
- **Shortcut:** none
- **Mac:** Local approximation: files with the same base name in the same folder (e.g. `IMG_1234.HEIC` + `IMG_1234.MOV` live photo pairs, `.psd` + `.png` exports), files with shared Finder tags, and the Mail attachment origin (`kMDItemWhereFroms` containing `message:` URLs → "Open original email" via `NSWorkspace.shared.open(messageURL)`).
- **Design:** A "Related" section with up to 5 items that navigate on click.
- **Feasibility:** partial (Graph insights not applicable)
- **Priority:** P2

#### PANE-074: Details pane, share status and Share button
- **Windows:** Shows whether a cloud file is shared and with whom, plus a Share button (OneDrive share dialog for cloud files, the Windows share sheet for local files).
- **Shortcut:** none
- **Mac:** `ubiquitousItemIsShared`, `ubiquitousSharedItemCurrentUserRole`, `ubiquitousSharedItemCurrentUserPermissions` (`.readOnly`/`.readWrite`), and the owner name. For SMB-shared folders on this Mac, parse `sharing -l`. Share button → `NSSharingServicePicker`.
- **Design:** A status line with the SF Symbol `person.2` and "Shared by you with …" / "Not shared".
- **Feasibility:** partial (iCloud and SMB only)
- **Priority:** P1

#### PANE-075: Details pane, editable properties (classic Windows 10 behaviour)
- **Windows:** In Windows 7/10 the details pane lets you **edit properties inline**: click a value such as Title, Subject, **Tags** ("Add a tag"), **Rating** (5 clickable stars), **Authors** ("Add an author"), **Comments** ("Add comments"), Categories, Date taken, Contributing artists, Album, Genre, Year, #, Composers. **Save** and **Cancel** buttons appear once a value is changed (Enter saves, Esc cancels). Values are written into the file itself through the file type's property handler (EXIF/XMP for JPEG, ID3 for MP3, OLE/OOXML properties for Office). The Windows 11 modern pane is **read-only**, which Microsoft Q&A users criticize as a regression. The classic editing is still available through Properties > Details (PANE-128).
- **Shortcut:** Enter = Save, Esc = Cancel
- **Mac:** Implement editable properties (the superset, because the user wants all features):
  - **Tags** → Finder tags: `(url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)` (the Swift `URLResourceValues.tagNames` is get-only), with autocomplete from existing tags (Spotlight `kMDItemUserTags` values).
  - **Rating** → images: XMP `xmp:Rating` through `CGImageMetadataSetValueMatchingImageProperty` / `CGImageMetadataCreateMutable` + `CGImageDestinationCopyImageSource(dest, source, [kCGImageDestinationMetadata: meta, kCGImageDestinationMergeMetadata: true])` (lossless for JPEG/PNG/TIFF/PSD; HEIC support **(verify)**). Other files: xattr `com.apple.metadata:kMDItemStarRating` (binary plist Int) so Spotlight picks it up **(verify Spotlight import)**.
  - **Title/Subject/Authors/Keywords** → PDF: `PDFDocument.documentAttributes` (`.titleAttribute`, `.authorAttribute`, `.subjectAttribute`, `.keywordsAttribute`) and `write(to:)` to a temp file then an atomic replace (`FileManager.replaceItemAt`). Office OOXML: rewrite `docProps/core.xml` (`dc:title`, `dc:subject`, `dc:creator`, `cp:keywords`, `dc:description`, `cp:category`) inside the ZIP with a minimal ZIP writer (Compression framework `COMPRESSION_ZLIB` = raw DEFLATE) or the ZIPFoundation SwiftPM package. Images: IPTC/XMP `dc:title`, `dc:creator`, `dc:description`.
  - **Comments** → Finder comment: xattr `com.apple.metadata:kMDItemFinderComment` (binary plist string) for Spotlight, plus Finder's `.DS_Store` comment through Apple Events to Finder (`tell application "Finder" to set comment of (POSIX file p as alias) to c`; Automation TCC prompt `NSAppleEventsUsageDescription`) so Finder Get Info shows it too.
  - **Audio fields** (Album, Artist, Genre, Year, Track #) → M4A/MOV: `AVAssetExportSession` with `AVAssetExportPresetPassthrough` and `metadata = [AVMutableMetadataItem]`. MP3: our own ID3v2.4 writer (or the TagLib C++ library, LGPL, if dynamic linking is acceptable). FLAC: a Vorbis comment block writer.
  - **Date taken** → EXIF `DateTimeOriginal` + `OffsetTimeOriginal`.
  - All writes are atomic (write to a temp file in the same directory, then `replaceItemAt`), preserve extended attributes, tags and creation date, register an UndoManager action, and report errors ("The property couldn't be saved because the file is read-only").
- **Design:** Fields show placeholder text "Add a tag", "Add an author", "Add comments" (localized). The star control is `NSLevelIndicator` with `.rating` style. Save/Cancel appear at the bottom only while edited. Return saves and Esc cancels. Read-only locations disable the fields.
- **Feasibility:** full (per-format coverage grows over time; unsupported formats show read-only)
- **Priority:** P1

#### PANE-076: Details pane, multiple selection summary and batch editing
- **Windows:** Windows 10: "N items selected", common properties with combined values (e.g. "Date modified: 1/2/2025 - 3/4/2025", "Size: 12.3 MB" total, "(multiple values)" where values differ), and batch edit of shared fields such as Tags, Rating, Authors, Title and Comments (writes to all files). Windows 11 modern pane: shows only the count and "Select a single file to get more information and share your cloud content" (read-only, a documented regression).
- **Shortcut:** none
- **Mac:** Aggregate asynchronously: count, total size (file sizes; folders counted in the background, cancellable), date range, and common values (a Set per key: 1 value → show it, more → "Multiple values"). Batch edit applies the per-format writer to every file with a progress sheet and a single undo group. Mixed types show only intersecting editable keys.
- **Design:** A "N items selected" header with a stacked thumbnail fan of the first 3 items (a Finder multi-item Get Info look), then the summary, then editable common fields.
- **Feasibility:** full
- **Priority:** P1

#### PANE-077: Details pane with a folder or nothing selected
- **Windows:** Folder selected: icon/thumbnail, name, Type "File folder", Location, Date modified, Date created (no size, since Explorer does not compute it here), sharing status. Nothing selected: the classic pane shows the current folder ("N items", its icon), and the modern pane shows the current folder details or an empty prompt **(verify 25H2)**.
- **Shortcut:** none
- **Mac:** Folder: the same providers plus **Size** computed lazily with a spinner and a "Calculate" link (preference "Calculate folder sizes automatically in Details pane", default on for local volumes and off for network), "Contains N items" (`contentsOfDirectory` count). Nothing selected: the current folder summary (items count, free space on the volume).
- **Design:** Folder size appears with "Calculating…" and then the value, updated live as the enumerator progresses.
- **Feasibility:** full
- **Priority:** P1

#### PANE-078: Details pane with a drive selected
- **Windows:** Drive: the drive icon, label, Type (Local Disk), File system, a capacity bar with "X GB free of Y GB", and BitLocker status **(verify modern-pane layout)**.
- **Shortcut:** none
- **Mac:** `volumeLocalizedFormatDescription` ("APFS"), capacities (see PANE-144), encryption through DiskArbitration/diskutil, `volumeIsReadOnly`, and connection bus (`kDADiskDescriptionDeviceProtocolKey`: USB, Thunderbolt, SATA, PCI-Express).
- **Design:** A capacity bar (`ProgressView(value:)` with linear style), plus "Eject" and "Get Info" buttons.
- **Feasibility:** full
- **Priority:** P1

#### PANE-079: Details pane for special items (Recycle Bin items, Home items, network)
- **Windows:** A Recycle Bin item shows Original location, Date deleted, Size, and Type. A Home/Recent item shows the file details with its real location. A network computer shows the computer name and type.
- **Shortcut:** none
- **Mac:** Trash item: Original location (from the trash journal / DS_Store put-back record) and Date deleted (`addedToDirectoryDate`), with a "Put Back" button. Network host: the Bonjour service types offered, the model from `_device-info._tcp` TXT, and the IP addresses resolved through `NWConnection`/`getaddrinfo`.
- **Design:** Contextual action buttons (Put Back, Connect).
- **Feasibility:** full
- **Priority:** P2

#### PANE-080: Details pane thumbnails for cloud (online-only) files
- **Windows:** The 2026 update improved thumbnail reliability for cloud files in the Details pane. Thumbnails are provided by the cloud provider without downloading the file.
- **Shortcut:** none
- **Mac:** `QLThumbnailGenerator` uses the File Provider's thumbnail extension for dataless files. Never call anything that hydrates the file (avoid reading the contents or `CGImageSource` on dataless files: check `ubiquitousItemDownloadingStatus` first). Fall back to the icon plus a cloud badge.
- **Design:** A placeholder shimmer while loading.
- **Feasibility:** full
- **Priority:** P1

### Preview pane

#### PANE-081: Preview pane toggle, placement, width and state
- **Windows:** `Alt+P`, *View > Show > Preview pane*, or the command bar "Preview" toggle. It sits on the right and is mutually exclusive with the Details pane. The width is resizable and remembered. The on/off state is global and persists. When a folder with nothing selected is shown, the pane displays "Select a file to preview."
- **Shortcut:** Windows `Alt+P`. Mac **`⌘⇧P`** (Finder "Show Preview"; no conflict because MacExplorer, not Finder, is frontmost). The Alt+P equivalent `⌥P` types "π" and cannot be used.
- **Mac:** The same inspector split item as PANE-069, hosting `PreviewPaneController`, which chooses a renderer by `UTType` (see below). Selection changes are debounced (≈ 100 ms). The previous renderer is cancelled (Swift structured concurrency `Task` cancellation) before the new one starts.
- **Design:** View menu "Show Preview Pane ⌘⇧P", plus a toolbar toggle (`eye` / `sidebar.right`).
- **Feasibility:** full
- **Priority:** P0

#### PANE-082: Image preview
- **Windows:** Built-in: BMP, GIF (animated), JPEG, PNG, TIFF (first page **(verify)**), ICO, WebP/HEIC/AVIF/RAW with the codec extensions from the Store, JXR, DDS. SVG requires PowerToys. Rendering is fit to the pane with the aspect ratio preserved, and there is no zoom.
- **Shortcut:** none
- **Mac:** ImageIO decodes JPEG, PNG, GIF, TIFF (multi-page), BMP, ICO/ICNS, HEIC/HEIF, AVIF (macOS 13+), WebP (decode, macOS 11+), JPEG-XL (macOS 14+), PSD (flattened), OpenEXR, DNG and camera RAW (via `CIRAWFilter` for full fidelity or embedded previews through ImageIO), TGA, and PDF/EPS through PDFKit. Downsample with `CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: paneMaxPx, kCGImageSourceCreateThumbnailWithTransform: true])`. Animated GIF/APNG/WebP play through `NSImageView` with `animates = true` or `CGAnimateImageAtURLWithBlock` (macOS 10.15+). SVG: `NSImage(contentsOf:)` supports SVG on macOS 14+ **(verify)**, otherwise WKWebView rendering. Multi-page TIFF gets a page stepper. Pixel info overlay (dimensions, color profile from `kCGImagePropertyProfileName`).
- **Design:** Fit-to-pane with a checkerboard for transparency, pinch or ⌘-scroll zoom (Mac extra), and a double-click opens the file in the default app.
- **Feasibility:** full
- **Priority:** P0

#### PANE-083: Text and source code preview
- **Windows:** Plain text (`.txt`, `.log`, `.ini`, `.inf`, `.bat`, `.cmd`, `.reg`, `.ps1`, `.vbs`, `.js`, `.css`, `.xml`, `.csv`, `.json` **(verify)**) through the built-in text previewer (monospace, no highlighting, selectable, scrollable). PowerToys "Source code files (Monaco)" adds syntax highlighting for 150+ extensions, word wrap, and a "Try to format JSON/XML" option. There is a size limit for Monaco preview (PowerToys setting "Max file size to preview", default 50 KB, raised in later versions to 500 KB **(verify)**).
- **Shortcut:** `Ctrl+A`/`Ctrl+C` inside the pane → `⌘A`/`⌘C`
- **Mac:** An `NSTextView` (TextKit 2, non-editable, selectable, line numbers optional, word wrap toggle). Encoding detection: `NSString.stringEncoding(for:encodingOptions:convertedString:usedLossyConversion:)` with suggested encodings UTF-8, UTF-16 (with BOM), Windows-1252 and ISO-8859-1; honour the `com.apple.TextEncoding` xattr. Syntax highlighting: tree-sitter grammars via SwiftPM (or a lightweight regex tokenizer for the top 40 languages) with themes adapting to light/dark. JSON/XML pretty-print option (`JSONSerialization` with `.prettyPrinted`; `XMLDocument(data:options: .nodePreserveAll).xmlData(options: .nodePrettyPrint)`). Limits: read the first 2 MB (configurable) and show "Preview truncated: showing the first 2 MB of 45 MB. Open the file to see everything." Binary detection: NUL bytes in the first 8 KB → hex preview (a Mac extra, via a `NSTableView` hex dump) or "No preview available.".
- **Design:** SF Mono at 11 to 12 pt, a gutter with line numbers, a thin top bar showing the language name, encoding, line-ending type (LF/CRLF) and line count.
- **Feasibility:** full
- **Priority:** P0

#### PANE-084: PDF preview
- **Windows:** The PDF preview handler comes from Microsoft Edge (or Adobe Acrobat / PowerToys PDF). It gives scrollable pages, text selection, and a zoom toolbar in the Edge handler. After October 2025, PDFs downloaded from the internet (MOTW) were blocked. The 2026 update restored automatic preview for non-HTML files such as PDFs.
- **Shortcut:** none
- **Mac:** PDFKit `PDFView` (`autoScales = true`, `displayMode = .singlePageContinuous`, `displaysPageBreaks = true`) with an optional `PDFThumbnailView` strip, page indicator "Page 3 of 12", text selection and copy, and in-document search `⌘F` while the pane is focused (`PDFDocument.findString(_:withOptions:)`). Password-protected PDFs get an unlock field (`PDFDocument.unlock(withPassword:)`). Load asynchronously. Never write back.
- **Design:** A minimal toolbar at the bottom (−/+ zoom, fit width, page n/N) shown on hover.
- **Feasibility:** full
- **Priority:** P0

#### PANE-085: Office and iWork documents preview
- **Windows:** With Microsoft Office installed: Word (`.doc/.docx/.rtf`), Excel (`.xls/.xlsx/.csv`, with **sheet tabs**), PowerPoint (`.ppt/.pptx`, with **slide navigation**), Visio, and Outlook `.msg`. Without Office: "No preview available." RTF previews through the built-in handler **(verify)**.
- **Shortcut:** none
- **Mac:** `QLPreviewView` (QuickLookUI) renders `.docx/.doc/.xlsx/.xls/.pptx/.ppt/.rtf/.rtfd/.pages/.numbers/.key/.csv` natively through the system Quick Look generators, including Excel sheet tabs and slide navigation. Use `QLPreviewView(frame:style: .normal)`, set `previewItem = url as NSURL`, call `refreshPreviewItem()` on change, and call `close()` on teardown (`shouldCloseWithWindow = false` because the view is reused). Third-party Quick Look extensions (QLPreviewingController) installed by other apps are used automatically. RTF can also be shown natively through `NSAttributedString(url:options:documentAttributes:)`.
- **Design:** Same pane. The QL view's own controls (sheet tabs, slides) stay visible.
- **Feasibility:** full
- **Priority:** P0

#### PANE-086: HTML / MHT / web archive preview
- **Windows:** `.htm/.html/.mht/.mhtml` render in the preview pane (a legacy MSHTML-based handler). The October 2025 security update blocks previews for MOTW-marked files. The 2026 update adds a **"Preview anyway"** button for HTML files downloaded from the web, so the user can acknowledge the warning and preview.
- **Shortcut:** none
- **Mac:** `WKWebView` with `WKWebViewConfiguration.defaultWebpagePreferences.allowsContentJavaScript = false`, a `WKContentRuleList` blocking all network loads (`{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}`, plus blocking `file:` outside the file's folder), `loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())`, and no navigation (the `WKNavigationDelegate` cancels link clicks, which open in the default browser on ⌘-click instead). `.webarchive`: `load(data, mimeType: "application/x-webarchive", characterEncodingName: "utf-8", baseURL:)`. MHT: parse MIME multipart/related and convert it to a webarchive in memory (our own RFC 2557 parser). Quarantine check: `URLResourceValues.quarantineProperties` non-nil (or xattr `com.apple.quarantine` present) → the warning state (PANE-095) with "Preview anyway".
- **Design:** A banner "Remote content and scripts are blocked in preview." with "Load remote content" (per file, session-only).
- **Feasibility:** full (MHT via custom conversion)
- **Priority:** P1

#### PANE-087: Video and audio preview with playback
- **Windows:** Video (`.mp4`, `.wmv`, `.avi`, `.mkv` with codecs, `.mov`) and audio (`.mp3`, `.wma`, `.wav`, `.m4a`, `.flac`) play inline with transport controls (Windows Media Player preview handler) **(verify which formats have handlers on 25H2 without the legacy WMP)**. Playback stops when the selection changes.
- **Shortcut:** Space in the pane toggles play/pause **(verify)**
- **Mac:** AVKit `AVPlayerView` (`controlsStyle = .inline`, `showsFullScreenToggleButton = true`) with `AVPlayer(url:)`, which plays MP4/MOV/M4V/M4A/MP3/WAV/AIFF/CAF/FLAC (macOS 11+)/AAC/ALAC/HEVC/ProRes/AV1 (hardware-dependent). Unsupported containers (MKV, AVI, WMV, WebM partially) → "No preview available." plus a hint "Open with an app that supports this format". Audio shows the album art (`AVMetadataItem` artwork) and ID3 title/artist. Pause and release the player on selection change (`replaceCurrentItem(with: nil)`). No autoplay by default (preference "Autoplay media in preview", Windows parity = off **(verify Windows default)**).
- **Design:** Native AVKit inline controls with PiP support (Mac extra).
- **Feasibility:** full (container support differs from Windows: MKV/AVI/WMV partial)
- **Priority:** P0

#### PANE-088: Font preview
- **Windows:** `.ttf/.otf/.ttc/.fon` show a sample: the font name, the alphabet, digits and punctuation, and the sample sentence at increasing sizes (the same as the Font Viewer's first page) **(verify)**.
- **Shortcut:** none
- **Mac:** `CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)` → `CTFontCreateWithFontDescriptor` at sizes 12, 18, 24, 36, 48, 60, 72. Names via `CTFontCopyName(font, kCTFontFullNameKey / kCTFontVersionNameKey / kCTFontCopyrightNameKey)`. The sample text is localized ("The quick brown fox jumps over the lazy dog" / "Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich"). Collections (.ttc) get a face picker. Install button: `CTFontManagerRegisterFontURLs([url] as CFArray, .user, true, nil)` (Font Book-like). QLPreviewView also renders fonts.
- **Design:** A clean specimen view with a face selector and an "Install Font" button.
- **Feasibility:** full
- **Priority:** P1

#### PANE-089: Email preview (.eml, .msg)
- **Windows:** `.eml` previews with header fields (From, To, Subject, Date) and the body, through the Windows Mail/Outlook handler. `.msg` needs Outlook.
- **Shortcut:** none
- **Mac:** `.eml` (`com.apple.mail.email`): QLPreviewView renders it through Mail's Quick Look generator. It is also parsed with our MIME parser for a consistent header block and an attachments list (save or open attachments via a temp directory). `.emlx`: the same after stripping the byte-count prefix line. `.msg`: parse the Compound File Binary (MS-CFB) + MS-OXMSG properties (`PidTagSubject`, `PidTagSenderName`, `PidTagBody`, `PidTagHtml`, attachments) with our own reader (P2).
- **Design:** The header block is rendered as in Mail's message viewer, with the body as sanitized HTML (same WKWebView restrictions as PANE-086).
- **Feasibility:** full (.eml), partial (.msg via custom parser)
- **Priority:** P2

#### PANE-090: Shortcut, alias and internet shortcut preview
- **Windows:** `.lnk` shortcut: the preview pane shows the target's preview or "No preview available." `.url` internet shortcuts render the target web page in the preview pane in older versions **(verify, likely removed)**.
- **Shortcut:** none
- **Mac:** Alias/bookmark file: `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])` → preview the target, with a banner "Alias of <path>". Symlink: `destinationOfSymbolicLink(atPath:)`. `.webloc`: `PropertyListSerialization` → the `URL` key → show a link card with the URL and favicon (no network fetch unless the user opts in). `.url` (INI `[InternetShortcut] URL=`): the same. `.lnk` on SMB shares: parse MS-SHLLINK (LinkTargetIDList, LinkInfo LocalBasePath/NetName, StringData) and show "Shortcut to C:\…" (target not resolvable on the Mac unless it maps to a mounted share).
- **Design:** A link card: icon, target path (clickable), "Show Original" button.
- **Feasibility:** full (alias/symlink/webloc), partial (.lnk display only)
- **Priority:** P1

#### PANE-091: Markdown, SVG, JSON, XML and CSV preview (PowerToys add-ons parity)
- **Windows:** PowerToys File Explorer add-ons: Markdown (rendered, with a warning bar when images or scripts are blocked), SVG (rendered), source code (Monaco), PDF, G-code (embedded thumbnail), QOI images, and optional thumbnails for STL/SVG/PDF/QOI/G-code. CSV previews as text by default.
- **Shortcut:** none
- **Mac:** Markdown: swift-cmark (Apple's cmark-gfm fork, SwiftPM) → HTML → sandboxed WKWebView (PANE-086 rules), with GitHub-like CSS in light and dark variants. SVG: WKWebView (scripts off), or `NSImage` on macOS 14+ **(verify)**. CSV/TSV: `NSTableView` with a delimiter sniffer (comma/semicolon/tab, quoted fields per RFC 4180), the first row as a header toggle, the first 10,000 rows. JSON: a collapsible tree (`NSOutlineView`) with a raw-text toggle. XML/plist: an outline view, with `PropertyListSerialization` for binary plists (a Mac extra: binary plists become readable). G-code: extract the embedded thumbnail (`; thumbnail begin` base64 block). QOI: our own tiny decoder (the spec is 300 lines).
- **Design:** A segmented control "Rendered | Source" for Markdown, SVG, JSON and XML.
- **Feasibility:** full
- **Priority:** P1

#### PANE-092: 3D model preview (STL, OBJ, USDZ, glTF)
- **Windows:** PowerToys shows STL thumbnails. The 3D Viewer app provided previews in older Windows versions (removed).
- **Shortcut:** none
- **Mac:** QLPreviewView renders `.usdz`/`.usda`/`.reality` natively. Model I/O `MDLAsset(url:)` loads `.stl/.obj/.ply/.abc/.usd`, displayed in a RealityKit `RealityView` (macOS 15+) or SceneKit `SCNView` (soft-deprecated since 2025, so prefer RealityKit) with orbit controls. glTF/GLB: Model I/O cannot load it. Use RealityKit loading on macOS 26 if supported **(verify)**, otherwise a small built-in glTF 2.0 loader (P2).
- **Design:** An orbitable view with a "Reset view" button.
- **Feasibility:** full (glTF partial)
- **Priority:** P2

#### PANE-093: Archive contents preview (Mac extra)
- **Windows:** The preview pane shows "No preview available." for .zip (the folder view is used instead). Not a Windows preview feature.
- **Shortcut:** none
- **Mac:** List the archive entries (name, size, modified) via `bsdtar -tvf` (`/usr/bin/bsdtar`) or our ZIP central-directory reader for .zip, in a read-only `NSOutlineView`, plus the compressed/uncompressed totals.
- **Design:** A tree of entries with an "Extract All…" button.
- **Feasibility:** full
- **Priority:** P2

#### PANE-094: Preview states and messages (empty, unsupported, error, large)
- **Windows:** Nothing selected: "Select a file to preview." Unsupported type or folder: "No preview available." A handler failure shows "This file can't be previewed because of an error with the following previewer: <handler name>" **(verify exact wording)**. Preview handlers can also block ("This file can't be previewed because there is no previewer installed for it" **(verify)**). Multiple selection: no content preview (the pane falls back to its placeholder state) **(verify: Windows may preview the focused item)**.
- **Shortcut:** none
- **Mac:** A `PreviewState` enum: `.empty`, `.loading`, `.content(renderer)`, `.unsupported`, `.error(String)`, `.blockedQuarantine`, `.tooLarge(size)`, `.multiple(count)`, `.folder(url)`, `.offline` (dataless cloud file: "This file is stored in iCloud. Download it to preview." with a "Download" button), `.noPermission` ("MacExplorer doesn't have permission to read this file." with an "Open Privacy Settings" button when TCC denied it).
- **Design:** Centered secondary-label text with a large SF Symbol (`doc.questionmark`, `exclamationmark.triangle`). Strings are exactly the Windows ones (localized: de "Keine Vorschau verfügbar.", "Wählen Sie die Datei aus, die in der Vorschau angezeigt werden soll." **(verify)**).
- **Feasibility:** full
- **Priority:** P0

#### PANE-095: Preview security for downloaded files (Mark of the Web / quarantine)
- **Windows:** Since the October 14, 2025 security updates, File Explorer disables preview for files with Mark of the Web from the Internet zone (and for files on Internet-zone shares). The preview pane shows: "The file you are attempting to preview could harm your computer. If you trust the file and the source you received it from, open it to view its contents." The fix is Properties > **Unblock** (takes effect after the next sign-in, according to Microsoft support) or adding the share to the Intranet/Trusted zone. The 2026 update (KB5124010) relaxed this: **non-HTML files such as PDFs preview automatically again**, and HTML files show a **"Preview anyway"** button. The reason is NTLM hash leakage through external resource references (`<link>`, `src`) during preview.
- **Shortcut:** none
- **Mac:** Detect quarantine through `URLResourceValues.quarantineProperties` (`kLSQuarantineAgentNameKey`, `kLSQuarantineDataURLKey`, `kLSQuarantineOriginURLKey`, `kLSQuarantineTypeKey`) or the xattr `com.apple.quarantine`. Policy (default = Windows 2026 behaviour): quarantined HTML/MHT/SVG/Markdown (active or remote-referencing formats) → warning with "Preview anyway". Everything else previews, because our renderers never fetch remote resources (WKWebView content rules block network; QL is sandboxed by the system). "Unblock" in Properties removes the quarantine (PANE-118) and takes effect immediately.
- **Design:** A warning view with the SF Symbol `exclamationmark.shield`, the Windows text (localized), and the buttons "Preview Anyway" and "Open". Settings > Preview > "Block previews of downloaded web files" (default on).
- **Feasibility:** full
- **Priority:** P0

#### PANE-096: "Show preview handlers in preview pane" option
- **Windows:** *Folder Options > View > Advanced settings > "Show preview handlers in preview pane"* (default on). When off, the preview pane shows only image thumbnails, not rich previews such as text, PDF or Office.
- **Shortcut:** none
- **Mac:** A boolean that restricts the renderer set to `ImageRenderer` + the thumbnail fallback.
- **Design:** Settings > Preview > "Show rich previews (documents, media, text)".
- **Feasibility:** full
- **Priority:** P2

#### PANE-097: Preview of folders and multiple items
- **Windows:** A folder shows "No preview available." (Windows 11 does not render folder contents in the preview pane **(verify)**).
- **Shortcut:** none
- **Mac:** Mac extra option: a folder preview showing the item count and a thumbnail mosaic of the first 9 images. Multiple items: show the focused item (Finder Preview-pane behaviour) or the count state, set by the preference "When multiple items are selected: Preview the focused item | Show selection summary" (default: Windows-like summary).
- **Design:** Keep the Windows default. The Mac behaviour is optional.
- **Feasibility:** full
- **Priority:** P2

#### PANE-098: Interaction inside the preview (select, copy, zoom, scroll, drag)
- **Windows:** Text can be selected and copied in text and PDF previews. The Office handlers allow scrolling, sheet switching and slide switching. Media has play controls. Previews are read-only. Clicking into the pane gives it focus (F6 cycles).
- **Shortcut:** `Ctrl+C` → `⌘C`, `Ctrl+A` → `⌘A` inside the pane
- **Mac:** First-responder handling: the pane accepts focus only on click. The file-list shortcuts (⌘C copying files) apply when the file list has focus, and ⌘C copies the text selection when the preview has focus. Dragging from the preview (image/text) uses `NSDraggingSource` (Mac extra: drag the image out as a file promise).
- **Design:** A focus ring on the pane when focused. `Esc` returns focus to the file list.
- **Feasibility:** full
- **Priority:** P1

#### PANE-099: Preview performance, cancellation and file locking
- **Windows:** Preview handlers run out of process (prevhost.exe). They are a well-known cause of "The action can't be completed because the file is open in another program" errors when renaming or deleting a file that is being previewed, and of pane hangs on large or network files.
- **Shortcut:** none
- **Mac:** All loading happens off the main thread. Opening files uses `FileHandle`/memory mapping (`Data(contentsOf:options: .alwaysMapped)` only for local files), with **no advisory locks**. Close file descriptors as soon as rendering finishes, so previews never block rename, move or delete (macOS does not use mandatory locks, but keeping descriptors open on SMB can block the server-side rename). QLPreviewView renders out of process by design. Timeouts: 10 s on network volumes, then "Preview is taking too long" with a Retry button. Cancel on selection change.
- **Design:** A spinner after 300 ms. Never freeze the UI.
- **Feasibility:** full
- **Priority:** P0

### Status bar and info tips

#### PANE-100: Status bar visibility
- **Windows:** A thin bar at the bottom of the window. It is controlled by *Folder Options > View > "Show status bar"* (default on).
- **Shortcut:** Windows: none. Mac `⌘/` (Finder "Show/Hide Status Bar").
- **Mac:** A bottom accessory view in each tab's content, or `NSWindow.setContentBorderThickness(24, for: .minY)` + `setAutorecalculatesContentBorderThickness(false, for: .minY)` with a custom `NSView`. On macOS 26 use a bottom bar with the system glass/material appearance. State in `@AppStorage("showStatusBar")`.
- **Design:** View > "Show Status Bar ⌘/".
- **Feasibility:** full
- **Priority:** P0

#### PANE-101: Item count
- **Windows:** The left part shows "N items" (singular "1 item") for the current view, counting visible items (respecting hidden-item settings and the active filter/search). While a folder is loading it shows "Working on it…" in the file list (not the status bar). Network folders update as they enumerate.
- **Shortcut:** none
- **Mac:** Bound to the file list's arranged-object count. Use `String(localized:)` with the plural variations of the String Catalog (`"%lld items"` with .stringsdict-style plural rules) so German gets "1 Element" / "5 Elemente".
- **Design:** Text in the secondary label color, 11 pt.
- **Feasibility:** full
- **Priority:** P0

#### PANE-102: Selection count and size
- **Windows:** With a selection: "N items selected" followed by the total size of the selected **files**, e.g. "3 items selected  4.21 MB". Folder sizes are not summed (a folder-only selection shows just the count **(verify mixed selection behaviour)**). Sizes use Windows units (1 KB = 1024 bytes, 3 significant digits: "4.21 MB", "12.3 MB", "123 MB"). It updates live while selecting. Windows 10 also showed "State: Shared" for shared folders **(verify)**.
- **Shortcut:** none
- **Mac:** Sum `URLResourceValues.totalFileSize` (logical size, including resource forks) of the selected non-directory items. Packages (.app) are counted recursively in the background (they are "files" to the Mac user). Format through a `ByteSizeFormatter` wrapper with the preference "Size units: Decimal (macOS, 1 KB = 1000 bytes) | Binary (Windows, 1 KB = 1024 bytes)". Default decimal (macOS convention), with Windows-style 3-significant-digit precision in both modes.
- **Design:** "3 items selected · 4.2 MB" with separator dots. The optional "Calculate folder sizes in selection" appends "(including folders: 1.2 GB)" after asynchronous computation.
- **Feasibility:** full
- **Priority:** P0

#### PANE-103: View switch buttons in the status bar
- **Windows:** Two toggle buttons on the right of the status bar: **Details** (tooltip "Displays information about each item in the window.") and **Large icons** (tooltip "Display items by using large thumbnails.") **(verify Windows 11 tooltip text)**. They correspond to `Ctrl+Shift+6` and `Ctrl+Shift+2`.
- **Shortcut:** Windows `Ctrl+Shift+6` / `Ctrl+Shift+2`. Mac: the view-mode shortcuts are defined in the View area. `⌘⇧3`, `⌘⇧4` and `⌘⇧5` are system screenshot shortcuts, so Windows' `Ctrl+Shift+1…8` cannot map to `⌘⇧1…8`. Proposal: `⌃⌘1…8` (or `⌘1`/`⌘2` for list/icons, Finder style).
- **Mac:** An `NSSegmentedControl` (`.selectOne`, two segments with the SF Symbols `list.bullet` and `square.grid.2x2`) bound to the tab's view mode.
- **Design:** Small, trailing, borderless segmented control. Tooltips localized.
- **Feasibility:** full
- **Priority:** P1

#### PANE-104: Status bar Mac extras (free space, background progress, zoom slider)
- **Windows:** Not in Windows 10/11 (free disk space was removed from the status bar in Windows 7).
- **Shortcut:** none
- **Mac:** Free space: `volumeAvailableCapacityForImportantUsage` of the current folder's volume ("58.3 GB available", as in Finder). The icon size slider in icon views (the Finder status bar has one). Background file operation mini-progress (click to open the operations window).
- **Design:** "35 items, 58.3 GB available" (Finder parity). Each extra has its own toggle in Settings > Status bar.
- **Feasibility:** full
- **Priority:** P2

#### PANE-105: Pop-up info tips (hover tooltips) for items
- **Windows:** *Folder Options > View > "Show pop-up description for folder and desktop items"* (default on). Hovering an item shows an info tip with type-specific properties (the file type's InfoTip property list). Examples: a file shows "Type: PNG File / Dimensions: 1920 x 1080 / Size: 1.20 MB"; a document shows "Type: Microsoft Word Document / Authors: … / Size: … / Date modified: …". A folder shows "Date created: 1/2/2025 3:04 PM", plus "Size: 2.40 MB", "Folders: A, B, C", "Files: a.txt, b.txt, …" when *"Display file size information in folder tips"* is on (default on), and "Empty folder" for empty folders. A drive shows "Space free: 50.1 GB / Total size: 237 GB". Delay ≈ the system hover time. Folder size tips are computed with a time limit (they are omitted for huge folders).
- **Shortcut:** none
- **Mac:** `NSTableView`/`NSCollectionView` tooltips through `view.addToolTip(_:owner:userData:)` or a custom hover popover with an async computed string (NSToolTip does not update asynchronously, so use a custom `NSPanel` tooltip window that updates when the folder scan finishes). Folder scan: `FileManager.enumerator` limited to a 500 ms budget, listing the first 3 or so folder and file names, sorted with `localizedStandardCompare`.
- **Design:** A Mac tooltip look (small, system font). Both settings are available in Settings > View. The same content feeds VoiceOver help (`accessibilityHelp`).
- **Feasibility:** full
- **Priority:** P1

### Properties: invocation and dialog framework

#### PANE-106: Opening Properties
- **Windows:** `Alt+Enter`, **Alt+double-click** on an item, context menu "Properties" (last item of the modern and classic menus), the command bar "…" > Properties (Windows 11) or Home tab > Properties (Windows 10 ribbon, with a split button: Properties / Remove properties), and the Details pane "Properties" link. It works for files, folders, drives, multiple selections, the current folder (background context menu > Properties, or `Alt+Enter` with nothing selected **(verify)**), and special shell objects (This PC, Network, Recycle Bin, Libraries).
- **Shortcut:** Windows `Alt+Enter`, Alt+double-click. Mac **`⌘I`** (Finder Get Info), with `⌥↩` accepted as an alias. Alt+double-click → `⌥`-double-click conflicts with Finder's "open and close the current window". Offer the preference "⌥-double-click shows Properties (Windows)" (default on in Windows mode).
- **Mac:** A `PropertiesWindowController` factory taking `[ItemRef]` (file URLs, volume URLs, virtual locations). With nothing selected, it targets the current folder.
- **Design:** File menu "Get Info ⌘I" (de "Informationen"), with the alternate label "Properties" in Windows-terminology mode. The context-menu item goes last, as in Windows.
- **Feasibility:** full
- **Priority:** P0

#### PANE-107: Properties dialog framework (tabs, OK/Cancel/Apply, modeless, multiple instances)
- **Windows:** A modeless dialog titled "<name> Properties" (multi-selection: "<first>, <second>, … Properties"). The tab set depends on the object type and on installed shell extensions. For a file: General, Security, Details, Previous Versions (+ Compatibility for executables, Digital Signatures for signed files, Custom for some Office formats). For a folder: General, Sharing, Security, Previous Versions, Customize (+ Location for known folders). For a drive: General, Tools, Hardware, Sharing, Security, Previous Versions, Quota (+ ReadyBoost, Customize for non-system drives). Buttons: **OK**, **Cancel**, **Apply** (Apply is disabled until something changes). Several dialogs can be open at once, and opening Properties again for the same item focuses the existing dialog **(verify)**. `Ctrl+Tab`/`Ctrl+Shift+Tab` switch tabs, Enter = OK, Esc = Cancel. The dialog is not resizable, except that the Details tab is in a fixed-size dialog. It is DPI-aware.
- **Shortcut:** Mac: `⌃Tab`/`⌃⇧Tab` and `⌘⇧]`/`⌘⇧[` switch tabs. Return = OK, Esc or `⌘.` = Cancel. `⌘W` closes (same as Cancel when there are unapplied changes, after a "Discard changes?" confirmation).
- **Mac:** `NSWindowController` + `NSTabViewController` (`tabStyle = .segmentedControlOnTop` for Windows-like tabs in Mac style), each tab a SwiftUI view hosted via `NSHostingController`. The view model is `PropertiesModel` with `pendingChanges` and `apply()`. A registry `[ItemRef: PropertiesWindowController]` prevents duplicates. The window has `isReleasedWhenClosed = false`. If the item is moved or renamed while the dialog is open, it is tracked by `fileResourceIdentifier`/bookmark and the title updates. If it is deleted, the dialog shows "The item no longer exists" and disables Apply.
- **Design:** Mac buttons at the bottom right: [Apply] … [Cancel] [OK], with OK as the default button (accent). An optional "Mac mode" makes changes apply instantly (the Finder Get Info style, no buttons). The default follows Windows semantics (OK/Cancel/Apply), because that is what the user asked for.
- **Feasibility:** full
- **Priority:** P0

#### PANE-108: Renaming from the General tab (including the extension change warning)
- **Windows:** The first field of the General tab is an editable name box next to the icon. Applying a new name renames the item. Changing the extension triggers the dialog "Rename": "If you change a file name extension, the file might become unusable. Are you sure you want to change it?" [Yes] [No]. The same invalid-character rules and conflict dialog apply as for inline rename. Drive properties edit the volume label instead.
- **Shortcut:** none
- **Mac:** `FileManager.moveItem(at:to:)` (same directory). The extension-change check compares `pathExtension` values, and with `hasHiddenExtension` in mind. Volume label → PANE-144.
- **Design:** An `NSTextField` with the name, and an alert with the Windows text (localized). The "Hide extension" check box sits near it (PANE-119).
- **Feasibility:** full
- **Priority:** P0

### Properties: file General tab

#### PANE-109: Type of file and icon
- **Windows:** "Type of file: Text Document (.txt)", i.e. the friendly type name plus the extension in parentheses. A folder shows "Type: File folder", a shortcut "Type of file: Shortcut (.lnk)", a file without an association "Type of file: File" or "<EXT> File (.ext)". The large icon is shown at the top left.
- **Shortcut:** none
- **Mac:** `URLResourceValues.localizedTypeDescription` ("Plain Text Document") plus `" (.\(ext))"`. `contentType.localizedDescription`. Folder: "Folder" (de "Ordner"), mapped from Windows' "File folder" (de "Dateiordner"; use the Mac-native term in Mac mode and "File folder" in Windows mode). Icon: `NSWorkspace.shared.icon(forFile:)` at 32 pt.
- **Design:** The label order follows Windows: "Type of file:", "Opens with:", "Location:", "Size:", "Size on disk:", "Created:", "Modified:", "Accessed:", "Attributes:", with right-aligned labels in a `Grid` (Mac form layout).
- **Feasibility:** full
- **Priority:** P0

#### PANE-110: Opens with and Change…
- **Windows:** "Opens with: [app icon] Notepad [Change...]". Change opens the "How do you want to open .txt files from now on?" app picker (Windows 11: "Select an app to open this .txt file" with "Always"/"Just once"; from Properties it sets the default for the type). The setting is per file extension.
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.urlForApplication(toOpen: url)` for the current default. Candidates: `NSWorkspace.shared.urlsForApplications(toOpen: url)` (macOS 12+). Change for all files of the type: `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: contentType)` (macOS 12+, async/throws). Change for this file only (the Finder "Open with" per-file choice): `NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenFileAt: url)` (macOS 12+). Offer both: "Change for this file" and "Change for all .txt files" (the Windows behaviour is per type). App picker sheet: a list of candidates with icons plus "Other…" (`NSOpenPanel` in /Applications, `allowedContentTypes = [.application]`).
- **Design:** The pop-up button "Open with: [TextEdit ▾]" (Finder Get Info style) plus "Change All…" (Finder button name), with the Windows "Change…" wording in Windows mode.
- **Feasibility:** full
- **Priority:** P0

#### PANE-111: Location
- **Windows:** "Location: C:\Users\Alex\Documents" (the parent folder path, selectable text, no link). For items in libraries the real folder path is shown.
- **Shortcut:** none
- **Mac:** `url.deletingLastPathComponent().path` shown in POSIX form. Preference "Show paths as: POSIX (/Users/…) | Finder style (Macintosh HD ▸ Users ▸ …)". Selectable (`textSelection(.enabled)`), with a context "Copy" and a click-to-navigate (Mac extra).
- **Design:** Abbreviate with `~` only in the display, and copy the full path.
- **Feasibility:** full
- **Priority:** P0

#### PANE-112: Size and Size on disk
- **Windows:** "Size: 1.50 MB (1,573,376 bytes)" and "Size on disk: 1.50 MB (1,576,960 bytes)". The friendly value has 3 significant digits in binary units (KB/MB/GB/TB, 1024-based) and the exact byte count is in parentheses with thousands separators. Size on disk accounts for cluster allocation, NTFS compression, sparse files, and resident MFT files ("0 bytes" for tiny files) as well as cloud placeholders (0 bytes on disk for online-only files).
- **Shortcut:** none
- **Mac:** Size = `URLResourceValues.totalFileSize` (data + resource fork) or `fileSize` (data fork only; preference). Size on disk = `totalFileAllocatedSize`. Notes: APFS clones share blocks, so the allocated size can overstate real usage; decmpfs-compressed files (UF_COMPRESSED) show a smaller allocation; dataless (cloud) files show ≈ 0. Packages are summed recursively. Formatting: `ByteCountFormatter` (`countStyle = .file` for decimal or `.binary`, `allowsNonnumericFormatting = false`, `includesActualByteCount = false`) plus `NumberFormatter` (`.decimal`) for the exact count → "1.6 MB (1,573,376 bytes)". Match Windows' 3-significant-digit rule through a custom formatter when "Windows units" is chosen.
- **Design:** The same two lines, with the German format "1,50 MB (1.573.376 Bytes)" handled through `Locale.current`.
- **Feasibility:** full
- **Priority:** P0

#### PANE-113: Created, Modified and Accessed timestamps
- **Windows:** "Created: Monday, January 6, 2025, 3:14:15 PM", "Modified: …", "Accessed: …" in the long date format with seconds (user locale). Accessed may equal Modified when NTFS last-access updates are disabled (the default on large volumes).
- **Shortcut:** none
- **Mac:** `creationDate`, `contentModificationDate`, `contentAccessDate` (macOS updates atime lazily; APFS "strictatime" is off). Mac extras: "Date added" (`addedToDirectoryDate`), "Last opened" (`kMDItemLastUsedDate`), "Attribute modified" (`attributeModificationDate`). Formatting: `Date.FormatStyle(date: .complete, time: .standard)` with the current locale. Editing timestamps (a Mac extra, P2, not in Windows): `URLResourceValues.creationDate` and `contentModificationDate` are settable.
- **Design:** Windows order (Created, Modified, Accessed), then a "More dates" disclosure for the Mac extras.
- **Feasibility:** full
- **Priority:** P0

#### PANE-114: Attributes Read-only and Hidden
- **Windows:** Check boxes "Read-only" and "Hidden" (plus "Advanced..." on NTFS, or an "Archive" check box on FAT volumes that do not support compression or encryption). For files these are real attributes. For folders, "Read-only" is a tri-state that means "only applies to files in folder" (PANE-135). Applying Hidden to a folder asks whether to apply it to subfolders and files (PANE-136).
- **Shortcut:** none
- **Mac:** **Read-only** maps to the **Locked** flag (UF_IMMUTABLE, `URLResourceValues.isUserImmutable`, settable; Finder "Locked"), which blocks modification, rename and deletion like Windows read-only in practice. An alternative mapping is removing POSIX write bits (`FileManager.setAttributes([.posixPermissions: …])`). Recommended: Read-only = Locked, with a tooltip explaining "Locked items can't be changed, renamed, or deleted." **Hidden** = UF_HIDDEN (`URLResourceValues.isHidden`, settable). Note: dot-prefixed names are always hidden and cannot be unhidden without renaming, so the check box is checked and disabled with the tooltip "Hidden because the name begins with a period". Also offer "System" via `SF_…` flags (not settable without root, so not applicable).
- **Design:** "Attributes: [ ] Read-only (Locked) [ ] Hidden [Advanced…]". A Mac user expects "Locked", so show "Read-only (Locked)" in Windows mode and "Locked" in Mac mode.
- **Feasibility:** full
- **Priority:** P0

#### PANE-115: Advanced Attributes: archive and index
- **Windows:** The "Advanced Attributes" dialog. "File attributes": [ ] File is ready for archiving, [ ] Allow this file to have contents indexed in addition to file properties. "Compress or Encrypt attributes": [ ] Compress contents to save disk space, [ ] Encrypt contents to secure data [Details]. OK/Cancel. For folders the wording is "Folder is ready for archiving" and "Allow files in this folder to have contents indexed in addition to file properties", plus the apply-to-subfolders confirmation.
- **Shortcut:** none
- **Mac:** Archive bit: no macOS equivalent. Map it to "Include in Time Machine backups" (inverse of `URLResourceValues.isExcludedFromBackup`, settable; Time Machine sticky exclusion) as the closest backup-related attribute, clearly labelled. Index: files cannot be excluded individually from Spotlight. For folders, create the `.metadata_never_index` marker file (honoured on external volumes; on the boot volume only Spotlight Privacy in System Settings works, so offer a deep link `x-apple.systempreferences:com.apple.Spotlight-Settings.extension`). Rename trick: appending `.noindex` to a folder name excludes it (a documented Spotlight behaviour), offered with an explanation.
- **Design:** The "Advanced…" sheet with the Mac-relevant check boxes: "Include in Time Machine backups", "Allow Spotlight to index this folder" (folders only), "Compress contents to save disk space", and "Encrypt contents" (disabled, with an info button).
- **Feasibility:** partial (no archive bit; per-file index exclusion not possible)
- **Priority:** P2

#### PANE-116: Advanced Attributes: compress contents
- **Windows:** NTFS compression (LZNT1). Compressed files show in **blue** when "Show encrypted or compressed NTFS files in color" is on (default on). Size on disk shrinks.
- **Shortcut:** none
- **Mac:** APFS/HFS+ transparent compression (decmpfs, UF_COMPRESSED flag, `stat.st_flags & UF_COMPRESSED`). Compress with `ditto --hfsCompression src tmp && replace` (built-in, supports LZFSE/zlib), or with the `AppleFSCompression` private API (not allowed). Implementation: `ditto --hfsCompression --nocache` into a temporary sibling, verify, then `FileManager.replaceItemAt` preserving metadata. Decompress: `ditto --nohfsCompression`. Compressed files must not be written in place by our app. Only on APFS/HFS+ local volumes. The compressed state is shown in blue (the "Show compressed files in color" preference, Windows parity).
- **Design:** The check box plus a note "Compression is transparent. Files are decompressed when modified by apps." Progress for folders.
- **Feasibility:** partial (via ditto; apps rewriting the file decompress it)
- **Priority:** P2

#### PANE-117: Advanced Attributes: encrypt contents (EFS)
- **Windows:** EFS per-file encryption tied to the user certificate. Files show in **green**. "Details" lists the users who can access the file and the recovery certificates. The prompt "Encrypt the file and its parent folder (recommended) / Encrypt the file only" appears.
- **Shortcut:** none
- **Mac:** No per-file OS encryption (FileVault is volume-level). APFS supports per-file keys internally, but there is no public API. Alternatives: show the FileVault status of the volume ("This file is on an encrypted volume (FileVault)"), or "Create Encrypted Disk Image…" via `hdiutil create -encryption AES-256 -srcfolder` (a password sheet, then `-stdinpass`).
- **Design:** The check box is disabled, with "Encryption is managed per disk on macOS. This disk is encrypted: Yes/No." and a button "Create Encrypted Disk Image…".
- **Feasibility:** not-applicable (no per-file EFS; alternatives offered)
- **Priority:** P2

#### PANE-118: Security: Unblock (Mark of the Web)
- **Windows:** For files with a Zone.Identifier ADS (downloaded), the bottom of the General tab reads "Security: This file came from another computer and might be blocked to help protect this computer." [ ] Unblock. Applying it removes the ADS, which re-enables preview (PANE-095) and SmartScreen skips.
- **Shortcut:** none
- **Mac:** Quarantine: `URLResourceValues.quarantineProperties` shows the source ("Downloaded by Safari from https://example.com on …", from `kLSQuarantineAgentNameKey`, `kLSQuarantineOriginURLKey`/`kLSQuarantineDataURLKey`, `kLSQuarantineTimeStampKey`) and `kMDItemWhereFroms`. Unblock: set `quarantineProperties = nil` through `url.setResourceValues` (or `removexattr(path, "com.apple.quarantine", 0)`). For apps, clearing quarantine skips the Gatekeeper first-launch check, so show a warning: "Removing this protection lets the app open without the macOS security check. Only do this if you trust the source." The user's own files need no admin rights. Root-owned files → a privileged helper.
- **Design:** The same text (localized) with an "Unblock" check box, plus a "Where from:" row (Finder "More Info" parity).
- **Feasibility:** full
- **Priority:** P1

#### PANE-119: Mac-specific General extras (Finder Get Info parity)
- **Windows:** Not present in Windows. Included because Mac users rely on them and the app replaces Finder's Get Info.
- **Shortcut:** none
- **Mac:** "Hide extension" (`hasHiddenExtension`, settable), "Stationery pad" (Finder flag `kIsStationery` in FinderInfo via `com.apple.FinderInfo` xattr byte 8 bit 0x08 **(verify offset)**), Tags (`tagNames` via NSURL), Color label, "Where from" (`kMDItemWhereFroms`), "Last opened", "Version" and "Copyright" for apps (`Bundle(url:)?.infoDictionary["CFBundleShortVersionString"]`, `NSHumanReadableCopyright`), architecture (`Bundle.executableArchitectures`: Apple silicon / Intel / Universal), "Open using Rosetta" (read-only; there is no public setter, so it is informational only), "Prevent App Nap" (legacy, not applicable), "Comments" (Finder comment, PANE-075), and "Preview" thumbnail.
- **Design:** A collapsible "More Info" group below Attributes, plus a "Tags" token field at the top (Finder Get Info style).
- **Feasibility:** full (Rosetta setter not applicable)
- **Priority:** P1

### Properties: Security tab (permissions)

#### PANE-120: Security tab (basic view)
- **Windows:** "Object name: C:\Users\Alex\file.txt". "Group or user names:" is a list (e.g. SYSTEM, Alex (PC\Alex), Administrators (PC\Administrators), Authenticated Users, Users). "To change permissions, click Edit." [Edit...]. "Permissions for <selected>" is a grid with Allow/Deny check boxes (read-only here): Full control, Modify, Read & execute, **List folder contents** (folders only), Read, Write, Special permissions. "For special permissions or advanced settings, click Advanced." [Advanced]. If the user lacks the right: "You must have Read permissions to view the properties of this object. Click Advanced to continue."
- **Shortcut:** none
- **Mac:** Read the POSIX owner, group and mode through `FileManager.attributesOfItem` (`.ownerAccountName`, `.groupOwnerAccountName`, `.posixPermissions`) and the ACL through `acl_get_link_np(path, ACL_TYPE_EXTENDED)` → iterate `acl_get_entry`, with `acl_get_tag_type` (`ACL_EXTENDED_ALLOW`/`ACL_EXTENDED_DENY`), `acl_get_qualifier` (a `guid_t` → `mbr_uuid_to_id` → name via `getpwuid`/`getgrgid`), `acl_get_permset` + `acl_get_perm_np`, and `acl_get_flagset_np`. Principals list: the owner (POSIX user), the group (POSIX group), "everyone" (POSIX other), plus each ACL principal. Map the POSIX bits and ACL perms onto the Windows basic columns: Read = r (read_data/list, read attributes/extattr/security), Write = w (write_data/add_file, append/add_subdirectory, write attributes/extattr), Read & execute = r+x (execute/search), Modify = rwx+delete, Full control = all incl. change owner/write security, Special permissions = any other combination.
- **Design:** Keep the Windows layout, plus Finder's simplified "Sharing & Permissions" table (Name | Privilege: Read & Write / Read only / Write only (Drop Box) / No Access) as the default Mac view with a "Windows-style permissions" toggle. Both views edit the same data.
- **Feasibility:** full
- **Priority:** P1

#### PANE-121: Edit permissions dialog (add/remove principals)
- **Windows:** "Permissions for <name>": the same list with [Add...] [Remove], and an editable Allow/Deny grid. Add opens "Select Users or Groups" (object types, locations, "Enter the object names to select", [Check Names], [Advanced...] search). Apply writes the DACL. Errors: "Unable to save permission changes on X. Access is denied."
- **Shortcut:** none
- **Mac:** Principal picker: **`CBIdentityPicker`** (Collaboration.framework, the same picker Finder's "+" uses), with `allowsMultipleSelection = true` → `CBIdentity.uuidString` → the ACL qualifier. Write: `acl_init`, `acl_create_entry_np`, `acl_set_tag_type`, `acl_set_qualifier`, `acl_add_perm`, `acl_set_flagset_np`, then `acl_set_link_np(path, ACL_TYPE_EXTENDED, acl)`. POSIX: `chmod` through `FileManager.setAttributes([.posixPermissions: mode])`. Owner-only operations work for the user's own files. Others need root, through the privileged helper (PANE-126). Recursive "Apply to enclosed items" (Finder's gear menu) uses a background task with progress.
- **Design:** Mac sheet: a principals table with +/− below it and a privilege pop-up per row. The gear menu has "Apply to enclosed items…", "Make <user> the owner", and "Revert changes". Changes need an unlock (padlock button → authorization) for non-owned items, mirroring Finder's lock icon.
- **Feasibility:** full
- **Priority:** P1

#### PANE-122: Advanced Security Settings: Owner and Change
- **Windows:** The "Advanced Security Settings for X" dialog. "Name: C:\…". "Owner: Alex (PC\Alex) [Change]", which opens the user picker. For containers, "[ ] Replace owner on subcontainers and objects". Taking ownership requires admin (UAC shield on Change).
- **Shortcut:** none
- **Mac:** `chown` requires root except for group changes to groups the user belongs to (`FileManager.setAttributes([.groupOwnerAccountName: g])`). Owner change: the privileged helper (`SMAppService.daemon(plistName:)` registered LaunchDaemon plus an XPC service with a code-signing requirement check on both sides), running `lchown`/`fchownat` with `AT_SYMLINK_NOFOLLOW`, recursively for "Replace owner on subcontainers". Authorization: `AuthorizationCreate` + `AuthorizationCopyRights` with a custom right (`com.macexplorer.chown`, rule `authenticate-admin`) for per-operation admin prompts.
- **Design:** Owner row with a "Change…" button that shows a lock/shield badge when admin is required, and a Mac admin password prompt.
- **Feasibility:** full (helper required)
- **Priority:** P2

#### PANE-123: Advanced Security Settings: permission entries and inheritance
- **Windows:** Permissions tab: "For additional information, double-click a permission entry. To modify a permission entry, select the entry and click Edit (if available)." The table columns are **Type** (Allow/Deny), **Principal**, **Access** (Full control / Modify / Read & execute / Special), **Inherited from** (a parent path or "None"), and **Applies to** ("This folder, subfolders and files", "This folder only", "This folder and subfolders", "This folder and files", "Subfolders and files only", "Subfolders only", "Files only"). Buttons: [Add] [Remove] [View]/[Edit], [Disable inheritance] / [Enable inheritance]. The check box "Replace all child object permission entries with inheritable permission entries from this object". Disable inheritance asks "Block Inheritance. What would you like to do with the current inherited permissions?" with the choices "Convert inherited permissions into explicit permissions on this object." / "Remove all inherited permissions from this object." The entry editor shows the 13 advanced permissions: Full control, Traverse folder / execute file, List folder / read data, Read attributes, Read extended attributes, Create files / write data, Create folders / append data, Write attributes, Write extended attributes, Delete subfolders and files, Delete, Read permissions, Change permissions, Take ownership, plus "Only apply these permissions to objects and/or containers within this container" and "Show basic permissions".
- **Shortcut:** none
- **Mac:** The macOS ACL permissions map 1:1 to the Windows advanced permissions: `ACL_SEARCH`/`ACL_EXECUTE` (Traverse/execute), `ACL_LIST_DIRECTORY`/`ACL_READ_DATA`, `ACL_READ_ATTRIBUTES`, `ACL_READ_EXTATTRIBUTES`, `ACL_ADD_FILE`/`ACL_WRITE_DATA`, `ACL_ADD_SUBDIRECTORY`/`ACL_APPEND_DATA`, `ACL_WRITE_ATTRIBUTES`, `ACL_WRITE_EXTATTRIBUTES`, `ACL_DELETE_CHILD`, `ACL_DELETE`, `ACL_READ_SECURITY`, `ACL_WRITE_SECURITY`, `ACL_CHANGE_OWNER`, and `ACL_SYNCHRONIZE` (hidden). Inheritance flags: `ACL_ENTRY_INHERITED` (inherited from a parent: walk up to find the source → "Inherited from"), `ACL_ENTRY_FILE_INHERIT`, `ACL_ENTRY_DIRECTORY_INHERIT`, `ACL_ENTRY_LIMIT_INHERIT` (= "only apply … within this container"), `ACL_ENTRY_ONLY_INHERIT` (= "Subfolders and files only"), which gives all seven "Applies to" combinations. "Disable inheritance": set `ACL_FLAG_NO_INHERIT` on the ACL (`acl_get_flagset_np` on the ACL itself) and convert or remove the inherited entries. "Replace child entries": a recursive walk that rewrites child ACLs (keeping explicit entries only if the user chooses to), in the background. The POSIX mode is shown as a pseudo-entry "Owner/Group/Everyone (POSIX)". `chmod +a` semantics match through the same API.
- **Design:** A Mac table in a sheet, with the Windows labels (localized) because there is no Mac UI for ACLs (Finder hides ACL detail), so this is an advanced power-user feature.
- **Feasibility:** full
- **Priority:** P2

#### PANE-124: Advanced Security Settings: Effective Access
- **Windows:** The Effective Access tab: "User/Group: [Select a user]", optional device and claims, [View effective access] → a table "Effective access (✓/✗) | Permission | Access limited by (File Permissions / Share)".
- **Shortcut:** none
- **Mac:** For the current user, `faccessat(…, AT_EACCESS)` answers R/W/X directly, but finer rights (delete, change permissions, take ownership) must be computed. For any user: evaluate the POSIX mode plus ACL order (the first matching deny or allow per right, as macOS evaluates ACL entries in order before the POSIX bits), with group membership through `mbr_check_membership(userUUID, groupUUID, &isMember)`, and account for immutable flags and SIP-protected paths (`URLResourceValues.volumeIsReadOnly`; `sandbox_check` is not public, so detect SIP-protected locations with `csrutil`-style path lists: /System, /usr (except /usr/local), /bin, /sbin) and TCC (not computable per user, so note it).
- **Design:** The same table with "Limited by: ACL / POSIX / Locked / System Integrity Protection".
- **Feasibility:** partial (TCC and sandbox effects not computable)
- **Priority:** P2

#### PANE-125: Advanced Security Settings: Auditing
- **Windows:** The Auditing tab (SACL entries: Type Success/Fail, Principal, Access, Inherited from, Applies to). It requires admin, and the "Continue" button elevates.
- **Shortcut:** none
- **Mac:** No per-file audit ACLs. OpenBSM auditing is deprecated system-wide (Endpoint Security replaced it), so it is not applicable.
- **Design:** Omit the tab. Mention it in the documentation.
- **Feasibility:** not-applicable (no per-object SACLs on macOS)
- **Priority:** P2

#### PANE-126: Access-denied flows and elevation
- **Windows:** Opening a folder without rights shows "You don't currently have permission to access this folder. Click Continue to permanently get access to this folder." [Continue] (UAC, then Explorer adds an ACE for the user), or "You have been denied permission to access this folder. To gain access to this folder you will need to use the security tab." Security-tab edits needing admin show UAC shields.
- **Shortcut:** none
- **Mac:** Distinguish POSIX/ACL denial (EACCES/EPERM on `opendir`) from TCC denial (EPERM on protected locations while the app lacks consent; detect it by path class and by the absence of POSIX denial). POSIX: offer "Get access (adds a Read & Write ACL entry for you)" through the privileged helper with an admin prompt. TCC: "MacExplorer needs Full Disk Access to show this folder." [Open Privacy Settings] → `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`.
- **Design:** An inline empty-state view in the file list with the two variants and localized text.
- **Feasibility:** full
- **Priority:** P1

### Properties: Details tab (metadata)

#### PANE-127: Details tab property list
- **Windows:** A two-column list "Property | Value" grouped by headings, depending on type. **Description**: Title, Subject, Rating, Tags, Comments. **Origin**: Authors, Last saved by, Revision number, Version number, Program name, Company, Manager, Content created, Date last saved, Last printed, Total editing time. **Content**: Content status, Content type, Pages, Word count, Character count, Line count, Paragraph count, Template, Scale, Links dirty, Language. **Image**: Image ID, Dimensions, Width, Height, Horizontal resolution, Vertical resolution, Bit depth, Compression, Resolution unit, Color representation, Compressed bits/pixel. **Camera**: Camera maker, Camera model, F-stop, Exposure time, ISO speed, Exposure bias, Focal length, Max aperture, Metering mode, Subject distance, Flash mode, Flash energy, 35mm focal length. **Advanced photo**: Lens maker, Lens model, Flash maker, Flash model, Camera serial number, Contrast, Brightness, Light source, Exposure program, Saturation, Sharpness, White balance, Photometric interpretation, Digital zoom, EXIF version. **GPS**: Latitude, Longitude, Altitude. **Media** (audio): Contributing artists, Album artist, Album, Year, #, Genre, Length, Bit rate, Publisher, Encoded by, Author URL, Copyright, Composers, Conductors, Group description, Mood, Part of set, Initial key, Beats-per-minute, Protected, Part of a compilation. **Video**: Length, Frame width, Frame height, Data rate, Total bitrate, Frame rate, and Audio: Bit rate, Channels, Audio sample rate. **File**: Name, Item type, Folder path, Date created, Date modified, Size, Attributes, Availability, Offline status, Shared with, Owner, Computer. The link "Remove Properties and Personal Information" is at the bottom.
- **Shortcut:** none
- **Mac:** The PropertyProvider stack from PANE-071. Key mapping, for example: Dimensions = `kCGImagePropertyPixelWidth × PixelHeight`; resolution = `kCGImagePropertyDPIWidth/Height`; Bit depth = `kCGImagePropertyDepth`; Color representation = `kCGImagePropertyColorModel` + `ProfileName`; Camera = `kCGImagePropertyTIFFMake/Model`; F-stop = `kCGImagePropertyExifFNumber`; Exposure = `ExposureTime` (formatted "1/250 sec."); ISO = `ISOSpeedRatings`; Focal length = `FocalLength` ("50 mm"); 35 mm = `FocalLenIn35mmFilm`; Flash = `Flash` bitfield decoded ("No flash, compulsory"); Metering = `MeteringMode` names; Lens = `kCGImagePropertyExifLensMake/LensModel`; GPS = `kCGImagePropertyGPSLatitude` + `LatitudeRef` → "48; 8; 12.345" (Windows DMS format with semicolons **(verify)**), plus a "Show in Maps" link (`maps://?ll=`). Audio: `AVMetadataItem` for `.commonIdentifierTitle`, `.id3MetadataBand`, `.iTunesMetadataAlbumArtist`, etc., and `AVAssetTrack.estimatedDataRate`. Office: core.xml/app.xml. PDF: `documentAttributes` (Title, Author, Subject, Keywords, Creator = Program name, Producer, CreationDate, ModDate) + `pageCount`. Spotlight fallback: every `kMDItem*` attribute present, shown in a "More (Spotlight)" group (a Mac extra).
- **Design:** A `Table` with the columns Property | Value and group header rows. Values are selectable and ⌘C copies "Property: Value". Headings are localized.
- **Feasibility:** full
- **Priority:** P1

#### PANE-128: Editing properties in the Details tab
- **Windows:** Editable values show a text box on click (a star widget for Rating). Changes are written on Apply/OK through the property handler. Unsupported formats show the values read-only. Multi-selection edits apply to all files (PANE-143).
- **Shortcut:** none
- **Mac:** The same writers as PANE-075 (tags, rating, title, authors, comments, date taken, audio fields, GPS clear/set), applied on Apply/OK. Validation per field: a year is numeric, a track number is "n" or "n/m".
- **Design:** An inline `TextField` on double-click, or single-click on a selected row (Mac table editing convention).
- **Feasibility:** full (coverage per format)
- **Priority:** P1

#### PANE-129: Remove Properties and Personal Information
- **Windows:** The "Remove Properties" dialog: ( ) "Create a copy with all possible properties removed" (creates "<name> - Copy.<ext>"), or (•) "Remove the following properties from this file:" with a check list (Property | Value) and [Select All], OK/Cancel. Only properties that the handler can remove are listed. It works for multiple files.
- **Shortcut:** none
- **Mac:** Images: `CGImageDestinationCopyImageSource` with `kCGImageDestinationMetadata` = a filtered `CGImageMetadata` (delete tags via `CGImageMetadataRemoveTagWithPath`), plus `kCGImageMetadataShouldExcludeGPS: true` for GPS. A full strip: `CGImageDestinationAddImageFromSource` with the EXIF/GPS/IPTC/TIFF dictionaries set to `kCFNull` (this may recompress some formats, so warn). PDF: clear `documentAttributes` and XMP metadata (PDFKit cannot remove the XMP stream, so a fallback rewrites it with `CGPDFContext` + `kCGPDFContextAuthor` = nil, P2). Office: blank the core.xml creator/lastModifiedBy/company/manager/dates. Audio: remove ID3 frames. Also offer removing macOS extended attributes that carry personal data: `com.apple.metadata:kMDItemWhereFroms`, `com.apple.quarantine`, Finder comments, and tags. The copy is named "<name> - Copy.<ext>" (Windows convention; the copy naming rules come from the operations area).
- **Design:** The same dialog, with a sheet and a list of check boxes. Mac users benefit from the "Remove location and download info" option.
- **Feasibility:** full (per-format coverage)
- **Priority:** P2

### Properties: Previous Versions

#### PANE-130: Previous Versions tab
- **Windows:** "Previous versions come from File History or from restore points." A list "File versions:"/"Folder versions:" with the columns Name, Date modified (and Location for backups). Buttons: **Open** (split: "Open", "Open in File History"), **Restore** (split: "Restore", "Restore to..."), plus Copy in older versions. An empty state: "There are no previous versions available." Restore confirms with "Are you sure you want to restore the previous version of …?" and the copy/replace conflict UI.
- **Shortcut:** none
- **Mac:** Three sources: (1) **app document versions**: `NSFileVersion.otherVersionsOfItem(at:)` (autosave versions from `/.DocumentRevisions-V100`, localized names and modification dates) plus `NSFileVersion.currentVersionOfItem(at:)`. Open = `version.url` opened read-only (copy to temp, then `NSWorkspace.open`). Restore = `version.replaceItem(at:options: [])`. Restore to… = copy `version.url` to the chosen location. (2) **Time Machine backups**: `tmutil listbackups -m` (requires FDA) and the path mapping `<backup>/<volume>/<path>`. For APFS backups (macOS 11+) the snapshots mount under `/Volumes/.timemachine/…/<date>.backup/`, so enumerate the same relative path in each backup and list the versions whose modification date differs. (3) **Local APFS snapshots**: `tmutil listlocalsnapshots /`. Mounting needs root (`mount_apfs -s <snap> / <mnt>` through the helper), so this is partial. Folder versions: list the backups containing the folder, where Open browses the backup copy read-only in a MacExplorer tab.
- **Design:** The label reads "Previous versions come from Time Machine backups and app versions." with the same buttons (localized), plus "Open in Time Machine" (launches `/Applications/Time Machine.app`; there is no API to pre-select a folder, so the app is only opened).
- **Feasibility:** partial (local snapshots need the helper; Time Machine needs FDA and a mounted backup disk)
- **Priority:** P2

#### PANE-131: "Restore previous versions" context command
- **Windows:** The classic context menu "Restore previous versions" opens Properties directly on the Previous Versions tab.
- **Shortcut:** none
- **Mac:** Open `PropertiesWindowController(selectedTab: .previousVersions)`.
- **Design:** Context menu "Restore Previous Versions…" appears when versions exist (probed asynchronously, otherwise the item is shown disabled).
- **Feasibility:** partial (same as PANE-130)
- **Priority:** P2

### Properties: other file tabs

#### PANE-132: Digital Signatures tab
- **Windows:** For Authenticode-signed files: a "Signature list" (Name of signer, Digest algorithm, Timestamp) and [Details], which opens "Digital Signature Details": "This digital signature is OK.", signer info, [View Certificate], and countersignatures.
- **Shortcut:** none
- **Mac:** `SecStaticCodeCreateWithPath` → `SecCodeCopySigningInformation(code, [.signingInformation, .requirementInformation], &info)`, which gives `kSecCodeInfoIdentifier`, `kSecCodeInfoTeamIdentifier`, `kSecCodeInfoCertificates` (the chain), `kSecCodeInfoTimestamp`, `kSecCodeInfoFlags` (hardened runtime, adhoc). Validity: `SecStaticCodeCheckValidity(code, [.checkAllArchitectures, .strictValidate], nil)`. Notarization: `SecRequirementCreateWithString("notarized")` in the validity check. The Gatekeeper assessment is `spctl --assess -vv --type execute`. The certificate viewer is `SFCertificatePanel` (SecurityInterface), or `SFCertificateView` inline. Signed PKGs: `pkgutil --check-signature`. Signed disk images: `codesign -dv` on the .dmg. Signed PDFs/Office macros are not in scope.
- **Design:** A "Signature" tab visible only for code bundles, Mach-O binaries, pkg and dmg. It states "Signed by Developer ID Application: Company (TEAMID) · Notarized ✓", with a "Show Certificate…" button.
- **Feasibility:** full
- **Priority:** P2

#### PANE-133: Compatibility tab (executables)
- **Windows:** For .exe files: "Run this program in compatibility mode for:", reduced color mode, 640×480, disable fullscreen optimizations, "Run this program as an administrator", "Change high DPI settings", "Run compatibility troubleshooter", "Change settings for all users".
- **Shortcut:** none
- **Mac:** The closest equivalent is "Open using Rosetta" (Apple silicon, for universal apps). It is stored in LaunchServices and has no public setter, so it is display-only (show the architectures). "Open in Low Resolution" is gone in modern macOS. Nothing else applies.
- **Design:** An "App" section in General (architectures, Rosetta hint text "To change this, use Finder's Get Info."), not a separate tab.
- **Feasibility:** not-applicable (display-only information)
- **Priority:** P2

#### PANE-134: Custom tab (Office custom properties)
- **Windows:** For some Office file types the "Custom" tab (from Office's property handler **(verify presence in Windows 11)**) shows name/type/value custom properties.
- **Shortcut:** none
- **Mac:** Read `docProps/custom.xml` (OOXML) name/value pairs, read-only.
- **Design:** Rows in the Details tab under the "Custom" group instead of a separate tab.
- **Feasibility:** partial (read-only)
- **Priority:** P2

### Properties: folders

#### PANE-135: Folder General tab (Contains, computed live)
- **Windows:** [icon][name]. "Type: File folder". "Location:". "Size: 2.40 GB (2,578,…,… bytes)", "Size on disk:", "Contains: 12,345 Files, 678 Folders". These values are **computed live**: the numbers count up while the dialog is open, and the computation stops when the dialog closes. "Created:". "Attributes: [■] Read-only (Only applies to files in folder)" is a tri-state that shows the indeterminate state by default, plus [ ] Hidden [Advanced...]. It is computed only for the folder's own subtree, and junctions and symlinks are not followed.
- **Shortcut:** none
- **Mac:** Background enumeration with `FileManager.enumerator(at:includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileSizeKey, .totalFileAllocatedSizeKey, .isPackageKey], options: [], errorHandler: { _, _ in true })`, or a faster `fts_open`/`getattrlistbulk` implementation (5 to 10× faster on large trees). Recommended: `getattrlistbulk` with `ATTR_CMN_OBJTYPE`, `ATTR_FILE_TOTALSIZE`, `ATTR_FILE_ALLOCSIZE`. Do not follow symlinks. Count hard links once (dedupe by `st_ino` + `st_dev` for files with `st_nlink > 1`). Publish progress at 10 Hz to the SwiftUI view (`@Observable` with a throttled `AsyncStream`). Cancel on window close. Errors (EPERM) are counted and shown as "Some items could not be read" (a Mac extra). Packages count as files in "Contains" but add their inner sizes (Finder semantics; preference "Count package contents as files: Yes/No").
- **Design:** "Contains: 12.345 Dateien, 678 Ordner" in de (plural rules in the String Catalog). A small spinner is shown while counting.
- **Feasibility:** full
- **Priority:** P0

#### PANE-136: Confirm Attribute Changes dialog (apply to subfolders)
- **Windows:** When a folder's Read-only/Hidden/Advanced attributes change and OK or Apply is pressed: "Confirm Attribute Changes — You have chosen to make the following attribute change(s): <make read-only / hide / …>. Do you want to apply this change to this folder only, or do you want to apply it to all subfolders and files as well?" (•) "Apply changes to this folder only" ( ) "Apply changes to this folder, subfolders and files". OK/Cancel. It is followed by a progress dialog "Applying attributes…" with errors per item ("An error occurred applying attributes to the file: … Access is denied." with [Ignore] [Ignore All] [Try Again] [Cancel]).
- **Shortcut:** none
- **Mac:** A recursive walk that sets `isUserImmutable`/`isHidden` through `URL.setResourceValues`, with progress and an error-handling sheet using the same four choices. Unlocking must happen before the children are modified, because locked parents block changes to their entries: order parents first when unlocking and children first when locking.
- **Design:** A Mac sheet with the radio group and a progress sheet. The strings are localized from Windows.
- **Feasibility:** full
- **Priority:** P1

#### PANE-137: Sharing tab (network file and folder sharing)
- **Windows:** "Network File and Folder Sharing: [icon] <Folder> Not Shared / Shared. Network Path: Not Shared / \\\\PC\\Share [Share...]". Share... opens the "Network access" wizard ("Choose people to share with" drop-down, [Add], a list with a Permission Level of Read / Read/Write / Remove, then [Share] → "Your folder is shared." with e-mail/copy links). "Advanced Sharing: Set custom permissions, create multiple shares, and set other advanced sharing options. [Advanced Sharing...]" opens a dialog with [ ] Share this folder, Settings: Share name [▾] [Add] [Remove], "Limit the number of simultaneous users to: [20]", Comments, [Permissions] (share-level ACL: Everyone Read), [Caching] (Offline settings). "Password Protection: People must have a user account and password for this computer to access shared folders. To change this setting, use the Network and Sharing Center."
- **Shortcut:** none
- **Mac:** List shares: `/usr/sbin/sharing -l` (parse name, path, `smb: shared 1`, `guest access`). Add: `sharing -a <path> -S <share name> -s 001` (SMB only; the flags are afp/ftp/smb) and remove: `sharing -r <name>`. **These require root**, so run them through the privileged helper with an admin prompt. Enabling SMB file sharing itself happens in System Settings > General > Sharing > File Sharing (the `x-apple.systempreferences:com.apple.Sharing-Settings.extension` deep link). The API has no programmatic toggle short of `launchctl` root operations, which should be avoided. Share-level permissions map to the folder ACL (Finder does the same: File Sharing uses the folder's permissions). Simultaneous user limits and offline caching are not applicable. Network path: `smb://<LocalHostName>.local/<share>` (from `SCDynamicStoreCopyLocalHostName`).
- **Design:** A "Sharing" tab with "Share this folder over the network (SMB)", the share name, and access per user (reusing the permissions table), plus "File Sharing is off. Turn it on in System Settings." with a button. The UNC-style path becomes an smb:// URL with a copy button.
- **Feasibility:** partial (admin helper required; no user limit or caching; the global toggle lives in System Settings)
- **Priority:** P2

#### PANE-138: Customize tab: folder type template ("Optimize this folder for")
- **Windows:** "What kind of folder do you want? Optimize this folder for: [General items ▾ | Documents | Pictures | Music | Videos]" and "[ ] Also apply this template to all subfolders". The template sets the default view, columns, sort and grouping (e.g. Pictures → Large icons with Date taken/Tags/Size/Rating, Music → Details with #/Title/Contributing artists/Album). Windows auto-detects the type from content when it is not set ("folder type discovery").
- **Shortcut:** none
- **Mac:** App-level per-folder view settings store (keyed by `fileResourceIdentifier` or a bookmark, persisted in the app DB, not in `.DS_Store`, so they do not interfere with Finder). `FolderTemplate` enum → default `ViewMode`, `[Column]`, `SortDescriptor`, `GroupBy`. Auto-detect: when there are ≥ 60% images or videos or audio files by `UTType` among the first 200 entries. "Apply to subfolders" writes the template for descendants lazily (store the template with an `inheritsToDescendants` flag instead of walking the tree).
- **Design:** A "Customize" tab with the pop-up and the check box. Column sets are shown in a preview line ("Columns: Name, Date taken, Tags, Size, Rating").
- **Feasibility:** full
- **Priority:** P1

#### PANE-139: Customize tab: folder picture
- **Windows:** "Folder pictures: Choose a file to show on this folder icon. [Choose File...] [Restore Default]". It writes `desktop.ini` + `folder.jpg` references, and the chosen picture shows on the folder thumbnail in Large icons view.
- **Shortcut:** none
- **Mac:** An app-level folder thumbnail override stored in the DB (the image bookmark or a copied thumbnail in Application Support). Optionally write it as a real custom folder icon composite (folder icon + image) through `NSWorkspace.setIcon` so Finder and other apps also see it (preference "Also apply as the macOS folder icon").
- **Design:** "Folder picture: [Choose Picture…] [Restore Default]", with a preview thumbnail next to the buttons. The picker uses NSOpenPanel with `allowedContentTypes = [.image]`.
- **Feasibility:** full
- **Priority:** P2

#### PANE-140: Customize tab: folder icon (Change Icon…)
- **Windows:** "Folder icons: You can change the icon to show a different icon. If you change the icon, it will no longer show a preview of the folder's contents. [Change Icon...]" opens the "Change Icon for <folder> Folder" dialog: "Look for icons in this file: [%SystemRoot%\System32\SHELL32.dll] [Browse...]", "Select an icon from the list below:" (grid), [Restore Defaults] [OK] [Cancel].
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.setIcon(image, forFile: path, options: [])` sets a custom icon (writes the hidden `Icon\r` file with a resource fork for folders, or a resource fork plus the FinderInfo custom-icon flag for files). Restore: `setIcon(nil, forFile:)`. Icon sources: any image file, `.icns` files, app icons (`NSWorkspace.icon(forFile: appPath)`), an SF Symbol composited onto the folder template (a Mac extra: "Symbol folder" like macOS Tahoe's customizable folders with symbol or emoji and color), and paste from the clipboard. macOS 26 Finder supports folder color and symbol/emoji customization natively **(verify API exposure)**; if it is not exposed, render the composite and set it as a custom icon. Requires write access to the folder.
- **Design:** A sheet with tabs "Images | Symbols | Emoji | Apps", a color picker for the folder tint, and "Restore Default".
- **Feasibility:** full
- **Priority:** P1

#### PANE-141: Location tab for known folders (Desktop, Documents, Downloads, …)
- **Windows:** Known folders have a "Location" tab: "Files in the Documents folder are stored in the target location below. You can change where files in this folder are stored to another place on this hard drive, another drive, or another computer on your network." [path] [Restore Default] [Move...] [Find Target]. Moving prompts "Do you want to move all of the files from the old location to the new location?".
- **Shortcut:** none
- **Mac:** Relocating ~/Documents/~/Desktop is unsupported on macOS (TCC and iCloud "Desktop & Documents" rely on the fixed paths, and symlink tricks break iCloud and TCC). Show a read-only "Location" plus "iCloud Desktop & Documents: On/Off" (detect whether `~/Desktop` resolves into `~/Library/Mobile Documents/com~apple~CloudDocs/Desktop`) and a "Show in iCloud Settings" deep link.
- **Design:** An informational row only.
- **Feasibility:** not-applicable (macOS does not support relocating known folders)
- **Priority:** P2

### Properties: multiple items

#### PANE-142: Multiple-item Properties (General)
- **Windows:** The title is "<a>, <b>, … Properties". General shows [multi-file icon] "12 Files, 3 Folders", "Type: All of type Text Document" / "Multiple types", "Location: All in C:\Users\…" / "Various folders", "Size:" and "Size on disk:" (computed live including folder contents), "Attributes: [■] Read-only [■] Hidden [Advanced...]" as **tri-state** check boxes (mixed = indeterminate). Applying changes asks the Confirm Attribute Changes question if folders are included. Windows shows the Security tab for a multi-selection only in limited cases, e.g. when all items are files in the same folder **(verify)**. The Details tab shows common properties (PANE-143).
- **Shortcut:** `Alt+Enter` with a selection → Mac `⌘I`. Finder's `⌃⌘I` "Show Summary Info" does the same.
- **Mac:** `PropertiesModel(items:)` aggregates `localizedTypeDescription` sets, parent sets, and the recursive size (PANE-135 engine, summed). Tri-state uses `NSButton.allowsMixedState = true` (SwiftUI `Toggle` with a custom mixed binding, or AppKit `NSButton` in `NSViewRepresentable`).
- **Design:** One combined window (the Windows behaviour), unlike Finder's one-window-per-item Get Info. Finder's `⌃⌘I` Summary Info maps to the same window.
- **Feasibility:** full
- **Priority:** P0

#### PANE-143: Multiple-item Details tab (batch metadata editing)
- **Windows:** The Details tab lists the properties shared by all selected files. Differing values show as "(multiple values)", and editing sets the value on every file. Read-only mixed properties are shown dimmed.
- **Shortcut:** none
- **Mac:** Batch writers (PANE-075) with a progress sheet, per-file error collection, and one undo group.
- **Design:** "Multiple values" placeholder text (localized).
- **Feasibility:** full (per-format)
- **Priority:** P1

### Properties: drives

#### PANE-144: Drive General tab (label, type, file system, capacity donut)
- **Windows:** [drive icon][label text box (editable → renames the volume label, admin required for fixed disks)]. "Type: Local Disk / Removable Disk / CD Drive / Network Connection". "File system: NTFS / FAT32 / exFAT / ReFS". "Used space: 123,456,789,012 bytes 114 GB", "Free space: …", "Capacity: …" (with color swatches blue and grey). A **donut chart** labelled "Drive C:". A **Details** button (Windows 11, opens Settings > System > Storage) or **Disk Cleanup** (Windows 10). "[ ] Compress this drive to save disk space", "[x] Allow files on this drive to have contents indexed in addition to file properties". BitLocker status is shown in the icon overlay.
- **Shortcut:** none
- **Mac:** Label: `URLResourceValues.volumeName` (settable, `url.setResourceValues`), with `diskutil rename <disk> <name>` as a fallback. The boot volume rename works for the user in Finder, and through `setResourceValues` **(verify for the system volume group)**. Type: `volumeIsInternal`/`volumeIsRemovable`/`volumeIsLocal`/`volumeIsBrowsable` → "Internal Disk", "External Disk", "Disk Image" (DiskArbitration `kDADiskDescriptionDeviceModelKey == "Disk Image"`), "Network Volume" (`!volumeIsLocal`), "Optical Disc". File system: `volumeLocalizedFormatDescription` ("APFS (Encrypted)", "Mac OS Extended (Journaled)", "ExFAT", "MS-DOS (FAT32)", "NTFS" (read-only)) and `volumeTypeName` (macOS 13+). Capacities: `volumeTotalCapacity`, `volumeAvailableCapacity`, `volumeAvailableCapacityForImportantUsage` (includes purgeable), and purgeable = important − available (a Mac extra line: "Purgeable: 12.3 GB"). The donut: Swift Charts `Chart { SectorMark(angle: .value("Used", used), innerRadius: .ratio(0.6)); SectorMark(angle: .value("Free", free), innerRadius: .ratio(0.6)) }` (macOS 14+). Encryption: `diskutil apfs list -plist` → `FileVault`/`Encrypted` per volume, or DiskArbitration. Mac extras: "Ignore ownership on this volume" (for external volumes: `diskutil enableOwnership`/`disableOwnership` needs admin) and "Mount point: /Volumes/X".
- **Design:** The Windows layout: bytes plus a friendly value in two columns, with color swatches matching the chart segments (accent color = used, secondary = free, striped = purgeable).
- **Feasibility:** full
- **Priority:** P0

#### PANE-145: Drive cleanup / storage details
- **Windows:** Windows 11 "Details" opens Settings > System > Storage (Storage Sense, temporary files, cleanup recommendations). Windows 10 "Disk Cleanup" launches cleanmgr (Temporary files, Recycle Bin, Thumbnails, Delivery Optimization, Windows Update Cleanup via "Clean up system files").
- **Shortcut:** none
- **Mac:** "Storage Details…" → `x-apple.systempreferences:com.apple.settings.Storage`. A built-in "Clean Up…" sheet (Mac extra, safe items only): the Trash size (Empty Trash), MacExplorer's own thumbnail cache, the user caches size (`~/Library/Caches`, report only, and deleting app caches is risky, so offer "Show in MacExplorer"), large files in Downloads older than 30 days (report plus Move to Trash). No system cleanup (SIP-protected).
- **Design:** "Details…" and "Clean Up…" buttons next to the donut.
- **Feasibility:** partial (system cleanup belongs to macOS Settings)
- **Priority:** P2

#### PANE-146: Drive compression and indexing check boxes
- **Windows:** "Compress this drive to save disk space" (NTFS, applies recursively with a progress dialog) and "Allow files on this drive to have contents indexed in addition to file properties" (applies recursively).
- **Shortcut:** none
- **Mac:** Compression: not applicable at volume level (APFS has no volume compression toggle, and per-file compression is PANE-116). Indexing: `mdutil -i on|off <volume>` (requires admin, via the helper), `mdutil -s` to read the status, or `.metadata_never_index` at the volume root for external volumes (no admin needed, takes effect on the next mount **(verify)**).
- **Design:** "Allow Spotlight to index this disk" check box with the status "Indexing enabled" / "Indexing disabled" / "Indexing…". The compression check box is omitted.
- **Feasibility:** partial (compression not applicable; indexing needs admin)
- **Priority:** P2

#### PANE-147: Tools tab: Error checking
- **Windows:** "Error checking: This option will check the drive for file system errors. [Check]" (UAC) → "Error Checking (C:): You don't need to scan this drive. We haven't found any errors on this drive. You can still scan the drive for errors if you want. [Scan drive]" → the result "Your drive was successfully scanned. Windows successfully scanned the drive. No errors were found." Repairs of the system drive are scheduled at reboot.
- **Shortcut:** none
- **Mac:** `diskutil verifyVolume <disk|mount>` via `Process` (streams progress lines; verifying the live boot volume uses a snapshot and may require admin **(verify)**). Repair: `diskutil repairVolume <disk>` (unmounts, admin for many volumes) through the helper, or "Open Disk Utility" (`NSWorkspace.shared.openApplication(at: /System/Applications/Utilities/Disk Utility.app)`) for First Aid on the boot volume. S.M.A.R.T.: `diskutil info -plist <disk>` → `SMARTStatus` ("Verified"/"Failing").
- **Design:** "Check for errors: [Verify…]" with a live log in a sheet, "Repair…" (admin), and "S.M.A.R.T. status: Verified".
- **Feasibility:** full (repairing the boot volume redirects to Disk Utility)
- **Priority:** P2

#### PANE-148: Tools tab: Optimize and defragment
- **Windows:** "Optimize and defragment drive: Optimizing your computer's drives can help it run more efficiently. [Optimize]" opens dfrgui (it lists drives, media type HDD/SSD, last run, current status "OK (0% fragmented)", Analyze/Optimize, scheduled optimization). SSDs get ReTrim.
- **Shortcut:** none
- **Mac:** Not applicable: APFS on SSD does not need defragmentation, TRIM is automatic on Apple SSDs, and `trimforce` exists for third-party SSDs (admin, reboot; not offered). HFS+ performs on-the-fly defragmentation of small files.
- **Design:** Informational text "macOS optimizes drives automatically." plus the media type (SSD/HDD from `kDADiskDescriptionDeviceProtocolKey`/`diskutil info` → `SolidState`) and "TRIM support: Yes/No" (from `system_profiler SPNVMeDataType/SPSerialATADataType -json`).
- **Feasibility:** not-applicable (informational only)
- **Priority:** P2

#### PANE-149: Hardware tab
- **Windows:** "All disk drives:" is a list (Name, Type). "Device Properties: Manufacturer: (Standard disk drives), Location: Location 0 (Channel 0, Target 0, Lun 0), Device status: This device is working properly." [Troubleshoot] [Properties] (Device Manager properties).
- **Shortcut:** none
- **Mac:** DiskArbitration `DADiskCopyDescription`: `kDADiskDescriptionDeviceModelKey`, `kDADiskDescriptionDeviceVendorKey`, `kDADiskDescriptionDeviceRevisionKey`, `kDADiskDescriptionDeviceProtocolKey` (USB, Thunderbolt, PCI-Express, SATA, Apple Fabric), `kDADiskDescriptionBusNameKey`, `kDADiskDescriptionDeviceInternalKey`, `kDADiskDescriptionMediaSizeKey`, `kDADiskDescriptionMediaRemovableKey`, `kDADiskDescriptionMediaWholeKey`, `kDADiskDescriptionMediaBSDNameKey`. The partition map comes from `diskutil list -plist <whole disk>`, the APFS container from `diskutil apfs list -plist`, SMART as in PANE-147, and the USB link speed from IORegistry (`IOServiceGetMatchingServices` for `IOUSBHostDevice` → `USBSpeed`) as a P2 extra.
- **Design:** A "Hardware" tab listing the physical disk, container and volumes as a small tree, with the device properties below it and "Open System Information" (`/System/Applications/Utilities/System Information.app`).
- **Feasibility:** full
- **Priority:** P2

#### PANE-150: Quota tab
- **Windows:** "Status: Disk quotas are disabled" [Show Quota Settings] → the Quota Settings dialog (Enable quota management, Deny disk space to users exceeding quota limit, Limit disk space to…, warning level, logging, [Quota Entries...]). It requires admin.
- **Shortcut:** none
- **Mac:** APFS has volume-level quotas/reserves within a container (`diskutil apfs addVolume … -quota`, readable via `diskutil apfs list -plist` → `CapacityQuota`, `CapacityReserve`). Show them read-only. Per-user quotas (`quotaon`, HFS+) are legacy.
- **Design:** An info row "Volume quota: 200 GB · Reserve: 0" in the General tab when set. No separate tab.
- **Feasibility:** not-applicable (per-user quotas; container quotas display only)
- **Priority:** P2

#### PANE-151: ReadyBoost tab
- **Windows:** For removable flash drives: "Do not use this device" / "Dedicate this device to ReadyBoost" / "Use this device", with space to reserve for system speed.
- **Shortcut:** none
- **Mac:** No equivalent.
- **Design:** Omit.
- **Feasibility:** not-applicable
- **Priority:** P2

#### PANE-152: Drive Sharing, Security, Previous Versions and Customize tabs
- **Windows:** Drives reuse the Sharing tab (Advanced Sharing only, e.g. "C$" admin share), the Security tab (root ACL), Previous Versions (restore points / shadow copies), and Customize (non-system drives).
- **Shortcut:** none
- **Mac:** Reuse PANE-120/123 on the volume root (the POSIX/ACL of the mount point), PANE-137 (share the volume root), PANE-130 (Time Machine for the volume), and PANE-140 (custom volume icon: `NSWorkspace.setIcon` on the mount point writes `.VolumeIcon.icns` + the custom-icon flag; this works on HFS+/APFS external volumes).
- **Design:** The same tab components.
- **Feasibility:** partial (inherits the partiality of each tab)
- **Priority:** P2

#### PANE-153: Network drive / server volume properties
- **Windows:** A mapped drive shows "Type: Network Connection", "File system: NTFS" (reported by the server), the capacity chart for the share, "Folder: \\\\server\\share", and the tabs General, Security, Previous Versions (server shadow copies), Customize.
- **Shortcut:** none
- **Mac:** `volumeURLForRemounting` gives the server URL (`smb://server/share`), plus `NetFSCopyURLForRemountingVolume`. The protocol comes from `volumeTypeName` (smbfs/nfs/webdav/afpfs), the SMB version and signing/encryption from `smbutil statshares -m <mountpoint>` (SMB_VERSION, SIGNING_ON, ENCRYPTION_ON), and capacities from the resource keys. "Reconnect at login" is app-managed.
- **Design:** "Server: smb://nas.local/Photos", "Connected as: alex", "Protocol: SMB 3.1.1, encrypted", plus [Disconnect].
- **Feasibility:** full
- **Priority:** P2

### Properties: shortcuts, aliases and links

#### PANE-154: Shortcut tab (target, start in, shortcut key, run, comment)
- **Windows:** For `.lnk` files: "[icon] <name>", "Target type: Application", "Target location: System32", "Target: [C:\Windows\System32\notepad.exe]" (editable, with arguments), "Start in: [%windir%]", "Shortcut key: [None]" (press a key to set Ctrl+Alt+<key>), "Run: [Normal window | Minimized | Maximized]", "Comment: [ ]", [Open File Location] [Change Icon...] [Advanced...]. The tabs also include General, Security, Details, Previous Versions, and Compatibility for app targets.
- **Shortcut:** none
- **Mac:** Mac link types: **Alias** (bookmark file: `URL.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`; resolve with `URL(resolvingAliasFileAt:)`), **symbolic link** (`FileManager.createSymbolicLink`/`destinationOfSymbolicLink`), **.webloc**, and Windows **.lnk** on shared volumes (parsed read-only through MS-SHLLINK). Fields: "Original: /path" with [Select New Original…] (re-create the alias bookmark to the new target; Finder parity). Symlink target: an editable text field (re-create the link atomically). "Kind: Alias / Symbolic link". "Start in", "Run" and "Shortcut key" have no meaning for aliases. The shortcut key optionally maps to an app-registered global hotkey (`RegisterEventHotKey`) that opens the alias target while MacExplorer runs (a P2 extra). The comment is stored as a Finder comment.
- **Design:** An "Alias" tab (de "Alias") with Original, Select New Original…, and Show Original (`⌘R`). For `.lnk` files a read-only "Windows Shortcut" tab shows all MS-SHLLINK fields (target, arguments, working dir, hotkey, show command, comment, icon location).
- **Feasibility:** partial (Start in, Run and Shortcut key are not applicable to aliases; .lnk is read-only)
- **Priority:** P1

#### PANE-155: Open File Location (shortcut target)
- **Windows:** The "Open File Location" button (and the context-menu item "Open file location" on shortcuts) opens the target's parent folder with the target selected.
- **Shortcut:** Mac `⌘R` (Finder "Show Original").
- **Mac:** Resolve the alias or symlink, navigate a new tab (or the current tab, per preference) to the parent, and select the target.
- **Design:** "Show Original" button (Mac term) with the "Open File Location" label in Windows mode.
- **Feasibility:** full
- **Priority:** P1

#### PANE-156: Change Icon for a shortcut
- **Windows:** Opens the Change Icon dialog (PANE-140) for the .lnk (it stores IconLocation and index).
- **Shortcut:** none
- **Mac:** `NSWorkspace.setIcon` on the alias file.
- **Design:** The same icon sheet as PANE-140.
- **Feasibility:** full
- **Priority:** P2

#### PANE-157: Advanced shortcut properties (Run as administrator)
- **Windows:** "Advanced Properties: [ ] Run as administrator, [ ] Run in separate memory space (disabled)".
- **Shortcut:** none
- **Mac:** No per-alias elevation. GUI apps cannot be launched as root safely, so this is not applicable.
- **Design:** Omit.
- **Feasibility:** not-applicable
- **Priority:** P2

#### PANE-158: Internet shortcut (.url) Web Document tab
- **Windows:** A "Web Document" tab: "URL: [https://…]", "Shortcut key: None", "Visits: Unknown", [Change Icon...].
- **Shortcut:** none
- **Mac:** `.webloc` is a plist with the key `URL`, written with `PropertyListSerialization` (XML or binary). `.url` is INI (`[InternetShortcut]\nURL=`). The URL field is editable and validated with `URL(string:)`. `.inetloc`/`.ftploc`/`.mailloc` are handled the same way.
- **Design:** A "Link" tab with the URL field, [Open], and a favicon (loaded only on user request).
- **Feasibility:** full
- **Priority:** P2

#### PANE-159: Broken shortcut handling
- **Windows:** Opening a broken shortcut shows "Problem with Shortcut: The item 'X' that this shortcut refers to has been changed or moved, so this shortcut will no longer work properly. Do you want to delete this shortcut?" [Yes] [No], or first "Missing Shortcut: Windows is searching for X. To locate the file yourself, click Browse." (link tracking and searching) **(verify wording)**. For unavailable drives: "The drive or network connection that the shortcut 'X.lnk' refers to is unavailable. Make sure that the disk is properly inserted or the network resource is available, and then try again."
- **Shortcut:** none
- **Mac:** Resolution failure: `URL(resolvingAliasFileAt:)` throws. Aliases track moves on the same volume (file ID + path), so they fail less often. Alert (Finder wording): "The alias “X” can't be opened because the original item can't be found." [Delete Alias] [Fix Alias…] [OK]. Fix Alias uses NSOpenPanel and re-creates the bookmark. For an unmounted server target, try `URL(resolvingAliasFileAt:)` without `.withoutMounting` so macOS remounts the share automatically.
- **Design:** The Mac alert wording in Mac mode and the Windows wording in Windows mode.
- **Feasibility:** full
- **Priority:** P1

### Properties: special locations

#### PANE-160: Recycle Bin Properties
- **Windows:** "Recycle Bin Location | Space Available" (e.g. "Local Disk (C:)  120 GB"). "Settings for selected location": (•) **Custom size: Maximum size (MB): [n]** (the default is about 5% of the volume **(verify)**), ( ) **"Don't move files to the Recycle Bin. Remove files immediately when deleted."**, and [ ] **"Display delete confirmation dialog"** (off by default since Windows 8). OK/Cancel/Apply. Files larger than the limit are deleted permanently after a warning ("This file is too big to recycle. Do you want to permanently delete it?").
- **Shortcut:** none
- **Mac:** Per-volume Trash sizes (enumerate `~/.Trash` and `.Trashes/<uid>`). A max size is not an OS concept, so app-enforced: when MacExplorer trashes an item and the Trash exceeds the limit, warn and offer to empty the oldest items (the Trash date comes from `addedToDirectoryDate`). "Remove files immediately" → app setting: Delete uses `FileManager.removeItem` with the Windows confirmation "Are you sure you want to permanently delete this file?". "Display delete confirmation dialog" → app setting (default off, Windows parity). Mac extras: "Remove items from the Trash after 30 days" (app-enforced periodic purge while running; Finder's own setting `FXRemoveOldTrashItems` in `com.apple.finder` is shown read-only with a hint) and "Show warning before emptying the Trash" (default on).
- **Design:** A Mac sheet with a table of volumes (Name | Trash size | Available), per-volume settings below, and localized text.
- **Feasibility:** partial (size cap enforced only by MacExplorer, not by other apps)
- **Priority:** P1

#### PANE-161: Recycle Bin item Properties
- **Windows:** For a deleted item: General shows the name, "Origin: C:\Users\…" (original folder), Type, Size, Size on disk, Created, Modified, Accessed, "Deleted: <date>", and the attributes (read-only). The context menu has Restore, Cut, Delete, Properties.
- **Shortcut:** none
- **Mac:** Origin from the trash journal / DS_Store put-back (PANE-012) and Deleted = `addedToDirectoryDate`. Put Back: `moveItem` to the origin (recreating missing parent folders after asking), with conflict handling from the operations engine.
- **Design:** "Origin:" and "Deleted:" rows plus a [Put Back] button (Finder term; "Restore" in Windows mode).
- **Feasibility:** full (FDA)
- **Priority:** P1

#### PANE-162: This PC Properties
- **Windows:** Windows 11 opens Settings > System > About: "Device specifications" (Device name, Processor, Installed RAM, Device ID, Product ID, System type, Pen and touch) with [Copy] and "Rename this PC", and "Windows specifications" (Edition, Version, Installed on, OS build, Experience). Related links: Domain or workgroup, System protection, Advanced system settings.
- **Shortcut:** `Win+Pause` (Windows 11 opens About) → Mac: none (`⌘I` on This Mac).
- **Mac:** An own "This Mac" info window: Computer name (`SCDynamicStoreCopyComputerName`), Model (`sysctlbyname("hw.model")`, marketing name from `system_profiler SPHardwareDataType -json` → `machine_name`), Chip (`machdep.cpu.brand_string`), Memory (`ProcessInfo.processInfo.physicalMemory`), Serial number (IOKit `IOPlatformSerialNumber`, hidden until clicked for privacy), macOS version (`ProcessInfo.processInfo.operatingSystemVersionString` plus the marketing name map "macOS Tahoe 26.x"), Startup disk, and Uptime. Buttons: [Copy] (all specs), [More Info…] → `x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension`, [System Report…] → open System Information.app. Renaming the computer requires admin (`scutil --set ComputerName`), so it redirects to Settings > General > Sharing.
- **Design:** A window modelled on "About This Mac" (centered device image `NSImage(named: NSImage.computerName)`), with the Windows grouping "Device specifications" / "macOS specifications".
- **Feasibility:** full
- **Priority:** P2

#### PANE-163: Network Properties
- **Windows:** Opens Settings > Network & internet (Windows 11) or the Network and Sharing Center.
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)`.
- **Design:** Launches System Settings.
- **Feasibility:** full
- **Priority:** P2

#### PANE-164: Library Properties
- **Windows:** "Library locations:" is a list that marks the default save location (check) and the public save location, with [Set save location] [Set public save location] [Add...] [Remove]. "Optimize this library for: [General items ▾]". "Size of files in library: 12.3 GB". "Attributes: [x] Shown in navigation pane [ ] Shared". [Change library icon...] [Restore Defaults].
- **Shortcut:** none
- **Mac:** The app library model (PANE-011). The size is summed with the PANE-135 engine across locations. The icon uses the PANE-140 sheet.
- **Design:** The same fields. "Shared" is omitted (single-user), and "Set public save location" is omitted.
- **Feasibility:** full (app-level)
- **Priority:** P2

### Cross-cutting concerns for these panes

#### PANE-165: Localization of pane strings, property names and formats
- **Windows:** All pane labels, property names, date and number formats and size units are localized. Windows uses binary units labelled KB/MB/GB everywhere.
- **Shortcut:** n/a
- **Mac:** A String Catalog (`Localizable.xcstrings`) with en (base, fallback) and de, and plural variants for "%lld items", "%lld items selected", "Contains %lld Files, %lld Folders". Dates use `Date.FormatStyle` with `Locale.autoupdatingCurrent` and sizes use a custom formatter (decimal/binary preference). Property names are keys in the catalog (not the raw Spotlight names). Test with pseudo-localization (double-length strings) and with RTL (Arabic) so layouts mirror correctly (`NSUserInterfaceLayoutDirection`, SwiftUI `.environment(\.layoutDirection)`), because the Gallery scrubber and panes must flip (Windows fixed RTL issues in Gallery build 23451).
- **Design:** App language follows the system (`Bundle.preferredLocalizations`) with English as the fallback.
- **Feasibility:** full
- **Priority:** P0

#### PANE-166: Permissions (TCC) onboarding for panes and properties
- **Windows:** Not applicable in Windows (there are no per-folder privacy prompts).
- **Shortcut:** n/a
- **Mac:** Required or likely consents: **Full Disk Access** (`kTCCServiceSystemPolicyAllFiles`, which covers ~/.Trash, Time Machine, Mail downloads, other users' folders), **Desktop/Documents/Downloads** folders (separate prompts without FDA), **Removable Volumes**, **Network Volumes**, **File Provider domains** (per provider), **Photos** (Gallery PhotoKit source, `NSPhotoLibraryUsageDescription`), **Local Network** (`NSLocalNetworkUsageDescription` + `NSBonjourServices`), **Automation → Finder** (Finder comments, `NSAppleEventsUsageDescription`), and the camera devices via ImageCaptureCore (contents authorization). A first-run onboarding checks FDA by trying to read `~/Library/Safari` or `~/.Trash` (EPERM means no FDA) and deep-links to `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`. Every pane handles denial gracefully (PANE-094/126).
- **Design:** An onboarding sheet with a checklist ("Full Disk Access: Granted ✓") and a "Check again" button, re-openable from Settings > Permissions.
- **Feasibility:** full
- **Priority:** P0

#### PANE-167: Accessibility of panes and dialogs
- **Windows:** Narrator announces the pane contents (e.g. the details pane file name, build 23471 fix), full keyboard access (F6 cycling, Alt mnemonics in dialogs), and high contrast support.
- **Shortcut:** F6 cycling. Alt mnemonics → Mac: not applicable (Full Keyboard Access and Tab instead).
- **Mac:** VoiceOver labels for every custom control (`accessibilityLabel`, `accessibilityValue` for the donut: "Used 114 GB of 237 GB"), the rating control exposed as `.slider`, "Increase Contrast" and "Reduce Transparency" honoured (`NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast`), macOS has no Dynamic Type, but the source-list sidebar automatically honours the system "Sidebar icon size" setting (System Settings > Appearance), and the Gallery scrubber and thumbnails announce the dates.
- **Design:** Automated AX audits in UI tests (XCUITest `performAccessibilityAudit()` on macOS 14+).
- **Feasibility:** full
- **Priority:** P1

#### PANE-168: Terminology mode (Windows vs Mac wording)
- **Windows:** n/a (a design decision derived from the goal of a Windows clone with a Mac design).
- **Shortcut:** n/a
- **Mac:** One preference, "Terminology: Windows (Properties, Recycle Bin, This PC, Open file location) | Mac (Get Info, Trash, This Mac, Show in Enclosing Folder)", resolved through String Catalog keys with two variants (`properties.menu.windows` / `properties.menu.mac`). Default: Windows terms where they have no Mac collision, and Mac names for system concepts the OS already names (Trash, iCloud Drive, Movies), because those names appear on disk and in other apps. **Design decision to confirm in PLAN.md.**
- **Design:** A Settings > General pop-up.
- **Feasibility:** full
- **Priority:** P1

#### PANE-169: Order and folding of the sections
- **Windows:** The order of the groups in the navigation pane is fixed; only pins can be moved.
- **Shortcut:** none by default
- **Mac:** Drag a section heading, Move Up / Move Down in its menu and as VoiceOver actions, a list in Settings ▸ Navigation. Sections that are empty at first (Workspaces, Servers) stand at the bottom and are folded.
- **Design:** See the specification in `docs/plan/features/05-panes.md`.
- **Feasibility:** full (Mac extension)
- **Priority:** P1

---

### Sources

- Microsoft Support: File Explorer in Windows: https://support.microsoft.com/en-us/windows/experience/fileexplorer/file-explorer-in-windows
- Microsoft Support: Keyboard shortcuts in Windows (File Explorer section): https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- Microsoft Support: Pin, remove, and customize in Quick access: https://support.microsoft.com/en-us/windows/pin-remove-and-customize-in-quick-access-7344ff13-bdf4-9f40-7f76-0b1092d2495b
- Microsoft Support: File Explorer automatically disables the preview feature for files downloaded from the internet: https://support.microsoft.com/en-us/topic/file-explorer-automatically-disables-the-preview-feature-for-files-downloaded-from-the-internet-56d55920-6187-4aae-a4f6-102454ef61fb
- Windows Insider Blog: Release Preview Builds 26100.9539/26200.9539 (Sept 2026; preview anyway, Home section state, details pane reorganization): https://blogs.windows.com/windows-insider/2026/09/10/announcing-windows-11-release-preview-builds-26100-9539-26200-9539/
- Windows Insider Blog: Improving File Explorer & Context Menu (Aug 2026): https://blogs.windows.com/windows-insider/2026/08/17/improving-file-explorer-context-menu-faster-simpler-and-more-customizable/
- Windows Insider Blog: Build 23435 (Gallery introduction): https://blogs.windows.com/windows-insider/2023/04/14/announcing-windows-11-insider-preview-build-23435/
- Windows Insider Blog: Build 23451 (details pane, Gallery check boxes, RTL fixes): https://blogs.windows.com/windows-insider/2023/05/04/announcing-windows-11-insider-preview-build-23451/
- Windows Insider Blog: Build 23471 (Add Phone Photos, Gallery tooltips/live updates, details pane fixes): https://blogs.windows.com/windows-insider/2023/06/01/announcing-windows-11-insider-preview-build-23471/
- Windows Insider Blog: Builds 22621.2050/22631.2050 (modern Home, Recommended carousel, details pane): https://blogs.windows.com/windows-insider/2023/07/21/announcing-windows-11-insider-preview-build-22621-2050-and-22631-2050/
- Pureinfotech: KB5124010 October 2026 update: https://pureinfotech.com/kb5124010-windows-11-october-2026-update/
- text/plain (Eric Lawrence): Windows Shell Previews – Restricted: https://textslashplain.com/2025/10/20/windows-shell-previews/
- BleepingComputer: Microsoft disables File Explorer preview for downloads: https://www.bleepingcomputer.com/news/microsoft/microsoft-disables-preview-pane-for-downloads-to-block-ntlm-theft-attacks/
- Windows Latest: Preview pane won't work for internet files by default in 25H2: https://www.windowslatest.com/2025/10/26/microsoft-admits-file-explorer-preview-pane-wont-work-in-windows-11-25h2-for-internet-files-by-default/
- Microsoft Q&A: Windows 11's new details pane regression (metadata not editable): https://learn.microsoft.com/en-us/answers/questions/4083081/windows-11s-new-file-explorer-details-pane-regress
- Microsoft Q&A: Multiple files selection no longer shows details: https://learn.microsoft.com/en-us/answers/questions/4090955/when-selecting-multiple-files-in-file-explorer-it
- Microsoft Learn: PowerToys File Explorer add-ons: https://learn.microsoft.com/en-us/windows/powertoys/file-explorer
- How-To Geek: Windows 11's File Explorer is getting a new Details pane: https://www.howtogeek.com/890549/windows-11s-file-explorer-is-getting-a-new-details-pane/
- BleepingComputer: Hands on with Windows 11's new modern File Explorer: https://www.bleepingcomputer.com/news/microsoft/hands-on-with-windows-11s-new-modern-file-explorer/
- Cyber Raiden: Understanding the Windows 11 File Explorer Options settings (2026): https://cyberraiden.wordpress.com/2026/05/31/understanding-the-windows-11-file-explorer-options-settings/
- ElevenForum: Expand to open folder (default off, NavPaneExpandToCurrentFolder): https://www.elevenforum.com/t/turn-on-or-off-expand-folder-in-navigation-pane-of-file-explorer-in-windows-11.2544/
- ElevenForum: Show all folders in navigation pane: https://www.elevenforum.com/t/turn-on-or-off-show-all-folders-in-navigation-pane-of-file-explorer-in-windows-11.2535/
- ElevenForum: Add or remove folder locations for Gallery: https://www.elevenforum.com/t/add-or-remove-folder-locations-for-file-explorer-gallery-in-windows-11.18521/
- ElevenForum: Show recommended section in File Explorer Home: https://www.elevenforum.com/t/enable-or-disable-show-recommended-section-in-file-explorer-home-in-windows-11.25224/
- ElevenForum: Add or remove This PC in navigation pane: https://www.elevenforum.com/t/add-or-remove-this-pc-in-navigation-pane-of-file-explorer-in-windows-11.7293/
- Pureinfotech: Disable Home's Recommended section: https://pureinfotech.com/disable-recommended-restore-quick-access-explorer-windows-11/
- Pureinfotech: Access Android phone storage in File Explorer: https://pureinfotech.com/access-android-phone-file-explorer-windows-11/
- Thurrott: Build 23471 improves File Explorer Gallery: https://www.thurrott.com/windows/283941/windows-11-insider-build-23471-improves-file-explorer-gallery
- The Old New Thing: Archive check box vs Advanced button: https://devblogs.microsoft.com/oldnewthing/20090219-00/?p=19093
- How-To Geek: Why the Advanced Attributes button is sometimes replaced by an Archive checkbox: https://www.howtogeek.com/315266/why-is-the-advanced-attributes-button-sometimes-replaced-by-an-archive-checkbox/
- Windows Central: Change Recycle Bin settings: https://www.windowscentral.com/how-change-recycle-bin-storage-settings-windows-11
- ElevenForum: Delete confirmation dialog default off: https://www.elevenforum.com/t/enable-or-disable-delete-to-recycle-bin-confirmation-dialog-in-windows-11.11003/
- gHacks: Disk Cleanup link replaced in drive properties: https://www.ghacks.net/2021/09/06/you-may-still-use-disk-cleanup-on-windows-11-even-though-microsoft-does-not-want-you-to/
- Windows Tips: Changing Shortcut Properties: https://windows.tips.net/T010869_Changing_Shortcut_Properties.html
- MakeUseOf: Customize folder and library templates: https://www.makeuseof.com/windows-10-11-customize-folder-library-templates/
- Wikipedia: File Explorer: https://en.wikipedia.org/wiki/File_Explorer
- Apple API references used from knowledge (to be checked in the Xcode 26 SDK during implementation): URLResourceValues/URLResourceKey, NSWorkspace, QuickLookUI (QLPreviewView), QLThumbnailGenerator, PDFKit, AVKit, ImageIO, CoreText font manager, DiskArbitration, NetFS, Network (NWBrowser), NSFileVersion, Collaboration (CBIdentityPicker), membership.h / acl(3), Security (SecStaticCode), SecurityInterface (SFCertificatePanel), PhotoKit, ImageCaptureCore, FoundationModels, Vision, ServiceManagement (SMAppService).
