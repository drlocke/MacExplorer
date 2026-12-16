# MacExplorer, macOS and Finder

[User Guide](../USER_GUIDE.md) › MacExplorer, macOS and Finder

MacExplorer can take over most of Finder's daily work: folder windows, "Show in Finder" requests from other apps, cut and paste. Some parts of macOS always stay with Finder. The first part of this chapter explains what moves, what stays and how to go back. The second part maps Windows habits to MacExplorer and the Mac.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⇥ Tab. Shortcuts are those of the default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Using MacExplorer instead of Finder](#using-macexplorer-instead-of-finder)
  - [Finder keeps running](#finder-keeps-running)
  - [Making MacExplorer the default file manager](#making-macexplorer-the-default-file-manager)
  - [What moves to MacExplorer](#what-moves-to-macexplorer)
  - [What stays with Finder](#what-stays-with-finder)
  - [Going back to Finder](#going-back-to-finder)
  - [Living with both](#living-with-both)
- [Coming from Windows](#coming-from-windows)
  - [Concepts that differ](#concepts-that-differ)
  - [Mouse and keyboard habits](#mouse-and-keyboard-habits)
  - [Search options from Windows 7](#search-options-from-windows-7)
  - [Where things are named differently](#where-things-are-named-differently)

## Using MacExplorer instead of Finder

### Finder keeps running

Finder is part of macOS and can't be replaced completely. MacExplorer never quits Finder and never changes Finder's settings. Finder keeps drawing the desktop, keeps its Dock icon and keeps working whenever you need it. **File ▸ Show in Finder** opens the selected item in Finder at any time.

### Making MacExplorer the default file manager

When MacExplorer is the default file manager, folders you open from other apps and their "Show in Finder" requests open in MacExplorer.

**To make MacExplorer the default:**

1. Make sure MacExplorer is in the Applications folder. A copy that runs from the disk image or from the Downloads folder can't become the default; MacExplorer then shows *MacExplorer is running from a disk image or a temporary location. Move it to the Applications folder to make it the default file manager.*
2. Choose **Settings ▸ Advanced ▸ Default file manager** and click **Make Default**. (You can also choose **MacExplorer ▸ Make MacExplorer the Default File Browser…**, or use the step in **Help ▸ Set Up MacExplorer…**.)
3. MacExplorer lists what will open in MacExplorer and what stays with Finder. Confirm.

The row in Settings ▸ Advanced always shows the current state:

| Message | Meaning |
|---|---|
| MacExplorer opens folders and reveal requests. | MacExplorer is the default file manager. |
| Finder opens folders. | Finder is the default (the macOS standard). |
| *App* opens folders. | Another app has taken over folders. |
| Another copy of MacExplorer opens folders. | A different copy (for example an older one in another folder) is the default. MacExplorer offers *Use This Copy* when it starts. |
| MacExplorer opens “Show in Finder” requests from other apps. macOS keeps Finder for opening folders. | macOS 26.6.2 and later let only Finder open folders; reveal requests come to MacExplorer. See below. |
| MacExplorer is only partly the default file manager. Another app changed a setting. | See [Troubleshooting](../TROUBLESHOOTING.md#folders-still-open-in-finder). |

#### How it works

macOS has two separate settings for this, and MacExplorer always switches both together:

- **The app that opens folders.** Like the default app for a document type, macOS keeps a default app for folders. It is used when you open a folder from the Dock, Spotlight, Terminal (`open ~/Documents`) or another app.
- **The app that reveals files.** Apps that show a file "in Finder" through the standard macOS function ask the system's *file viewer*. With MacExplorer as file viewer, the file's folder opens in a MacExplorer tab with the file selected.

**macOS 26.6.2 and later** accept only Finder as the app that opens folders. **Make Default** then switches only the second setting: “Show in Finder” requests open in MacExplorer, while folders from the Dock, Spotlight and Terminal keep opening in Finder. MacExplorer says so after you confirm. This is a macOS restriction that affects every file manager.

Nothing changes until you click **Make Default**, and MacExplorer never edits system files to do it. Apps that send their requests to Finder by name, instead of asking macOS for the file viewer, keep opening Finder.

### What moves to MacExplorer

| Where it starts | What happens in MacExplorer |
|---|---|
| Opening a folder from another app, from Spotlight or with `open` in Terminal | The folder opens in a MacExplorer tab (in the front window, or a tab that already shows it). |
| "Show in Finder" in other apps (for example a browser's downloads list), Spotlight's "Show in enclosing folder" (⌘↩) | The folder opens with the items selected; items of the same folder share one tab. |
| Folders and files dropped onto the MacExplorer icon in the Dock | Folders open in new tabs; files are shown in their folder, selected. |
| **Services ▸ Open in MacExplorer**, **Reveal in MacExplorer**, **New MacExplorer Tab Here**, **Search in MacExplorer** | Available in every app's Services menu, also when MacExplorer is *not* the default. |
| The `mxopen` command, `macexplorer://` links, Shortcuts actions, AppleScript | See [Automation](13-automation.md). |

The global shortcut **⌥⌘E** (⌥ Option, ⌘ Command, E) opens a new MacExplorer window from any app, whether or not MacExplorer is the default. Change it or turn it off in **Settings ▸ General ▸ Global shortcuts** (see [Open MacExplorer from anywhere](01-getting-started.md#open-macexplorer-from-anywhere)).

### What stays with Finder

These parts of macOS belong to Finder; no other app can take them over.

| Stays with Finder | The MacExplorer way |
|---|---|
| The icons on the desktop | Open the Desktop folder: **Go ▸ Desktop** (⇧⌘D). The desktop itself is always drawn by Finder. |
| The Finder icon in the Dock | Keep MacExplorer in the Dock and click it, or press ⌥⌘E. |
| The Trash icon in the Dock | **Go ▸ Trash** (⇧⌘B) shows the Trash in MacExplorer. Dropping onto the Dock's Trash still works. |
| The AirDrop window | **File ▸ Share ▸ AirDrop** or **File ▸ Send To ▸ AirDrop** sends the selected items. |
| Time Machine's "time travel" view | **File ▸ Browse Time Machine Backups…** opens it; **File ▸ Restore Previous Versions…** lists older versions of an item. |
| iPhone and iPad management (backups, sync) | Select the device in Finder's sidebar. |
| Open and Save dialogs of other apps | They belong to each app. Drag a file or folder from MacExplorer into the dialog to go there. |
| Scripts that say `tell application "Finder"`, and tools hard-wired to Finder | Change the script to talk to MacExplorer, see [Automation](13-automation.md#applescript). |
| Action menus of cloud storage providers that only Finder shows (for example extra sharing commands) | **File ▸ Show in Finder**. |

### Going back to Finder

You can return to Finder at any time; nothing else is changed.

- **Settings ▸ Advanced ▸ Default file manager ▸ Restore Finder**, or
- **MacExplorer ▸ Restore Finder as Default…** (the menu item that made MacExplorer the default changes its name), or
- **Settings ▸ Advanced ▸ Maintenance ▸ Reset All Settings…** with *Also restore Finder as the default file manager* checked, or
- uninstalling MacExplorer, which restores Finder first (see [Troubleshooting](../TROUBLESHOOTING.md#uninstalling-macexplorer)).

After restoring, folders you open from the Dock, Spotlight, Terminal and other apps open in Finder again.

### Living with both

| Topic | What to know |
|---|---|
| Cut and paste | MacExplorer and Finder share the pasteboard. Copy in one, paste in the other. Finder can't paste a *cut*, it copies instead; to move items from Finder into MacExplorer, copy them in Finder and press **⌥⌘V** (Move Item Here) in MacExplorer. |
| Hidden files and extensions | MacExplorer has its own settings. Turn on **Settings ▸ Integrations ▸ Use Finder's settings for invisible files and filename extensions** to follow Finder instead. |
| Sidebar favorites | **Settings ▸ Navigation ▸ Import Finder Sidebar…** (or **Tools ▸ Import Finder Sidebar Favorites…**) pins Finder's favorites to Quick access. *Also add new pins to Finder's sidebar (experimental)* keeps Finder's sidebar in step. |
| Tags | MacExplorer uses the same tags as Finder; Finder's favorite tags appear in MacExplorer. |
| Finder's shortcuts | Choose the **Finder-compatible** preset in Settings ▸ Keyboard, see [Keyboard](10-keyboard.md#the-two-presets-windows-and-finder-compatible). |
| Size units | MacExplorer counts 1 KB as 1,024 bytes, like Windows. Choose *Decimal (1 KB = 1,000 bytes, like Finder)* in Settings ▸ View ▸ Size units to see the same sizes as Finder. |
| Copy names | Copies are named "Name - Copy (2)" like on Windows. Choose the Finder style ("Name copy 2") in Settings ▸ Files ▸ Names. |

---

## Coming from Windows

MacExplorer behaves like File Explorer on Windows 11, but it runs on macOS, which has its own concepts and terms. This section explains what you will meet. A short version is in the app: **Help ▸ Coming from Windows**.

### Concepts that differ

| Windows | On the Mac and in MacExplorer |
|---|---|
| **File Explorer**, Windows key + E | **MacExplorer**; ⌥⌘E opens a new window from any app while MacExplorer is running. Finder is the Mac's built-in file manager. |
| **This PC** | **This Mac** (Go ▸ This Mac). It can show the computer name instead: Settings ▸ Navigation ▸ Name "This Mac". |
| **Drive letters** (C:, D:) | Volumes have names; the startup disk is usually "Macintosh HD". MacExplorer can accept `C:\…` in the address bar: Settings ▸ Advanced ▸ *Accept Windows drive letters in the address bar (C:\)*, where you also assign letters to volumes. |
| **Recycle Bin** | **Trash** (Go ▸ Trash, ⇧⌘B). Restore items with **File ▸ Restore**, empty it with **Empty Trash…** (⇧⌘⌫). Each drive keeps its own Trash; Settings ▸ Files ▸ Delete and Trash has the options of the Recycle Bin properties. See [Files and folders](05-files-and-folders.md#delete-the-trash-and-restoring). |
| **Delete** key | ⌘⌫ (⌘ Command-Delete) or ⌦ (Forward Delete) moves to the Trash. |
| **Shift+Delete** (delete permanently) | ⌥⌘⌫ or ⇧⌦ asks, then deletes permanently. |
| **Properties** (Alt+Enter) | **File ▸ Properties…**: ⌘I or ⌥↩ (⌥ Option-Return). |
| **Rename** (F2) | F2 (fn F2 on most Mac keyboards). |
| **New folder** (Ctrl+Shift+N) | ⇧⌘N. |
| **Shortcuts** (.lnk files) | **Aliases**. File ▸ Create Alias (⌃⌘A) or Edit ▸ Paste Alias (⌃⌘V). An alias keeps working when you move or rename the original. File ▸ Open File Location (⌥⌘R) shows the original. Settings ▸ Files can make symbolic links instead. |
| **Internet shortcuts** (.url) | Mac browsers save `.webloc` files; MacExplorer creates either kind (Settings ▸ Files ▸ Names ▸ Internet shortcuts). |
| **Hidden files** | On the Mac, files whose names begin with a dot are hidden, as well as files with the hidden flag. **View ▸ Show ▸ Hidden Items** (⇧⌘.) shows them. |
| **Protected operating system files** | Hidden by default; View ▸ Show ▸ Protected Operating System Files shows them after a confirmation. |
| **File name extensions** | Shown by default in MacExplorer (unlike Windows). Turn them off with View ▸ Show ▸ File Name Extensions. Mac apps can also hide the extension of a single file. |
| **Map network drive** | **Tools ▸ Map Network Drive…** or **Go ▸ Connect to Server…** (⌘K). Enter `smb://server/share` or `\\server\share`; check *Reconnect at login* to keep it like a mapped drive, and give it an optional label such as `Z:`. Disconnect with **Tools ▸ Disconnect Network Drive…**. See [Locations and devices](08-locations-and-devices.md#connect-to-a-server-or-map-a-network-drive). |
| **Network paths** (`\\server\share`) | Type them into the address bar as on Windows; the Mac form is `smb://server/share`. Settings ▸ Navigation ▸ Address bar decides which form is shown. |
| **Quick access** | **Home** and pinned folders, as on Windows 11. File ▸ Pin to Quick Access (⌃⌘T). |
| **Libraries** | **Go ▸ Libraries**. Turn on Settings ▸ Navigation ▸ Show libraries to see them in the navigation pane. |
| **Windows Search** and its index | **Spotlight**, the index of macOS. Settings ▸ Search ▸ Index shows which volumes are indexed. |
| **Previous Versions**, **File History** | **Time Machine**: File ▸ Restore Previous Versions… and File ▸ Browse Time Machine Backups…. |
| **Compressed (zipped) folders** | File ▸ Send To ▸ Compressed (zipped) Folder or File ▸ Compress To ▸ ZIP File; **File ▸ Extract All…**. ZIP files open as folders. |
| **Open command window here**, PowerShell | **File ▸ Open in Terminal**. |
| **Run as administrator** | Tools ▸ Run in Terminal as Administrator for scripts. When a file operation needs more rights, MacExplorer offers to continue as administrator and macOS asks for an administrator password. |
| **Folder Options** | **Settings** (⌘, or Tools ▸ Folder Options…), see [Settings](09-settings.md). |
| **Control Panel**, Windows Settings | **System Settings**: Tools ▸ System ▸ System Settings…. |
| **Taskbar**, Start menu | The **Dock**; apps are also found with Spotlight (⌘Space). |
| **Alt+Tab** | ⌘⇥ switches between apps; ⌘` (on US keyboards the key above ⇥ Tab) switches between the windows of one app. |
| **Ribbon**, Alt key tips | The **menu bar** at the top of the screen holds every command. ⇧⌘/ opens the Help menu with its search field, which finds and runs any command by name; ⌃F2 moves to the menu bar (Windows F10). |

### Mouse and keyboard habits

| Windows habit | In MacExplorer |
|---|---|
| Win+E opens File Explorer | ⌥⌘E (⌥ Option, ⌘ Command, E) opens a new MacExplorer window from any app. On a PC keyboard that is Alt+Windows+E. Change it in Settings ▸ General ▸ Global shortcuts. |
| Right-click | ⌃-click (Control-click) or a two-finger click on the trackpad; ⇧⌘M from the keyboard. |
| Ctrl-click to add an item to the selection | ⌘-click. |
| Middle-click to open a folder in a new tab | ⌘-click a folder in the navigation pane, the address bar or Home; ⌘-double-click in the file list; ⌘↩ from the keyboard. |
| Ctrl-drag copies, Shift-drag moves | ⌥-drag copies, ⌘-drag moves, ⌥⌘-drag makes an alias. The label next to the pointer says what will happen. |
| Right-drag for the Move/Copy menu | Hold ⌃⌥ when you drop, or turn on Settings ▸ Keyboard ▸ *Always ask what to do when dropping*. |
| Enter opens, Backspace goes back | The same with the Windows preset: ↩ opens, ⌫ goes back. |
| Ctrl+D deletes | ⌘D **duplicates** on the Mac. Nothing is deleted with ⌘D. |
| Ctrl+mouse wheel changes the icon size | ⌘+ and ⌘−, or ⌘ and the scroll wheel. |
| Ctrl+Shift+C copies the path | ⇧⌘C (Copy as Path). |

All shortcuts are compared side by side in [Keyboard](10-keyboard.md#the-most-used-shortcuts) and listed completely in [Keyboard Shortcuts](../KEYBOARD_SHORTCUTS.md).

### Search options from Windows 7

Coming from Windows 7? Its four search options map to settings in **Settings ▸ Search**; see [Search](07-search.md#coming-from-windows).

One difference to Windows: in folders that Spotlight indexes, a search without umlauts doesn't find names with umlauts. `grun` doesn't find "Grün.txt" there (it does in folders that MacExplorer scans itself), while `grün` finds "Grün" and "Grun". Accents such as é, ç, ñ and the letters ø and ß are matched either way. [Search](07-search.md#accents-and-umlauts-diacritics) explains the details.

### Where things are named differently

| Windows term | Mac term |
|---|---|
| Shortcut | Alias |
| Recycle Bin | Trash |
| Clipboard | Pasteboard (macOS menus still say Copy and Paste) |
| Drive | Volume, disk |
| Context menu | Context menu (shortcut menu) |
| Options, Preferences | Settings |
| Administrator | Administrator (an admin user) |

---

Previous: [10. Keyboard](10-keyboard.md) · Next: [12. Accessibility](12-accessibility.md) · [Contents](../USER_GUIDE.md)
