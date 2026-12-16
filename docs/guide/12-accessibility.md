# Accessibility

[User Guide](../USER_GUIDE.md) › Accessibility

MacExplorer works with VoiceOver, Voice Control, Switch Control, Full Keyboard Access and the display settings of macOS. **Settings ▸ Accessibility** holds the options MacExplorer decides itself; everything else stays in **System Settings ▸ Accessibility**, which **Open System Accessibility Settings…** at the bottom of the tab opens for you.

The same topics are in the app: **Help ▸ MacExplorer Help** (F1), page *Accessibility*.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⇥ Tab, ⌫ Delete, ⌦ Forward Delete. VO means the VoiceOver keys (⌃⌥ by default). Shortcuts are those of the default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Using MacExplorer with VoiceOver](#using-macexplorer-with-voiceover)
- [Using MacExplorer without a mouse](#using-macexplorer-without-a-mouse)
- [Voice Control and Switch Control](#voice-control-and-switch-control)
- [Using a trackpad or one-button mouse](#using-a-trackpad-or-one-button-mouse)
- [Seeing the screen](#seeing-the-screen)
- [Hearing](#hearing)
- [Known limitations](#known-limitations)
- [Reporting a barrier](#reporting-a-barrier)

## Using MacExplorer with VoiceOver

### The parts of a window

A MacExplorer window has these areas, in the order **F6** visits them (⇧F6 goes backwards):

1. the tab bar
2. the address bar and the search field
3. the command bar
4. the navigation pane
5. the file list
6. the details pane or the preview pane
7. the status bar

### What VoiceOver reads

VoiceOver reads each item as its name, then its kind and the most useful properties (for example size and date in the Details view), then states such as "cut", "hidden", "locked" or its tag colors. In **Settings ▸ Accessibility ▸ VoiceOver** you choose:

| Setting | Default | Effect |
|---|---|---|
| Item descriptions: | Standard | *Brief* reads less, *Full* reads every column |
| Speak file name extensions | On | Turn off to hear "Report" instead of "Report.pdf" |

### Rotor and actions

- The rotor (VO-U) lists the headings (Home sections, groups, Gallery months), the selected items and the cut items.
- VO-⌘-Space on an item lists its actions: Open, Quick Look, Open in New Tab (for folders), Rename, Copy, Cut, Copy as Path, Move to Trash, Properties and Show Context Menu.
- Tabs have the actions Close Tab, Duplicate Tab, Close Other Tabs, Move Tab to New Window, Move Tab Left and Move Tab Right.

### Announcements

MacExplorer tells you what it did, for example "3 items cut", "Moved 3 items to Archive" or "Renamed to report-final.docx", the number of search results and the progress of long operations. Turn each kind on or off in **Settings ▸ Accessibility ▸ VoiceOver**:

| Setting | Default |
|---|---|
| Announce file operations | On |
| Announce progress every 25 percent | Off |
| Announce folder changes | On |
| Announce search results | On |
| Announce selection changes | On |
| Post announcements for other screen readers | Off |

### VoiceOver keys and shortcuts

VoiceOver uses ⌃⌥ (⌃ Control and ⌥ Option) for its own commands, and so do MacExplorer's Sort By shortcuts (⌃⌥⌘1 to ⌃⌥⌘7). When VoiceOver is running, Settings ▸ Keyboard offers to turn on **Avoid VoiceOver keys (⌃⌥)**; Sort By then uses ⌥⌘1 to ⌥⌘7. Shortcuts that VoiceOver would catch first are marked *VoiceOver: press VO-Tab first* in the shortcut editor.

### A short tour

1. Press **⌘L**, type `~/Downloads` and press **↩ Return**. VoiceOver says "Downloads" and the number of items; the focus is on the first item.
2. Select a file and press **⌘C**. Go back with **⌘[**, open another folder and press **⌘V**. If the folder already has a file with that name, the Replace or Skip Files dialog opens with Skip focused.
3. Press **F2** to rename. An invalid character is announced and the field stays open.
4. Press **⌘⌫** (⌘ Command-Delete) to move the item to the Trash, and **⌘Z** to get it back; the item is focused again.
5. Press **⌘F**, type a word and press **⇥ Tab** to move into the results (↓ opens the suggestions).
6. Press **⌘T** for a new tab, **⌃⇥** (Control-Tab) to switch tabs and **⌘W** to close one.

## Using MacExplorer without a mouse

Everything in MacExplorer works with the keyboard.

- **F6** and **⇧F6** move between the areas of a window.
- Turn on **System Settings ▸ Keyboard ▸ Keyboard navigation** so that ⇥ Tab and ⇧⇥ also reach every button. **Full Keyboard Access** (System Settings ▸ Accessibility ▸ Keyboard) works too and adds its own focus ring and commands.
- **⇧⌘M** opens the context menu of the focused item, tab, folder or column header.
- **⇧⌘/** (shown as ⌘? in the Help menu) opens the Help menu with its search field: type a command name to find and run any menu command. F1 opens MacExplorer Help directly.
- **⌃F2** (fn-⌃F2 on laptops) moves the focus to the menu bar, like F10 on Windows; MacExplorer leaves this system shortcut to macOS (see [Menu bar focus](../features/commands-and-keyboard.md#cmd-350)).
- Buttons that appear when you point at something (the close button of a tab, the buttons on Home cards) also appear when that element has the keyboard focus.
- Pop-up descriptions appear when the keyboard focus rests on an item for a second (**Show pop-up descriptions for the keyboard focus**, on by default). The details pane (⌥⌘I) shows the same information.

### Keyboard alternatives for mouse actions

| With the mouse | With the keyboard |
|---|---|
| Selecting with a rubber band | ⇧ and the arrow keys, ⇧Home/⇧End, ⇧Page Up/⇧Page Down; ⌘A selects all, ⌥⌘A none, ⌥⇧⌘A inverts |
| ⌘-click to add or remove one item | ⌥ and the arrow keys move the focus without changing the selection; ⌥Space adds or removes the focused item |
| Dragging to move | ⌘X, then ⌘V at the destination; or Edit ▸ Move To; or ⌘C, then ⌥⌘V (Move Item Here) |
| ⌥-dragging to copy | ⌘C, then ⌘V; or Edit ▸ Copy To |
| ⌥⌘-dragging to make an alias | ⌘C, then Paste Alias (⌃⌘V); or Create Alias (⌃⌘A) |
| Dropping onto a tab or a folder in the navigation pane | Edit ▸ Move To and Copy To list the folders of the other tabs, the pinned folders and the recent destinations first |
| Dropping onto an app | File ▸ Open With |
| Dropping onto the Trash | ⌘⌫ or ⌦ |
| Dragging a tab to reorder it | Window ▸ Move Tab Left and Move Tab Right (⌃⇧Page Up, ⌃⇧Page Down) |
| Tearing a tab out, merging windows | Window ▸ Move Tab to New Window; Window ▸ Merge All Windows |
| Dragging or double-clicking a column divider | Size Column to Fit in the column header's menu (focus the header, then ⇧⌘M); Size All Columns to Fit (⌃+); the width in Choose Details |
| Clicking a column header to sort | View ▸ Sort By, or ⌃⌥⌘1 to ⌃⌥⌘7 |
| Clicking a chevron in the address bar | Move the focus to the address bar (F6), ← and → between segments, ↓ opens the subfolder menu |
| Dragging a pane divider | View ▸ Navigation Pane ▸ Make Navigation Pane Wider / Narrower and View ▸ Make Details Pane Wider / Narrower (give them a shortcut in Settings ▸ Keyboard) |
| Middle-clicking a folder for a new tab | ⌘↩ opens it in a new tab, ⌥⌘↩ in a new window |
| Slowly clicking a name to rename | F2 |
| Swiping back and forward on the trackpad | ⌘[ and ⌘] (⌘← and ⌘→ in the file list), ⌘↑ goes up |
| The icon size slider, ⌘-scrolling | ⌘+ and ⌘− (Zoom In, Zoom Out) |
| Dragging items into another app | ⌘C here, then paste in the other app |

The complete table (34 actions, with the keys of your own setup) is on the help page *Using MacExplorer without a mouse*. All shortcuts are in [Keyboard Shortcuts](../KEYBOARD_SHORTCUTS.md); see also [Keyboard](10-keyboard.md#working-without-the-mouse).

### Type-ahead and timing

Typing the first letters of a name selects it. The letters you type within **Settings ▸ Accessibility ▸ Type-ahead delay:** (1 second by default, up to 5 seconds) count as one name; while Slow Keys is on, the delay is at least three seconds. Held keys don't repeat type-ahead. Nothing in MacExplorer requires a timed double action.

## Voice Control and Switch Control

**Voice Control.** Every button can be clicked by the name its tooltip shows: "Click Back", "Click Up", "Click New Tab", "Click Close Tab", "Click See more". Items are clicked by their name, with or without the extension: "Click Quarterly Report". "Show numbers" and "Show grid" work everywhere.

- Cut and paste by voice: "Click Quarterly Report", "Press Command X", "Click Archive" (in the navigation pane), "Press Command V".
- Rename by voice: "Right-click Quarterly Report", "Click Rename", dictate the name, "Press Return".
- Instead of dragging, use cut and paste, or turn on **Settings ▸ Keyboard ▸ Always ask what to do when dropping**.

**Switch Control.** Scan to an item and open its actions to cut, copy, rename or open it. Nothing in MacExplorer needs hovering, dragging or a timed double action.

**Accessibility Keyboard and Dwell.** Resting over an item never starts anything but a click. Turn off **Settings ▸ Accessibility ▸ Rename by clicking a selected name** if a second dwell click should not start a rename.

## Using a trackpad or one-button mouse

- ⌃-click (Control-click) or a two-finger click opens the context menu wherever a right-click does.
- ⌘-click a folder in the navigation pane, an address bar segment, a Home tile or a tag to open it in a new tab (the Windows middle-click); ⌘-double-click an item in the list for the same.
- To close a tab, use its × button, ⌘W or its context menu.
- Instead of the Windows right-drag menu, hold ⌃⌥ when you drop, or turn on **Always ask what to do when dropping**.
- **Spring-loading:** (Settings ▸ Accessibility) follows the system by default; choose *Space bar only* so that folders open during a drag only when you press Space, or *Off*.
- **Drag label size:** follows the pointer size by default; choose *Large* for a bigger label next to the pointer.

## Seeing the screen

| Need | What to use |
|---|---|
| Bigger text | **View ▸ Text Size ▸ Bigger** (⌃⌘+) and **Smaller** (⌃⌘−), or **Settings ▸ Accessibility ▸ Text size:** with *Follow system* (default) or a custom size from 85 % to 225 %. It changes the text of the file list, the panes and the address bar. |
| Bigger icons | **View ▸ Zoom In** (⌘+), **Zoom Out** (⌘−), **Actual Size** (⌘0). |
| Bigger sidebar | The navigation pane follows **System Settings ▸ Appearance ▸ Sidebar icon size**. |
| More contrast | **Increase Contrast** and **Reduce Transparency** of macOS are followed everywhere. **Settings ▸ Accessibility ▸ Increase text contrast:** can raise the text contrast also without them (*Always*). |
| Not relying on color | With **Differentiate without color** turned on in macOS, every state MacExplorer shows by color (tags, sync states, cut items) also gets a symbol or text. Errors always have an icon and a message. |
| A dark screen | **Dark Mode** is fully supported. Thumbnails and previews keep their original colors and are never tinted. |
| Less motion | **Reduce Motion** turns off animations. **Settings ▸ Accessibility ▸ Reduce motion:** *Always* turns them off for MacExplorer only. |
| Scroll bars | MacExplorer follows **System Settings ▸ Appearance ▸ Show scroll bars**. |
| Magnification | macOS **Zoom** with *Follow keyboard focus* follows the focused item, tab or address bar segment, and the insertion point while you rename or type a path. |

**Invert Colors and color filters.** *Invert colors* (System Settings ▸ Accessibility ▸ Display) is a filter over the whole display. macOS offers apps no way to exclude a view from it, so photos, thumbnails and previews are inverted too, and MacExplorer has no "Keep photos in original colors" option. If you use Invert Colors to get a dark screen, try **Dark Mode** instead: it darkens MacExplorer while thumbnails and previews keep their colors. Color filters also apply to the whole screen; MacExplorer never shows information by hue alone.

### Badges with Differentiate without color

Turn on **System Settings ▸ Accessibility ▸ Display ▸ Differentiate without color** (or **Increase Contrast**) to see these badges. VoiceOver always reads the state, with or without the badge.

| Badge | Shown on | Meaning | Without the setting |
|---|---|---|---|
| Scissors | an item's icon | The item is cut and moves when you paste. The status bar also says how many items are cut. | a faded icon and name |
| Eye with a slash | an item's icon | The item is hidden; it is listed because **View ▸ Show ▸ Hidden Items** is on. | a faded icon and name |
| Archive box | an item's icon | The item is compressed (the Attributes column says so, too). | a blue name |
| Lock | an item's icon | The item is encrypted (the Attributes column says so, too). | a green name |
| Shapes instead of dots | the tags of an item | One shape per tag color: red circle, orange square, yellow triangle, green diamond, blue hexagon, purple star, gray ring. The Tags column and the tooltip name the tags. | colored dots |

Some signals never depend on color, with or without the setting: the cloud status symbols have different shapes (cloud, outlined check mark, filled check mark, two arrows, warning triangle) and the Status column names them; a drive that is almost full shows a warning triangle and "Low disk space"; errors in File Operations show a warning triangle and a message; File Conflicts writes "newer" and "larger"; and matched letters in search results are underlined and bold.

## Hearing

- Videos in the preview pane and in Quick Look show their subtitles and captions; the system caption style applies.
- No information is given by sound alone. When MacExplorer beeps because something isn't possible, it also shows a message in the status bar or next to the item. With **System Settings ▸ Accessibility ▸ Audio ▸ Flash the screen when an alert sound occurs**, the screen flashes as well.
- Sound effects can be turned off in **Settings ▸ General ▸ Notifications and sounds**.

## Known limitations

MacExplorer aims to be fully usable with the keyboard, VoiceOver, Voice Control and Switch Control, and to follow the display settings of macOS. Known limitations:

- Menus, system dialogs and the Quick Look window don't grow with MacExplorer's text size. Use the system text size or Zoom for them.
- How accessible the content of a preview is depends on the Quick Look extension for that file type, which comes from macOS or from another app.
- The colors used with Increase Contrast have not yet been measured with every display setting.
- Some system settings MacExplorer follows (pointer size, the sidebar icon size, Slow Keys) are read from private macOS preferences and may stop being followed in a future macOS version.
- Invert Colors can't be turned off for thumbnails and previews (see [Seeing the screen](#seeing-the-screen)).

## Reporting a barrier

If something can't be done with your assistive technology, choose **Help ▸ Collect Diagnostics…**, keep the report, and describe what you tried, what you expected and what happened. See [Troubleshooting](../TROUBLESHOOTING.md#reporting-a-problem).

---

Previous: [11. MacExplorer, macOS and Finder](11-mac-and-finder.md) · Next: [13. Automation](13-automation.md) · [Contents](../USER_GUIDE.md)
