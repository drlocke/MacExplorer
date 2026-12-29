# Features: File Explorer on the Mac

MacExplorer is built from a feature-by-feature specification of File Explorer in Windows 11.
Every function of File Explorer has an ID there, for example NAV-070 for Back or OPS-001 for
Copy. This page gives the overview: how many features each area has, which Windows features
don't apply on the Mac and what to use instead. One page per area lists every feature with what
MacExplorer does. Use them to check whether a File Explorer habit works in MacExplorer.

Tip: open the page of an area and search it (⌘F, ⌘ Command-F, in your browser) for the
Windows name of a feature, such as "Recycle Bin", "Map network drive" or "Ctrl+Shift+N".

## How to read the tables

| Status | Meaning |
|---|---|
| **Full** | Specified to work as in File Explorer, with Mac conventions where the Mac has its own (⌘ instead of Ctrl, Trash instead of Recycle Bin). |
| **Partial** | Available with a limitation; the last column says which. |
| **Not applicable** | Windows-only. The last column explains why and names the closest Mac alternative. |

- **Feature** is the name of the feature in the specification. Most are File Explorer
  features; IDs with a G (such as NAV-G001 or MAC-G070) are additions that a Mac file manager
  needs, for example for Finder tags, Spotlight or VoiceOver.
- **In MacExplorer** shows where you find the feature: the menu items and default shortcuts
  (Windows preset) come straight from the app's command catalog. Features without a menu
  command have a short description instead. For the Finder-compatible shortcuts see
  [Keyboard shortcuts](KEYBOARD_SHORTCUTS.md), and for step-by-step instructions the
  [User Guide](USER_GUIDE.md).
- The status describes the specification of version 1.0. The acceptance run that checks every
  feature in the finished app has not been recorded yet (see the
  [read me](../README.md#project-status)).

## Windows habits without a Mac counterpart

The most common File Explorer habits that the Mac handles differently. The full list is in
[Not applicable on the Mac](#not-applicable-on-the-mac) below.

| In Windows | On the Mac | Details |
|---|---|---|
| F10 to move to the menu bar | ⌃F2 (⌃ Control-F2; fn-⌃F2 on a laptop keyboard) moves to the menu bar; Help ▸ Search finds and runs any menu command | [CMD-350](features/commands-and-keyboard.md#cmd-350) |
| Win+E opens File Explorer | ⌥⌘E (⌥ Option-⌘ Command-E) opens a MacExplorer window from any app while MacExplorer is running (change or turn it off in MacExplorer ▸ Settings… ▸ General ▸ Global shortcuts) | [MENUS-G18](features/commands-and-keyboard.md#menus-g18) |
| Win+X menu | The MacExplorer Dock icon and its menu (New Window, New Tab, pinned and frequent folders) | [CMD-433](features/commands-and-keyboard.md#cmd-433) |
| Win+V clipboard history | The clipboard history of macOS (Spotlight) and Edit ▸ Show Clipboard | [CMD-437](features/commands-and-keyboard.md#cmd-437) |
| PrtScn, Win+Shift+S | ⇧⌘3, ⇧⌘4 and ⇧⌘5 (the macOS Screenshot app) | [CMD-354](features/commands-and-keyboard.md#cmd-354) |
| Alt plus an underlined letter in dialogs | ↩ Return for the default button, ⎋ Escape or ⌘. for Cancel, and the ⌘-letter keys that a dialog shows | [CMD-454](features/commands-and-keyboard.md#cmd-454) |
| The ribbon and its KeyTips | The command bar, the menu bar and Help ▸ Search; Help ▸ Coming from Windows maps the ribbon to the menus | [CMD-175](features/commands-and-keyboard.md#cmd-175), [CMD-049](features/commands-and-keyboard.md#cmd-049) |
| Press and hold on a touch screen | Two-finger click or tap on the trackpad, ⌃-click, or ⇧⌘M for the context menu | [CMD-418](features/commands-and-keyboard.md#cmd-418) |
| Typing "Control Panel" or `control` into the address bar | Opens System Settings; `shell:PrintersFolder` opens Printers & Scanners, `shell:ProgramFiles` the Applications folder | [NAV-170](features/navigation.md#nav-170) |
| The File Explorer address bar in the Open and Save dialogs of other apps | Those dialogs belong to macOS; press ⇧⌘G in them to type a path | [NAV-172](features/navigation.md#nav-172) |
| Encrypt contents (EFS) | FileVault encrypts the whole disk; for a single folder use an encrypted disk image (Properties ▸ General ▸ Advanced… ▸ Create Encrypted Disk Image…) or a password-protected ZIP | [DEV-167](features/drives-network-and-cloud.md#dev-167) |
| Optimize and defragment drives | Not needed on the Mac; Tools ▸ Drive ▸ Check for Errors… runs First Aid | [DEV-020](features/drives-network-and-cloud.md#dev-020) |
| Offline Files and Sync Center | Tools ▸ Cloud Files ▸ Always Keep on This Device for cloud folders | [DEV-058](features/drives-network-and-cloud.md#dev-058) |
| The Linux (WSL) node | The system root folder "/" in the navigation pane (Settings ▸ Navigation: *Show the system root folder (/)*) | [PANE-010](features/panes-and-properties.md#pane-010) |
| Pin to Start | File ▸ Pin to Quick Access, or Tools ▸ Add to Dock | [DEV-151](features/drives-network-and-cloud.md#dev-151) |
| A phone in the navigation pane | File ▸ Import from iPhone or iPad | [NAV-171](features/navigation.md#nav-171) |
| Automatic updates | MacExplorer ▸ Check for Updates…; once you allow it, a daily check that installs a new version after you confirm it (with Homebrew for a Homebrew installation) | [MAC-G070](features/mac-integration.md#mac-g070) |

## Known differences

- **Invert Colors** ([A11Y-G094](features/accessibility-and-performance.md#a11y-g094),
  partially applicable). macOS Invert Colors is a filter over the whole display, and no app can
  exempt its views from it, so MacExplorer has no "Keep photos in original colors" option. The
  Mac alternative is Dark Mode, which MacExplorer fully supports; in Dark Mode, thumbnails and
  previews keep their original colors (they are never tinted).
- **Accents in search.** In locations that Spotlight indexes, MacExplorer uses Spotlight, which
  ignores most accents (é, è, ç, ñ, ï, ë, ø, and ß as "ss") but treats ä, ö, ü and å as letters of
  their own. There, "grün" finds "Grün" and "Grun", but "grun" does not find "Grün.txt". Where
  MacExplorer searches the files itself (locations without a Spotlight index), "grun" finds
  "Grün.txt" too.
- **Old Finder labels.** Searching by tag color also finds files that only carry a color label
  from old versions of macOS.
- **Manage Collection** ([PANE-059](features/panes-and-properties.md#pane-059)). The
  specification describes a Manage Collection sheet. In MacExplorer 1.0, **View ▸ Collection ▸
  Manage Collection…** opens **Settings ▸ Navigation ▸ Gallery**, where the **Manage
  Collection…** button opens the list of collection folders.

## How this page is made

The rest of this page and the [area pages](#areas) are generated by `make docs` from the
feature specification of the project; the menu items and shortcuts come from the app's command
catalog, and the setting names from the Settings window.

<!-- BEGIN GENERATED CONTENT: `make docs` (scripts/render-docs.sh) replaces everything below this line. Edit the text above it. -->

## Areas

Each area has a page with every feature of that area.

| Area | Features | Full | Partial | Not applicable (Mac alternative) |
|---|---|---|---|---|
| [Navigation, address bar and history](features/navigation.md) | 110 | 94 | 13 | 3 |
| [Tabs, windows and session](features/tabs-and-windows.md) | 78 | 71 | 6 | 1 |
| [Views, layouts, columns, sorting, grouping, filtering, selection and visual states](features/views.md) | 171 | 159 | 8 | 4 |
| [File operations, clipboard, drag and drop, rename, delete, new items, undo](features/file-operations.md) | 150 | 130 | 18 | 2 |
| [Navigation pane, Home, Gallery, details pane, preview pane, status bar, Properties](features/panes-and-properties.md) | 156 | 121 | 25 | 10 |
| [Search and filtering](features/search.md) | 123 | 93 | 28 | 2 |
| [Command surfaces: command bar, ribbon mapping, context menus, Send To, Open With, keyboard](features/commands-and-keyboard.md) | 98 | 76 | 9 | 13 |
| [Drives, devices, network, cloud, archives, Trash, libraries, special folders and integrations](features/drives-network-and-cloud.md) | 210 | 147 | 53 | 10 |
| [Mac-specific must-haves of a Finder replacement](features/mac-integration.md) | 52 | 42 | 10 | 0 |
| [Accessibility, keyboard-only use, performance and robustness](features/accessibility-and-performance.md) | 76 | 69 | 7 | 0 |
| [Comparing folders and files](features/comparing.md) | 13 | 13 | 0 | 0 |
| [Automatic rules](features/automatic-rules.md) | 14 | 13 | 1 | 0 |
| [Finding commands and folders](features/finding-commands-and-folders.md) | 7 | 7 | 0 | 0 |
| [Servers](features/servers.md) | 11 | 9 | 2 | 0 |
| **All areas** | **1,269** | **1,044** | **180** | **45** |

The counts include 22 engineering and quality items (tests, audits, performance budgets), which each page lists in a table of its own. Another 369 entries of the specification only point to a feature that is specified in another place, mostly the Windows 10 ribbon commands; each page lists them in one line at its end, with a link to the feature that covers them.

## Not applicable on the Mac

These Windows features have nothing MacExplorer could provide on the Mac. Each one says why, and what to use instead.

### Navigation, address bar and history

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [NAV-170](features/navigation.md#nav-170) | Control Panel and other Windows-only virtual folders | macOS has no browsable Control Panel, Programs and Features, Network Connections, Printers, God Mode or Homegroup folders. The closest Mac alternative is used instead: "Control Panel", `control` and `shell:ControlPanelFolder` open System Settings (`x-apple.systempreferences:`); "Printers" and `shell:PrintersFolder` … |
| [NAV-171](features/navigation.md#nav-171) | "Mobile device" start location | There is no public API for browsing iPhone or Android storage: Finder's iPhone integration uses private frameworks, and Android needs MTP. *Settings ▸ General ▸ Open MacExplorer to* therefore has no mobile-device option. |
| [NAV-172](features/navigation.md#nav-172) | Explorer address bar inside common file dialogs | The Open and Save panels of other apps (`NSOpenPanel`, `NSSavePanel`) are system-owned, run out of process and cannot be replaced. Closest Mac alternatives: those panels offer ⇧⌘G Go to Folder, and MacExplorer's own pickers reuse the `AddressBar` component with breadcrumb, edit mode and AutoSuggest: the Move To/Copy … |

### Tabs, windows and session

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [TAB-057](features/tabs-and-windows.md#tab-057) | Launch folder windows in a separate process | No setting and no "Open new window in new process" command exist. Closest Mac alternative: none needed. |

### Views, layouts, columns, sorting, grouping, filtering, selection and visual states

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [VIEW-015](features/views.md#view-015) | Auto arrange / Align icons to grid | Folder views are always auto-arranged in sort order, as Windows folder windows have been since Windows 7; free icon positioning does not exist. Windows' "Auto arrange icons" / "Align icons to grid" exist only on the Windows desktop. |
| [VIEW-101](features/views.md#view-101) | Always show menus | The macOS menu bar is always present, so there is nothing to show permanently. |
| [VIEW-118](features/views.md#view-118) | Show sync provider notifications | The Windows option controls advertising banners of sync providers inside Explorer. MacExplorer never shows promotions; iCloud and File Provider errors are always shown inline where they occur. |
| [VIEW-120](features/views.md#view-120) | Use Sharing Wizard (Recommended) | macOS has no sharing wizard; file sharing is configured in System Settings ▸ General ▸ Sharing and permissions in Properties ▸ Security. |

### File operations, clipboard, drag and drop, rename, delete, new items, undo

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [OPS-030](features/file-operations.md#ops-030) | Drag onto another window / taskbar button | Windows brings a window forward when a drag hovers its taskbar button; on macOS the system provides Mission Control during a drag, Exposé and Dock icons. Closest Mac alternative: drop onto the MacExplorer Dock icon — dropped folders open in new tabs of the front window, dropped files are revealed (their folder opens … |
| [OPS-055](features/file-operations.md#ops-055) | Encryption loss warning | Windows warns "Confirm Encryption Loss" when EFS-encrypted files go to a destination without EFS; macOS has no per-file encryption (FileVault and APFS encryption are per volume). No warning is shown in 1.0. |

### Navigation pane, Home, Gallery, details pane, preview pane, status bar, Properties

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [PANE-010](features/panes-and-properties.md#pane-010) | Linux node (WSL) | There is no WSL on macOS. Closest alternative: the optional root **"/"** ("Macintosh HD" system root) for Unix-level browsing, off by default; VM/container shares (UTM, OrbStack, Docker) appear as ordinary volumes or network shares when mounted. |
| [PANE-068](features/panes-and-properties.md#pane-068) | Gallery in system file dialogs | Third-party apps cannot add locations to the system `NSOpenPanel`/`NSSavePanel` of other apps. Closest alternative: the Photos (Media) section that the system panels already show, and the Gallery inside MacExplorer itself. |
| [PANE-117](features/panes-and-properties.md#pane-117) | Advanced Attributes: encrypt contents (EFS) | macOS has no per-file encryption (FileVault encrypts whole volumes). The check box is disabled with "Encryption is managed per disk on macOS. This disk is encrypted: Yes" (or No). |
| [PANE-125](features/panes-and-properties.md#pane-125) | Advanced Security: Auditing | macOS has no per-object audit entries (SACLs); OpenBSM auditing is deprecated system-wide. The Auditing tab is omitted. |
| [PANE-133](features/panes-and-properties.md#pane-133) | Compatibility tab | Windows compatibility modes, DPI overrides and "Run as administrator" have no macOS equivalent. Closest alternative: the app's architectures and the Rosetta hint in the General tab's More Info group. |
| [PANE-141](features/panes-and-properties.md#pane-141) | Location tab of known folders | macOS does not support relocating Desktop, Documents, Downloads and the other standard folders (TCC and iCloud Desktop & Documents depend on the fixed paths). Closest alternative: a read-only row "iCloud Desktop & Documents: On/Off" in the General tab of these folders with a link to iCloud settings. |
| [PANE-148](features/panes-and-properties.md#pane-148) | Tools: optimize and defragment | APFS on SSDs needs no defragmentation and TRIM is automatic. Closest alternative: an informational row "macOS optimizes drives automatically." with the media type (SSD/HDD) and "TRIM support: Yes/No". |
| [PANE-150](features/panes-and-properties.md#pane-150) | Quota tab | macOS has no per-user disk quotas on APFS. Closest alternative: when an APFS volume has a quota or reserve, the General tab shows a read-only row "Volume quota: … · Reserve: …". |
| [PANE-151](features/panes-and-properties.md#pane-151) | ReadyBoost tab | macOS has no ReadyBoost equivalent; no alternative is offered (memory management is automatic). The tab is omitted. |
| [PANE-157](features/panes-and-properties.md#pane-157) | Run as administrator (shortcut) | macOS has no per-alias elevation and GUI apps are not launched as root. Closest alternative: none; administrator actions are requested per operation through the system authentication dialog. |

### Search and filtering

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [SRCH-019](features/search.md#srch-019) | Search in system file dialogs | Open/Save panels of other apps are Apple's (`NSOpenPanel`/`NSSavePanel`) and cannot be extended by a third-party app; they keep Finder's search. |
| [SRCH-098](features/search.md#srch-098) | Stack by (Windows Vista/7) | Stacks were removed after Windows 7; no stack view mode exists. The closest alternatives are Group By and, in libraries, Arrange By. |

### Command surfaces: command bar, ribbon mapping, context menus, Send To, Open With, keyboard

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [CMD-175](features/commands-and-keyboard.md#cmd-175) | Optional "Ribbon panel" UI and the ribbon-to-menu mapping | Mac alternatives: the command bar (Windows 11 layout), the menu bar and Help ▸ Search. |
| [CMD-047](features/commands-and-keyboard.md#cmd-047) | Ribbon minimize/expand, "Show the ribbon", Ctrl+F1 | There is no ribbon to minimize; Ctrl+F1 is not mapped. Closest Mac alternative: *View ▸ Hide Command Bar* (`⌥⌘T`) to reclaim the space. |
| [CMD-049](features/commands-and-keyboard.md#cmd-049) | KeyTips (Alt navigation of the ribbon) | No KeyTips and no Alt access-key badges (ribbon, Windows 11 command bar or context menu). The replacements: the system search field of the Help menu finds and runs every command (all commands are in the menu bar), menu type-select (typing the first letters of an item), and Full Keyboard Access / Keyboard navigation … |
| [CMD-105](features/commands-and-keyboard.md#cmd-105) | Share › Send › Fax | No Fax command (macOS removed fax support); no Send To entry either. Closest Mac alternative: Send To ▸ Mail Recipient or Print…. |
| [CMD-418](features/commands-and-keyboard.md#cmd-418) | Touch: long-press / press-and-hold = right-click | Macs have no touchscreen; there is no long-press gesture. Closest Mac alternatives: two-finger click or tap on the trackpad, `⌃`-click, and `⇧⌘M`. |
| [CMD-217](features/commands-and-keyboard.md#cmd-217) | Send to › Fax recipient | No Fax entry in Send To. Closest Mac alternative: Mail Recipient. |
| [CMD-350](features/commands-and-keyboard.md#cmd-350) | Menu bar focus | Windows F10 activates the app's menu bar. MacExplorer binds no key for it: macOS provides menu-bar focus through the system shortcut `⌃F2` (fn-`⌃F2`), which is reserved, and the Help menu search reaches every command. Mac alternative: `⌃F2` and Help ▸ Search. |
| [CMD-354](features/commands-and-keyboard.md#cmd-354) | Screenshot | PrtScn has no in-app meaning; macOS screenshots use `⇧⌘3`, `⇧⌘4`, `⇧⌘5` (system), which MacExplorer never binds. Mac alternative: `⇧⌘3`/`⇧⌘4`/`⇧⌘5`. |
| [CMD-433](features/commands-and-keyboard.md#cmd-433) | Win+X Quick Link menu › File Explorer | The Windows power-user menu is a shell feature without a macOS counterpart. Closest Mac alternative: the Dock icon and its Dock menu (New Window, New Tab, Pinned/Frequent Folders), or the global shortcut `⌥⌘E`. |
| [CMD-437](features/commands-and-keyboard.md#cmd-437) | Win+V (clipboard history) | MacExplorer offers no clipboard history of its own. Closest Mac alternative: the system clipboard history of macOS 26 (Spotlight) and Edit ▸ Show Clipboard. |
| [CMD-440](features/commands-and-keyboard.md#cmd-440) | Win+Ctrl+F | "Search for PCs" in an Active Directory domain has no macOS counterpart in a file manager. Closest Mac alternative: Go ▸ Network (`⇧⌘K`) and Connect to Server… (`⌘K`). |
| [CMD-442](features/commands-and-keyboard.md#cmd-442) | Win+PrtScn / Win+Shift+S | Screenshot capture stays with macOS (`⇧⌘3`, `⇧⌘5`); MacExplorer binds none of these chords. Closest Mac alternative: the macOS Screenshot app; its save location (`com.apple.screencapture` `location`, default Desktop) is an ordinary folder. |
| [CMD-454](features/commands-and-keyboard.md#cmd-454) | Alt+underlined letter | Mac dialogs have no underlined mnemonics and none are drawn. The Mac equivalents apply: `↩` = default button, `⎋` and `⌘.` = Cancel, and the explicit `⌘`-letter equivalents that individual dialogs define. Mac alternative: default/cancel buttons and dialog `⌘`-letter keys. |

### Drives, devices, network, cloud, archives, Trash, libraries, special folders and integrations

| ID | Windows feature | Why, and the Mac alternative |
|---|---|---|
| [DEV-020](features/drives-network-and-cloud.md#dev-020) | Optimize and defragment drive | APFS on SSDs issues TRIM automatically and HFS+ defragments small files on the fly; `trimforce` needs root and a reboot. Mac alternative: none needed (the system maintains the disk); First Aid through Check for Errors… for health. |
| [DEV-032](features/drives-network-and-cloud.md#dev-032) | Phone Link wireless phone node | macOS has no public API for wireless phone file systems; iPhone Mirroring has no API. Mac alternative: AirDrop and the PTP device node. |
| [DEV-058](features/drives-network-and-cloud.md#dev-058) | Offline Files and Sync Center | macOS has no client-side cache for SMB shares. Mac alternative: cloud folders with Always Keep on This Device. |
| [DEV-059](features/drives-network-and-cloud.md#dev-059) | HomeGroup | Removed from Windows 10 1803; nothing to map. Mac alternative: File Sharing and AirDrop. |
| [DEV-076](features/drives-network-and-cloud.md#dev-076) | OneDrive Personal Vault | OneDrive-specific feature without a macOS counterpart. Mac alternative: an encrypted disk image or a password-protected ZIP. |
| [DEV-077](features/drives-network-and-cloud.md#dev-077) | Storage Sense dehydration schedule | "Optimize Mac Storage" evicts automatically when space is low; there is no schedule API. Mac alternatives: Free Up Space, freeing after the upload, the rule "Keep cloud folders lean" and System Settings ▸ General ▸ Storage. |
| [DEV-119](features/drives-network-and-cloud.md#dev-119) | Known-folder Location tab | The Location tab is omitted from Properties of Desktop, Documents etc. Reason: macOS has no supported relocation of the home special folders. Mac alternative: iCloud "Desktop & Documents Folders"; Windows' [Find Target…] corresponds to *Show in Finder*/reveal. |
| [DEV-151](features/drives-network-and-cloud.md#dev-151) | Pin to Start | macOS has no Start menu and no public API to add items to the Dock. Mac alternatives: Pin to Quick access and "Add to Dock". |
| [DEV-165](features/drives-network-and-cloud.md#dev-165) | System and Archive attributes | macOS has no user-visible System or Archive attribute; `SF_*` flags are root-only and used by SIP, and DOS attributes of FAT/SMB files are not exposed by public API (smbfs maps Hidden to `UF_HIDDEN` only). Mac alternative: Hidden and Locked; SIP protection is reported by [DEV-161](features/drives-network-and-cloud.md#dev-161). |
| [DEV-167](features/drives-network-and-cloud.md#dev-167) | Encrypt attribute (EFS) | macOS encrypts whole volumes (FileVault/APFS), not single files. Mac alternatives: encrypted disk image, password-protected ZIP, volume encryption. |
