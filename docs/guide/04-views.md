# Views

[User Guide](../USER_GUIDE.md) › Views

How a folder looks is up to you: eight layouts from huge thumbnails to a detailed table,
sorting, grouping and filters, the columns of Details view, and what is shown at all (hidden
files, file name extensions, check boxes). Like File Explorer, MacExplorer remembers the view of
every folder.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape.
> Shortcuts are those of the default **Windows** keyboard preset; see
> [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [The eight layouts](#the-eight-layouts)
- [Zoom](#zoom)
- [Sort](#sort)
- [Group](#group)
- [Filter](#filter)
- [Columns in Details view](#columns-in-details-view)
- [Expand folders in Details view](#expand-folders-in-details-view)
- [Every folder remembers its view](#every-folder-remembers-its-view)
- [Folder types and templates](#folder-types-and-templates)
- [Apply a view to many folders](#apply-a-view-to-many-folders)
- [The View Options panel](#the-view-options-panel)
- [Hidden items and protected system files](#hidden-items-and-protected-system-files)
- [File name extensions](#file-name-extensions)
- [Item check boxes](#item-check-boxes)
- [Compact view and text size](#compact-view-and-text-size)
- [More display settings](#more-display-settings)

## The eight layouts

| Layout | Keys | What it shows |
|---|---|---|
| **Extra Large Icons** | ⌃⇧1 | Big thumbnails (256 points) with the name below |
| **Large Icons** | ⌃⇧2 | Thumbnails (96 points); the standard layout for pictures and videos |
| **Medium Icons** | ⌃⇧3 | Small thumbnails (48 points) |
| **Small Icons** | ⌃⇧4 | Small icons with the name to the right, in rows |
| **List** | ⌃⇧5 | Small icons and names in columns that you scroll sideways |
| **Details** | ⌃⇧6 | A table with columns such as Date modified, Type and Size; the standard layout for most folders |
| **Tiles** | ⌃⇧7 | Medium icons with the name and two lines of information, such as the type and the size |
| **Content** | ⌃⇧8 | One row per item with an icon or thumbnail, details on the left and dates and sizes on the right |

Pictures, videos, PDFs, documents and 3D models (3MF, STL, USDZ) show their content as the
thumbnail; other files show the icon of their type.

The shortcuts use the ⌃ Control key, like Ctrl+Shift+1 to 8 on Windows. They work by key
position, also on keyboards where the number row types other characters.

Choose a layout in any of these places:

- the **View** menu,
- **View** in the command bar,
- right-click the empty area of a folder ▸ **View**,
- the two buttons at the right end of the status bar (**Details** and **Large Icons**).

Switching the layout keeps the selection, the sorting, grouping and filters.

![Documents in the Tiles layout](../images/layout-tiles-light.png)

![Documents in the Content layout](../images/layout-content-light.png)

> **Coming from Finder.** Finder's icon view corresponds to Large Icons, its list view to
> Details, and its gallery view comes close to Extra Large Icons with the preview pane (⇧⌘P).
> There is no column view (Miller columns); use Details with expandable folders, or the
> navigation pane. In the **Finder-compatible** keyboard preset, ⌘1 is Large Icons, ⌘2 Details,
> ⌘3 List and ⌘4 Extra Large Icons, in addition to ⌃⇧1 to ⌃⇧8.

## Zoom

The icon layouts are really one continuous size from 16 to 256 points:

| Gesture | Effect |
|---|---|
| **⌘+** and **⌘−** (**View ▸ Zoom In** and **Zoom Out**) | Bigger or smaller icons, step by step |
| Hold ⌘ and turn the scroll wheel, or pinch on the trackpad | The same, continuously |
| **⌘0** (**View ▸ Actual Size**) | Back to the standard size of the current icon layout |

The View menu checks the icon layout whose size range you are in. Zooming out below the smallest
icons continues through List, Details, Tiles and Content; zooming in from Content goes back the
same way. **View ▸ Show Zoom Slider in Status Bar** adds a size slider to the status bar.

## Sort

**Click a column title** in Details view to sort by that column. Names and types sort A to Z
first, dates and sizes newest and largest first. Click the same title again to reverse the order.
The arrow in the title shows the direction.

**Sort by several columns:** ⇧-click a second column title to sort by it within equal values of
the first one, and ⇧-click a third for a third level. The extra columns show a small 2 or 3. A
normal click goes back to one column.

**Sort in any layout** with the **Sort By** menu: in the **View** menu, as **Sort** in the
command bar, or right-click the empty area ▸ **Sort By**. It lists Name, Date Modified, Type,
Size, Date Created, Tags, Date Added, Date Accessed, the other columns of the folder,
**Ascending** and **Descending**, and **More…** for every other property.

| Sort by | Windows preset | Finder-compatible preset |
|---|---|---|
| Name | ⌃⌥⌘1 | ⌃⌥⌘1 |
| Date Modified | ⌃⌥⌘2 | ⌃⌥⌘5 |
| Type | ⌃⌥⌘3 | ⌃⌥⌘2 |
| Size | ⌃⌥⌘4 | ⌃⌥⌘6 |
| Date Created | ⌃⌥⌘5 | – |
| Tags | ⌃⌥⌘6 | ⌃⌥⌘7 |
| Date Added | ⌃⌥⌘7 | ⌃⌥⌘4 |
| Date Last Opened | – | ⌃⌥⌘3 |

⌃⌥ is also the VoiceOver key combination. If you use VoiceOver, turn on **Settings ▸ Keyboard ▸
Avoid VoiceOver keys (⌃⌥)** and these shortcuts become ⌥⌘1 to ⌥⌘7.

How names sort:

- **Numbers by value:** "file2" comes before "file10", as on Windows. To sort digit by digit,
  turn off **Settings ▸ View ▸ Sorting and formats ▸ Sort numbers in names by value (1, 2, 10)**.
- **Folders first:** folders stay above files, also when you sort in descending order. Turn off
  **Keep folders on top, also when sorting in descending order** for the exact Windows order
  (folders at the end when descending).
- Upper and lower case are treated alike, and "Äpfel" sorts next to "Apfel".

## Group

Grouping splits the folder into sections with a heading each, such as **Today (3)**,
**Yesterday (5)** and **Earlier this week (2)**. It works in every layout.

- Choose **View ▸ Group By**, **Sort ▸ Group By** in the command bar, or right-click the empty
  area ▸ **Group By**, then a property. **(None)** (⌃⌘0) turns grouping off.
- Keys: ⌃⌘1 Name, ⌃⌘2 Date Modified, ⌃⌘3 Type, ⌃⌘4 Size, ⌃⌘5 Date Created, ⌃⌘6 Tags, ⌃⌘7 Date
  Added (Windows preset).
- **Ascending** and **Descending** in the Group By menu set the order of the groups, separately
  from the order of the items.

| Grouped by | Groups |
|---|---|
| A date | Today, Yesterday, Earlier this week, Last week, Earlier this month, Last month, Earlier this year, A long time ago (and future dates such as Tomorrow) |
| Size | Empty, Tiny (0 - 16 KB), Small (16 KB - 1 MB), Medium (1 - 128 MB), Large (128 MB - 1 GB), Huge (1 - 4 GB), Gigantic (> 4 GB) |
| Name | Letter ranges |
| Type, Tags and other values | One group per value |

Items without a value go into **Unspecified**, always last.

**Work with groups:**

- Click the arrow of a group to collapse or expand it; ⌥-click to collapse or expand all.
  **Collapse All Groups** is ⌃⌘←, **Expand All Groups** ⌃⌘→.
- Click a group's title to select all its items.
- With the keyboard: ↑ from the first item of a group moves to its title; there ← and → collapse
  and expand, Space or ↩ selects the group's items.
- Right-click a group title for Collapse Group, Collapse All Groups, Expand All Groups, Select
  All in Group and the Group By menu.

The **Downloads** folder is grouped by Date modified from the start, so new downloads are on
top under Today. Choose **Group By ▸ (None)** if you prefer a plain list; Downloads remembers
it. **Group By ▸ Date Added** (⌃⌘7) is often better for downloads, because a downloaded file
can keep an old modification date.

## Filter

Filters hide everything you are not looking for, without searching.

**Column filters (Details view).** Point at a column title and click the small arrow (**▾**)
that appears at its right edge. A list shows every value in the folder with a count, such as
"Text Document (12)". Check the values you want to see; the folder updates immediately.

- Several values in one column: items that match **any** of them.
- Filters in several columns: items that match **all** of them.
- A filtered column shows a filter symbol in its title, and the status bar says
  "12 items (filtered)".
- Dates offer ranges such as Today or Last week; sizes the size groups listed above.
- With the keyboard or VoiceOver: right-click a column title ▸ **Filter "…"** lists the same
  values.

**Kind filter (any layout).** **Filter** in the command bar (or **View ▸ Filter**) lists the
kinds Document, Picture, Video, Music, Folder and Program. Check one or more to see only items of
those kinds. The Filter button is highlighted while a filter is on.

**Clear filters** with **View ▸ Filter ▸ Clear All Filters**, or uncheck the values.

Filters belong to the visit, not to the folder: when you open another folder, it starts
unfiltered; Back brings you to the filtered view again. Filtered-out items are also removed from
the selection, so a command never acts on an item you cannot see.

## Columns in Details view

| To | Do this |
|---|---|
| Add or remove a column | Right-click any column title and check or uncheck a column, or choose **More…** for all properties |
| Move a column | Drag its title left or right (Name always stays first), or right-click ▸ **Move Column Left** / **Move Column Right** |
| Change the width | Drag the divider at the right edge of a title |
| Fit one column to its contents | Double-click the divider, or right-click ▸ **Size Column to Fit** |
| Fit all columns | ⌃+ (Control and the plus key), or right-click ▸ **Size All Columns to Fit** |
| Go back to the standard columns | Right-click ▸ **Reset Columns to Default** |

The same commands are in **View ▸ Columns** (Size All Columns to Fit is directly in the View menu).

**Choose Details…** (right-click a column title ▸ **More…**, or **View ▸ Columns ▸ Choose
Details…**) opens the full list of properties: search for one, check it to show it, use **Move
Up** and **Move Down** to order the columns and set the **Width of selected column (in
points)**. The changes apply when you click **OK**.

**The empty space.** When the window is wider than the columns, the Name column takes the room
that is left. Columns only ever get wider this way, never narrower than their own width, and they
follow when you resize the window. Under **Settings ▸ View ▸ Details view** you choose which
columns fill the space and give each a weight: a column with weight 2 gets twice as much as one
with weight 1. If a folder shows none of the chosen columns, Name fills the space. Turn off
**Fill empty space with columns** to keep every column at its own width. If you drag the divider
of a filling column to the left, the column fills the space again when you let go.

Columns are wider than the window? A horizontal scroll bar appears. Turn on **Settings ▸ View ▸
Details view ▸ Fit columns to the window width** to make the columns share the window's width
instead.

Which columns a folder starts with depends on its folder type (see
[Folder types and templates](#folder-types-and-templates)). The column menu also suggests the
properties that fit the folder: Date taken, Dimensions, Rating and Camera model for pictures;
Length, Genre, Year and Album artist for music; Date added and Where from for downloads.

## Expand folders in Details view

In Details view, folders have an arrow on the left. Click it to show the folder's contents
indented below it, without leaving the current folder.

| Keys | Effect |
|---|---|
| → | Expands the selected folders |
| ← | Collapses them; on an item inside an expanded folder, selects that folder |
| ⌥→, ⌥← | Expands or collapses everything below the selected folders |
| ⌥-click an arrow | Expands or collapses everything below that folder |
| ↩, double-click | Opens the folder as usual |

The same commands are in the **View** menu: **Expand Folder**, **Collapse Folder**, **Expand All
Subfolders**, **Collapse All Folders**. Expanded folders are remembered (**Settings ▸ View ▸
Details view ▸ Remember expanded folders**). Turn the arrows off with **Show disclosure triangles
in Details view** in the same section.

> **Coming from Finder.** This is the disclosure triangle of Finder's list view.

## Every folder remembers its view

Change the layout, sorting, grouping or columns of a folder, and the folder keeps them: the next
time you open it, in any tab or window, it looks the same. Folders you have not changed use the
view of their folder type.

| Remembered per folder | The same everywhere |
|---|---|
| Layout and icon size, sorting, grouping, columns and their widths, the View Options of the folder, collapsed groups, expanded folders, the folder type | Compact view, item check boxes, file name extensions, hidden items, the status bar, text size, the date format, which panes are shown |

Good to know:

- MacExplorer stores the views in its own settings. It writes nothing into your folders (no
  `.DS_Store` files), so folders on servers and USB drives stay clean.
- Views survive renaming and moving a folder.
- Up to 10,000 folders are remembered; the least recently used ones are forgotten first. The
  number is in **Settings ▸ Advanced ▸ Performance**.
- To have every folder use the view of its type, turn off **Settings ▸ View ▸ Folder views ▸
  Remember each folder's view settings**.

> **Coming from Windows.** This is how File Explorer behaves, without its limit of a few
> thousand folders and without the "Folder Types" registry tricks.

## Folder types and templates

Every folder has a **type**, and every type has a standard view:

| Folder type | Standard layout | Columns |
|---|---|---|
| **General items** | Details, sorted by name | Name, Date modified, Type, Size |
| **Documents** | Details, sorted by name | Name, Date modified, Type, Size |
| **Pictures** | Large Icons | Name, Date, Tags, Size, Rating |
| **Music** | Details | Name, #, Title, Contributing artists, Album |
| **Videos** | Large Icons | Name, Date, Type, Size, Length |
| **Downloads** (only the Downloads folder) | Details, newest first, grouped by Date modified | As General items |

Other places have their own fixed views: This Mac uses Tiles, the Trash and search results use
Details, Network uses Large Icons. Cloud folders get an extra Status column.

**How a folder gets its type:**

1. A type you chose for the folder (see below) always wins.
2. A type you set for a parent folder with *Also apply this template to all subfolders*.
3. Your standard folders: Documents, Pictures, Music, Movies (Videos) and Downloads. Desktop,
   your home folder and drives are General items.
4. Otherwise MacExplorer looks at the first 200 files: if more than half are pictures, music,
   videos or documents, the folder gets that type; otherwise General items. This happens once
   per folder, on fast local disks only; folders on servers and slow drives are General items.
   Turn it off with **Settings ▸ View ▸ Folder views ▸ Choose the folder type automatically
   from its contents**.

**Choose the type yourself ("Optimize this folder for"):**

- **View ▸ Folder View ▸ Optimize Folder For ▸** General items, Documents, Pictures, Music or
  Videos. The view changes at once.
- Or right-click the empty area ▸ **Customize This Folder…** (the **Customize** tab of
  Properties): **Optimize this folder for:**, with the option **Also apply this template to all
  subfolders**.

Choosing a type also resets the folder's view to that type's standard view.

## Apply a view to many folders

| You want | Do this |
|---|---|
| All folders of this type to look like the current folder | **View ▸ Folder View ▸ Apply to All Folders of This Type**, or **Settings ▸ View ▸ Folder views ▸ Apply to Folders** |
| All folders inside the current folder to look like it | **View ▸ Folder View ▸ Apply to Subfolders** |
| A folder to keep its view, whatever you apply elsewhere | **View ▸ Folder View ▸ Always Open in This View** |
| The current folder back to its type's view | **View ▸ Folder View ▸ Reset This Folder** |
| All folders of this type back to the standard view | **Settings ▸ View ▸ Folder views ▸ Reset Folders** |
| Every folder back to the standard view | **View ▸ Folder View ▸ Reset All Folders…** (also in **Settings ▸ Advanced ▸ Maintenance**) |

**Apply to Folders** works like the button of the same name in the Windows *Folder Options*:
MacExplorer asks "Do you want all folders of this type to match this folder's view settings?",
and after **Apply** every folder of that type (Documents, Pictures…) uses the current folder's
layout, sorting, grouping and columns, including folders you open later. In Settings, the line
**Current folder:** names the folder and its type the button acts on: the active tab of the
front window.

Folders set to **Always Open in This View** keep their settings in all these cases. Every action
can be undone once with **Edit ▸ Undo** (⌘Z), except **Reset All Folders…**, which asks first
and has a check box to include the folders set to *Always open in this view*.

## The View Options panel

**View ▸ Show View Options** (⌘J) opens a small floating panel, like Finder's, for the folder of
the front window. It follows you as you change tabs and windows, and every change applies at
once.

| In all layouts | In the icon layouts | In Details |
|---|---|---|
| Always open in this view · Sort by and Order · Group by · Text size · Show icon preview · Show Library Folder (only in your home folder) | Icon size (16–256) · Grid spacing · Label position (Bottom or Right) · Show item info (for example the number of items in a folder) · Background (Default, Color or a Picture) | Icon size (small or large) · Show columns, with **More…** · Use relative dates · Calculate all sizes · Show disclosure triangles |

The buttons at the bottom:

- **Use as Defaults for … Folders** makes this view the standard view of the folder's type (the
  same as Apply to Folders). Hold ⌥ to change it to **Use as Defaults for All Folders**.
- **Restore to Defaults** resets the folders of this type.
- **Apply to Sub-folders** applies the view to all folders inside this one.

Home, This Mac and Network have no folder settings; the buttons are disabled there.

## Hidden items and protected system files

macOS hides some files: names that start with a period (such as `.zshrc`) and items with the
"hidden" flag (such as the Library folder in your home folder).

**Show hidden items:** press **⇧⌘.**, or choose **View ▸ Show ▸ Hidden Items**, or **View** in the
command bar ▸ **Show ▸ Hidden Items**. The setting applies to all windows. Hidden items look
faded, so you can tell them apart. In Settings, the same option is **Settings ▸ View ▸ Advanced
settings ▸ Hidden files and folders:** *Don't show hidden files, folders, or drives* (default) or
*Show hidden files, folders, and drives*.

**Hide or unhide items yourself:** select them and choose **View ▸ Hide Selected Items**. On
hidden items the command reads **Unhide Selected Items**. Items whose name starts with a period
always stay hidden; MacExplorer tells you when it cannot unhide them.

**Protected operating system files** stay hidden even when hidden items are shown: the files of
macOS on the system volume and the helper files that macOS leaves in folders and on drives
(`.DS_Store`, `.Spotlight-V100`, `.Trashes`, `._` files and similar). To see them, show hidden
items and turn off **Settings ▸ View ▸ Advanced settings ▸ Hide protected operating system files
(Recommended)** (or choose **View ▸ Show ▸ Protected Operating System Files**). MacExplorer
warns you first: "You have chosen to display protected operating system files. Are you sure you
want to display them?"

> **Coming from Finder.** ⇧⌘. is the same shortcut as in Finder. MacExplorer keeps its own
> setting; to use Finder's (and have both apps agree), turn on **Settings ▸ Integrations ▸
> Finder ▸ Use Finder's settings for invisible files and filename extensions**.

## File name extensions

MacExplorer **shows file name extensions** (`Report.docx`, not `Report`). This differs from the
Windows default on purpose: an extension tells you what a file is, and hidden extensions make
fake documents such as `invoice.pdf.app` easy to miss.

To hide them as Windows does, turn off **View ▸ Show ▸ File Name Extensions**, or turn on
**Settings ▸ View ▸ Advanced settings ▸ Hide extensions for known file types**. Then:

- an extension is hidden only when macOS knows the type and an app can open it,
- names that would look like another type keep their full name (`invoice.pdf.app`),
- apps never show `.app`,
- the *Hide extension* choice that Finder stores for a single file is respected.

While extensions are hidden, renaming changes only the name before the extension, so you cannot
remove an extension by accident.

## Item check boxes

**View ▸ Show ▸ Item Check Boxes** (or **Settings ▸ View ▸ Advanced settings ▸ Use check boxes
to select items**) adds a check box to every item, in all windows. Click check boxes to select
several items without holding ⌘, which is handy when you work with the mouse or trackpad alone.

- The boxes appear when you point at an item and on all items as soon as something is selected.
- In Details view, a box in the Name column title selects all items or none.

## Compact view and text size

**Compact view** reduces the space between items: smaller rows in Details view, tighter icon
grids and a denser navigation pane. Choose **View ▸ Compact View** (also in **View** in the
command bar), or turn on **Settings ▸ View ▸ Advanced settings ▸ Decrease space between items
(compact view)**. It applies to all windows.

**Text size** can be set in two ways:

| What | Where | Range |
|---|---|---|
| The text size of MacExplorer as a whole | **View ▸ Text Size ▸ Bigger** (⌃⌘+), **Smaller** (⌃⌘−), **Default Size**; or **Settings ▸ Accessibility ▸ Text size:** *Follow system* or *Custom* | 85 % to 225 % |
| The size of item names in one family of layouts | **View Options** panel (⌘J) ▸ **Text size:** | 10 to 16 points; icon layouts 12, all others 13 by default |

The second one applies to all folders shown in the same family of layouts (the four icon
layouts share one size; List, Details, Tiles and Content each have their own). Zoom (⌘+ and ⌘−)
changes the icon size, not the text.

## More display settings

**Settings ▸ View** has more options. The most asked-for ones:

| Setting | Default | What it does |
|---|---|---|
| **Always show icons, never thumbnails** | Off | Faster in folders with many pictures |
| **Show folder contents on folder icons** | On | Folder icons show what is inside |
| **Show tag colors next to names** | On | The colored dots of Finder tags |
| **Size units:** | Binary (1 KB = 1,024 bytes) | *Decimal (1 KB = 1,000 bytes, like Finder)* |
| **Size column:** | Adaptive units (KB, MB, GB) | *Always in KB (classic Windows)* |
| **Dates:** | Short (date and time) | *Medium (with month name)* or *Relative (Today, Yesterday)* |
| **Calculate folder sizes** | Off | Show the size of folders in the Size column |
| **Shorten long names in the middle** | On | Keeps the end of long names, such as the number and extension, visible |
| **Use alternating row colors** | Off | Striped rows in Details view |
| **Fill empty space with columns** | On | The Name column, or the columns you choose, use the room next to the last column ([Columns in Details view](#columns-in-details-view)) |
| **Show pop-up descriptions for items** | On | The tooltip with type, size and date when you point at an item |
| **Show status bar** | On | The bar at the bottom of the window (also **View ▸ Status Bar**, ⌘/) |

**Settings ▸ View ▸ Network and slow volumes** turns thumbnails and other expensive details off
for servers, so that slow connections stay fast. [Settings](09-settings.md) describes every
option.

---

Previous: [3. Tabs and windows](03-tabs-and-windows.md) · Next: [5. Working with files and folders](05-files-and-folders.md) · [Contents](../USER_GUIDE.md)
