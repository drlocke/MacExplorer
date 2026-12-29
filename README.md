<div align="center">

<img src="docs/images/app-icon.png" width="128" height="128" alt="MacExplorer app icon: a frosted glass folder in front of a cyan folder on an ultramarine tile">

# MacExplorer

**The Windows File Explorer, rebuilt as a native Mac app.**

Cut and paste with the keyboard, a breadcrumb address bar, tabs, two folders side by side, eight view
layouts and a preview pane, with the look and feel of macOS.

[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
[![Platform: macOS 26+](https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey?logo=apple)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![CI](https://github.com/drlocke/MacExplorer/actions/workflows/ci.yml/badge.svg)](https://github.com/drlocke/MacExplorer/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/drlocke/MacExplorer?include_prereleases&sort=semver)](https://github.com/drlocke/MacExplorer/releases/latest)

[Download](https://github.com/drlocke/MacExplorer/releases/latest) ·
[Website](https://drlocke.github.io/MacExplorer/) ·
[User Guide](docs/USER_GUIDE.md) ·
[Keyboard Shortcuts](docs/KEYBOARD_SHORTCUTS.md) ·
[Contributing](CONTRIBUTING.md) ·
[**♥ Support MacExplorer**](#support-macexplorer)

[![Sponsor on GitHub](https://img.shields.io/badge/Sponsor_on_GitHub-%E2%99%A5-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/drlocke)
[![Donate with PayPal](https://img.shields.io/badge/Donate_with_PayPal-%E2%99%A5-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://paypal.me/drlocke)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-details-dark.png">
  <img src="docs/images/window-details-light.png" alt="A MacExplorer window showing the Documents folder in the Details view, with tabs in the title bar, the address bar, the command bar, the navigation pane and the status bar">
</picture>

## Support MacExplorer

MacExplorer is free and will stay free. What it lacks is a membership in the
[Apple Developer Program](https://developer.apple.com/programs/), which costs **99 USD per year**
and is the only way to ship a Mac app that is signed with an Apple Developer ID and notarized by
Apple. With it, MacExplorer opens with a double-click instead of the *Open Anyway* detour in System
Settings ([Installation](#installation)).

**Every donation goes exclusively toward this membership and is used for nothing else.**

<p>
  <a href="https://github.com/sponsors/drlocke"><img src="https://img.shields.io/badge/Sponsor_on_GitHub-%E2%99%A5-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white" alt="Sponsor on GitHub"></a>
  <a href="https://paypal.me/drlocke"><img src="https://img.shields.io/badge/Donate_with_PayPal-%E2%99%A5-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate with PayPal"></a>
</p>

## Why MacExplorer

Finder is a fine file manager, but it is not File Explorer. If you switched from Windows, or work on
both systems every day, the differences cost time: there is no real Cut for files, no address bar you
can type into, Return renames instead of opening, and the views and dialogs work differently.

MacExplorer reproduces the behaviour of File Explorer in Windows 11 (commands, dialogs, naming rules,
views, sorting, Cut and Paste) and presents it the Mac way: the menu bar, ⌘ shortcuts, Quick Look,
tags, Dark Mode, Liquid Glass and VoiceOver all work as you expect. It is built from a
feature-by-feature specification of File Explorer, and every Windows feature that cannot exist on the
Mac is documented together with its closest Mac alternative ([Features](docs/FEATURES.md)).

MacExplorer can become your default file manager, so folders that other apps open and their
"Show in Finder" requests land in MacExplorer. Finder keeps the desktop, and you can switch back at any
time.

## Features

**Files and the clipboard**

- **Cut, Copy and Paste** with ⌘X, ⌘C and ⌘V. Cut items are dimmed until you paste them, copies get
  Windows names ("Report - Copy (2).docx") and conflicts open the *Replace or Skip Files* dialog.
  Interoperates with Finder: what you copy there pastes as a copy, and *Move Item Here* (⌥⌘V) moves it.
- **Undo** for file operations, renaming many items at once, *Copy as Path*, new items from templates.
- **ZIP, 7z and TAR archives**, the **Trash with Restore**, disk images and aliases.
- **Compare** two folders or two files: see what is different, newer or missing, down to the changed
  lines of a text, and copy the differences to the other side after a preview.
- **Automatic rules** move, rename, tag, sort or extract new files while MacExplorer is open. A rule
  reads like a sentence, shows beforehand what it would do, and never deletes anything permanently.

**Navigation**

- **A breadcrumb address bar**: click any part of the path, open the folder menu behind each ›, or
  type a path. Mac paths, Windows forms such as `%USERPROFILE%\Desktop` and `shell:Downloads`, and
  web addresses all work.
- **Tabs** with the Windows 11 behaviour: reopen, duplicate, reorder, drag a tab into its own window
  or into another one. Windows and tabs come back at the next launch.
- **Two Folders** (⌥⇧⌘S) shows a second folder in the same tab; **Copy →** and **Move →** send the
  selection to the other side.
- **Workspaces** save all tabs of a window with their folders and views. A click in the navigation
  pane, or ⌥⇧⌘1 to ⌥⇧⌘9, brings them back.
- **Find Command or Folder…** (⌥⌘P): one search field for every command, folder, open tab and setting,
  also with the words you know from Windows.
- **Servers**: your servers in groups, with their status and every way in. Files open in MacExplorer,
  the rest opens Terminal, the Windows App or Screen Sharing. Passwords for files and Terminal can be
  saved in your keychain.
- **Home, Gallery, This Mac and Network** pages and a navigation pane tree with Quick access, whose
  sections you fold and put in your own order.

**Views and panes**

- **All eight Windows layouts**: Extra large, Large, Medium and Small icons, List, Details, Tiles and
  Content, with grouping, column filters, columns that fill the window and per-folder view settings.
- **Preview pane** for images, PDF, audio and video, text and source code with syntax highlighting,
  Markdown, CSV, JSON, XML, web pages, mail messages, fonts, 3D models, archives, and everything
  Quick Look can show. Space opens Quick Look.
- **3D models**: 3MF and STL files show the model as their thumbnail, and the preview pane lets you
  rotate, move and zoom it.
- **Details pane**, **status bar** with counts, sizes and free space, and **Properties** windows.

**Search**

- **Windows search syntax** (`kind:document size:>10MB datemodified:this week`), powered by Spotlight,
  plus a built-in crawler for drives Spotlight does not index, including search inside archives.
  Results appear while the search is still running.

**Disk space**

- **Analyze Disk Space** shows what fills a drive or a folder, as a ring chart and a list with the
  largest folder first, and lists the largest files. It runs only when you start it.
- **Duplicates** finds files with identical contents. The copies go to the Trash, and one file of every
  group always stays.

**Mac integration**

- **Two keyboard presets**: *Windows* (default, Return opens and F2 renames) and *Finder-compatible*,
  with every shortcut customizable.
- **Global shortcut** ⌥⌘E opens a new window from any app, like Win+E.
- **Cloud files on demand**: frees the space of files in OneDrive, Google Drive, iCloud Drive and others
  once they are uploaded, only when you want it, and never downloads a file without being asked.
- Network servers, iCloud Drive and other cloud storage, Finder tags, Services, AppleScript,
  Shortcuts, the `mxopen` command-line tool and [launcher integrations](docs/integrations/README.md).
- Full **VoiceOver** and keyboard-only support, Dark Mode, and **English and German** UI.

<p align="center">
  <img src="docs/images/preview-text-light.png" width="49%" alt="The preview pane showing a rendered Markdown file next to the Details view of the Documents folder">
  <img src="docs/images/home-light.png" width="49%" alt="The Home page with Quick access folders, Favorites and Recent files">
</p>
<p align="center">
  <img src="docs/images/two-folders-light.png" width="49%" alt="One tab with two folders side by side: Downloads on the left and the Invoices folder on the right">
  <img src="docs/images/disk-space-light.png" width="49%" alt="The disk space analysis with a ring chart next to a list of folders sorted by size">
</p>

### Coming from Windows or from Finder

| You know | In MacExplorer |
|---|---|
| Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+Z | ⌘X, ⌘C, ⌘V, ⌘Z: the ⌘ Command key does what Ctrl does on Windows. |
| F2, Delete, Alt+Enter | F2 renames, ⌘⌫ moves to the Trash, ⌘I opens *Properties…*. |
| Win+E | ⌥⌘E opens a MacExplorer window from any app (configurable in *Settings ▸ General*). |
| Recycle Bin, This PC | The Trash (with *Restore*) and *This Mac*. |
| Copy, then ⌥⌘V to move (Finder) | Still works, and ⌘X then ⌘V moves too. |
| Return renames, ⌘I is Get Info (Finder) | Choose the *Finder-compatible* preset in *Settings ▸ Keyboard* to keep Finder's keys. |
| Column view (Finder) | Not available; use the Details view, where folders expand in place. |

## Requirements

- macOS 26 (Tahoe) or later
- Apple silicon or Intel Mac (release builds are universal)
- Optional: Apple Intelligence for document summaries and natural-language search (Apple silicon)

## Installation

### Homebrew

```sh
brew tap drlocke/tap
brew trust --cask drlocke/tap/macexplorer
brew install --cask macexplorer
```

Homebrew asks you to trust casks from taps outside its own repository; `brew trust` allows only the
MacExplorer cask. The cask installs MacExplorer to Applications and the `mxopen` command to Homebrew's
`bin` folder. Update with `brew upgrade --cask macexplorer`. As with the disk image, macOS blocks the
first launch of each new version once (see below).

### Download

1. Download `MacExplorer-<version>.dmg` from the
   [latest release](https://github.com/drlocke/MacExplorer/releases/latest).
2. Open the disk image and drag **MacExplorer** onto **Applications**.
3. Start MacExplorer from your Applications folder (only an installed copy can become the default
   file manager).

> [!IMPORTANT]
> Releases are signed with the project's own certificate but **not yet notarized by Apple**: that
> needs an Apple Developer Program membership. macOS therefore blocks the first launch of each new
> version once. Open MacExplorer, choose **Done**, then click **Open Anyway** in **System Settings ▸
> Privacy & Security**. Permissions you granted, such as Full Disk Access, stay in place across
> updates. [Help fund the membership](#support-macexplorer) to remove this step.

Each release lists the SHA-256 checksum of its disk image (`shasum -a 256 MacExplorer-<version>.dmg`).

MacExplorer updates itself once you allow it: at the first launch it asks whether it may check GitHub
for a new version once a day (**Settings ▸ Advanced ▸ Updates**), and **MacExplorer ▸ Check for
Updates…** checks at once. A new version is installed only after you confirm it, from the verified
disk image or, for a Homebrew installation, with Homebrew. You can also replace the app in
Applications yourself; your settings stay.

### Build from source

You need Xcode 26.4 or later (macOS 26.4 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
git clone https://github.com/drlocke/MacExplorer.git
cd MacExplorer
brew install xcodegen      # once
make install               # Release build, installed to /Applications (PREFIX=~/Applications to change)
make install-cli           # optional: the mxopen command in /usr/local/bin
```

`make build` only builds (`build/Products.noindex/MacExplorer.app`), `make run` builds and opens a
Debug build, and `make dmg` creates a local, unnotarized disk image for testing. See
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for every target.

### Uninstall

Choose **Help ▸ Uninstall MacExplorer…** in the app: it restores Finder as the default file manager,
removes its login item and moves itself to the Trash. From a source checkout, `make uninstall` does the
same (`make uninstall PURGE=1` also removes settings and data). If you installed it with Homebrew, run
`brew uninstall --zap --cask macexplorer`: it also restores Finder and removes settings and data
(a plain `brew uninstall` leaves Finder settings alone, so a default file manager would point to the
removed app).

## Usage

On first launch a short assistant explains Full Disk Access, offers to make MacExplorer the default
file manager and introduces the global shortcut. Some essentials (Windows preset):

| Action | Keys |
|---|---|
| Edit the address / go to a path | ⌘L |
| Back / Up one level | ⌘[ / ⌘↑ |
| New tab / reopen closed tab | ⌘T / ⇧⌘T |
| Rename / Properties | F2 / ⌘I |
| New folder | ⇧⌘N |
| Preview pane / Details pane | ⇧⌘P / ⌥⌘I |
| Quick Look | Space |
| Search | ⌘F |

The full list for both presets is in [Keyboard Shortcuts](docs/KEYBOARD_SHORTCUTS.md); inside the app,
**Help ▸ Keyboard Shortcuts** and **Help ▸ Coming from Windows** have the same information.

## Documentation

| Document | Content |
|---|---|
| [User Guide](docs/USER_GUIDE.md) | The manual, task by task |
| [Keyboard Shortcuts](docs/KEYBOARD_SHORTCUTS.md) | Every shortcut of both presets |
| [Features](docs/FEATURES.md) | Every File Explorer feature and how MacExplorer handles it on the Mac |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Permissions, default file manager, network, resetting, known limitations |
| [Integrations](docs/integrations/README.md) | Launchers, automation tools and the Terminal |
| [Architecture](docs/ARCHITECTURE.md) | Packages, concurrency, commands, file operations, search, preview |
| [Development](docs/DEVELOPMENT.md) | Building, testing, extending, lint rules |
| [Localization](docs/LOCALIZATION.md) | String Catalogs, terminology, adding a language |
| [Releasing](docs/RELEASING.md) | How a release is built and published |
| [Changelog](CHANGELOG.md) | What changed in each version |

The full specification is in [PLAN.md](PLAN.md) and its acceptance checklist in [CHECK.md](CHECK.md).

## Privacy

MacExplorer has no telemetry, no analytics and no crash-report upload. It only goes on the network when
you ask it to, for example when you connect to a server, open *Network* or load remote content in a web
page preview, and, once you allow it, to ask GitHub for a new version once a day. Settings and data stay on your Mac; **Settings ▸ Privacy** turns off and clears recent
files, frequent folders and search history.

## Project status

MacExplorer is released and under active development. The [Changelog](CHANGELOG.md) lists what changed
in each version and, under *Unreleased*, what comes with the next one.

- About 1,200 specified features, each with an ID, an owning package and a Definition of Done in
  [CHECK.md](CHECK.md); the acceptance run is still in progress.
- Thousands of Swift Testing tests across the packages, plus hosted end-to-end tests inside the app.
- Known limitations, such as performance with very large folders, are listed in
  [Troubleshooting](docs/TROUBLESHOOTING.md#known-limitations).

Bug reports and feature requests are welcome in the [issue tracker](https://github.com/drlocke/MacExplorer/issues);
questions and ideas go to [Discussions](https://github.com/drlocke/MacExplorer/discussions).

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first: it covers building,
testing, the package layering rules, localization and the commit style. Everyone taking part is
expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md). Security issues go through
[private vulnerability reporting](SECURITY.md), not public issues.

### Localization

The UI is available in **English** and **German** and follows your macOS language settings. Every
user-facing string lives in the String Catalog of its package, and every change adds both languages.
To add another language, see [Adding a language](docs/LOCALIZATION.md#adding-a-language).

## License

MacExplorer is free software, licensed under the [GNU General Public License v3.0](LICENSE).

Copyright © MacExplorer contributors.

## Acknowledgments

- [XcodeGen](https://github.com/yonaskolb/XcodeGen) generates the Xcode project; the app itself uses
  only Apple's frameworks and no third-party code.
- The design follows File Explorer in Windows 11 and Apple's Human Interface Guidelines.
- [Contributor Covenant](https://www.contributor-covenant.org) for the Code of Conduct, and
  [Shields.io](https://shields.io) for the badges.

MacExplorer is an independent project and is not affiliated with, endorsed by or sponsored by
Microsoft or Apple. Windows and File Explorer are trademarks of Microsoft Corporation; Mac, macOS and
Finder are trademarks of Apple Inc.
