# Getting started

[User Guide](../USER_GUIDE.md) › Getting started

This chapter takes you from the download to your first folder: installing MacExplorer, the
setup assistant, the privacy permissions macOS asks for, making MacExplorer the app that opens
folders, a tour of the window and the shortcut that opens MacExplorer from anywhere.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape.
> Shortcuts are those of the default **Windows** keyboard preset; see
> [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [What you need](#what-you-need)
- [Install MacExplorer](#install-macexplorer)
- [The first launch](#the-first-launch)
- [Permissions: what macOS asks and why](#permissions-what-macos-asks-and-why)
- [Open folders in MacExplorer instead of Finder](#open-folders-in-macexplorer-instead-of-finder)
- [The window at a glance](#the-window-at-a-glance)
- [Open MacExplorer from anywhere](#open-macexplorer-from-anywhere)
- [Update or uninstall](#update-or-uninstall)
- [Next steps](#next-steps)

## What you need

- A Mac with **macOS 26 or later**, with Apple silicon or an Intel processor (MacExplorer is a
  universal app).
- No other software. MacExplorer has no third-party components and needs no account. It has no
  telemetry and connects to the network only when you ask it to (a server, the Network
  location) and, if you allow it, once a day to look for a new version on GitHub.

## Install MacExplorer

### With Homebrew

If you use [Homebrew](https://brew.sh), type these three commands in Terminal:

```sh
brew tap drlocke/tap
brew trust --cask drlocke/tap/macexplorer
brew install --cask macexplorer
```

The first adds the project's own Homebrew repository ("tap"). Homebrew asks you to trust
software from other repositories than its own; the second command trusts only MacExplorer. The
third installs MacExplorer to the Applications folder and the `mxopen` command (see
[Automation](13-automation.md)). macOS still asks you to confirm the first launch, as described
below.

- Update: `brew upgrade --cask macexplorer`.
- Uninstall: `brew uninstall --zap --cask macexplorer` makes Finder the default file manager again
  and removes MacExplorer's settings and data. A plain `brew uninstall` only removes the app.

### From the disk image

MacExplorer is installed from a disk image named `MacExplorer-1.0.0.dmg` (the number is the
version). Download it from the project's releases page,
https://github.com/drlocke/MacExplorer/releases, or create it from the source code with
`make dmg` (see the [read me](../../README.md#installation)). Then:

1. Double-click the disk image. A window opens with the MacExplorer icon and an Applications
   folder.
2. Drag **MacExplorer** onto **Applications**.
3. Eject the disk image: select it on the desktop and press ⌘E, or drag it to the Trash.
4. Open MacExplorer from the Applications folder or with Spotlight (⌘Space, type
   "MacExplorer", press ↩).

Always start MacExplorer from the Applications folder, not from the disk image. Some features
(the default file manager, opening at login) refuse to work from a disk image and tell you so.

> **If macOS refuses to open the app.** The disk images on the
> [releases page](https://github.com/drlocke/MacExplorer/releases) are signed but not yet notarized
> by Apple, so macOS blocks the first launch of each new version with a message that it cannot
> check the app for malicious software.
> Click **Done**, open **System Settings ▸ Privacy & Security**, scroll down to the message about
> MacExplorer and click **Open Anyway**. macOS asks once more; after that MacExplorer opens
> normally.

### From the source code

If you build MacExplorer yourself (see the [read me](../../README.md) for the tools you need),
one command builds and installs it:

```sh
make install
```

| What `make install` does | Details |
|---|---|
| Builds a release version | A universal app in `build/Products.noindex/MacExplorer.app` |
| Quits a running MacExplorer | Gracefully, so that it saves your windows and tabs first |
| Copies the app to `/Applications` | Or to `~/Applications` when `/Applications` is not writable; choose another folder with `make install PREFIX=~/Apps` |
| Registers the app with macOS | So that Spotlight, *Open With* and the default file manager setting find it at once |

Two more commands are useful:

- `make install-cli` installs the `mxopen` command to `/usr/local/bin`, so you can type
  `mxopen ~/Projects` in Terminal (see [Automation](13-automation.md)).
- `make signing-identity` (once) creates a local signing certificate. Without it, every rebuild
  looks like a new app to macOS and the privacy permissions (Full Disk Access, Documents,
  Desktop, Downloads, Local Network) are asked again.

## The first launch

The first time you open MacExplorer, one window opens at **Home**, and the **Set Up
MacExplorer** assistant appears in front of it.

The assistant is optional: **nothing on your Mac changes unless you click the button of a
step.** Click **Skip** to move on, **Continue** after a step, **Back** to return.

| Step | What its button does |
|---|---|
| **Welcome to MacExplorer** | Introduces the assistant. |
| **Full Disk Access** | **Open Privacy Settings** opens the place in System Settings where you can allow MacExplorer to see all files (see [Full Disk Access](#full-disk-access)). |
| **Bring your Finder favorites?** | **Import…** pins the folders of Finder's sidebar to Quick access in MacExplorer. You choose which folders, locations and servers to take over; Finder stays unchanged. |
| **Use MacExplorer as the default file manager?** | **Make Default** lets folders from other apps open in MacExplorer (see [below](#open-folders-in-macexplorer-instead-of-finder)). |
| **Open MacExplorer at login?** | **Open at Login** starts MacExplorer when you log in, so it reopens your windows and reconnects your network drives. |
| **Open MacExplorer from anywhere** | Shows the global shortcut (⌥⌘E). **Change Shortcut…** lets you pick another one. |

The assistant appears only once, and only with the steps you have not completed yet. Open it
again any time with **Help ▸ Set Up MacExplorer…**; it then shows every step.

> **Coming from Windows.** MacExplorer is an app like any other on the Mac. It has its own icon
> in the Dock, its own menu bar at the top of the screen, and it keeps running when you close
> its last window (choose **MacExplorer ▸ Quit MacExplorer** or press ⌘Q to quit it).

### Language

MacExplorer uses the language of macOS: English or German, with English for every other
language. To use another language for MacExplorer only, open **System Settings ▸ General ▸
Language & Region**, and add MacExplorer under **Applications**. **Settings ▸ General ▸
Language** shows the current language and has a **Change in System Settings…** button.

![MacExplorer in German: the Dokumente folder in Details view with Neu, Sortieren and Anzeigen in the command bar](../images/window-details-light-de.png)

## Permissions: what macOS asks and why

macOS protects some folders and devices. The first time MacExplorer opens one of them, macOS
asks you whether MacExplorer may access it. These prompts come from macOS, not from
MacExplorer, and each one is asked only once.

| macOS asks about | When | What happens if you don't allow it |
|---|---|---|
| Your **Desktop**, **Documents** and **Downloads** folders | When you open the folder the first time | The folder shows a message instead of its files (see [below](#if-you-said-dont-allow)). |
| **Removable volumes** (USB drives, memory cards) | When you open a drive the first time | The same message for that drive. |
| **Network volumes** | When you open a mounted server share | The same message for that share. |
| **Files of cloud storage providers** (iCloud Drive, OneDrive, Dropbox and others) | When you open a cloud folder | MacExplorer cannot show that provider's files. |
| **Devices on your local network** | When MacExplorer looks for servers (the **Network** location) | The Network location shows a banner and finds no computers. You can still connect with **Go ▸ Connect to Server…** (⌘K). |
| **Controlling other apps** (Automation) | When MacExplorer asks Finder to restore items from the Trash, asks Music to add songs to a playlist, or asks an app to print documents | That one command does not work. |

MacExplorer only touches a protected folder when you open it. Folder lists in menus, address bar
suggestions, thumbnails and the Home page skip protected places, so they never trigger a prompt
behind your back.

### Full Disk Access

Full Disk Access is the one permission macOS never asks about: you grant it yourself. With it,
MacExplorer can show:

- the Trash, and restore and empty it,
- Time Machine backups,
- the data folders of other apps, such as Mail, Messages and Safari,
- the files of other users,

and macOS stops asking about Desktop, Documents, Downloads and removable volumes one by one.

To grant it:

1. Choose **Help ▸ Set Up MacExplorer…**, go to the **Full Disk Access** step and click **Open
   Privacy Settings**. (Or open **System Settings ▸ Privacy & Security ▸ Full Disk Access**
   yourself.)
2. Turn on **MacExplorer**. If it is not in the list, click **+** and choose MacExplorer in the
   Applications folder.
3. If macOS offers to quit and reopen MacExplorer, accept.

The setup step shows "MacExplorer has Full Disk Access." when it worked. You can skip Full Disk
Access entirely; macOS then asks for each protected folder.

### If you said "Don't Allow"

A folder you did not allow shows **"MacExplorer needs permission to show this folder."** with an
**Open Privacy Settings** button. The button opens the matching page of **System Settings ▸
Privacy & Security** (Files & Folders, or Full Disk Access), where you can turn MacExplorer on.

A different message, **"You don't have permission to see this folder's contents."**, is not a
privacy question: the folder's own permissions (its owner and access rights) exclude you, for
example a folder of another user. **Properties ▸ Security** shows and changes these permissions
(see [Working with files and folders](05-files-and-folders.md)).

> **Coming from Windows.** The macOS privacy prompts have no Windows equivalent. They protect
> your personal folders from every app, including file managers, until you say yes. Full Disk
> Access is the closest thing to running File Explorer with full rights.

## Open folders in MacExplorer instead of Finder

Finder is part of macOS and keeps running next to MacExplorer. You can make MacExplorer the
**default file manager**: folders that other apps open then open in MacExplorer.

| Opens in MacExplorer | Stays with Finder |
|---|---|
| Folders opened from the Dock, Spotlight, Terminal (`open ~/Documents`) and other apps | Icons on the desktop |
| *Show in Finder* requests from apps that use the system for it (for example a browser's downloads list) | The Finder and Trash icons in the Dock |
| | Open and Save dialogs of other apps |
| | The AirDrop window, Time Machine's time travel, iPhone and iPad management |
| | Action menus of cloud storage providers |

[Using MacExplorer instead of Finder](11-mac-and-finder.md#using-macexplorer-instead-of-finder) explains each of these in detail.

**To make MacExplorer the default file manager**, do one of these and confirm with **Make
Default**:

- Choose **MacExplorer ▸ Make MacExplorer the Default File Browser…**
- Open **Settings ▸ Advanced** (⌘,) and click **Make Default** next to *Use MacExplorer as the
  default file manager*.
- Click **Make Default** in the setup assistant.

The Settings row then reads "MacExplorer opens folders and reveal requests." MacExplorer must
be in the Applications folder for this; started from a disk image, it asks you to move it first.

**To go back to Finder**, do one of these and confirm with **Restore Finder**:

- Choose **MacExplorer ▸ Restore Finder as Default…** (the same menu item; its name changes
  while MacExplorer is the default).
- Click **Restore Finder** in **Settings ▸ Advanced ▸ Default file manager**.
- Uninstall MacExplorer with **Help ▸ Uninstall MacExplorer…**, which restores Finder first.

Whenever you need something only Finder offers, select the item and choose **File ▸ Show in
Finder**.

## The window at a glance

![The MacExplorer window in light mode showing the Documents folder in Details view](../images/window-details-light.png)

From top to bottom:

| # | Part | What it does |
|---|---|---|
| 1 | **Tab bar** | One tab per open folder, next to the window buttons. **+** opens a new tab (⌘T). See [Tabs and windows](03-tabs-and-windows.md). |
| 2 | **Back, Forward, Up, Refresh** | Move through the tab's history (⌘[ and ⌘]), go to the parent folder (⌘↑), reload the folder (⌘R or F5). |
| 3 | **Address bar** | Shows where you are as clickable breadcrumbs: *This Mac › Macintosh HD › Users › alex › Documents*. Click a name to go there, click a **›** to pick a subfolder, press ⌘L to type a path. The **⌄** at the right end shows the addresses you typed. See [Navigating](02-navigation.md). |
| 4 | **Search box** | Searches the current folder and its subfolders (⌘F). See [Search](07-search.md). |
| 5 | **Command bar** | The most used commands: **New**, the clipboard icons (Cut, Copy, Paste, Rename, Share, Move to Trash), **Sort**, **View**, **Filter**, **⋯** (See more) and **Details** (the details pane). Location-specific buttons appear as needed, such as *Connect to Server…* on This Mac or *Rotate Left* for pictures. |
| 6 | **Navigation pane** | Home, Gallery, your pinned folders (Quick access), This Mac, Network, Tags and the Trash. |
| 7 | **File list** | The contents of the folder in one of eight layouts. Details is shown here. See [Views](04-views.md). |
| 8 | **Details pane or preview pane** | Hidden at first. **Details** in the command bar (or ⌥⌘I) shows properties of the selection; **View ▸ Preview Pane** (⇧⌘P) shows its contents. See [Panes, preview and Quick Look](06-panes-and-preview.md). |
| 9 | **Status bar** | The number of items, the selection and its size, the free space of the volume, and two buttons that switch between Details and Large Icons. |

The same window in Dark Mode is shown on the [guide's front page](../USER_GUIDE.md).

Everything can be shown or hidden:

| Show or hide | Menu | Keys |
|---|---|---|
| Navigation pane | **View ▸ Navigation Pane ▸ Navigation Pane** | ⌃⌘S |
| Details pane | **View ▸ Details Pane** | ⌥⌘I |
| Preview pane | **View ▸ Preview Pane** | ⇧⌘P |
| Command bar | **View ▸ Command Bar** | ⌥⌘T |
| Status bar | **View ▸ Status Bar** | ⌘/ |
| Tab bar with a single tab | **View ▸ Always Show Tab Bar** | – |

**View ▸ Customize Command Bar…** chooses the buttons of the command bar. **F6** moves the
keyboard focus from one part of the window to the next (⇧F6 goes backwards).

### The menu bar

MacExplorer has no ribbon. Every command is in the menu bar at the top of the screen:

| Menu | What you find there |
|---|---|
| **MacExplorer** | About, **Settings…** (⌘,), the default file manager, Empty Trash…, Services, Quit (⌘Q) |
| **File** | New Window, New Tab, New Folder, the **New** submenu, Open, Open in New Tab, Properties… (⌘I), Rename, Compress To, Extract All…, Share, Send To, Print… |
| **Edit** | Undo, Redo, **Cut, Copy, Paste**, Copy as Path, Copy To, Move To, Select All, Select None, Invert Selection, Find |
| **View** | The eight layouts, zoom, text size, Sort By, Group By, Filter, Columns, the panes, **Show** (check boxes, extensions, hidden items), Refresh, the command bar, the status bar, View Options, Folder View |
| **Go** | Back, Forward, Up, Home, Gallery, This Mac, Network, Trash, your standard folders, Pinned, Frequent and Recent Folders, History, **Go to Folder…** (⇧⌘G), Connect to Server… |
| **Tools** | Network drives, drive and disk image tools, cloud files, Libraries, Terminal, System ▸ (System Settings, Disk Utility, Activity Monitor…), **Folder Options…** |
| **Window** | Minimize, Zoom, the tab commands, Move Focus to Next Pane, File Operations, the list of windows |
| **Help** | Search, MacExplorer Help, Keyboard Shortcuts, Coming from Windows, Set Up MacExplorer…, Uninstall MacExplorer… |

> **Tip.** You don't need to know where a command lives. Click **Help** in the menu bar (or
> press ⇧⌘/, which the Help menu shows as ⌘?), type a few letters such as "extract", and choose
> the command from the results.
> This replaces the Alt key tips of Windows.

## Open MacExplorer from anywhere

Press **⌥⌘E** (⌥ Option, ⌘ Command, E) in any app to open a new MacExplorer window, like
Windows+E on Windows. ⌥ sits right next to ⌘, so one hand is enough.

You can change what the shortcut does in **Settings ▸ General ▸ Global shortcuts**:

| Setting | Choices | Default |
|---|---|---|
| **Open MacExplorer from anywhere:** | Any shortcut with ⌘ or ⌃; **Turn Off** switches it off | ⌥⌘E |
| **The shortcut opens:** | A new window · A new tab in the front window · The front window | A new window |
| **Search in MacExplorer from anywhere:** | A second shortcut that opens MacExplorer's search | Off |

To record a shortcut, click the field and press the keys. The field tells you when a shortcut
cannot be used: "A shortcut for use from anywhere needs ⌘ or ⌃.", "Taken by macOS", "Taken by
another app" or "Already used inside MacExplorer by …" (for example ⌥⇧⌘E, which is **Eject
All**). In those cases it suggests a free one (**Use Suggestion**). After **Turn Off**, **Use
Suggestion** brings back ⌥⌘E; so does **Restore Defaults…** on the General tab. A shortcut you
recorded yourself is kept when MacExplorer is updated.

While MacExplorer is running, the shortcut belongs to MacExplorer in every app, MacExplorer
itself included: an app that uses ⌥⌘E for its own command (for example Safari's **Develop ▸
Empty Caches**) no longer receives it. If you need ⌥⌘E there, record another shortcut or turn it
off (see [A global shortcut does not work](../TROUBLESHOOTING.md#a-global-shortcut-does-not-work)).

The shortcut works whenever MacExplorer is running, also when it is hidden or has no windows.
It does not start MacExplorer after you quit it. To have it always available:

- leave **Settings ▸ General ▸ Startup and session ▸ Keep running when all windows are closed**
  on (the default), and
- turn on **Open MacExplorer at login** in the same section.

Other ways to open MacExplorer:

- Click its icon in the Dock. With no window open, a new window opens at your start location.
- Right-click (or ⌃-click) the Dock icon for **Pinned Folders**, **Frequent Folders**, **New
  Window** and **New Tab**.
- Use the **Services** menu of other apps, a `macexplorer://` link or the `mxopen` command (see
  [Automation](13-automation.md)).

> **Coming from Windows.** macOS has no Windows key shortcuts, so Win+E becomes ⌥⌘E. If you
> use a PC keyboard with your Mac, its Windows key acts as ⌘ Command and its Alt key as ⌥
> Option, so you press Alt+Windows+E there.

## Update or uninstall

**To update**, let MacExplorer do it: at the first launch it asks whether it may check for updates
automatically (once a day; you can change this in **Settings ▸ Advanced ▸ Updates**), and
**MacExplorer ▸ Check for Updates…** checks at once. When a new version is available, MacExplorer
shows what is new and offers:

- **Install and Relaunch**: MacExplorer downloads the new version, checks that it is complete and
  signed like your copy, quits and opens again as the new version. If you installed it with
  Homebrew, Homebrew installs the update instead.
- **Remind Me Later**: asks again tomorrow.
- **Skip This Version**: no more automatic reminders for this version (Check for Updates… still
  offers it).

You can also replace the app in the Applications folder with the new version yourself, run
`brew upgrade --cask macexplorer`, or run `make install` again for a copy built from source (such
a copy doesn't check for updates). Your settings, pinned folders, view settings and session are
kept.

**To uninstall**, choose **Help ▸ Uninstall MacExplorer…** (also in **Settings ▸ Advanced ▸
Maintenance**). This is the most thorough way. It:

1. restores Finder as the default file manager and sends reveal requests to Finder again,
2. stops opening MacExplorer at login and removes its helper,
3. removes MacExplorer from the list of apps that open folders,
4. resets MacExplorer's privacy permissions,
5. with **Also remove my data** checked, removes your settings, pins, history and caches,
6. moves the app to the Trash.

From the source folder, `make uninstall` runs the same reset (steps 1 to 4) and removes the
installed app; `make uninstall PURGE=1` also removes your settings, data, caches and logs. If you
delete the app by hand instead, click **Restore Finder** first (see
[above](#open-folders-in-macexplorer-instead-of-finder)) while MacExplorer is still the
default file manager. More in [Troubleshooting](../TROUBLESHOOTING.md).

## Next steps

- [Navigating](02-navigation.md): the address bar, the navigation pane, Home and This Mac.
- [Working with files and folders](05-files-and-folders.md): Cut, Copy and Paste with ⌘X, ⌘C and ⌘V.
- [Using MacExplorer instead of Finder](11-mac-and-finder.md#using-macexplorer-instead-of-finder):
  living with Finder; the same chapter has a table of Windows habits.

---

Next: [2. Navigating](02-navigation.md) · [Contents](../USER_GUIDE.md)
