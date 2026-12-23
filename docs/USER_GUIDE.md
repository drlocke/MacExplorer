# MacExplorer User Guide

MacExplorer is a file manager for macOS 26 or later. It works like File Explorer on Windows 11
(tabs, a breadcrumb address bar, Cut, Copy and Paste for files, a preview pane, the eight view
layouts and the Windows keyboard shortcuts) and it looks and behaves like a native Mac app.

This guide is for two kinds of readers:

- **You are switching from Windows.** Your habits work here. The guide explains where the Mac
  differs (the ⌘ Command key, the Trash, aliases, privacy permissions) in notes marked
  **Coming from Windows**.
- **You are a Mac user who wants more than Finder.** The guide explains the Windows ideas that
  MacExplorer brings along (Quick access, This Mac, the address bar, folder templates) in notes
  marked **Coming from Finder**.

![The MacExplorer window in Dark Mode: tabs, address bar, command bar, navigation pane and the Documents folder in Details view](images/window-details-dark.png)

## Contents

### Part 1: Finding your way

| Chapter | What you learn |
|---|---|
| [1. Getting started](guide/01-getting-started.md) | Install MacExplorer, the first launch and its setup assistant, what the privacy permissions mean, making MacExplorer the default file manager (and going back to Finder), the window at a glance, the global shortcut ⌥⌘E (like Win+E). |
| [2. Navigating](guide/02-navigation.md) | The address bar and its breadcrumbs, typing paths (`~`, `%APPDATA%`, `shell:Downloads`, `\\server\share`), copying the address, Back, Forward, Up and history, the navigation pane, Home, This Mac and Gallery. |
| [3. Tabs and windows](guide/03-tabs-and-windows.md) | Opening, closing, reopening, duplicating and moving tabs, tearing tabs out and merging windows, two folders side by side in one tab, workspaces that save sets of tabs, several windows, and how MacExplorer restores your session. |
| [4. Views](guide/04-views.md) | The eight layouts, sorting, grouping and filtering, columns, folder templates ("Optimize this folder for"), per-folder views and Apply to Folders, hidden files, file name extensions, check boxes, compact view and text size. |

### Part 2: Working with files

| Chapter | What you learn |
|---|---|
| [5. Working with files and folders](guide/05-files-and-folders.md) | **Cut, Copy and Paste with ⌘X, ⌘C and ⌘V**, name conflicts, new folders and files, renaming, progress and undo, drag and drop with modifier keys, the Trash, compressing and extracting, Properties, Open With, Send To, Quick Actions, tags, sharing, and comparing folders and files. |
| [6. Panes, preview and Quick Look](guide/06-panes-and-preview.md) | The details pane, the preview pane and the file formats it shows, 3D models, Quick Look and the status bar. |
| [7. Search](guide/07-search.md) | The search box, search scopes, the search syntax (`kind:`, `date:`, `size:`), indexed and non-indexed locations, saved searches, and the Windows search options. |
| [8. Locations, drives and devices](guide/08-locations-and-devices.md) | Drives and volumes, ejecting, what uses the space and duplicate files, network servers and mapped drives, cloud storage, iPhones and cameras, archives as folders, the Trash, Libraries and tag views. |

### Part 3: Making it yours

| Chapter | What you learn |
|---|---|
| [9. Settings](guide/09-settings.md) | Every tab of the Settings window (the Folder Options of MacExplorer), resetting, exporting and importing settings. |
| [10. Keyboard](guide/10-keyboard.md) | Finding any command, folder or setting by typing (⌥⌘P), working without the mouse, the Windows and Finder-compatible keyboard presets, changing shortcuts, type-to-select. |
| [11. MacExplorer, macOS and Finder](guide/11-mac-and-finder.md) | Using MacExplorer instead of Finder: what moves to MacExplorer when it is the default file manager, what stays with Finder, how to go back. Then the Windows concepts and habits and their Mac equivalents. |
| [12. Accessibility](guide/12-accessibility.md) | VoiceOver, keyboard-only use, Full Keyboard Access, Voice Control, text size, contrast, reduced motion and known limitations. |
| [13. Automation](guide/13-automation.md) | **Automatic rules** that tidy up folders, AppleScript, `macexplorer://` links, the Services menu, Shortcuts actions and the `mxopen` command. |

### Reference

| Document | Contents |
|---|---|
| [Keyboard shortcuts](KEYBOARD_SHORTCUTS.md) | Every shortcut of both keyboard presets, grouped like the menus. |
| [Windows features in MacExplorer](FEATURES.md) | An overview by area, the Windows features that have a Mac alternative instead, and one page per area with every File Explorer feature and how MacExplorer provides it. |
| [Troubleshooting](TROUBLESHOOTING.md) | Permissions, network shares, slow folders, Spotlight, disk space and duplicates, the default file manager, shortcut conflicts, resetting, diagnostics and uninstalling. |
| [Integrations](integrations/README.md) | Ready-to-use examples for Alfred, Raycast, Keyboard Maestro and Terminal. |
| [Read me](../README.md) and [change log](../CHANGELOG.md) | Overview, installation, building from source, release notes. |

## Find it fast

| I want to… | Go to |
|---|---|
| Install MacExplorer and set it up | [Getting started](guide/01-getting-started.md) |
| Cut, copy and paste files | [Cut, copy and paste](guide/05-files-and-folders.md#cut-copy-and-paste) |
| Type a path or jump to a folder | [Navigating](guide/02-navigation.md) |
| Work with two folders side by side | [Two folders side by side](guide/03-tabs-and-windows.md#two-folders-side-by-side) |
| Switch between sets of tabs | [Workspaces](guide/03-tabs-and-windows.md#workspaces-save-sets-of-tabs) |
| Find a command, folder or setting without knowing the menu | [Find a command or folder](guide/10-keyboard.md#find-a-command-or-folder) |
| See file extensions or hidden files | [Views](guide/04-views.md) |
| See what is different in two folders or files | [Compare folders and files](guide/05-files-and-folders.md#compare-folders-and-files) |
| Let new files sort themselves | [Automatic rules](guide/13-automation.md#automatic-rules) |
| Preview a file without opening it | [Panes, preview and Quick Look](guide/06-panes-and-preview.md) |
| Find a file | [Search](guide/07-search.md) |
| Find out what fills a drive, or remove duplicates | [What uses the space](guide/08-locations-and-devices.md#what-uses-the-space) |
| Eject a USB drive or connect to a server | [Locations, drives and devices](guide/08-locations-and-devices.md) |
| Open folders from other apps in MacExplorer instead of Finder | [Using MacExplorer instead of Finder](guide/11-mac-and-finder.md#using-macexplorer-instead-of-finder) |
| Look up a shortcut | [Keyboard shortcuts](KEYBOARD_SHORTCUTS.md) |
| Fix a problem | [Troubleshooting](TROUBLESHOOTING.md) |

Coming from Windows 7? Its four search options map to settings in **Settings ▸ Search**; see
[Search](guide/07-search.md#coming-from-windows).

## Conventions

### Keys

Shortcuts are written with the Mac key symbols:

| Symbol | Key | Windows equivalent |
|---|---|---|
| ⌘ | Command | Ctrl (in most shortcuts) |
| ⌥ | Option | Alt |
| ⌃ | Control | Ctrl (in a few shortcuts, for example ⌃⇥ for the next tab) |
| ⇧ | Shift | Shift |
| ↩ | Return | Enter |
| ⌫ | Delete | Backspace |
| ⌦ | Forward Delete (fn-⌫ on laptops) | Delete |
| ⎋ | Escape | Esc |
| ⇥ | Tab | Tab |
| ⇞ ⇟ | Page Up, Page Down (fn-↑, fn-↓ on laptops) | Page Up, Page Down |

On most Mac keyboards the function keys need the fn key (fn-F2, fn-F5) unless **System
Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Function Keys** uses them as standard function keys.

### Keyboard presets

MacExplorer comes with two sets of shortcuts. This guide shows the **Windows** preset, which is
the default. The **Finder-compatible** preset (**Settings ▸ Keyboard**) changes a few keys, for
example Return renames instead of opening. Where the presets differ, the guide says so.
[Keyboard shortcuts](KEYBOARD_SHORTCUTS.md) lists both. The menus always show the keys of the
active preset and of your keyboard layout, so on a German keyboard you see ⌘Ö for Back.

### Menus and names

- **File ▸ New ▸ Text Document** means: open the File menu, then the New submenu, then choose
  Text Document.
- Button and menu names are the English names of MacExplorer. MacExplorer follows the language
  of macOS (English and German are included).
- The screenshots show a sample home folder of a user called "alex".

### Help inside the app

| Help | How |
|---|---|
| MacExplorer Help | **Help ▸ MacExplorer Help** or F1 |
| Run any command by name | Click **Help** in the menu bar, or press ⇧⌘/ (shown as ⌘? next to MacExplorer Help; ⇧⌘ß on a German keyboard), which opens the Help menu with its search field. Type a few letters of the command and choose it. |
| All shortcuts with their Windows equivalents | **Help ▸ Keyboard Shortcuts** |
| A short guide for switchers | **Help ▸ Coming from Windows** |
| The setup assistant | **Help ▸ Set Up MacExplorer…** |
