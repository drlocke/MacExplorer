# Changelog

All notable changes to MacExplorer are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and MacExplorer
uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-29

Two folders side by side, workspaces, comparing, disk space analysis, automatic rules and a list of your
servers: MacExplorer 1.1 adds tools for the bigger jobs, and searches answer much faster.

### Added

- **Servers** in the navigation pane keep your servers in groups, with every way into them. Files over
  SMB, WebDAV, NFS and FTP open in MacExplorer; Terminal, Remote Desktop and Screen Sharing open their
  app. A group shows all its servers with their status and a button for each way in. Paste a link to
  fill in a new server, add computers from the Network page, or import hosts from your SSH
  configuration. MacExplorer checks whether a server answers only when you open it.
- **Passwords for your servers.** Save a password for the user of a server, and files and Terminal sign
  in without asking. It is kept in your keychain, is never shown again, and is not part of exported
  settings. Mapped drives use it when they reconnect. When a server refuses it, macOS asks for the right
  one. The Windows App and Screen Sharing keep their own passwords.
- **Find Command or Folder…** (⌥⌘P, Go menu) is one search field for everything MacExplorer can do or
  open. Type a few letters of a command, folder, open tab, workspace, saved search or setting and press
  Return. German, English and Windows names work, commands act on your selection, and the shortcut of
  each command is shown next to it.
- The columns of Details view fill the empty space next to the last column and follow the window
  when it is resized. By default the Name column takes all of it; *Settings ▸ View ▸ Details view*
  chooses the columns and their weights, or turns this off. Columns only get wider, never narrower
  than their own width.
- **Two Folders** (⌥⇧⌘S, or the button in the command bar) shows two folders side by side in one tab.
  Each side has its own path, history, selection and status line. **Copy →** and **Move →** send the
  selection to the other side (⌥⇧⌘K, ⌥⇧⌘M).
- **Workspaces** in the navigation pane save all tabs of a window with their folders and views. A
  click, or ⌥⇧⌘1 to ⌥⇧⌘9, replaces the tabs of the window with the saved ones; ⇧⌘T brings back the
  previous tabs. A workspace changes only when you choose **Update with Current Tabs**.
- The sections of the navigation pane go in the order you like: drag a title, choose **Move Up** or
  **Move Down** in its context menu, or use the list in *Settings ▸ Navigation*. **Workspaces** and
  **Servers** start at the bottom and folded, and unfold when you add something. The order and the
  folded sections are the same in all windows and are remembered.
- 3D models: `.3mf` and `.stl` files show the model as their thumbnail in every layout and in the
  details pane; a 3MF file shows the picture its slicer stored in it. The preview pane shows 3MF
  files, too: rotate, move and zoom the model with the mouse, the trackpad or the keyboard, and see
  its size in millimeters and the number of triangles and objects. Damaged and very large models
  say why there is no preview.
- **Analyze Disk Space** (context menu of folders and drives, File menu, and command bar for a
  selected drive) shows what uses the space: a ring chart next to the list of folders, largest first,
  and the largest files. It runs only when you start it. All file commands work on the results.
- **Duplicates** on the same page finds files with identical contents and suggests which copies can
  go. They move to the Trash with undo, and one file of every group always stays.
- **Compare** two folders or two files in a tab. Folders are shown side by side with what is
  different, newer or missing on each side; texts with aligned lines and highlighted changes, images
  side by side or overlaid, other files byte by byte. **Copy to Left** and **Copy to Right** (⌥⌘←,
  ⌥⌘→) show first what will be new and what will be replaced, and Undo brings replaced files back.
  Select two items and choose **Compare**, use **Remember for Comparison** for items in different
  places, or **Compare with Tab**.
- **Automatic Rules** (Tools menu) tidy up folders for you: "When an item appears in Downloads and its
  kind is PDF, move it to Invoices and add the tag Invoice". Start from an example or from **Create
  Rule for This Folder…** in the context menu, and see in the preview what a rule would do before you
  turn it on. Rules move, copy, rename, tag, sort into subfolders by date or kind, compress, extract,
  open, notify, and run shortcuts and scripts. Every change is listed under **Activity** with Undo, and
  a rule never deletes anything permanently. Rules work while MacExplorer is open.
- **Free up space in the cloud.** Files you copy, move or save into OneDrive, Google Drive, iCloud Drive
  or another cloud can give back their space on your Mac once they are uploaded: right away, or after 1
  or 7 days without opening (Settings ▸ Files ▸ Cloud, off by default). **Free Up Space in …** in the
  context menu of a cloud shows what is on this Mac, what can be freed and what stays, before it frees
  anything. The rule **Keep cloud folders lean** does it regularly. A file is freed only when macOS
  reports it as uploaded, and never while it is open, changed, in conflict or always kept on this
  device.
- The details pane explains what it means that a file is only in the cloud. Nextcloud, Proton Drive,
  Synology Drive and Egnyte show their own name.

### Changed

- Your home folder is one of the default pinned folders in Quick access. Existing installations get
  it once at the top of the list; unpin it and it stays away.

### Fixed

- Searches in a folder, such as `*.3mf` in Downloads, no longer seem to run without end. Results
  are read many times faster, appear while the search is still running, and Stop takes effect at
  once. When Spotlight does not answer right away, or may not look into the folder and would return
  files from the whole Mac instead, MacExplorer searches the folder itself without waiting.
- Details view shows the colored tag dots after the names, and the cloud status badges on the icons.
  They were missing unless the Tags or Availability status column was shown.
- The colors of tags show in the Tags row of context menus, which drew every circle gray, and on
  the files in search results and tag views.
- An external drive that macOS has not fully described yet right after it was connected also
  appears between This Mac and Network, not only inside This Mac.
- Folders that are only in the cloud open and expand in the navigation pane instead of showing an
  error, and a slow cloud no longer holds up other folders.
- A ZIP or another archive that is only in the cloud is downloaded when you open or extract it, and
  not before.
- Files that are only in the cloud are no longer downloaded by accident by the Gallery, by Properties,
  by searches inside archives, by Clean Up, or by looking for a Git repository.
- Free Up Space leaves **Always Keep on This Device** on when the cloud refuses to free the item.
- A file that changed both here and in the cloud shows **Conflict** instead of **Sync error**.
- A new network location with a web (WebDAV) or FTP address opens in MacExplorer when "Open this
  network location" is on; it opened in the browser. WebDAV and NFS addresses with a folder, such as
  `https://cloud.example.com/remote.php/dav/files/me`, connect to that folder.

## [1.0.4] - 2026-12-19

### Added

- MacExplorer updates itself. At the first launch it asks whether it may check GitHub for a new
  version once a day (Settings ▸ Advanced ▸ Updates); MacExplorer ▸ Check for Updates… checks at
  once. A new version is offered with Install and Relaunch, Remind Me Later and Skip This Version,
  and installs from the verified disk image or, for a Homebrew installation, with Homebrew.

## [1.0.3] - 2026-12-19

### Fixed

- Dragging a file out of a ZIP archive into an app that receives it through file coordination,
  such as a 3D slicer with an STL or 3MF file, no longer makes MacExplorer quit unexpectedly. The
  same applies to files dragged from a camera or phone and to images dragged out of the preview.

## [1.0.2] - 2026-12-16

### Fixed

- Context menus and the command bar menus show their icons again on macOS 27, which hides menu
  icons unless an app asks for them.
- *Make Default* in *Settings ▸ Advanced ▸ Default file manager*: since macOS 26.6.2 only Finder
  may open folders. MacExplorer now still takes over “Show in Finder” requests from other apps
  and explains that folders keep opening in Finder, instead of changing nothing.
- The descriptor limit MacExplorer sets at launch is kept on macOS 27, where Foundation raised
  it again later.

## [1.0.1] - 2026-12-16

### Added

- Install and update MacExplorer with Homebrew from the project's tap: `brew tap drlocke/tap`,
  `brew trust --cask drlocke/tap/macexplorer`, `brew install --cask macexplorer`.

### Fixed

- *Settings ▸ Keyboard ▸ Customize shortcuts*: the command list scrolls again, so every command
  can be reached, not only the first rows.
- *Make Default* in *Settings ▸ Advanced ▸ Default file manager*: when macOS refuses the change,
  MacExplorer says so and what to try, instead of "MacExplorer.app can't be read".
- Recorded TV files (.wtv, .dvr-ms) count as videos in searches such as `kind:video` also where
  macOS doesn't know these file types.

## [1.0.0] - 2026-12-16

The first version: a native macOS file manager with the behavior of the Windows 11 File
Explorer and the look and feel of a Mac app. It runs on macOS 26 or later, on Apple silicon and
Intel, in English and German.

### Added

#### Copy, cut and paste

- Cut, copy and paste files with ⌘X, ⌘C and ⌘V (⌘ Command), with Windows semantics: a cut item
  is dimmed until it is pasted, and ⎋ Escape cancels a pending cut.
- Works together with Finder's pasteboard: files copied in Finder paste as copies, and
  *Move Item Here* (⌥⌘V, ⌥ Option) moves.
- Windows copy names in the same folder ("Name - Copy (2).txt", German „Name - Kopie (2).txt“),
  or Finder-style names ("Name copy 2.txt") with *Settings ▸ Files ▸ Name copies and aliases*.
- *Replace or Skip Files* and *Let me decide for each file* dialogs, folder merge confirmation,
  and error dialogs with Try Again, Skip and Cancel.
- A *File Operations* window with one row per job, pause, resume, cancel and a speed graph, plus
  progress on the Dock icon and in the status bar.
- Undo and redo for file operations across all windows.
- Copies are written under a temporary name and published only when complete; interrupted
  copies can be resumed at the next launch.
- Move To, Copy To, Copy as Path and related path commands, drag and drop with the macOS
  modifier keys and a drop menu when you drag with the secondary mouse button.

#### Address bar, navigation and tabs

- An always-visible breadcrumb address bar with folder menus on every chevron, an edit mode
  with completion and history, and support for Mac paths, Windows forms such as
  `%USERPROFILE%\Desktop` and `shell:Downloads`, and web addresses; optionally Windows drive
  letters (`C:\`) with letters you assign to your drives.
- Back, Forward (with history menus), Up and Refresh; *Go to Folder…* (⇧⌘G, ⇧ Shift).
- Tabs in the title bar with the full Windows 11 behavior: new, close, reopen closed tabs,
  duplicate, reorder, drag a tab out into a new window or into another window, *Merge All
  Windows*.
- Windows and tabs are restored at the next launch.

#### Views and panes

- All eight Windows layouts: Extra large, Large, Medium and Small icons, List, Details, Tiles and
  Content, with continuous icon zoom.
- Details view with *Choose Details…*, sorting, grouping, column filters, expandable folders,
  compact view, item check boxes and per-folder view settings.
- A navigation pane tree with Home, Gallery, cloud storage, Quick access pins, This Mac,
  Network, Libraries (optional), Tags and Trash.
- Home (Quick access, Favorites, Recent), This Mac (folders, devices and drives with capacity
  bars), Network and a Gallery of photos and videos grouped by month.
- A details pane with editable tags and comments, and a **preview pane** for many formats:
  images, PDF, audio and video, text and source code with syntax highlighting, Markdown, JSON,
  XML, property lists, CSV tables, SVG, web pages, mail messages, fonts, 3D models, archives,
  folder summaries, and everything Quick Look and installed Quick Look extensions can show.
- Quick Look with the Space bar.
- A status bar with item and selection counts, selection size, free space and background
  activity.
- Properties windows with the General, Security, Details, Previous Versions and Customize tabs,
  plus tabs for aliases, links and volumes.

#### Search

- Search from the search field with the Windows Advanced Query Syntax (`kind:`, `size:`,
  `datemodified:`, `tag:`, `OR`, quoted phrases).
- Spotlight for indexed volumes, a crawler for non-indexed, network and external volumes, an
  optional own name index, and search inside archives.
- Live results, suggestions, search history and saved searches.
- Natural-language queries with Apple Intelligence where it is available.

#### Files, drives and the network

- New folders, files and aliases, symbolic and hard links, and templates for *New*.
- Renaming with F2, inline validation, and renaming many items at once with rules and a live
  preview.
- Trash with *Original location* and *Date deleted* columns, *Restore* for items trashed in
  MacExplorer (and in Finder, where its records can be read), and *Delete Permanently…* with
  confirmation.
- Compress to ZIP, 7z or TAR, extract archives, and browse archives like folders. Extracting,
  updating or opening an item of an encrypted ZIP asks for its password (Quick Look uses a password
  remembered for the session and never asks), and a drop onto an archive that is not a ZIP explains
  in the status bar that items can only be added to ZIP archives.
- *Browse Time Machine Backups…* explains what Time Machine will show before it opens (with *Don't
  show again*).
- Mount disk images and eject volumes (*Eject* ⌘E, *Eject All* ⌥⇧⌘E); *Connect to Server…* and
  *Map Network Drive…* with saved servers that reconnect at launch; Bonjour discovery of file
  servers.
- iCloud Drive and File Provider cloud storage with status badges, *Always Keep on This Device*,
  *Free Up Space* and *Download Now*.
- Finder tags, a Git status column, image actions (rotate, set as desktop picture, remove
  background) and document summaries with Apple Intelligence where it is available.

#### Commands and keyboard

- Every command is in the menu bar, so *Help ▸ Search* finds all of them.
- A Windows 11 command bar with contextual buttons, customizable with *View ▸ Customize Command
  Bar…*, and context menus with *Send To* and *Open With*.
- Two complete keyboard presets, **Windows** (default) and **Finder-compatible**, with every
  shortcut customizable in *Settings ▸ Keyboard*. Shortcuts adapt to the keyboard layout, and
  *Help ▸ Shortcut Diagnostics…* shows which ones the system or the layout makes unreachable.
- F6 and ⇧F6 move the focus between the panes.

#### Mac integration

- Optional default file manager: folders and "Show in Finder" requests from other apps open in
  MacExplorer (*Settings ▸ Advanced*), and Finder can be restored at any time.
- Services menu items, a `macexplorer://` URL scheme, the `mxopen` command-line tool
  (`make install-cli`), AppleScript support, App Intents and App Shortcuts.
- A global shortcut for a new window, the Mac counterpart of Win+E (⌥⌘E by default, ⌥ Option,
  changeable or off in *Settings ▸ General*), a Dock menu and launch at login.
- A first-run assistant (*Help ▸ Set Up MacExplorer…*) for Full Disk Access, the default file
  manager, launch at login and the global shortcut.

#### Accessibility, languages and privacy

- VoiceOver labels and announcements, full keyboard operation, support for Reduce motion,
  Reduce transparency and Increase contrast, and *View ▸ Text Size*.
- English and German user interface, following the macOS language settings with English as the
  fallback.
- No telemetry and no analytics. MacExplorer makes no network connection on its own; every network
  access starts with you. Diagnostics stay on the Mac until you share them (*Help ▸ Collect
  Diagnostics…*).

#### Distribution and development

- Open source under the GNU General Public License v3.0. Release disk images are published as
  [GitHub Releases](https://github.com/drlocke/MacExplorer/releases), signed with the project's
  own certificate, so privacy permissions survive updates; notarized by Apple once the project has an
  Apple Developer ID (docs/RELEASING.md).
- `make install` and `make uninstall`, a local DMG for testing (`make dmg`) and *Help ▸ Uninstall
  MacExplorer…*.
- A bundled help (*Help ▸ MacExplorer Help*, English) and *Help ▸ Coming from Windows*.
- Automated tests in every package plus hosted end-to-end tests, and quality gates for
  localization, forbidden patterns, layering and feature traceability. Test doubles live in
  test-support targets that release builds never contain, and the snapshot mode and test launch
  arguments exist only in development builds.

### Known limitations

- The desktop and the open and save panels of other apps stay with Finder; macOS does not let a
  third-party app replace them.
- Windows-only technologies (for example WSL, EFS file encryption, Offline Files and Sync
  Center, and defragmentation) are not applicable; [docs/FEATURES.md](docs/FEATURES.md) lists
  each one with its Mac alternative.
- MacExplorer does not check for or install updates: download a new version from the GitHub
  Releases page and replace the app.
- The in-app help is in English only.
- Some performance targets are still missed at the extremes (Release, reference Mac): 20
  restored windows of 20 tabs appear after 1,626 ms (target 1 s); a tab switch with 200 tabs
  takes 37 ms (16 ms); a 100,000-item folder completes after 1,001.4 ms and re-sorts in
  265.4 ms (250 ms), with main-thread pauses of 53.6–141.6 ms (50 ms); expanding 49 folders of
  1,000 items pauses for 952 ms (100 ms); streaming 100,000 search results pauses for up to
  114.0 ms (50 ms); 1,000 external changes in a 100,000-item folder take 7.4 s (1 s); and
  VoiceOver's first look at 100,000 icons takes about 870 ms (200 ms). Details and the planned
  fixes are in [Troubleshooting ▸ Known limitations](docs/TROUBLESHOOTING.md#known-limitations)
  (decision D-79).
- Continuous integration on GitHub Actions runs `make lint`, `make l10n-check`, `make build` and
  `make test` for every push and pull request (decision D-81). Releases are built, signed and
  published by the release workflow, and notarized once a Developer ID is set up (decision D-82).
