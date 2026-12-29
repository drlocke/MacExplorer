# Navigating

[User Guide](../USER_GUIDE.md) › Navigating

MacExplorer always shows where you are. This chapter explains the ways to get somewhere else:
the address bar with its breadcrumbs, typed paths, Back, Forward and Up, the navigation pane,
and the three pages that are not folders: Home, This Mac and Gallery.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape,
> ⌫ Delete (Backspace), ⌦ Forward Delete, ⇥ Tab. Shortcuts are those of the default
> **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Ways to get somewhere](#ways-to-get-somewhere)
- [The address bar](#the-address-bar)
- [Typing an address](#typing-an-address)
- [Copying the address](#copying-the-address)
- [Back, Forward, Up and Refresh](#back-forward-up-and-refresh)
- [The Go menu](#the-go-menu)
- [Opening folders](#opening-folders)
- [Moving the keyboard focus](#moving-the-keyboard-focus)
- [The navigation pane](#the-navigation-pane)
- [Home](#home)
- [This Mac](#this-mac)
- [Gallery](#gallery)
- [When a location is not available](#when-a-location-is-not-available)

## Ways to get somewhere

| You want to… | Do this |
|---|---|
| Open a folder in the list | Double-click it, or select it and press ↩ (or ⌘↓) |
| Go to a folder on the current path | Click its name in the address bar |
| Pick a subfolder without opening the parent | Click the **›** after a name in the address bar |
| Type or paste a path | Press ⌘L, type, press ↩ |
| Go back or up | ⌘[ (Back), ⌘] (Forward), ⌘↑ (Up) |
| Jump to a favorite place | Click it in the navigation pane, or use the **Go** menu |
| Open the folder in a new tab instead | Hold ⌘ while you click or double-click it, or click it with the middle mouse button |

## The address bar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/address-bar-dark.png">
  <img src="../images/address-bar-light.png" alt="The top of the window: tab bar, Back, Forward, Up and Refresh, the address bar with the breadcrumbs This Mac, Macintosh HD, Users, alex, Documents, the search box and the command bar">
</picture>

The address bar shows the current location as a row of **breadcrumbs**: every folder from the
top of the path down to the current one, separated by **›**. At the left edge is the icon of
the current location; at the right edge, a **⌄** button opens the list of addresses you typed.

### Click a breadcrumb

- **Click a name** to go to that folder.
- **⌘-click a name** (or click it with the middle mouse button) to open it in a new tab.
  **⌥⌘-click** opens it in a new window.
- **Right-click a name** (or ⌃-click it) for more: Open in New Tab, Open in New Window, Copy
  Address, Copy Address as Text, Edit Address, Open Folder Location, Open in Terminal, Show in
  Finder, Pin to Quick Access, Properties… and Delete Address Bar History.

### The › menus

Every **›** is a button:

- The **›** after a folder lists its subfolders. The subfolder that is part of your current
  path is shown in bold. Choose one to go there; ⌘-choose it to open it in a new tab.
- The **›** after the current folder appears when it has subfolders.
- The **›** after **This Mac** lists your standard folders and the drives.
- The first **›**, right of the location icon, lists the top-level places in the order of the
  navigation pane: Home, Gallery, iCloud Drive and cloud storage, This Mac, your home folder,
  Desktop, Documents, Downloads, Applications, your drives, Network, Libraries (when shown) and
  Trash.

Hidden folders appear in these menus only while hidden items are shown (⇧⌘.). A very large
folder lists its first 1,000 subfolders and then **Show All in "…"**.

### Long paths

When the path does not fit, the folders at the start collapse into a **…** button. Click it to
see the collapsed folders. The current folder always stays visible.

### Drag and drop on the address bar

- **Drop files on a breadcrumb** to move or copy them into that folder, with the same rules as
  everywhere else (see [Working with files and folders](05-files-and-folders.md)).
- **Hold a dragged item over a ›** and its folder list opens, so you can drop into a subfolder
  that is not on the path.
- **Drag the location icon or a breadcrumb** out of the bar to use the folder elsewhere: drop
  it on another app, on a folder (to make an alias or a copy, never a move) or on the Quick access
  area of the navigation pane (to pin it).

The location icon also replaces the window's title icon that other Mac apps have: **⌘-click
the location icon** for a menu of the current folder and all folders above it.

> **Coming from Finder.** The breadcrumbs work like Finder's path bar (View ▸ Show Path Bar),
> but at the top of the window and always visible. The ⌘-click menu of the location icon is
> Finder's ⌘-click on the window title.

## Typing an address

### Edit mode

Any of these turns the breadcrumbs into a text field with the full path selected:

- press **⌘L** (or choose **Go ▸ Edit Address**),
- click the empty area right of the last breadcrumb, or click the location icon,
- double-click a breadcrumb,
- press **F4** (or ⌥↓) to open the list of typed addresses at the same time.

Then type and finish with one of these keys:

| Key | Result |
|---|---|
| ↩ | Go there (or open the file, or start the app) |
| ⌘↩ | Open it in a new tab |
| ⌥⌘↩ | Open it in a new window |
| ⌥↩ | For a file: show it selected in its folder instead of opening it |
| ⎋ | Cancel: the breadcrumbs come back. If suggestions are showing, the first ⎋ closes them. |

While you type, a **Go** button (→) at the right end does the same as ↩. Clicking elsewhere
cancels the edit.

### What you can type

| Type | Example | Result |
|---|---|---|
| A Mac path | `/Users/alex/Documents` | That folder |
| Your home folder | `~` or `~/Downloads` | Your home folder, or a folder in it |
| A path relative to the current folder | `Invoices`, `Projects/2026`, `..`, `../Archive` | That folder |
| A Windows environment variable | `%USERPROFILE%`, `%APPDATA%`, `%TEMP%` | Its Mac equivalent (table below) |
| A Unix environment variable | `$HOME`, `${TMPDIR}` | Its value |
| A Windows `shell:` name | `shell:Downloads`, `shell:Startup`, `shell:RecycleBinFolder` | The matching Mac folder (table below) |
| The name of a place, in English or in the language MacExplorer uses | `This Mac`, `This PC`, `Recycle Bin`, `Downloads` (in German also `Dieser Mac`, `Papierkorb`) | That place |
| A server share | `\\server\share\folder` or `smb://server/share` | Connects if needed, then opens the folder |
| A server | `\\server` or `smb://server` | The server's shares under Network |
| A file | `~/Documents/Budget 2026.csv` | Opens the file with its default app |
| An app | `TextEdit`, `Calculator` | Starts the app |
| A Windows program name | `notepad`, `calc`, `taskmgr`, `mspaint` | TextEdit, Calculator, Activity Monitor, Preview |
| A shell | `cmd`, `powershell`, `terminal`, `bash`, `zsh` | Opens Terminal (or the terminal app chosen in **Settings ▸ Integrations**) in the current folder |
| A command-line tool with arguments | `git status` | Runs the command in Terminal, in the current folder |
| `control` or `explorer` | `control`, `explorer ~/Pictures` | System Settings, or a new MacExplorer window |
| A web address | `www.example.com`, `https://example.com` | Opens your web browser |
| A tag | `tag:Red` | The view of all items with that tag |

Paths can be pasted the way other apps copy them: surrounding quotes, `file://` addresses and
Terminal's escaped spaces (`My\ Folder`) are understood. Upper and lower case do not have to
match.

**Windows environment variables** map to these Mac folders when the variable is not set:

| Variable | Mac folder |
|---|---|
| `%USERPROFILE%`, `%HOMEPATH%`, `%HOME%` | Your home folder (`~`) |
| `%APPDATA%`, `%LOCALAPPDATA%` | `~/Library/Application Support` |
| `%TEMP%`, `%TMP%` | Your temporary folder |
| `%PROGRAMFILES%`, `%PROGRAMFILES(X86)%` | `/Applications` |
| `%PROGRAMDATA%`, `%ALLUSERSPROFILE%` | `/Library/Application Support` |
| `%PUBLIC%` | `/Users/Shared` |
| `%WINDIR%`, `%SYSTEMROOT%` | `/System` |
| `%ONEDRIVE%` | Your OneDrive folder, if OneDrive is installed |
| `%USERNAME%`, `%COMPUTERNAME%` | Your account name, the computer name |

**`shell:` names.** After you type `shell:`, the suggestions list all names. The most useful:

| `shell:` name | Mac folder |
|---|---|
| `Desktop`, `Downloads`, `Documents`, `My Music`, `My Pictures`, `My Video` | `~/Desktop`, `~/Downloads`, `~/Documents`, `~/Music`, `~/Pictures`, `~/Movies` |
| `Profile` | Your home folder |
| `AppData`, `Cache` | `~/Library/Application Support`, `~/Library/Caches` |
| `ProgramFiles`, `AppsFolder` | `/Applications` |
| `Fonts`, `Common Fonts` | `~/Library/Fonts`, `/Library/Fonts` |
| `Startup` | `~/Library/LaunchAgents`, with a suggestion to open the Login Items settings |
| `Screenshots` | The folder where macOS saves screenshots |
| `Recent`, `Favorites` | Home, at the Recent or Quick access section |
| `RecycleBinFolder`, `MyComputerFolder`, `NetworkPlacesFolder` | Trash, This Mac, Network |
| `SendTo`, `Templates` | MacExplorer's Send To and Templates folders |
| `ControlPanelFolder`, `PrintersFolder` | System Settings, Printers & Scanners |

Windows folders without a Mac equivalent (`shell:Cookies`, `shell:History` and others) show
"This Windows folder has no equivalent on the Mac."

> **Drive letters.** `C:\Users` means nothing on a Mac, where drives have names instead of
> letters. If you want MacExplorer to accept them anyway, turn on **Settings ▸ Advanced ▸
> Compatibility ▸ Accept Windows drive letters in the address bar (C:\\)**. `C:` is then your
> startup disk, and you can assign other letters to other drives in the same section.

### Suggestions while you type

As you type, a list under the address bar suggests folders and files that match, and addresses
you typed before. Each row is marked **Folder**, **File** or **History**; the first row says
what ↩ will do ("Open Folder", "Open with TextEdit", "Run in Terminal").

- ↓ and ↑ select a suggestion, ↩ goes there, ⌘↩ opens it in a new tab.
- Click a suggestion to go there; click it with the middle button to open a new tab.

These options are in **Settings ▸ Navigation ▸ Address bar**:

| Setting | Default |
|---|---|
| Show suggestions while typing | On |
| Complete addresses inline (the rest of the best match appears selected as you type) | Off |
| Complete paths with the Tab key (like Terminal) | Off |
| Address bar shows: Breadcrumbs · The path as text | Breadcrumbs |
| Show network paths as: `smb://server/share` · `\\server\share` | `smb://server/share` |
| Show connected servers under Network in the address bar | On |
| Show the home folder as ~ in paths | Off |

### Address history

Click the **⌄** at the right end of the address bar, press **F4**, or press ⌥↓ in the field. The
list shows the last 25 addresses you typed and a **Recent Folders** section.

- To remove one entry, highlight it and press ⌦, or click the ⓧ that appears on it.
- To remove all, choose **Go ▸ Address Bar ▸ Delete Address Bar History** (also in the
  breadcrumbs' right-click menu).
- To stop recording, turn off **Settings ▸ Privacy ▸ Save address bar history**.

Only typed addresses are recorded, not folders you reach by clicking.

### Paste and Go, Go to Folder

- **Go ▸ Address Bar ▸ Paste and Go** (also in the right-click menu of the address field) goes
  to the path on the clipboard in one step.
- **Go ▸ Go to Folder…** (⇧⌘G) opens a small sheet like Finder's. It understands everything the
  address bar does.

### If the address is wrong

MacExplorer says "MacExplorer can't find "…"." and "Check the spelling and try again." If a
folder with a similar name exists, the message offers **Go to "…"**. The text stays in the
address bar, selected, so you can correct it.

## Copying the address

| Command | Where | What lands on the clipboard |
|---|---|---|
| **Copy Address** | **Go ▸ Address Bar**, right-click a breadcrumb or a tab | The folder itself (paste it in MacExplorer or Finder to copy the folder) and its path as text (paste it in any text field) |
| **Copy Address as Text** | **Go ▸ Address Bar**, right-click a breadcrumb | Only the path as text |
| **Copy as Path** (⇧⌘C) | **Edit** menu, command bar **⋯** | The paths of the selected items, one per line, in quotes. With nothing selected, the path of the current folder. |

For places that are not folders, such as Home or This Mac, Copy Address copies the name, and for
search results a `macexplorer://` link that repeats the search.

**Settings ▸ Files ▸ Copy as Path** chooses the format: Quoted (the default, like Windows),
Plain, Shell-escaped or File URL, and whether your home folder is shortened to `~`. Hold ⌥ in
the Edit menu for **Copy as Pathname (Unquoted)**. More path commands (name only, parent folder,
UNC path) are in **Edit ▸ Copy Path As**; see [Working with files and folders](05-files-and-folders.md).

> **Finder-compatible preset.** Copy as Path is ⌥⌘C there, because ⇧⌘C goes to This Mac.

## Back, Forward, Up and Refresh

The four buttons left of the address bar:

| Button | Keys (Windows preset) | Also |
|---|---|---|
| **Back** | ⌘[ · ⌘← · ⌫ in the file list | Mouse button 4, swipe right with two fingers |
| **Forward** | ⌘] · ⌘→ | Mouse button 5, swipe left with two fingers |
| **Up** | ⌘↑ | Goes to the parent folder and selects the folder you came from |
| **Refresh** | ⌘R · F5 | Reloads the folder; keeps the selection and the scroll position |

- **Stop**: while a folder is loading, the Refresh button becomes Stop (⌘. or ⎋).
- **Enclosing Folder in New Tab** (⌃⌘↑, in the Go menu) opens the parent folder in a new tab.
- **The ⌫ key** goes back, as Backspace does on Windows. It never deletes files: to move items
  to the Trash, press ⌘⌫ or ⌦. If you prefer ⌫ to do nothing, choose **Settings ▸ Keyboard ▸
  Delete key (⌫) in the file list: Does nothing**.
- The swipe gestures follow the system setting *Swipe between pages* in **System Settings ▸
  Trackpad** or **Mouse**.

> **Finder-compatible preset.** Back and Forward are ⌘[ and ⌘] (also ⌘← and ⌘→), ⌫ does
> nothing, and Refresh is ⌥⌘R or F5, because ⌘R is *Open File Location* (Finder's *Show
> Original*).

### History

Each tab has its own history. Going back restores what you saw: the selection, the scroll
position, expanded folders and column filters.

- **Hold down** the Back or Forward button, or **right-click** it, for a list of the places
  before or after the current one. Choose one to jump there; ⌘-choose it to open a new tab.
- **Go ▸ History** shows the whole history of the tab, with the current place checked.
- **Go ▸ Recent Folders** lists the last ten folders you opened in any tab; **Clear Menu**
  empties it.
- **Go ▸ Frequent Folders** lists the folders you use most (the same as on [Home](#home)).

## The Go menu

| Command | Keys | Goes to |
|---|---|---|
| Back, Forward, Up | ⌘[, ⌘], ⌘↑ | See above |
| Home | ⌥⇧⌘H | The [Home](#home) page |
| Gallery | – | Your photos as a timeline ([Gallery](#gallery)) |
| This Mac | – (Finder preset: ⇧⌘C) | Drives and standard folders ([This Mac](#this-mac)) |
| Network | ⇧⌘K | Computers and servers on your network |
| Libraries | – | Libraries (see [Locations, drives and devices](08-locations-and-devices.md)) |
| Tags ▸ | – | All items with a tag |
| Trash | ⇧⌘B | The Trash |
| Home Folder | ⇧⌘H | Your home folder (`/Users/<name>`) |
| Desktop, Documents, Downloads | ⇧⌘D, ⇧⌘O, ⌥⌘L | These folders in your home folder |
| Pictures, Music, Movies | – | These folders in your home folder |
| Applications | ⇧⌘A | All apps: `/Applications`, `~/Applications` and the system apps together |
| Utilities | ⇧⌘U | `/Applications/Utilities` |
| Library | ⇧⌘L | `~/Library`, the hidden folder with app data |
| iCloud Drive, Cloud Storage ▸ | ⇧⌘I, – | iCloud Drive and other cloud providers |
| Recents | ⇧⌘F | Home, at the Recent section |
| AirDrop | ⇧⌘R | AirDrop |
| Pinned Folders ▸, Frequent Folders ▸, Recent Folders ▸, History ▸ | – | Lists of folders |
| Find Command or Folder… | ⌥⌘P | A folder, command or setting by a few letters of its name ([Find a command or folder](10-keyboard.md#find-a-command-or-folder)) |
| Go to Folder… | ⇧⌘G | A folder you type |
| Edit Address, Show Address History | ⌘L, F4 | The address bar |
| Connect to Server… | ⌘K | A server you name |
| Servers ▸ | – | [Your servers](08-locations-and-devices.md#your-servers) and everything you can do with them |

## Opening folders

Double-clicking a folder, selecting it and pressing ↩ (or ⌘↓), or choosing **File ▸ Open**,
opens it in the current tab. Modifier keys change where it opens:

| Gesture | Opens the folder in |
|---|---|
| ⌘-double-click, ⌘↩, middle-click | A new tab |
| ⌥⌘-double-click, ⌥⌘↩ | A new window |
| Right-click ▸ **Open in New Tab** or **Open in New Window** | A new tab or window |

**Settings ▸ General ▸ Browse folders** changes the default: *Open each folder in the same
window* (default), *in its own window* (the Windows option) or *in its own tab*. Clicks in the
navigation pane and the address bar always stay in the current tab.

**Settings ▸ General ▸ Click items as follows** switches to single-click opening, as on Windows:
*Single-click to open an item (point to select)*. Item names are then underlined when you point
at them, or always.

> **Finder-compatible preset.** ↩ renames the selected item, as in Finder. ⌘↓ still opens it.

### Type to select

Start typing a name while the file list (or the navigation pane, or the tab bar) has the focus:
MacExplorer selects the first item whose name starts with what you typed. Typing the same letter
again moves to the next item with that letter. Pause for a second to start over (the delay is in
**Settings ▸ Accessibility ▸ Type-ahead delay**). To make typing go to the search box instead,
choose **Settings ▸ View ▸ When typing into list view: Automatically type into the search box**.

## Moving the keyboard focus

**F6** moves the keyboard focus to the next part of the window, **⇧F6** to the previous one, in
this order: tab bar, address bar, search box, command bar, navigation pane, file list, details or
preview pane, status bar. Hidden parts are skipped. ⇥ and ⇧⇥ move between the controls inside a
part.

With **Keyboard navigation** on (**System Settings ▸ Keyboard**), F6 lands on the breadcrumbs:
← and → move between them, Space or ↩ goes to the focused folder, ↓ opens its › menu, and ↩ on
the empty area at the end starts editing. Without it, F6 starts editing the address right away.

More in [Keyboard](10-keyboard.md) and [Accessibility](12-accessibility.md).

## The navigation pane

The navigation pane on the left lists the places you need most. From top to bottom:

| Section | Contents |
|---|---|
| **Home** and **Gallery** | The start page and your photo timeline |
| **Cloud** | iCloud Drive, then other cloud storage (OneDrive, Dropbox, Google Drive…) when installed |
| **Quick access** | Your pinned folders. At first: your home folder, Desktop, Downloads, Documents, Pictures, Music, Movies |
| **Locations** | **This Mac** (standard folders and drives), USB drives and memory cards, connected iPhones and cameras, **Network**, and **Libraries** when you turn them on |
| **Tags** and **Trash** | Your Finder tags (with **All Tags…**) and the Trash |
| **Workspaces** | Your saved sets of tabs and **Save Current Tabs**; see [Workspaces](03-tabs-and-windows.md#workspaces-save-sets-of-tabs) |
| **Servers** | Your own servers in groups, with every way into them; see [Your servers](08-locations-and-devices.md#your-servers) |

Workspaces and Servers are folded at first: click the arrow in front of the title to open them. You
can also [change the order](#changing-the-order-of-the-sections).

### Using it

| Do this | Result |
|---|---|
| Click an entry | Opens it in the current tab |
| ⌘-click or middle-click | Opens it in a new tab |
| ⌥⌘-click | Opens it in a new window |
| Click the arrow, or press → and ← | Shows or hides the subfolders |
| ⌥→ (or `*` on the numeric keypad) | Expands everything below the entry |
| ⏏ next to a drive | Ejects the drive |
| Drop files on an entry | Moves or copies them there; hold the files over a folder to expand it (with *Open folders while dragging over them* turned on in **Settings ▸ Files ▸ Drag and drop**, it also opens) |
| Drop a folder between two pinned folders | Pins it at that position |
| Right-click an entry | Commands for that entry (open, pin, eject, properties…) |
| Right-click the empty area | Which sections to show, Restore Default Section Order, Restore Default Pinned Folders, Import Finder Sidebar Favorites… |

**Expand to Current Folder** (⇧⌘E) reveals the current folder in the pane and selects it. With
**View ▸ Navigation Pane ▸ Expand to Open Folder** turned on, the pane does that after every
navigation, like *Expand to open folder* on Windows.

### Quick access: pinning folders

Pin any folder, drive, server share or place (such as the Trash) to Quick access:

- select it and choose **File ▸ Pin to Quick Access** (⌃⌘T), or
- right-click it (in the file list, the navigation pane, a breadcrumb, a tab or a Home tile)
  and choose **Pin to Quick Access**, or
- drag it into the Quick access section.

Pinned folders show a pin. To change the order, drag them, or right-click and choose **Move Up**
or **Move Down**. **Unpin from Quick Access** removes a pin. **Restore Default Pinned Folders**
goes back to the six standard folders. A pinned folder that was deleted stays in the list,
dimmed, until you unpin it.

**Import Finder Sidebar Favorites…** (in the **Tools** menu and the pane's right-click menu)
pins the folders of Finder's sidebar in one step.

Files cannot be pinned; add them to **Favorites** on [Home](#home) instead.

> **Coming from Finder.** Quick access is MacExplorer's version of Finder's sidebar
> Favorites. ⌃⌘T pins the selected folder, just as it adds it to Finder's sidebar.

### Changing the order of the sections

- Drag a section by its title. A line shows where it goes, and the section moves with everything in it.
- Or right-click the title and choose **Move Up** or **Move Down**.
- Or use the list **Order of the sections** in **Settings ▸ Navigation ▸ Navigation pane**, which has
  every section.

Workspaces and Servers always have a title. The other sections have one when **Separate sections with**
is set to *Headings*. Home and Gallery stay at the top.

**Restore Default Section Order** (in a title's right-click menu and in **View ▸ Navigation Pane**) goes
back to the order above. MacExplorer remembers the order and which sections are folded, for all windows.

### Showing, hiding and resizing

- Show or hide the whole pane: **View ▸ Navigation Pane ▸ Navigation Pane** (⌃⌘S). The setting
  applies to all windows.
- Make it wider or narrower: drag its edge, or use **View ▸ Navigation Pane ▸ Make Navigation
  Pane Wider** / **Narrower**.
- Show or hide sections: **View ▸ Navigation Pane** ▸ Show Home, Show Gallery, Show This Mac, Show
  Network, Show Servers, Show Workspaces, Show Tags, Show Trash, Show Libraries, or right-click the empty
  area of the pane.

**Settings ▸ Navigation ▸ Navigation pane** has every option (**View ▸ Navigation Pane ▸
Navigation Pane Settings…** opens it):

| Setting | Default | What it does |
|---|---|---|
| Show Home, Show Gallery, Show This Mac, Show network, Show servers, Show workspaces, Show tags, Show Trash | On | Show these entries |
| Show iCloud Drive and cloud providers | On | The Cloud section |
| Show pinned folders (Quick access) | On | The Quick access section |
| Show removable drives at the top level | On | USB drives also appear directly in the pane, not only under This Mac |
| Show connected devices (iPhone, cameras) | On | Phones and cameras as entries |
| Show recent tags | On | The tags you used last under Tags |
| Show libraries | Off | The Libraries entry |
| Show the system root folder (/) | Off | An entry for the top of the startup disk |
| Show all folders | Off | Windows' *Show all folders*: one tree under Desktop |
| Expand to open folder | Off | Follow the current folder in the tree |
| Always show availability status | On | Cloud status symbols on cloud folders |
| Layout | Windows 11 (Home and pinned folders) | *Windows 10 (Quick access node)* puts the pins and frequent folders under one Quick access entry |
| Separate sections with | Lines | *Headings* shows collapsible section titles like Finder's sidebar |
| Order of the sections | As in the table above | [Moves sections up and down](#changing-the-order-of-the-sections) |
| Icons | Symbols in the accent color | *Full-color icons* uses the real folder icons |
| Show disclosure triangles | Always | *When pointing at the pane* hides the arrows until you point at the pane |
| Show compressed files as folders | On | ZIP and other archives can be expanded like folders |
| Name "This Mac" | This Mac | *The computer name* uses your Mac's name instead |

## Home

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/home-dark.png">
  <img src="../images/home-light.png" alt="Home: Quick access tiles with the pinned folders and a frequent folder, then the Favorites and Recent lists">
</picture>

**Home** is the start page: the places and files you use, on one page. MacExplorer starts here,
and new tabs open here, unless you choose another start location (**Settings ▸ General ▸ Open
MacExplorer to:**). Go there with the **Home** entry of the navigation pane or **Go ▸ Home**
(⌥⇧⌘H).

| Section | Shows |
|---|---|
| **Recommended** | Files you opened often or downloaded recently. Off by default; when you turn it on, it appears at the top of the page, as on Windows 11. |
| **Quick access** | Your pinned folders (with a pin), followed by the folders you open most (with a clock) |
| **Tags** | Your tags, when tagged items exist |
| **Favorites** | Files you marked with **Add to Favorites** (right-click a file, or the **File** menu) |
| **Recent** | Files you opened recently, in MacExplorer and in other apps, newest first |
| **Shared** | iCloud Drive items shared with you or by you, when there are any |

How it works:

- Click a section title (or press ← and → on it) to collapse or expand the section.
- Double-click a tile or file to open it; ⌘-click a tile to open it in a new tab; ⌥↩ shows
  Properties.
- Drag tiles to reorder your pins, drop a folder on the Quick access section to pin it, drop
  files on a tile to move or copy them into the folder.
- Right-click a frequent folder ▸ **Remove from Quick Access** hides it from the list.
  Right-click a recent file ▸ **Remove from Recent** removes the entry (not the file).
- Click a column title of a list to sort it.

> **Careful.** In the Recent list, ⌦ and ⌘⌫ move the **file** to the Trash, as on Windows. To
> remove only the entry, use the right-click menu: **Remove from Recent**, **Remove from
> Favorites**, **Remove from Quick Access** or **Unpin from Quick Access**.

**Frequent folders** are the folders you spend time in: a folder counts when it was shown in a
tab for at least two seconds or you opened an item in it, and recent visits count more than old
ones.

**Customize Home.** **View ▸ Customize Home…** opens **Settings ▸ Navigation ▸ Home**: the
order and visibility of the sections, how many frequent folders (10) and recent files (20) to
show, and whether favorite files also get the tag "Favorite". **Settings ▸ Privacy ▸ Home**
turns recent files, frequent folders, files from other apps, iCloud items and the Recommended
section on or off; turning one off also stops recording it. **Clear MacExplorer History…** in the
same pane (or **Tools ▸ Clear History…**) clears recent files, frequent folders and the other
histories, but keeps your pins, favorites, tags and saved searches.

> **Coming from Windows.** Home is the Windows 11 Home page (formerly Quick access). Recent files
> from other apps come from Spotlight, so they appear only for indexed locations.

## This Mac

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/this-mac-dark.png">
  <img src="../images/this-mac-light.png" alt="This Mac: the Folders group with Desktop, Documents, Downloads, Music, Pictures and Movies, and the Devices and drives group with Macintosh HD and its capacity bar">
</picture>

**This Mac** is the Mac version of *This PC*: your standard folders and every drive in one
place. Open it from the navigation pane or **Go ▸ This Mac**.

| Group | Contents |
|---|---|
| **Folders** | Desktop, Documents, Downloads, Music, Pictures, Movies |
| **Devices and drives** | The startup disk (Macintosh HD), external disks, USB drives, memory cards and disk images, each with a bar that shows how full it is ("926 GB free of 1.81 TB") |
| **Network locations** | Connected server shares and saved network locations |

The details (the columns, the settings, ejecting, formatting and network drives) are in
[Locations, drives and devices](08-locations-and-devices.md#this-mac).

> **Coming from Windows.** Drives on a Mac have names, not letters. The startup disk is
> "Macintosh HD" and appears in paths as `/`. Other drives are mounted under `/Volumes`.

## Gallery

![Gallery: pictures grouped by month, with the All Collections menu, the thumbnail size slider and the timeline on the right](../images/gallery-light.png)

**Gallery** shows all pictures and videos of a few folders as one timeline, newest first and
grouped by month. By default it collects **Pictures**, **Desktop** and **Downloads**, including
their subfolders.

- **Collections:** the menu above the pictures (**All Collections**, also **Collection** in the
  command bar) narrows the timeline to one folder. **Manage Collection…** in that menu opens
  **Settings ▸ Navigation ▸ Gallery**. There, click **Manage Collection…** to add or remove
  collection folders, and choose whether to include your Photos library.
- **Timeline:** the scale on the right edge jumps to a month or a year. Click or drag on it.
- **Size:** drag the slider above the pictures, pinch on the trackpad, or press ⌘+ and ⌘−.
- **Sort:** the **Sort** menu offers Date Taken (Newest First), Date Taken (Oldest First), Date
  Modified and Name.
- **Open:** double-click a picture to open it in its app; press Space for Quick Look, then ← and
  → to page through the timeline.
- **Videos** have a play badge. **Settings ▸ Navigation ▸ Gallery ▸ Play videos when pointing
  at them** plays them silently when you point at them.
- **Add Phone Photos…** in the command bar shows your Photos library (iCloud Photos) in the
  Gallery, imports from a connected iPhone or camera, or takes a photo with your iPhone; imports
  go to **Pictures ▸ Imported**.

Pictures in Gallery have no names under them; point at one to see its name, date and dimensions.

## When a location is not available

| What you see | What it means | What to do |
|---|---|---|
| **Location is not available** ("… is unavailable. If the location is on this Mac, make sure the device or drive is connected…") | The drive, disc or server of that place is not connected | Connect it and click **Try Again**, or **Reconnect** for a known server |
| **"…" was deleted.** | The folder you were looking at was deleted or moved to the Trash by another app | Nothing: the tab already shows the nearest folder above it. (A folder that was only renamed or moved is followed automatically.) |
| The tab jumps to **This Mac** | The drive of the folder was ejected or disconnected | Reconnect it; Back returns to the folder |
| **MacExplorer needs permission to show this folder.** | macOS privacy protection | Click **Open Privacy Settings** (see [Getting started](01-getting-started.md#permissions-what-macos-asks-and-why)) |
| **You don't have permission to see this folder's contents.** | The folder's permissions exclude you | Ask its owner, or change the permissions in Properties ▸ Security |
| **Not connected** with a **Connect** button | A restored tab whose server is not mounted yet | Click **Connect** |

---

Previous: [1. Getting started](01-getting-started.md) · Next: [3. Tabs and windows](03-tabs-and-windows.md) · [Contents](../USER_GUIDE.md)
