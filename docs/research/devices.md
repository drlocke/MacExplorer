# MacExplorer research: drives, devices, network, cloud, archives, special folders and integrations (DEV)

This file lists every Windows File Explorer feature in the area of drives, removable media, phones and cameras, disk images and optical media, network locations, cloud sync (OneDrive), compressed folders, the Recycle Bin, Libraries, special folders, developer integrations (WSL, Git, Terminal), AI actions, share/send/media actions, version history, security/attributes, shortcuts, file associations, and the integration that lets MacExplorer act as a Finder replacement on macOS. The baseline is Windows 11 24H2/25H2 (including the 2025 AI actions and the August 2026 context-menu rework), plus Windows 10 ribbon-era features that users still expect. For every feature the entry records the Windows behaviour, shortcuts, the concrete macOS implementation (APIs, command-line tools, TCC implications), Mac design notes, feasibility and priority.

Target platform assumptions: macOS 26 or later (deployment target 26.0), Swift 6 with strict concurrency, AppKit plus SwiftUI, **not sandboxed**, Developer ID signed and notarized. Some facts were checked live on the development machine (macOS 27.0 build 26A428, Xcode SDK 26.5); those are marked "(verified locally)".

**Conventions used below**

- Mac shortcut notation: ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ⌫ Delete (backspace), ⌦ forward delete (fn+⌫), ↩ Return.
- "Windows scheme" means the optional Windows-style keyboard mapping (Ctrl→⌘). The default scheme follows Finder where the Windows mapping would collide with deep Mac muscle memory. All conflicts are called out.
- Feasibility: **full** (behaviour can be reproduced 1:1), **partial** (reduced or adapted, with the reason given), **not-applicable** (no macOS equivalent; the entry still says what the Mac build shows in its place).
- Priority: **P0** core, must be perfect; **P1** standard; **P2** extended or rare.
- "verify" marks details that should be checked on a live Windows 11 25H2 machine or the macOS 26 target before the Definition of Done is signed off.

**Shortcut conflicts that affect this area (summary)**

| Windows | Naive Mac mapping | Conflict | Proposal |
|---|---|---|---|
| Ctrl+Shift+C (Copy as path) | ⇧⌘C | Finder ⇧⌘C = Computer (This PC) | This PC = ⇧⌘C; Copy as path = ⌥⌘C (Finder's "Copy as Pathname") |
| Ctrl+D (Delete to Recycle Bin) | ⌘D | Finder ⌘D = Duplicate | Default: ⌘⌫ and ⌦ delete, ⌘D duplicates; the Windows scheme maps ⌘D to delete |
| Delete key | ⌫ | On Mac, ⌫ alone does nothing in Finder; in Windows Backspace = Back | ⌦ (fn+⌫) = Delete; ⌘⌫ = Delete; ⌫ alone = Back only in the Windows scheme |
| Shift+Delete (permanent) | ⇧⌫ | none | ⌥⌘⌫ (Finder "Delete Immediately") and ⇧⌦ |
| Alt+Enter (Properties) | ⌥↩ | none | ⌘I (Finder Get Info) plus ⌥↩ as an alias |
| Win+E (open Explorer) | ⌘E | ⌘E = Eject in Finder, and it is not a global key | Global hot key, default ⌃⌥⌘E, configurable |
| (none) Eject | – | – | ⌘E (Finder) |
| (none) Map network drive | – | – | ⌘K (Finder "Connect to Server") |
| (none) Rotate | ⌘R/⌘L | Finder ⌘R = Show Original | Rotate has no shortcut in the browser; ⌘L/⌘R only inside the preview/slide show window |

---

### 1. This PC and drive presentation

#### DEV-001 — This PC root view
- **Windows:** "This PC" is a virtual root folder. Windows 11 shows two groups: **Devices and drives** (fixed disks, removable drives, optical drives, mounted ISO/VHD, MTP phones and cameras) and **Network locations** (mapped network drives and network shortcuts created with the "Add a network location" wizard). The Windows 10 **Folders** group (Desktop, Documents, Downloads, Music, Pictures, Videos, 3D Objects) was removed from This PC in Windows 11. The default layout is Tiles, with a capacity bar per drive. The "Open File Explorer to:" folder option can select This PC instead of Home.
- **Shortcut:** Windows: none (Win+E opens the folder set in "Open File Explorer to"). Mac: ⇧⌘C (Finder "Computer"). Because Finder already uses ⇧⌘C, Copy as path moves to ⌥⌘C.
- **Mac:** A virtual location `macexplorer://this-pc`. Data sources: `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])` for mounted volumes, `DASessionCreate` + `DARegisterDiskAppearedCallback`/`DARegisterDiskDisappearedCallback`/`DARegisterDiskDescriptionChangedCallback` (DiskArbitration) for media without a mounted file system, `NSWorkspace.didMountNotification`/`didUnmountNotification`/`didRenameVolumeNotification`/`willUnmountNotification` for live updates, and `ImageCaptureCore.ICDeviceBrowser` for cameras and phones. Network locations come from mounted volumes where `volumeIsLocalKey == false`, plus MacExplorer's saved "mapped drives" and "network locations" (DEV-044, DEV-049).
- **Design:** The same two group headers, collapsible, as Windows. The user folders (Folders group) are not shown, matching Windows 11; an optional "Show user folders in This PC" setting restores the Windows 10 layout. Also reachable from Go ▸ Computer in the menu bar and as the top "This Mac" node in the navigation pane. Localized label: "This Mac" / "Dieser Mac" (Apple's own term) with "This PC" as an optional label. (Decision point: naming.)
- **Feasibility:** full
- **Priority:** P0

#### DEV-002 — Drive tiles with capacity bar and free-space text
- **Windows:** Each drive tile shows the icon, "Label (X:)", a horizontal usage bar, and the text "N GB free of M GB". The bar is blue (accent color) and turns **red when free space drops below 10 %**. The Details view shows the Total Size and Free Space columns.
- **Shortcut:** none
- **Mac:** Capacity values from `URLResourceValues`: `volumeTotalCapacity`, `volumeAvailableCapacityForImportantUsage` (includes purgeable space, the number Finder shows as "available"), `volumeAvailableCapacity` (strictly free). Show the important-usage value by default and the strict value in a tooltip ("N GB purgeable"). Refresh when a copy finishes, on `NSWorkspace` volume notifications, and with a low-frequency timer (for example 30 s) while This PC is visible. Format sizes with `ByteCountFormatter` (`.file` count style, which is decimal and matches Finder; see the decision on binary units in the core plan).
- **Design:** Use an `NSProgressIndicator`-like capsule (or SwiftUI `Gauge` in linear style) tinted with the accent color, switching to `systemRed` below 10 % free. Keep the Windows text pattern: "N GB free of M GB" (German: "N GB frei von M GB").
- **Feasibility:** full
- **Priority:** P0

#### DEV-003 — Drive naming, type labels and icons
- **Windows:** The display name is "Label (Letter:)". Without a label Windows uses the type name: "Local Disk (C:)", "USB Drive (E:)", "DVD Drive (D:)", "CD Drive", "BD-ROM Drive". Mapped drives use "share (\\\\server) (Z:)". Icons differ by type (system disk with Windows logo, USB stick, optical drive, network drive, phone).
- **Shortcut:** none
- **Mac:** Drive letters do not exist. Use `volumeLocalizedName` (fallback `volumeName`) as the label. Map the type from `volumeIsInternal`, `volumeIsRemovable`, `volumeIsEjectable`, `volumeIsLocal`, `volumeIsRootFileSystem`, `volumeTypeName` (for example "apfs", "msdos", "exfat", "smbfs", "cd9660", "udf", "webdav", "nfs") and DiskArbitration `kDADiskDescriptionDeviceProtocolKey` ("USB", "Thunderbolt", "PCI-Express", "SATA", "Disk Image", "Virtual Interface"). Unlabeled volumes fall back to "Untitled" (Finder) or a Windows-like type name ("USB Drive"). Icons: `NSWorkspace.shared.icon(forFile: volumePath)` returns the correct system volume icon (internal, external, removable, network, disk image) including custom `.VolumeIcon.icns`.
- **Design:** Show the name only (no fake letters). An optional secondary line shows the type ("USB drive · ExFAT"). Network volumes: "share on server" (Finder's convention) or Windows' "share (\\\\server)" pattern, selectable.
- **Feasibility:** partial (no drive letters on macOS; the name and type are shown instead)
- **Priority:** P0

#### DEV-004 — This PC Details view columns
- **Windows:** In the Details layout, This PC shows the columns Name, Type, Total Size, Free Space. More columns (File system, and others) can be added from the column header context menu. (verify the full list of available columns on 25H2.)
- **Shortcut:** Ctrl+Shift+6 (Details) on Windows; the layout shortcut mapping belongs to the view area.
- **Mac:** Column providers for Type, Total Size (`volumeTotalCapacity`), Free Space (`volumeAvailableCapacityForImportantUsage`), File System (`volumeLocalizedFormatDescription`, for example "APFS", "ExFAT", "MS-DOS (FAT32)", "SMB (Server Message Block)"), Percent Full (computed), Mount Point, Device (BSD name), Protocol, Encrypted (`volumeIsEncrypted`), Read-only (`volumeIsReadOnly`), Volume UUID (`volumeUUIDString`).
- **Design:** The same sortable table component as folders. The default set matches Windows (Name, Type, Total Size, Free Space).
- **Feasibility:** full
- **Priority:** P1

#### DEV-005 — "Hide empty drives" option
- **Windows:** Folder Options ▸ View ▸ "Hide empty drives" (checked by default). It hides drives with no media (empty card-reader slots, empty optical drives). Windows 11 also exposes it in Settings ▸ System ▸ For developers ▸ File Explorer ▸ "Show empty drives".
- **Shortcut:** none
- **Mac:** macOS normally does not create volume objects for empty slots. DiskArbitration reports whole disks whose media is absent (built-in SD readers report no disk at all when empty), unformatted media, or media without a mountable file system (`kDADiskDescriptionVolumeMountableKey == false`, `kDADiskDescriptionVolumePathKey == nil`). When the option is off, show those disks as "empty" or "not mounted" tiles, with actions "Mount" (`DADiskMount`) or "Format…" (DEV-017).
- **Design:** A setting in Settings ▸ View ▸ Advanced, labeled "Hide empty drives", default on (Windows parity).
- **Feasibility:** partial (macOS does not report empty card-reader slots; only unmounted, unformatted or unreadable media can be shown)
- **Priority:** P2

#### DEV-006 — Filtering system, hidden and helper volumes
- **Windows:** This PC shows only user-relevant volumes. Recovery and EFI partitions have no drive letter and are hidden.
- **Shortcut:** none
- **Mac:** APFS system volume groups expose "Macintosh HD" (the read-only system volume) and "Macintosh HD - Data" (firmlinked). Show only the root volume "/" once. Hide `/System/Volumes/*` (Preboot, Recovery, VM, Update, xarts, iSCPreboot, Hardware), anything with `volumeIsBrowsable == false`, and Time Machine snapshot mounts (`/Volumes/.timemachine/...`) by using `.skipHiddenVolumes` and an explicit deny list. An expert toggle "Show all volumes" lists them.
- **Design:** Same presentation as Finder's sidebar and Computer window.
- **Feasibility:** full
- **Priority:** P0

#### DEV-007 — Live tracking of mounts, renames and capacity
- **Windows:** This PC and the navigation pane update immediately when a USB drive is inserted or removed, a network drive is mapped, or a volume is renamed.
- **Shortcut:** none
- **Mac:** Subscribe to `NSWorkspace.shared.notificationCenter` (didMount, didUnmount, willUnmount, didRename) and to DiskArbitration callbacks scheduled on a dispatch queue (`DASessionSetDispatchQueue`). When a volume unmounts, tabs showing it navigate to This PC (Windows behaviour) or close, depending on the setting (verify Windows: a tab that shows a removed drive falls back to This PC). Also stop FSEvents streams for that volume before the unmount to avoid holding it busy (see DEV-014).
- **Design:** Include an animation when tiles appear. Show a transient toast "USB drive 'NAME' connected" only if AutoPlay is off (DEV-025).
- **Feasibility:** full
- **Priority:** P0

#### DEV-008 — This PC command bar and context menu
- **Windows:** In This PC the command bar "…" (See more) menu offers **Map network drive**, **Disconnect network drive**, **Add a network location**, **Properties** (opens Settings ▸ System ▸ About) and **Open Settings**. The Windows 10 ribbon "Computer" tab had Properties, Open, Rename, Access media, Map network drive, Add a network location, Open Settings, Uninstall or change a program, System properties, Manage (Computer Management). Right-clicking This PC in the navigation pane offers Expand, Open in new tab/window, Pin to Quick access, Map network drive, Disconnect network drive, Add a network location, Properties, and Show more options (Manage).
- **Shortcut:** Win+Pause/Break opens the system About page. Mac: none (About This Mac is in the Apple menu).
- **Mac:** Map network drive → DEV-044; Disconnect → DEV-048; Add a network location → DEV-049. Properties → open System Settings ▸ General ▸ About (`x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension`, verify the URL on 26) or System Information (`/System/Applications/Utilities/System Information.app`). Open Settings → MacExplorer settings, or System Settings via `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)`. Manage / Disk Management → open Disk Utility (`/System/Applications/Utilities/Disk Utility.app`). Uninstall or change a program → reveal /Applications (the uninstall flow is in DEV-190).
- **Design:** Toolbar overflow (»/…) menu with the same items and order. The same items also appear in the menu bar under **Go** (Connect to Server… ⌘K) and **File**.
- **Feasibility:** full
- **Priority:** P1

#### DEV-009 — Drive nodes in the navigation pane (sidebar) with eject buttons
- **Windows:** The navigation pane shows This PC with expandable drive children, and removable drives also appear as top-level nodes (duplicate removable drives in the navigation pane, default on in Windows 10/11). Drives can be expanded to browse folders. There is no eject button in the tree; ejecting is done from the context menu or the notification-area "Safely Remove Hardware" icon.
- **Shortcut:** none
- **Mac:** An outline data source with lazy children per volume (an `NSOutlineView`-based tree shared with the folder tree). Ejectable volumes (`volumeIsEjectable || volumeIsRemovable || !volumeIsLocal`, plus every volume on an external device: USB SSD enclosures report fixed, non-ejectable media) get an inline ⏏ button, as in Finder's sidebar. A setting mirrors "Show removable drives as top-level nodes" (Windows 10 had a registry toggle; Windows 11 shows them by default; verify the 25H2 default).
- **Design:** The ⏏ button is Mac-native and appears on hover and for selected rows, with a spinner while ejecting. Keep Windows' duplicate top-level removable-drive nodes as the default.
- **Feasibility:** full
- **Priority:** P0

#### DEV-010 — Drive context menu
- **Windows:** The Windows 11 context menu for a drive shows Open, Open in new tab, Open in new window, Pin to Quick access, Pin to Start, Format…, Eject (removable and ISO), Rename (icon row), Properties, and "Show more options" (legacy menu: Turn on BitLocker, AutoPlay…, Share with/Give access to, Restore previous versions, Include in library, Scan with Microsoft Defender, Copy, Create shortcut, Rename). A mapped network drive shows Disconnect instead of Eject. Since the August 2026 rework, top-level clutter is reduced and cloud and file-management actions are grouped in flyouts.
- **Shortcut:** Shift+F10 or the Menu key opens it on Windows. Mac: ⌃-click or two-finger click (right-click); ⇧F10 also works in the Windows scheme.
- **Mac:** Actions map to DEV-014 (Eject), DEV-016 (Rename), DEV-017 (Format), DEV-018 (Properties), DEV-024 (Encrypt/Unlock), DEV-025 (AutoPlay), DEV-056 (Sharing), DEV-152 (Previous versions), DEV-109 (Include in library), DEV-170 (Scan). "Pin to Start" maps to "Add to Dock" guidance (DEV-151).
- **Design:** One flat menu in Mac style (no second legacy menu). Group order: Open group / Pin group / Eject-Format-Encrypt / Share / Properties last. The "Show more options" split is not reproduced, because macOS has no legacy menu; every action appears in one menu.
- **Feasibility:** full
- **Priority:** P0

#### DEV-011 — Unformatted or unreadable media
- **Windows:** When the file system is unrecognized: "You need to format the disk in drive E: before you can use it. Do you want to format it?" with the buttons [Format disk] [Cancel]. Opening such a drive shows "E:\\ is not accessible. The volume does not contain a recognized file system."
- **Shortcut:** none
- **Mac:** macOS itself (diskarbitrationd) shows "The disk you attached was not readable by this computer." [Initialize…] [Ignore] [Eject]. Do not duplicate that dialog. When the user opens such a disk from This PC (DEV-005), show an in-app empty state: "This disk isn't readable by macOS" with "Format…" (DEV-017), "Eject" and "Open Disk Utility". BitLocker, ext4, ReFS and other unsupported file systems are named when they can be detected (DA `kDADiskDescriptionMediaContentKey` partition type GUID, for example `EBD0A0A2-B9E5-4433-87C0-68B6B72699C7` for Microsoft basic data).
- **Design:** Use a Mac-style content-unavailable view (`ContentUnavailableView` in SwiftUI).
- **Feasibility:** full
- **Priority:** P1

#### DEV-012 — Read-only file systems (NTFS and others)
- **Windows:** NTFS, FAT, exFAT and ReFS are read/write. Explorer marks write-protected media via errors: "The disk is write-protected."
- **Shortcut:** none
- **Mac:** macOS mounts NTFS read-only (`ntfs.fs`, verified locally), and optical and ISO media are read-only. Detect with `volumeIsReadOnly`. Disable paste, new, rename and delete commands and show a read-only badge. Write support for NTFS requires third-party drivers (FSKit-based or macFUSE); note this in help, do not ship one.
- **Design:** Show a lock badge on the drive tile and a status-bar note "Read-only volume" in the folder view.
- **Feasibility:** partial (NTFS write support is outside macOS)
- **Priority:** P1

#### DEV-013 — File system constraints when copying to drives
- **Windows:** Copying a file of 4 GB or more to FAT32 fails with "The file 'X' is too large for the destination file system." Names with `\ / : * ? " < > |` are rejected. FAT volume labels are uppercase with at most 11 characters.
- **Shortcut:** none
- **Mac:** Before copying, check `volumeMaximumFileSize` (FAT32: 4 GiB − 1), `volumeSupportsCaseSensitiveNames`, `volumeSupportsCasePreservedNames`, `volumeSupportsHardLinks`, `volumeSupportsSymbolicLinks`, `volumeSupportsExtendedSecurity` (ACLs), and name length and forbidden characters for msdos, exfat and smbfs targets (Windows-reserved names such as CON, PRN, AUX, NUL, COM1–9, LPT1–9; trailing dots and spaces). Show a Windows-worded conflict before the copy starts, not halfway through. Case-sensitive APFS targets: "a.txt" and "A.txt" can coexist; the conflict detector must use the target volume's case rules.
- **Design:** Use the shared copy-conflict dialog with a clear reason line.
- **Feasibility:** full
- **Priority:** P1

---

### 2. Drive operations

#### DEV-014 — Eject / Safely Remove Hardware
- **Windows:** Right-click a drive and choose **Eject**, or use the notification-area "Safely Remove Hardware and Eject Media" icon. On success a toast says "Safe To Remove Hardware — The 'USB Mass Storage Device' device can now be safely removed from the computer." If a handle is open: "Problem Ejecting USB Mass Storage Device — This device is currently in use. Close any programs or windows that might be using the device, and then try again." Ejecting an ISO unmounts it. Optical drives open the tray.
- **Shortcut:** Windows: none. Mac: ⌘E (Finder "Eject"); the sidebar ⏏ button.
- **Mac:** Primary path: `NSWorkspace.shared.unmountAndEjectDevice(at:)` (throws). For finer control use DiskArbitration: `DADiskCreateFromVolumePath`, then `DADiskCopyWholeDisk`, then `DADiskUnmount(whole, kDADiskUnmountOptionWhole, callback)`, then `DADiskEject`. A dissenter (`DADissenterGetStatus`, `DADissenterGetStatusString`) means the disk is busy. Find the blocking processes with `lsof -Fpcn +f -- /Volumes/X`, or `proc_listpids` plus `proc_pidinfo(PROC_PIDLISTFDS)` (libproc), and name them the way macOS 13+ Finder does ("The disk wasn't ejected because 'Preview' is using it."). Offer **Force Eject** (`kDADiskUnmountOptionForce`) after a warning. When the whole disk has several mounted partitions, ask "Do you want to eject 'X' only or all N volumes on the disk?" (Finder wording; buttons [Eject All] [Eject]). **Before unmounting, MacExplorer must release its own handles**: stop FSEvents streams and DispatchSource watchers, close open QuickLook previews and thumbnail generators on that volume, and navigate tabs away.
- **Design:** Mac success feedback is silent (the volume disappears), but a toast "‘NAME’ can now be safely removed" in the Windows style is useful and should be a setting (default on). Error alert: "The disk 'NAME' wasn't ejected because one or more programs may be using it." listing the apps, with the buttons [Force Eject…] [Try Again] [Cancel].
- **Feasibility:** full
- **Priority:** P0

#### DEV-015 — Eject All (Mac extra)
- **Windows:** No equivalent (each device is ejected separately).
- **Shortcut:** Mac: ⌥⌘E proposed (verify there is no conflict in the final menu).
- **Mac:** Iterate over the ejectable volumes of DEV-014 and aggregate the errors.
- **Design:** Goes in the This PC overflow menu and the menu bar File menu.
- **Feasibility:** full
- **Priority:** P2

#### DEV-016 — Rename a volume label
- **Windows:** F2, or Rename in the context menu, or the General tab of Properties. Limits: FAT/FAT32 11 characters (stored uppercase), exFAT 11 characters, NTFS 32 characters. Renaming the system drive needs administrator rights.
- **Shortcut:** Windows: F2. Mac: ↩ (Finder rename) and F2.
- **Mac:** `var rv = URLResourceValues(); rv.volumeName = newName; try url.setResourceValues(rv)` (`volumeNameKey` is settable), or `DADiskRename(disk, name, kDADiskRenameOptionDefault, cb)`, or `diskutil rename <disk> <name>` as a fallback. Validate per `volumeTypeName`: msdos 11 characters (uppercase is enforced by the driver), exfat 11 characters, APFS and HFS+ 255 UTF-8 bytes, no ":" (HFS+). Renaming the boot volume works for admin users (it asks for authorization); network volumes cannot be renamed; show "The volume can't be renamed."
- **Design:** Inline rename in the tile and sidebar, the same editor as for files. Localize the limit error.
- **Feasibility:** full
- **Priority:** P1

#### DEV-017 — Format drive
- **Windows:** The dialog is titled "Format NAME (E:)". Fields: Capacity; File system (NTFS, FAT32, exFAT, ReFS where available; the default depends on the size); Allocation unit size ("Default allocation size", 512 … 2048 kilobytes); [Restore device defaults]; Volume label; Format options: [x] Quick Format. Buttons [Start] [Close]. Confirmation: "WARNING: Formatting will erase ALL data on this disk. To format the disk, click OK. To quit, click CANCEL." Completion: "Format Complete." The system drive cannot be formatted ("You can't format this volume…").
- **Shortcut:** none
- **Mac:** `diskutil eraseVolume <personality> <name> <diskIdentifier>` for a single partition, or `diskutil eraseDisk <personality> <name> <GPT|MBR> <wholeDisk>` for the whole device (partition scheme). The personalities available on this Mac (verified locally): APFS, Case-sensitive APFS, ExFAT, MS-DOS (FAT), FAT12/16/32, Mac OS Extended (Journaled and Case-sensitive variants). No NTFS formatting. APFS (Encrypted) is done with `diskutil apfs eraseVolume … -passphrase` / `-stdinpassphrase`, or format first and then encrypt (DEV-024). The allocation unit maps to `newfs_msdos -c` / `newfs_exfat -b` (run `diskutil eraseVolume %noformat%` and then newfs; mark as advanced). Quick Format unchecked (full overwrite) maps to `diskutil secureErase`, or to zeroing for spinning disks only; on SSDs a full format is pointless and should be disabled with an explanation. `diskutil` says "Ownership of the affected disk is required" (verified locally): external disks attached by the console user can be erased without root, internal disks need the privileged helper (DEV-204). Parse progress from `diskutil` output (for example "[ / 0%..10%..20%.. ]"). A hard block prevents erasing the boot volume or its container.
- **Design:** A sheet with the same fields and order as Windows, Mac controls (pop-up buttons), and a destructive-style confirmation alert with a red "Erase" button. Default file system: ExFAT for removable media above 32 GB, MS-DOS (FAT32) up to 32 GB (Windows-like), APFS for internal disks.
- **Feasibility:** partial (no NTFS or ReFS; allocation unit size only for FAT and exFAT)
- **Priority:** P1

#### DEV-018 — Drive Properties: General tab
- **Windows:** The General tab has the icon plus a label text field; Type ("Local Disk", "USB Drive", "CD Drive", "Network Connection"); File system; Used space, Free space and Capacity, each in bytes and GB; a pie chart ("Drive C:"); a [Details] button (Storage settings); [Disk Cleanup]; [ ] "Compress this drive to save disk space"; [ ] "Allow files on this drive to have contents indexed in addition to file properties". Tabs: General, Tools, Hardware, Sharing, Security, Previous Versions, Quota, ReadyBoost (flash drives), Customize.
- **Shortcut:** Windows: Alt+Enter. Mac: ⌘I (and ⌥↩).
- **Mac:** Capacity keys as in DEV-002. Also show: Format (`volumeLocalizedFormatDescription`), Mount point, Device (`diskN sM`), Connection (DA protocol), Encrypted (`volumeIsEncrypted`), Journaled (`volumeIsJournaling`), Case-sensitive, Owners enabled (DEV-171), UUID, Created (`volumeCreationDate`), Purgeable space (important-usage minus strict free). The pie or donut chart is a SwiftUI `Chart` (`SectorMark`). Disk Cleanup → DEV-021. "Compress this drive" → not applicable (APFS per-file compression, DEV-166). Indexing checkbox → Spotlight for volume: `mdutil -s /Volumes/X` for status; toggling needs root (`mdutil -i on|off`) via the helper (DEV-204).
- **Design:** A Get Info-like panel with Windows' tab structure (segmented control: General, Tools, Hardware, Sharing & Permissions, Previous Versions). Tabs without a Mac equivalent (Quota, ReadyBoost) are omitted rather than shown empty.
- **Feasibility:** partial (drive compression and ReadyBoost have no equivalent)
- **Priority:** P1

#### DEV-019 — Tools tab: Error checking ("Check" / "Scan drive")
- **Windows:** "Error checking — This option will check the drive for file system errors. [Check]". The result dialog says "You don't need to scan this drive — We haven't found any errors on this drive. You can still scan the drive for errors if you want. → Scan drive". Repairs may need a restart for the system drive.
- **Shortcut:** none
- **Mac:** `diskutil verifyVolume <disk>` (read-only check, works live, using a snapshot for APFS) and `diskutil repairVolume <disk>` (needs the volume unmounted, or root for internal disks). Stream the output into a progress sheet. Map the results to Windows-like sentences ("No errors found", "Errors were found and repaired", "The volume could not be repaired; back up your data"). The boot volume can only be verified; repair requires Recovery, so show that guidance.
- **Design:** Label the button "Check…" with First Aid wording in the details ("Uses macOS First Aid").
- **Feasibility:** full
- **Priority:** P2

#### DEV-020 — Optimize and defragment drive
- **Windows:** Tools ▸ "Optimize and defragment drive" [Optimize] opens the Optimize Drives app (defragmentation for HDD, TRIM for SSD, scheduled weekly by default).
- **Shortcut:** none
- **Mac:** Not applicable. APFS on SSDs issues TRIM automatically; HFS+ performs on-the-fly defragmentation of small files. `trimforce` exists for third-party SSDs but requires root and a reboot, so it is not exposed.
- **Design:** Not shown. Help explains why.
- **Feasibility:** not-applicable (macOS manages TRIM and fragmentation itself)
- **Priority:** P2

#### DEV-021 — Disk Cleanup
- **Windows:** `cleanmgr` lists categories with sizes (Downloaded Program Files, Temporary Internet Files, Delivery Optimization Files, Recycle Bin, Temporary files, Thumbnails, and so on) plus [Clean up system files]. Windows 11 routes most of this to Settings ▸ System ▸ Storage ▸ Cleanup recommendations.
- **Shortcut:** none
- **Mac:** A "Free up space" sheet per volume with safe, user-scoped categories: that volume's Trash (DEV-100); MacExplorer's own thumbnail and preview caches; the user's `~/Library/Caches` (only with a clear warning, and excluding sandbox containers); large files (a Spotlight query `kMDItemFSSize > N` scoped to the volume, or a directory scan); old Downloads; and a link to System Settings ▸ General ▸ Storage (`x-apple.systempreferences:com.apple.settings.Storage`). Show purgeable space. Never delete system files.
- **Design:** A checkbox list with sizes and a total, like cleanmgr, in Mac styling.
- **Feasibility:** partial (macOS has no public cleanup handler registry; only safe user-level categories are offered)
- **Priority:** P2

#### DEV-022 — Hardware tab
- **Windows:** Lists all disk drives with Name, Type and Device Properties (Manufacturer, Location, Device status) and a [Properties] button (Device Manager).
- **Shortcut:** none
- **Mac:** DiskArbitration description keys `kDADiskDescriptionDeviceModelKey`, `kDADiskDescriptionDeviceVendorKey`, `kDADiskDescriptionDeviceProtocolKey`, `kDADiskDescriptionDeviceInternalKey`, `kDADiskDescriptionMediaNameKey`, `kDADiskDescriptionMediaSizeKey`, `kDADiskDescriptionMediaRemovableKey`, `kDADiskDescriptionBusNameKey`. `diskutil info -plist <disk>` adds SMARTStatus, SolidState and the partition scheme.
- **Design:** A simple key/value list with a "System Information…" button.
- **Feasibility:** full
- **Priority:** P2

#### DEV-023 — Other drive tabs: Sharing, Security, Previous Versions, Quota, ReadyBoost, Customize
- **Windows:** Sharing ("Advanced Sharing…" for the drive root), Security (NTFS ACLs), Previous Versions (shadow copies and File History), Quota (NTFS per-user disk quotas), ReadyBoost (use a flash drive as cache), Customize (folder template and folder icon for non-system drives).
- **Shortcut:** none
- **Mac:** Sharing → DEV-056. Security → DEV-157 (the drive root's POSIX/ACL plus "Ignore ownership on this volume", DEV-171). Previous Versions → DEV-152/DEV-154 (Time Machine). Quota → APFS volume quota and reserve from `diskutil apfs list -plist` (read-only display; changing needs `diskutil apfs setQuota` with root). ReadyBoost → not applicable. Customize → change the volume icon (DEV-026).
- **Design:** Only tabs with content are shown.
- **Feasibility:** partial (Quota is read-only; ReadyBoost is not applicable)
- **Priority:** P2

#### DEV-024 — BitLocker / BitLocker To Go → FileVault and APFS encryption
- **Windows:** Turn on BitLocker (legacy context menu), Manage BitLocker, Unlock drive. Locked drives show a padlock icon; opening one prompts "Enter password to unlock this drive" with "More options" (recovery key, "Automatically unlock on this PC").
- **Shortcut:** none
- **Mac:** Boot volume: FileVault. Show the status with `fdesetup status` (no root needed) and deep-link to System Settings ▸ Privacy & Security ▸ FileVault. External APFS volumes: **Encrypt "NAME"…** runs `diskutil apfs encryptVolume <disk> -user disk -stdinpassphrase` (the passphrase goes over stdin, never argv; a hint can be set with `diskutil apfs setPassphraseHint`). This is the same as Finder's "Encrypt" context command. HFS+ volumes must be erased as APFS (Encrypted) first; explain this. **Decrypt** runs `diskutil apfs decryptVolume`. **Unlock** a locked volume: macOS shows its own unlock prompt when the disk is attached ("Remember this password in my keychain"). For volumes that were skipped, use `diskutil apfs unlockVolume <disk> -stdinpassphrase` (verified locally that the option exists). Detect locked volumes via DiskArbitration (not mounted, APFS role, and `diskutil apfs list -plist` → "Locked": true). BitLocker volumes cannot be read by macOS; label them "BitLocker-encrypted (not supported on macOS)".
- **Design:** A padlock badge on the tile, context items "Encrypt…", "Decrypt…", "Unlock…", "Change Password…" (`diskutil apfs changePassphrase`). Password entry is a Mac secure text field (`NSSecureTextField`), with an optional Keychain save under MacExplorer's own service name (`kSecClassGenericPassword`); the system's own APFS keychain entries are private and not reused.
- **Feasibility:** partial (BitLocker itself is not supported; FileVault and APFS encryption are its Mac counterparts)
- **Priority:** P2

#### DEV-025 — AutoPlay
- **Windows:** When removable media or a device is inserted, a toast says "USB Drive (E:) — Select to choose what happens with removable drives." The chooser offers "Configure storage settings (Settings)", "Open folder to view files (File Explorer)", "Take no action", and for media "Import photos and videos (Photos)" and "Play (Media Player)". Settings ▸ Bluetooth & devices ▸ AutoPlay: "Use AutoPlay for all media and devices" (on) and "Choose AutoPlay defaults" per Removable drive / Memory card / (devices), with "Ask me every time" as an option. The legacy context menu has "Open AutoPlay…".
- **Shortcut:** none
- **Mac:** Detect via `DARegisterDiskAppearedCallback` (whole disks with mountable volumes) plus `NSWorkspace.didMountNotification` (the mount path). Classify: memory card (DCIM folder present, or media name contains "SD"/"Card"), removable drive, camera/phone (ICDeviceBrowser, DEV-028), optical (DEV-040). Show a `UNUserNotificationCenter` notification with actions (UNNotificationCategory with actions "Open in MacExplorer", "Import with Photos", "Take no action") or an in-app HUD if notifications are denied. Persist the per-class choice. "Import photos and videos" opens Photos (`/System/Applications/Photos.app`) or Image Capture via `NSWorkspace.open(_:withApplicationAt:configuration:)`. The Image Capture per-device "Connecting this device opens" setting is `ICDevice.autolaunchApplicationPath` (read-write, macOS); expose it for cameras.
- **Design:** Settings ▸ AutoPlay pane that mirrors Windows (a master toggle and one pop-up per media class). The notification body follows the Windows wording.
- **Feasibility:** partial (macOS has no system-wide AutoPlay handler registry; MacExplorer must be running to react)
- **Priority:** P2

#### DEV-026 — Change drive icon
- **Windows:** Drive icons can be customized via `autorun.inf` (icon=) or the registry (DriveIcons); the Customize tab applies only to folders.
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.setIcon(image, forFile: volumeRoot, options: [])` writes `.VolumeIcon.icns` and sets the custom-icon flag; nil restores the default. Read `autorun.inf` `icon=` on FAT/exFAT media to show the Windows-intended icon (P2 nicety, read-only).
- **Design:** In Properties ▸ General, clicking the icon lets the user paste or choose an image (Finder Get Info behaviour).
- **Feasibility:** full
- **Priority:** P2

---

### 3. Removable media, phones and cameras

#### DEV-027 — USB drives and memory cards
- **Windows:** They appear under This PC and as top-level navigation-pane nodes with a USB or SD icon. Memory cards with DCIM trigger photo-import AutoPlay.
- **Shortcut:** none
- **Mac:** Standard mounted volumes (DEV-001–DEV-014). Detect cards via DA `kDADiskDescriptionDeviceProtocolKey == "Secure Digital"` (built-in readers), or the media name, or a DCIM folder. Access requires TCC "Removable Volumes" consent (`NSRemovableVolumesUsageDescription`). The first access prompts "MacExplorer would like to access files on a removable volume." With Full Disk Access this is covered.
- **Design:** Use the SD-card SF Symbol (`sdcard`) for cards and the external-drive symbol otherwise.
- **Feasibility:** full
- **Priority:** P0

#### DEV-028 — Cameras and phones over PTP/MTP as browsable devices
- **Windows:** MTP and PTP devices (phones, cameras) appear in This PC ▸ Devices and drives (for example "Apple iPhone", "Galaxy S24") and are browsable as folders ("Internal Storage" ▸ DCIM ▸ 100APPLE). Files can be copied out, deleted and (MTP only) copied in. They have no drive letter, and some operations (Details columns, previews) are limited.
- **Shortcut:** none
- **Mac:** `ImageCaptureCore`: `ICDeviceBrowser` (`browsedDeviceTypeMask = [.camera]` plus local, shared, Bonjour and Bluetooth location masks), delegate `deviceBrowser(_:didAdd:moreComing:)`. Then `ICCameraDevice.requestOpenSession()`, `mediaFiles` / `contents` (ICCameraFolder / ICCameraFile tree), `requestThumbnail`, `requestMetadata`, `requestDownloadFile(_:options:downloadDelegate:didDownloadSelector:contextInfo:)` with `ICDownloadOption.downloadsDirectoryURL`, `.saveAsFilename`, `.overwrite`, and `requestDeleteFiles(_:deleteFailed:completion:)`. Present it as a virtual file system node (a `VirtualLocation` provider) so the list, icons, thumbnails, copy-out (the copy engine calls ICC downloads) and delete work through the same UI. Note: the ICC authorization APIs (`requestContentsAuthorization`, `requestControlAuthorization`) are iOS-only and unavailable on macOS (checked in SDK 26.5). Uploading to the device is not supported by ICC for most cameras.
- **Design:** Device node with a camera or phone icon under Devices and drives; read-only badge; the context menu offers "Import…", "Delete from device", "Open Image Capture".
- **Feasibility:** partial (PTP camera roll only; no general MTP storage, no copying onto the device)
- **Priority:** P2

#### DEV-029 — iPhone and iPad
- **Windows:** "Apple iPhone" appears via the Apple Mobile Device driver as a PTP device showing DCIM only (after "Trust this computer").
- **Shortcut:** none
- **Mac:** The same as DEV-028; ICC handles iPhone and iPad (Trust prompt on the device). App file-sharing folders (Finder ▸ iPhone ▸ Files) use the private MobileDevice framework → not available; offer "Open in Finder" for that.
- **Design:** Name the device from `ICDevice.name`, with an iPhone SF Symbol.
- **Feasibility:** partial (photos and videos only; app documents require Finder)
- **Priority:** P2

#### DEV-030 — Android and other MTP devices
- **Windows:** Full MTP browsing of internal storage and SD card, copying both ways, creating folders.
- **Shortcut:** none
- **Mac:** macOS has no MTP support. ICC works only if the phone is switched to "PTP / Transfer photos" mode. Full MTP would need libmtp plus libusb (LGPL, dynamically linked, USB access through IOKit; no special entitlement when not sandboxed). Recommendation: phase 2 optional module; v1 shows a helpful empty state ("Switch your phone to 'Transfer photos (PTP)' or use a file transfer app").
- **Design:** Detect Android vendor IDs over IOKit (`IOServiceMatching("IOUSBHostDevice")`) to show the hint.
- **Feasibility:** partial (MTP needs a third-party library; PTP mode works through ICC)
- **Priority:** P2

#### DEV-031 — "Import pictures and videos"
- **Windows:** Context menu on a device or card ("Import pictures and videos") and AutoPlay open the Photos app import flow.
- **Shortcut:** none
- **Mac:** Open Photos or Image Capture with the device (`NSWorkspace.open(_:withApplicationAt:)` on the app; Photos auto-shows the import view for connected cameras). A built-in "Import to folder…" option uses ICC downloads into a chosen folder with date-based subfolders (a Windows Photos-like option "Group by month").
- **Design:** Sheet: destination (default ~/Pictures), subfolder naming, "Delete after import" checkbox.
- **Feasibility:** full
- **Priority:** P2

#### DEV-032 — Phone Link: mobile device in File Explorer (wireless Android)
- **Windows:** Since 2024/2025, Settings ▸ Bluetooth & devices ▸ Mobile devices ▸ "Show mobile device in File Explorer" mounts a paired Android phone wirelessly as a navigation-pane node (browse, copy, drag and drop). In late 2025 Phone Link's Photos moved into File Explorer. There is no iPhone support.
- **Shortcut:** none
- **Mac:** No public API for wireless phone file systems. iPhone Mirroring (macOS 15+) supports drag and drop but has no API. AirDrop (DEV-139) is the practical substitute.
- **Design:** Not shown.
- **Feasibility:** not-applicable (no macOS API)
- **Priority:** P2

---

### 4. Disk images and optical media

#### DEV-033 — Mount ISO and IMG images
- **Windows:** Double-clicking an .iso (or .img) mounts it as a virtual DVD drive with the next free letter and opens it. The context menu shows **Mount** and **Burn disc image**. Failure: "Sorry, there was a problem mounting the file." Mounted images show **Eject**.
- **Shortcut:** Enter (open = mount). Mac: ⌘↓ / ↩ open.
- **Mac:** `hdiutil attach -plist [-readonly] <file>`. On macOS 27 `hdiutil attach` prints "WARNING: 'hdiutil attach ...' is deprecated. Please use 'diskutil image attach ...' instead." (verified locally); `diskutil image attach --plist [--readOnly] <image-url>` exists there. Choose at runtime: prefer `diskutil image attach` when available, fall back to `hdiutil attach`. ISO 9660/UDF mount read-only. Raw `.img` files may need `-imagekey diskimage-class=CRawDiskImage`. Parse the plist for the mount point, navigate the current tab there (Windows opens the drive), and do **not** hand it to Finder's DiskImageMounter (which would open a Finder window).
- **Design:** Double-click mounts and navigates (setting: "Open disk images: Mount and open in MacExplorer / Open with default app"). Shows an indeterminate progress HUD for large images ("Verifying…" can take time). Verification stays on by default; `-noverify` is only an advanced setting.
- **Feasibility:** full
- **Priority:** P1

#### DEV-034 — Mount VHD / VHDX
- **Windows:** .vhd and .vhdx mount via the context menu (Mount) and appear as disks; Eject unmounts.
- **Shortcut:** none
- **Mac:** No native support. A **fixed** VHD is raw data plus a 512-byte footer; it can be attached with `hdiutil attach -imagekey diskimage-class=CRawDiskImage` (verify the footer is tolerated). Dynamic or differencing VHD and all VHDX variants are unsupported; showing "This disk image format isn't supported on macOS" is the honest behaviour.
- **Design:** The Mount command is present but disabled with a tooltip for unsupported variants.
- **Feasibility:** partial (fixed VHD only, experimental)
- **Priority:** P2

#### DEV-035 — Mac-native images (DMG, sparseimage, sparsebundle, CDR) including encrypted ones
- **Windows:** Not applicable on Windows; included because a Mac Finder replacement must handle them.
- **Shortcut:** ↩/⌘↓ open
- **Mac:** Same attach path as DEV-033. Encrypted images: detect with `hdiutil isencrypted <file>`, ask for the password in our sheet, and pass it with `-stdinpass` (or `--stdinpassphrase` for `diskutil image`), never as an argument. Offer "Remember password in Keychain". Images with a software license agreement (SLA) print the agreement and need `-noautoopen`/accept handling; display the text and pass "Y" on stdin only after the user accepts. Show internet-enabled and quarantine info (Gatekeeper still evaluates apps inside).
- **Design:** Same as Finder: the image mounts and its volume opens in a new tab.
- **Feasibility:** full
- **Priority:** P1

#### DEV-036 — Eject a disk image and show its source
- **Windows:** Eject in the context menu of the virtual drive; Properties show it as a "CD Drive" or "Local Disk".
- **Shortcut:** ⌘E
- **Mac:** `hdiutil detach /dev/diskN` (or DEV-014 DA eject; `DADiskEject` works for images). The source image path comes from `hdiutil info -plist` → `images[].image-path` mapped by `system-entities[].dev-entry`. Show "Disk image: /path/file.dmg" in Properties with a "Reveal image file" button.
- **Design:** The tile's secondary line reads "Disk image".
- **Feasibility:** full
- **Priority:** P1

#### DEV-037 — Burn disc image
- **Windows:** Context menu **Burn disc image** opens Windows Disc Image Burner (isoburn.exe) with a drive selector, "Verify disc after burning" and [Burn].
- **Shortcut:** none
- **Mac:** `hdiutil burn <image> [-verifyburn] [-eject]` is still listed on macOS 27 (verified locally), and DiscRecording/DiscRecordingUI frameworks are in SDK 26.5 (verified locally). Use `DRBurnSetupPanel`/`DRBurnProgressPanel` (DiscRecordingUI) for the native flow, or hdiutil with progress parsing. Reports of broken Finder image burning on Sequoia exist; test on real hardware.
- **Design:** A sheet with a drive pop-up, [x] Verify, [x] Eject when done; mirrors isoburn.
- **Feasibility:** partial (depends on attached optical hardware; test coverage is limited)
- **Priority:** P2

#### DEV-038 — Burn files to disc, Finish burning, Erase disc
- **Windows:** Inserting blank media and dropping files asks "How do you want to use this disc?" with "Like a USB flash drive" (Live File System/UDF) or "With a CD/DVD player" (Mastered). Files wait in "Files Ready to Be Written to the Disc", then **Finish burning** (ribbon Drive Tools ▸ Finish burning; wizard with disc title, recording speed, "Close the wizard after the files have been burned"). RW media: **Erase this disc**.
- **Shortcut:** none
- **Mac:** Mastered mode only: DiscRecording (`DRFolder`/`DRFile` virtual hierarchy, `DRTrack.trackForRootFolder`, `DRBurn`) or build a hybrid image (`hdiutil makehybrid -iso -joliet -udf`) and burn it with DEV-037. Erase: `drutil erase quick|full` or `DRErase`. Live File System (packet writing) is not supported on macOS.
- **Design:** A virtual "Burn Folder" (Finder has burn folders, `.fpbf`) in the optical drive node with a "Burn…" button.
- **Feasibility:** partial (no Live File System mode)
- **Priority:** P2

#### DEV-039 — Create a disk image from a folder (Mac extra)
- **Windows:** No equivalent in Explorer (Windows can only create VHDs in Disk Management).
- **Shortcut:** none
- **Mac:** `hdiutil create -srcfolder <folder> -format UDZO|ULFO|ULMO|UDBZ|UDRO|UDRW|UDSP -volname <name> [-encryption AES-256 -stdinpass] <out.dmg>` (or `diskutil image create` on 27+).
- **Design:** Context menu "New Disk Image from 'Folder'…" with a sheet listing format, encryption and name.
- **Feasibility:** full
- **Priority:** P2

#### DEV-040 — Optical drive presentation and audio CDs
- **Windows:** "DVD RW Drive (D:)" with the media label; audio CDs show tracks as .cda files; empty drives follow "Hide empty drives".
- **Shortcut:** ⌘E eject (opens the tray)
- **Mac:** `cd9660`, `udf` and `cddafs` volumes (audio CD tracks appear as .aiff files via cddafs). The optical drive without media is visible through DiscRecording `DRDevice.devices()` (optional, when "Hide empty drives" is off). Eject a drive without media with `drutil eject` / `DRDevice.ejectMedia()`.
- **Design:** Optical SF Symbol (`opticaldisc`).
- **Feasibility:** full
- **Priority:** P2

---

### 5. Network

#### DEV-041 — Network folder: discovery of computers, media devices and infrastructure
- **Windows:** The Network node lists discovered devices grouped by category: **Computer**, **Media Devices**, **Network Infrastructure** (routers), **Other Devices**, **Printers**, **Scanners**. Discovery uses Function Discovery: WS-Discovery (UDP 3702), SSDP/UPnP (UDP 1900), NetBIOS and LLMNR. Double-clicking a computer lists its shares.
- **Shortcut:** Windows: none. Mac: ⇧⌘K (Finder "Network").
- **Mac:** `NWBrowser(for: .bonjour(type:domain:))` (Network framework) for `_smb._tcp`, `_afpovertcp._tcp` (hide on macOS 27+, where the AFP client was removed; `mount_afp` is absent on this macOS 27 machine, verified locally), `_nfs._tcp`, `_webdav._tcp`, `_webdavs._tcp`, `_sftp-ssh._tcp`, `_ssh._tcp`, `_ftp._tcp`, `_adisk._tcp` (Time Machine disks), `_device-info._tcp` (TXT `model=` gives the Mac model for icons), `_airplay._tcp` and `_raop._tcp` (media devices), `_ipp._tcp`, `_ipps._tcp`, `_printer._tcp` (printers), `_uscan._tcp`/`_scanner._tcp` (scanners), `_rfb._tcp` (screen sharing). Windows PCs without Bonjour: implement a WS-Discovery Probe (multicast 239.255.255.250:3702 with `NWConnectionGroup` + `NWMulticastGroup`) and an SSDP M-SEARCH (239.255.255.250:1900) for UPnP media and routers; parse `LOCATION` device descriptions for friendlyName, manufacturer and presentationURL. NetBIOS name resolution via `smbutil lookup <name>` as a fallback. Merge entries by host name and IP into one "computer" item.
- **Design:** Group by category with the same headers as Windows. Icons: SF Symbols `desktopcomputer`, `laptopcomputer`, `server.rack`, `printer`, `scanner`, `tv`, `wifi.router`. Also a "Network" item in the sidebar and Go ▸ Network.
- **Feasibility:** full (discovery of Windows PCs relies on WS-Discovery, which must be implemented in-house)
- **Priority:** P1

#### DEV-042 — "Network discovery is turned off" banner → Local Network permission
- **Windows:** A yellow info bar: "Network discovery is turned off. Network computers and devices are not visible. Click to change…" with "Turn on network discovery and file sharing".
- **Shortcut:** none
- **Mac:** macOS 15+ applies Local Network privacy to all apps. MacExplorer must declare `NSLocalNetworkUsageDescription` and every service type in `NSBonjourServices`; the first browse triggers the "Allow MacExplorer to find devices on local networks?" prompt. Detect denial (`NWBrowser` state `.waiting` with a policy-denied error, `kDNSServiceErr_PolicyDenied` −65570) and show the Windows-style bar: "Local network access is turned off. Network computers and devices are not visible. Click to open Privacy settings…" linking to `x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork`. Also show when File Sharing on this Mac is off only if the user tries to share (DEV-056).
- **Design:** An inline banner (a Mac-style `NSInfoBar`-like strip under the toolbar), dismissible.
- **Feasibility:** full
- **Priority:** P1

#### DEV-043 — Browse a server: share list
- **Windows:** Opening `\\server` (or a computer in Network) lists its shared folders and printers (SRVSVC NetShareEnum), hides `$` admin shares; an authentication prompt appears if needed.
- **Shortcut:** none
- **Mac:** Authenticate by opening a session/mount through NetFS (DEV-046). List shares with `smbutil view //[domain;][user@]server` (by default it reuses the existing session; `-N` never prompts, `-G` allows guest, `-g` guest only, `-f` does not share the session; verified in the local man page). Parse the table (Share, Type, Comments); filter `$` shares unless "Show hidden shares" is on. Fallback: `NetFSMountURLAsync` on `smb://server` (no share path) with `kNAUIOptionKey: kNAUIOptionAllowUI` shows the system share picker. Opening a share then mounts it (DEV-044) and navigates.
- **Design:** The server appears as a folder containing share "folders" with a network-share icon; the address bar reads `\\server` or `smb://server` depending on the path style setting.
- **Feasibility:** full
- **Priority:** P1

#### DEV-044 — Map network drive
- **Windows:** This PC ▸ "…" ▸ **Map network drive** (also in the Network and This PC context menus). The dialog "What network folder would you like to map?" has **Drive** (letter drop-down, defaults to the highest free letter, starting at Z:), **Folder** (combo box with history, [Browse…], "Example: \\\\server\\share"), [x] **Reconnect at sign-in** (checked by default), [ ] **Connect using different credentials**, the link "Connect to a Web site that you can use to store your documents and pictures", and [Finish]/[Cancel]. The mapped drive appears under This PC ▸ Network locations as "share (\\\\server) (Z:)".
- **Shortcut:** Windows: none. Mac: ⌘K (Finder Connect to Server).
- **Mac:** Build the URL from the Folder field (UNC → `smb://server/share/sub`, DEV-050). Mount with `NetFSMountURLAsync(url, nil /*mountpath: default /Volumes*/, user, pass, openOptions, mountOptions, &requestID, queue, callback)`. openOptions: `kNAUIOptionKey: kNAUIOptionAllowUI` (system authentication UI with "Remember this password in my keychain"). mountOptions: `kNetFSSoftMountKey` (avoids hangs), optional `kNetFSMountAtMountDirKey`. The callback returns the mount points (`CFArray` of paths). Save a "mapped drive" record `{id, url, displayName (letter-like alias), reconnectAtSignIn, useDifferentCredentials, lastMountPath}` in the app database. The "drive letter" becomes an optional **alias label** (for example "Z:") displayed in brackets, preserving familiarity without pretending to be a real drive letter. [Browse…] opens the Network browser (DEV-041/043) in a sheet.
- **Design:** A sheet modeled on the Windows dialog, but in Mac style: Folder combo with recent servers (Finder keeps them too), a "+" to favorite, checkboxes as in Windows. The saved entry shows in This PC ▸ Network locations and in the sidebar.
- **Feasibility:** partial (no drive letters; a label is used instead)
- **Priority:** P1

#### DEV-045 — Reconnect at sign-in
- **Windows:** Persistent mappings reconnect at logon (credentials from Credential Manager). Unreachable servers show the drive with a red X ("Disconnected Network Drive") and a notification "Could not reconnect all network drives".
- **Shortcut:** none
- **Mac:** On app launch, and optionally from a login item (DEV-196), iterate through the mappings with `reconnectAtSignIn == true` and call `NetFSMountURLAsync` with `kNAUIOptionKey: kNAUIOptionNoUI` (Keychain credentials are used automatically). On failure, mark the entry disconnected (DEV-052) and post one aggregated notification. Also reconnect on network changes (`NWPathMonitor` becoming satisfied) and on wake (`NSWorkspace.didWakeNotification`).
- **Design:** A setting "Reconnect network drives at login" (per mapping) plus "Show a notification when drives can't be reconnected".
- **Feasibility:** full (requires MacExplorer or its login item to run at login)
- **Priority:** P1

#### DEV-046 — Credentials: "Connect using different credentials" and Keychain
- **Windows:** The Windows Security dialog "Enter network credentials" (User name, Password, [x] Remember my credentials). Credentials are stored in Credential Manager. Only one set of credentials per server is allowed per logon session ("Multiple connections to a server or shared resource by the same user, using more than one user name, are not allowed…").
- **Shortcut:** none
- **Mac:** Use the NetFS UI: `kNAUIOptionForceUI` forces the credential prompt; `kNetFSForceNewSessionKey: true` opens a new session instead of reusing an existing one (the header keys were verified in SDK 26.5); guest: `kNetFSUseGuestKey`. Keychain items (`kSecClassInternetItem`, `kSecAttrProtocol` SMB/AFP/HTTP(S)/FTP, `kSecAttrServer`, `kSecAttrAccount`) are written by the NetFS UI when "Remember this password" is checked; MacExplorer never handles plaintext passwords for SMB. For Kerberos/AD environments NetFS uses existing tickets automatically. "Forget saved password" deletes the Keychain item (`SecItemDelete`) after confirmation.
- **Design:** Rely on the system dialog (a familiar Mac look, with Keychain integration). Per-mapping context menu "Connect as…", "Forget password".
- **Feasibility:** full
- **Priority:** P1

#### DEV-047 — "Connect to a Web site…" link (WebDAV)
- **Windows:** The link in the Map Network Drive dialog opens the Add Network Location wizard (DEV-049).
- **Shortcut:** none
- **Mac:** Same flow: opens DEV-049.
- **Design:** A link button at the bottom of the sheet.
- **Feasibility:** full
- **Priority:** P2

#### DEV-048 — Disconnect network drive
- **Windows:** Context menu **Disconnect** on a mapped drive, or This PC ▸ "…" ▸ **Disconnect network drive** (a dialog "Select the network drive(s) you want to disconnect" listing Drive and Network Path, with [OK]). With open files: "There are open files and/or incomplete directory searches pending on the connection to Z:. Are you sure that you want to continue disconnecting them?" Disconnecting a persistent mapping also removes it.
- **Shortcut:** Mac: ⌘E on a network volume (Finder ejects network volumes with ⌘E).
- **Mac:** Unmount via DEV-014 (`DADiskUnmount` or `FileManager.default.unmountVolume(at:options:)`; `kDADiskUnmountOptionForce` or `diskutil unmount force` when busy, after a warning). Then remove the saved mapping only if the user chose "Disconnect and forget" (Windows semantics: Disconnect removes the persistent mapping); plain "Eject" keeps it. Make the difference explicit.
- **Design:** Context items "Disconnect" (unmount and forget, Windows) and "Eject" (unmount, keep); the multi-select dialog from Windows as a sheet.
- **Feasibility:** full
- **Priority:** P1

#### DEV-049 — Add a network location wizard and "Network locations"
- **Windows:** A wizard: Welcome → "Where do you want to create this network location?" → **Choose a custom network location** → "Specify the location of your website" (Internet or network address; examples `\\server\share`, `http://webserver/share`, `ftp://ftp.microsoft.com`) → for FTP "Specify a user name and password, if required" with [x] **Log on anonymously** and User name → "What do you want to name this location?" → finish with [x] "Open this network location when I click Finish". Creates a folder shortcut in `%AppData%\Microsoft\Windows\Network Shortcuts`, shown under This PC ▸ Network locations. It does not mount a drive letter.
- **Shortcut:** none
- **Mac:** Save a "network location" record (url, name, anonymous flag, user name) without mounting. Opening it mounts through NetFS (SMB, NFS, WebDAV `http(s)://`, FTP `ftp://` read-only via `mount_ftp`/`ftp.fs`, present on macOS 27, verified locally), or opens an in-app read-only FTP view if the mount fails. Anonymous FTP uses `kNetFSUseGuestKey`/user "anonymous". Optionally also write a Finder-compatible `.inetloc`/server alias into the user's chosen folder.
- **Design:** A three-step sheet (Address → Credentials (FTP only) → Name), checkbox "Open this network location when I click Done". The items show in This PC ▸ Network locations with a globe or server icon.
- **Feasibility:** full
- **Priority:** P2

#### DEV-050 — UNC and network path syntax
- **Windows:** The address bar and Run accept `\\server\share\path`, `\\192.168.1.10\share`, `\\server.domain.local\share`, admin shares (`\\server\c$`), WebDAV UNC (`\\server@SSL@443\DavWWWRoot\folder`), `\\wsl.localhost\Ubuntu`, and `file://server/share`. Environment variables and `shell:` monikers expand (DEV-118).
- **Shortcut:** Alt+D / Ctrl+L focus the address bar (view area). Mac: ⌘L, ⇧⌘G (Go to Folder).
- **Mac:** A path parser that converts: `\\host\share\p` → `smb://host/share/p`; `\\host@SSL@port\DavWWWRoot\p` → `https://host:port/p`; `\\host@port\DavWWWRoot\p` → `http://host:port/p`; `\\host\DavWWWRoot\p` → `http://host/p`; `file://host/share` → `smb://host/share`. Accept native `smb://`, `nfs://`, `afp://` (macOS 26 only), `ftp://`, `http(s)://` (WebDAV), and `cifs://`. After mounting, navigate to the local mount path plus the sub-path and remember the mapping `smb://host/share` ↔ `/Volumes/share` so the breadcrumb can display the UNC form. Reject `\\?\` and `\\.\` device paths with a clear message.
- **Design:** The address bar shows the network form (`\\server\share\folder` in the Windows path style, `smb://server/share/folder` in the Mac style) while the volume is mounted; the setting "Path style: Windows / macOS" belongs to the navigation area.
- **Feasibility:** full
- **Priority:** P1

#### DEV-051 — Protocol support matrix
- **Windows:** SMB 1/2/3 (SMB1 disabled by default), WebDAV (WebClient service), FTP (read/write through Explorer's legacy FTP folder), NFS (optional client feature).
- **Shortcut:** none
- **Mac:** SMB 2/3 via `smbfs` (read/write); NFS via `mount_nfs`; WebDAV via `mount_webdav` (read/write, `http`/`https`); FTP via `mount_ftp` (read-only); AFP only on macOS 26 (removed in macOS 27, so hide it there); SFTP is not native (possible later via an FSKit module (FSKit.framework is present in SDK 26.5) or a built-in SFTP client, P2). Detect capability at runtime by checking `/System/Library/Filesystems/<fs>.fs` and `/sbin/mount_<fs>`.
- **Design:** "Connect to Server" accepts all supported schemes; unsupported schemes give "This kind of server isn't supported on this Mac."
- **Feasibility:** partial (FTP is read-only; no SFTP in v1; AFP only on macOS 26)
- **Priority:** P1

#### DEV-052 — Disconnected mapped drives and offline behaviour
- **Windows:** Persistent mappings stay visible when the server is unreachable (red X icon, "Disconnected Network Drive"); clicking them tries to reconnect ("An error occurred while reconnecting Z: to \\\\server\\share … The network path was not found.").
- **Shortcut:** none
- **Mac:** Show saved mappings that are not mounted as grey items with a "not connected" badge; clicking calls DEV-045's mount with UI allowed. Monitor mounted network volumes for disappearance (`didUnmount`, or stale mounts: `statfs` timeouts); soft mounts (`kNetFSSoftMountKey`) prevent the UI from freezing. All file I/O on network volumes runs off the main thread with timeouts.
- **Design:** A disconnected badge (SF Symbol `xmark.circle.fill` in red) on the icon, the same meaning as Windows' red X.
- **Feasibility:** full
- **Priority:** P1

#### DEV-053 — Network error messages
- **Windows:** "Windows cannot access \\\\server\\share. Check the spelling of the name. Otherwise, there might be a problem with your network… Error code: 0x80070035 The network path was not found." "Access is denied." "The specified network password is not correct." "You can't access this shared folder because your organization's security policies block unauthenticated guest access."
- **Shortcut:** none
- **Mac:** Map the NetFS/POSIX errors: `ENOENT`/`EHOSTUNREACH`/`ETIMEDOUT`/`ECONNREFUSED` → "path not found / server not reachable"; `EAUTH` (80) and `EACCES` → access denied / wrong password; user cancel (−128 / `ECANCELED`) → no alert; `EINVAL` → invalid address; `ENOTSUP` → protocol not supported; `EEXIST` → already mounted (reuse the mount). Include a [Diagnose] button that opens Wireless Diagnostics or prints `ping`/`nc -z host 445` results.
- **Design:** A Mac alert with a Windows-equivalent message and the technical code in a disclosure section.
- **Feasibility:** full
- **Priority:** P1

#### DEV-054 — Deleting on network locations
- **Windows:** Items on network shares are deleted permanently: "Are you sure you want to permanently delete this file?" (no Recycle Bin).
- **Shortcut:** Delete / ⌘⌫
- **Mac:** SMB shares often have no usable `.Trashes`; `FileManager.trashItem` fails with `NSFeatureUnsupportedError`/`EPERM` on many servers. Detect beforehand (the volume is not local and no trash is possible) and show Finder's equivalent: "Are you sure you want to delete 'X'? This item will be deleted immediately. You can't undo this action." Then `removeItem`.
- **Design:** One consistent permanent-delete dialog (DEV-097).
- **Feasibility:** full
- **Priority:** P0

#### DEV-055 — Characters invalid on Windows when using SMB
- **Windows:** Names cannot contain `\ / : * ? " < > |` or end with a space or period.
- **Shortcut:** none
- **Mac:** macOS smbfs maps such characters in Mac file names to Unicode private-use characters (the Services for Macintosh mapping, for example ":" → U+F022), which look odd on Windows. When copying or renaming onto `smbfs` volumes, warn and offer "Replace invalid characters with '_'" (a setting). Also normalize names to NFC when writing to SMB and to archives (APFS preserves the form typed; Windows expects NFC).
- **Design:** An inline rename warning and a copy-conflict reason line.
- **Feasibility:** full
- **Priority:** P2

#### DEV-056 — Share a folder on the network (Sharing tab, "Give access to", Advanced Sharing)
- **Windows:** Folder Properties ▸ Sharing: "Network File and Folder Sharing" [Share…] (people picker with Read or Read/Write) and [Advanced Sharing…] ([x] Share this folder, Share name, "Limit the number of simultaneous users", Permissions, Caching). The legacy context menu "Give access to" ▸ Remove access / Specific people….
- **Shortcut:** none
- **Mac:** File Sharing must be enabled in System Settings ▸ General ▸ Sharing (read with `launchctl print system/com.apple.smbd`, or check that `sharing -l` works). Add a share point with `sharing -a <path> -S <name> -s 001` (SMB only), remove with `sharing -r <name>`; both need root → privileged helper (DEV-204). Per-user access uses the folder's POSIX/ACL (DEV-158). Finder's "Shared Folder" checkbox in Get Info is the Mac equivalent.
- **Design:** Properties ▸ Sharing: "[ ] Share this folder on the network", share name, "Open Sharing settings…" link. Enabling it asks for administrator authorization.
- **Feasibility:** partial (needs File Sharing turned on and admin rights; no caching options)
- **Priority:** P2

#### DEV-057 — Media devices, routers and "View device webpage"
- **Windows:** DLNA media servers and renderers appear under Media Devices (double-click opens Media Player). Routers appear under Network Infrastructure with "View device webpage".
- **Shortcut:** none
- **Mac:** SSDP discovery (DEV-041) gives `presentationURL`; "View device webpage" opens it in the default browser. Browsing DLNA media servers (UPnP ContentDirectory) is a P2 read-only virtual folder; playback goes to DEV-149.
- **Design:** The context menu shows "Open Device Webpage".
- **Feasibility:** partial (DLNA browsing is a later option)
- **Priority:** P2

#### DEV-058 — Offline Files, "Always available offline", Sync Center
- **Windows:** For network shares, Offline Files caches files locally (the context menu "Always available offline", Sync Center, a green sync overlay).
- **Shortcut:** none
- **Mac:** macOS has no offline cache for SMB. Not applicable.
- **Design:** Not shown.
- **Feasibility:** not-applicable (no macOS equivalent)
- **Priority:** P2

#### DEV-059 — HomeGroup
- **Windows:** Removed in Windows 10 1803.
- **Shortcut:** none
- **Mac:** Not applicable.
- **Design:** Not shown.
- **Feasibility:** not-applicable (removed from Windows)
- **Priority:** P2

#### DEV-060 — Performance and hygiene on network volumes
- **Windows:** Explorer lists large shares incrementally; thumbnails on network drives can be turned off by policy.
- **Shortcut:** none
- **Mac:** Enumerate with `FileManager.enumerator` / `contentsOfDirectory(at:includingPropertiesForKeys:)` and prefetch only the keys needed for visible columns (SMB round-trips are expensive). Never write `.DS_Store` (MacExplorer stores view state in its own database); honour `com.apple.desktopservices DSDontWriteNetworkStores` implicitly. Add a setting "Show thumbnails on network volumes" (default on, like Windows). Throttle FSEvents: FSEvents does not report changes made by other clients on SMB, so poll the visible folder with a low-frequency directory re-scan (for example every 5–10 s, and on window focus).
- **Design:** Progressive listing with a spinner in the status bar ("Loading…").
- **Feasibility:** full
- **Priority:** P0

---

### 6. Cloud storage (OneDrive → iCloud Drive and File Provider)

#### DEV-061 — Cloud provider nodes in the navigation pane
- **Windows:** "OneDrive - Personal" (and "OneDrive - <Org>") are top-level navigation-pane nodes with a cloud icon; other providers (Dropbox, Google Drive) register their own nodes through the Cloud Files API.
- **Shortcut:** Mac: ⇧⌘I (Finder iCloud Drive).
- **Mac:** iCloud Drive at `~/Library/Mobile Documents/com~apple~CloudDocs` (display name from `FileManager.default.displayName(atPath:)` → "iCloud Drive"), plus one node per directory in `~/Library/CloudStorage/` (File Provider domains such as `OneDrive-Personal`, `GoogleDrive-<account>`, `Dropbox`, `Box-Box`). For display names use `URLResourceValues.localizedName` or parse the directory name (`Provider-Account`), and the provider app's icon (`NSWorkspace.icon(forFile:)` on the domain root returns the provider icon). Accessing File Provider domains triggers the TCC prompt "MacExplorer would like to access files managed by 'OneDrive'"; declare the matching usage string (Info.plist key `NSFileProviderDomainUsageDescription`, verify the exact key name on macOS 26). Note that directories in `~/Library/CloudStorage` can be `dr-x------` (read-only root, verified locally for Google Drive).
- **Design:** A "Cloud" section in the sidebar with one entry per provider, placed where Windows shows OneDrive (below Home/Gallery). Hide providers the user disables.
- **Feasibility:** full
- **Priority:** P0

#### DEV-062 — Availability status icons and the Status column
- **Windows:** The Status column shows: blue cloud outline = online-only ("Available when online"); green check in a white circle = locally available ("Available on this device"); white check on a solid green circle = always available ("Always available on this device"); blue circular arrows = syncing ("Sync pending"); red circle with white X = sync error; people icon = shared; lock = Personal Vault. The icons are overlays on the item in other views.
- **Shortcut:** none
- **Mac:** Per item, read the ubiquitous resource keys (all present in SDK 26.5): `ubiquitousItemIsUploadedKey`, `ubiquitousItemIsUploadingKey`, `ubiquitousItemIsDownloadingKey`, `ubiquitousItemDownloadingStatusKey` (`.notDownloaded` → cloud-only; `.downloaded` → local, possibly outdated; `.current` → local and current), `ubiquitousItemDownloadRequestedKey`, `ubiquitousItemUploadingErrorKey`, `ubiquitousItemDownloadingErrorKey`, `ubiquitousItemHasUnresolvedConflictsKey`, `ubiquitousItemIsSharedKey`, `ubiquitousItemIsExcludedFromSyncKey`, `ubiquitousItemIsSyncPausedKey` (macOS 26), `ubiquitousItemPercentDownloadedKey`/`ubiquitousItemPercentUploadedKey`. "Always keep" = the pin xattr (DEV-064) on the item or any ancestor. Map to icons: cloud (`icloud`), outline check (`checkmark.circle`), filled check (`checkmark.circle.fill`), arrows (`arrow.triangle.2.circlepath`), error (`exclamationmark.icloud` or a red `xmark.circle.fill`), shared (`person.2.fill`), paused (`pause.circle`). Updates: re-read keys when FSEvents reports a change (File Provider materialization and eviction produce events), and use `NSMetadataQuery` with `NSMetadataQueryUbiquitousDocumentsScope`/`…DataScope` for iCloud progress. For File Provider domains, `Progress.addSubscriber(forFileURL:)` receives transfer progress published for the file (verify per provider).
- **Design:** A dedicated Status column (default visible in cloud folders, as in Windows) plus small badge overlays in the icon views. Tooltips carry the Windows wording.
- **Feasibility:** full (provider-specific decorations from Finder, such as custom badges, are not accessible)
- **Priority:** P0

#### DEV-063 — "Availability status" text column and "Always show availability status"
- **Windows:** A Details column shows text such as "Available on this device", "Available when online", "Always available on this device", "Sync pending". Windows 11 Folder Options has "Always show availability status" (otherwise the icons may show on hover only).
- **Shortcut:** none
- **Mac:** Same data as DEV-062, rendered as text; sortable and groupable.
- **Design:** A setting "Always show availability status" (default on).
- **Feasibility:** full
- **Priority:** P1

#### DEV-064 — "Always keep on this device" (pin)
- **Windows:** A context-menu toggle; it downloads the item and keeps it from being evicted by Storage Sense. On a folder, new files in it arrive as always-available.
- **Shortcut:** none
- **Mac:** Finder on macOS 15+ calls this **Keep Downloaded** (and "Remove Download" to undo) for iCloud Drive with Optimize Mac Storage. Mechanism: the extended attribute `com.apple.fileprovider.pinned#PX` with the value `1` (0x31) set with `setxattr` on the item (folders: only the folder gets the xattr and its contents inherit), plus `FileManager.startDownloadingUbiquitousItem(at:)`. This is undocumented but used by Finder (per Eclectic Light Co. and the open-source icloud-tools project). Determine the "pinned" state by checking the item and all ancestors up to the domain root. Behaviour for third-party File Provider domains depends on the provider (verify with OneDrive, Google Drive, Dropbox).
- **Design:** The context-menu label "Always Keep on This Device" (Windows) with Finder's "Keep Downloaded" in the tooltip; in the August 2026 Windows layout it sits inside the provider flyout ("OneDrive ▸ …"), so use a submenu named after the provider.
- **Feasibility:** partial (relies on an undocumented Finder xattr; provider behaviour varies)
- **Priority:** P1

#### DEV-065 — "Free up space" (evict)
- **Windows:** Makes the item online-only; the local copy is removed and the icon turns into a cloud.
- **Shortcut:** none
- **Mac:** `FileManager.default.evictUbiquitousItem(at:)` (works for iCloud and File Provider items; for folders it evicts the contents recursively, verify per provider). Remove the pin xattr first (a pinned item cannot stay pinned while evicted). Handle `NSFileWriteUnknownError` when the item is open or has unsynced changes: "This file can't be made online-only because it hasn't finished uploading."
- **Design:** Context item "Free Up Space" (Finder calls it "Remove Download").
- **Feasibility:** full
- **Priority:** P1

#### DEV-066 — Download on open, "Download now", and progress
- **Windows:** Opening an online-only file downloads it with a progress toast ("Downloading from OneDrive…"). Copying an online-only file downloads it first.
- **Shortcut:** none
- **Mac:** Opening via `NSWorkspace` materializes transparently. Explicit "Download Now": `startDownloadingUbiquitousItem(at:)`. Show progress in the Status column and the status bar (`ubiquitousItemPercentDownloadedKey` for iCloud through `NSMetadataQuery`; File Provider progress via `Progress.addSubscriber`). Copying materializes files; the copy engine should show "Downloading N items from iCloud…" before the copy phase.
- **Design:** An inline circular progress indicator in the Status column.
- **Feasibility:** full
- **Priority:** P1

#### DEV-067 — Preventing accidental hydration (Files On-Demand safety)
- **Windows:** Explorer avoids downloading placeholders for thumbnails and searching (the Cloud Files API provides thumbnails).
- **Shortcut:** none
- **Mac:** Dataless files carry `SF_DATALESS` in `st_flags` (sys/stat.h, verified in SDK). Reading them materializes them. All background work (folder size calculation, content search, hashing, previews, Git status) must explicitly run with `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)` (sys/resource.h, verified). The man page says the system default is OFF, but a process can inherit ON from its parent, so never rely on the default; set ON explicitly on the thread that performs a user-initiated open or copy. With OFF, access fails (`open(2)` documents `EDEADLK` for dataless directories; verify the error for dataless files) instead of downloading. Use `QLThumbnailGenerator` for thumbnails (File Provider thumbnails come from the provider without downloading; verify per provider) and never read file contents for dataless items unless the user asks. Size columns: use `fileSize` (logical); `fileAllocatedSize` is 0 for dataless files.
- **Design:** Not visible; it is a correctness requirement. A cloud-only file previews with its thumbnail and the text "Download to preview" plus a button.
- **Feasibility:** full
- **Priority:** P0

#### DEV-068 — Sync errors and conflicts
- **Windows:** A red X icon; the OneDrive flyout lists the issues. Conflicts create "file-PCNAME.docx" copies.
- **Shortcut:** none
- **Mac:** Errors from `ubiquitousItemUploadingErrorKey`/`…DownloadingErrorKey` (show `localizedDescription` in the tooltip). Conflicts: `ubiquitousItemHasUnresolvedConflictsKey == true` → a "Resolve Conflict…" sheet listing `NSFileVersion.currentVersionOfItem(at:)` and `NSFileVersion.unresolvedConflictVersionsOfItem(at:)` (modification date, `localizedNameOfSavingComputer`) with "Keep this version", "Keep both" (`NSFileVersion.replaceItem(at:)` on a copy) and "Keep all". Then mark them resolved (`isResolved = true`) and `removeOtherVersionsOfItem(at:)` when appropriate. Coordinate with `NSFileCoordinator`.
- **Design:** A warning badge and a status-bar message "1 sync issue".
- **Feasibility:** full (for iCloud; third-party providers may resolve conflicts on their own)
- **Priority:** P1

#### DEV-069 — Pause and resume syncing (macOS 26 sync controls)
- **Windows:** The OneDrive flyout has "Pause syncing" (2/8/24 hours) for the whole account.
- **Shortcut:** none
- **Mac:** macOS 26 adds per-item `FileManager.pauseSyncForUbiquitousItem(at:completionHandler:)`, `resumeSyncForUbiquitousItem(at:with:completionHandler:)` (behaviours: preserve local changes, fail on conflict, overwrite with remote), `fetchLatestRemoteVersionOfItem(at:)`, `uploadLocalVersionOfUbiquitousItem(at:withConflictResolutionPolicy:)`, and the resource keys `ubiquitousItemSupportedSyncControlsKey`/`ubiquitousItemIsSyncPausedKey` (verified in SDK 26.5). Offer "Pause syncing" on items whose provider supports it. Account-wide pause is not available through the API; link to the provider app.
- **Design:** Context item "Pause Syncing" / "Resume Syncing" (only when supported), with a paused badge.
- **Feasibility:** partial (per item only; not account-wide)
- **Priority:** P2

#### DEV-070 — Shared-item indicators
- **Windows:** A people icon for shared items; the Sharing column/Details pane shows "Shared" and the owner.
- **Shortcut:** none
- **Mac:** `ubiquitousItemIsSharedKey`, `ubiquitousSharedItemCurrentUserRoleKey` (owner/participant), `ubiquitousSharedItemOwnerNameComponentsKey`, `ubiquitousSharedItemMostRecentEditorNameComponentsKey`, `ubiquitousSharedItemCurrentUserPermissionsKey` (read-only/read-write). Show them in the Details pane and a "Shared by" column.
- **Design:** A people badge; the Details pane says "Shared by Anna Müller · You can make changes".
- **Feasibility:** full
- **Priority:** P2

#### DEV-071 — Provider-specific actions (View online, Version history, Manage access, Copy link)
- **Windows:** The OneDrive context submenu: Share, Copy link, Manage access, View online, Version history, and later "OneDrive ▸ …".
- **Shortcut:** none
- **Mac:** File Provider custom actions (`NSExtensionFileProviderActions`) are only presented by Finder; third-party file managers cannot enumerate or invoke them (no public API). For iCloud: "Share" and "Collaborate" through `NSSharingServicePicker` with the file URL (macOS 13+ shows collaboration options for iCloud Drive items; verify on 26). Offer "Show in Finder" (DEV-203) to reach provider actions, and "Open <Provider> app".
- **Design:** A provider submenu with the supported entries and "More in Finder…".
- **Feasibility:** partial (provider-defined actions are not accessible to apps other than Finder)
- **Priority:** P2

#### DEV-072 — Cloud storage quota flyout
- **Windows:** Since 2023, in a OneDrive folder the command bar shows a OneDrive button with used/total storage, "View online", "Recycle bin", "Settings".
- **Shortcut:** none
- **Mac:** There is no public API for iCloud or third-party quotas (volume capacity keys on `~/Library/CloudStorage/X` return the local disk). Show a button with "Open iCloud settings" (`x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings`; verify the URL on 26) or "Open <provider>".
- **Design:** A toolbar button inside cloud folders.
- **Feasibility:** partial (no quota API)
- **Priority:** P2

#### DEV-073 — Exclude from sync
- **Windows:** Not in Explorer (OneDrive settings select the folders to sync).
- **Shortcut:** none
- **Mac:** `ubiquitousItemIsExcludedFromSyncKey` is read-write on macOS 11.3+ (SDK comment: "An excluded item is no longer ubiquitous"). iCloud also ignores names ending in `.nosync`. Offer "Don't Sync This Item" as a Mac extra with a warning.
- **Design:** A context item in the provider submenu with an "excluded" badge.
- **Feasibility:** full
- **Priority:** P2

#### DEV-074 — Legacy `.icloud` placeholder files
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Before the File Provider migration (and still in some app containers), iCloud evicted files appear as hidden stubs `.Name.ext.icloud` (a binary plist containing NSURLNameKey and NSURLFileSizeKey). Present them as "Name.ext" with a cloud status and download on open (`startDownloadingUbiquitousItem` on the real URL).
- **Design:** Invisible to the user; they see the normal item.
- **Feasibility:** full
- **Priority:** P2

#### DEV-075 — Known Folder Backup (Desktop/Documents/Pictures in the cloud)
- **Windows:** OneDrive "Back up important PC folders" moves Desktop, Documents and Pictures into OneDrive; Explorer then shows the cloud status icons in those folders. Newer builds show a "Start backup" button in the folder header.
- **Shortcut:** none
- **Mac:** iCloud "Desktop & Documents Folders" (System Settings ▸ Apple Account ▸ iCloud ▸ iCloud Drive). Detect: `~/Desktop` and `~/Documents` report `isUbiquitousItem == true` (resource key `ubiquitousItemIsUploadedKey` present). Show the cloud status columns there automatically; offer a link to the setting.
- **Design:** An info bar in Desktop/Documents when they are not synced: "Back up Desktop and Documents with iCloud…" (off by default; no nagging).
- **Feasibility:** partial (enabling it is a system setting)
- **Priority:** P2

#### DEV-076 — OneDrive Personal Vault
- **Windows:** A locked vault folder with extra authentication.
- **Shortcut:** none
- **Mac:** Not applicable (the closest Mac analogue is an encrypted disk image, DEV-039).
- **Design:** Not shown.
- **Feasibility:** not-applicable (OneDrive-specific)
- **Priority:** P2

#### DEV-077 — Storage Sense dehydration schedule
- **Windows:** Storage Sense ▸ "Locally available cloud content" makes unused files online-only after 1/14/30/60 days.
- **Shortcut:** none
- **Mac:** "Optimize Mac Storage" evicts automatically when space is low; there is no schedule API. Show the state and link to the setting.
- **Design:** Only mentioned in help.
- **Feasibility:** not-applicable (system-managed on macOS)
- **Priority:** P2

---

### 7. Compressed folders and archives

#### DEV-078 — Browse a ZIP file as a folder
- **Windows:** A .zip is shown as a "Compressed (zipped) Folder". It is expandable in the navigation pane, opens like a folder (double-click), shows columns (Name, Type, Compressed size, Password protected, Size, Ratio, Date modified), and supports thumbnails and the preview pane for its contents.
- **Shortcut:** Enter opens it (navigates in)
- **Mac:** A virtual archive file system (`ArchiveLocation`) backed by a libarchive reader (DEV-092): read the central directory once, build an in-memory tree (the entry path, size, compressed size, mtime, mode, symlink target, encryption flag), and cache per (path, mtime, size). ZIP-specific columns: Compressed size, Ratio, Password protected, Method. Previews and thumbnails extract single entries to a per-session temp directory (`FileManager.url(for: .itemReplacementDirectory, …)` or `NSTemporaryDirectory()/MacExplorer/archives/<hash>/`) and pass them to QuickLook.
- **Design:** The address bar shows `…/Archive.zip/sub/folder` exactly as Windows does. A setting "Open archives: as folders (Windows) / extract with Archive Utility (Finder)"; default: as folders.
- **Feasibility:** full
- **Priority:** P0

#### DEV-079 — Browse other archive formats (read-only)
- **Windows:** Since 23H2/24H2 (libarchive), Explorer opens .7z, .rar (RAR4/RAR5), .tar, .tar.gz/.tgz, .tar.bz2/.tbz2, .tar.xz/.txz, .tar.zst/.tzst (and .gz etc.) read-only. .cab files have always been browsable. Encrypted archives are not supported (no password UI for 7z).
- **Shortcut:** Enter
- **Mac:** libarchive supports all of these, plus xar/pkg, cpio, ISO 9660 (as an archive), LHA, AR, and single-stream .gz/.bz2/.xz/.zst (the "raw" format) for display as one entry. On stock macOS, zstd is not in the system libarchive (`bsdtar --zstd` worked only because Homebrew's `/opt/homebrew/bin/zstd` was used as an external filter; verified locally), so a vendored libzstd is needed.
- **Design:** The same folder browsing as ZIP; a read-only badge; drag-in is disabled with an explanation ("Items can only be added to ZIP archives").
- **Feasibility:** full
- **Priority:** P1

#### DEV-080 — Opening a file inside an archive
- **Windows:** Double-clicking extracts the file to a temp folder and opens it read-only in the default app. Saving edits does not update the zip (the app saves to temp); for executables Explorer warns "This file might need other files to run… Extract All first".
- **Shortcut:** Enter
- **Mac:** Extract the entry (and for .app bundles or HTML, extract the whole enclosing folder) to the session temp directory, mark it read-only (`chmod a-w`), apply the archive's quarantine xattr (DEV-090), and open it through `NSWorkspace.open`. Clean up the temp directory on quit and at the next launch.
- **Design:** For apps and packages, show the Windows-style hint "This app might need other files in the archive. Extract All first?" [Extract All] [Run anyway] [Cancel].
- **Feasibility:** full
- **Priority:** P1

#### DEV-081 — Copy or drag items out of an archive
- **Windows:** Drag or Ctrl+C / Ctrl+V from a zip folder extracts the selection to the destination with the normal copy progress and conflict dialogs.
- **Shortcut:** ⌘C / ⌘V (copy) and drag
- **Mac:** On the clipboard, write a MacExplorer-private pasteboard type describing the archive entries plus file promises; paste inside MacExplorer runs the extraction job (with progress and conflict handling). Dragging to other apps uses `NSFilePromiseProvider` (the receiver gets the files when they are extracted, via `filePromiseProvider(_:writePromiseTo:completionHandler:)`). For the Finder or apps that do not accept promises, fall back to pre-extracting into temp.
- **Design:** Normal copy progress ("Extracting N items from Archive.zip to Desktop").
- **Feasibility:** full
- **Priority:** P0

#### DEV-082 — Add, delete, rename or create folders inside a ZIP
- **Windows:** Dragging files into a zip adds them (compressing; "Copying…" progress). Delete inside the zip (with confirmation "Are you sure you want to permanently delete this file?"), Rename, and New folder are supported for ZIP only.
- **Shortcut:** Delete, F2, ⇧⌘N (Mac)
- **Mac:** libarchive cannot update in place, so rewrite: read the old archive entry by entry, copy the kept entries into a new temp archive (libarchive cannot copy compressed data through unchanged, so kept entries are decompressed and re-compressed; this is slower but acceptable), add new entries, then atomically replace (`FileManager.replaceItemAt`). Alternative for large archives: `/usr/bin/zip` (Info-ZIP) `zip -d` for deletions and `zip -r` for additions (in-place, faster; present on macOS, verified locally). Preserve the original compression method and encryption. Deleting inside an archive is permanent (no Trash).
- **Design:** Same UI as folders; operations show "Updating Archive.zip…".
- **Feasibility:** full
- **Priority:** P1

#### DEV-083 — Extract All wizard
- **Windows:** Context menu **Extract All…** (also a command-bar button "Extract all" when inside a zip). The wizard "Extract Compressed (Zipped) Folders — Select a Destination and Extract Files": "Files will be extracted to this folder:" defaulting to `<parent folder>\<archive name without extension>`, [Browse…], [x] **Show extracted files when complete** (checked by default), [Extract]. Conflicts use the standard "Replace or Skip Files" dialog. Errors: "Windows cannot complete the extraction. The destination file could not be created." / "The Compressed (zipped) Folder is invalid." The default of the checkbox is persisted in `HKCU\…\Explorer\ExtractionWizard`.
- **Shortcut:** none
- **Mac:** A sheet with the same fields. Destination default: sibling folder named after the archive (for `.tar.gz` strip both extensions). Run the extraction job (DEV-092) with progress (total uncompressed bytes from the listing), the standard conflict dialog, cancel support (delete partially written files), and on completion open the destination in a **new tab** when the checkbox is on. Remember the checkbox state.
- **Design:** Mac sheet with a path control and "Choose…" button (`NSOpenPanel`, `canChooseDirectories`, `canCreateDirectories`).
- **Feasibility:** full
- **Priority:** P0

#### DEV-084 — "Extract here" and "Extract to 'Name/'" (extras)
- **Windows:** Not in Explorer (7-Zip adds them). Windows only has Extract All.
- **Shortcut:** none
- **Mac:** Shortcuts over DEV-083 without a dialog. Smart behaviour: if the archive has a single top-level folder, "Extract here" does not create another wrapper folder (Archive Utility behaviour).
- **Design:** Optional context items, off by default for Windows parity (setting "Show extra extract commands").
- **Feasibility:** full
- **Priority:** P2

#### DEV-085 — Password-protected archives
- **Windows:** Explorer can open legacy ZipCrypto-encrypted zip entries and prompts "Password needed — The file 'X' is password protected. Please enter the password below." It cannot open AES-encrypted zips or encrypted 7z/RAR, and cannot create encrypted archives (the 24H2 wizard has no password option).
- **Shortcut:** none
- **Mac:** libarchive reads ZipCrypto and WinZip AES (verified: bsdtar created and listed an AES-256 zip), 7z AES, RAR encrypted entries (RAR5 encryption is not supported by libarchive; verify), and can **write** encrypted zips (`zip:encryption=zipcrypt|aes128|aes256`, verified locally). Supply passwords via `archive_read_add_passphrase` / `archive_read_set_passphrase_callback` (in-process; never on the command line). **Pitfall found:** `bsdtar -x` on an encrypted zip without `--passphrase` loops forever printing "Enter passphrase:" when stdin is not a terminal (verified locally), so never drive bsdtar interactively. Offer password creation for ZIP (AES-256 default, ZipCrypto for compatibility) and 7z as a Mac extra.
- **Design:** A password sheet with "Remember for this session". A lock icon on encrypted entries (the "Password protected: Yes" column).
- **Feasibility:** full (exceeds Windows)
- **Priority:** P1

#### DEV-086 — Compress to ZIP ("Send to ▸ Compressed (zipped) folder")
- **Windows:** Context menu **Compress to ▸ ZIP File** (24H2; earlier "Compress to ZIP file"; since August 2026 inside "Manage file" flyout) and legacy **Send to ▸ Compressed (zipped) folder**. The zip is created in the same folder, named after the item that was right-clicked (the focused item) plus ".zip"; if that name exists, "Name (2).zip" and so on. The new zip is selected in rename mode. Empty folders are included; hidden files are included. Files that cannot be read abort with an error.
- **Shortcut:** none
- **Mac:** Write the ZIP with libarchive (deflate, level 6 default, UTF-8 names with the language-encoding flag set, NFC-normalized names, symlinks stored as links (a setting), no `__MACOSX`/AppleDouble by default (DEV-091)). Use the shared "unique name" generator ("Name (2).zip"). Put the result in rename mode.
- **Design:** Context menu "Compress to ▸ ZIP File"; in the Finder-like "Compress 'Name'" position too.
- **Feasibility:** full
- **Priority:** P0

#### DEV-087 — Compress to 7z and TAR (quick)
- **Windows:** 24H2 adds **Compress to ▸ 7z File** and **TAR File** (with defaults: 7z LZMA2, TAR uncompressed? verify the TAR default) plus **Additional options** (DEV-088).
- **Shortcut:** none
- **Mac:** libarchive: `archive_write_set_format_7zip` with `7zip:compression=lzma2` (verified locally), and `archive_write_set_format_pax_restricted` for TAR (verify which TAR flavour Windows uses by default; libarchive's default for bsdtar is restricted pax).
- **Design:** Same submenu.
- **Feasibility:** full
- **Priority:** P1

#### DEV-088 — Create Archive wizard ("Additional options")
- **Windows:** The wizard fields: Destination (path + Browse; defaults to the source folder), **Archive format**: 7zip, tar (GNU), tar (POSIX pax interchange), tar (Restricted POSIX pax interchange), tar (POSIX ustar), ZIP. **Compression method**: for ZIP Store/Deflate; for 7z Store, Deflate, BZIP2, LZMA1, LZMA2 (default), PPMd; for TAR none, BZIP2, Gzip, xz, Zstandard. **Compression level** (numeric; verify the range and default on 25H2). [x] **Retain symbolic links**, [x] **Retain hard links** (TAR only). [Create]. No password, no multi-volume.
- **Shortcut:** none
- **Mac:** Map one-to-one onto libarchive: formats `gnutar`, `pax`, `paxr` (restricted), `ustar`, `7zip`, `zip`; filters `bzip2`, `gzip`, `xz`, `zstd` (vendored); 7z methods via `7zip:compression=store|deflate|bzip2|lzma1|lzma2|ppmd`; ZIP `zip:compression=store|deflate`; levels via `…:compression-level=N` (0–9; zstd 1–22). Retain symlinks off → follow symlinks (`archive_read_disk_set_symlink_logical`); hard links → `archive_entry_linkresolver`. Mac extras (collapsed "More options"): password (ZIP AES/7z), "Include macOS metadata (extended attributes, resource forks)", exclude `.DS_Store`.
- **Design:** A sheet with the same fields and order, enabling/disabling the method list per format.
- **Feasibility:** full
- **Priority:** P1

#### DEV-089 — Unicode names and legacy code pages
- **Windows:** Current Explorer versions write UTF-8 names with the language-encoding flag (verify from which Windows 10 release this applies). Zips without the UTF-8 flag are read using the system OEM code page (CP437 in US, CP850 in Western Europe), so German umlauts from old Windows zips display correctly only on matching systems.
- **Shortcut:** none
- **Mac:** Read: if the UTF-8 flag (general purpose bit 11) is absent and the name is not valid UTF-8, decode with a user-selectable code page (default from locale: de → CP850, en-US → CP437, ja → Shift-JIS/CP932, zh → GBK/CP936, ru → CP866) via libarchive's `hdrcharset` option (`archive_read_set_options(a, "zip:hdrcharset=CP850")`). Offer "Encoding" in the archive view's context menu to re-decode. Write: always UTF-8 with the flag, NFC-normalized (libarchive on macOS stored NFD names in 7z in the local test, while zip kept NFC; verified locally, so normalize explicitly before writing).
- **Design:** A small "Filename encoding" pop-up in the archive's status bar when non-UTF-8 names are detected.
- **Feasibility:** full
- **Priority:** P1

#### DEV-090 — Archive security: path traversal, symlinks, bombs, quarantine
- **Windows:** Explorer blocks `..` paths; Mark-of-the-Web propagates from a downloaded zip to extracted files (SmartScreen checks them).
- **Shortcut:** none
- **Mac:** Extraction flags `ARCHIVE_EXTRACT_SECURE_NODOTDOT | ARCHIVE_EXTRACT_SECURE_SYMLINKS | ARCHIVE_EXTRACT_SECURE_NOABSOLUTEPATHS`, plus our own check that every resolved path stays inside the destination. Zip-bomb protection: check free space (`volumeAvailableCapacityForImportantUsage`) against the declared uncompressed total, cap the ratio (warn above 1:1000 or when the uncompressed size exceeds 10× free space), and stop on overshoot. **Quarantine propagation**: if the archive has `com.apple.quarantine`, copy that xattr to every extracted item (Archive Utility does the same) so Gatekeeper checks apps; `com.apple.provenance` is system-managed.
- **Design:** Non-negotiable defaults, with a clear error when an entry is skipped ("'../../x' was skipped because it points outside the destination folder").
- **Feasibility:** full
- **Priority:** P0

#### DEV-091 — macOS metadata in archives (`__MACOSX`, AppleDouble, xattrs)
- **Windows:** Not applicable; Windows users see `__MACOSX` folders and `._file` entries from Mac-made zips as clutter.
- **Shortcut:** none
- **Mac:** Finder's Compress (`ditto -c -k --sequesterRsrc --keepParent`) adds `__MACOSX/` AppleDouble entries (verified locally). MacExplorer writes clean zips by default (no AppleDouble, no `.DS_Store`); the "Include macOS metadata" option uses libarchive's Mac metadata support (`archive_write_disk`/`archive_read_disk` with `ARCHIVE_READDISK_MAC_COPYFILE`) to produce AppleDouble entries. On extraction, merge `__MACOSX/._name` entries back into xattrs (libarchive does this on macOS when `ARCHIVE_EXTRACT_MAC_METADATA` is set) and hide `__MACOSX` in the archive view.
- **Design:** A setting "Hide __MACOSX folders in archives" (default on).
- **Feasibility:** full
- **Priority:** P1

#### DEV-092 — Archive engine choice
- **Windows:** libarchive inside Explorer since 23H2.
- **Shortcut:** none
- **Mac:** Recommendation: **vendor libarchive** (BSD-2) as an SPM C target, linked against the system zlib, bzip2 (`libbz2.tbd`), liblzma (`liblzma.tbd`) and `libcompression`, plus a **vendored zstd** (BSD) and optionally lz4. The SDK ships `libarchive.tbd` but no headers (verified locally), so the system dylib cannot be used cleanly. In-process use gives progress callbacks, cancellation, passphrase callbacks and no argv secrets. `/usr/bin/bsdtar` (3.5.3 with libarchive 3.7.4, verified locally) and `ditto` remain as test oracles only. Wrap the C API in a Swift `actor ArchiveEngine` that runs off the main thread with `Progress` reporting.
- **Design:** Not visible.
- **Feasibility:** full
- **Priority:** P0

#### DEV-093 — Archive progress, cancellation and errors
- **Windows:** Standard copy progress ("Copying N items from X to Y", speed graph, Pause/Cancel); errors like "The Compressed (zipped) Folder is invalid." and "Unexpected error… error 0x80004005".
- **Shortcut:** Esc cancels (in the progress window)
- **Mac:** Integrate with the shared operations manager (the same progress window as copying). Map libarchive errors (`archive_error_string`, `archive_errno`) to messages: truncated/corrupt archive, unsupported compression, wrong password, disk full (`ENOSPC`), permission denied.
- **Design:** Same progress UI as file operations.
- **Feasibility:** full
- **Priority:** P0

---

### 8. Recycle Bin (Trash)

#### DEV-094 — Recycle Bin as a special folder
- **Windows:** A virtual folder merging all per-drive `$Recycle.Bin\<SID>` folders. It is hidden in the Windows 11 navigation pane by default (shown with "Show all folders") and present on the desktop. The command bar has **Empty Recycle Bin**, **Restore all items**, **Restore the selected items**, and "…" ▸ **Recycle Bin properties**.
- **Shortcut:** none
- **Mac:** Merge: `~/.Trash` (home volume) and `/Volumes/<X>/.Trashes/<uid>/` for every mounted local volume (use `FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false)` to locate each volume's trash). **Full Disk Access is required**: listing `~/.Trash` fails with "Operation not permitted" without it (verified locally). Without FDA, the Recycle Bin view shows an onboarding card (DEV-199) and still allows "Empty" through Finder (Apple Event, DEV-202) as a fallback.
- **Design:** A sidebar item "Recycle Bin" with the trash icon (visible by default on Mac, since the Dock trash always opens Finder). A command bar with the same three actions plus properties.
- **Feasibility:** full (with Full Disk Access)
- **Priority:** P0

#### DEV-095 — Delete: move to the Recycle Bin
- **Windows:** Delete or Ctrl+D moves to the Recycle Bin of that drive. Items on network drives and in some locations are deleted permanently (DEV-054). When "Display delete confirmation dialog" is off (default since Windows 8), there is no prompt.
- **Shortcut:** Windows: Delete, Ctrl+D. Mac: ⌘⌫ (Finder), ⌦; ⌘D only in the Windows scheme (conflict with Duplicate).
- **Mac:** `FileManager.default.trashItem(at:resultingItemURL:)` per item (or `NSWorkspace.shared.recycle(_:completionHandler:)`). Record our own origin record `{trashedURL, originalPath, originalVolumeUUID, dateDeleted, size, isDirectory}` in the app database for reliable restore (DEV-099). Known issue: when many items are trashed quickly, Finder's Put Back information may be written only for the first item (Apple forums thread 773997; a race over the trash `.DS_Store`), which is why MacExplorer keeps its own records. Locked items (`uchg`) fail with EPERM: follow Finder's prompt "'X' is locked. Do you want to move it to the Trash anyway?" and clear the flag (`isUserImmutable = false`) first. Play the system trash sound only if "Play user interface sound effects" is on (read `com.apple.sound.uiaudio.enabled`).
- **Design:** Undo support (DEV-104). The status bar shows "N items moved to the Recycle Bin".
- **Feasibility:** full
- **Priority:** P0

#### DEV-096 — Delete confirmation setting
- **Windows:** Recycle Bin Properties ▸ [ ] "Display delete confirmation dialog" (off by default). When on: "Are you sure you want to move this file to the Recycle Bin?" / "…these N items to the Recycle Bin?" with the item's icon, name, type, size and date.
- **Shortcut:** none
- **Mac:** App setting, default off (parity). Dialog as a Mac alert with a thumbnail and details.
- **Design:** Mac alert with [Move to Recycle Bin] (default) and [Cancel].
- **Feasibility:** full
- **Priority:** P1

#### DEV-097 — Permanent delete (Shift+Delete)
- **Windows:** Shift+Delete always confirms: "Are you sure you want to permanently delete this file?" / "…this folder?" / "…these N items?" (titles "Delete File", "Delete Folder", "Delete Multiple Items").
- **Shortcut:** Windows: Shift+Delete. Mac: ⌥⌘⌫ (Finder "Delete Immediately…") and ⇧⌦.
- **Mac:** `FileManager.removeItem(at:)` on a background queue with progress for large trees. Confirmation mirrors Finder: "Are you sure you want to delete 'X'? This item will be deleted immediately. You can't undo this action."
- **Design:** A destructive alert with a red "Delete" button. Windows makes Yes the default button; the Mac HIG makes Cancel the default for destructive actions. Recommendation: follow the Mac HIG (decision point for the core plan).
- **Feasibility:** full
- **Priority:** P0

#### DEV-098 — Recycle Bin columns: Original Location and Date Deleted
- **Windows:** Details columns Name, Original Location, Date Deleted, Size, Item type, Date modified. Sorting and grouping by Original Location or Date Deleted.
- **Shortcut:** none
- **Mac:** Original location: our records (DEV-095), else Finder's put-back records in the trash's `.DS_Store` (`ptbL` = original parent folder path relative to the volume root, `ptbN` = original name) parsed by a small DS_Store (buddy-allocator B-tree) reader. Date Deleted: `addedToDirectoryDate` (`NSURLAddedToDirectoryDateKey`, the time the item entered the trash), falling back to the record. Items trashed by other tools without records show "Unknown".
- **Design:** The same columns as Windows. Default sort: Name ascending, as in any Windows folder view (verify on 25H2); Date Deleted is one click away.
- **Feasibility:** full
- **Priority:** P0

#### DEV-099 — Restore and Restore all
- **Windows:** **Restore the selected items** moves them back to their original location, recreating missing parent folders; conflicts show "Replace or Skip Files". **Restore all items** restores everything. Drag-out from the Recycle Bin also works (to any folder).
- **Shortcut:** none (Windows); Mac: none by default (Finder's "Put Back" is ⌘⌫ inside the Trash, which conflicts with delete semantics; do not reuse).
- **Mac:** Move from the trash URL to the original path (`FileManager.moveItem`), creating intermediate directories; if the original volume is not mounted, show "The original location is on 'Disk' which isn't connected." Update or delete the record. Finder-trashed items without our record use `ptbL`/`ptbN`. As a compatibility alternative, invoke Finder's "put back" via Apple Events only when neither source exists (needs Automation permission, DEV-202).
- **Design:** A command-bar and context-menu "Restore"; "Restore All Items" with confirmation when more than N items.
- **Feasibility:** full
- **Priority:** P0

#### DEV-100 — Empty the Recycle Bin
- **Windows:** **Empty Recycle Bin** (command bar, and the desktop icon context menu) confirms "Are you sure you want to permanently delete these N items?" (single item: "…permanently delete this file?"). It empties all drives' bins.
- **Shortcut:** Mac: ⇧⌘⌫ (Finder "Empty Trash"), ⌥⇧⌘⌫ without confirmation.
- **Mac:** Delete the contents of all user trashes, with progress; handle locked items (clear `uchg` after one prompt "Some items are locked. Delete them anyway?") and permission errors (items owned by root → privileged helper, DEV-204). Also offer per-volume emptying from the drive context menu ("Empty Trash on this volume"). Mirror Finder's "Show warning before emptying the Trash" (default on).
- **Design:** A progress window for large trashes.
- **Feasibility:** full
- **Priority:** P0

#### DEV-101 — Recycle Bin Properties
- **Windows:** The dialog lists each location ("Recycle Bin Location | Space Available"). For the selected location: (•) **Custom size: Maximum size (MB)** (default: 10 % of the first 40 GB of quota plus 5 % of the rest, per Raymond Chen), ( ) **Don't move files to the Recycle Bin. Remove files immediately when deleted.** and [ ] **Display delete confirmation dialog**.
- **Shortcut:** none
- **Mac:** macOS has no trash size limit. Implement: the per-volume "Don't move files to the Trash" setting (then Delete behaves like DEV-097 with a permanent-delete confirmation); "Display delete confirmation" (DEV-096); an optional "Maximum size" enforced by MacExplorer (when exceeded, the oldest items are purged after a notification) — off by default because Finder does not do this.
- **Design:** A sheet with the same layout.
- **Feasibility:** partial (the size cap is enforced by MacExplorer only, not by the system)
- **Priority:** P2

#### DEV-102 — Automatic cleanup after 30 days
- **Windows:** Storage Sense ▸ "Delete files in my recycle bin if they have been there for over: 30 days" (the default when Storage Sense is on).
- **Shortcut:** none
- **Mac:** Finder's "Remove items from the Trash after 30 days" (`com.apple.finder FXRemoveOldTrashItems`, `1` on this machine, verified locally). Show its state read-only and link to Finder Settings; do not duplicate the purge.
- **Design:** Status text in the Recycle Bin properties.
- **Feasibility:** full (by delegation to the system)
- **Priority:** P2

#### DEV-103 — Empty and full icon states
- **Windows:** The Recycle Bin icon shows empty or full.
- **Shortcut:** none
- **Mac:** Watch the trash folders (FSEvents, needs FDA) and switch between SF Symbols `trash` and `trash.fill` (or the system icons `NSImage(named: NSImage.trashEmptyName / trashFullName)`).
- **Design:** Sidebar and This PC icon.
- **Feasibility:** full
- **Priority:** P2

#### DEV-104 — Undo delete
- **Windows:** Ctrl+Z after a delete restores the items from the Recycle Bin ("Undo Delete" in the context menu).
- **Shortcut:** ⌘Z
- **Mac:** Register the inverse operation with the window's `UndoManager`, using the `resultingItemURL`s from `trashItem`.
- **Design:** Edit ▸ "Undo Move to Recycle Bin".
- **Feasibility:** full
- **Priority:** P0

#### DEV-105 — "Too big to recycle" and trash-unavailable cases
- **Windows:** "This file is too big to recycle. Do you want to permanently delete it?" (when larger than the bin's capacity); removable FAT drives have per-drive bins.
- **Shortcut:** none
- **Mac:** `trashItem` failures (volumes without a trash: some FAT/exFAT volumes mounted read-only, disk images mounted with `nobrowse`, network shares) → "This item can't be moved to the Recycle Bin. Do you want to delete it immediately?" [Delete] [Cancel].
- **Design:** One alert per batch ("Apply to all").
- **Feasibility:** full
- **Priority:** P1

#### DEV-106 — Full Disk Access dependency for the Recycle Bin
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** See DEV-094 and DEV-199. Moving items **into** the trash works without FDA; listing, restoring and emptying need it.
- **Design:** The onboarding card inside the Recycle Bin view explains it.
- **Feasibility:** full
- **Priority:** P0

---

### 9. Libraries

#### DEV-107 — Libraries root and default libraries
- **Windows:** "Libraries" virtual folder with Camera Roll, Documents, Music, Pictures, Saved Pictures, Videos (Windows 11). Hidden from the navigation pane by default in Windows 11 (Folder Options ▸ Navigation pane ▸ "Show libraries", or the navigation pane context menu). Definitions are `.library-ms` XML files in `%AppData%\Microsoft\Windows\Libraries`.
- **Shortcut:** none
- **Mac:** Our own library definitions stored as JSON (or plist) in `~/Library/Application Support/MacExplorer/Libraries/<id>.json` (`{name, icon, locations: [bookmarkData], defaultSaveLocation, publicSaveLocation?, optimizeFor, showInNavigationPane}`), with plain (non-security-scoped) bookmark data from `URL.bookmarkData()`, which is enough because the app is not sandboxed, so moved folders are tracked. Defaults: Documents → `~/Documents`, Music → `~/Music`, Pictures → `~/Pictures`, Videos → `~/Movies`, Camera Roll → `~/Pictures/Camera Roll` and Saved Pictures → `~/Pictures/Saved Pictures`, each included only if the folder exists (never created automatically).
- **Design:** A "Libraries" sidebar section, hidden by default (parity) with a "Show libraries" toggle.
- **Feasibility:** full
- **Priority:** P2

#### DEV-108 — Library Properties
- **Windows:** "Library locations" list with [Add…], [Set save location], [Set public save location], [Remove]; "Optimize this library for:" General items / Documents / Music / Pictures / Videos; "Size of files in library"; Attributes [x] Shown in navigation pane, [ ] Shared (read-only); [Restore Defaults]. The ribbon "Manage" tab (Library Tools) offers Manage library, Set save location, Optimize library for, Show in navigation pane, Change icon, Restore settings.
- **Shortcut:** ⌘I (Properties)
- **Mac:** A sheet editing the JSON; "Optimize for" selects the default view template (columns and view mode) defined in the view area. The size is computed off the main thread (respecting dataless files, DEV-067).
- **Design:** A Mac table with +/− buttons (Mac convention) instead of Add/Remove buttons; a save-location checkmark column.
- **Feasibility:** full
- **Priority:** P2

#### DEV-109 — "Include in library"
- **Windows:** The legacy folder context menu "Include in library ▸ Documents / Music / Pictures / Videos / Create new library".
- **Shortcut:** none
- **Mac:** Append a bookmark to the chosen library.
- **Design:** A context submenu, visible only when libraries are enabled.
- **Feasibility:** full
- **Priority:** P2

#### DEV-110 — Merged library view and "Arrange by"
- **Windows:** A library shows the merged contents of all its locations. "Arrange by" (Windows 10) offers Folder (groups by location), plus library-specific arrangements: Documents (Author, Date modified, Tag, Type, Name), Pictures (Month, Day, Rating, Tag), Music (Album, Artist, Song, Genre, Rating), Videos (Year, Type, Length).
- **Shortcut:** none
- **Mac:** A virtual location that unions the top-level children of each location (watching each with FSEvents). Arrangements that need metadata use Spotlight attributes (`kMDItemAuthors`, `kMDItemAlbum`, `kMDItemMusicalGenre`, `kMDItemStarRating`, `kMDItemDurationSeconds`, `kMDItemContentCreationDate`) through `NSMetadataQuery` scoped to the library locations (a "Smart folder"-like query).
- **Design:** An "Arrange by" pop-up in the library header, next to the view options.
- **Feasibility:** full
- **Priority:** P2

#### DEV-111 — New library, show/hide, restore default libraries
- **Windows:** In Libraries: New ▸ Library. The navigation pane context menu on Libraries: "Restore default libraries". Per library: "Don't show in navigation pane".
- **Shortcut:** none
- **Mac:** CRUD on the JSON store.
- **Design:** A context menu on the sidebar section header.
- **Feasibility:** full
- **Priority:** P2

#### DEV-112 — Saving into a library root
- **Windows:** Pasting or saving into the library root writes into the default save location. With no save location: "The library has no default save location…".
- **Shortcut:** none
- **Mac:** The copy engine resolves the library destination to the default save location. Libraries do not appear in other apps' open/save panels (the system panel cannot be extended), which is a documented difference.
- **Design:** The status bar shows "Saving to: ~/Documents".
- **Feasibility:** partial (other apps' file dialogs do not show MacExplorer libraries)
- **Priority:** P2

---

### 10. Special folders

#### DEV-113 — Standard user folders
- **Windows:** Desktop, Downloads, Documents, Pictures, Music, Videos, and the user profile folder (`C:\Users\<name>`), pinned in Home/Quick access by default.
- **Shortcut:** Mac (Finder conventions): Home ⇧⌘H, Desktop ⇧⌘D, Documents ⇧⌘O, Downloads ⌥⌘L. Pictures, Music and Movies have no Finder shortcut.
- **Mac:** `FileManager.default.url(for: .desktopDirectory / .downloadsDirectory / .documentDirectory / .picturesDirectory / .musicDirectory / .moviesDirectory, in: .userDomainMask, …)` and `homeDirectoryForCurrentUser`. "Videos" maps to `~/Movies`. Each first access to Desktop, Documents and Downloads triggers a TCC prompt unless FDA is granted (DEV-200).
- **Design:** Pinned by default in Quick access (the pin model belongs to the navigation area), with Finder's SF Symbols (`menubar.dock.rectangle` Desktop, `doc` Documents, `arrow.down.circle` Downloads, `photo` Pictures, `music.note` Music, `film` Movies, `house` Home).
- **Feasibility:** full
- **Priority:** P0

#### DEV-114 — Mac-only special locations
- **Windows:** Not applicable; required for a Finder replacement.
- **Shortcut:** Mac (Finder): Applications ⇧⌘A, Utilities ⇧⌘U, iCloud Drive ⇧⌘I, AirDrop ⇧⌘R, Recents ⇧⌘F, Library ⇧⌘L (in the Go menu while holding ⌥; verify on 26), Computer ⇧⌘C, Network ⇧⌘K.
- **Mac:** Applications: a merged view of `/Applications`, `/System/Applications`, `~/Applications` (Finder shows `/Applications`; Launchpad-like merging is an option). Utilities: `/System/Applications/Utilities` merged with `/Applications/Utilities`. Library: `~/Library` (hidden flag). Public: `~/Public` with `Drop Box`. Recents: `NSMetadataQuery` for `kMDItemLastUsedDate >= $time.today(-30)` in the user's home scope. Shared (iCloud): iCloud items with `ubiquitousItemIsSharedKey`. AirDrop: open Finder's AirDrop window by launching `/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app` (present, verified locally), or use DEV-139 for sending.
- **Design:** Finder's sidebar items and the Go menu, merged into the Windows-style navigation pane.
- **Feasibility:** full
- **Priority:** P0 (Applications, iCloud Drive), P1 (others)

#### DEV-115 — Localized folder names and typed-path resolution
- **Windows:** Explorer shows localized names ("Dokumente", "Bilder") while the on-disk names stay English (desktop.ini `LocalizedResourceName`). Typing either works in the address bar (verify).
- **Shortcut:** none
- **Mac:** `FileManager.default.displayName(atPath:)` / `URLResourceValues.localizedName` return localized names ("Schreibtisch", "Dokumente", "Filme", "Programme", "Öffentlich") and handle `.localized` bundles. The breadcrumb shows localized names; the path parser resolves typed localized components back to real names by comparing each child's `localizedName` in that directory (case-insensitive, diacritic-sensitive).
- **Design:** Same as Finder's path bar; the "Copy as path" command copies the real POSIX path.
- **Feasibility:** full
- **Priority:** P0

#### DEV-116 — Screenshots, Camera Roll, Saved Pictures
- **Windows:** `Pictures\Screenshots` (Win+PrtScn and Snipping Tool), `Pictures\Camera Roll` (Camera app), `Pictures\Saved Pictures` (Photos).
- **Shortcut:** none
- **Mac:** Screenshots: the location from `com.apple.screencapture location` (defaults domain, fallback `~/Desktop`) → a "Screenshots" special item. The Photos library is a package (`~/Pictures/Photos Library.photoslibrary`) → do not browse it as a folder; show it as a package with "Open in Photos" (or later a PhotoKit-based virtual "Photos" node, which requires the Photos TCC permission and `NSPhotoLibraryUsageDescription`).
- **Design:** A "Screenshots" entry in Quick access (optional).
- **Feasibility:** partial (Camera Roll and Saved Pictures have no Mac folder; Photos lives in a library package)
- **Priority:** P2

#### DEV-117 — Gallery (Windows 11)
- **Windows:** A navigation-pane node showing a timeline of photos from the Pictures library plus configured "Collection" folders and OneDrive camera roll; "Add phone photos" button; a date scrubber.
- **Shortcut:** none
- **Mac:** A virtual location using `NSMetadataQuery` (`kMDItemContentTypeTree == "public.image"` and `public.movie`) across the configured folders, sorted by `kMDItemContentCreationDate`, rendered in the grid view with month headers and a scrubber. Optional PhotoKit source (P2).
- **Design:** The Gallery sidebar item under Home, a collection pop-up ("All collections", folders…).
- **Feasibility:** full (folder-based); partial for the Photos library
- **Priority:** P2

#### DEV-118 — `shell:` monikers and environment variables
- **Windows:** The address bar accepts `shell:Desktop`, `shell:Downloads`, `shell:Personal` (Documents), `shell:My Pictures`, `shell:My Music`, `shell:My Video`, `shell:Profile`, `shell:RecycleBinFolder`, `shell:MyComputerFolder`, `shell:NetworkPlacesFolder`, `shell:Libraries`, `shell:OneDrive`, `shell:SendTo`, `shell:Startup`, `shell:Fonts`, `shell:AppsFolder`, `shell:ProgramFiles`, `shell:AppData`, `shell:Local AppData`, `shell:Recent`, `shell:Screenshots`, `shell:Camera Roll`, `shell:Templates`, `shell:::{CLSID}`; and `%USERPROFILE%`, `%APPDATA%`, `%LOCALAPPDATA%`, `%TEMP%`, `%WINDIR%`, `%PROGRAMFILES%`, `%HOMEPATH%`.
- **Shortcut:** none
- **Mac:** A resolver table: Desktop/Downloads/Documents/Pictures/Music/Videos(Movies)/Profile(~) → user folders; RecycleBinFolder → Recycle Bin; MyComputerFolder → This PC; NetworkPlacesFolder → Network; Libraries → Libraries; OneDrive → `~/Library/CloudStorage/OneDrive-*` (first match) or iCloud Drive; SendTo → DEV-120 folder; Startup → Login Items settings pane (`x-apple.systempreferences:com.apple.LoginItems-Settings.extension`; verify); Fonts → `~/Library/Fonts` (and `/Library/Fonts`); AppsFolder/ProgramFiles → Applications; AppData → `~/Library/Application Support`; Local AppData → `~/Library/Application Support` as well (recommended; `~/Library/Caches` would be misleading); TEMP → `NSTemporaryDirectory()`; WINDIR → `/System`; Recent → Recents; Screenshots → DEV-116. Also `~`, `$HOME`, and `$VAR` expansion (Mac style).
- **Design:** Autocomplete for `shell:` in the address bar.
- **Feasibility:** full
- **Priority:** P2

#### DEV-119 — Known-folder "Location" tab (Move, Restore Default, Find Target)
- **Windows:** Properties of Documents/Desktop/etc. ▸ Location tab: [Restore Default] [Move…] [Find Target…] to redirect the folder.
- **Shortcut:** none
- **Mac:** macOS does not support relocating the home special folders (only via iCloud Desktop & Documents or a symlink hack). Not applicable; "Find Target" = reveal.
- **Design:** The tab is omitted.
- **Feasibility:** not-applicable (macOS has no folder redirection)
- **Priority:** P2

#### DEV-120 — "Send to" folder customization
- **Windows:** `shell:sendto` contains shortcuts that populate the Send to submenu.
- **Shortcut:** none
- **Mac:** `~/Library/Application Support/MacExplorer/SendTo/` holds aliases to folders and apps; the Send to submenu (DEV-142) lists them. A "Customize Send To…" item reveals the folder.
- **Design:** Same concept, Mac aliases instead of .lnk files.
- **Feasibility:** full
- **Priority:** P2

#### DEV-121 — Hiding OS metadata files
- **Windows:** With "Hide protected operating system files (Recommended)" on (default), Explorer hides `desktop.ini`, `Thumbs.db` (system+hidden), `$RECYCLE.BIN`, `System Volume Information`.
- **Shortcut:** Mac: ⇧⌘. toggles hidden files (Finder); the Windows "Hidden items" checkbox belongs to the view area.
- **Mac:** Treat as protected: `.DS_Store`, `._*` AppleDouble files on non-Mac file systems, `.Spotlight-V100`, `.fseventsd`, `.Trashes`, `.TemporaryItems`, `.DocumentRevisions-V100`, `.VolumeIcon.icns`, `.localized`, `Icon\r`, `.com.apple.timemachine.donotpresent`, `.apdisk`; plus the Windows ones above when browsing Windows media. Two independent toggles, as in Windows: "Show hidden items" (dot files and `UF_HIDDEN`) and "Hide protected operating system files" (this list).
- **Design:** Settings ▸ View ▸ Advanced.
- **Feasibility:** full
- **Priority:** P1

---

### 11. Developer integrations: Linux, Git, Terminal, command line

#### DEV-122 — Linux (WSL) node
- **Windows:** With WSL installed, a "Linux" node (penguin icon) at the bottom of the navigation pane lists the distributions at `\\wsl.localhost\<Distro>` (older `\\wsl$`). Files are read/write over the 9P protocol.
- **Shortcut:** none
- **Mac:** No WSL. Closest equivalents: OrbStack (exposes machines at `~/OrbStack/<machine>` and Docker volumes), Lima (`~/.lima/<vm>` plus mounts), UTM or Parallels shared folders (SMB or virtiofs), and Apple's Containerization/`container` tool (macOS 26). Detect installed tools and show a "Linux" node only when at least one exposes a browsable path. ext4 disks are not mountable natively.
- **Design:** A penguin-free generic icon (`server.rack` or `shippingbox`), hidden when nothing is detected.
- **Feasibility:** partial (depends on third-party VM tools)
- **Priority:** P2

#### DEV-123 — Git integration: enabling repositories
- **Windows:** Settings ▸ System ▸ Advanced ▸ "File Explorer + version control" ▸ [Add folders] lists repositories that Explorer should recognize (opt-in). Only Git is supported. Large repos, submodules, network shares, symlinked paths and WSL paths may show incomplete data.
- **Shortcut:** none
- **Mac:** Settings ▸ Source Control: a list of repository roots (bookmarks) plus a toggle "Detect Git repositories automatically" (off by default for parity; many Mac developers will turn it on). Detection: walk up from the current folder looking for `.git` (directory or `gitdir:` file for worktrees and submodules).
- **Design:** A Settings pane with a +/− table like Windows' "Add folders".
- **Feasibility:** full
- **Priority:** P2

#### DEV-124 — Git: repository information in the Details pane
- **Windows:** For a selected repository folder the Details pane shows branch name, last commit author, last commit message, commit timestamp, and diff counts.
- **Shortcut:** none
- **Mac:** `git -C <root> status --porcelain=v2 --branch -z` (branch head, upstream, ahead/behind from `# branch.ab +A -B`) and `git -C <root> log -1 --format=%H%x00%an%x00%aI%x00%s`. Parse porcelain v2 records `1` (changed), `2` (renamed/copied), `u` (unmerged), `?` (untracked), `!` (ignored).
- **Design:** A "Git" section in the Details pane: Branch, Upstream (↑A ↓B), Last commit (message, author, relative date), Changes (+added ~modified −deleted).
- **Feasibility:** full
- **Priority:** P2

#### DEV-125 — Git: per-file status and last-commit columns
- **Windows:** Per-file state strings (from the Windows Advanced Settings implementation): Merge Conflict, Untracked, Added, Staged, Staged (renamed), Modified, Renamed. Columns for the last commit per file (message, author, date).
- **Shortcut:** none
- **Mac:** File status from the porcelain output mapped to the same labels. Per-file last commit is expensive; compute lazily for visible rows only, batched with `git log -1 --format=... -- <path>` in a bounded worker pool, cached by (HEAD commit, path). Columns: "Git status", "Last commit message", "Last commit author", "Last commit date".
- **Design:** Colored status text or a small letter badge (M, A, U, R, C) like VS Code; optional column set.
- **Feasibility:** full
- **Priority:** P2

#### DEV-126 — Git: status-bar summary
- **Windows:** The status bar shows the branch and change counts, for example `main ↑2 | +1 ~3 -0 | +2 ~5 -1` (index | working tree).
- **Shortcut:** none
- **Mac:** Same data as DEV-124.
- **Design:** The right side of the status bar with the branch SF Symbol (`arrow.triangle.branch`).
- **Feasibility:** full
- **Priority:** P2

#### DEV-127 — Git: safety, performance and tooling
- **Windows:** The implementation uses LibGit2Sharp or git processes.
- **Shortcut:** none
- **Mac:** (1) `/usr/bin/git` is a shim: without the Command Line Tools it pops up the CLT install dialog. Check `xcode-select -p` (exit code) or the presence of `/Library/Developer/CommandLineTools/usr/bin/git`, and also look for Homebrew git (`/opt/homebrew/bin/git`, `/usr/local/bin/git`); never call the shim blindly. (2) Run with `GIT_OPTIONAL_LOCKS=0` so status does not take `index.lock` (avoids breaking the user's concurrent git commands) and `GIT_TERMINAL_PROMPT=0`. (3) Security: a malicious repository config can execute commands during `git status` through `core.fsmonitor`; pass `-c core.fsmonitor=false` and never run hooks; respect `safe.directory` semantics. (4) Performance: timeouts (for example 2 s per status), `--untracked-files=normal`, skip repositories on network volumes by default, and refresh on FSEvents for `.git/HEAD`, `.git/index`, `.git/refs` with debounce. (5) Keep dataless files unmaterialized (DEV-067).
- **Design:** Invisible; a status line "Git status unavailable (timeout)" when needed.
- **Feasibility:** full
- **Priority:** P2

#### DEV-128 — Open in Terminal
- **Windows:** Folder and background context menu **Open in Terminal** (Windows Terminal at that folder). Legacy: Shift+right-click "Open PowerShell window here" / "Open command window here". Typing `cmd`, `powershell` or `wt` in the address bar opens that shell at the current folder.
- **Shortcut:** Windows: none. Mac: none by default (user-assignable; suggested ⌃⌥⌘T).
- **Mac:** `NSWorkspace.shared.open([folderURL], withApplicationAt: terminalAppURL, configuration: .init())` opens a new Terminal window at the folder (Terminal.app and iTerm2 accept folders; Ghostty, WezTerm and Warp have their own conventions (verify each)). A setting "Terminal app" lists installed terminals (bundle IDs `com.apple.Terminal`, `com.googlecode.iterm2`, `com.mitchellh.ghostty`, `dev.warp.Warp-Stable`, `com.github.wez.wezterm`). Address bar commands `terminal`, `cmd`, `sh`, `zsh` open the default terminal at the current folder.
- **Design:** Context menu "Open in Terminal" for folders and the folder background; also File ▸ Open in Terminal.
- **Feasibility:** full
- **Priority:** P1

#### DEV-129 — Command-line launching (explorer.exe switches)
- **Windows:** `explorer.exe [path]`, `explorer /select,<file>` (open the parent and select), `/root,<path>`, `/e` (explorer view), `/n` (new window). `start .` opens the current folder.
- **Shortcut:** none
- **Mac:** Ship a CLI tool (installed by `make install`, for example `/usr/local/bin/mxe`, name to be decided in the core plan) that forwards to the app through the URL scheme or Apple Events: `mxe .`, `mxe --select <file>` (`-R` like `open -R`), `mxe --new-window <path>`, `mxe --tab <path>`. Also make `open -a MacExplorer <folder>` work (DEV-191).
- **Design:** Documented in the help and `mxe --help`.
- **Feasibility:** full
- **Priority:** P1

---

### 12. AI actions

#### DEV-130 — AI actions submenu and settings
- **Windows:** Since 2025 the context menu has an **AI actions** submenu for supported files. Images (.jpg, .jpeg, .png initially): Visual search with Bing, Blur background (Photos), Erase objects (Photos), Remove background (Paint). Documents in OneDrive/SharePoint: Summarize (Microsoft 365 Copilot license required), later "Ask Microsoft 365 Copilot" on hover. The actions can be turned off per app in Settings ▸ Apps ▸ Actions (verify the path on 25H2), and there are policies to hide the menu.
- **Shortcut:** none
- **Mac:** Implement all actions on-device where possible: Vision (macOS 15+ `GenerateForegroundInstanceMaskRequest`, macOS 26 `RecognizeDocumentsRequest`, `ClassifyImageRequest`; verified in SDK 26.5), VisionKit (`ImageAnalyzer` with `.visualLookUp`), Core Image, and FoundationModels (`SystemLanguageModel`, `LanguageModelSession`). Settings ▸ AI actions: a master toggle and per-action toggles.
- **Design:** A context submenu "AI Actions" with an Apple Intelligence-neutral sparkle icon (`sparkles`); hidden entirely when the master toggle is off or no action applies.
- **Feasibility:** full (with Mac frameworks instead of Microsoft services)
- **Priority:** P2

#### DEV-131 — Visual search
- **Windows:** Sends the image to Bing Visual Search (similar images, products, landmarks, plants).
- **Shortcut:** none
- **Mac:** VisionKit Visual Look Up: `ImageAnalyzer().analyze(image, orientation:, configuration: .init([.visualLookUp, .text]))`, then show `ImageAnalysisOverlayView` (macOS 13+) in a preview window with the Look Up subject highlighted (Apple's Visual Look Up uses Apple servers for results; mention it in the privacy note). Offer "Search the web" as a fallback that opens a reverse-image search in the browser only after explicit consent (uploading the image).
- **Design:** Opens the image in MacExplorer's viewer with the Look Up overlay active.
- **Feasibility:** partial (Visual Look Up coverage differs from Bing; no product search)
- **Priority:** P2

#### DEV-132 — Blur background
- **Windows:** Opens Photos, which detects the subject and blurs the background; adjustable Blur intensity and a brush to refine.
- **Shortcut:** none
- **Mac:** `GenerateForegroundInstanceMaskRequest` → `generateMaskedImage`/scaled mask → Core Image `CIMaskedVariableBlur` (or `CIGaussianBlur` blended with `CIBlendWithMask`) with an intensity slider; export to "Name - blurred.jpg" next to the original (unique-name rule) or overwrite after confirmation. Brush refinement is a P2 stretch.
- **Design:** A small editor sheet with a before/after toggle, intensity slider, [Save as copy] (default) and [Replace original].
- **Feasibility:** full (brush refinement optional)
- **Priority:** P2

#### DEV-133 — Erase objects
- **Windows:** Photos "Generative erase" removes the selected object.
- **Shortcut:** none
- **Mac:** No public inpainting API on macOS 26. Options: "Open in Photos for Clean Up" (requires importing into the Photos library; Clean Up is Apple Intelligence-only), or a basic non-generative patch fill with Core Image (poor quality). Recommendation: hand off to Photos with an explanation.
- **Design:** The menu item says "Erase Objects in Photos…".
- **Feasibility:** partial (hand-off only; no public generative-fill API)
- **Priority:** P2

#### DEV-134 — Remove background
- **Windows:** Opens Paint, which cuts out the subject.
- **Shortcut:** none
- **Mac:** `GenerateForegroundInstanceMaskRequest` (all instances, or the tapped instance) → PNG or HEIC with alpha, saved as "Name - no background.png". This matches Finder's own Quick Action "Remove Background" (macOS 14+).
- **Design:** Runs directly with a progress HUD and selects the new file in rename mode.
- **Feasibility:** full
- **Priority:** P2

#### DEV-135 — Summarize a document
- **Windows:** "Summarize" (Microsoft 365 Copilot) for Office documents and other text formats stored in OneDrive/SharePoint; requires a license.
- **Shortcut:** none
- **Mac:** Extract text on-device: PDF via `PDFDocument(url:).string` (PDFKit); RTF/RTFD/DOC/DOCX/ODT/HTML/Web archives via `NSAttributedString(url:options:documentAttributes:)` (Office Open XML and ODT are supported document types); TXT/Markdown/source directly; PPTX/XLSX via the archive engine (unzip) and XML parsing of `ppt/slides/*.xml` / `xl/sharedStrings.xml`; images and scanned PDFs via Vision `RecognizeDocumentsRequest`/`RecognizeTextRequest`. Summarize with FoundationModels: check `SystemLanguageModel.default.availability` (`.unavailable(.deviceNotEligible | .appleIntelligenceNotEnabled | .modelNotReady)`), check `supportedLanguages` (English and German are supported), and chunk to the context window: the on-device model has a small window (4,096 tokens in the 2025 model; `contextSize` and `tokenCount(for:)` exist from macOS 26.4, verified in SDK 26.5), so use map-reduce (summarize chunks, then summarize the summaries) with `tokenCount` guarded by `#available(macOS 26.4, *)` and a character-based estimate otherwise. Stream the output with `streamResponse(to:)`. Works for local files, not just cloud files.
- **Design:** A popover or panel with the summary, [Copy], [Save as text], and a "Summary created on this Mac" privacy note.
- **Feasibility:** full (on devices with Apple Intelligence enabled); otherwise the action is hidden
- **Priority:** P2

#### DEV-136 — Ask about a file ("Ask Copilot")
- **Windows:** "Ask Microsoft 365 Copilot" sends the file to the Copilot app for questions.
- **Shortcut:** none
- **Mac:** A chat panel with a `LanguageModelSession` whose instructions contain the (chunked) document; retrieval over chunks for long documents (embed-free keyword ranking, or the macOS 27 Spotlight tool when available). Image input for the on-device model arrives with macOS 27 (`Attachment` in prompts per WWDC26); gate it with `#available`.
- **Design:** A side panel attached to the window, one session per file.
- **Feasibility:** partial (small context window; image questions need macOS 27)
- **Priority:** P2

#### DEV-137 — AI availability, privacy and localization
- **Windows:** Features are region- and license-gated.
- **Shortcut:** none
- **Mac:** Hide the AI actions when `availability != .available`; show a one-line explanation in Settings ("Turn on Apple Intelligence in System Settings to use AI actions"). Respond in the UI language (instructions: "Respond in German" when the app language is German). No network use except Visual Look Up (Apple) and the explicit web-search fallback.
- **Design:** A Settings pane "AI Actions" with the status and toggles.
- **Feasibility:** full
- **Priority:** P2

---

### 13. Share, send, media and image actions

#### DEV-138 — Share dialog
- **Windows:** Context menu or command-bar **Share** opens the Windows share window: Nearby Share (device list), "Share using" (email a contact, apps such as Outlook, Phone Link, WhatsApp, Teams), "Copy" (copy the file), and for images an option to compress (Windows 11 2025). For OneDrive files the OneDrive share dialog (link settings) appears instead.
- **Shortcut:** none
- **Mac:** `NSSharingServicePicker(items: urls).show(relativeTo:of:preferredEdge:)` — AirDrop, Mail, Messages, Notes, Reminders, Freeform, iCloud collaboration for iCloud Drive items (verify on 26), and third-party share extensions. "More…" opens System Settings extensions. For the toolbar button use `NSSharingServicePickerToolbarItem`.
- **Design:** The standard Mac share button (`square.and.arrow.up`) in the toolbar and the context menu's "Share…" submenu (AppKit provides `NSSharingServicePicker.standardShareMenuItem` for menus, macOS 13+).
- **Feasibility:** full
- **Priority:** P1

#### DEV-139 — Nearby sharing → AirDrop
- **Windows:** Settings ▸ System ▸ Nearby sharing: Off / My devices only / Everyone nearby; received files go to Downloads (configurable). Sharing from Explorer lists nearby PCs; the receiver gets a toast with Save / Save & open / Decline.
- **Shortcut:** none
- **Mac:** `NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)`. Receiving and discoverability (Contacts Only / Everyone for 10 Minutes / Receiving Off) are system settings: link `x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension` (verify). Received files land in `~/Downloads`.
- **Design:** "Share ▸ AirDrop" and a direct "AirDrop…" context item (Windows' "Nearby Share" position).
- **Feasibility:** full
- **Priority:** P1

#### DEV-140 — Drop Tray (drag to share)
- **Windows:** 2025/2026: while dragging a file, a tray at the top of the screen offers share targets ("Drag Tray", renamed "Drop Tray" in build 26100.8328/26200.8328); settings moved to System ▸ Multitasking.
- **Shortcut:** none
- **Mac:** The system does not support global drop targets for other apps. A MacExplorer-internal tray (appears while dragging inside our window near the top edge, offering AirDrop, Mail, Messages) is possible; dragging onto the Dock icons of apps already works system-wide.
- **Design:** Optional, off by default.
- **Feasibility:** partial (only inside MacExplorer windows)
- **Priority:** P2

#### DEV-141 — Email: "Send to ▸ Mail recipient" with picture resizing
- **Windows:** Creates a new mail with the attachments in the default mail client. For pictures, a dialog "Attach Files — Picture size: Smaller (640 × 480), Small (800 × 600), Medium (1024 × 768), Large (1280 × 1024), Original Size" with the estimated total size.
- **Shortcut:** none
- **Mac:** `NSSharingService(named: .composeEmail)` with `recipients`, `subject` and the file URLs (works with Apple Mail; other default clients depend on their share extension). Picture resizing via ImageIO `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceThumbnailMaxPixelSize` (640/800/1024/1280, keep EXIF orientation via `kCGImageSourceCreateThumbnailWithTransform`), written to temp files first.
- **Design:** The same size pop-up with estimated size, then the compose window.
- **Feasibility:** full
- **Priority:** P2

#### DEV-142 — "Send to" submenu
- **Windows:** Legacy menu: Bluetooth device, Compressed (zipped) folder, Desktop (create shortcut), Documents, Fax recipient, Mail recipient, removable drives, and the contents of `shell:sendto`.
- **Shortcut:** none
- **Mac:** Entries: AirDrop (in place of Bluetooth, since Bluetooth File Exchange is no longer present in macOS; the Finder helper apps list on this machine has no such app, verified locally), Compressed (zipped) folder (DEV-086), Desktop (create alias; DEV-173), Documents (copy), Mail recipient (DEV-141), each mounted removable volume (copy), and the custom SendTo folder (DEV-120). Fax → not applicable.
- **Design:** A "Send To" submenu grouped as in Windows.
- **Feasibility:** full (Bluetooth and Fax are replaced or omitted)
- **Priority:** P1

#### DEV-143 — Send to My Phone
- **Windows:** A Phone Link context item that sends the file to the paired phone (2025/2026; moved next to cloud options in August 2026).
- **Shortcut:** none
- **Mac:** AirDrop to the user's iPhone (the AirDrop picker lists the user's own devices first).
- **Design:** Merged into AirDrop.
- **Feasibility:** partial (via AirDrop only)
- **Priority:** P2

#### DEV-144 — Set as desktop background
- **Windows:** Context menu on images ("Set as desktop background"; since August 2026 under the Manage file flyout). With several images selected, Windows creates a slide show that rotates through them.
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])` for each `NSScreen.screens`. It applies to the current Space only (a known API limitation); document it. Multi-selection: the API cannot create a rotating set; offer "Use first image" or MacExplorer-driven rotation (a timer while the app runs, P2).
- **Design:** A context item; for multi-select a sheet "Set on: All displays / This display", and "Rotate every: 30 min" (P2).
- **Feasibility:** partial (current Space only; multi-image rotation only while MacExplorer runs)
- **Priority:** P2

#### DEV-145 — Rotate right and left
- **Windows:** The context menu on images offers **Rotate right** and **Rotate left** (lossless for JPEG where possible), which rewrite the file.
- **Shortcut:** none in the browser (in the viewer: ⌘R/⌘L, matching Preview)
- **Mac:** JPEG/HEIC/TIFF: change only the EXIF/TIFF orientation losslessly with `CGImageDestinationCopyImageSource(dest, source, [kCGImageDestinationMetadata: …, kCGImagePropertyOrientation: newValue], nil)` (no re-encode). PNG/GIF/BMP: decode, rotate (Core Image or vImage), and re-encode (PNG is lossless; GIF animations need a frame-by-frame rewrite). Register undo. Batch across the selection with progress.
- **Design:** Context items with SF Symbols `rotate.right`/`rotate.left`, placed in a "Manage file" submenu as in Windows' 2026 layout (or top-level; decision in the context-menu plan).
- **Feasibility:** full
- **Priority:** P1

#### DEV-146 — Slide show
- **Windows:** With images selected, "Slide show" (Windows 10 Picture Tools ribbon; Windows 11 "…" ▸ Start slideshow in picture folders) runs a full-screen slide show; its context menu has Play, Pause, Shuffle, Loop, speed Slow/Medium/Fast, Next, Back, Exit.
- **Shortcut:** Mac: ⌥⌘Y (Finder's Quick Look full-screen slideshow)
- **Mac:** A custom full-screen `NSWindow` (or the `QLPreviewPanel` full-screen mode with play controls). Preload images with ImageIO downsampling to the screen size. Crossfade transitions; speeds 3/5/10 s (verify Windows' timings). Keyboard: ←/→, Space (play/pause), Esc (exit).
- **Design:** An auto-hiding HUD toolbar with Play/Pause, Previous/Next, Shuffle, Loop and Speed.
- **Feasibility:** full
- **Priority:** P2

#### DEV-147 — Print
- **Windows:** Context menu **Print** (documents: opens the associated app and prints to the default printer). For images: the "Print Pictures" wizard (printer, paper size, quality, layouts such as Full page photo, 4 × 6 in., 5 × 7 in., Wallet, Contact sheet; copies; "Fit picture to frame").
- **Shortcut:** Windows: none (Ctrl+P inside apps). Mac: ⌘P (Finder File ▸ Print).
- **Mac:** Images and PDFs: print in-process: `PDFDocument.printOperation(for:scalingMode:autoRotate:)` for PDF; for images, a custom `NSView` layout (full page, 4×6, 5×7, wallet, contact sheet) with `NSPrintOperation` and the standard print panel with an accessory view (`NSPrintPanelAccessorizing`). Text files: `NSTextView` print. Other documents: send the `kAEPrintDocuments` ('pdoc') Apple Event to the default app (`NSAppleEventDescriptor`, then `AESendMessage`/`NSAppleEventDescriptor.sendEvent`); this triggers the Automation permission prompt per target app (DEV-202). Finder does the same.
- **Design:** File ▸ Print… ⌘P and the context item "Print".
- **Feasibility:** full (images, PDF and text in-process; other types through the owning app)
- **Priority:** P2

#### DEV-148 — Cast to Device
- **Windows:** The legacy context menu "Cast to Device" streams media to DLNA/Miracast renderers (Windows Media Player).
- **Shortcut:** none
- **Mac:** AirPlay from MacExplorer's media preview: `AVPlayerView` plus `AVRoutePickerView` (AVKit) lets the user pick an AirPlay receiver for audio and video. Whole-file casting to DLNA is not built in.
- **Design:** An AirPlay button in the media preview; the context item "Play on AirPlay Device…" opens the preview with the route picker.
- **Feasibility:** partial (AirPlay only, via in-app playback)
- **Priority:** P2

#### DEV-149 — Play, Add to playlist, Play with
- **Windows:** For audio/video: Play, "Add to Media Player play queue" (earlier "Add to Windows Media Player list"), "Play with Windows Media Player".
- **Shortcut:** none
- **Mac:** Play: the built-in media preview (AVPlayer) or the default app. "Add to Music": `NSWorkspace.open(urls, withApplicationAt: Music.app)` (imports into the library by default). A Music playlist or queue needs AppleScript to Music (`tell application "Music" to add … to playlist`), which needs Automation permission. Offer a MacExplorer-internal play queue (P2).
- **Design:** Context items "Play", "Add to Music", "Play with ▸".
- **Feasibility:** partial (queueing in Music needs Apple Events)
- **Priority:** P2

#### DEV-150 — "Edit with …" app actions
- **Windows:** App-provided verbs: Edit with Photos, Edit with Paint, Edit with Notepad, Edit with Clipchamp, "Create with Designer".
- **Shortcut:** none
- **Mac:** Map to "Edit with Preview" (images, PDF), "Edit with TextEdit" (text), "Edit with Photos" (import), "Edit with <preferred image editor>" (a setting, for example Pixelmator Pro). Implement as `NSWorkspace.open(_:withApplicationAt:)` with the app URL from its bundle ID (`NSWorkspace.urlForApplication(withBundleIdentifier:)`), hidden when the app is missing.
- **Design:** An "Edit with" group in the context menu.
- **Feasibility:** full
- **Priority:** P2

#### DEV-151 — Pin to Start
- **Windows:** "Pin to Start" for folders, drives and apps.
- **Shortcut:** none
- **Mac:** No public API to add items to the Dock (only by modifying `com.apple.dock persistent-others` and restarting the Dock, which MacExplorer must not do). Offer "Add to Sidebar" (Quick access) and a help tip "Drag to the Dock to keep it there".
- **Design:** Not shown as "Pin to Start".
- **Feasibility:** not-applicable (no Dock API)
- **Priority:** P2

---

### 14. Versions and backup

#### DEV-152 — "Previous Versions" tab and "Restore previous versions"
- **Windows:** Properties ▸ Previous Versions: "File versions" (Name, Date modified, Location = File History or Restore point), grouped by date (Today, Yesterday, Earlier this week…). Buttons [Open ▾] (Open, Open in File History) and [Restore ▾] (Restore, Restore To…). Restore replaces the current version after a confirmation; conflicts use the copy dialog. "No previous versions available." when empty.
- **Shortcut:** none
- **Mac:** Merge three sources: (1) `NSFileVersion.otherVersionsOfItem(at:)` (document revisions saved by autosaving apps, stored in `/.DocumentRevisions-V100`), (2) Time Machine backups (DEV-154), (3) local APFS snapshots (DEV-155). Open = extract to temp and open read-only (for NSFileVersion, use `version.url`). Restore = `NSFileVersion.replaceItem(at:options:)` for document versions, or a copy from the backup path (`tmutil restore <src> <dst>` preserves metadata). Restore To… = copy to a chosen folder.
- **Design:** A "Previous Versions" tab in Properties, with a Location column showing "Document version", "Time Machine (Disk)" or "Local snapshot".
- **Feasibility:** partial (depends on Time Machine being set up and Full Disk Access)
- **Priority:** P2

#### DEV-153 — Document versions (NSFileVersion)
- **Windows:** Not applicable (Office has version history in OneDrive).
- **Shortcut:** none
- **Mac:** See DEV-152 (1). Also expose for iCloud documents where the provider supports versions.
- **Design:** Part of the Previous Versions list.
- **Feasibility:** full
- **Priority:** P2

#### DEV-154 — Time Machine backups
- **Windows:** File History ("Restore personal files"), plus Previous Versions.
- **Shortcut:** none
- **Mac:** `tmutil listbackups -m` (needs Full Disk Access), `tmutil machinedirectory`, `tmutil latestbackup`; with APFS destinations the backups are snapshots that appear under `/Volumes/.timemachine/<UUID>/<timestamp>.backup/<timestamp>.backup/<Volume>/…` once the destination is mounted (verify the auto-mount behaviour on 26 and whether `listbackups` mounts them). Map the current path into each backup to list versions that differ (compare `contentModificationDate` and size, or `tmutil compare`). "Enter Time Machine" (the time-travel UI) works only with Finder: offer "Browse in Time Machine…" that opens `/System/Applications/Time Machine.app` (it opens a Finder window at the current Finder location).
- **Design:** Part of Previous Versions; a "Show backups of this folder" item.
- **Feasibility:** partial (read-only browsing; the time-travel UI stays with Finder)
- **Priority:** P2

#### DEV-155 — Local snapshots (restore points)
- **Windows:** System Restore points and shadow copies appear as "Restore point" in Previous Versions.
- **Shortcut:** none
- **Mac:** `tmutil listlocalsnapshots /` lists `com.apple.TimeMachine.<date>.local` snapshots. Browsing requires mounting (`mount_apfs -s <snapshot> -o nobrowse,ro / <mountpoint>`), which needs root → privileged helper (DEV-204).
- **Design:** Shown as "Local snapshot" in Previous Versions when the helper is installed.
- **Feasibility:** partial (needs the privileged helper)
- **Priority:** P2

#### DEV-156 — File History settings
- **Windows:** Control Panel ▸ File History (select a drive, "Run now", "Exclude folders").
- **Shortcut:** none
- **Mac:** Link to System Settings ▸ General ▸ Time Machine. Per-item "Exclude from Time Machine" is possible with `URLResourceValues.isExcludedFromBackup` (sticky exclusion) — offer it as a context item in Properties (Mac extra).
- **Design:** A checkbox "Exclude from Time Machine backups" in Properties.
- **Feasibility:** partial (settings stay in System Settings)
- **Priority:** P2

---

### 15. Security, permissions and file attributes

#### DEV-157 — Security tab: viewing permissions
- **Windows:** Properties ▸ Security: "Object name", "Group or user names" list (SYSTEM, Administrators, the user, Users…), "Permissions for <principal>" with Allow/Deny columns (Full control, Modify, Read & execute, List folder contents (folders), Read, Write, Special permissions), [Edit…] and [Advanced]. "To change permissions, click Edit."
- **Shortcut:** none
- **Mac:** POSIX owner, group and mode via `FileManager.attributesOfItem` (`.ownerAccountName`, `.groupOwnerAccountName`, `.posixPermissions`) or `stat`. ACL via `acl_get_link_np(path, ACL_TYPE_EXTENDED)` / `acl_get_file`, `acl_get_entry`, `acl_get_tag_type`, `acl_get_qualifier` (a UUID → `mbr_uuid_to_id` then `getpwuid`/`getgrgid`, or `CBIdentity(uniqueIdentifier:authority:)` from the Collaboration framework), `acl_get_permset`/`acl_get_perm_np` (read_data, write_data, execute, delete, append, delete_child, readattr, writeattr, readextattr, writeextattr, readsecurity, writesecurity, chown), and flags (`acl_get_flagset_np`: file_inherit, directory_inherit, limit_inherit, only_inherit, inherited). Present Finder's simplified model (Read & Write, Read only, Write only (Drop Box), No Access) per principal, with an "Advanced" view listing raw ACEs.
- **Design:** A "Sharing & Permissions" tab (Finder's name) with the Windows-like principal list and permission matrix. Everyone/staff/owner rows as in Finder.
- **Feasibility:** full
- **Priority:** P1

#### DEV-158 — Editing permissions
- **Windows:** [Edit…] opens "Permissions for X" with [Add…] (Select Users or Groups dialog), [Remove], and Allow/Deny checkboxes. Changes may need elevation.
- **Shortcut:** none
- **Mac:** `chmod`/`FileManager.setAttributes([.posixPermissions: …])` for the user's own files. ACL edits via `acl_create_entry`, `acl_set_permset`, `acl_set_qualifier`, `acl_set_file`/`acl_set_link_np` (or `chmod +a "user:alice allow read,write"` in the helper). The user and group picker: `CBIdentityPicker` (Collaboration framework, the same picker Finder uses; SDK 26.5 includes Collaboration.framework, verified). "Apply to enclosed items…" (Finder) = recursive application with progress. Files not owned by the user → privileged helper (DEV-204) after authorization.
- **Design:** Finder's lock button ("Click the lock to make changes") as the elevation affordance, plus +/−/gear buttons.
- **Feasibility:** full
- **Priority:** P1

#### DEV-159 — Advanced security settings (owner, inheritance, effective access, auditing)
- **Windows:** "Advanced Security Settings for X": Owner [Change], Permission entries (Type, Principal, Access, Inherited from, Applies to), [Disable inheritance] (convert or remove inherited entries), [x] "Replace all child object permission entries with inheritable permission entries from this object", Auditing tab, Effective Access tab (View effective access for a user).
- **Shortcut:** none
- **Mac:** Owner change → DEV-160. Inheritance: ACL entry flags (`inherited`, `file_inherit`, `directory_inherit`, `only_inherit`, `limit_inherit`); "Disable inheritance" = drop the `inherited` flag (convert) or remove inherited ACEs; "Replace all child entries" = recursive rewrite. Effective access: evaluate for the current user with `access(2)`/`faccessat`, `FileManager.isReadableFile/isWritableFile/isDeletableFile`; for other users, evaluate POSIX + ACL rules in-app (document the approximation). Auditing: macOS auditing is system-wide (OpenBSM / Endpoint Security) → not applicable per file.
- **Design:** An "Advanced…" sheet with a raw ACE table.
- **Feasibility:** partial (no per-file auditing; effective access for other users is computed, not queried)
- **Priority:** P2

#### DEV-160 — Take ownership
- **Windows:** Advanced Security ▸ Owner ▸ Change (with "Replace owner on subcontainers and objects"), or `takeown`. Popular registry tweaks add a "Take ownership" context item.
- **Shortcut:** none
- **Mac:** `chown` requires root → the helper performs `lchown`/`fchownat` (recursive option) after `AuthorizationCopyRights` for a MacExplorer-specific right. The Finder equivalent is the lock plus changing the owner row in Get Info.
- **Design:** "Change Owner…" in the Advanced sheet and an optional "Take Ownership" context item (hidden by default).
- **Feasibility:** full (via the privileged helper)
- **Priority:** P2

#### DEV-161 — Administrator elevation prompts
- **Windows:** "Destination Folder Access Denied — You'll need to provide administrator permission to copy to this folder" [Continue] (with the UAC shield) [Skip] [Cancel]; similar for delete/rename in protected locations (Program Files, Windows, other users' profiles). UAC consent or credential prompt.
- **Shortcut:** none
- **Mac:** When an operation fails with `EACCES`/`EPERM` on a location where an admin could succeed (for example `/Applications` items owned by root, `/Library`, other users' folders), show Finder's pattern: "MacExplorer wants to make changes. Enter your password to allow this." via `AuthorizationCopyRights` (Touch ID capable), then perform the operation through the privileged helper (DEV-204). SIP-protected paths (`/System`, `/usr` except `/usr/local`) cannot be changed even as root: explain "This item is protected by macOS". EPERM from TCC is different from ownership: detect TCC denial (the path is in a protected category and ownership/permissions would allow it) and route to DEV-200.
- **Design:** A Windows-like dialog "You'll need to provide administrator permission to copy to this folder" with [Continue…] (shows the system auth prompt), [Skip] and [Cancel], so the first step is familiar and the second is the Mac system prompt.
- **Feasibility:** full
- **Priority:** P1

#### DEV-162 — "You don't currently have permission to access this folder"
- **Windows:** "You don't currently have permission to access this folder. Click Continue to permanently get access to this folder." [Continue] (adds the user to the ACL) or "You have been denied permission to access this folder. To gain access to this folder you will need to use the security tab."
- **Shortcut:** none
- **Mac:** Folders like other users' home folders (`drwx------`) return EACCES. Offer "Open as administrator (read-only)" through the helper (list the directory contents via XPC; copy out with elevated rights) and "Get access permanently" (add an ACL entry for the user, after a warning). For TCC-protected locations (Desktop/Documents/Downloads, Mail, Safari) route to DEV-200 instead.
- **Design:** An empty-state view in the folder with the Windows wording and buttons.
- **Feasibility:** full (via the helper)
- **Priority:** P1

#### DEV-163 — Read-only attribute ↔ Locked
- **Windows:** Properties ▸ General ▸ Attributes [ ] Read-only (for folders the checkbox is tri-state and only affects the files inside; Explorer ignores the folder's own read-only bit, which it uses for customization). The `R` attribute; writes fail with "The file is read-only".
- **Shortcut:** none
- **Mac:** Map to Finder's **Locked** (`UF_IMMUTABLE`/uchg via `URLResourceValues.isUserImmutable`, settable), which is what Mac users expect. Alternative mapping to POSIX write bits is listed as "Permissions" (DEV-157). For folders, "Locked" applies to the folder itself (Mac semantics); offer "Apply to enclosed items" to reproduce Windows' tri-state behaviour.
- **Design:** The checkbox label "Read-only (Locked)" in Properties; a lock badge on icons (Finder shows one).
- **Feasibility:** full (semantics differ slightly; documented)
- **Priority:** P1

#### DEV-164 — Hidden attribute
- **Windows:** [ ] Hidden in Properties; hidden items are shown dimmed when "Hidden items" is on; the `attrib +h` equivalent. The command bar View ▸ Show ▸ Hidden items. "Hide selected items" (Windows 10 ribbon).
- **Shortcut:** Mac: ⇧⌘. toggles visibility of hidden items (Finder)
- **Mac:** `URLResourceValues.isHidden` (settable; sets `UF_HIDDEN`). Dot-prefixed names are always hidden on Mac (the checkbox is disabled for them with a tooltip). Show hidden items dimmed (Finder dims them too).
- **Design:** A "Hidden" checkbox in Properties; the ribbon-like "Hide selected items" command in the View menu.
- **Feasibility:** full
- **Priority:** P1

#### DEV-165 — System and Archive attributes
- **Windows:** `S` (system: hidden unless "Hide protected operating system files" is off) and `A` (archive: "File is ready for archiving" in Advanced Attributes).
- **Shortcut:** none
- **Mac:** No equivalents. `SF_*` system flags require root and are used by SIP. Show the Windows attributes when browsing FAT/exFAT/NTFS/SMB volumes read-only? macOS does not expose DOS attributes through public API (smbfs maps hidden to `UF_HIDDEN`; the others are not exposed). Not applicable.
- **Design:** Not shown.
- **Feasibility:** not-applicable (no macOS attribute)
- **Priority:** P2

#### DEV-166 — Compressed attribute (NTFS compression) ↔ APFS/HFS+ transparent compression
- **Windows:** Advanced Attributes ▸ [ ] "Compress contents to save disk space" (NTFS; shown in blue text when "Show encrypted or compressed NTFS files in color" is on). Mutually exclusive with encryption.
- **Shortcut:** none
- **Mac:** `UF_COMPRESSED` in `st_flags` (visible via `stat`; verified in sys/stat.h) marks decmpfs-compressed files. Compressing a file: `ditto --hfsCompression <src> <tmp>` then an atomic replace (keeps the file content and metadata; the system tool uses AppleFSCompression internally). Decompressing: `ditto --nohfsCompression`. Supported on APFS and HFS+ (`volumeSupportsCompression`). Show the compressed state and the savings (logical `fileSize` vs `fileAllocatedSize`).
- **Design:** The same checkbox in Advanced Attributes; optional colored names in lists (Windows' blue) as a view setting.
- **Feasibility:** full (via ditto)
- **Priority:** P2

#### DEV-167 — Encrypt attribute (EFS)
- **Windows:** Advanced Attributes ▸ [ ] "Encrypt contents to secure data" (EFS, a lock overlay icon, green names when coloring is on; "Back up your file encryption key" toast).
- **Shortcut:** none
- **Mac:** No per-file encryption; APFS encrypts whole volumes (FileVault, DEV-024). The nearest per-folder option is an encrypted disk image (DEV-039) or a password-protected archive (DEV-085). Not applicable.
- **Design:** Not shown; help explains the alternatives.
- **Feasibility:** not-applicable (volume-level encryption only)
- **Priority:** P2

#### DEV-168 — Content indexing attribute ↔ Spotlight exclusion
- **Windows:** Advanced Attributes ▸ [x] "Allow this file to have contents indexed in addition to file properties" (the `I`/not-content-indexed attribute).
- **Shortcut:** none
- **Mac:** Per-folder: appending `.noindex` to a folder name makes Spotlight skip it; the Spotlight privacy list lives in System Settings (no public API). Per-volume: `mdutil -i off` (root, helper). Show "Indexed by Spotlight" status (`mdutil -s` for volumes; for files, `MDItemCreateWithURL` returns nil for non-indexed items).
- **Design:** A read-only status line plus a "Spotlight Privacy settings…" link.
- **Feasibility:** partial (no public per-folder exclusion API)
- **Priority:** P2

#### DEV-169 — "Unblock" (Mark of the Web) ↔ quarantine
- **Windows:** Properties ▸ General ▸ Security: "This file came from another computer and might be blocked to help protect this computer." [ ] **Unblock**. The Zone.Identifier stream (ZoneId, ReferrerUrl, HostUrl). SmartScreen checks such files when opened.
- **Shortcut:** none
- **Mac:** `com.apple.quarantine` xattr (flags;timestamp;agent;UUID), readable via `URLResourceValues.quarantineProperties` (`NSURLQuarantinePropertiesKey`, a dictionary with `LSQuarantineAgentName`, `LSQuarantineDataURL`, `LSQuarantineOriginURL`, `LSQuarantineTimeStamp`, `LSQuarantineType`; settable to nil to remove). "Where from": `com.apple.metadata:kMDItemWhereFroms` (binary plist array) or `kMDItemWhereFroms` via `NSMetadataItem`. Unblock = remove the quarantine (user-owned files need no root; other files need the helper). Gatekeeper still assesses apps at launch.
- **Design:** Properties ▸ General: "Downloaded from: <URL> by Safari on <date>" and an [Unblock] checkbox with a warning for apps: "Removing the quarantine skips the macOS first-launch safety check."
- **Feasibility:** full
- **Priority:** P1

#### DEV-170 — "Scan with Microsoft Defender"
- **Windows:** The legacy context menu item scans the selection and shows results in Windows Security.
- **Shortcut:** none
- **Mac:** XProtect has no public on-demand API. Offer "Check with Gatekeeper": `SecStaticCodeCreateWithPath` + `SecStaticCodeCheckValidity` (code signature), `spctl --assess --type execute|install|open -vv` (notarization and Gatekeeper verdict, "source=Notarized Developer ID"), plus the quarantine info (DEV-169). Optionally forward to an installed third-party scanner via a configurable app (open the selection with it).
- **Design:** A context item "Check Safety…" that shows a result sheet ("Signed by: Developer ID Application: …; Notarized: Yes; Gatekeeper: accepted").
- **Feasibility:** partial (no malware scan API; signature and Gatekeeper checks instead)
- **Priority:** P2

#### DEV-171 — "Ignore ownership on this volume" (Mac extra)
- **Windows:** Not applicable (NTFS ACLs apply on removable NTFS drives).
- **Shortcut:** none
- **Mac:** External HFS+/APFS volumes can ignore ownership (`MNT_IGNORE_OWNERSHIP`); toggle with `diskutil enableOwnership|disableOwnership <volume>` (root, helper). Show the current state from `statfs` flags (`f_flags & MNT_IGNORE_OWNERSHIP`).
- **Design:** A checkbox at the bottom of the volume's Sharing & Permissions tab (Finder's placement).
- **Feasibility:** full
- **Priority:** P2

#### DEV-172 — Attributes column
- **Windows:** The Details column "Attributes" shows letters R, H, S, A, C, E, N, T, O, I, P, U, L (Pinned/Unpinned for cloud files, L for reparse points).
- **Shortcut:** none
- **Mac:** A Mac-flavored "Attributes" column: L (locked/uchg), H (hidden), C (compressed), Q (quarantined), X (has extended attributes, `mayHaveExtendedAttributes`), A (alias), S (symlink), D (dataless/cloud-only), P (pinned), E (excluded from backup). Legend in the tooltip.
- **Design:** An optional column, off by default.
- **Feasibility:** partial (different attribute set; documented legend)
- **Priority:** P2

---

### 16. Shortcuts, aliases and links

#### DEV-173 — Create shortcut (alias)
- **Windows:** Context menu "Create shortcut" creates "Name - Shortcut.lnk" next to the item (earlier "Shortcut to Name"). If the location is not writable: "Windows can't create a shortcut here. Do you want the shortcut to be placed on the desktop instead?" [Yes] [No]. Send to ▸ Desktop (create shortcut) creates it on the desktop.
- **Shortcut:** Windows: none (Alt+drag). Mac: ⌃⌘A (Finder "Make Alias").
- **Mac:** `let data = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)` then `URL.writeBookmarkData(data, to: aliasURL)` creates a Finder alias file (`isAliasFile == true`). Naming: Finder uses "Name alias" (German "Name Alias"); Windows uses "Name - Shortcut" (German "Name - Verknüpfung"). Recommendation: use the Finder-style name localized ("Name alias") because the file is a Mac alias; make the pattern a string resource so it can be switched to "Name - Shortcut" if the Windows style is chosen in the core plan (decision point). Unique-name rule applies ("Name alias 2" in Finder vs "Name - Shortcut (2)" in Windows; follow the same scheme as the chosen pattern). Unwritable destination: offer the Desktop, with the Windows wording.
- **Design:** A context item "Create Alias" (Windows' "Create shortcut" position) and the new alias in rename mode.
- **Feasibility:** full
- **Priority:** P1

#### DEV-174 — Drag modifiers and the right-drag menu
- **Windows:** Alt+drag (or Ctrl+Shift+drag) creates a shortcut; Ctrl+drag copies; Shift+drag moves; right-drag shows a menu: Copy here, Move here, Create shortcuts here, Cancel (plus archive handlers such as "Extract here" with 7-Zip).
- **Shortcut:** Mac: ⌥⌘-drag creates an alias, ⌥-drag copies, ⌘-drag moves (Finder conventions).
- **Mac:** `NSDraggingSource` operation masks: `.link` (alias), `.copy`, `.move`, with modifier handling in `draggingSession(_:sourceOperationMaskFor:)` and the destination's `draggingUpdated`. A right-button drag (`rightMouseDragged`) can be implemented by MacExplorer's own views, showing the Windows menu on drop (Copy Here / Move Here / Create Aliases Here / Cancel). It only works when both source and destination are MacExplorer windows.
- **Design:** Support both modifier schemes; show the drag badge (+ for copy, curved arrow for alias).
- **Feasibility:** full (right-drag only between MacExplorer views)
- **Priority:** P1

#### DEV-175 — "New ▸ Shortcut" wizard
- **Windows:** New ▸ Shortcut opens "What item would you like to create a shortcut for? Type the location of the item:" [Browse…] (accepts paths, URLs, and command lines) → "What would you like to name the shortcut?" → Finish. URLs create .url files.
- **Shortcut:** none
- **Mac:** Paths → alias file (DEV-173). URLs → `.webloc` (a plist `{URL = "https://…"}`; Finder's format) or `.url` (INI `[InternetShortcut]\nURL=…`) when the target volume is FAT/exFAT/SMB (Windows compatibility; setting). Command lines → not applicable (suggest a `.command` script).
- **Design:** A two-step sheet with the same wording.
- **Feasibility:** full (command-line shortcuts are not applicable)
- **Priority:** P2

#### DEV-176 — Opening and navigating shortcuts, aliases and symlinks
- **Windows:** Opening a folder `.lnk` navigates to the target path (the address bar shows the target). Symbolic links and junctions keep the link path in the address bar. Shortcuts to files open the target.
- **Shortcut:** ↩ / ⌘↓ (open)
- **Mac:** Aliases: `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])` (use mounting only when the user opens it; with `.withoutUI` absent the system may show mount UI). Navigate to the resolved path (Windows `.lnk` semantics, also Finder's). Symlinks: keep the logical path (Windows symlink semantics), resolving with `resolvingSymlinksInPath()` only for operations that need the physical path. Also handle `.webloc`, `.url` and `.inetloc` by opening the URL (DEV-180). Mounting an alias target on a network volume: resolve with `.withoutMounting` first and ask "Connect to 'server'?" before mounting.
- **Design:** Same as Windows.
- **Feasibility:** full
- **Priority:** P0

#### DEV-177 — Shortcut properties, "Open file location", "Show original"
- **Windows:** Properties ▸ Shortcut tab: Target type, Target location, Target, Start in, Shortcut key, Run (Normal window/Minimized/Maximized), Comment, [Open File Location], [Change Icon…], [Advanced…] (Run as administrator). Context menu "Open file location" (also for search results and, since August 2026, "Open folder location" next to Open).
- **Shortcut:** Mac: ⌘R (Finder "Show Original")
- **Mac:** Alias properties: "Original: /path" with [Select New Original…] (`NSOpenPanel`, then rewrite the bookmark data) and [Show Original]. Symlink properties: "Target: <readlink>" editable (recreate the link). Start in, Shortcut key, Run and Run as administrator → not applicable. Change icon → custom icon on the alias (`NSWorkspace.setIcon`).
- **Design:** A "Shortcut" section in Properties; "Show Original" in the context menu with ⌘R.
- **Feasibility:** partial (Windows-only launch options are not applicable)
- **Priority:** P1

#### DEV-178 — Broken shortcut handling
- **Windows:** "Problem with Shortcut — The item 'X' that this shortcut refers to has been changed or moved, so this shortcut will no longer work properly. Do you want to delete this shortcut?" or "Missing Shortcut — Windows is searching for X…" with a Browse option.
- **Shortcut:** none
- **Mac:** Resolution fails with `NSFileReadNoSuchFileError`. Show Finder's pattern: "The operation can't be completed because the original item for 'X' can't be found." [Delete Alias] [Fix Alias…] [OK]. Fix = choose a new original and rewrite the bookmark. Broken symlinks: show a dimmed icon with a warning badge; "Target missing" in the Type column.
- **Design:** One alert with the three Finder buttons.
- **Feasibility:** full
- **Priority:** P1

#### DEV-179 — Symbolic links and hard links
- **Windows:** Explorer shows symlinks and junctions with the shortcut overlay; they are created with `mklink` (not in Explorer; since Windows 10 developer mode allows unprivileged symlinks). Hard links are invisible.
- **Shortcut:** none
- **Mac:** Detect with `isSymbolicLink` and `linkCount` (`URLResourceValues.linkCount` > 1 for hard links on files). Create (Mac extra, context menu "Make Symbolic Link"): `FileManager.createSymbolicLink(at:withDestinationURL:)` (relative target option). Copy engine options for symlinks (copy the link vs copy the target) belong to the copy area but must honour these flags.
- **Design:** An arrow overlay for symlinks (as Windows), a "Links: 3" line in Properties for hard links.
- **Feasibility:** full
- **Priority:** P1

#### DEV-180 — Internet shortcuts (.url, .webloc, .inetloc)
- **Windows:** .url files open in the default browser, show the site's favicon, and have a "Web Document" Properties tab (URL, Shortcut key, Visits).
- **Shortcut:** ↩ / ⌘↓ (open)
- **Mac:** Parse `.url` (INI `URL=`, also `IconFile=`), `.webloc`/`.inetloc` (plist key `URL`), open with `NSWorkspace.shared.open(url)`. Only allow `http`, `https`, `mailto`, `ftp`, `file` schemes, with a confirmation for others (security). Show the site icon via `QLThumbnailGenerator` (the system renders webloc icons) or a generic globe.
- **Design:** The Type column shows "Internet Shortcut"; Properties show the URL.
- **Feasibility:** full
- **Priority:** P2

#### DEV-181 — Windows .lnk files on Mac volumes
- **Windows:** Native.
- **Shortcut:** none
- **Mac:** Parse the MS-SHLLINK binary format (ShellLinkHeader, LinkTargetIDList, LinkInfo with LocalBasePath/CommonNetworkRelativeLink, StringData with RELATIVE_PATH, WORKING_DIR). Resolve relative paths against the .lnk's location, map `\\server\share` to mounted SMB volumes, and map drive letters to the volume that contains the .lnk (best effort). Open the target if found; otherwise show DEV-178's "can't be found" alert with the raw target.
- **Design:** Displayed with the shortcut overlay and "Windows Shortcut" type.
- **Feasibility:** partial (drive-letter targets can only be guessed)
- **Priority:** P2

#### DEV-182 — Shortcut overlay arrow
- **Windows:** A small arrow overlay on .lnk, .url, symlinks and junctions.
- **Shortcut:** none
- **Mac:** `NSWorkspace.icon(forFile:)` already includes the alias arrow for Finder aliases; draw the arrow badge ourselves for symlinks, .lnk and .url (Finder shows it for symlinks too).
- **Design:** A consistent bottom-left arrow badge.
- **Feasibility:** full
- **Priority:** P1

#### DEV-183 — Shortcut name suffix and "Create shortcuts here" in the drop menu
- **Windows:** Right-drag ▸ "Create shortcuts here" creates "Name - Shortcut" in the drop folder.
- **Shortcut:** none
- **Mac:** Covered by DEV-173/DEV-174 (same naming rule).
- **Design:** —
- **Feasibility:** full
- **Priority:** P2

---

### 17. File associations and default apps

#### DEV-184 — Open with the default app
- **Windows:** Enter or double-click opens with the associated app; multiple selections open each (up to a limit; more than 15 items ask for confirmation, verify).
- **Shortcut:** Windows: Enter. Mac: ⌘↓ and ↩ in the Windows scheme (Finder uses ↩ for rename; the decision belongs to the keyboard plan).
- **Mac:** `NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())`, grouping URLs by `NSWorkspace.shared.urlForApplication(toOpen: url)` so each app receives its files in one call. Configuration: `activates = true`, `promptsUserIfNeeded = true`. Apps are launched with Gatekeeper checks as usual. Folders and packages: navigate in-app instead (packages such as `.app` launch; `.bundle`/`.photoslibrary` open with their app; "Show Package Contents" navigates inside).
- **Design:** A "Confirm opening more than N items" alert (Windows parity), N configurable.
- **Feasibility:** full
- **Priority:** P0

#### DEV-185 — "Open with" submenu
- **Windows:** Context menu "Open with ▸" lists the recommended apps, "Search the Microsoft Store", "Choose another app".
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.urlsForApplications(toOpen: url)` (macOS 12+) returns every capable app, the default first; for multi-selection, intersect the lists. Show the app name and icon, mark the default "(default)". Add "App Store…" (`macappstore://search.itunes.apple.com/WebObjects/MZSearch.woa/wa/search?q=<ext>` or `https://apps.apple.com/search?term=`; verify the URL scheme) and "Other…".
- **Design:** Finder's Open With menu order: default, separator, alphabetical list, separator, App Store…, Other….
- **Feasibility:** full
- **Priority:** P0

#### DEV-186 — "Choose another app" dialog (Always / Just once)
- **Windows:** Windows 11 dialog "Select an app to open this .ext file" with suggested apps, "Choose an app on your PC", and the buttons [Just once] and [Always].
- **Shortcut:** none
- **Mac:** A sheet listing recommended apps (DEV-185) plus "Browse…" (`NSOpenPanel` in `/Applications`, filtered to apps via `allowedContentTypes: [.application]`, with Finder's "Enable: Recommended Applications / All Applications" pop-up). Buttons: [Just Once], [Always for this file] (per-file default: the undocumented `com.apple.LaunchServices.OpenWith` xattr that Finder writes for "Always Open With"; verify its binary plist format on 26), [Always for all .ext files] (`NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: UTType)` macOS 12+, async completion).
- **Design:** Windows' two buttons map to three on Mac; the per-type option is the Windows semantics and the default button.
- **Feasibility:** full (the per-file mode relies on an undocumented xattr)
- **Priority:** P1

#### DEV-187 — Properties "Opens with: X [Change…]"
- **Windows:** The General tab shows "Opens with" plus [Change…] (the same chooser).
- **Shortcut:** none
- **Mac:** Finder's Get Info "Open with" pop-up plus [Change All…] with the confirmation "Are you sure you want to change all similar documents to open with the application 'X'?" → `setDefaultApplication(at:toOpen:)` for the file's `UTType`.
- **Design:** A section in Properties ▸ General.
- **Feasibility:** full
- **Priority:** P1

#### DEV-188 — Default apps management
- **Windows:** Settings ▸ Apps ▸ Default apps (per app, per file type, per link type).
- **Shortcut:** none
- **Mac:** A MacExplorer Settings pane listing common `UTType`s (and those seen recently) with `NSWorkspace.urlForApplication(toOpen: UTType)` and a pop-up of `urlsForApplications(toOpen: UTType)`; changing calls `setDefaultApplication(at:toOpen:)`. URL schemes use `setDefaultApplication(at:toOpenURLsWithScheme:)` (the system shows a confirmation prompt for http(s)).
- **Design:** A searchable table ("Type", "Extensions", "Default app").
- **Feasibility:** full
- **Priority:** P2

#### DEV-189 — No associated app
- **Windows:** "How do you want to open this file?" / "Select an app to open this .xyz file" with "Look for an app in the Microsoft Store".
- **Shortcut:** none
- **Mac:** When `urlForApplication(toOpen:)` returns nil: "There is no application set to open the document 'X'." [Choose Application…] [Search App Store] [Cancel] (Finder wording) → DEV-186.
- **Design:** Mac alert.
- **Feasibility:** full
- **Priority:** P1

#### DEV-190 — Executables, scripts, "Run as administrator", uninstalling apps
- **Windows:** .exe/.bat/.cmd/.ps1 run (with SmartScreen), "Run as administrator", "Troubleshoot compatibility", "Uninstall" for apps (Start/Settings).
- **Shortcut:** Ctrl+Shift+Enter runs elevated (Windows). Mac: none.
- **Mac:** `.app` bundles launch via NSWorkspace; `.command`, `.tool` and `.sh` (with an executable bit) open in Terminal (LaunchServices default); plain Unix executables open in Terminal. `.pkg`/`.mpkg` open with Installer. Running as administrator → not applicable (GUI apps cannot be elevated; command-line tools could run with `sudo` in Terminal, not offered). Uninstall app = move the `.app` to the Recycle Bin (with a confirmation "Move 'App' to the Recycle Bin?"; apps from the App Store also uninstall this way). Windows `.exe` files → "Windows applications can't run on macOS" (offer "Open with…").
- **Design:** An "Uninstall" context item for apps in /Applications (moves to Trash).
- **Feasibility:** partial (no elevation of GUI apps)
- **Priority:** P2

---

### 18. Finder replacement and macOS integration

#### DEV-191 — Accept folder open requests
- **Windows:** Explorer is the shell; every "open folder" request lands in it.
- **Shortcut:** none
- **Mac:** Info.plist `CFBundleDocumentTypes` entry: `LSItemContentTypes = [public.folder, public.volume]` (verify whether `com.apple.mount-point` must be listed too), `CFBundleTypeRole = Viewer`, `LSHandlerRank = Alternate` (so installing does not steal defaults silently). Handle `application(_:open:)` (NSApplicationDelegate) and the `kAEOpenDocuments` event: open each folder in a new tab of the frontmost window or a new window per setting; files passed to MacExplorer are opened with their default app, as `explorer.exe <file>` does (a setting can switch this to "reveal in parent folder").
- **Design:** "Open folders in: new tab / new window" setting (Windows default: new window; the navigation area decides the default).
- **Feasibility:** full
- **Priority:** P0

#### DEV-192 — Make MacExplorer the default folder handler
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** `NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .folder) { error in … }` (macOS 12+). This routes `open <dir>` in Terminal, Spotlight folder results, and other apps opening folders to MacExplorer; double-clicks **inside Finder windows** still stay in Finder. Query the current handler with `NSWorkspace.shared.urlForApplication(toOpen: .folder)`; "Restore Finder" sets `/System/Library/CoreServices/Finder.app`. Avoid writing `com.apple.launchservices.secure` LSHandlers directly (fragile; LaunchServices rebuilds may drop it). Test: the system may show a confirmation for changing defaults (it does for browsers; verify for `public.folder`).
- **Design:** Onboarding step and Settings ▸ General ▸ "Use MacExplorer as the default file browser" [Make Default] / [Restore Finder], with the current state shown.
- **Feasibility:** full (Finder windows themselves remain Finder)
- **Priority:** P0

#### DEV-193 — `NSFileViewer` and "Reveal in Finder" requests from other apps
- **Windows:** Not applicable (apps call `SHOpenFolderAndSelectItems`, which always targets Explorer).
- **Shortcut:** none
- **Mac:** AppKit's `NSWorkspace.selectFile(_:inFileViewerRootedAtPath:)` and `activateFileViewerSelecting(_:)` consult the user default `NSFileViewer` (a bundle identifier in the global domain) and use that app instead of Finder. Set it with `CFPreferencesSetValue("NSFileViewer" as CFString, bundleID as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)` plus `CFPreferencesSynchronize`, and delete it to restore Finder. MacExplorer must then handle the reveal request: AppKit sends an Apple Event to the file viewer; handle both the open-documents event and the reveal/select event (Finder's reveal is `kAEMiscStandards` 'misc' / `kAEMakeObjectsVisible` 'mvis'; verify empirically which event AppKit sends to a non-Finder viewer and log unknown events during development). Known gaps: apps that talk to Finder directly (the Dock, some browsers such as Firefox historically, AppleScript `tell application "Finder" to reveal`) ignore `NSFileViewer`. `open -R` behaviour: verify.
- **Design:** Part of the "Make default" step (DEV-192), with a list of which requests are covered.
- **Feasibility:** partial (only apps that use NSWorkspace honour it)
- **Priority:** P0

#### DEV-194 — Services menu and Quick Actions
- **Windows:** Not applicable (shell extensions).
- **Shortcut:** none (users can assign one in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services)
- **Mac:** Info.plist `NSServices` entries: "Open in MacExplorer", "Open in New MacExplorer Tab", "Reveal in MacExplorer", with `NSSendFileTypes = [public.item]` / `[public.folder]`, `NSRequiredContext`, and a provider object registered with `NSApp.servicesProvider`. These appear in other apps' Services menus and in Finder's context menu under Quick Actions/Services, which gives Finder users a one-click route into MacExplorer. Call `NSUpdateDynamicServices()` after install.
- **Design:** Service names localized (English/German).
- **Feasibility:** full
- **Priority:** P1

#### DEV-195 — URL scheme, App Intents (Shortcuts) and AppleScript
- **Windows:** Not applicable (`explorer.exe` switches, DEV-129).
- **Shortcut:** none
- **Mac:** A URL scheme (`macexplorer://open?path=…&tab=1`, `macexplorer://reveal?path=…`); App Intents (`OpenFolderIntent`, `RevealFileIntent`, `NewWindowIntent`) so Shortcuts, Spotlight and Siri can drive MacExplorer; an optional scripting dictionary (sdef) for `open`/`reveal`/`selection`.
- **Design:** Documented in the help.
- **Feasibility:** full
- **Priority:** P2

#### DEV-196 — Launch at login, stay running, Dock reopen
- **Windows:** Explorer always runs (it is the shell).
- **Shortcut:** none
- **Mac:** `SMAppService.mainApp.register()` / `unregister()` with the status shown in Settings (System Settings ▸ General ▸ Login Items lists it). `applicationShouldTerminateAfterLastWindowClosed` returns false (Finder-like persistence); `applicationShouldHandleReopen(_:hasVisibleWindows:)` opens a new window at the start location when the Dock icon is clicked without windows. Start quietly without a window at login (setting).
- **Design:** Settings ▸ General: "Open MacExplorer at login", "Keep running when all windows are closed".
- **Feasibility:** full
- **Priority:** P1

#### DEV-197 — Global hot key (Win+E)
- **Windows:** Win+E opens a new File Explorer window.
- **Shortcut:** Mac: proposed ⌃⌥⌘E (configurable); ⌘E alone is Eject and cannot be global.
- **Mac:** `RegisterEventHotKey` (Carbon, still supported, no TCC permission required) or the `KeyboardShortcuts` pattern; the handler opens a new window and activates the app.
- **Design:** Settings ▸ Keyboard ▸ "Open new window from anywhere" with a shortcut recorder.
- **Feasibility:** full
- **Priority:** P1

#### DEV-198 — Coexisting with Finder: desktop icons, Dock Trash, Finder-only features
- **Windows:** Explorer also draws the desktop and taskbar.
- **Shortcut:** none
- **Mac:** Finder cannot be replaced entirely: it draws the desktop icons, owns the Dock's Finder and Trash icons, AirDrop's window, Time Machine's time-travel UI, iPhone management and File Provider action menus. MacExplorer should not quit Finder or change Finder's preferences (for example `CreateDesktop`) automatically; document these options as manual advanced tips. Provide "Reveal in Finder" (DEV-203) for the gaps.
- **Design:** A help page "Using MacExplorer instead of Finder" with a table of what moves and what stays.
- **Feasibility:** partial (desktop, Dock icons and some system UIs remain Finder's)
- **Priority:** P1

#### DEV-199 — Full Disk Access onboarding
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Detect FDA by trying to list `~/.Trash` or `~/Library/Safari` (EPERM = no FDA; verified locally that `~/.Trash` is blocked without it); re-check on `NSApplication.didBecomeActiveNotification`. Deep link: `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`. Explain which features need it: Recycle Bin listing/restore/empty, Time Machine browsing, other apps' data folders (Mail, Messages, Safari), and other users' files. The app works without FDA, with per-folder prompts.
- **Design:** A first-run assistant step with an illustration, "Open Privacy Settings" button, and a live checkmark when granted. A banner in affected views when missing.
- **Feasibility:** full
- **Priority:** P0

#### DEV-200 — TCC prompts for folders, volumes and cloud; stable signing
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Declare usage strings in Info.plist (English base plus German): `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription`, `NSNetworkVolumesUsageDescription`, `NSFileProviderDomainUsageDescription` (verify the key), `NSLocalNetworkUsageDescription` + `NSBonjourServices`, `NSAppleEventsUsageDescription`, `NSPhotoLibraryUsageDescription` (only if the Photos source is built), and `NSSystemAdministrationUsageDescription` (verify whether needed). TCC records are keyed to the code-signing identity: **ad-hoc-signed builds lose all grants after every rebuild**, so `make install` and the DMG must use a stable signing identity (Developer ID for distribution; for local builds a persistent self-signed certificate or the developer's Apple Development identity). Handle EPERM from TCC distinctly from POSIX denial (DEV-161).
- **Design:** Pre-prompt explanations before the first access to each protected category (Mac HIG recommends priming).
- **Feasibility:** full
- **Priority:** P0

#### DEV-201 — Local Network privacy
- **Windows:** Not applicable (firewall profiles).
- **Shortcut:** none
- **Mac:** See DEV-042; also needed for WS-Discovery/SSDP multicast and SMB connections to local IPs. Without permission, NetFS mounts to local servers can fail, so show the banner on those errors too.
- **Design:** Same banner.
- **Feasibility:** full
- **Priority:** P1

#### DEV-202 — Automation (Apple Events) permission
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Needed only for optional integrations: printing via the owning app ('pdoc', DEV-147), Music playlists (DEV-149), Finder fallbacks (put back, empty trash without FDA, reveal in Finder with selection uses NSWorkspace and needs none). Each target app triggers "MacExplorer wants access to control 'X'". Handle `errAEEventNotPermitted` (−1743) with guidance to System Settings ▸ Privacy & Security ▸ Automation.
- **Design:** Request lazily at the first use, never at launch.
- **Feasibility:** full
- **Priority:** P2

#### DEV-203 — "Reveal in Finder" fallback
- **Windows:** Not applicable.
- **Shortcut:** Mac: ⌥⌘R proposed (verify there is no conflict)
- **Mac:** `NSWorkspace.shared.activateFileViewerSelecting(urls)` would come back to MacExplorer once `NSFileViewer` is set, so call Finder explicitly: `NSWorkspace.shared.open([url.deletingLastPathComponent()], withApplicationAt: finderURL, configuration:)` for folders, or an Apple Event `reveal` to Finder (Automation permission) for selection.
- **Design:** A context item "Show in Finder" (for provider actions, Get Info in Finder, and so on).
- **Feasibility:** full
- **Priority:** P1

#### DEV-204 — Privileged helper architecture
- **Windows:** UAC elevation of Explorer's copy engine (COM elevation moniker).
- **Shortcut:** none
- **Mac:** A LaunchDaemon helper embedded at `Contents/Library/LaunchDaemons/<id>.plist` with its binary in `Contents/MacOS` (or `Contents/Library/HelperTools`), registered via `SMAppService.daemon(plistName:).register()` (the user approves it once in System Settings ▸ General ▸ Login Items & Extensions; the status is `.requiresApproval` until then). Communication over `NSXPCConnection` (Mach service) with `setCodeSigningRequirement` (macOS 13+) on both sides so only MacExplorer can talk to it. Every privileged request carries an `AuthorizationExternalForm`; the helper checks `AuthorizationCopyRights` for a MacExplorer-defined right (created with `AuthorizationRightSet`, `kAuthorizationRuleAuthenticateAsAdmin`, with a short timeout). Operations are a small, audited, allow-listed set: copy/move/delete/rename/mkdir/chown/chmod/ACL/unlock flags in protected locations, `diskutil` subcommands needing root, `sharing`, `mdutil`, `mount_apfs -s`. No generic "run shell command". Include version negotiation and an uninstall path (`unregister()`).
- **Design:** The first elevated action explains "MacExplorer needs a helper to make changes that require administrator rights" with a button to System Settings.
- **Feasibility:** full
- **Priority:** P1

#### DEV-205 — Preferred external apps
- **Windows:** Not applicable (associations cover it).
- **Shortcut:** none
- **Mac:** Settings for the Terminal app (DEV-128), image editor (DEV-150), archive tool fallback, text editor ("Edit" verb), and diff tool (for Git), each stored as a bundle identifier and resolved with `NSWorkspace.urlForApplication(withBundleIdentifier:)`.
- **Design:** Settings ▸ Integrations.
- **Feasibility:** full
- **Priority:** P2

#### DEV-206 — Disk space analysis
- **Windows:** Explorer has none. Settings ▸ System ▸ Storage shows categories only; users install tools such as WinDirStat, TreeSize or SquirrelDisk (a sunburst chart next to a sorted list).
- **Shortcut:** none
- **Mac:** `getattrlistbulk` with `ATTR_FILE_ALLOCSIZE`, link count and file identity; hard links counted once; no crossing of mount points (`ATTR_DIR_MOUNTSTATUS`); dataless files are never materialized. Clones share blocks (`ATTR_CMNEXT_PRIVATESIZE` tells what a removal frees).
- **Design:** A page in the tab, started only by the user, with the chart, the sorted list and the normal file commands.
- **Feasibility:** full
- **Priority:** P2

#### DEV-207 — Largest files
- **Windows:** Settings ▸ System ▸ Storage ▸ Cleanup recommendations lists large files; Explorer offers the search `size:gigantic`.
- **Shortcut:** none
- **Mac:** The result of DEV-206, without a second scan.
- **Design:** A flat list on the page of DEV-206.
- **Feasibility:** full
- **Priority:** P2

#### DEV-208 — Find duplicates
- **Windows:** Not in Explorer; third-party tools.
- **Shortcut:** none
- **Mac:** Group by size, then by a digest of samples, then by the SHA-256 digest of the contents (CryptoKit). Hard links to one file are not duplicates; dataless files are not opened.
- **Design:** The third list on the page of DEV-206; the search starts when the list is opened.
- **Feasibility:** full
- **Priority:** P2

#### DEV-209 — Remove duplicates safely
- **Windows:** Not in Explorer.
- **Shortcut:** none
- **Mac:** The app's own Trash operation with undo.
- **Design:** Check boxes separate from the selection, a suggestion that keeps one file of every group, the Trash only.
- **Feasibility:** full
- **Priority:** P2

#### DEV-210 — Free up space after uploading
- **Windows:** OneDrive and Storage Sense free files that were not opened for a number of days; nothing is tied to the upload.
- **Shortcut:** none
- **Mac:** `evictUbiquitousItem(at:)` after macOS reports the upload; a persistent queue, because an upload can take longer than the app runs.
- **Design:** A choice per cloud in Settings ▸ Files ▸ Cloud, off by default.
- **Feasibility:** partial (eviction depends on the provider)
- **Priority:** P1

#### DEV-211 — Conditions for freeing a cloud file
- **Windows:** OneDrive refuses files that are not in sync.
- **Shortcut:** none
- **Mac:** Ubiquitous item resource keys, `SF_DATALESS`, the pin attribute, `proc_pidinfo` for open files. Codes of `NSFileProviderError` tell refusals apart.
- **Design:** Everything unknown counts as "not uploaded"; look again after freeing.
- **Feasibility:** full
- **Priority:** P0

#### DEV-212 — Free Up Space in a whole cloud
- **Windows:** "Free up space" on the OneDrive root frees everything without a preview.
- **Shortcut:** none
- **Mac:** A walk with the policy "do not materialize" that does not enter cloud-only folders.
- **Design:** A sheet that counts first, says what stays and why, and sums up honestly.
- **Feasibility:** full
- **Priority:** P1

#### DEV-213 — Cloud-only items explained, known providers
- **Windows:** The details pane shows "Available when online".
- **Shortcut:** none
- **Mac:** Folder names in `~/Library/CloudStorage` and bundle identifiers of the desktop apps of Nextcloud, Proton Drive, Synology Drive and Egnyte are published by the providers or by package managers. For ownCloud, Tresorit, MEGA, pCloud, Sync, Seafile, kDrive, OpenCloud and Mountain Duck no reliable source for both was found, so they stay under the name of their folder.
- **Design:** One sentence below the name.
- **Feasibility:** full
- **Priority:** P2

---

### Cross-cutting implementation notes

1. **Process runner.** Many features shell out to `diskutil`, `hdiutil`, `smbutil`, `tmutil`, `drutil`, `mdutil`, `spctl`, `git`, `lsof`, `ditto`, `zip`. Build one `ProcessRunner` actor: absolute tool paths only, argument arrays (never a shell string), secrets only via stdin, `-plist` output where available, timeouts, cancellation (`terminate()` then SIGKILL), UTF-8 decoding, and structured errors. Tools confirmed present on the macOS 27 dev machine: ditto, hdiutil, diskutil, drutil, tmutil, smbutil, mount_smbfs, mount_webdav, mount_nfs, mount_ftp, xattr, chflags, fdesetup, spctl, codesign, mdls, lsof, zip, unzip. `mount_afp` is absent (AFP removed in macOS 27).
2. **Dataless-file policy.** Every background worker thread must set `IOPOL_MATERIALIZE_DATALESS_FILES_OFF` (DEV-067).
3. **Volume change hygiene.** A central `VolumeMonitor` owns DiskArbitration and NSWorkspace notifications and tells watchers, previews, Git and thumbnail services to release a volume before it unmounts (DEV-014).
4. **Unique-name generator.** Shared by compress (DEV-086), extract (DEV-083), alias creation (DEV-173), AI outputs (DEV-132/134) and disk-image creation (DEV-039), following the Windows patterns decided in the core plan ("Name (2).zip").
5. **Info.plist checklist.** Document types (DEV-191), NSServices (DEV-194), URL scheme (DEV-195), usage strings (DEV-200), NSBonjourServices (DEV-042), LSMinimumSystemVersion 26.0, and the helper daemon plist (DEV-204).
6. **Testing hooks.** Use `hdiutil create`/`attach` with small FAT32, ExFAT, APFS and HFS+ images to test drive features (capacity, rename limits, eject, format on an image, read-only ISO) in CI without hardware; use `bsdtar` and `ditto` as oracles for archive tests; use a local SMB share (File Sharing to localhost with `kNetFSAllowLoopbackKey`) for network tests; use a temporary directory for trash tests with injected trash locations (the real trash needs FDA).

### Items to verify on live systems before sign-off

- Windows 11 25H2: exact Create Archive wizard compression-level range and defaults; the default TAR flavour; the Recycle Bin default sort; the full This PC Details column list; the AI actions settings path; whether removable drives still appear as separate top-level navigation-pane nodes; typed localized folder names in the address bar; the slide-show timings; the "open more than 15 items" prompt.
- macOS 26: `diskutil image` availability (it is present on 27); the `NSFileProviderDomainUsageDescription` key; the Apple Event that AppKit sends to an `NSFileViewer` app; whether `setDefaultApplication(toOpen: .folder)` prompts; `open -R` with `NSFileViewer`; the Time Machine snapshot auto-mount path; System Settings deep-link URLs; the pin xattr on third-party File Provider domains; the per-file `com.apple.LaunchServices.OpenWith` format; the fixed-VHD raw attach trick; `NSSharingServicePicker` collaboration options for iCloud items.

### Sources

- Microsoft Support — Save disk space with OneDrive Files On-Demand for Windows: https://support.microsoft.com/en-us/onedrive/save-disk-space-with-onedrive-files-on-demand-for-windows
- Microsoft Support — Zip and unzip files: https://support.microsoft.com/en-us/windows/zip-and-unzip-files-8d28fa72-f2f9-712f-67df-f80cf89fd4e5
- Microsoft Support — Map a network drive in Windows: https://support.microsoft.com/en-us/windows/map-a-network-drive-in-windows-29ce55d1-34e3-a7e2-4801-131475f9557d
- Windows Insider Blog — Improving File Explorer & Context Menu (Aug 17, 2026): https://blogs.windows.com/windows-insider/2026/08/17/improving-file-explorer-context-menu-faster-simpler-and-more-customizable/
- Microsoft Docs (GitHub) — File Explorer version control integration: https://github.com/MicrosoftDocs/windows-dev-docs/blob/docs/hub/advanced-settings/fe-version-control.md
- DeepWiki — WindowsAdvancedSettings File Explorer Git integration (status labels): https://deepwiki.com/microsoft/WindowsAdvancedSettings/4.2-file-explorer-git-integration
- The Old New Thing — Default size of the Recycle Bin: https://devblogs.microsoft.com/oldnewthing/20140701-00/?p=603
- Microsoft Q&A — The Folders group is removed from This PC: https://learn.microsoft.com/en-us/answers/questions/4283736/the-folders-group-is-removed-from-this-pc-after-th
- Pureinfotech — Create ZIP, TAR and 7z archives on Windows 11: https://pureinfotech.com/windows-11-create-7-zip-tar-archive-files/
- Pureinfotech — Windows 11 can extract RAR and 7-Zip: https://pureinfotech.com/window-11-extract-rar-7zip-archival-formats/
- Tom's Hardware — Windows 11 adds support for 11 archive formats: https://www.tomshardware.com/news/windows-11-adds-support-for-11-additional-archive-formats
- TweakNow — Windows 11 24H2 archive support and limitations: https://www.tweaknow.com/RegTweakNativeArchive.php
- GeekChamp — Create 7z and TAR files with File Explorer: https://geekchamp.com/how-to-create-7z-and-tar-files-with-file-explorer-on-windows-11/
- Winaero — TAR and 7z archive creation in Windows 11: https://winaero.com/enable-tar-7z-archive-file-explorer/
- Eleven Forum — Use AI Actions in File Explorer: https://www.elevenforum.com/t/use-ai-actions-in-file-explorer-in-windows-11.36288/
- BleepingComputer — Microsoft testing new AI features in File Explorer: https://www.bleepingcomputer.com/news/microsoft/microsoft-testing-new-ai-features-in-windows-11-file-explorer/
- Windows Experience Blog — New experiences rolling out for Windows 11 (Oct 2025): https://blogs.windows.com/windowsexperience/2025/10/16/new-experiences-currently-rolling-out-for-windows-11/
- Windows Latest — Drag Tray / Drop Tray: https://www.windowslatest.com/2026/04/23/microsoft-just-made-windows-11s-drag-tray-for-sharing-files-less-annoying-and-it-actually-works-now/
- Windows Latest — Android photos in File Explorer: https://www.windowslatest.com/2025/12/20/microsoft-wants-you-to-use-windows-11-file-explorer-for-viewing-android-phones-photos-not-phone-link-app-no-iphone-support-for-now/
- Eleven Forum — Map Network Drive in Windows 11: https://www.elevenforum.com/t/map-network-drive-in-windows-11.4796/
- Digital Citizen — Map network drives and add FTP locations in Windows 11: https://www.digitalcitizen.life/map-network-drives-ftp-locations-windows-11/
- Eleven Forum — Enable or disable "Show extracted files when complete": https://www.elevenforum.com/t/enable-or-disable-show-extracted-files-when-complete-from-zip-in-windows-11.11730/
- NinjaOne — Show or hide empty drives in Windows 11: https://www.ninjaone.com/blog/how-to-show-or-hide-empty-drives-in-windows-11/
- Microsoft Q&A — Accessing WSL from File Explorer: https://learn.microsoft.com/en-us/answers/questions/4295450/accessing-windows-subsystem-for-linux-from-the-fil
- Apple Developer — ubiquitousItemDownloadingStatusKey: https://developer.apple.com/documentation/foundation/nsurlubiquitousitemdownloadingstatuskey
- Apple Developer — evictUbiquitousItem(at:): https://developer.apple.com/documentation/foundation/filemanager/evictubiquitousitem(at:)
- Apple Developer — setDefaultApplication(at:toOpen:completion:): https://developer.apple.com/documentation/appkit/nsworkspace/setdefaultapplication(at:toopen:completion:)
- Apple Developer — selectFile(_:inFileViewerRootedAtPath:): https://developer.apple.com/documentation/appkit/nsworkspace/selectfile(_:infileviewerrootedatpath:)?language=objc
- Apple Developer Forums — trashItem, recycle, but no put back: https://developer.apple.com/forums/thread/773997
- Apple Developer — What's new in the Foundation Models framework (WWDC26): https://developer.apple.com/videos/play/wwdc2026/241/
- Apple Developer — Meet the Foundation Models framework (WWDC25): https://developer.apple.com/videos/play/wwdc2025/286/
- Apple Developer — TN3193 Managing the on-device foundation model's context window: https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window
- Eclectic Light Co. — Pinning iCloud Drive in Sequoia: https://eclecticlight.co/2024/10/02/pinning-icloud-drive-in-sequoia-is-bizarre-and-an-update-to-cirrus/
- Eclectic Light Co. — Sequoia introduces pinning to iCloud Drive: https://eclecticlight.co/2024/09/16/sequoia-introduces-pinning-to-icloud-drive/
- GitHub — icanhasjonas/icloud-tools (download/evict/pin APIs): https://github.com/icanhasjonas/icloud-tools
- GitHub — vdavid/cmdr issue 271 (folder handler registration): https://github.com/vdavid/cmdr/issues/271
- Tweaking4All — Make ForkLift the default file manager (NSFileViewer): https://www.tweaking4all.com/forum/macos-x-software/macos-make-forklift-the-default-file-manager-eg-replace-finder/
- Mozilla Bugzilla 432280 — Firefox doesn't respect NSFileViewer: https://bugzilla.mozilla.org/show_bug.cgi?id=432280
- GitHub — ds-store-parser (ptbL/ptbN put-back records): https://github.com/jonathanlooi/ds-store-parser
- Eclectic Light Co. — AFP is being removed: https://eclecticlight.co/2025/05/15/check-your-network-backups-and-shares-as-afp-is-being-removed/
- DEV Community — What macOS dropping the AFP client means: https://dev.to/mitakadigital/smb-is-mandatory-now-what-macos-dropping-the-afp-client-means-for-storage-engineers-46p0
- SS64 — drutil and hdiutil: https://ss64.com/mac/drutil.html and https://ss64.com/mac/hdiutil.html
- Apple Community — CD/DVD burning broken under macOS Sequoia: https://discussions.apple.com/thread/255833454
- Apple Developer (archive) — Image Capture overview: https://developer.apple.com/library/archive/documentation/Carbon/Conceptual/ImageCaptureServicesProgrammingGuide/02Overview/02Overview.html
- Local verification on the development Mac (macOS 27.0, Xcode SDK 26.5): `bsdtar --version`, archive creation tests (7z LZMA2, ZIP AES-256/ZipCrypto, tar variants, zstd via external binary), the bsdtar passphrase loop, `ditto` `__MACOSX` output, `hdiutil attach` deprecation warning, `diskutil image`, `diskutil listFilesystems`, `diskutil apfs unlockVolume/encryptVolume` options, `smbutil view` options, `/System/Library/Filesystems` contents, `~/.Trash` TCC denial, Finder helper apps (AirDrop.app), SDK headers for NetFS keys, NSURL ubiquitous and volume keys, macOS 26 sync-control APIs, `SF_DATALESS`/`IOPOL_*` constants, FoundationModels `contextSize`/`tokenCount` (macOS 26.4), Vision request availability, ImageCaptureCore authorization APIs being iOS-only.
