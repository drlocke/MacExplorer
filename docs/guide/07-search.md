# Search

[User Guide](../USER_GUIDE.md) › Search

MacExplorer searches like File Explorer: type into the search box and it searches the folder you
are in **and all its subfolders**. It uses the Mac's Spotlight index where one exists and searches
other places, such as USB sticks and network shares, directly. You can narrow a search with the
same keywords as on Windows (`kind:`, `size:`, `datemodified:` …).

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape, ⇥ Tab.
> Shortcuts are those of the default **Windows** keyboard preset; see
> [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [Start a search](#start-a-search)
- [Where MacExplorer searches](#where-macexplorer-searches)
- [The scope bar](#the-scope-bar)
- [Working with results](#working-with-results)
- [Search syntax](#search-syntax)
- [Search options](#search-options)
- [Indexed and non-indexed locations](#indexed-and-non-indexed-locations)
- [Accents and umlauts (diacritics)](#accents-and-umlauts-diacritics)
- [Saved searches and search links](#saved-searches-and-search-links)
- [History and suggestions](#history-and-suggestions)
- [Natural language search](#natural-language-search)
- [Coming from Windows](#coming-from-windows)

**Quick reference**

| To | Press |
|---|---|
| Go to the search box | ⌘F or F3 |
| Search This Mac | ⌥⌘F |
| Run the search now | ↩ |
| Show recent searches and suggestions | ↓ in the search box |
| Run the search in a new tab | ⌘↩ in the search box |
| Save the search | ⌘S while results are shown |
| Close the search and go back | ⎋ (twice when suggestions are open), or × |
| Go from the search box to the results | ⇥ |

## Start a search

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/address-bar-dark.png">
  <img src="../images/address-bar-light.png" alt="The search box &quot;Search Documents&quot; at the right end of the address bar">
</picture>

1. Open the folder you want to search, for example Documents. The search box says **Search
   Documents**.
2. Press ⌘F (or F3, or click the box) and type. Results appear while you type.
3. Open a result with a double-click or ↩, or work with it like any file.
4. Press ⎋ or click × to close the search. You are back in the folder, with the same selection.

While results are shown, the address bar ends with **Search Results in Documents** and the tab is
named after your search. **Back** returns to the folder and **Forward** to the results. Every tab
has its own search, so you can keep several searches open side by side.

If you prefer to press ↩ before anything is searched (as in Windows 11), turn off **Settings ▸
Search ▸ While typing ▸ Show results as I type**.

Typing in the file list itself selects the item whose name starts with what you type. To send
those keystrokes to the search box instead, set **Settings ▸ View ▸ Advanced settings ▸ When typing
into list view** to **Automatically type into the search box**.

## Where MacExplorer searches

By default a search covers the **current folder and all its subfolders**, as on Windows. While
results are shown, the **scope bar** above them lets you change where to search; the search runs
again at once.

| Scope bar item | Searches |
|---|---|
| This Mac | All local drives and your home folder. Network shares are not included. |
| “Documents” | The folder and all its subfolders (the default). |
| “Documents” only | Only the items directly in the folder. |
| Shared | All connected network shares (shown while one is connected). |
| Search Again In ▾ | This Mac, Home, iCloud Drive, each drive by name, Libraries, then **File Contents** (search again including contents), **Internet** (your web browser) and **Custom…** (pick one or more folders). |

**Edit ▸ Find ▸** holds the same choices: **Find…** (⌘F), **Find in This Mac** (⌥⌘F), **Find in
“Folder”**, and **Search In ▸** This Mac, Current Folder, All Subfolders, Shared or Custom….

**Choose the default.** **Settings ▸ Search ▸ Search scope ▸ When performing a search:**

| Choice | Each new search starts in |
|---|---|
| Search the Current Folder (default) | The current folder and its subfolders, like Windows File Explorer. |
| Search This Mac | The whole Mac, like Finder. |
| Use the Previous Search Scope | Whatever you last chose in the scope bar. |

> **Coming from Finder.** Finder searches the whole Mac by default. Choose **Search This Mac** to
> keep that habit; **Use Finder’s Setting** next to the pop-up copies Finder's choice.

The search box always tells you where the next search will look. On the This Mac page it reads
**Search This Mac**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/this-mac-dark.png">
  <img src="../images/this-mac-light.png" alt="The This Mac page; the search box at the top right reads &quot;Search This Mac&quot;">
</picture>

Some places always search in a fixed way:

| Where you search | What is searched |
|---|---|
| Home | Everything in the Spotlight index, plus your pinned, favorite and recent items. |
| Trash | The items in the Trash, by their original names. |
| Gallery | The photos and videos of the Gallery. |
| A tag view | The items with that tag (search within the tag). |
| Inside an opened archive | That archive. |
| A library | All folders of the library. |
| Network | The names of the computers or shares listed. |

## The scope bar

While results are shown, the scope bar (Windows 10's Search tab) offers, from left to right:

- **Search:** and the location items described above.
- **Contents**: search file contents too, also in places Spotlight doesn't index.
- **Date Modified ▾**: Today, Yesterday, This week, Last week, This month, Last month, This year,
  Last year, and **Custom Range…** (a calendar: click a day, or drag across days).
- **Kind ▾**: Document, Picture, Music, Video, Folder and the other kinds.
- **Size ▾**: Empty, Tiny, Small, Medium, Large, Huge, Gigantic.
- **Other Properties ▾**: properties that suit the folder, such as Type, Authors or Tags.
- **Recent Searches ▾**, **Advanced Options ▾** (see [Search options](#search-options)), **Save
  Search…**, **Open File Location** and **Copy Search Link**.
- **×** closes the search.

The Date Modified, Kind, Size and Other Properties menus write a keyword into the search box, for
example `datemodified:this week`, so you always see exactly what is searched and can edit it. The
same menus are in **Edit ▸ Find ▸ Search Options ▸** and in the command bar's **Search Options ▾**.

## Working with results

- Results look like any folder: choose the layout, sort, group and add columns. The **Folder**
  column shows where each item is.
- Everything in [Working with files and folders](05-files-and-folders.md) works on results: copy,
  cut, drag, rename, delete, Quick Look, the preview and details panes. Items cut from results come
  from many folders; pasting them moves them all into one folder.
- **File ▸ Open File Location** (⌥⌘R) opens the folder of a result with the item selected.
- Results stay up to date while files change (**Settings ▸ Search ▸ While typing ▸ Keep search
  results up to date**). The status bar counts the results.
- Matching words are highlighted in the names.
- Typing more words narrows the results at once.
- No results? The empty page offers the same **Search Again In** choices as buttons.

## Search syntax

### Words and phrases

| You type | MacExplorer finds |
|---|---|
| `report` | Items with "report" anywhere in the name, in a property such as the title or tags, and, in indexed locations, in the contents. |
| `budget 2026` | Items that match **both** words (each word may match a different property). |
| `report OR invoice` | Items that match either word. `AND`, `OR` and `NOT` must be in capital letters. |
| `report NOT draft`, `report -draft` | Items with "report" but without "draft". |
| `"annual report"` | The exact phrase. |
| `(report OR invoice) 2026` | Parentheses group words. |
| `*.pdf`, `IMG_????.jpg` | Wildcards: `*` stands for any characters, `?` for exactly one. A word with a wildcard must match the whole name. |

Upper and lower case never matter. Without parentheses, `AND` and `OR` are read from left to right.
Text that MacExplorer can't read as a keyword is simply searched as text, so a typo never causes an
error.

By default a word matches anywhere in a name: `rep` finds "Report.docx" and "Monthly report.pdf".
To match only at the start of words, as classic Windows does, set **Settings ▸ Search ▸ Matching ▸
Match names:** to **At the start of words**. **Find names with small typos** (off by default) also
finds "report" when you type "reprot".

### Properties

Write a property, a colon and a value: `kind:picture`. Recognized keywords are shown in color.

| Keyword | Example | Finds |
|---|---|---|
| `kind:` | `kind:document`, `kind:picture`, `kind:music`, `kind:video`, `kind:folder` | Items of that kind (see the list below). |
| `ext:` | `ext:pdf`, `ext:(docx OR xlsx)` | Items with that extension (the dot is optional). |
| `type:` | `type:"PDF document"`, `type:com.adobe.pdf` | Items of that type (type name, extension or type identifier). |
| `name:`, `filename:` | `name:invoice` | Only the name, not other properties. |
| `size:` | `size:>10MB`, `size:large`, `size:5kb..10kb` | Items of that size. |
| `datemodified:`, `modified:` | `datemodified:this week`, `modified:>1/1/2026` | Items changed then. |
| `datecreated:`, `created:` | `created:2025` | Items created then. |
| `dateaccessed:`, `dateadded:`, `lastopened:`, `datetaken:`, `date:` | `datetaken:last year` | The other dates (`date:` is the main date of each kind of item). |
| `tag:`, `tags:` | `tag:Finance`, `tags:[]` | Items with a tag; `[]` finds items without tags. |
| `author:`, `by:` | `author:alex` | Documents by an author. |
| `title:`, `subject:`, `keywords:`, `comment:` | `title:"Quarterly results"` | Document properties. |
| `folder:`, `under:`, `in:` | `folder:Projects` | Items anywhere below a folder of that name. |
| `foldername:` | `foldername:2026` | Items whose own folder has that name. |
| `path:` | `path:/Users/alex/Documents` | Items below that path. |
| `content:` | `content:"purchase order"` | Words in the contents only. |
| `rating:`, `width:`, `height:`, `dimensions:`, `pages:`, `artist:`, `album:`, `cameramodel:` … | `width:>4000` | Many more properties; most column names work as keywords. |

A value can be a group: `author:(alex OR sam)`, `tag:(red blue)` (both tags). The canonical Windows
names work too, for example `System.Size:>1MB` or `System.FileExtension:=".txt"`.

**Kinds** (`kind:`): calendar, communication, contact, document (also docs, text, spreadsheets,
presentations), email, feed, folder, game, instantmessage, journal, link, movie, music, note,
picture (also pics), playlist, program, recordedtv, savedsearch, task, video, webhistory and
unknown. `kind:movie` and `kind:video` both find an `.mp4` file.

**Sizes** (`size:`): numbers without a unit are bytes; units are B, KB, MB, GB and TB, always 1 KB =
1,024 bytes. The named sizes are those of Windows:

| Value | Size |
|---|---|
| `empty` | 0 bytes |
| `tiny` | up to 16 KB |
| `small` | 16 KB to 1 MB |
| `medium` | 1 MB to 128 MB |
| `large` | 128 MB to 1 GB |
| `huge` | 1 GB to 4 GB |
| `gigantic` | more than 4 GB |

Folders have no size and never match `size:`.

**Dates** accept:

- `today`, `yesterday`, `tomorrow`;
- `this week`, `last week`, `next week`, and the same with `month` and `year`;
- `past week`, `past month`, `past year` (the last 7 days, month or year up to now);
- `earlier this week`, `earlier this month`, `earlier this year`, `a long time ago` (the date groups of
  the Details view);
- weekday and month names (`monday`, `february`);
- dates in your Mac's format (`1/31/2026` in English US) or ISO format (`2026-01-31`), a year
  (`2025`) or a month (`2026-01`).

Phrases with spaces work without quotes after a date keyword (`datemodified:last week`).

### Comparisons and operators

| Operator | Example | Meaning |
|---|---|---|
| `>` `<` `>=` `<=` | `size:>500MB`, `modified:<2025` | Greater, less (or equal). |
| `=` | `ext:=pdf` | Exactly equal. |
| `..` | `datemodified:1/1/2026..1/31/2026` | From … to, including both ends (here all of 31 January). |
| `-` or `NOT` after the colon | `kind:-folder` | Not this value. |
| `~<`, `~>` | `name:~<IMG`, `name:~>final` | Starts with, ends with. |
| `~=`, `~!` | `title:~=round` | Contains, doesn't contain. |
| `~` | `name:~"Rep?rt*"` | Wildcard pattern. |
| `$=` | `title:$="annual report"` | Exactly these words in this order. |
| `[]` | `tag:[]`, `author:-[]` | No value; `-[]` means "has a value". |

### Examples

| Search | Finds |
|---|---|
| `kind:picture datetaken:last year` | Last year's photos. |
| `ext:pdf size:>10MB` | PDF files larger than 10 MB. |
| `invoice datemodified:this month -draft` | This month's invoices that don't contain "draft". |
| `kind:document author:alex modified:>2026-01-01` | Documents by alex changed this year. |
| `tag:Finance OR tag:Taxes` | Items with either tag. |
| `*.dmg folder:Downloads` | Disk images somewhere below a Downloads folder. |

**German keywords.** When MacExplorer runs in German, the German keywords work as well, for example
`art:bild`, `größe:>10MB` (also `groesse:`), `änderungsdatum:letzte woche`, and `UND`, `ODER`,
`NICHT`. English keywords always work. **Edit ▸ Find ▸ Search Options ▸ Search Syntax…** shows a
syntax reference in the app.

## Search options

**Advanced Options ▾** in the scope bar (and **Edit ▸ Find ▸ Advanced Options ▸**) switches what is
searched in places Spotlight doesn't index. The same switches are in **Settings ▸ Search ▸ When
searching non-indexed locations**:

| Option | Settings name | Default |
|---|---|---|
| File Contents | Always search file names and contents (this might take several minutes) | Off |
| System Files | Include system folders | On |
| Zipped (Compressed) Folders | Include compressed files (ZIP, TAR, 7z…) | Off |
| Change Indexed Locations… | Opens **Settings ▸ Search ▸ Index**, with a button for the Spotlight settings | — |

With **Zipped (Compressed) Folders** on, results include items inside ZIP, tar, 7z, RAR, CAB and ISO
files; opening one opens the archive with the item selected.

## Indexed and non-indexed locations

The Mac keeps a search index, **Spotlight**, for your startup disk and most other disks. Searches
in indexed locations are fast and include file contents. Locations Spotlight doesn't index (many
USB sticks, network shares, disks you excluded in System Settings ▸ Spotlight) are searched by
walking through the folders. This is slower, and contents are searched only with **File Contents**
on.

When a search includes such a location, a bar above the results says "Searches might be slow in
locations Spotlight doesn't index", with **Spotlight Settings…**, **Turn On Indexing for This
Volume…** (for local drives; asks for an administrator password) and **Don’t Show Again**.

More settings in **Settings ▸ Search**:

| Setting | Default | Use it to |
|---|---|---|
| How to search ▸ Don’t use the Spotlight index when searching folders (searches might take longer) | Off | Find files Spotlight misses, at the cost of speed. Home and tag views always use the index. |
| When searching non-indexed locations ▸ When searching This Mac, also search drives Spotlight doesn’t index (slower) | On | Include unindexed drives in This Mac searches. |
| When searching non-indexed locations ▸ Skip the contents of files larger than: | 100 MB | Keep content searches fast. |
| Matching ▸ Search the contents of: | All listed types except Text in images | Choose which file types are searched inside (plain text, source code, PDF, Word, Excel, PowerPoint, OpenDocument, RTF, HTML, Markdown, JSON, XML, CSV, web archives). |
| Matching ▸ Search text in images (slower) | Off | Find words in screenshots and scans. |
| Index ▸ Fast name search for drives Spotlight doesn’t index | Off | Let MacExplorer keep its own name index for chosen locations. Turning it off deletes that index. |
| Search scope ▸ When searching This Mac, search only my home folder and external drives | Off | Leave system folders out of This Mac searches. |

The complete list of search settings is in [Settings](09-settings.md#search).

## Accents and umlauts (diacritics)

By default MacExplorer ignores accents: `cafe` finds "Café.txt". (To tell them apart, turn on
**Settings ▸ Search ▸ Matching ▸ Treat characters with diacritics as different (é ≠ e)**.)

There is one difference in **indexed** locations, which comes from Spotlight: Spotlight ignores
the accents of é, è, ç, ñ, ï, ë and ø, and treats ß like ss, but it keeps **ä, ö, ü and å**
distinct. So:

| You type | In indexed locations | In non-indexed locations |
|---|---|---|
| `grün` | Finds "Grün.txt" and "Grun.txt" | Finds both |
| `grun` | Finds "Grun.txt", **not** "Grün.txt" | Finds both |
| `cafe` | Finds "Café.txt" | Finds "Café.txt" |

If you don't find a file with an umlaut, type the umlaut (`grün`), which finds both spellings
everywhere.

## Saved searches and search links

**Save Search…** (⌘S, in the scope bar or **Edit ▸ Find**) saves the search with its scope, options
and view (layout, columns, sort) in **Saved Searches** in your Library folder
(`~/Library/Saved Searches`), the place Finder uses for Smart Folders. Opening a saved search runs
it again, so the results are always current, and Finder can open the same file. Pin a saved search
to the navigation pane with **File ▸ Pin to Quick Access** (⌃⌘T).

**Copy Search Link** copies a link such as
`macexplorer://search?q=kind%3Apicture&scope=thisMac`. Paste it into the address bar, a note or
another app's link to open the same search. Windows `search-ms:` links and `.search-ms` saved
searches are understood too; Windows folders in them are matched to your Mac folders where
possible.

## History and suggestions

- With the search box empty, press ↓ to see your recent searches. ↩ runs the highlighted one;
  ⌫ removes it from the list.
- While you type, the drop-down suggests matching **Files**, **Tags** and filters (**Add a Search
  Filter**).
- **Edit ▸ Find ▸ Recent Searches ▸** lists the last 10 searches and **Clear Search History**.
- To keep no search history at all, turn off **Settings ▸ Privacy ▸ History ▸ Save search history**.

## Natural language search

On Macs with Apple Intelligence, **Settings ▸ Search ▸ Matching ▸ Natural language search** lets you
type questions such as "pdfs from last week about taxes". MacExplorer turns them into keywords
(`kind:=document ext:pdf datemodified:"last week" taxes`), shows them in the search box so you can
check and change them, and then searches. The setting is off by default and hidden on Macs without
Apple Intelligence.

## Coming from Windows

The **Search** tab of Windows 7 Folder Options had four check boxes. MacExplorer has no such tab,
but each option has a setting with the same effect in **Settings ▸ Search**:

| Windows 7 option | MacExplorer setting | Default |
|---|---|---|
| Find partial matches | **Matching ▸ Match names:** *Anywhere in the name* or *At the start of words* (only the beginnings of words match, the classic Windows behavior) | Anywhere in the name |
| Use natural language search | **Matching ▸ Natural language search** (shown only on Macs with Apple Intelligence) | Off |
| Include subfolders in search results when searching in file folders | **Search scope ▸ When performing a search:** *Search the Current Folder* (the folder and all its subfolders), *Search This Mac* or *Use the Previous Search Scope*. For a single search without subfolders, click **“Folder” only** in the scope bar. | Search the Current Folder |
| Don't use the index when searching in file folders for system files | **How to search ▸ Don’t use the Spotlight index when searching folders (searches might take longer)** | Off |

Other Windows search features:

| Windows | MacExplorer |
|---|---|
| Search tab of the Windows 10 ribbon | The scope bar above the results, and **Edit ▸ Find ▸**. |
| Search options ▾ in Windows 11 | **Search Options ▾** in the command bar while searching. |
| Indexing Options in the Control Panel | **Settings ▸ Search ▸ Index** (**Change Indexed Locations…** opens it); its **Spotlight Settings…** button opens System Settings ▸ Spotlight. |
| "Search again in ▸ Internet" | **Search Again In ▸ Internet**; the search engine address is in **Settings ▸ Search ▸ Search scope**. |
| Saved searches (`.search-ms`) | Saved searches (`.savedSearch`); `.search-ms` files can be opened. |
| Advanced Query Syntax | Supported as described in [Search syntax](#search-syntax). |

---

Previous: [6. Panes, preview and Quick Look](06-panes-and-preview.md) · Next: [8. Locations, drives and devices](08-locations-and-devices.md) · [Contents](../USER_GUIDE.md)
