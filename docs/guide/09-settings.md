# Settings

[User Guide](../USER_GUIDE.md) › Settings

MacExplorer keeps all of its options in one Settings window. It replaces the Windows **Folder Options** dialog and the option pages that File Explorer scatters across the ribbon, Control Panel and the Recycle Bin properties.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return. Shortcuts are those of the default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Opening Settings](#opening-settings)
- [Coming from Windows: where Folder Options went](#coming-from-windows-where-folder-options-went)
- [The tabs at a glance](#the-tabs-at-a-glance)
- [General](#general) · [View](#view) · [Search](#search) · [Privacy](#privacy) · [Navigation](#navigation) · [Files](#files) · [Keyboard](#keyboard) · [Accessibility](#accessibility) · [Integrations](#integrations) · [Advanced](#advanced)
- [Restoring defaults and resetting](#restoring-defaults-and-resetting)
- [Exporting and importing settings](#exporting-and-importing-settings)
- [Settings managed by your organization](#settings-managed-by-your-organization)

## Opening Settings

Any of these opens the Settings window:

| Where | How |
|---|---|
| Menu bar | **MacExplorer ▸ Settings…**, or press **⌘,** (⌘ Command and the comma key) |
| Tools menu | **Tools ▸ Folder Options…** (the name Windows users look for) |
| Command bar | **⋯** (See more) **▸ Options** |

How the window works:

- **Changes apply immediately.** There is no OK, Cancel or Apply button, as usual on the Mac.
- **Undo works.** While the Settings window is in front, **Edit ▸ Undo** (⌘Z) takes back your last changes, including a Restore Defaults.
- The window title shows the selected tab, and Settings reopens on the tab you used last.
- Settings that follow a value of macOS (for example *Open MacExplorer at login* or the default file manager) are read again each time the window appears, so they always show the current state.

## Coming from Windows: where Folder Options went

| Windows Folder Options | MacExplorer |
|---|---|
| General ▸ Open File Explorer to | **General ▸ New windows and tabs ▸ Open MacExplorer to** |
| General ▸ Browse folders | **General ▸ Browse folders** |
| General ▸ Click items as follows | **General ▸ Click items as follows** |
| General ▸ Privacy (recent files, frequent folders, Clear) | **Privacy** tab |
| View ▸ Folder views (Apply to Folders, Reset Folders) | **View ▸ Folder views** |
| View ▸ Advanced settings | **View ▸ Advanced settings**, the same list adapted to the Mac; the navigation pane options are on the **Navigation** tab |
| View ▸ Restore Defaults | **Restore Defaults…** at the bottom of every tab |
| Search ▸ How to search, When searching non-indexed locations | **Search** tab, sections with the same names |
| Recycle Bin ▸ Properties | **Files ▸ Delete and Trash** |
| Control Panel ▸ AutoPlay | **Integrations ▸ AutoPlay** |
| Settings ▸ Apps ▸ Default apps | **Integrations ▸ Default Apps…** |

The four search check boxes of the Windows 7 dialog (partial matches, natural language, subfolders, index for system files) map to settings on the Search tab; see [Search](07-search.md#coming-from-windows).

## The tabs at a glance

| Tab | What you set there |
|---|---|
| General | Start location, how folders and tabs open, clicking, startup and session restore, the global shortcuts, windows on several displays, notifications and sounds, language |
| View | Folder views, the Windows "Advanced settings" list (hidden items, file name extensions, check boxes…), sorting, size and date formats, Details view, thumbnails, status bar, preview pane and Quick Look, network volumes |
| Search | Spotlight index use, non-indexed locations, default search scope, typing behavior, name and content matching, the index overview |
| Privacy | Recent files and frequent folders on Home, search and address history (also what you used in Find Command or Folder…), Clear MacExplorer History… |
| Navigation | Navigation pane contents and look, tags, This Mac and Network, address bar, Home sections, Gallery, Import Finder Sidebar… |
| Files | Copy and move, Delete and Trash, naming of copies and aliases, Copy as Path, templates and Send To, archives and disk images, drag and drop, undo, context menus |
| Keyboard | The shortcut preset (Windows or Finder-compatible), Return and Delete key behavior, mouse and drag, the shortcut editor |
| Accessibility | Text size and contrast, VoiceOver descriptions and announcements, type-ahead delay, spring-loading, motion |
| Integrations | Terminal, editors, diff and malware-scan apps, Git status, AI actions, AutoPlay, Finder settings, Quick Actions |
| Advanced | Default file manager, view-settings memory, Windows drive letters, automatic update checks, maintenance (export, import, reset, diagnostics, uninstall) |

The sections below list the options most people look for, with their default values. Every option also has a short explanation in the window itself.

## General

**New windows and tabs**

| Setting | Default |
|---|---|
| Open MacExplorer to: | Home (other choices: Home Folder, This Mac, Desktop, Documents, Downloads, iCloud Drive, Other…) |
| New windows (⌘N) open: | The current folder |
| New tabs (⌘T) open: | The location above |

**Browse folders**

| Setting | Default |
|---|---|
| Browse folders: | Open each folder in the same window. ⌥⌘-double-click (⌥ Option) inverts the choice for one folder. |
| Open folders from other apps in a new tab | On |
| Switch to a tab that already shows the folder | On |

**Click items as follows:** *Double-click to open an item (single-click to select)*. With *Single-click to open an item (point to select)*, **Underline item names:** decides whether names are always underlined or only when you point at them (the default).

**Tabs**

| Setting | Default |
|---|---|
| Always show the tab bar | On |
| Open new tabs: | At the end |
| Open tabs from middle-click and ⌘-click in the background | Off (holding ⇧ Shift while clicking inverts it) |
| Show the parent folder for tabs with the same name | On |
| Ask before closing a window with several tabs | Off |

**Startup and session**

| Setting | Default |
|---|---|
| Open MacExplorer at login | Off. If macOS asks for approval, allow MacExplorer in System Settings ▸ General ▸ Login Items & Extensions. |
| Keep running when all windows are closed | On (like Finder) |
| Reopen windows and tabs: | Whenever MacExplorer opens. Hold down ⇧ Shift while MacExplorer opens to skip the restore once. |
| Restore the Back and Forward history of tabs | On |
| Offer to reopen windows after an unexpected quit | On |

**Global shortcuts** work from every app, like the Windows key + E.

| Setting | Default |
|---|---|
| Open MacExplorer from anywhere: | ⌥⌘E (⌥ Option, ⌘ Command, E). **Turn Off** switches it off; **Use Suggestion** brings ⌥⌘E back. |
| The shortcut opens: | A new window (or: The front window, A new tab in the front window) |
| Search in MacExplorer from anywhere: | Off |

A global shortcut needs ⌘ or ⌃ and can't be a shortcut that MacExplorer already uses for one of its commands (for example ⌥⇧⌘E, Eject All). If another app or macOS already uses the keys, the row says *Taken by another app* or *Taken by macOS*. While MacExplorer is running, its global shortcut is unavailable to every other app (with the default ⌥⌘E, for example Safari's Develop ▸ Empty Caches); see [Troubleshooting](../TROUBLESHOOTING.md#a-global-shortcut-does-not-work).

**Windows and displays**: remember window positions for each display arrangement (on), move windows back when a display is reconnected (on), minimize windows when a display is disconnected (off), always show tabs and toolbars in full screen (on).

**Notifications and sounds**: notifications when long file operations finish, when a drive can be safely removed and when network drives can't be reconnected (all on); Trash sound effects (on); a click sound when navigating (off).

**Language**: MacExplorer follows the language of macOS (English or German, English for every other language). **Change in System Settings…** opens System Settings ▸ General ▸ Language & Region, where the **Applications** list sets a language for MacExplorer alone.

## View

**Folder views** works like the Windows dialog: open a folder, then use **Apply to Folders** to give every folder of its type the same view, or **Reset Folders** to return them to the default. Folders set to **View ▸ Folder View ▸ Always Open in This View** keep their own view.

| Setting | Default |
|---|---|
| Remember each folder's view settings | On |
| Choose the folder type automatically from its contents | On |

**Advanced settings** is the familiar Windows list:

| Setting | Default | Note |
|---|---|---|
| Always show icons, never thumbnails | Off | |
| Decrease space between items (compact view) | Off | Also View ▸ Compact View |
| Display file icon on thumbnails | On | |
| Display file size information in folder tips | On | |
| Display the full path in the title bar and tabs | Off | |
| Enable window preloading for faster launch times | On | Keeps a window ready in the background (about 40 MB of memory); needs *Keep running when all windows are closed* |
| Hidden files and folders: | Don't show hidden files, folders, or drives | Also View ▸ Show ▸ Hidden Items (⇧⌘.) |
| Hide empty drives | On | |
| Hide extensions for known file types | **Off** | Extensions are shown by default, unlike on Windows. Also View ▸ Show ▸ File Name Extensions |
| Hide folder merge conflicts | On | |
| Hide protected operating system files (Recommended) | On | Showing them asks for confirmation |
| Show device identifiers of volumes (disk3s1) | Off | |
| Show compressed or encrypted files in color | Off | |
| Show pop-up descriptions for items | On | |
| Show rich previews in the preview pane | On | |
| Show status bar | On | Also View ▸ Status Bar (⌘/) |
| Use check boxes to select items | Off | Also View ▸ Show ▸ Item Check Boxes |
| When typing into list view: | Select the typed item in the view | Or: Automatically type into the search box |

**Sorting and formats**

| Setting | Default | Note |
|---|---|---|
| Keep folders on top, also when sorting in descending order | On | |
| Sort numbers in names by value (1, 2, 10) | On | |
| Size units: | Binary (1 KB = 1,024 bytes) | Like Windows. Choose *Decimal (1 KB = 1,000 bytes, like Finder)* to match Finder. Applies to every size in the app. |
| Size column: | Adaptive units (KB, MB, GB) | Or *Always in KB (classic Windows)* |
| Dates: | Short (date and time) | Or Medium (with month name), Relative (Today, Yesterday) |
| Calculate folder sizes | Off | The Details pane calculates the size of a selected folder on local volumes in any case |
| Shorten long names in the middle | On | |
| Highlight items under the pointer | On | |

**Details view**: disclosure triangles (on), remember expanded folders (on), alternating row colors (off), fit columns to the window width (off), fill empty space with columns (on; it has no effect while the columns fit the window width).

*Columns that fill the empty space* lists the columns that share the room next to the last column, each with its weight from 1 to 10; the standard is Name alone. **Add Column** adds one, **−** removes one. See [Columns in Details view](04-views.md#columns-in-details-view).

**Icons and thumbnails**: folder contents on folder icons (on), tag colors next to names (on), mark files downloaded from the internet (off), mark broken aliases and links (on), duration on video thumbnails (off).

**Status bar**: available space (on), icon size slider (off), background activity such as operations and searches (on).

**Preview pane and Quick Look**

| Setting | Default |
|---|---|
| Block previews of downloaded web files | On (**Preview Anyway** unblocks a single file) |
| When several items are selected: | Show a summary |
| Preview folder contents | Off |
| Show the Details pane and the preview pane together | Off |
| Quick Look shows: | Selected items only |
| Download cloud-only files for Quick Look | On |

**Network and slow volumes** keeps browsing fast on file servers and avoids waking remote disks: thumbnails (on), folder contents on folder icons (off), custom icons (off), count items in folders (off), read file contents for columns such as dimensions and duration (on), load previews automatically up to 50 MB.

## Search

| Section | Setting | Default |
|---|---|---|
| How to search | Don't use the Spotlight index when searching folders (searches might take longer) | Off |
| When searching non-indexed locations | Include system folders | On |
| | Include compressed files (ZIP, TAR, 7z…) | Off |
| | Always search file names and contents (this might take several minutes) | Off |
| | When searching This Mac, also search drives Spotlight doesn't index (slower) | On |
| | Skip the contents of files larger than: | 100 MB |
| Search scope | When performing a search: | Search the Current Folder (includes all subfolders, like Windows) |
| | When searching This Mac, search only my home folder and external drives | Off |
| | Include connected servers in tag views | Off |
| | "Search Again In ▸ Internet" uses: | Google |
| While typing | Show results as I type, Suggest files while typing, Color recognized filters (kind:, date:), Highlight search terms in results, Keep search results up to date | All on |
| Matching | Match names: | Anywhere in the name |
| | Find names with small typos | Off |
| | Treat characters with diacritics as different (é ≠ e) | Off |
| | Check exact phrases in file contents | On |
| | Search the contents of: | Every listed type (plain text, source code, PDF, Word, Excel, PowerPoint, OpenDocument, RTF, HTML, Markdown, JSON, XML, CSV, web archives) except text in images |
| | Search text in images (slower) | Off |
| | Natural language search | Off (shown only on Macs with Apple Intelligence) |
| Index | Show a notice when searching locations Spotlight doesn't index | On |
| | Fast name search for drives Spotlight doesn't index | Off (turning it off deletes the name index) |

The **Index** section also lists every volume with its Spotlight status, **Rebuild Spotlight Index for Volume…** and **Spotlight Settings…**. Where search results come from is explained in [Troubleshooting](../TROUBLESHOOTING.md#search-is-slow-or-misses-files).

## Privacy

| Setting | Default |
|---|---|
| Show recently used files | On |
| Show frequently used folders | On |
| Include files opened in other apps | On |
| Include iCloud Drive recents and shared files | On |
| Show recommended section | Off |
| Save search history | On |
| Save address bar history | On |

**Clear MacExplorer History…** removes MacExplorer's own history. Other apps keep their own recent items.

## Navigation

**Navigation pane**: choose what the pane shows (Home, Gallery, pinned folders, iCloud Drive and cloud providers, This Mac, Network, tags, Trash, connected devices; libraries, all folders and the system root `/` are off by default), whether it expands to the open folder (off), the order of its sections and how it looks:

| Setting | Default |
|---|---|
| Layout: | Windows 11 (Home and pinned folders). Or: Windows 10 (Quick access node) |
| Separate sections with: | Lines (or Headings) |
| Icons: | Symbols in the accent color (or Full-color icons) |
| Show disclosure triangles: | Always (or When pointing at the pane) |
| Show compressed files as folders | On |
| Name "This Mac": | This Mac (or The computer name, the Mac version of renaming "This PC") |

**Tags** manages the tag list: **New Tag**, colors, **Delete Tag…** and favorite tags.

**This Mac and Network**: standard folders on This Mac (on), all volumes including system volumes (off), hidden shares ending in `$` (off).

**Address bar**

| Setting | Default |
|---|---|
| Address bar shows: | Breadcrumbs (or The path as text) |
| Show suggestions while typing | On |
| Complete addresses inline | Off |
| Complete paths with the Tab key (like Terminal) | Off |
| Show network paths as: | smb://server/share (or `\\server\share`) |
| Show connected servers under Network in the address bar | On |
| Show the home folder as ~ in paths | Off |

**Home**: up to 10 frequent folders and 20 recent files; the order of the Home sections; optionally tag favorite files with "Favorite". **Gallery**: the collection folders, optionally the Photos library, playing videos on hover. **Import Finder Sidebar…** pins the favorites of Finder's sidebar to Quick access.

## Files

**Copy and move**

| Setting | Default |
|---|---|
| Operations running at the same time per destination volume: | 2 |
| Give copies a new creation date (like Windows) | Off |
| Don't create ._ files on non-Mac volumes | Off |
| Names with characters Windows doesn't allow: | Ask (or Keep, Replace with _) |
| Ask before opening, printing or editing more than: | 15 items |
| Warn before putting items into drop boxes | On |

**Delete and Trash** replaces the Recycle Bin properties:

| Setting | Default |
|---|---|
| Display delete confirmation dialog | Off (like Windows 10 and 11; the Trash makes deleting undoable) |
| Don't move items to the Trash. Remove items immediately when deleted. | Off, set per volume in the volume list |
| Limit the Trash size to: | No limit. When the Trash grows larger, MacExplorer offers to delete the oldest items. |
| On removable drives, deleting: | Moves items to the Trash (or *Deletes items immediately (like Windows)*) |
| When ejecting a drive with items in the Trash: | Ask |
| Double-clicking an item in the Trash: | Shows its properties (or Opens Quick Look) |
| Show warning before removing from iCloud Drive | On |
| Remove macOS helper files when ejecting FAT and exFAT drives | Off |

The section also shows Finder's *Remove items from the Trash after 30 days* setting (it is set in Finder; **Open Finder Settings** takes you there).

**Cloud** lists the clouds of this Mac, each with its own choice:

| Setting | Default |
|---|---|
| Free up space after uploading | Never (or right after the upload, or after 1 or 7 days without opening), see [Free up space in the cloud](08-locations-and-devices.md#free-up-space-in-the-cloud) |

**Names**

| Setting | Default |
|---|---|
| Name copies and aliases: | Name - Copy (2), Name - Alias (or the Finder style: Name copy 2, Name alias) |
| Create Alias makes: | Aliases (or Symbolic links) |
| Show warning before changing an extension | On |
| Don't add a hidden extension twice when renaming | On |
| Use Windows file-name rules on all volumes | Off |
| Internet shortcuts: | Automatic (or .url, .webloc) |

**Copy as Path**: format *Quoted* (or Plain, Shell-escaped, File URL); abbreviate the home folder as `~` (off).

**New items**: **Customize Templates…** and **Customize Send To…**. File ▸ New always offers Folder, Alias…, Symbolic Link…, Hard Link…, Bitmap Image, Compressed (zipped) Folder, Rich Text Document, Text Document and Markdown Document, followed by your templates and Open Templates Folder (in Libraries also New Library…).

**Archives and disk images**: open compressed files *As folders* (or With Archive Utility); show "Extract Here" and "Extract to 'Name'" (off); hide `__MACOSX` folders (on); include macOS metadata when compressing (off); store symbolic links as links (on); open disk images with *Mount and open in MacExplorer*; verify disk images before mounting (on).

**Drag and drop**: show what a drop will do (on); open folders while dragging over them (off; tabs still switch and folders in the navigation pane still expand while you hold items over them); show share targets while dragging (off). **Undo**: 100 levels.

**Context menus**

| Setting | Default |
|---|---|
| Menu style: | Compact (Windows 11, "More Options" submenu). Or Full (Windows 10 classic) |
| Group rarely used commands under "Manage File" | Off |
| Show Cut, Copy, Paste, Rename, Share and Delete as: | Menu items (or A row of icons) |
| Show Properties at the bottom | On |
| Show Quick Actions and custom actions: | In a submenu |
| Show Mac additions | On |
| Hide commands: | None |

## Keyboard

| Setting | Default (Windows preset) | Finder-compatible preset |
|---|---|---|
| Keyboard shortcuts: | Windows | Finder-compatible |
| Return key renames (like Finder) | Off: ↩ Return opens | On |
| Delete key (⌫) in the file list: | Goes back | Does nothing |
| ⌘Y: | Redo | Quick Look |
| ⌥-double-click: | Shows properties | Opens and closes the window |
| ⌘9 selects the last tab | Off | Off |
| Avoid VoiceOver keys (⌃⌥) | Off | Off |
| Always ask what to do when dropping | Off | Off |

Below them is the shortcut editor. The presets and the editor are explained in [Keyboard](10-keyboard.md).

## Accessibility

| Setting | Default |
|---|---|
| Text size: | Follow system (or a custom size from 85 % to 225 %) |
| Increase text contrast: | Automatically (follows macOS; or Always, Never) |
| Item descriptions: | Standard (or Brief, Full) |
| Speak file name extensions | On |
| Announce file operations, folder changes, search results, selection changes | On |
| Announce progress every 25 percent | Off |
| Post announcements for other screen readers | Off |
| Show pop-up descriptions for the keyboard focus | On |
| Type-ahead delay: | 1.0 seconds |
| Rename by clicking a selected name | On |
| Spring-loading: | Follow system |
| Drag label size: | Follow pointer size |
| Reduce motion: | Follow system (or Always) |

**Open System Accessibility Settings…** takes you to the settings that macOS manages. See [Accessibility](12-accessibility.md).

## Integrations

| Section | Setting | Default |
|---|---|---|
| Apps | Terminal app: | Terminal |
| | Edit with: | The default editors per file type |
| | Compare files with: | None |
| | Scan for malware with: | None |
| | Share Screen opens: | The default app |
| Source control | Detect Git repositories automatically | Off |
| | Show Git status in file views | On |
| AI actions | Show AI actions | On, each action can be turned off (shown only on Macs with Apple Intelligence) |
| AutoPlay | Use AutoPlay for drives and memory cards | On |
| | Removable drive: / Memory card: | Ask every time |
| Finder | Use Finder's settings for invisible files and filename extensions | Off. While it is on, Hidden items and File name extensions follow Finder and can't be changed in MacExplorer. |
| | Also add new pins to Finder's sidebar (experimental) | Off |

**Default Apps…** chooses the apps that open file types and web links. **Quick Actions** lists your custom actions with a switch for each one; see [Automation](13-automation.md#quick-actions-and-custom-actions).

## Advanced

**Default file manager**: **Make Default** makes MacExplorer open folders and "Show in Finder" requests from other apps; **Restore Finder** gives them back to Finder. The row always shows the current state. Details are in [Using MacExplorer instead of Finder](11-mac-and-finder.md#using-macexplorer-instead-of-finder).

**Performance**: *Remember view settings for up to:* 10,000 folders. Folders set to **Always Open in This View** are always kept.

**Compatibility**: *Accept Windows drive letters in the address bar (C:\)* (off). When it is on, the **Drive letters:** table assigns letters to volumes; `C:` is the startup volume by default.

**Updates**: *Check for updates automatically* (off until you allow it in the question at the first launch). Once a day MacExplorer asks GitHub for the latest release; nothing else is sent, and a new version is only installed after you confirm it. See [Update or uninstall](01-getting-started.md#update-or-uninstall).

**Maintenance**

| Button | What it does |
|---|---|
| Clear Thumbnail Cache | Empties the thumbnails kept in memory (the row shows how much they use) |
| Reset All Folders… | Every folder returns to the view of its folder type |
| Export Settings… / Import Settings… | Move your settings to another Mac or keep a copy, see [below](#exporting-and-importing-settings) |
| Reset All Settings… | Start over with the default settings; a backup is kept |
| Collect Diagnostics… | Create a report for support that you can review before you send it, see [Troubleshooting](../TROUBLESHOOTING.md#logs-and-diagnostics) |
| Uninstall MacExplorer… | Remove MacExplorer and restore Finder as the default file manager, see [Troubleshooting](../TROUBLESHOOTING.md#uninstalling-macexplorer) |

## Restoring defaults and resetting

| You want to… | Do this |
|---|---|
| Undo the last changes | Edit ▸ Undo (⌘Z) while the Settings window is in front |
| Reset one tab | **Restore Defaults…** at the bottom of the tab. MacExplorer tells you how many settings will change; Edit ▸ Undo takes it back. |
| Reset the views of all folders | **Settings ▸ Advanced ▸ Maintenance ▸ Reset All Folders…**, or View ▸ Folder View ▸ Reset All Folders… |
| Reset your shortcuts | **Settings ▸ Keyboard ▸ Reset to Preset…** |
| Reset everything | **Settings ▸ Advanced ▸ Maintenance ▸ Reset All Settings…** |
| Reset although MacExplorer doesn't start properly | Hold down ⌥ Option while MacExplorer opens and choose **Reset…** in *Start with default settings?* |

**Reset All Settings…** lets you choose what to reset:

| Check box | Checked by default |
|---|---|
| Settings and keyboard shortcuts | Yes |
| Folder view settings | Yes |
| Quick access pins and favorites | No |
| Tag registry | No |
| Custom actions | No |
| Also restore Finder as the default file manager | No |

**Reset and Relaunch** first saves a backup of the selected data, then relaunches MacExplorer with the default settings. The backups are kept in `~/Library/Application Support/MacExplorer/Backups`.

## Exporting and importing settings

A settings file has the extension `.mexsettings` (it is a JSON document). Use it to move your setup to another Mac or to keep a copy.

**To export:**

1. Choose **Settings ▸ Advanced ▸ Maintenance ▸ Export Settings…**.
2. Check the parts you want: Settings, Keyboard Shortcuts, Quick Access Pins, Tags, Custom Actions, Network Favorites, Saved Searches.
3. Click **Export…** and choose where to save the file. The suggested name is "MacExplorer Settings *date*.mexsettings".

Passwords, window positions and caches are never exported.

**To import:**

1. Choose **Settings ▸ Advanced ▸ Maintenance ▸ Import Settings…** and select the `.mexsettings` file.
2. MacExplorer shows which version exported the file, and when, and lists the parts it contains. Check the parts you want.
3. Under **When importing:** choose **Merge with my current settings** or **Replace my current settings**.
4. Click **Import**.

Good to know:

- Pinned folders are found again by their bookmark or path. A pinned folder that doesn't exist on this Mac is reported ("1 pinned folder isn't available on this Mac.").
- Imported custom actions run commands, so they stay turned off and are marked *Needs review* until they are approved.
- A file from a newer MacExplorer version can be imported; settings this version doesn't know are skipped.
- A file that isn't a settings file is rejected with "*name* isn't a MacExplorer settings file."

## Settings managed by your organization

If your Mac is managed with a configuration profile, some settings may be fixed by your organization. They appear dimmed with the note *This setting is managed by your organization.* and can't be changed in MacExplorer.

---

Previous: [8. Locations, drives and devices](08-locations-and-devices.md) · Next: [10. Keyboard](10-keyboard.md) · [Contents](../USER_GUIDE.md)
