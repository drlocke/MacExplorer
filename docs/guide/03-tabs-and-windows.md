# Tabs and windows

[User Guide](../USER_GUIDE.md) › Tabs and windows

Every MacExplorer window has tabs, like File Explorer on Windows 11. Use tabs to keep several
folders at hand, and windows to see folders side by side. When you quit, MacExplorer remembers
all of them.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape,
> ⇥ Tab, ⇞ Page Up and ⇟ Page Down (fn-↑ and fn-↓ on laptops). Shortcuts are those of the
> default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Tabs at a glance](#tabs-at-a-glance)
- [Open a tab](#open-a-tab)
- [Switch between tabs](#switch-between-tabs)
- [Close tabs](#close-tabs)
- [Reopen closed tabs and windows](#reopen-closed-tabs-and-windows)
- [Duplicate, reorder and move tabs](#duplicate-reorder-and-move-tabs)
- [Drop files on a tab](#drop-files-on-a-tab)
- [Tab titles and many tabs](#tab-titles-and-many-tabs)
- [Two folders side by side](#two-folders-side-by-side)
- [Workspaces: save sets of tabs](#workspaces-save-sets-of-tabs)
- [Windows](#windows)
- [Folders from other apps](#folders-from-other-apps)
- [When you quit: session restore](#when-you-quit-session-restore)
- [Settings for tabs and windows](#settings-for-tabs-and-windows)

## Tabs at a glance

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/address-bar-dark.png">
  <img src="../images/address-bar-light.png" alt="The tab bar at the top of the window with the Documents tab and the + button">
</picture>

The tabs sit at the very top of the window, next to the red, yellow and green window buttons.
Each tab is a complete browser of its own: it has its own location, its own Back and Forward
history, its own selection, search and filters. The way a folder looks (its layout, sorting and
columns) belongs to the folder, not to the tab, so a folder looks the same in every tab.

| Task | Keys | Mouse |
|---|---|---|
| New tab | ⌘T | **+** at the end of the tab bar, or middle-click the empty tab bar |
| Open a folder in a new tab | ⌘↩ | ⌘-double-click or middle-click the folder |
| Next tab, previous tab | ⌃⇥, ⌃⇧⇥ (also ⇧⌘], ⇧⌘[) | Click the tab |
| Tab 1 to tab 9 | ⌘1 … ⌘9 | – |
| Close tab | ⌘W | **×** on the tab, or middle-click the tab |
| Reopen the closed tab | ⇧⌘T | Right-click the tab bar ▸ **Reopen Closed Tab** |
| Move the tab left or right | ⌃⇧⇞, ⌃⇧⇟ | Drag the tab |
| Move the tab to a new window | – | Drag the tab out of the tab bar |
| Two folders in this tab | ⌥⇧⌘S | **Two Folders** in the command bar |
| Workspace 1 to 9 | ⌥⇧⌘1 … ⌥⇧⌘9 | Click it in the navigation pane |

## Open a tab

There are many ways to open a tab:

- Press **⌘T**, click **+**, choose **File ▸ New Tab**, or middle-click the empty part of the tab
  bar. The new tab shows your start location (Home, unless you changed it).
- Open a folder in a new tab: select it and press **⌘↩**, **⌘-double-click** it, click it with the
  **middle mouse button**, or right-click it and choose **Open in New Tab**. This works in the
  file list, on Home, This Mac and search results.
- **⌘-click** (or middle-click) an entry of the navigation pane, a breadcrumb in the address bar,
  a tile on Home or a tag.
- In the address bar, finish a typed path with **⌘↩** instead of ↩.
- Right-click the MacExplorer icon in the Dock and choose **New Tab**.

With several folders selected, **Open in New Tab** becomes **Open N Folders in New Tabs** and
opens one tab per folder. Above 15 folders, MacExplorer asks first.

**Where the new tab appears** is set in **Settings ▸ General ▸ Tabs ▸ Open new tabs:** *At the
end* (the default, like Windows) or *Next to the current tab*.

**Background tabs.** A new tab normally becomes the active tab. Turn on **Settings ▸ General ▸
Tabs ▸ Open tabs from middle-click and ⌘-click in the background** to keep looking at the
current tab instead. Holding ⇧ while you click does the opposite of the setting, once.

**What a new tab shows** is set in **Settings ▸ General ▸ New windows and tabs**:

| Setting | Choices | Default |
|---|---|---|
| **Open MacExplorer to:** | Home · This Mac · Home Folder · Desktop · Documents · Downloads · iCloud Drive · Other… | Home |
| **New tabs (⌘T) open:** | The location above · The current folder | The location above |
| **New windows (⌘N) open:** | The current folder · The location above | The current folder |

If the chosen folder is missing (for example on a disconnected drive), MacExplorer opens Home
instead.

## Switch between tabs

- Click a tab.
- **⌃⇥** shows the next tab and **⌃⇧⇥** the previous one; both wrap around at the ends. ⇧⌘] and
  ⇧⌘[ do the same (on a German keyboard ⇧⌘Ä and ⇧⌘Ö).
- **⌘1** to **⌘9** jump to the first nine tabs. To make ⌘9 jump to the last tab instead, as in
  web browsers, turn on **Settings ▸ Keyboard ▸ ⌘9 selects the last tab**.
- **Window ▸ Go to Tab** lists the tab numbers with their shortcuts.
- While the tab bar has the keyboard focus (press F6 until it does), type the first letters of
  a tab's name to select it.

> **Finder-compatible preset.** ⌘1 to ⌘4 switch the layout there, as in Finder, and ⌘1 to ⌘9 do
> not select tabs. Use ⌃⇥ and ⌃⇧⇥, or assign shortcuts in **Settings ▸ Keyboard**.

## Close tabs

- Click the **×** on a tab. It appears on the active tab and on the tab under the pointer.
- Press **⌘W** to close the active tab.
- Click a tab with the **middle mouse button**.
- Right-click a tab and choose **Close Tab**, **Close Other Tabs** or **Close Tabs to the
  Right**.
- **⌥-click** the **×** of a tab to close all other tabs.

Closing never asks for confirmation; you can always reopen the tab (see below). Closing the last
tab closes the window. MacExplorer keeps running in the Dock when its last window is closed.

## Reopen closed tabs and windows

Press **⇧⌘T** or choose **Window ▸ Reopen Closed Tab** to bring back the tab you closed last. It
returns to its window and position, with its history, selection and scroll position. Press again
to reopen the one before; MacExplorer remembers the last 25.

The same command reopens whole windows: after you closed a window, its name is **Reopen Closed
Window**, and the window comes back with all its tabs and its position. Tabs closed together with
**Close Other Tabs** or **Close Tabs to the Right** come back together.

**Reopen Closed Tab** is also in the right-click menus of tabs and of the empty tab bar.
**Clear MacExplorer History…** (in **Settings ▸ Privacy**) empties the list.

> **Finder-compatible preset.** ⇧⌘T shows and hides the tab bar there, as in Finder. Use the
> Window menu to reopen tabs, or assign a shortcut in **Settings ▸ Keyboard**.

## Duplicate, reorder and move tabs

### Duplicate a tab

Right-click a tab and choose **Duplicate Tab** (or **Window ▸ Duplicate Tab** for the active tab).
The copy opens right next to it with the same folder, the same Back and Forward history, the same
selection and search.

### Change the order

- **Drag** a tab left or right. The other tabs make room. Press ⎋ during the drag to cancel.
- Or press **⌃⇧⇞** and **⌃⇧⇟** (**Window ▸ Move Tab Left** and **Move Tab Right**).

### Move a tab to another window

| You want to… | Do this |
|---|---|
| Give a tab its own window | Drag it down out of the tab bar and release it anywhere. Or right-click it ▸ **Move Tab to New Window**. |
| Move a tab into another window | Drag it onto the tab bar of the other window and release it where the gap opens. |
| Put all windows together | **Window ▸ Merge All Windows**: the tabs of all windows move into the front window. |

A moved tab keeps everything: its history, selection, scroll position and search. Dragging the
only tab of a window simply moves the window.

### Drag a tab to another app

Press and hold the **icon** of a tab for half a second, then drag: you drag the tab's folder, as
with the folder icon in the title of other Mac windows. Drop it on Terminal, Mail or any app that
accepts folders. This never moves or deletes the folder.

## Drop files on a tab

Drag files over a tab that is not active, and wait a moment: the tab comes to the front, so you
can drop the files into its folder or into a subfolder. (When you drag items from MacExplorer
itself, press Space or Force Click to switch at once.)

You can also **drop directly on the tab**. The files then go into the tab's current folder, with
the usual rules: moved within the same disk, copied to another disk; hold ⌥ to copy, ⌘ to move,
⌥⌘ to make aliases. ⌘Z undoes it. See [Working with files and folders](05-files-and-folders.md) for the
details.

Special tabs react differently: dropping on a **Trash** tab moves the files to the Trash,
dropping on a **tag** tab adds the tag to the files. Home, This Mac, Network, Gallery and search
results don't accept drops.

## Tab titles and many tabs

- A tab shows the name of its folder or place, with its icon. Point at a tab to see its full
  path.
- **Same names.** When two tabs of a window show different folders with the same name, such as
  two folders called "src", the tabs add the parent folder: **src — ProjectA** and **src —
  ProjectB**. Turn this off in **Settings ▸ General ▸ Tabs ▸ Show the parent folder for tabs
  with the same name**.
- **Full paths.** **Settings ▸ View ▸ Advanced settings ▸ Display the full path in the title bar
  and tabs** shows `/Users/alex/Documents` instead of `Documents`. Combine it with **Settings ▸
  Navigation ▸ Address bar ▸ Show the home folder as ~ in paths** to see `~/Documents`.
- **Many tabs.** Tabs get narrower as you open more. When they no longer fit, arrows appear at
  both ends of the tab bar; click them or scroll with the mouse wheel or trackpad over the tab
  bar. The active tab is always scrolled into view. There is no limit on the number of tabs.

### The tab menus

| Right-click… | Menu |
|---|---|
| A tab | Duplicate Tab · Close Tab · Close Other Tabs · Close Tabs to the Right · Move Tab to New Window · Move Tab Left · Move Tab Right · Copy Address · Pin to Quick Access · New Tab · Reopen Closed Tab |
| The empty tab bar | New Tab · Reopen Closed Tab · Merge All Windows · Always Show Tab Bar |

A double-click on the empty tab bar does what macOS does for a double-click on a window title
(zoom or minimize, as set in **System Settings ▸ Desktop & Dock**). Dragging the empty tab bar
moves the window.

### Hide the tab bar

The tab bar is always visible, even with one tab, because Windows does it that way. To hide it
while a window has only one tab, turn off **View ▸ Always Show Tab Bar** (or **Settings ▸
General ▸ Tabs ▸ Always show the tab bar**). The address bar then moves up next to the window
buttons, and the tab bar reappears as soon as you open a second tab.

## Two folders side by side

To sort files from one folder into another, show both in the same tab: click **Two Folders** in the
command bar, press **⌥⇧⌘S**, or choose **View ▸ Two Folders**. The tab is then titled with both
folders, for example "Downloads | Invoices".

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/two-folders-dark.png">
  <img src="../images/two-folders-light.png" alt="One tab with two folders side by side: Downloads on the left as the active side with a selected invoice, the Invoices folder on the right, and the Copy and Move buttons in the command bar">
</picture>

Each side is a browser of its own, with its path at the top and its status line at the bottom. The
side with the tinted header is the **active side**: the navigation pane, the address bar, the search
box and the details pane act on it. Click in the other side to make it active.

| Task | Keys | Mouse |
|---|---|---|
| Copy the selection to the other side | ⌥⇧⌘K | **Copy →** in the command bar, or drag with ⌥ |
| Move the selection to the other side | ⌥⇧⌘M | **Move →** in the command bar, or drag |
| Go to the other side | ⌥⇧⌘O | Click in it |
| Swap the sides | – | The ⇄ button in the command bar |
| Change the widths | – | Drag the divider; double-click it for two equal halves |
| Back to one folder | ⌥⇧⌘S | **Two Folders** again |

The arrow on **Copy** and **Move** points to the other side. When you switch back to one folder,
the active side stays. The tab keeps both folders when you move it to another window, reopen it, or
quit and start MacExplorer again.

## Workspaces: save sets of tabs

A workspace is a named set of tabs, for example everything you need for your taxes. It remembers
the folders, also the second folder of a split tab, and how each folder looks: layout, sorting,
grouping and columns.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/workspaces-dark.png">
  <img src="../images/workspaces-light.png" alt="The Workspaces section of the navigation pane with Taxes 2026, 3D Printing and Website and their shortcuts; the tabs of Taxes 2026 are open">
</picture>

- **Save**: open the tabs you want, then click **Save Current Tabs** under **Workspaces** at the
  bottom of the navigation pane (click the arrow in front of the title if the section is folded), or
  choose **Window ▸ Workspaces ▸ Save Current Tabs**. Type a name and press ↩.
- **Switch**: click the workspace, press **⌥⇧⌘1** to **⌥⇧⌘9**, or use **Window ▸ Workspaces**. Its tabs
  take the place of the tabs in the window. **⇧⌘T** brings the previous tabs back if they were not
  saved. ⌘-click opens the workspace in a new window.
- **Change what is saved**: opening more tabs or other folders never changes the workspace. When you
  want to keep the changes, right-click it and choose **Update with Current Tabs**.
- **Manage**: the context menu also has **Rename Workspace**, **Symbol**, **Move Workspace Up** and
  **Down**, and **Delete Workspace…**. Deleting never touches your folders and files.

The workspace you are in is shown in bold. To hide the section, turn off **Settings ▸ Navigation ▸
Navigation pane ▸ Show workspaces**.

## Windows

You can open as many windows as you like. Each has its own tabs, size, position and pane widths.

| Task | Command | Keys |
|---|---|---|
| New window | **File ▸ New Window** | ⌘N |
| Open the selected folder in a new window | **File ▸ Open in New Window** | ⌥⌘↩ (or ⌥⌘-double-click) |
| Close the window with all its tabs | **File ▸ Close Window** | ⇧⌘W |
| Close all windows | Hold ⌥ in the File menu: **Close All Windows** | ⌥⌘W |
| Minimize, minimize all | **Window ▸ Minimize** (hold ⌥ for **Minimize All**) | ⌘M, ⌥⌘M |
| Fill the screen (like Maximize on Windows), and back | **Window ▸ Zoom** | – |
| Full screen | **View ▸ Enter Full Screen** | ⌃⌘F |
| Bring a lost window back | **Window ▸ Move Window to Main Display** | – |
| Put all windows on the main display | **Window ▸ Gather Windows** | – |
| Switch to another MacExplorer window | **Window** menu, at the bottom | ⌘\` |

**A new window** shows the folder of the current tab by default, so ⌘N gives you a second view of
the same folder. Choose *The location above* in **Settings ▸ General ▸ New windows (⌘N) open:**
to start new windows at your start location instead.

**Browsing in new windows.** **Settings ▸ General ▸ Browse folders: Open each folder in its own
window** opens every folder you double-click in a new window, as the Windows option does. *Open
each folder in its own tab* does the same with tabs.

**Asking before closing.** Turn on **Settings ▸ General ▸ Tabs ▸ Ask before closing a window
with several tabs** if you want a confirmation ("Close this window with N tabs?").

**Full screen.** In full screen, the tabs, the address bar and the command bar stay visible. To
hide them until you move the pointer to the top of the screen, turn off **Settings ▸ General ▸
Windows and displays ▸ Always show tabs and toolbars in full screen**.

**Window positions.** A new window opens with the size and position you last used on that
display. MacExplorer remembers positions separately for each arrangement of displays, so a
laptop that you connect to a large monitor and disconnect again gets the right window sizes
back. These options are in **Settings ▸ General ▸ Windows and displays**:

| Setting | Default |
|---|---|
| Remember window positions for each display arrangement | On |
| Move windows back when a display is reconnected | On |
| Minimize windows when a display is disconnected | Off |
| Always show tabs and toolbars in full screen | On |

MacExplorer never leaves a window where you cannot reach it: windows that would be off screen
are moved back onto a display, and clicking the Dock icon checks all windows first.

### The Dock icon

- **Click the Dock icon** with no window open: MacExplorer restores a minimized window or opens a
  new one at your start location.
- **Right-click the Dock icon** for **Pinned Folders**, **Frequent Folders**, **New Window**,
  **New Tab**, **Gather Windows** and **Close All Windows**.
- **Drop folders on the Dock icon** to open them in new tabs.

> **Coming from Windows.** On the Mac, closing the last window does not quit an app.
> MacExplorer stays in the Dock (with a dot below its icon) so it can open the next window
> instantly. Quit it with ⌘Q. If you prefer the Windows behavior, turn off **Settings ▸ General
> ▸ Startup and session ▸ Keep running when all windows are closed**.

## Folders from other apps

When another app opens a folder in MacExplorer (Terminal's `open`, Spotlight, the Dock, a
`macexplorer://` link, the Services menu, or any app while MacExplorer is the default file
manager), MacExplorer:

1. switches to a tab that already shows that folder, if there is one,
2. otherwise opens a new tab in the front window,
3. or opens a new window if no window is on the current desktop (Space).

Two settings in **Settings ▸ General ▸ Browse folders** control this: **Switch to a tab that
already shows the folder** and **Open folders from other apps in a new tab** (both on). Files
that other apps ask MacExplorer to show ("Show in Finder") open their folder with the files
selected.

## When you quit: session restore

When you quit MacExplorer and open it again, your windows come back: every window with its tabs
in order, the active tab, the window's position and size (also zoomed, minimized or full-screen
windows), and in every tab the folder, the selection, the scroll position, filters, a running
search and the Back and Forward history.

- A folder that no longer exists is replaced by the nearest folder above it.
- Tabs on a server or a drive that is not connected show **Not connected** with a **Connect**
  button. MacExplorer never connects to servers on its own at launch; it waits until you click.
- Only the visible tabs load right away. The others load when you switch to them, so even many
  windows with many tabs open quickly.
- **Hold ⇧ while MacExplorer starts** to skip the restore once.

If MacExplorer quit unexpectedly and did not restore your windows automatically, the first window
offers: "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?" with
**Reopen Windows**.

The options are in **Settings ▸ General ▸ Startup and session**:

| Setting | Choices | Default |
|---|---|---|
| **Open MacExplorer at login** | On or off | Off |
| **Keep running when all windows are closed** | On or off | On |
| **Reopen windows and tabs:** | Whenever MacExplorer opens · When logging in · Never | Whenever MacExplorer opens |
| **Restore the Back and Forward history of tabs** | On or off | On |
| **Offer to reopen windows after an unexpected quit** | On or off | On |

*When logging in* matches the Windows option *Restore previous folder windows at logon*: your
windows come back after you log in (with **Open MacExplorer at login** on, or when macOS reopens
apps at login), but a normal start opens one fresh window.

## Settings for tabs and windows

All in **Settings ▸ General** (⌘,):

| Section | Settings |
|---|---|
| **New windows and tabs** | Open MacExplorer to · New windows (⌘N) open · New tabs (⌘T) open |
| **Browse folders** | Browse folders (same window, own window, own tab) · Open folders from other apps in a new tab · Switch to a tab that already shows the folder |
| **Tabs** | Always show the tab bar · Open new tabs (at the end, next to the current tab) · Open tabs from middle-click and ⌘-click in the background · Show the parent folder for tabs with the same name · Ask before closing a window with several tabs |
| **Startup and session** | Open MacExplorer at login · Keep running when all windows are closed · Reopen windows and tabs · Restore the Back and Forward history of tabs · Offer to reopen windows after an unexpected quit |
| **Windows and displays** | See [Windows](#windows) |

See [Settings](09-settings.md) for everything else.

---

Previous: [2. Navigating](02-navigation.md) · Next: [4. Views](04-views.md) · [Contents](../USER_GUIDE.md)
