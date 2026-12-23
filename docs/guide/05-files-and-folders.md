# Working with files and folders

[User Guide](../USER_GUIDE.md) › Working with files and folders

This chapter covers everything you do *to* files: creating, renaming, cutting, copying and
pasting, dragging, deleting and restoring, compressing and extracting, and the commands for
opening, sharing, tagging and inspecting items.

MacExplorer works like File Explorer on Windows. Where the Mac does things differently, the
sections below say so in a **Coming from Windows** or **Coming from Finder** note.

> **Keys in this guide.** Shortcuts use the Mac key symbols: ⌘ Command, ⌥ Option, ⌃ Control,
> ⇧ Shift, ⌫ Delete (Backspace), ⌦ Forward Delete, ↩ Return, ⎋ Escape (Esc) and ⇥ Tab. On a
> Mac laptop keyboard, ⌦ is fn-⌫ and F2 is usually fn-F2. Shortcuts are those of the
> **Windows** keyboard preset, which is the default (see
> [the two presets](10-keyboard.md#the-two-presets-windows-and-finder-compatible));
> [Keyboard shortcuts](../KEYBOARD_SHORTCUTS.md) lists both presets. The menus always show the keys
> for your keyboard layout.

**In this chapter**

- [Quick reference](#quick-reference)
- [Cut, copy and paste](#cut-copy-and-paste)
- [When names collide](#when-names-collide)
- [Create folders and files](#create-folders-and-files)
- [Rename](#rename)
- [Progress, pausing and the File Operations window](#progress-pausing-and-the-file-operations-window)
- [Undo and redo](#undo-and-redo)
- [Drag and drop](#drag-and-drop)
- [Delete, the Trash and restoring](#delete-the-trash-and-restoring)
- [Compress and extract](#compress-and-extract)
- [Properties](#properties)
- [Open and Open With](#open-and-open-with)
- [Send To](#send-to)
- [Quick Actions, custom actions and Services](#quick-actions-custom-actions-and-services)
- [Tags](#tags)
- [Share and AirDrop](#share-and-airdrop)
- [Compare folders and files](#compare-folders-and-files)

## Quick reference

| Task | Windows | MacExplorer |
|---|---|---|
| New folder | Ctrl+Shift+N | ⇧⌘N |
| Rename | F2 | F2 |
| Cut, copy, paste | Ctrl+X, Ctrl+C, Ctrl+V | ⌘X, ⌘C, ⌘V |
| Paste shortcut | Paste shortcut (menu only) | Paste Alias ⌃⌘V |
| Copy as path | Ctrl+Shift+C | ⇧⌘C (also ⌥⌘C) |
| Duplicate in place | — (Ctrl+C, Ctrl+V) | ⌘D |
| Undo, redo | Ctrl+Z, Ctrl+Y | ⌘Z, ⇧⌘Z (⌘Y also works) |
| Delete (to the Recycle Bin / Trash) | Delete | ⌘⌫ or ⌦ |
| Delete permanently | Shift+Delete | ⌥⌘⌫ or ⇧⌦ |
| Properties | Alt+Enter | ⌘I or ⌥↩ |
| Select all, none, invert | Ctrl+A, —, — | ⌘A, ⌥⌘A, ⌥⇧⌘A |
| Look at a file without opening it | — | Space (Quick Look) |

> **Coming from Windows.** ⌫ on its own does **not** delete. In the file list it goes back to the
> previous folder, like Backspace in File Explorer. ⌘D duplicates; it never deletes.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/address-bar-dark.png">
  <img src="../images/address-bar-light.png" alt="The window chrome with the command bar: New, then the icon buttons Cut, Copy, Paste, Rename, Share and Move to Trash, then Sort, View and Filter">
</picture>

The command bar under the address bar starts with **New** and six icon buttons for the most
common file commands, as in Windows 11: **Cut** (scissors), **Copy**, **Paste**, **Rename**
(pencil), **Share** and **Move to Trash** (trash can). Point at a button to see its name and
shortcut. Every command in this chapter is also in the menu bar (mostly in the **File** and
**Edit** menus) and in the context menu that appears when you Control-click or right-click an
item.

## Cut, copy and paste

Cut, copy and paste work exactly as in File Explorer, with ⌘ in place of Ctrl. This is the most
important difference from Finder, which has no Cut for files.

### Move or copy items in three steps

1. Select the items.
2. Press **⌘X** to cut them (to move) or **⌘C** to copy them. The command bar's scissors and copy
   buttons and the **Edit** menu do the same.
3. Open the destination folder and press **⌘V**.

The status bar confirms each step ("3 items cut", "3 items copied"), and VoiceOver announces it.
After the paste, the new items are selected in the destination.

### How Cut works on the Mac

Cut doesn't move anything by itself. It marks the items: they look **faded** in every window and
tab until you paste. Only Paste moves them. If you never paste, nothing happens to them.

The pending cut ends when:

- you paste (the clipboard is then empty, so you can't paste the same items twice);
- you copy or cut something else, in MacExplorer or in any other app;
- you press **⎋** in the file list: the cut ends (MacExplorer reports "Cut cancelled"), the items stay on the
  clipboard, and a later ⌘V copies them instead of moving them;
- you quit MacExplorer: after the next launch ⌘V copies.

Closing windows doesn't end a cut. If an item you cut is deleted or renamed by another app, only
that item drops out.

> **Coming from Windows.** Esc keeps a cut on Windows. In MacExplorer, Esc is the quick way to
> change your mind without losing what's on the clipboard.

### Where Paste puts the items

| You paste with | Items go into |
|---|---|
| ⌘V in the file list | The open folder, **even when a subfolder is selected** (as on Windows). |
| **Paste Into Folder** in the context menu of a folder | That folder. |
| **Paste** in the context menu of the folder background | The open folder. |
| ⌘V while the navigation pane has the focus | The folder selected in the pane. |
| ⌘V in a text field (address bar, search box, a name being edited) | The field: it pastes text, never files. |

Pasting cut items back into the folder they came from does nothing. Pasting a folder into itself
or one of its own subfolders is refused with "The destination folder is a subfolder of the source
folder."

### Copies in the same folder

Copying items into the folder that already holds them never asks: each copy gets a new name.

| Copy | Windows naming (default) | Finder naming |
|---|---|---|
| First copy | Report - Copy.docx | Report copy.docx |
| Second copy | Report - Copy (2).docx | Report copy 2.docx |
| Folder | Photos - Copy | Photos copy |

Choose the style in **Settings ▸ Files ▸ Names ▸ Name copies and aliases**. **⌘D** (**File ▸
Duplicate**) is the one-key way to make such a copy. On APFS volumes copies are clones: they are
instant and take no extra space until you change them.

### Paste Alias (the Windows "Paste shortcut")

**Edit ▸ Paste Alias** (⌃⌘V) creates an alias of each item on the clipboard in the target folder
instead of a copy. Aliases are the Mac's shortcuts: they keep working when the original is moved
or renamed. They are named like Windows shortcuts, **Report.pdf - Alias**, then **Report.pdf -
Alias (2)** (Finder naming: **Report.pdf alias**). Paste Alias works after Cut or Copy and doesn't
use up a pending cut.

To create symbolic links instead of aliases, set **Settings ▸ Files ▸ Names ▸ Create Alias makes**
to **Symbolic links**. **File ▸ Create Alias** (⌃⌘A) makes aliases of the selection in its own
folder.

### Move Item Here

**Edit ▸ Move Item Here** (⌥⌘V; hold ⌥ while the Edit menu is open) always moves, whatever was
used to put the items on the clipboard. Use it for items you copied in Finder or another app.

### Copy and paste with Finder and other apps

MacExplorer and other apps share one clipboard. Files you copy in MacExplorer can be pasted into
Mail, Messages, Terminal or any app that accepts files.

| You do this | Result |
|---|---|
| Copy in MacExplorer, paste in Finder | Finder copies the items. |
| Copy in Finder, ⌘V in MacExplorer | MacExplorer copies the items. |
| Copy in Finder, ⌥⌘V in MacExplorer | MacExplorer moves the items (Finder's "Move Item Here"). |
| Cut in MacExplorer, paste in Finder | Finder doesn't know about cut, so it **copies**; the originals stay. Use ⌥⌘V in Finder to move. |

Content that isn't a file yet (a Mail attachment, a picture in Photos or Safari) can be **dragged**
into MacExplorer, but not pasted: macOS hands such content over only during a drag. Paste then
reports "Nothing to paste".

**Edit ▸ Show Clipboard** shows what is on the clipboard right now (files, text or a picture).

### Copy the path

**Edit ▸ Copy as Path** (⇧⌘C; ⌥⌘C works too) puts the full path of every selected item on the
clipboard as text, one line per item:

```
"/Users/alex/Documents/Meeting notes.md"
```

Choose the format in **Settings ▸ Files ▸ Copy as Path**: Quoted (default, like Windows), Plain,
Shell-escaped (safe to paste into Terminal) or File URL, and whether the home folder is shortened
to `~`. Hold ⌥ in the Edit menu for **Copy as Pathname (Unquoted)** (⌥⇧⌘C), which copies the plain
path once.

**Edit ▸ Copy Path As ▸** has more variants: **Copy Name**, **Copy Name without Extension**, **Copy
Parent Folder Path**, **Copy Path Relative to Home** and, for items on network shares, **Copy as
UNC Path** (`\\server\share\…`). To copy the path of the folder you are in, use **Go ▸ Address Bar
▸ Copy Address as Text**.

> Copying a path is a copy of text, so it replaces a pending cut on the clipboard.

### Copy To and Move To

**Edit ▸ Copy To ▸** and **Edit ▸ Move To ▸** send the selection to another folder without
switching folders. They list the folders of your other tabs, your pinned folders, your five most
recent destinations and Desktop, Documents, Downloads, Music, Pictures and Movies. **Copy to
Folder…** and **Move to Folder…** at the end of each list let you pick any folder, and you can
create a new folder there.

> **Coming from Windows.** These are the "Move to" and "Copy to" buttons of the Windows 10
> ribbon. They have no shortcut; you can assign one in **Settings ▸ Keyboard**.

## When names collide

When the destination already has items with the same names, MacExplorer asks once for the whole
operation, never once per file. Items without a conflict keep copying while it waits for you.

### Replace or Skip Files

The **Replace or Skip Files** dialog offers three choices:

| Choice | Key | Effect |
|---|---|---|
| Replace the file(s) in the destination | ⌘R | The incoming files replace the existing ones. A replaced file goes to the Trash, so ⌘Z can bring it back. |
| Skip this file / Skip these files | ⌘S | The existing files stay; the incoming ones are not copied. |
| Compare info for both files (one file) / Let me decide for each file (several) | ⌘L | Opens the **File Conflicts** dialog below. |

There is no default button, so ↩ does nothing and you can't replace files by accident. ⎋ or
**Stop** ends the operation; items already copied or moved stay where they are. When more
conflicts are expected later in the same operation, **Do this for the next N conflicts** applies
your choice to them as well.

### File Conflicts: decide for each file

The **File Conflicts** dialog lists every conflict in two columns: **Files from** *source* and
**Files already in** *destination*. Each side shows a thumbnail, the date and the size; the newer
date and the larger size are shown in bold. Double-click a thumbnail to open the file.

| You check | Result |
|---|---|
| Only the incoming file | It replaces the existing file. |
| Only the existing file | The existing file stays; the incoming one is skipped. |
| Both | Both are kept; the incoming file gets a number: **photo (2).jpg** (Finder naming: **photo 2.jpg**). |
| Neither | The file is skipped. |

The check boxes in the column headers select a whole column. **Skip N files with the same date
and size** leaves identical-looking files alone. A summary line counts what will happen; click
**Continue** (↩) to go on or **Cancel** (⎋) to stop.

### Folders are merged, never replaced

A folder copied onto a folder with the same name is **merged**: the contents are combined and only
files that collide ask the questions above. This is the Windows behavior; Finder's "Replace"
would delete the existing folder. MacExplorer merges silently. To be asked first ("Confirm Folder
Replace", with **Yes**, **Skip** and **Cancel**), turn off **Settings ▸ View ▸ Advanced settings ▸
Hide folder merge conflicts**. Apps and other packages are single items and are never merged.

When a file meets a folder with the same name, you can only **Skip** the item or **Keep Both**
(the incoming item gets a number).

## Create folders and files

### New Folder

1. Open the folder where the new folder should go.
2. Press ⇧⌘N, click **New** in the command bar, or choose **File ▸ New Folder**.
3. Type a name and press ↩. Press ⎋ to keep the suggested name.

The new folder is called **New folder**; if that name is taken, **New folder (2)**, **New folder
(3)** and so on. It is selected and its name is ready for typing straight away.

To create a folder inside a folder in the navigation pane, Control-click that folder in the pane
and choose **New Folder**. The folder opens in the tree with its name ready for editing; the file
list stays where it is.

**New Folder with Selection** (⌃⌘N, File menu) creates a folder called **New Folder With Items**
and moves the selected items into it in one step. ⌘Z puts everything back.

### New files and other items

**File ▸ New ▸**, the **New ▾** arrow in the command bar and **New ▸** in the context menu of the
folder background list the items you can create:

| Item | Default name |
|---|---|
| Folder | New folder |
| Alias… | Opens a short assistant: type or browse to the original, then name the alias. |
| Symbolic Link… | Asks for the original, then creates a symbolic link (relative when the original is in the same folder or below it). |
| Hard Link… | Asks for a file, then creates a hard link (only on volumes that support hard links). |
| Bitmap Image | New Bitmap Image.bmp |
| Compressed (zipped) Folder | New Compressed (zipped) Folder.zip |
| Markdown Document | New Markdown Document.md |
| Rich Text Document | New Rich Text Document.rtf |
| Text Document | New Text Document.txt |
| Microsoft Word Document, Excel Worksheet, PowerPoint Presentation | New Microsoft Word Document.docx and so on, only while the Microsoft app is installed |
| Your own templates | The template's name |

The new file is selected with its name ready for editing (the extension stays as it is). A taken
name gets a number: **New Text Document (2).txt**.

**Your own templates.** Every file or folder you put into the Templates folder appears in
**New ▸** under its name. A folder template is copied with everything inside, which is handy for
project skeletons. Choose **File ▸ New ▸ Open Templates Folder** to open it (it is
`~/Library/Application Support/MacExplorer/Templates`; typing `shell:Templates` in the address
bar works too). The menu picks up changes immediately.

**Paste as New File.** When the clipboard holds a picture, text or a web address instead of
files, **Edit ▸ Paste as New File** saves it as **Pasted Image.png**, **Pasted Text.txt**,
**Pasted Text.rtf** or an internet shortcut, and selects the new file for renaming. A plain ⌘V
pastes only files, as on Windows.

## Rename

Select an item and press **F2**, choose **File ▸ Rename**, or click **Rename** in the command
bar. You can also click slowly a second time on the name of an item that is already selected
(turn this off in **Settings ▸ Accessibility ▸ Keyboard and pointer ▸ Rename by clicking a
selected name**).

> **Coming from Finder.** In the Windows preset ↩ opens the selected item, as on Windows. Choose
> the Finder-compatible preset or turn on **Return key renames (like Finder)** in **Settings ▸
> Keyboard** if you want ↩ to rename.

While you edit a name:

| Key | Effect |
|---|---|
| ↩, or click elsewhere | Keep the new name. |
| ⎋ | Cancel and restore the old name. |
| ⇥ / ⇧⇥ | Keep the new name and rename the next / previous item. |
| ⌘Z | Undo typing inside the field. After you finish, ⌘Z undoes the whole rename. |

**What gets selected.** Only the name without the extension is selected, so typing replaces the
name and keeps `.docx`. For folders, and for names that only start with a dot such as `.env`, the
whole name is selected.

**Characters that aren't allowed.** A character the volume doesn't accept is not typed: the Mac
beeps and a short note explains why. On Mac volumes (APFS, Mac OS Extended) only the colon (`:`) is
refused; a slash (`/`) is fine and is shown as a slash, like in Finder. On FAT, exFAT, NTFS and
network shares the Windows rules apply: `\ / : * ? " < > |` are refused, and trailing dots and
spaces are removed. **Settings ▸ Files ▸ Names ▸ Use Windows file-name rules on all volumes**
applies the Windows rules everywhere. Names can be up to 255 bytes long.

Name fields never change what you type. MacExplorer never auto-corrects file names, paths or
search text: spelling correction, automatic capitalization, smart quotes, smart dashes and text
replacements are always off in the rename field, the address bar, the search field and the other
name and path fields, whatever your keyboard settings say.

**Questions you may see**

| Situation | What MacExplorer asks |
|---|---|
| You change or remove the extension | "If you change a file name extension, the file might become unusable." Choose **Use “.new”** or **Keep “.old”**. Turn the question off with **Settings ▸ Files ▸ Names ▸ Show warning before changing an extension**. |
| The name starts with a dot | Such names are hidden on the Mac. Choose **Use “.”** or **Cancel**. |
| Another file already has the name | It offers **Rename to “Name (2)”**, or **Cancel** to go back to editing. |
| Another folder already has the name | It offers **Merge** (the folders are combined; colliding files go to the [conflict dialog](#when-names-collide)). |

Changing only upper and lower case (`report.txt` to `Report.txt`) works directly.

**Hidden extensions.** When extensions are hidden (**View ▸ Show ▸ File Name Extensions** is
off; see [File name extensions](04-views.md#file-name-extensions)), the field shows the name without the extension and keeps the old extension. If you type it
anyway (`Report.txt`), you don't get `Report.txt.txt`: **Settings ▸ Files ▸ Names ▸ Don’t add a
hidden extension twice when renaming** is on by default.

### Rename several items at once

Select several items and press F2. Type one name and press ↩: all selected items get that name
with a number, in the order of the view, and keep their own extensions. Typing `Holiday` for
three pictures gives **Holiday (1).jpg**, **Holiday (2).jpg** and **Holiday (3).heic**. This is
the Windows behavior; one ⌘Z undoes it.

### Batch Rename

For more control, choose **File ▸ Batch Rename…** (also in the context menu of a multiple
selection). The sheet shows a live preview of every new name, marks names that can't be used or
collide, and **Rename** stays disabled until every name is valid. Pick one of four modes under
**Rename:**

| Mode | Options |
|---|---|
| Replace Text | **Find:**, **Replace with:**, **Apply to:** (Name without extension, Extension only, Name and extension), **Match case**, **Use regular expressions** |
| Add Text | **Text:** and **Where:** (Before name, After name) |
| Format | **Name format:** (Name and Index, Name and Counter, Name and Date), **Custom format:**, **Where:**, **Start numbers at:**, **Digits:** (1–6), **Date format:** |
| Change Case | **Change to:** lowercase, UPPERCASE, Title Case, Sentence case |

The whole batch is one undo step. MacExplorer remembers your last rules.

## Progress, pausing and the File Operations window

Short operations finish silently. When an operation is still running after one second, the **File
Operations** window appears. It doesn't take the keyboard focus away from your file list.

- Each operation has its own row: "Copying 120 items from “Downloads” to “Backup”" with a progress
  bar and the percentage. Click a folder name in the row to open it in a new tab.
- **Pause** and **Resume** stop and continue an operation; a paused row turns orange. **Cancel**
  stops it at once: items already done stay done (moved items stay moved) and no half-written
  file is left behind.
- **More details** shows a speed graph, the name of the current item, the time remaining and the
  items remaining. The choice is remembered.
- With the keyboard: select a row, press Space to pause or resume, ⎋ to cancel. Stopping a move
  asks first ("Stop moving?").
- Several operations run side by side, two per destination volume at a time (change this in
  **Settings ▸ Files ▸ Copy and move**). Others wait with **Start Now** to start them anyway.
- A conflict or error belongs to its own row and pauses only that operation.
- Closing the window only hides it. **Window ▸ File Operations** shows it again, and so does a
  click on the activity item in the status bar.

While operations run, the MacExplorer icon in the Dock shows a progress bar (orange when paused,
red when an operation needs you), the Mac doesn't go to sleep, and quitting asks first. When a
long operation finishes while you work in another app, a notification tells you (**Settings ▸
General ▸ Notifications and sounds**).

**When some items couldn't be processed**, the row stays with "N items couldn't be copied" and a
table of names, folders and reasons, with **Show in MacExplorer**, **Copy List** and **Save
Report…**.

**After an unexpected quit**, MacExplorer shows **Interrupted Operations** at the next launch and
lets you finish or undo an interrupted move, or resume, keep or delete a partial copy. A folder
left over by an interrupted copy shows "Partial copy"; **File ▸ Resume Copy** continues it.

**What copies keep.** Copies keep the modification date, the creation date (like Finder),
tags, comments, permissions and other metadata. To give copies a new creation date as Windows
does, turn on **Settings ▸ Files ▸ Copy and move ▸ Give copies a new creation date (like
Windows)**.

## Undo and redo

**Edit ▸ Undo** (⌘Z) reverses the last file operation; **Edit ▸ Redo** (⇧⌘Z, and ⌘Y in the
Windows preset) repeats it. The menu names the action, for example **Undo Move to Trash**; after
you rename a single item it also names the item, for example **Undo Rename “Report.txt”**. The
history is shared by all windows, holds 100 steps (**Settings ▸ Files ▸ Undo**) and lasts until you
quit.

| Undo of | Does |
|---|---|
| Rename, Batch Rename | Restores the old names (a whole batch is one step). |
| Move, cut and paste | Moves the items back. |
| Copy, paste, duplicate, new folder or file, alias | Moves the new items to the Trash. If a copy was changed since, you are asked first. |
| Move to Trash | Puts the items back where they were. |
| Replace during a copy | Brings the replaced file back from the Trash. |
| New Folder with Selection | Moves the items back and removes the empty folder. |

**Delete Permanently** and operations that needed an administrator password can't be undone.
While you type in a text field, ⌘Z undoes the typing only.

## Drag and drop

Without a modifier key, dragging **moves** items within the same volume and **copies** them to
another volume, as on Windows and in Finder. Hold a key when you release the mouse button to
choose yourself:

| Hold at the drop | Result | On Windows |
|---|---|---|
| ⌥ Option | Copy | Ctrl |
| ⌘ Command or ⇧ Shift | Move | Shift |
| ⌥⌘ Option-Command | Make an alias | Alt, or Ctrl+Shift |

The label next to the pointer always names what will happen ("Move to “Documents”", "Copy to
“Backup”"). The keys count at the moment of the drop, so you can press or release them while you
drag. ⎋ cancels a drag.

**Choose from a menu.** Turn on **Settings ▸ Keyboard ▸ Mouse and drag ▸ Always ask what to do
when dropping**, drag with the secondary (right) mouse button, or hold ⌃⌥ when you drop on a
trackpad. A menu offers **Copy Here**, **Move Here**, **Create Alias Here**, **Extract Here** (for
archives) and **Cancel**, like the Windows right-drag menu. The plain-drop choice is shown in bold.

**Drop targets**

| Drop onto | Result |
|---|---|
| Empty space in a folder | Into the open folder. |
| A folder, a mounted volume, a folder alias | Into that folder. |
| A folder in the navigation pane, a breadcrumb in the address bar, a tab | Into that folder (folders in the pane expand while you hover). |
| An app | The app opens the items. |
| A ZIP file | The items are added to the archive. |
| The Trash (navigation pane, Home, a Trash tab) | Move to Trash; with ⌥ held, Delete Permanently (asks first). |
| A tag in the navigation pane | The tag is added to the items; nothing is moved or copied. |
| The MacExplorer icon in the Dock | Folders open in new tabs; files are shown in their folder. |

Folders don't spring open when you hover over them, as on Windows. Turn on **Settings ▸ Files ▸
Drag and drop ▸ Open folders while dragging over them** for Finder's spring-loaded folders.

Dragging out of MacExplorer gives other apps real files: Mail attaches them, browsers upload
them and Terminal inserts their paths. Dragging a web link from a browser into a folder creates an
internet shortcut; dragging text creates a text file.

> **Sticky Keys.** Lock the modifier (press it twice) before you start dragging; a locked key
> counts at the drop. You never have to drag at all: ⌘X/⌘C and ⌘V do the same.

## Delete, the Trash and restoring

### Move to the Trash

Select items and press **⌘⌫** or **⌦** (fn-⌫ on a laptop), click the trash can in the command
bar, or choose **File ▸ Move to Trash**. There is no confirmation, as on Windows 11; ⌘Z puts the items
back. The next item is selected, so you can keep deleting.

To be asked every time, choose **File ▸ Show Delete Confirmation** or turn on **Settings ▸ Files ▸
Delete and Trash ▸ Display delete confirmation dialog**.

### Delete permanently

**⌥⌘⌫** or **⇧⌦**, or hold ⌥ in the File menu for **Delete Permanently…**. MacExplorer always
asks ("You can't undo this action."), and the default button is **Cancel**.

Some locations have no Trash, for example most network shares and some USB sticks. There,
MacExplorer asks whether to delete the items immediately. Locked items ask before they are moved
to the Trash. More about removable drives and per-volume settings:
[The Trash](08-locations-and-devices.md#the-trash).

### Restore

1. Open the Trash: **Go ▸ Trash** (⇧⌘B), or **Trash** in the navigation pane.
2. Select the items and click **Restore Selected Items** in the command bar, or choose **File ▸
   Restore**.

Items go back to their original folder, which is re-created if necessary. **Restore All Items**
restores everything; **Restore To…** asks for a folder. You can also drag items out of the Trash or
cut and paste them. Right after deleting, ⌘Z is the quickest way back.

**Empty Trash** (⇧⌘⌫, also in the MacExplorer menu) always asks first.

## Compress and extract

### Create an archive

Select items and choose **File ▸ Compress To ▸**:

| Command | Creates |
|---|---|
| ZIP File | A `.zip` file, readable everywhere. Also **Send To ▸ Compressed (zipped) Folder**. |
| 7z File | A `.7z` file (LZMA2). |
| TAR File | A `.tar` file (uncompressed). |
| Additional Options… | The **Create Archive** sheet below. |

The archive is created next to the items and named after the item you clicked (**Report.zip**;
**Report (2).zip** if that name exists). Its name is ready for editing, and ⌘Z moves it to the
Trash. Hidden files and empty folders are included; `.DS_Store` files and Mac-only metadata are
left out, so the archive looks clean on Windows.

**Create Archive** (Additional Options…) offers:

| Field | Choices |
|---|---|
| Destination, File name | Default: the items' folder. |
| Archive format | 7zip, tar (GNU), tar (POSIX pax interchange), tar (Restricted POSIX pax interchange), tar (POSIX ustar), ZIP |
| Compression method | ZIP: Store, Deflate. 7zip: Store, Deflate, BZIP2, LZMA1, LZMA2, PPMd. tar: None, BZIP2, Gzip, xz, Zstandard (needs the `zstd` tool). |
| Compression level | 1 (fastest) to 9 (smallest) |
| Retain symbolic links, Retain hard links | Hard links only in tar archives. |
| More options | Password and **Encryption** (ZIP only: AES-256, or ZipCrypto for old tools), **Include macOS metadata** (tags, extended attributes), **Exclude .DS_Store files** |

MacExplorer remembers your last choices, never the password.

### Open an archive like a folder

Double-click a ZIP file and it opens **as a folder**, as on Windows: browse it, preview and Quick
Look its files, and copy or drag items out. Opening a file inside an archive opens a read-only
temporary copy.

ZIP files can also be changed in place: paste or drop items to add them, rename items, create
folders (⇧⌘N), and delete items with **File ▸ Delete from Archive…** or the same command in the
context menu. MacExplorer asks first: deleted items don't go to the Trash.

Other formats open read-only:

| Format | Browse and extract | Create |
|---|---|---|
| ZIP (`.zip`) | Yes, also change in place | Yes |
| 7-Zip (`.7z`) | Yes | Yes |
| tar (`.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, `.tar.xz`/`.txz`) | Yes | Yes (Create Archive for the compressed variants) |
| Zstandard tar (`.tar.zst`/`.tzst`) | Where the system's tools support it | With the `zstd` tool |
| Single compressed files (`.gz`, `.bz2`, `.xz`) | Yes (one item inside) | — |
| RAR (`.rar`), ISO images (`.iso`), Cabinet (`.cab`) | Yes | — |

To open archives with Archive Utility instead, as Finder does, set **Settings ▸ Files ▸ Archives
and disk images ▸ Open compressed files** to **With Archive Utility**. **Settings ▸ Navigation ▸
Navigation pane ▸ Show compressed files as folders** controls whether archives expand in the
navigation pane.

### Extract

- **File ▸ Extract All…** (also in the command bar inside or on an archive) opens **Extract
  Compressed Files**. The suggested folder is next to the archive, named after it (`Photos.zip` →
  `Photos`). Click **Choose…** for another folder. With **Show extracted files when complete**
  checked, the result opens in a new tab.
- **File ▸ Extract Here** extracts into the archive's folder without a wrapper folder when the
  archive already contains exactly one folder. **File ▸ Extract to Folder** (shown as **Extract to
  “Name”**) creates a folder named after the archive.
- **File ▸ Extract To ▸** offers Desktop, Documents, Downloads, your recent extract destinations
  and a folder picker.
- Dragging items out of an opened archive, or copying them with ⌘C and pasting them with ⌘V,
  extracts just those items.

Extract Here and Extract to “Name” appear in context menus when you turn on **Settings ▸ Files ▸
Archives and disk images ▸ Show “Extract Here” and “Extract to ‘Name’”** (off by default, as on
Windows).

Extraction runs in the File Operations window with pause, cancel and the conflict dialog.

**Password-protected archives.** Encrypted ZIP entries show a lock. Opening or extracting asks for
the password, and asks again when it was wrong; check **Remember for this session** to be asked
once. Quick Look then also previews the encrypted entries of that archive. Encrypted 7z and RAR
archives can't be opened.

**Garbled names?** Old ZIP files made on Windows store names in a legacy code page. When
MacExplorer detects that, **File ▸ Filename Encoding ▸** lets you pick another one.

**Safety.** Nothing is ever written outside the folder you extract to; such entries are skipped
and reported. An archive that would expand to an unusually large size asks before extracting.
Files from a downloaded archive keep the "downloaded from the internet" mark, so macOS still
checks apps from it.

## Properties

Select items and press **⌘I** or **⌥↩**, choose **File ▸ Properties…**, or ⌥-double-click an item.
Each set of items gets its own Properties window; pressing ⌘I again brings that window to the
front.

> **Coming from Windows.** This is Alt+Enter. **Coming from Finder.** It replaces Get Info
> (⌘I). Changes are applied with **OK** or **Apply**, as on Windows.

The tabs depend on what you selected:

| Selected | Tabs |
|---|---|
| A file | General · Alias, Link or Symbolic Link (for those) · Security · Details · Previous Versions · Signature (apps and signed code) |
| A folder | General · Sharing · Security · Previous Versions · Customize |
| Several items | General · Security (items of one folder) · Details |
| A drive or volume | General · Tools · Hardware · Sharing · Security · Previous Versions · Customize |
| An item in the Trash | General · Details |

The Security tab is not shown on FAT, exFAT and NTFS volumes, which have no Mac permissions.

| Tab | What you find there |
|---|---|
| General | Name (editable), type, **Opens with:** with **Change…** and **Change All…**, location, size and size on disk, contents of folders (counting live), created, modified and accessed dates (**More dates** adds date added, last opened and attributes changed), tags, where a download came from, **Attributes:** Read-only (the Mac's Locked flag) and Hidden, and **Advanced…** (Spotlight indexing, Time Machine backups, compression, and the disk's encryption status). Downloaded files show **Unblock** to remove the "downloaded from the internet" mark. **More Info** has comments, version and the Mac options Hide extension and Stationery pad. |
| Alias / Link / Symbolic Link | Where the item points, **Select New Original…** for broken aliases, the address of internet shortcuts. |
| Security | Owners and permissions with Allow and Deny columns; **Edit…** changes them (an administrator password may be needed); **Advanced** for owner and inheritance. |
| Details | A list of properties (title, authors, rating, camera data, music tags and many more). Many values can be edited in place. **Remove Properties and Personal Information** (also **File ▸ Remove Properties…**) removes them from copies or from the files themselves. |
| Previous Versions | Older versions from Time Machine backups and app versions, with **Open**, **Restore** and **Restore To…**. |
| Customize | **Optimize this folder for:** (the folder type that picks columns and layout; see [Folder types and templates](04-views.md#folder-types-and-templates)), a folder picture and a custom icon. |
| Sharing | Sharing the folder on the network; see [Share and AirDrop](#share-and-airdrop). |
| Signature | Code signature, notarization and Gatekeeper status of apps. |
| Tools, Hardware | For drives: error checking (First Aid), Clean Up, and the disk hardware. See [Drives and volumes](08-locations-and-devices.md#drives-and-volumes). |

For several items, the General tab shows the total size and tags as tokens: a tag on only some of
the items has a dashed outline, and its menu offers **Add to All Items** and **Remove from All
Items**.

## Open and Open With

| To | Do this |
|---|---|
| Open the selection | ↩, double-click, ⌘O or ⌘↓ |
| Open a folder in a new tab / window | ⌘↩ / ⌥⌘↩, or ⌘-click |
| Open and close this window | ⌥⌘O |
| Open with another app | **File ▸ Open With ▸** and choose the app |
| Open always with another app | Hold ⌥: **Always Open With ▸**, or **Properties ▸ General ▸ Opens with: Change All…** |
| Find an app | **Open With ▸ App Store…** or **Choose Another App…** |
| Edit instead of open | **File ▸ Edit** opens the file in your editor for that type (**Settings ▸ Integrations ▸ Apps ▸ Edit with:**) |
| Show where a file is | **File ▸ Open File Location** (⌥⌘R) for items in search results, Home, aliases and libraries |
| Show it in Finder | **File ▸ Show in Finder** |

Opening more than 15 items at once asks first (**Settings ▸ Files ▸ Copy and move ▸ Ask before
opening, printing or editing more than:**). ⌥-double-click shows Properties in the Windows preset
(Finder preset: opens the item and closes the window).

## Send To

**File ▸ Send To ▸** (and the context menu) works as on Windows:

| Entry | Does |
|---|---|
| Compressed (zipped) Folder | Creates a ZIP of the selection. |
| Desktop (Create Alias) | Creates an alias on the Desktop. |
| Documents | Copies the selection into Documents. |
| Mail Recipient | Creates a new email with the items attached. For pictures, **Attach Files** offers smaller sizes first. |
| AirDrop | Sends the items with AirDrop. Hold ⌥ for **Bluetooth Device** when Bluetooth File Exchange is installed. |
| Each removable drive and network share | Copies the selection there. |
| Your own entries | See below. |

**Customize Send To…** opens the Send To folder
(`~/Library/Application Support/MacExplorer/SendTo`, or `shell:SendTo` in the address bar). Put
aliases to folders or apps in it: a folder receives a copy of the selection, an app opens it.
There is no Fax entry; macOS has no fax support.

## Quick Actions, custom actions and Services

Windows apps add their own items to the context menu ("Open with Code", "Git Bash Here"). On the
Mac these extensions work only in Finder, so MacExplorer offers two alternatives in **File ▸ Quick
Actions ▸** and the context menu:

- **Automator Quick Actions and Services** in `~/Library/Services` that accept files or folders.
  They receive the selected items.
- **Custom actions** (also **Tools ▸ Custom Actions ▸**) run a shell command or open an app for
  the selection (`%P` is the first selected path, `%F` all selected paths and `%D` the current
  folder). You can't create them in MacExplorer 1.0: they come with an imported settings file, are
  marked *Needs review* and stay off until you approve them. **Settings ▸ Integrations ▸ Quick
  Actions** lists them with a switch each (**Edit Custom Actions…** opens that list). See
  [Quick Actions and custom actions](13-automation.md#quick-actions-and-custom-actions).

The **Services ▸** submenu lists the system services that accept files, for example Terminal's
"New Terminal at Folder". Choose whether Quick Actions appear as a submenu or in the main menu
with **Settings ▸ Files ▸ Context menus ▸ Show Quick Actions and custom actions**. For Shortcuts
actions, AppleScript and other ways to drive MacExplorer from outside, see
[Automation](13-automation.md).

The Windows image commands are in **File ▸ Image ▸** (Rotate Left, Rotate Right, Set as Desktop
Picture, Convert Image…, Create PDF); media commands in **File ▸ Media ▸**. On Macs with Apple
Intelligence, **File ▸ AI Actions ▸** offers Summarize, Ask About This File… and picture tools.

## Tags

Tags are colored labels that you give to files and folders. They are Finder's tags, so Finder,
Spotlight and other apps see the same tags.

- **Tag quickly:** the colored circles in **File ▸ Tags** and in the context menu are your
  favorite tags. Click one to add it to the selection; if every selected item already has it, the
  click removes it.
- **Type tags:** **File ▸ Tags…** opens a small editor where you type tag names; suggestions come
  from your existing tags.
- **Remove:** **File ▸ Remove All Tags**.
- **Drag onto a tag:** drop items onto a tag in the navigation pane to tag them.
- **In panes and windows:** the details pane and the Properties window have a Tags field.

Each of these is one undo step. Show all items with a tag by clicking it under **Tags** in the
navigation pane or with **Go ▸ Tags ▸** (see [Tag views](08-locations-and-devices.md#tags)), or
search with `tag:` (see [Search](07-search.md#search-syntax)).

Manage tags in **Settings ▸ Navigation ▸ Tags**: colors, names, which tags appear in the
navigation pane, and the seven favorite tags. Renaming or deleting a tag there changes every
tagged item that Spotlight knows about. The favorite tags have no shortcuts by default; you can
assign, for example, ⌃1 to ⌃7 in **Settings ▸ Keyboard**.

> **Coming from Windows.** The Windows "Tags" property of photos and Office documents is called
> **Keywords** in MacExplorer. Mac tags are separate and work for every file.

## Share and AirDrop

- **Share…** in the command bar opens the system share menu: AirDrop, Mail, Messages, Notes,
  iCloud collaboration for iCloud Drive items and the share extensions you have installed. **File
  ▸ Share ▸** lists the same services as a menu.
- **AirDrop** sends straight away (**Send To ▸ AirDrop**). **Go ▸ AirDrop** (⇧⌘R) opens the AirDrop
  window. Who can send you files is set in Control Center or System Settings.
- **Share a folder on the network:** **Properties ▸ Sharing**, or **File ▸ Give Access To ▸** with
  **Specific People…**, **Advanced Sharing…** and **Remove Access**. File Sharing must be on in
  System Settings ▸ General ▸ Sharing; MacExplorer asks for an administrator password to change
  shares.

**Share while dragging:** turn on **Settings ▸ Files ▸ Drag and drop ▸ Show share targets while
dragging**, then drag files to the top of the window to drop them onto AirDrop, Mail or Messages.

## Compare folders and files

Is the backup complete? Which of two versions is the newer one, and what changed? A comparison shows
two folders or two files side by side in a tab of its own.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/comparison-dark.png">
  <img src="../images/comparison-light.png" alt="Two versions of a folder compared as trees side by side, with filters above them and symbols between them">
</picture>

**Start a comparison:**

| What you have | What to do |
|---|---|
| Two items in the same folder | Select both, right-click, **Compare** |
| Two items in different places | Right-click the first, **Remember for Comparison**; right-click the second, **Compare with "Name"** |
| Two open tabs | Right-click one of the tabs, **Compare with Tab ▸**, choose the other |

The same commands are in **Tools ▸ Compare**. You can compare a folder with a folder and a file with a
file, but not aliases, items in archives or items in the Trash.

**Folders.** Both folders are shown as trees with matching rows. The symbol in the middle says what is
going on:

| Symbol | Meaning |
|---|---|
| = | The same contents, even if the dates differ |
| ≠ | Different |
| ‹ or › in a circle | Different, and the item on this side is newer |
| ← or → | Only on this side |

Click the filters above the trees to see only some of them, for example **Right Newer** and **Only
Right**. While MacExplorer reads the files, the status bar shows the progress; the button next to it,
or ⌘., stops. Files that were not read yet are compared by size and date, and so are files that are
only in the cloud. Double-click a pair of files, or press ↩ Return, to see what is different in them;
⌘[ goes back to the folders.

**Files.** What you see depends on the files:

- **Texts** have aligned lines. Changes inside a line are highlighted, and the strip at the right edge
  shows where in the text they are. **Options ▾** in the command bar ignores white space, upper and
  lower case, or line endings. Texts over 10 MB are compared byte by byte.
- **Images** are shown side by side, or as an **Overlay** with a slider that fades from one to the
  other.
- **Other files** are compared byte by byte: you see whether they are the same, where the first
  difference is, and how many bytes differ. An inserted byte moves everything behind it, so all of
  that counts as different.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/comparison-text-dark.png">
  <img src="../images/comparison-text-light.png" alt="Two versions of a text file side by side with aligned lines and highlighted changes">
</picture>

**Copy from one side to the other:**

| Task | Keys | Command bar |
|---|---|---|
| Next, previous difference | ⌥⌘↓, ⌥⌘↑ | The arrows; they count **Difference 1 of 3** |
| Copy the selection to the left, to the right | ⌥⌘←, ⌥⌘→ | **Copy to Left**, **Copy to Right** |
| Swap the sides | – | The ⇄ button |

Before several items are copied or a file is replaced, a list shows what will be new and what will be
replaced. A newer file that would be replaced by an older one is marked in red. Replaced files go to the
Trash, and ⌘Z brings them back. Copying never deletes anything on the other side.

If another program changes the files, press ⌘R to compare again.

---

Previous: [4. Views](04-views.md) · Next: [6. Panes, preview and Quick Look](06-panes-and-preview.md) · [Contents](../USER_GUIDE.md)
