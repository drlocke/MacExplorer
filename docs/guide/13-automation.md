# Automation

[User Guide](../USER_GUIDE.md) › Automation

MacExplorer can be opened and controlled from other apps, scripts and launchers. This chapter describes every way in. Ready-to-use recipes for Alfred, Raycast, Keyboard Maestro and Terminal are in [docs/integrations](../integrations/README.md).

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return. Shortcuts are those of the
> default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

| Building block | Good for | Section |
|---|---|---|
| `mxopen` command | Opening folders and revealing files from Terminal and scripts | [The mxopen command](#the-mxopen-command) |
| `open -a MacExplorer` | The same without installing anything | [open -a](#open--a-and-the-dock) |
| `macexplorer://` links | Tools that can only open URLs; searches | [The URL scheme](#the-url-scheme) |
| Services menu | Sending files or text from any app | [Services](#services) |
| Shortcuts actions | The Shortcuts app, Siri, Spotlight, launchers | [Shortcuts and Siri](#shortcuts-and-siri) |
| AppleScript | Reading the selection or the current folder; converting Finder scripts | [AppleScript](#applescript) |
| Global shortcuts | Opening or searching MacExplorer from any app | [Global shortcuts](#global-shortcuts) |
| The pasteboard | Handing files to other apps | [Copying files and paths](#copying-files-and-paths) |
| Quick Actions | Running Automator workflows on the selection | [Quick Actions and custom actions](#quick-actions-and-custom-actions) |

## The mxopen command

`mxopen` opens folders in MacExplorer from the command line, like `explorer.exe` on Windows or `open` for Finder.

**To install it**: if you installed MacExplorer with Homebrew, `mxopen` is already in Homebrew's
`bin` folder. Otherwise run this in the MacExplorer source folder:

```sh
make install-cli                         # installs /usr/local/bin/mxopen
make install-cli CLI_PREFIX=~/bin        # or into another folder on your PATH
```

**Usage:**

| Command | What it does |
|---|---|
| `mxopen` | Opens the current folder of the shell |
| `mxopen ~/Documents` | Opens a folder. A **file** opens with its default app. |
| `mxopen -R ~/Downloads/report.pdf` | Opens the item's folder with the item selected (`--select` is the long form) |
| `mxopen --tab ~/Projects` | Opens the folder in a new tab of the front window |
| `mxopen --new-window ~/Projects` | Opens the folder in a new window |
| `mxopen --help` | Shows the usage |

`mxopen` takes one path. It makes the path absolute (symbolic links are kept, like on Windows), turns it into a [`macexplorer://` link](#the-url-scheme) and hands it to MacExplorer, which starts if needed. An unknown option or a second path ends with exit status 64. A path that doesn't exist shows *The folder "name" can't be found.* in MacExplorer.

## open -a and the Dock

Without `mxopen`, the standard `open` command works too:

| Command | What it does |
|---|---|
| `open -a MacExplorer ~/Documents` | Opens the folder in a MacExplorer tab |
| `open -a MacExplorer ~/Downloads/report.pdf` | Shows the **file** in its folder, selected (it does *not* open the file) |
| `open -a MacExplorer` | Starts or activates MacExplorer |
| `open -b de.macexplorer.MacExplorer …` | The same, by bundle identifier (works even if the app is renamed) |

Several paths can be given at once: folders open in tabs, files of the same folder share one tab. Saved searches (`.savedSearch` files) open as searches. Dropping folders and files onto the MacExplorer icon in the Dock does the same.

When MacExplorer is the [default file manager](11-mac-and-finder.md#making-macexplorer-the-default-file-manager), plain `open ~/Documents` opens MacExplorer as well.

## The URL scheme

MacExplorer handles links that start with `macexplorer://`. Open them with `open "…"` in Terminal, from a browser, from a note or from any tool that can open URLs.

### Opening and revealing

| Link | What it does |
|---|---|
| `macexplorer://open?path=PATH` | Opens a folder (a file opens with its default app) |
| `macexplorer://open?path=PATH&tab=1` | … in a new tab of the front window |
| `macexplorer://open?path=PATH&newWindow=1` | … in a new window |
| `macexplorer://reveal?path=PATH` | Opens the item's folder with the item selected; the item must exist |

`PATH` is an absolute path (it starts with `/`) or a path in your home folder (it starts with `~`), **percent-encoded**: a space becomes `%20`, `&` becomes `%26`, `ü` becomes `%C3%BC`. Encoding `/` as `%2F` is allowed. A `+` stays a plus sign.

```sh
open "macexplorer://open?path=~/Documents&tab=1"
open "macexplorer://open?path=%2FUsers%2Falex%2FMy%20Files"
open "macexplorer://reveal?path=%2FUsers%2Falex%2FDownloads%2Freport.pdf"
```

### Searching

| Link | What it does |
|---|---|
| `macexplorer://search?q=QUERY` | Searches the front tab's default scope (the current folder and its subfolders, unless you changed Settings ▸ Search) |
| `…&scope=/absolute/path` | Searches that folder |
| `…&scope=thisMac` | Searches This Mac; also `shared` (connected network shares), `trash`, `gallery` and `home` (the Home page, which searches everything Spotlight indexes on the Mac, not only your home folder) |
| `…&recursive=0` | Searches only the folder itself, not its subfolders |
| `macexplorer://search?tag=NAME` | Shows every item with that tag; add `&q=QUERY` to narrow it down |
| `…&contents=1`, `&system=0`, `&archives=1`, `&index=0`, `&hidden=1` | Overrides the search options: file contents, system files, compressed files, Spotlight index, hidden items |
| `&tab=1`, `&newWindow=1` | Where the results open, as above |

`QUERY` uses the same search syntax as the search box (for example `kind:picture beach`; **Edit ▸ Find ▸ Search Options ▸ Search Syntax…** lists the keywords, and [Search](07-search.md#search-syntax) explains them); `query=` is accepted instead of `q=`. Every value is percent-encoded.

```sh
open "macexplorer://search?q=invoice&scope=thisMac"
open "macexplorer://search?q=kind%3Apicture%20beach&scope=%2FUsers%2Falex%2FPictures"
open "macexplorer://search?tag=Red"
```

**Copy Search Link** (Edit ▸ Find ▸ Copy Search Link) puts the link of the current search on the pasteboard, ready to paste into a note or a script.

Windows `search-ms:` links work too, so links saved on Windows keep working: `query=` becomes the search text, `crumb=location:` the folder (Windows paths are translated when [drive letters](09-settings.md#advanced) are turned on), and other `crumb=` values become search terms.

## Services

MacExplorer adds four items to the **Services** menu of every app (*App name* ▸ Services) and to the context menu of files, folders and selected text:

| Service | Accepts | What it does |
|---|---|---|
| Open in MacExplorer | Files, folders, text with paths | Folders open in MacExplorer; files are shown in their folder |
| Reveal in MacExplorer | Files, folders, text with paths | The items are shown in their folder, selected |
| New MacExplorer Tab Here | Folders, text with paths | Each folder opens in a new tab of the front window |
| Search in MacExplorer | Text | Searches for the selected text in a new tab |

"Text with paths" means one absolute path per line; `~` and `file://` links are understood, quotes around a path are ignored. The services work whether or not MacExplorer is the default file manager.

To turn services on or off, or to give one a keyboard shortcut, open **System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services**.

## Shortcuts and Siri

The Shortcuts app lists these MacExplorer actions:

| Action | Input | What it does |
|---|---|---|
| Open Folder in MacExplorer | Folder | Opens the folder in a MacExplorer tab |
| Reveal in MacExplorer | Item | Opens the item's folder and selects the item |
| New MacExplorer Window | Folder (optional) | Opens a new window at the start location or at the folder |
| Search Files in MacExplorer | Search for, In folder (optional) | Searches the folder (or the front window's folder) and shows the results in a new tab |
| Show Items with Tag | Tag | Shows every item with the tag |
| Get Selected Items | none | Returns the items selected in the front MacExplorer window as files |
| Get Current Folder | none | Returns the folder shown in the front MacExplorer window |

The last two run in the background, so a shortcut can work with the selection without switching apps. If MacExplorer isn't ready yet, the action reports *MacExplorer isn't ready yet. Try again in a moment.*

Siri and Spotlight know these phrases without any setup: "Open a new window in MacExplorer", "New MacExplorer window", "Open a folder in MacExplorer", "Search files in MacExplorer", "Find files with MacExplorer", "Get the selected items in MacExplorer" and "Get the current folder in MacExplorer".

A shortcut you build from these actions runs from the command line, which is how most launchers call it:

```sh
shortcuts run "MacExplorer Selection" | cat
```

## AppleScript

MacExplorer understands the most used part of Finder's AppleScript dictionary, with the same terms and codes. A Finder script usually works after changing only the application name.

```applescript
tell application "MacExplorer"
    set theFolder to POSIX path of (target of front window as alias)
    set theItems to selection as alias list
end tell
```

Use `application id "de.macexplorer.MacExplorer"` instead of the name if the app might be renamed. The first script that controls MacExplorer asks for permission; you can change it later in **System Settings ▸ Privacy & Security ▸ Automation**.

### Terms

| Term | Meaning |
|---|---|
| `selection` | The selected items of the front window, as file references. `set selection to {…}` selects items there. |
| `insertion location` | The folder of the front window (the Desktop when no window is open) |
| `home`, `desktop`, `startup disk` | The home folder, the Desktop folder and the startup disk |
| `Finder window` (also `explorer window`), `window` | The browser windows, front to back, with `name`, `index`, `bounds` and `id` |
| `target of front window` | The folder the window shows. Setting it opens another folder; setting it to a file shows the file in its folder. |
| `current view of front window` | The layout, readable and settable, see below |
| `open` | Opens folders in a tab; files are shown in their folder |
| `reveal` | Opens the items' folders with the items selected |
| `select` | Selects items in the front window (or opens their folder with them selected) |
| `make new Finder window to FOLDER` | Opens a new window at a folder (without `to`: at the start location) |
| `count`, `exists`, `quit`, `name`, `version`, `frontmost` | As usual |

**Views.** `current view` uses Finder's names plus MacExplorer's own layouts:

| AppleScript value | MacExplorer layout |
|---|---|
| `icon view` | Medium Icons |
| `list view` | Details |
| `column view` | Details (there are no columns) |
| `flow view` | Large Icons |
| `extra large icons view`, `large icons view`, `small icons view` | Extra Large Icons, Large Icons, Small Icons |
| `compact list view` | List |
| `tiles view`, `content view` | Tiles, Content |

Every item comes back as a file reference, so `POSIX path of` works on it. Finder's item classes (`document file`, `folder`, `disk` …) and Finder-only commands such as `empty trash`, `duplicate`, `delete` or `move` are not part of MacExplorer's dictionary; use the menu commands or shell commands for those.

### Examples

```applescript
-- Paths of the selected items, one per line
tell application id "de.macexplorer.MacExplorer"
    set theItems to selection as alias list
end tell
set thePaths to {}
repeat with anItem in theItems
    set end of thePaths to POSIX path of (contents of anItem)
end repeat
set AppleScript's text item delimiters to linefeed
return thePaths as text
```

```applescript
-- A new window on Documents, in Details view
set docs to POSIX file "/Users/alex/Documents"
tell application "MacExplorer"
    set newWindow to make new Finder window to docs
    set current view of newWindow to list view
    activate
end tell
```

```applescript
-- Show a file in its folder
set report to POSIX file "/Users/alex/Downloads/report.pdf"
tell application "MacExplorer" to reveal report
```

From the shell:

```sh
osascript -e 'tell application id "de.macexplorer.MacExplorer" to get POSIX path of (insertion location as alias)'
```

## Global shortcuts

Two shortcuts work in every app, set in **Settings ▸ General ▸ Global shortcuts**:

| Setting | Default |
|---|---|
| Open MacExplorer from anywhere: | ⌥⌘E (⌥ Option, ⌘ Command, E). *The shortcut opens:* a new window, the front window or a new tab in the front window. |
| Search in MacExplorer from anywhere: | Off |

They are registered with macOS without any special permission. A shortcut that another app already owns is reported as *Taken by another app*; see [Troubleshooting](../TROUBLESHOOTING.md#a-global-shortcut-does-not-work). The other way round, while MacExplorer is running macOS gives these keys to MacExplorer in every app, so a launcher or macro hot key on ⌥⌘E (Raycast, Alfred, Keyboard Maestro) never fires. Give the launcher other keys, or change MacExplorer's shortcut.

## Copying files and paths

- **⌘C** puts the selected items on the pasteboard as files and as a list of paths, so apps and launchers that paste files or file paths work with MacExplorer like with Finder.
- **Edit ▸ Copy as Path** (⇧⌘C) copies the paths as text. The format (quoted, plain, shell-escaped or file URL) is set in **Settings ▸ Files ▸ Copy as Path**. **Edit ▸ Copy Path As** has more forms: name, name without extension, parent folder, relative to home, UNC path.
- **File ▸ Open in Terminal** opens Terminal at the current folder (hold ⌥ Option for a new Terminal tab). Choose another terminal app in **Settings ▸ Integrations ▸ Terminal app:**.

## Quick Actions and custom actions

MacExplorer can also run automation *on* your files:

- **File ▸ Quick Actions** and **Quick Actions** in the context menu list the Automator Quick Actions and Services in `~/Library/Services` that accept files or folders. They receive the selected items.
- **Services** in the context menu lists the services of other apps that accept the selection.
- **Tools ▸ Folder Actions Setup…** opens the macOS Folder Actions setup for the current folder.
- **Custom actions** (Tools ▸ Custom Actions) run a shell command or open an app for the selection. They appear in **Settings ▸ Integrations ▸ Quick Actions**, each with a switch. Custom actions come with an imported settings file; actions imported this way are marked *Needs review* and stay off, because they run commands.

Settings ▸ Files ▸ Context menus ▸ *Show Quick Actions and custom actions:* puts them in a submenu (default) or directly into the context menu.

## Tools that stay with Finder

Some tools talk to Finder by name and can't be redirected: Keyboard Maestro's `%FinderInsertionLocation%` token, scripts with `tell application "Finder"`, and launcher features built only for Finder. Use the AppleScript terms above, the Shortcuts actions or the recipes in [docs/integrations](../integrations/README.md) instead. Tools that use the standard macOS "reveal" function open MacExplorer when it is the default file manager.

---

Previous: [12. Accessibility](12-accessibility.md) · [Contents](../USER_GUIDE.md)
