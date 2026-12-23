# Keyboard

[User Guide](../USER_GUIDE.md) › Keyboard

Everything in MacExplorer works with the keyboard. This chapter explains the Mac key symbols, the two shortcut presets, how to move around without a mouse, type-to-select and how to change any shortcut. The complete, generated list of shortcuts is in [Keyboard Shortcuts](../KEYBOARD_SHORTCUTS.md).

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return; the table in [Mac keys for Windows users](#mac-keys-for-windows-users) explains every symbol. Shortcuts are those of the default **Windows** keyboard preset unless a table says otherwise.

**In this chapter**

- [Mac keys for Windows users](#mac-keys-for-windows-users)
- [The two presets: Windows and Finder-compatible](#the-two-presets-windows-and-finder-compatible)
- [The most used shortcuts](#the-most-used-shortcuts)
- [Find a command or folder](#find-a-command-or-folder)
- [Working without the mouse](#working-without-the-mouse)
- [Type-to-select](#type-to-select)
- [Customizing shortcuts](#customizing-shortcuts)
- [Keyboard layouts](#keyboard-layouts)
- [Finding and checking shortcuts](#finding-and-checking-shortcuts)

## Mac keys for Windows users

| Symbol | Key | Windows counterpart |
|---|---|---|
| ⌘ | Command | Ctrl in most shortcuts |
| ⌥ | Option | Alt in most shortcuts |
| ⌃ | Control | Ctrl in a few shortcuts (views, tabs) |
| ⇧ | Shift | Shift |
| ↩ | Return | Enter |
| ⌫ | Delete (deletes to the left) | Backspace |
| ⌦ | Forward Delete (fn-Delete on compact keyboards) | Delete |
| ⎋ | Escape | Esc |
| ⇥ | Tab | Tab |
| fn | fn or Globe key | none; on most Mac keyboards it makes the top row act as F1–F12 |

The rule of thumb: **a Windows shortcut with Ctrl becomes the same shortcut with ⌘ Command**. Ctrl+C, Ctrl+X and Ctrl+V are ⌘C, ⌘X and ⌘V. The function keys work as on Windows (F2 renames, F5 refreshes, F6 moves between areas), but on most Mac keyboards you press them together with fn (fn F2) unless System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Function Keys uses them as standard function keys.

## The two presets: Windows and Finder-compatible

MacExplorer ships two complete sets of shortcuts. Choose one in **Settings ▸ Keyboard ▸ Keyboard shortcuts:**

- **Windows** (the default): File Explorer's shortcuts with ⌘ in place of Ctrl. ↩ Return opens, ⌫ Delete goes back, ⌘1 to ⌘9 select tabs.
- **Finder-compatible**: for people who are used to Finder. ↩ Return renames, ⌘1 to ⌘4 switch views, ⌘R shows the original of an alias.

Both presets are identical except for these commands:

| Command | Windows preset | Finder-compatible preset |
|---|---|---|
| Open | ⌘O, ⌘↓, ↩ Return, Enter | ⌘O, ⌘↓ |
| Rename | F2 | F2, ↩ Return |
| Back | ⌘[, ⌘←, ⌫ Delete | ⌘[, ⌘← |
| Redo | ⇧⌘Z, ⌘Y | ⇧⌘Z |
| Quick Look | Space | Space, ⌘Y |
| Quick Look in Full Screen | none | ⌥Space |
| Toggle Selection of Focused Item | ⌥Space | ⇧Space |
| Open File Location (the original of an alias) | ⌥⌘R | ⌘R |
| Refresh | ⌘R, F5 | ⌥⌘R, F5 |
| Properties… | ⌘I, ⌥↩ | ⌘I, ⌥↩, ⌃⌘I |
| Copy as Path | ⇧⌘C, ⌥⌘C | ⌥⌘C |
| Go ▸ This Mac | none | ⇧⌘C |
| Reopen Closed Tab | ⇧⌘T | none |
| Always Show Tab Bar | none | ⇧⌘T |
| Tab 1 … Tab 9 | ⌘1 … ⌘9 | none |
| Large Icons, Details, List, Extra Large Icons | ⌃⇧2, ⌃⇧6, ⌃⇧5, ⌃⇧1 | the same plus ⌘1, ⌘2, ⌘3, ⌘4 |
| Move to Trash | ⌘⌫, ⌦ | ⌘⌫, ⌦ (outside the Trash) |
| Delete Permanently… | ⌥⌘⌫, ⇧⌦; in the Trash also ⌘⌫ and ⌦ | ⌥⌘⌫, ⇧⌦ (outside the Trash) |
| Restore (in the Trash) | none | ⌘⌫ |
| Sort By (⌃⌥⌘ + digit) | 1 Name, 2 Date Modified, 3 Type, 4 Size, 5 Date Created, 6 Tags, 7 Date Added | 1 Name, 2 Type, 3 Date Last Opened, 4 Date Added, 5 Date Modified, 6 Size, 7 Tags |
| Group By (⌃⌘ + digit) | the same digits as Sort By | the same digits as Sort By |

Four settings belong to the preset and change with it: *Return key renames (like Finder)*, *Delete key (⌫) in the file list:*, *⌘Y:* and *⌥-double-click:*. You can also set each of them on its own in Settings ▸ Keyboard.

**Switching presets.** When you choose the other preset, MacExplorer lists the shortcuts that will change and asks *Switch to the "Finder-compatible" shortcuts?* Switching removes your own shortcut changes and sets the four linked settings to the new preset's values. Edit ▸ Undo takes the switch back once.

## The most used shortcuts

These work in the Windows preset; the menus always show the keys of your current setup.

| Action | Mac | Windows |
|---|---|---|
| Copy, cut, paste | ⌘C, ⌘X, ⌘V | Ctrl+C, Ctrl+X, Ctrl+V |
| Move the copied items here | ⌥⌘V (Move Item Here) | none |
| Paste as alias (shortcut) | ⌃⌘V (Paste Alias) | Paste shortcut |
| Undo, redo | ⌘Z, ⇧⌘Z or ⌘Y | Ctrl+Z, Ctrl+Y |
| Select all, none, invert | ⌘A, ⌥⌘A, ⌥⇧⌘A | Ctrl+A |
| Rename | F2 | F2 |
| New folder | ⇧⌘N | Ctrl+Shift+N |
| Properties | ⌘I or ⌥↩ | Alt+Enter |
| Move to Trash | ⌘⌫ or ⌦ | Delete |
| Delete permanently | ⌥⌘⌫ or ⇧⌦ | Shift+Delete |
| Duplicate | ⌘D | none (Ctrl+D deletes on Windows) |
| Copy as Path | ⇧⌘C | Ctrl+Shift+C |
| Back, forward, up | ⌘[, ⌘], ⌘↑ (also ⌘← and ⌘→ in the file list) | Alt+Left, Alt+Right, Alt+Up |
| Address bar | ⌘L | Alt+D, Ctrl+L |
| Address history | F4 | F4 |
| Search | ⌘F or F3 | Ctrl+F, F3 |
| Find a command, folder or setting | ⌥⌘P | none |
| Refresh | ⌘R or F5 | F5 |
| New window, new tab, close tab | ⌘N, ⌘T, ⌘W | Ctrl+N, Ctrl+T, Ctrl+W |
| Next, previous tab | ⌃⇥, ⌃⇧⇥ (also ⇧⌘], ⇧⌘[) | Ctrl+Tab, Ctrl+Shift+Tab |
| Two folders side by side | ⌥⇧⌘S | none |
| Copy, move to the other side | ⌥⇧⌘K, ⌥⇧⌘M | none |
| Workspace 1 to 9 | ⌥⇧⌘1 … ⌥⇧⌘9 | none |
| In a comparison: previous, next difference | ⌥⌘↑, ⌥⌘↓ | none |
| In a comparison: copy to the left, to the right | ⌥⌘←, ⌥⌘→ | none |
| Views | ⌃⇧1 … ⌃⇧8 | Ctrl+Shift+1 … 8 |
| Navigation pane, preview pane, details pane | ⌃⌘S, ⇧⌘P, ⌥⌘I | Alt+P (preview), Alt+Shift+P (details) |
| Quick Look | Space | none |
| Open in a new tab, new window | ⌘↩, ⌥⌘↩ | none |
| Open MacExplorer from any app | ⌥⌘E | Windows key + E |
| MacExplorer Help | F1 (⇧⌘/, shown as ⌘?, opens the Help menu with its search field) | F1 |

Shortcuts with ⇧⌘3, ⇧⌘4 and ⇧⌘5 stay the macOS screenshot keys; that is why the views use ⌃⇧ and digits. The full list, grouped like the menus, is in [Keyboard Shortcuts](../KEYBOARD_SHORTCUTS.md).

## Find a command or folder

**Go ▸ Find Command or Folder…** (⌥⌘P) is one search field for everything MacExplorer can do or open. It works like Spotlight, but only for MacExplorer: type a few letters, press ↩, done. You don't need to know the menu or the shortcut. Other apps call this a *command palette*.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/command-finder-dark.png">
  <img src="../images/command-finder-light.png" alt="The Find Command or Folder panel over a window: the typed text new, below it the matching commands with their menu and shortcut, and a line at the bottom that names the keys">
</picture>

| You type | You get |
|---|---|
| `rename`, `ren`, `nf` | Commands: the start of a word or the first letters of the words are enough (`nf` finds New Folder) |
| `downloads` | The folder; ↩ opens it here, ⌘↩ in a new tab |
| `dark` | The setting, or the place in macOS where it is |
| the name of a tab, workspace, drive, tag, favorite or saved search | That tab, workspace, drive … |
| `~/Doc`, `C:\`, `\\server\share`, `smb://…` | The same folders and completions as in the address bar |

- **Both languages and Windows words work.** "Eigenschaften" finds Properties, "Recycle Bin" finds the Trash. Upper and lower case and accents don't matter, and a small slip is forgiven.
- **Commands act on what you selected before you opened the panel.** A command that doesn't fit is dimmed, and the line at the bottom says why. Commands that ask before they do something still ask.
- **The shortcut is shown on the right**, so you can learn the ones you use often.
- **The empty field** offers what you used last and what fits your selection.
- **The last entry, Search for "…"**, searches the current folder for the text. The panel itself never searches your disk.

| Key | What it does |
|---|---|
| ↑, ↓, Page Up, Page Down | Move the mark |
| ⌘↑, ⌘↓ | First and last entry |
| ↩ | Run or open |
| ⌘↩ | Open a folder in a new tab |
| ⇥, or → at the end of the text | Put the path of the marked folder into the field and go on typing |
| ⎋, a click outside, or ⌥⌘P again | Close; the keyboard is back where it was |

MacExplorer remembers on this Mac which entries you used, never what you typed. Turn off **Settings ▸ Privacy ▸ Save search history** to stop that; **Clear MacExplorer History…** removes it.

## Working without the mouse

| To… | Press |
|---|---|
| Move between the areas of a window (tabs, address bar, command bar, navigation pane, file list, details or preview pane, status bar) | F6 and ⇧F6 (⇥ Tab and ⇧⇥ work too) |
| Type a path or address | ⌘L, type, ↩ Return |
| Open the context menu of the focused item, tab, folder or column header | ⇧⌘M, ⇧F10 or ⌃↩ |
| Run any menu command by name | ⇧⌘/ opens the Help menu with its search field; type a few letters, choose the command |
| Move to the menu bar (Windows F10) | ⌃F2 (fn-⌃F2 on laptops), set in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Keyboard ▸ *Move focus to the menu bar* |
| Move the focus without changing the selection | ⌥ and the arrow keys; ⌥Space adds or removes the focused item |
| Select a range | ⇧ and the arrow keys, ⇧Home/⇧End, ⇧Page Up/⇧Page Down |
| Expand or collapse a folder in Details or the navigation pane | → and ←; ⌥→ and ⌥← expand or collapse everything below |
| Stop loading a slow folder | ⌘. or ⎋ Escape |

Help ▸ Search replaces the Windows Alt key tips: every command is in the menu bar, so typing its name finds it. Turn on **System Settings ▸ Keyboard ▸ Keyboard navigation** so that ⇥ Tab also reaches every button. The help page *Using MacExplorer without a mouse* (Help ▸ MacExplorer Help) lists a keyboard path for every mouse action; the [Accessibility](12-accessibility.md) chapter has more.

## Type-to-select

When the file list, the navigation pane or the tab bar has the focus, typing the first letters of a name selects the matching item, as on Windows.

- MacExplorer searches from the first item in the current sort order and selects the first name that starts with what you typed. Case and accents don't matter, and the name is matched as displayed.
- Letters typed within the **type-ahead delay** (1 second by default) extend the search; after a pause a new search starts. Change the delay in **Settings ▸ Accessibility ▸ Type-ahead delay:** (0.5 to 5 seconds).
- Typing the same letter again moves to the next item that starts with it.
- Space is part of the search only while you are typing a name; otherwise Space opens Quick Look.
- Items inside collapsed groups are skipped.

To make typing go to the search box instead, set **Settings ▸ View ▸ When typing into list view:** to *Automatically type into the search box*.

## Customizing shortcuts

Open **Settings ▸ Keyboard**. Under **Customize shortcuts** is a searchable list of every command with its shortcut and its Windows equivalent.

**To change a shortcut:**

1. Type part of the command's name into **Search commands**, or scroll to it.
2. Select the command and click its shortcut field (or **Change Shortcut**).
3. Press the new keys. ⎋ Escape cancels, ⌫ Delete removes the shortcut.
4. If another command already uses the keys, MacExplorer asks *"⌘E is used by Eject."* **Replace** moves the keys to your command.

Changed commands are marked **Custom**. Select one to **Restore Default Shortcut**, or use **Remove Shortcut** to leave a command without keys (it stays in the menus). **Add Shortcut** gives a command a second shortcut. **Reset to Preset…** removes all your changes at once; Edit ▸ Undo takes that back.

For a few commands without a shortcut MacExplorer suggests one when you start recording (for example ⌃⇧⌘T for Open in Terminal); press ↩ Return to accept it or type other keys.

Good to know:

- **App Shortcuts from macOS.** Shortcuts you define in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts also work in MacExplorer and replace its own shortcut for that menu item. They appear as *Set by macOS (App Shortcuts)* and are changed in System Settings. macOS matches them by menu title, so a shortcut defined for "Duplicate" doesn't work while MacExplorer runs in German.
- **VoiceOver.** If VoiceOver is on, MacExplorer offers to avoid the ⌃⌥ keys that VoiceOver uses: with **Avoid VoiceOver keys (⌃⌥)**, Sort By uses ⌥⌘1 to ⌥⌘7 instead of ⌃⌥⌘1 to ⌃⌥⌘7.
- **⌘9 selects the last tab** makes ⌘9 work like in browsers instead of selecting tab 9.
- **Global shortcuts** (Open MacExplorer from anywhere, default ⌥⌘E; Search in MacExplorer from anywhere, off) are set in **Settings ▸ General ▸ Global shortcuts** and need ⌘ or ⌃. macOS hands a global shortcut to MacExplorer before any app sees it, MacExplorer's own windows included, so no MacExplorer command uses ⌥⌘E: Eject All is ⌥⇧⌘E. A global shortcut can't be set to keys that a MacExplorer command already uses.
- Your shortcuts are part of an exported settings file (the *Keyboard Shortcuts* section), see [Settings](09-settings.md#exporting-and-importing-settings).

## Keyboard layouts

Shortcuts adapt to your keyboard layout, and the menus always show the keys to press on your keyboard.

- **German keyboard**: Back is ⌘Ö, Forward ⌘Ä, previous and next tab ⇧⌘Ö and ⇧⌘Ä (⌃⇥ and ⌃⇧⇥ work on every keyboard). The status bar is ⌘ß, and the Help menu key (⇧⌘/, ⌘?) is ⇧⌘ß.
- **AZERTY and other layouts with symbols on the number row**: shortcuts with digits (⌘1 to ⌘9 for tabs, ⌃⇧1 to ⌃⇧8 for views, the Sort By and Group By digits) work by key position, like on Windows: on a French keyboard, ⌘ with the "& 1" key selects the first tab without ⇧ Shift. This never interferes while you type text that is still being composed.

## Finding and checking shortcuts

| Help menu item | What it shows |
|---|---|
| **Help ▸ Keyboard Shortcuts** | Every shortcut of your setup with its Windows equivalent and where it works. Type into the search field to filter; ⌘P prints the list. |
| **Help ▸ Shortcut Diagnostics…** | The keys that trigger each shortcut on your keyboard, and which ones can't be typed on your layout or are taken by macOS or VoiceOver. Under *Test a key*, press a shortcut to see which keys macOS reports and what it runs; **Show only problems** filters the list, **Copy Report** copies it. |
| [Keyboard Shortcuts](../KEYBOARD_SHORTCUTS.md) | The generated reference of both presets, grouped like the menus |

If a shortcut doesn't do anything, see [Troubleshooting](../TROUBLESHOOTING.md#a-keyboard-shortcut-does-not-work).

---

Previous: [9. Settings](09-settings.md) · Next: [11. MacExplorer, macOS and Finder](11-mac-and-finder.md) · [Contents](../USER_GUIDE.md)
