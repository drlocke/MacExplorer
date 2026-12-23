# Panes, preview and Quick Look

[User Guide](../USER_GUIDE.md) › Panes, preview and Quick Look

MacExplorer shows information about the selected items in three places: the **details pane** and
the **preview pane** on the right side of the window, and the **status bar** at the bottom. **Quick
Look** shows a file full size without opening it.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape. Shortcuts
> are those of the default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [The details pane](#the-details-pane)
- [The preview pane](#the-preview-pane)
- [Quick Look](#quick-look)
- [The status bar](#the-status-bar)

**Quick reference**

| To | Press | Menu |
|---|---|---|
| Show or hide the details pane | ⌥⌘I (also ⌥⇧⌘P) | View ▸ Details Pane, or **Details** in the command bar |
| Show or hide the preview pane | ⇧⌘P | View ▸ Preview Pane, or command bar **View ▾ ▸ Show ▸** |
| Quick Look the selection | Space | File ▸ Quick Look |
| Show or hide the status bar | ⌘/ (German keyboard: ⌘ß) | View ▸ Status Bar |

> **Coming from Windows.** The panes are the same as in File Explorer (Windows: Alt+Shift+P for
> the details pane, Alt+P for the preview pane). On the Mac, Alt combinations type special
> characters, so the shortcuts use ⌘.
>
> **Coming from Finder.** The details pane takes the place of Finder's preview column and Get
> Info; Quick Look works as you know it.

## The details pane

The details pane shows the properties of the selected item and lets you edit many of them. Turn it
on with ⌥⌘I or the **Details** button at the right end of the command bar. The setting applies to
all windows and is remembered.

The details pane and the preview pane share the same place, so turning one on turns the other off,
as on Windows. To see both, stacked, turn on **Settings ▸ View ▸ Preview pane and Quick Look ▸ Show
the Details pane and the preview pane together**. Drag the divider to change the width, or use
**View ▸ Make Details Pane Wider** and **Make Details Pane Narrower**.

![Documents in Details view with "Budget 2026.csv" selected; the details pane shows its thumbnail, name, type and size, the Open, Share, Quick Look and Properties buttons, the General properties with the Finance tag, and Activity](../images/details-pane-light.png)

### One item selected

- At the top: a large thumbnail, the name (double-click it to rename the item) and the type and
  size.
- Buttons: **Open**, **Share**, **Quick Look** and **Properties…**.
- Below: the item's properties in groups, depending on the kind of file: dates, dimensions and
  camera data for photos, title and authors for documents, artist and album for music, Git
  information in repositories, and so on. **Location** is a link that opens the folder.
- **Activity** lists recent events such as "You opened this …" and "Downloaded from … on …".
- **Related** lists files with the same name and a different extension in the same folder (for
  example a photo and its video, or a `.psd` and its `.png` export) and, for Mail attachments,
  **Open Original Email**.
- Values can be selected and copied; Control-click a row and choose **Copy** to copy "Label:
  value".

### Edit properties

Fields you can change show a hint while they are empty: **Add a tag**, **Add a title**, **Add an
author**, **Add comments**, **Add keywords**, **Add a subject**, and five rating stars.

1. Click a value and type. As soon as something changed, **Save** and **Cancel** appear.
2. Press ↩ or click **Save** to write the change into the file; press ⎋ to discard it.

⌘Z undoes a saved change. Tags are Finder tags; comments are Finder comments. Ratings, titles,
authors and keywords are written into pictures, PDFs and music files that support them.
Read-only files and locked items can't be edited.

### Several items, folders and other selections

| Selected | The details pane shows |
|---|---|
| Several items | "N items selected", a stack of thumbnails, the total size (folders are added up in the background), the range of modification dates and the values the items have in common; different values show **Multiple values**. Editing a field changes every selected file, as one undo step. |
| A folder | Type, location, dates, size and the number of items. On local drives the size is calculated automatically; on network shares click **Calculate**. |
| Nothing | The open folder: its name, the number of items and the free space on its volume. |
| A drive or volume | Type, file system, a capacity bar with the free space, encryption, and **Eject** and **Properties…** buttons. |
| An item in the Trash | Its original location, the date it was deleted, and a **Restore** button. |
| A computer in Network | Its services and address, and **Connect**. |

For files that are only in iCloud Drive or another cloud provider, the thumbnail comes from the
provider without downloading the file.

## The preview pane

The preview pane shows the content of the selected file next to the list. Turn it on with ⇧⌘P.
Like the details pane, it applies to all windows, and its width is remembered.

![Documents in Details view with "Meeting notes.md" selected; the preview pane shows the rendered Markdown with the Rendered and Source switch](../images/preview-text-light.png)

Nothing in the preview pane locks the file: you can rename, move or delete a file while it is
previewed. A new selection cancels the previous preview at once.

### What can be previewed

| Kind | Formats | In the preview |
|---|---|---|
| Pictures | JPEG, PNG, GIF and animated PNG, HEIC/HEIF, TIFF, WebP, AVIF, BMP, ICO and ICNS, PSD, camera RAW, QOI and every other format macOS can decode | Fitted to the pane, with dimensions and color profile. Pinch to zoom (up to 8×); multi-page TIFF has a page stepper. Double-click opens the picture. |
| PDF | PDF documents | Scrolling pages with zoom, **Fit Width**, page thumbnails and **Find**. Text can be selected and copied. Locked PDFs ask for the password. |
| Text and code | Plain text, logs, configuration files and source code | Syntax highlighting for 56 languages (Swift, Python, JavaScript, C#, SQL, Shell, PowerShell, YAML and more), **Line Numbers** and **Wrap Lines**. The first 2 MB are shown. Binary files are shown as a hex dump. |
| Markdown and SVG | `.md`, `.svg` | Rendered, with **Rendered** / **Source** to switch. Pictures from the internet and scripts are blocked. |
| Structured data | JSON, XML, property lists, CSV and TSV | JSON as a tree, XML and property lists as an outline, CSV and TSV as a table (up to 10,000 rows). **Format** pretty-prints JSON and XML. |
| Office and iWork | Word, Excel, PowerPoint (including the old `.doc`, `.xls`, `.ppt`), Pages, Numbers, Keynote, RTF, OpenDocument, contacts and calendar files | Through Quick Look, with sheet tabs and slide navigation; no Office installation needed. Every format for which you installed a Quick Look extension works too. |
| Web pages | HTML, MHT, web archives | Scripts and remote content are blocked; **Load Remote Content** loads it for this file. Links open in your browser only with ⌘-click. |
| Audio and video | MP4, MOV, M4V, M4A, MP3, WAV, AIFF, CAF, FLAC, AAC, ALAC and other formats macOS plays | A player with play, scrubbing, volume, full screen, Picture in Picture and AirPlay. Nothing plays until you start it; Space plays and pauses while the pane has the focus. MKV, AVI, WMV, FLV, WebM and Ogg files are not played: "Open the file with an app that supports this format." |
| Fonts | TTF, OTF, TTC, OTC, DFONT, WOFF, WOFF2 | A specimen in several sizes, with **Install Font** (or "Installed"). |
| Email | EML, EMLX, Outlook MSG | From, To, Cc, Subject, Date, the message and its attachments (click to open, Control-click to save). |
| Archives | ZIP, 7z, RAR, tar and compressed tar, ISO, CAB | The list of contents with sizes and dates, the totals, and **Extract All…**. |
| 3D models | 3MF, STL, OBJ, PLY, ABC, USDZ and other USD files, Reality files; glTF/GLB when macOS can load them | A model you can rotate, move and zoom; for 3MF and STL with its size in millimeters and the number of triangles and objects. See [3D models](#3d-models). |
| Links | Aliases, symbolic links, internet shortcuts (`.webloc`, `.url`, `.inetloc`), Windows shortcuts (`.lnk`) | The original item or the address, with **Show Original**. Windows shortcuts show their target, arguments and start folder. |

A picture in the preview pane, with its dimensions and color profile under it:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/preview-picture-dark.png">
  <img src="../images/preview-picture-light.png" alt="The Pictures folder in Large icons with &quot;Beach.png&quot; selected; the preview pane on the right shows the picture with the line 640 × 427 · sRGB IEC61966-2.1">
</picture>

Other files show their large icon. To limit the pane to pictures and icons, turn off **Settings ▸
View ▸ Advanced settings ▸ Show rich previews in the preview pane**.

### Messages you may see

| Message | Meaning |
|---|---|
| Select a file to preview. | Nothing is selected. |
| The 3D model is damaged or incomplete. / The file contains no 3D model. / This 3D model is too large for the preview. | An STL or 3MF file that MacExplorer can't show; see [3D models](#3d-models). |
| No preview available. | A folder, or a file type without a previewer. Turn on **Preview folder contents** (see below) to see folder thumbnails. |
| N items selected | Several items are selected; see the setting below. |
| This file is stored in … Download it to preview. | A cloud-only file. **Download Now** downloads it; nothing is downloaded on its own. |
| The file you are attempting to preview could harm your computer. … | A web page, web archive, SVG or Markdown file downloaded from the internet. Choose **Preview Anyway** (also in the File menu; it unblocks this file until you quit) or open the file. Quick Look shows "Preview blocked for a downloaded web file" for such files. Turn the protection off with **Block previews of downloaded web files** (below). |
| MacExplorer doesn't have permission to read this file. | macOS privacy settings block access; the button opens them. |
| Preview is taking too long. | A slow network share. **Try Again** retries. Large files on network shares show **Load Preview** instead of loading automatically. |
| Preview truncated: showing the first … | A large text file; open the file to see everything. |

### Using the preview

- Click into the pane, or press F6 until it has the focus, to scroll, select text and copy it with
  ⌘A and ⌘C. While the pane has the focus, ⌘C copies text, not files. ⎋ returns to the file list.
- Previews are read-only.
- You can drag a picture or selected text out of the preview into another app.

### 3D models

| To | Mouse or trackpad | Keyboard (focus in the preview) |
|---|---|---|
| Rotate and tilt | Drag; or turn two fingers | Arrow keys |
| Move | Drag with the right or middle button, or hold ⇧ and drag | ⇧ and the arrow keys |
| Zoom | Pinch or scroll, or the buttons above the model | + and − |
| Show the first view again | **Reset View**, or double-tap with two fingers | 0 |

- The size is width × depth × height. STL files store no unit; MacExplorer reads them in
  millimeters, like every slicer. With several objects it is the size of all of them together.
- Files from Bambu Studio, OrcaSlicer, PrusaSlicer and other programs that write 3MF work.
  MacExplorer shows the shapes, not the filament colors; the thumbnail of a 3MF file is the picture
  that the slicer stored, if there is one.
- A sliced file without a model (`.gcode.3mf`) shows the picture of its plate.
- Models with more than two million triangles and STL files over 256 MB are not shown. Open them
  with your 3D app.

### Preview settings

In **Settings ▸ View ▸ Preview pane and Quick Look**:

| Setting | Default |
|---|---|
| Block previews of downloaded web files | On |
| When several items are selected: Show a summary / Preview the focused item | Show a summary (Windows); Finder previews the focused item |
| Preview folder contents (number of items and a mosaic of pictures) | Off |
| Show the Details pane and the preview pane together | Off |

For network shares, **Settings ▸ View ▸ Network and slow volumes ▸ Load previews automatically up
to:** sets the size limit (50 MB). All View settings are listed in [Settings](09-settings.md#view).

## Quick Look

Quick Look is the Mac's instant viewer. Select one or more items and press **Space**. Press Space
or ⎋ to close it.

- With one item selected, the arrow keys keep working in the file list while the panel is open:
  hold ↓ in Details view to flip through the files.
- With two or more items selected, the panel shows only those items, with previous and next
  buttons (← and →). Press ⌘↩ in the panel for the index sheet with all of them.
- ⌘⌫, ⌘C and ⌘X act on the shown file as usual while the panel is open.
- **File ▸ Quick Look in Full Screen** opens the panel in full screen. ⎋ leaves full screen and
  closes the panel.
- Quick Look works everywhere you see files: folders, search results, Home, the Gallery, inside
  archives and in the Trash.

| Setting (Settings ▸ View ▸ Preview pane and Quick Look) | Default |
|---|---|
| Quick Look shows: Selected items only / All items in the folder (← and → then page through the whole folder) | Selected items only |
| Download cloud-only files for Quick Look | On |

**Coming from Finder.**

- In the Finder-compatible keyboard preset, ⌘Y opens Quick Look and ⌥Space opens it in full
  screen. In the Windows preset ⌘Y is Redo.
- Markup, Rotate and Trim inside the Quick Look panel are available only in Finder; macOS offers
  them to no other app. Use **File ▸ Image ▸ Rotate Left** / **Rotate Right**, Markup in **Quick
  Actions** (or **Open With ▸ Preview**), and **Open With ▸ QuickTime Player** to trim audio and
  video.

**Slide Show.** **View ▸ Slide Show** (⌥⌘Y) shows the pictures of the selection or the folder in
full screen. It is MacExplorer's own slide show and doesn't need Quick Look.

> **Coming from Windows.** Windows has no Space-bar preview. The closest is the preview pane
> (⇧⌘P), which works the same as in File Explorer.

## The status bar

The status bar at the bottom of the window shows, from left to right (the first picture in
[The preview pane](#the-preview-pane) shows "7 items", "1 item selected 54 bytes" and "926 GB
available"):

| Part | Example | Notes |
|---|---|---|
| Number of items | 7 items | The items visible in the view: hidden items count only when they are shown. With a filter it reads "7 items (filtered)" and an × button clears all filters. |
| Selection | 1 item selected 54 bytes | The total size of the selected **files**. Folders are not added up, as on Windows; select a folder and use the details pane or Properties for its size. |
| Free space | 926 GB available | The free space on the volume of the open folder. |
| Activity | A small progress item | Running copies, searches and size calculations. Click it to open the File Operations window. |
| Messages | 3 items copied | Short confirmations, and notes such as "Read-only volume". |
| View buttons | Details, Large icons | At the right end, as on Windows (⌃⇧6 and ⌃⇧2). |
| Zoom slider | — | Changes the icon size in icon layouts; off by default. |

Control-click the status bar for **Details**, **Large Icons**, **Show Free Space in Status Bar**,
**Show Zoom Slider in Status Bar**, **File Operations** and **Hide Status Bar**. The same options
are in **Settings ▸ View ▸ Status bar**: Show available space (on), Show the icon size slider
(off), Show background activity (on). Showing or hiding the status bar applies to all windows.

Sizes use binary units (1 KB = 1,024 bytes) as on Windows. Choose decimal units, like Finder, in
**Settings ▸ View ▸ Sorting and formats ▸ Size units**.

---

Previous: [5. Working with files and folders](05-files-and-folders.md) · Next: [7. Search](07-search.md) · [Contents](../USER_GUIDE.md)
