# MacExplorer — Implementation Plan

MacExplorer is a native macOS file manager that replaces Finder for everyday file management. It reproduces the complete feature set and behaviour of Windows File Explorer (Windows 11 24H2/25H2, including the Windows 10 ribbon-era commands that Windows 11 still offers through menus) and presents it in native Mac design.

This document is the single source of truth for scope, architecture, design and delivery. Every feature has a stable ID (`NAV-001`, `OPS-014`, …). [`CHECK.md`](CHECK.md) contains the Definition of Done for every ID and is the acceptance checklist.

## Contents

1. Goals and scope
2. Product principles
3. Platform and technology decisions
4. Architecture
5. User interface design
6. Feature specification (by area)
7. Finder replacement integration
8. Localization
9. Testing strategy
10. Build, install and distribution
11. Documentation
12. Implementation waves and work packages
13. Risks and mitigations
14. Appendices: keyboard shortcut map, command catalog, feature index

## 1. Goals and scope

### 1.1 Goals

- **Complete Windows File Explorer parity.** Every feature of File Explorer is either implemented with the same behaviour, implemented with the closest macOS equivalent (documented), or explicitly listed as not applicable with a reason (for example BitLocker, NTFS compression, WSL). Nothing is silently dropped.
- **Top priorities (P0, must be flawless):** cut/copy/paste of files with `⌘X`/`⌘C`/`⌘V` (Windows semantics, interoperable with Finder's pasteboard), an always-visible address/path bar (breadcrumbs, editable, autocomplete), tabs (full Windows 11 tab behaviour), and a preview pane that renders a wide range of formats.
- **Native Mac app.** AppKit/SwiftUI, SF Symbols, menu bar, Dark Mode, Liquid Glass, VoiceOver, Quick Look, tags, aliases, packages, AirDrop, Services.
- **Finder replacement.** Can become the default folder handler and file viewer so that folders and "Show in Finder" requests from the whole system open in MacExplorer.
- **Production quality.** Swift 6 strict concurrency, no third-party dependencies, comprehensive automated tests, localized (English and German, following the system language, English fallback), installable via `make install` and a DMG, complete documentation.

### 1.2 Out of scope (with reason)

| Item | Reason |
|---|---|
| The Windows *shell* outside File Explorer (taskbar, Start menu, desktop icons, system tray) | Not part of File Explorer; on macOS the Dock, Launchpad and Finder's desktop remain in charge. |
| Replacing the system open/save panels of other apps | Not possible for third-party apps on macOS. |
| Removing Finder | Finder is a system process that owns the desktop; it cannot be quit permanently in a supported way. |
| Windows-only technologies (BitLocker, NTFS compression/encryption attributes, WSL/Linux node, Windows Defender, Windows Sharing Wizard, `.lnk` creation, drive letters, Burn to disc on machines without optical drives) | No macOS equivalent or not meaningful. Each appears in the feature tables as *not applicable* with the closest Mac alternative where one exists (FileVault settings link, XProtect, aliases, volume names). |

## 2. Product principles

1. *Behaviour from Windows, presentation from macOS* (see §5.1).
2. *Every command in the menu bar* — the menu bar is the complete, searchable command index (Help ▸ search finds everything).
3. *Never lose data* — every destructive operation is undoable or confirmed; errors never abort silently; partial operations report exactly what happened.
4. *Never block the UI* — all I/O is asynchronous and cancellable.
5. *Respect privacy and the system* — no telemetry, no automatic changes to system settings, TCC is respected.


## 3. Platform and technology decisions

| Decision | Choice | Rationale |
|---|---|---|
| Minimum OS | macOS 26.0 (Tahoe) | Current design language (Liquid Glass toolbars/sidebars), `FoundationModels`, modern `QLThumbnailGenerator`, `NWBrowser`, Observation. The development machine runs macOS 27. |
| Architectures | Release: universal (arm64 + x86_64). Debug/tests: arm64 only | Production DMG runs on every supported Mac; no dependency blocks x86_64. |
| Language | Swift 6.x, Swift 6 language mode, `SWIFT_STRICT_CONCURRENCY = complete` | Data-race safety is a production requirement for a multi-threaded file manager. |
| UI frameworks | AppKit for everything performance- or interaction-critical (window, toolbar, tab strip, navigation tree, item views, rename editing, drag and drop, menus). SwiftUI (hosted in `NSHostingView`) for forms and dialogs (Properties, Settings, conflicts, progress rows, bulk rename, onboarding, details pane). | `NSTableView`/`NSOutlineView`/`NSCollectionView` scale to 100 000+ items with cell reuse, column resizing, header menus, type-select, field editors and precise drag and drop. SwiftUI is faster to write and reads natively for forms. |
| Project generation | XcodeGen (`project.yml`), `MacExplorer.xcodeproj` is generated and not committed | Same toolchain as the user's other Mac projects; no merge conflicts in `.pbxproj`. |
| Modules | 13 local Swift packages under `Packages/` (see §4) | Hard compile-time boundaries, `public` APIs, independent test runs per package, parallel development. |
| Third-party dependencies | **None** | Everything uses Apple frameworks or tools that ship with macOS (`/usr/bin/tar` = bsdtar/libarchive, `/usr/bin/ditto`, `/usr/bin/git` when present). No supply-chain risk, no license issues. |
| Sandbox | **Off** (Developer ID-style distribution, hardened runtime on) | A Finder replacement must reach every folder, mount volumes, change permissions and act as the default folder viewer. The Mac App Store is not a target. |
| Tests | Swift Testing (`import Testing`) in every package, run through `xcodebuild test` (String Catalogs are only compiled by xcodebuild); hosted end-to-end tests in the app target (`MacExplorerTests`, `TEST_HOST` = the app) | Verified during planning: `swift test` copies `.xcstrings` uncompiled, so localized strings would resolve to keys. |
| Localization | String Catalogs (`.xcstrings`), English (development language, fallback) and German; one table per module | System language is picked automatically by Bundle localization resolution; English is the development region and fallback. |
| Bundle identifier | `de.macexplorer.MacExplorer` | A stable reverse-DNS identifier for the project (D-83); no vendor identity is invented. |
| Signing | Development builds: ad hoc by default; optional stable self-signed identity "MacExplorer Local Signing" created by `scripts/create-signing-identity.sh`. Local disk images (`make dmg`) are not Developer ID signed; published releases are signed by the release workflow with the project's self-signed "MacExplorer Release Signing" certificate (`scripts/create-release-certificate.sh`), and with a Developer ID Application certificate (hardened runtime, secure timestamp), notarized and stapled, once the project has an Apple Developer Program membership (D-82, [docs/RELEASING.md](docs/RELEASING.md)) | A stable signature keeps TCC grants (Full Disk Access, Desktop/Documents/Downloads, Local Network) across rebuilds and updates; Developer ID and notarization let Gatekeeper open a downloaded DMG without a confirmation. |
| Distribution | Open source under the GPL-3.0; the DMG is published as GitHub Releases at https://github.com/drlocke/MacExplorer/releases, and `make install` builds from source (D-82) | A direct download keeps the non-sandboxed Finder-replacement features; the Mac App Store is not a target. |

## 4. Architecture

### 4.1 Package map and dependency rules

```
                         ┌──────────────────────────────┐
                         │  App target "MacExplorer"    │  composition root: AppDelegate,
                         │  (App/Sources)               │  menu bar, window assembly,
                         └──────────────┬───────────────┘  Apple Events, services, session
             ┌──────────────┬───────────┼─────────────┬──────────────┐
             ▼              ▼           ▼             ▼              ▼
     ExplorerCommands  ExplorerChromeUI ExplorerBrowserUI ExplorerDialogsUI  (UI layer, AppKit/SwiftUI)
             │              └───────────┬─────────────┘
             │                          ▼
             │                    ExplorerDesign  (shared UI: theme, controls, icon views)
             ▼                          │
        ExplorerModel  ◄────────────────┘   (@MainActor observable state, location providers,
             │                               clipboard, command registry, UI contracts)
   ┌─────────┼──────────┬──────────────┬───────────────┬──────────────┐
   ▼         ▼          ▼              ▼               ▼              ▼
ExplorerFile ExplorerOp ExplorerSystem ExplorerStores ExplorerSearch ExplorerPreview   (services)
System(read) erations   (volumes, net, (persistence)  (Spotlight +   (thumbnails,
             (write)    cloud, apps…)                  crawler)       icons, previews)
   └─────────┴──────────┴──────────────┴───────────────┴──────────────┘
                                        ▼
                                  ExplorerCore  (pure Swift: domain model and logic, no AppKit)
```


Rules:

1. Dependencies point downwards only. No package imports a package on the same or a higher layer, except the explicit edges below.
2. `ExplorerCore` imports only `Foundation`, `UniformTypeIdentifiers` and `os`. It performs no I/O (no file-system, network or process access); its helpers are pure functions on in-memory values. The one permitted system call is `withIOPolicy(_:_:)`, which sets the calling thread's I/O policy with `setiopolicy_np` (thread state, no I/O of its own; DEV-067, VIEWS-G274). It is the most heavily unit-tested package.
3. Service packages (`ExplorerFileSystem`, `ExplorerOperations`, `ExplorerSystem`, `ExplorerStores`, `ExplorerSearch`, `ExplorerPreview`) depend on `ExplorerCore` only. They never import each other. A capability that more than one service package needs is declared as a protocol in `ExplorerCore` (§4.2), implemented in exactly one service package and injected by `AppEnvironment`. Service packages may import system frameworks (`AppKit` only where an API lives there, e.g. `NSWorkspace`, `NSImage`).
4. `ExplorerModel` depends on Core and all service packages. It defines the **UI contracts** (protocols) that the UI packages implement, so that UI packages and command handlers never depend on each other.
5. `ExplorerDesign` depends on Core, Model and Preview.
6. `ExplorerBrowserUI`, `ExplorerChromeUI`, `ExplorerDialogsUI` depend on Core, Model, Design, Preview. They never import each other.
7. `ExplorerCommands` depends on Core, Model and the service packages; it talks to UI only through Model contracts.
8. The app target wires everything together (dependency injection in `AppEnvironment`).

### 4.2 Package responsibilities

| Package | Responsibilities (public API surface) |
|---|---|
| **ExplorerCore** | `Location` (+ `TagRef`, `DeviceID`, `SpecialFolderID`, §4.3), `FileItem`, `ItemKind`, `PropertyKey` + `PropertyCatalog` (every column/property with title, type, width, alignment, sortable/groupable/filterable, Spotlight attribute), `PropertyValue`, sorting (`ItemSorter`, natural compare, folders first), grouping (`ItemGrouper`: date buckets, size buckets, name ranges, type, generic), column filters (`ColumnFilter`), `ViewLayout`, `ViewSettings`, `FolderType` + detection, `NavigationHistory`, `BreadcrumbModel`, `AddressResolver` (paths, `~`, env vars, `shell:` aliases, relative paths, URLs, commands), `NameGenerator` (copy names, new folder names, keep-both names, bulk rename numbering), `NameValidator`, `RenamePlan` (advanced bulk rename rules), `SizeFormatter`/`DateFormatterStyle` (Windows and macOS styles), `SearchQuery` + `AQSParser` + `AQSEvaluator`, `CommandID` + `CommandCatalog` + `KeyShortcut` + `MenuLayout` + `ContextMenuLayout`, `AppSettings` (all Folder Options), `SessionState`, `FileOperationKind`/`ConflictPolicy`/`UndoRecord` value types, `ExplorerError`, `L10n` helpers and the `LocalizationAudit` test utility, `Log`. Shared service protocols (§4.1 rule 3; each implemented in the named service package and injected by `AppEnvironment`): `FileSystemAccess` (VIEWS-G275; every file-system call of view and model code; implemented by ExplorerFileSystem) and its bulk-enumeration part `DirectoryEnumerating` (SRCH-011, SRCH-033; used by the ExplorerSearch crawler); `ArchiveReading` (DEV-092; listing, entry streams, raw compressed-entry streams, extraction; implemented by ExplorerFileSystem `ArchiveReader`) and its read-only part `ArchiveListing` (SRCH-017, SRCH-072; used by ExplorerSearch); `ProcessRunning` (DEV-092, 08-devices §6.8.20; implemented by ExplorerSystem `ProcessRunner`, used by ExplorerFileSystem and ExplorerOperations); `DescriptorBudget` (OPS-G019; actor with pure accounting whose limit and launch baseline the app target injects; used by watchers, the copy engine, previews and archives). `DatalessIOPolicy` with `withIOPolicy(_:_:)` (VIEWS-G274, DEV-067) sets the dataless-materialization policy of the calling worker thread for every package; it is the only Core helper that makes a system call (§4.1 rule 2). |
| **ExplorerFileSystem** | Read side: `DirectoryLister` (fast enumeration with prefetched resource keys, batched async delivery, `getattrlistbulk` fast path), `FileItemFactory` (URL → `FileItem`), `DirectoryWatcher` (FSEvents stream per watched folder, coalesced change sets), `ItemAttributes` (flags, locked, hidden, POSIX permissions, owner/group, ACL entries, quarantine, extended attributes), `TagReader`, `LinkResolver` (symlinks, alias bookmark files), `FolderSizeCalculator` (async, cancellable, counts files/folders, logical + allocated size), `TrashInventory` (all trash folders on all volumes, put-back locations from our ledger and from Finder's `.DS_Store` `ptbL`/`ptbN` records via `DSStoreReader`), `ArchiveReader` (implements `ArchiveReading`/`ArchiveListing`; list entries of zip/7z/tar/gz/bz2/xz/rar/iso via bsdtar through the injected `ProcessRunning`), the production `FileSystemAccess`/`DirectoryEnumerating` implementation (VIEWS-G275), `PathInfo` (volume of a URL, same-volume test, `isPackage`). |
| **ExplorerOperations** | Write side: `FileOperationEngine` (actor; queue of `FileOperationJob`s: copy, move, duplicate, trash, delete permanently, restore, create folder/file/alias/symlink, rename, bulk rename, compress, extract, set attributes/tags/permissions/hidden), progress reporting (`OperationProgress` snapshots incl. bytes, items, speed samples, ETA), pause/resume/cancel, conflict resolution through an async `ConflictResolver` callback (replace, skip, keep both, compare/decide per file, apply to all), folder merge semantics, error recovery through an async `ErrorResolver` (retry, skip, skip all, cancel, retry with administrator privileges), `copyfile(3)` with `COPYFILE_ALL`/`COPYFILE_CLONE` and progress callbacks, cross-volume moves, `TrashLedger` (original location of everything we trash), `UndoExecutor` (applies inverse `UndoRecord`s), `TemplateStore` (New item templates), `PrivilegedExecutor` (administrator fallback), `PropertyWriter` (metadata editing, D-26). |
| **ExplorerSystem** | `VolumeService` (mounted volumes, capacity, kind, removable/ejectable/internal/network, rename label, eject/unmount, mount/unmount notifications, disk images via `hdiutil`), `NetworkBrowser` (Bonjour `_smb._tcp`, `_afpovertcp._tcp`, `_nfs._tcp`, `_webdav._tcp`, `_sftp-ssh._tcp`), `NetworkMounter` (NetFS mount with system auth UI, saved "mapped" servers, reconnect at launch), `CloudStatusService` (iCloud Drive and File Provider domains under `~/Library/CloudStorage`: status, download, evict), `ApplicationService` (apps able to open a URL, default app, set default app, open with, reveal apps), `DefaultFileViewerService` (become/stop being the default folder handler and `NSFileViewer`), `FileVersionService` (`NSFileVersion` list/restore/open, Time Machine availability), `GitStatusService` (repo detection, branch, per-file status via `git status --porcelain=v2`), `ImageActions` (rotate lossless, set desktop picture, strip metadata, remove background with Vision), `AIActions` (document summary with Foundation Models when available), `PermissionsService` (Full Disk Access probe, open the right Privacy pane), `SystemLinks` (System Settings panes, Disk Utility, Terminal, Activity Monitor), `TerminalLauncher` (open Terminal/iTerm at a folder), `ProcessRunner` (actor implementing `ProcessRunning`: absolute tool paths, argument arrays, timeouts, cancellation; 08-devices §6.8.20). |
| **ExplorerStores** | Persistence with JSON files in `~/Library/Application Support/MacExplorer` and `UserDefaults`: `SettingsStore` (`AppSettings`, versioned + migrations), `QuickAccessStore` (pinned folders, order), `FavoritesStore` (favorite files), `RecentItemsStore` (recent files and frequent folders with frecency scoring, privacy switches, clear history), `ViewSettingsStore` (per-folder view settings, LRU bounded, folder type templates, "Apply to Folders", "Reset Folders"), `LibraryStore` (libraries with included folders and default save location), `SessionStore` (windows/tabs to restore), `SearchHistoryStore`, `SavedSearchStore`, `NetworkLocationStore`, `AddressHistoryStore`, `TagRegistryStore`, `KeyBindingsStore`, `CommandBarLayoutStore`, `CustomActionsStore` (D-30). Every store takes its base directory as a parameter so tests use temporary folders. |
| **ExplorerSearch** | `SearchEngine` (streams `SearchResult` batches): Spotlight backend (`NSMetadataQuery` with predicates translated from `SearchQuery`, scoped to the location, content search via `kMDItemTextContent`), crawler backend for non-indexed volumes (network, external, `/Volumes/*` without index; name/property/content matching via `AQSEvaluator`), inside-archive search, result ranking, cancellation; `MetadataProvider` (Spotlight attributes for extended columns and the details pane, ImageIO EXIF/TIFF/GPS, AVFoundation duration/codec, PDF page count). |
| **ExplorerPreview** | `ThumbnailService` (`QLThumbnailGenerator`, memory cache keyed by URL+modification date+size+scale, in-flight de-duplication, cancellation, folder thumbnails composed from contents), `IconService` (`NSWorkspace` icons with per-type cache and badges: alias arrow, lock, cloud status, tag dots), `PreviewProviderRegistry` + providers (Quick Look `QLPreviewView` generic provider; custom providers for source code with syntax highlighting, Markdown, plain text with encoding detection, images with metadata strip, archives listing, folders summary, fonts, audio/video via AVKit, hex dump for unknown binaries, "No preview available"), `PreviewPaneViewController`, `QuickLookPanelController` (Space bar Quick Look panel, arrow navigation). |
| **ExplorerModel** | `AppModel` (global services, settings, stores), `WindowModel` (tabs, active tab, pane visibility, layout), `TabModel` (location, `NavigationHistory`, `FolderContents`, selection, view settings, search state, loading state, rename state), `FolderContents` (items, sort, group, filter, incremental updates from watcher), `SelectionModel`, `LocationProvider` protocol + providers for every `Location` case (folder, Home, This Mac, Network, Trash, Libraries, Gallery, Search results, Archive, Tag, All Tags, Device, Applications/Utilities unions), `FileClipboard` (NSPasteboard read/write, cut marker, Finder interoperability, "is cut" state for dimming), `DragPasteboard` helpers, `CommandContext`, `CommandRegistry` + `CommandHandler` protocol + validation (`CommandState`), `UndoCoordinator` (app-wide undo history shared by all browser windows: one `FileUndoManager` (`UndoManager` subclass holding the `UndoRecord` inverses) returned by every browser window's `windowWillReturnUndoManager(_:)`, depth `files.undoLevels`, lives for the session; OPS-106, OPS-111), UI contracts: `DialogPresenting`, `BrowserViewControlling`, `ChromeControlling`, `PreviewControlling`, `NotificationPresenting`. |
| **ExplorerDesign** | Theme (semantic colors, fonts, metrics, glass/vibrancy helpers, dark mode), `SymbolCatalog` (SF Symbols per command, location and item kind), reusable controls (`CapacityBar`, `TagDotsView`, `ItemIconView` with badges and cut/hidden dimming, `SegmentedPathControl` parts, `ProgressRing`, `EmptyStateView`, `CheckboxOverlay`), `ObservationTracker` (bridges `@Observable` to AppKit), `KeyEquivalentFormatter`, accessibility helpers. |
| **ExplorerBrowserUI** | The content area of a tab: `BrowserViewController` (switches layouts, implements `BrowserViewControlling`), `DetailsViewController` (view-based `NSOutlineView`, VIEW-007, VIEWS-G230; a plain table when disclosure triangles are off: columns, header click sort, header context menu "Choose details…", header filter dropdowns, inline folder expansion, group rows as outline items with collapse, "Size column to fit"), `IconGridViewController` (`NSCollectionView` flow layouts for extra large/large/medium/small icons, list (column-major), tiles, content; section headers for groups; continuous zoom), rubber band selection, check box selection mode, inline rename editor (stem selection, Tab to next, validation tooltip), type-ahead selection, drag source and drop target (move/copy/alias rules, spring-loaded folders, drop highlight), item context menus, empty/"This folder is empty"/"No items match your search" states, special pages: `HomeViewController`, `ThisMacViewController`, `NetworkViewController`, `GalleryViewController`, trash columns, search result columns with highlighting, archive browsing. |
| **ExplorerChromeUI** | Window chrome: `ExplorerWindowController` shell (implements `ChromeControlling`; full-size content view, transparent title bar, Liquid Glass chrome), the navigation bar (row 2) with Back/Forward (with history menus)/Up/Refresh, `AddressBar` (breadcrumb segments, chevron dropdowns, overflow, edit mode with autocomplete and history, drop targets, context menu, search progress), `SearchField` (scope, suggestions, AQS tokens, options menu), `TabStripView` (title-bar row; tabs with icon, title, close button, reorder, drag out to new window, drop between windows, overflow scrolling, context menu, drag-hover switching, middle click), `CommandBarView` (Windows 11 command bar with contextual buttons and overflow "…" menu), `NavigationPaneViewController` (`NSOutlineView` tree: Home, Gallery, cloud, Quick access pins, This Mac with volumes and folders, Network, Libraries, Tags, Trash; lazy expansion, expand to open folder, drag and drop, pin reordering, context menus), `DetailsPaneView` (SwiftUI; properties, editable tags/comments, actions), preview pane host, `StatusBarView` (counts, selection size, view buttons, background activity), pane splitters and focus cycling (F6). |
| **ExplorerDialogsUI** | Implements `DialogPresenting`: file operation progress window (stacked jobs, more details with speed graph, pause/cancel) and Dock tile progress, conflict dialogs ("Replace or Skip Files", "Let me decide for each file", folder merge confirmation), error dialogs (retry/skip/cancel/administrator), delete confirmations, Properties windows (General, Security, Details, Previous Versions, Customize, Alias/Link, Volume with capacity chart, multi-selection), Settings window (tabs per Appendix B), Choose Details dialog, Bulk Rename dialog, Create Archive and Extract dialogs, Connect to Server ("Map network drive") and Add network location, Open With / Choose Application, Move to / Copy to folder picker, Go to Folder, New item from template, Save search, Onboarding (Full Disk Access, default viewer), About. |
| **ExplorerCommands** | One `CommandHandler` per command area (clipboard, file, edit, view, go, tabs, window, search, tools, archive, image, drive, network, trash, share, help); validation logic (enabled/checked/hidden per context); all side effects go through Model contracts and service packages. |
| **App (MacExplorer target)** | `main.swift`, `AppDelegate`, `AppEnvironment` (constructs services and injects them), `MainMenuBuilder` (menu bar from `MenuLayout`), `WindowFactory` (assembles chrome, browser, panes per window/tab), `AppleEventHandler` (open folder/file odoc, reveal `mvis`, `NSFileViewer` requests, `macexplorer://` URL scheme), `ServicesProvider` (Services menu "Open in MacExplorer"/"New MacExplorer Tab Here"), global hot key (Windows Win+E equivalent), session restore, Dock menu, launch at login, crash-safe state saving. Hosted end-to-end tests live in `AppTests`. |

### 4.3 Core domain model (sketch)

```swift
public enum Location: Hashable, Codable, Sendable {
    case folder(URL)                          // any directory (also volume roots, packages opened as folders)
    case home                                 // Windows 11 "Home": Quick access, Favorites, Recent
    case thisMac                              // "This PC"
    case network                              // discovered hosts and saved network locations
    case networkHost(NetworkHost)             // shares of a host
    case trash                                // Recycle Bin (all trash folders)
    case libraries                            // Libraries root
    case library(LibraryID)
    case gallery                              // photo timeline
    case search(SearchRequest)                // query + scope location
    case archive(archiveURL: URL, innerPath: String)   // browse inside zip/7z/tar
    case tag(TagRef)                          // Finder tag view (SEARCH-G011)
    case allTags                              // "All Tags…" folder of tag items; also the "Tags" crumb (MAC-G020, SEARCH-G011)
    case device(DeviceID, innerPath: String)  // camera or phone over PTP; "" = device root, "DCIM/100APPLE" = folder (DEV-028)
    case special(SpecialFolderID)             // virtual union folder; its items keep their real URLs (DEV-114)
}

public struct TagRef: Hashable, Codable, Sendable {
    public let name: String
    public let colorIndex: Int                // 0–7; equality and hashing use the case- and NFC-folded name (SEARCH-G011)
}

public struct DeviceID: Hashable, Codable, Sendable {
    public let rawValue: String               // ImageCaptureCore device UUID
}

public enum SpecialFolderID: String, Hashable, Codable, Sendable {
    case applications                         // /Applications ∪ /System/Applications; new items and pastes go to /Applications
    case utilities                            // /Applications/Utilities ∪ /System/Applications/Utilities
}

public struct FileItem: Identifiable, Hashable, Sendable {
    public let id: ItemID                      // stable identity: file resource identifier or URL
    public let url: URL
    public var name: String                    // on-disk name
    public var displayName: String             // localized name (Finder-localized folders)
    public var kind: ItemKind                  // folder, package, file, symlink, alias, volume, virtual
    public var contentType: UTType?
    public var typeDescription: String         // "PNG image" / "PNG-Bild"
    public var size: Int64?                    // nil for folders unless computed
    public var allocatedSize: Int64?
    public var dateCreated, dateModified, dateAccessed, dateAdded: Date?
    public var flags: ItemFlags                // hidden, locked, readOnly, system, extensionHidden, isPackage …
    public var tags: [FinderTag]
    public var cloud: CloudItemStatus?
    public var linkTarget: URL?
    public var extra: [PropertyKey: PropertyValue]   // lazily loaded extended properties (columns, details pane)
}
```

**Recents is not a location.** There is no `recents` case (NAV-001). `go.recents` (⇧⌘F), `shell:Recent` and a typed "Recents" / „Zuletzt benutzt“ open `.home` with the Recent section focused (NAV-076, PANE-046). The section focus is a presentation hint of that navigation, so history, tabs and session restore record `.home`. Where another spec still calls "Recents" a location (for example DEV-114), it means this Home section.

`device` carries an inner path in addition to the `DeviceID` proposed in the devices area, because DEV-028 browses the device's folder tree with breadcrumb, Up and history, like `archive`.

The property system mirrors the Windows property system: every column, sort key, group key, filter and details-pane row is a `PropertyKey` (`name`, `dateModified`, `type`, `size`, `dateCreated`, `dateAccessed`, `dateAdded`, `tags`, `kind`, `extension`, `folderPath`, `authors`, `title`, `subject`, `comments`, `rating`, `dimensions`, `width`, `height`, `duration`, `bitRate`, `frameRate`, `sampleRate`, `channels`, `album`, `artist`, `albumArtist`, `genre`, `year`, `track`, `composer`, `cameraMaker`, `cameraModel`, `dateTaken`, `fStop`, `exposureTime`, `isoSpeed`, `focalLength`, `pages`, `wordCount`, `version`, `copyright`, `owner`, `group`, `permissions`, `attributes`, `originalLocation`, `dateDeleted`, `cloudStatus`, `gitStatus`, `whereFrom`, `encoding`, `codecs`, `language`, …). `PropertyCatalog` describes each key (localized title, value type, default width, alignment, sortable, groupable, filter buckets, Spotlight attribute name, which folder types show it by default).

### 4.4 Concurrency model

- Everything that touches AppKit or observable UI state is `@MainActor`. Models use the Observation framework (`@Observable`); AppKit views subscribe through `ObservationTracker`.
- Services are `actor`s or `Sendable` final classes. Blocking system calls (`copyfile`, `getattrlistbulk`, `Process`, `MDItem`) run on dedicated serial or concurrent `DispatchQueue`s wrapped in `withCheckedContinuation`, never on the Swift cooperative pool.
- Directory loading streams batches (first batch ≤ 500 items for fast first paint, then batches of 2 000) to the main actor; sorting/grouping of large folders happens off the main actor on immutable snapshots and is applied with a generation counter to drop stale results.
- Watchers coalesce FSEvents (latency 0.1 s) into `ChangeSet { added, removed, modified }` applied incrementally, preserving selection and scroll position.
- File operations run as independent jobs (default: up to 2 concurrent jobs per destination volume, configurable) and report progress at most 10 times per second.
- Cancellation is cooperative everywhere (`Task.checkCancellation`, `COPYFILE_QUIT`, process termination).

### 4.5 Command system

Every user-invokable action is a **command** with a stable `CommandID` (e.g. `edit.cut`, `file.newFolder`, `view.layout.details`). `CommandCatalog` (Core) describes each command: localization key, SF Symbol, default Mac shortcut, alternate shortcuts, Windows shortcut (for documentation), category and whether it is a toggle. Menus (`MenuLayout`), the command bar, context menus (`ContextMenuLayout` per target kind) and toolbar items are *data* that reference command IDs. `CommandRegistry` (Model) maps IDs to `CommandHandler`s (Commands package) that implement `state(for:in:) -> CommandState` (enabled/checked/hidden/title override) and `perform(_:in:)`. `CommandContext` carries the window, active tab, location, selection, clicked item (context menus), clicked target kind, and modifier flags.

Consequences: every command is reachable from the menu bar (Mac rule), has exactly one implementation, is validated consistently everywhere and is testable without UI (`CommandsTests` run handlers against fake contracts).

### 4.6 Error handling

- `ExplorerError` (Core) is the only error type crossing package boundaries: `accessDenied`, `notFound`, `alreadyExists`, `diskFull`, `nameTooLong`, `invalidName`, `readOnlyVolume`, `itemLocked`, `crossDeviceLinkUnsupported`, `sourceInsideDestination`, `cancelled`, `timeout`, `network`, `unsupported`, `archiveError`, `processFailed`, `underlying(domain:code:message)`, each with a localized description and recovery suggestion.
- POSIX (`errno`) and Cocoa errors are mapped in exactly one place (`ExplorerError.init(_ error: Error, url:)`).
- User-facing failures always name the item, explain the reason in plain language and offer the Windows-style recovery choices (Try Again, Skip, Cancel, Retry as administrator where it makes sense).
- Nothing crashes on I/O errors; `fatalError` is forbidden outside of programmer-error preconditions.

### 4.7 Logging and diagnostics

`os.Logger` with subsystem `de.macexplorer` (D-83) and categories `app`, `ui`, `fs`, `ops`, `search`, `preview`, `system`, `stores`. File paths are logged with `privacy: .private`. `make logs` streams the log. A hidden debug menu (Option-click on the Help menu, or `--debug-menu`) offers "Render Window Snapshot", "Dump Model State" and "Reset All Settings".

### 4.8 Persistence

| Data | Location | Format |
|---|---|---|
| Settings (Folder Options, app preferences) | `UserDefaults` key `settings.v1` | JSON-encoded `AppSettings`, schema version + migrations |
| Quick access pins, favorites, recent files, frequent folders, libraries, network locations, saved searches, search history, address history | `~/Library/Application Support/MacExplorer/*.json` | Versioned JSON, atomic writes, debounced saving |
| Per-folder view settings | `~/Library/Application Support/MacExplorer/view-settings.json` | LRU-bounded (10 000 folders) |
| Session (windows, tabs, history heads) | `~/Library/Application Support/MacExplorer/session.json` | Saved on change (debounced) and on quit |
| Workspaces (saved sets of tabs, TAB-085) | `~/Library/Application Support/MacExplorer/workspaces.json` | Saved on change |
| Cloud files whose space is still to be freed (DEV-210) | `~/Library/Application Support/MacExplorer/cloud-space.json` | Saved on change; at most 5,000 entries, given up after 30 days |
| Servers and server groups (SRV-001), without passwords | `~/Library/Application Support/MacExplorer/servers.json` | Saved on change; unknown fields and kinds of a newer version are kept |
| Passwords of servers (SRV-011) | Login keychain, service `de.macexplorer.MacExplorer.server` | One item per login; never exported |
| Trash ledger (original locations of items we trashed) | `~/Library/Application Support/MacExplorer/trash-ledger.json` | Pruned when items leave the trash |
| New item templates | `~/Library/Application Support/MacExplorer/Templates/` | Plain files; the user can add their own |
| Thumbnails | Memory cache (Quick Look keeps its own disk cache) | — |

### 4.9 Performance budgets (verified by tests)

This is the only table of performance budgets. It adopts VIEWS-G222 (time) and VIEWS-G280–VIEWS-G282 (memory). Feature specs refer to it and do not define their own numbers. Budgets apply to Release builds on the reference machine (slowest supported Apple silicon: M1 with 8 GB, macOS 26). Elsewhere they are multiplied by `MACEXPLORER_PERF_TOLERANCE`, which is 1.0 on the reference machine and 1.5 on other machines (VIEWS-G286). Debug builds log a fault whenever a budget is exceeded.

| Scenario | Budget |
|---|---|
| Cold launch after `sudo purge` (process start → first frame of the first window with the start page drawn) | ≤ 1 000 ms |
| Warm launch (same measurement) | ≤ 400 ms |
| New window | ≤ 150 ms with the spare window (target 100 ms), ≤ 300 ms without |
| New tab (`⌘T`) or reactivation of a released background tab | ≤ 100 ms |
| Open a local folder with 10 000 items (Details, sorted by Name) | first rows ≤ 150 ms, final order ≤ 300 ms, no reordering afterwards |
| Open a local folder with 100 000 items | final order ≤ 1 000 ms |
| Main-thread stalls | none > 100 ms during launch, window opening and tab opening; none > 50 ms while a folder of any size loads, search results stream or I/O is pending (VIEW-205, NAV-154) |
| Sort 100 000 items by name (natural order) | ≤ 250 ms off the main actor (precomputed folded keys) |
| Scrolling details or icon views | display refresh rate (60 fps minimum, 120 Hz on ProMotion); thumbnails and expensive columns load asynchronously for visible items only and never block (VIEW-205) |
| Directory change to visible update | ≤ 300 ms (VIEW-204) |
| Copy throughput | within 10 % of `cp`/Finder on the same volume (APFS clones are instant) |
| Item model memory | ≤ 256 bytes per item on average in a 100 000-item folder, including name storage and the active sort key (VIEWS-G280) |
| Live directory models of all tabs | clamp(physical memory × 2 %, 128 MB, 512 MB) (VIEWS-G281) |
| Thumbnail memory cache / icon cache | clamp(physical memory × 3 %, 128 MB, 768 MB) / ≤ 32 MB (VIEWS-G282) |
| Spare window (window preloading) | ≤ 40 MB extra footprint (VIEWS-G222) |

### 4.10 Security and privacy

- Non-sandboxed, hardened runtime. Required usage descriptions (localized): Desktop, Documents, Downloads, removable volumes, network volumes, local network (Bonjour, with `NSBonjourServices`), Apple Events (only used for optional Finder interoperability).
- Full Disk Access is optional but recommended (Trash contents, `~/Library` subfolders, other users' folders); the onboarding explains it and deep-links to System Settings. The app never tries to bypass TCC.
- Administrator operations are only performed after the user explicitly chooses "Continue as administrator" and authenticates in the system dialog.
- No network access except what the user initiates (mounting servers, Bonjour discovery, opening URLs) and the daily update check the user allowed (MAC-G070, D-16). No telemetry.
- Recent files and frequent folders can be disabled and cleared (Privacy section), exactly like the Windows privacy options.

### 4.11 Resolved consistency notes

1. Main-thread stall bounds: the §4.9 table is binding (≤ 100 ms during launch, window and tab opening; ≤ 50 ms while folders load, search results stream or I/O is pending).
2. `go.applications` and `go.utilities` open the union locations `.special(.applications)` and `.special(.utilities)` (DEV-114); NAV-076's plain paths are the targets for new items and pastes.
3. Recents is not a location (D-33); DEV-114's "Recents" means the Recent section of Home.
4. The dataless helper is named `DatalessIOPolicy` with `withIOPolicy(_:_:)` (D-37); DEV-067's `IOPolicy` refers to it.
5. Persisted locations use `Location`'s `Codable` representation, which covers every case; the list in Appendix B §B.3.3 is illustrative.


## 5. User interface design

### 5.1 Design principles

1. **Windows behaviour, Mac presentation.** What a command *does* (semantics, naming rules, dialogs, defaults, view modes, sorting, grouping, cut/paste) follows Windows File Explorer. How it *looks and is reached* follows the macOS Human Interface Guidelines: native controls, SF Symbols, the menu bar as the complete command index, `⌘` shortcuts, sheets for window-modal questions, Quick Look, tags, Dark Mode, Liquid Glass toolbars and sidebar, system accent color, VoiceOver.
2. **Nothing is hidden behind the mouse.** Every command is in the menu bar, most have a shortcut, and all panes are reachable with the keyboard (`F6`/`⇧F6` focus cycling (D-20), full keyboard access).
3. **Where Windows and macOS conventions collide, a setting decides** and the default is documented in §5.8. Defaults favour Windows semantics except where they would break muscle memory that macOS enforces system-wide (e.g. `⌘Q`, `⌘H`, `⌘,`, `⌘Space`, screenshot shortcuts).
4. **Fast and calm.** No spinners for local folders, no layout jumps, animations only where macOS uses them (sidebar disclosure, tab insertion, drop highlights).

### 5.2 Window anatomy

The window reproduces the Windows 11 File Explorer row order — **tabs, navigation bar, command bar, content, status bar** — using a full-size content view with a transparent title bar (the approach of Chrome and Safari's compact layout on the Mac). The traffic lights stay where macOS puts them; the tab strip starts right of them in the title-bar row.

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ ● ● ●  [📁 Documents   ×] [📁 Downloads   ×] [⌂ Home   ×]  +                            │  ← row 1: tab strip in the title bar (drag area = empty space)
├────────────────────────────────────────────────────────────────────────────────────────┤
│  ‹  ›  ↑  ⟳  │ ⌂ › Macintosh HD › Users › alex › Documents ›                   ▾ ⟳ │ 🔍 Search Documents  │  ← row 2: navigation bar
├────────────────────────────────────────────────────────────────────────────────────────┤
│ (+) New ▾ │ ✂︎  ⧉  📋  ✎  ⇪  🗑 │ ⇅ Sort ▾ │ ▦ View ▾ │ ⏷ Filter ▾ │ …contextual… │ ⋯ │ ⓘ Details │  ← row 3: command bar
├──────────────────┬────────────────────────────────────────────────────────┬─────────────┤
│ ⌂ Home           │ Name ▲               Date modified     Type       Size │ ┌─────────┐ │
│ 🖼 Gallery        │ 📁 Invoices          24.09.2026 10:02  Folder          │ │ preview │ │
│ ☁︎ iCloud Drive  › │ 📁 Projects          23.09.2026 18:45  Folder          │ └─────────┘ │
│ ─────────────    │ 📄 Budget.xlsx       22.09.2026 09:13  Excel…  48.0 KB │ Budget.xlsx │
│ 🖥 Desktop     📌 │ 📄 notes.md          21.09.2026 17:00  Markd…  2.00 KB │ Excel work… │
│ ⬇︎ Downloads   📌 │                                                        │ Size 48.0 KB│
│ 📄 Documents   📌 │                                                        │ Modified …  │
│ 🖼 Pictures    📌 │                                                        │ Tags ● ●    │
│ ─────────────    │                                                        │             │
│ 💻 This Mac     › │                                                        │             │
│ 🌐 Network      › │                                                        │             │
│ 🏷 Tags         › │                                                        │             │
│ 🗑 Trash          │                                                        │             │
├──────────────────┴────────────────────────────────────────────────────────┴─────────────┤
│ 4 items   1 item selected  48.0 KB                                   ⟳ 2 operations  ☰ ▦ │  ← status bar
└────────────────────────────────────────────────────────────────────────────────────────┘
```

- **Window**: `NSWindow` with `.fullSizeContentView`, `titlebarAppearsTransparent`, hidden title, no titlebar separator; `NSWindow.allowsAutomaticWindowTabbing = false` and `tabbingMode = .disallowed` so AppKit never adds native tabs. The top chrome (rows 1–3) sits on one `NSGlassEffectView` (Liquid Glass, falls back to `NSVisualEffectView` with *Reduce transparency*). The window title (for Mission Control, the Window menu and VoiceOver) is the active tab's folder name or full path (setting *Display the full path in the title bar*). The title is never drawn (the title-bar row holds the tab strip), so the system proxy icon and its ⌘-click path menu are not visible either; both move to the address bar's location icon (navigation bar below; NAV-011, NAV-113). `representedURL` is still set to the current folder (nil for virtual locations), so the accessibility document attribute and the Window menu keep working.
- **Tab strip (row 1)**: custom AppKit view starting right of the zoom button (`standardWindowButton(.zoomButton).frame.maxX + 12`), visible even with a single tab while *Always show the tab bar* (`general.tabs.alwaysShowTabBar`, default on, Windows; *View ▸ Always Show Tab Bar*) is on. Tabs share the width equally between a minimum and maximum width (WinUI `TabView` rules), then scroll with overflow arrows; the `+` button follows the last tab. Each tab shows the folder icon, the name and a close button (on hover and on the active tab). Empty space drags the window; double-click on empty space performs the system title-bar double-click action (zoom/minimize per system setting). Full screen: the strip keeps its row and loses the traffic-light inset.
- **Hidden tab bar (setting off, one tab)**: with *Always show the tab bar* off and exactly one tab, the strip hides and the navigation bar moves up into the title-bar row with the same leading inset right of the traffic lights (full screen: without the inset); the chrome then has two rows, navigation bar and command bar. Gaps between the navigation bar's controls drag the window, and double-click on them performs the system title-bar action (as D-18 does for the strip). Opening a second tab shows the strip again and moves the navigation bar back to row 2; closing down to one tab hides it again (TAB-001). F6 skips the hidden strip (§5.6).
- **Navigation bar (row 2)**: Back and Forward (press-and-hold or right-click shows the recent-locations menu, like the Windows dropdown), Up, Refresh; the address bar (flexible width: location icon, breadcrumbs, chevrons, overflow, edit mode, history dropdown `▾`); the search field (resizable splitter between address bar and search box, like Windows). The location icon at the address bar's leading edge takes over the hidden proxy icon: click enters edit mode, ⌘-click opens the path menu (the current folder and each ancestor up to the root, with icons), and dragging it drags the current folder as a copy or alias, never a move (NAV-011, NAV-113).
- **Command bar (row 3)**: Windows 11 layout (New, Cut, Copy, Paste, Rename, Share, Delete, Sort, View, Filter, See more) plus contextual groups that appear for the current selection or location (image: Set as Desktop Picture, Rotate Left/Right; archive: Extract All; disk image: Mount; volume: Eject; Trash: Empty Trash, Restore All Items, Restore Selected Items; search: Search Options, Save Search, Close Search; network: Connect to Server, Disconnect), and the *Details* toggle at the far right. Borderless glass buttons with SF Symbols; labels collapse to icons as the window narrows; overflow goes into the `…` menu. Tooltips show the shortcut ("Cut (⌘X)"). Hidden with *View ▸ Show Command Bar*; *View ▸ Customize Command Bar…* lets the user add/remove/reorder items (replaces the Windows 10 Quick Access Toolbar).
- **Navigation pane** (sidebar, `NSSplitViewItem(sidebarWithViewController:)`, vibrancy): a real tree like Windows. Top: Home, Gallery. Cloud: iCloud Drive and every File Provider domain (OneDrive, Dropbox, Google Drive …). Quick access: pinned folders (the home folder, Desktop, Downloads, Documents, Pictures, Music, Movies by default) with pin glyphs. This Mac: volumes (with eject buttons) and standard folders. Network: discovered hosts and mapped servers. Libraries (optional, hidden by default like Windows 11). Tags (Mac). Trash. Workspaces and Servers, folded by default. The user can change the order of the sections (PANE-169). Every folder node can be expanded lazily. Width is resizable and remembered.
- **Content area**: one of the eight Windows layouts, the Home/This Mac/Network/Gallery pages, or search results.
- **Details pane / Preview pane** (right split item, mutually exclusive like Windows; toggle with the command bar *Details* button, *View ▸ Details Pane* and *View ▸ Preview Pane*).
- **Status bar**: item count, selection count and total size, background activity (running operations, search progress, folder size calculation), and two view buttons (Details, Large icons) exactly like Windows.

### 5.3 Visual language

- SF Symbols for all commands (mapping in `SymbolCatalog`), system file icons and Quick Look thumbnails for items.
- Semantic system colors only; accent color for selection; no hard-coded colors except tag colors (system tag palette).
- Row heights: Details 24 pt (compact view 20 pt, Windows "Compact view"), Content 64 pt (VIEW-009); icon sizes: Extra large 256, Large 96, Medium 48, Small 16, Tiles 48, Content 48 (VIEW-009); continuous zoom (`⌘` + scroll wheel or pinch) between 16 and 256 like Windows `Ctrl` + wheel.
- Hidden items and cut items are drawn at 50 % opacity (Windows).
- Selection: full-row highlight with the accent color in the focused view, gray when the view is not focused (macOS). Hover highlight on rows and icons (Windows) is subtle (quaternary fill).
- Badges: alias/shortcut arrow, symlink arrow, lock, cloud status (cloud only, downloading, downloaded, pinned, error), Git status dot (optional column/badge), tag dots.
- Typography: system font, 13 pt for items (Details), 11 pt secondary text (Tiles/Content/Status bar).

### 5.4 Dialogs and secondary windows

| Windows dialog | MacExplorer presentation |
|---|---|
| Copy/move progress ("x% complete", More details) | Floating *File Operations* window (one row per job, More details expands a speed graph), Dock icon progress bar and the status bar background-activity item (progress ring; a click opens the File Operations window, PANE-104) |
| Replace or Skip Files / Let me decide / Confirm Folder Replace | Sheet on the File Operations window (or the browser window when the job is fast) |
| Delete confirmations | Sheet on the browser window |
| Properties | Separate utility window per item or selection (like Finder *Get Info*), tabs General · Security · Details · Previous Versions · Customize (+ Alias for aliases/links, Volume for drives) |
| Folder Options / File Explorer Options | *Settings…* window (`⌘,`) with the tabs defined in Appendix B (D-06) |
| Choose Details | Sheet with a checkable, reorderable property list and a width field |
| Rename multiple (PowerRename-style) | Sheet with rules and a live preview table |
| Create archive / Extract compressed folders | Sheets |
| Map network drive / Add a network location | *Connect to Server* sheet |
| Open with / Choose another app | Menu + *Choose Application* sheet |
| Move to / Copy to | Folder picker sheet with recent destinations |
| Run / address bar errors ("Windows can't find …") | Inline error state in the address bar + alert sheet |

### 5.5 Special pages

- **Home**: sections *Quick access* (tiles of pinned and frequent folders), *Favorites* (details list), *Recent* (details list with Name, Date accessed, Location); each section collapsible; items fully interactive (open, context menus, drag and drop, pin/unpin, remove from recent).
- **This Mac**: *Folders* (standard folders as tiles), *Devices and drives* (volume tiles with capacity bars and "x GB free of y GB", red bar above 90 % use), *Network locations* (mapped servers).
- **Network**: discovered hosts (icons view) grouped by service; mapped servers; *Connect to Server…* button.
- **Gallery**: justified thumbnail grid of photos and videos from the collection folders (default: Pictures, Desktop, Downloads configurable), grouped by month with sticky headers and a timeline scrubber; size slider.
- **Trash**: details view with *Original location* and *Date deleted* columns, contextual command bar (Empty Trash, Restore All Items, Restore Selected Items).
- **Search results**: details view with a *Folder* column, matching text highlighted, live updates, "Searching…" progress in the address bar, "No items match your search" empty state.
- **Archive**: read-only folder view of the entries, breadcrumb continues inside the archive, contextual Extract All.

### 5.6 Interaction details

- **Opening**: double click opens (setting: single click like Windows "Single-click to open an item"). `⏎` opens (Windows) — setting *Return key renames* restores Finder behaviour. `⌘↓` also opens, `⌘↑` goes up.
- **Selection**: click, `⌘`-click toggle, `⇧`-click range, rubber band in all views (starting on empty space, and in Details view on the empty part of a row like Windows), check boxes when enabled, type-ahead selection (setting: *When typing into list view: select the typed item / type into the search box*).
- **Rename**: `F2` (and `⏎` in Finder mode), click-pause-click on the name of a selected item, stem selected, `⇥`/`⇧⇥` renames next/previous item, `esc` cancels, invalid characters show a tooltip balloon (Windows) and the change is refused, changing the extension asks for confirmation (Windows).
- **Quick Look**: `Space` opens the Quick Look panel (Mac), arrow keys move through items.
- **Drag and drop**: default move on the same volume, copy across volumes (Windows and Mac agree). Modifiers follow macOS: `⌥` copy, `⌘` move, `⌥⌘` make alias; drag with the secondary mouse button shows the Windows drop menu (Copy Here, Move Here, Create Alias Here, Cancel). Drop targets: folders in all views, breadcrumb segments, navigation pane nodes, tabs (hover switches tab), the Dock/other apps (file URLs and file promises for archive entries). Spring-loading uses the system spring-loading setting and delay (trigger `accessibility.springLoading`: follow system, off, Space bar only). By default only tabs switch (TAB-029) and navigation pane nodes expand (PANE-027) on hover; folders, breadcrumb segments, navigation pane items (navigate rather than only expand) and the Back/Forward/Up buttons spring open only with *Open folders while dragging over them* (`files.drag.springLoadedFolders`, default off; NAV-G014, Appendix B open issue 3).
- **Focus cycling**: `F6`/`⇧F6` and *Window ▸ Move Focus to Next/Previous Pane* cycle tab strip → navigation bar → command bar → navigation pane → content → details/preview pane → status bar and skip hidden areas, such as the strip in the hidden-tab-bar state (D-20).
- **Context menus**: right click or `⌃`-click; `⇧F10` or `⇧⌘M` opens the context menu of the focused item (D-20).

### 5.7 Accessibility

- Every control has an accessibility label, role and help; custom views (tab strip, breadcrumb, command bar, icon grid) implement `NSAccessibility` roles (tab group, toolbar, list/outline, cells).
- Full keyboard operation of every pane and dialog; visible focus rings.
- Respects *Reduce motion*, *Reduce transparency*, *Increase contrast*, and Dynamic Type-style text size (a *View ▸ Text Size* setting scales item fonts).
- VoiceOver announces operation progress changes and results.

### 5.8 Windows vs macOS convention decisions (defaults)

| Topic | Windows | macOS/Finder | MacExplorer default | Setting |
|---|---|---|---|---|
| Return key | Open | Rename | Open | *Return key renames* |
| Backspace | Back | — | Back (D-07) | *Delete key action* |
| Delete to trash | `Del` | `⌘⌫` | `⌘⌫` and `⌦` (fn-Delete) | — |
| Delete permanently | `⇧Del` | `⌥⌘⌫` | `⌥⌘⌫` and `⇧⌦` | — |
| Cut/paste files | Supported | Copy + `⌥⌘V` | `⌘X` / `⌘V` supported (and `⌥⌘V` move) | — |
| Copy name in same folder | `name - Copy (2).ext` | `name copy 2.ext` | Windows style (localized: `Name - Kopie (2).ext`); aliases `Name - Alias` (D-11) | *Duplicate naming style* |
| Size units | Binary (1 KB = 1024 B); Size column adaptive since Windows 11 2026 (classic: always KB) | Decimal (1 KB = 1000 B), adaptive | Binary, adaptive (D-02) | *Size units*, *Size column format* |
| Date column | Short date + time | Relative ("Today, 10:02") | Short date + time | *Date format* |
| Folders first | First when ascending, last when descending | Optional | Always on top (D-01) | *Keep folders on top* (off = exact Windows) |
| File extensions | Hidden for known types by default | Hidden unless set | Shown (Windows 11 users mostly enable it; matches Finder "Show all filename extensions" when enabled) | *File name extensions* |
| Hidden items | Hidden | Hidden | Hidden | *Hidden items* (`⌘⇧.`) |
| Tabs visibility | Always | Auto-hide with one tab | Always | *Always show the tab bar* |
| Open folder in | Same window | Same window | Same window | *Open each folder in its own window/tab* |
| Delete confirmation | Off (Win 11) | Off (to Trash) | Off to Trash, always on for permanent delete | *Display delete confirmation dialog* |
| Drag modifiers | Ctrl/Shift/Alt | ⌥/⌘/⌥⌘ | macOS modifiers + right-drag menu | — |

### Resolved notes (§5)

1. Content layout: exactly 48 pt icons in 64 pt rows (VIEW-009).
2. The status bar shows free space ("%@ available" / „%@ verfügbar“, `view.statusBar.freeSpace`, default on) after the selection information and before the background-activity item (PANE-104).
3. With a hidden tab bar the navigation bar occupies the title-bar row; the gaps between its controls are the window drag area and perform the system title-bar double-click action (D-18, D-67).


### 5.9 Decision log (binding)

Decisions taken while consolidating the research and the catalogs. They override conflicting statements in the research files and in older parts of this plan.

| # | Topic | Decision |
|---|---|---|
| D-01 | Folders on top | `view.keepFoldersOnTop` defaults to **true**: folders stay above files in both sort directions. Off reproduces exact Windows behaviour (folders first when ascending, **last** when descending — VIEW-044). |
| D-02 | Size column format | Follows the newest Windows 11 behaviour: **adaptive binary units** in the Size column (`12.3 MB`, 1 KB = 1024 B) by default. `view.sizeColumnFormat = adaptive | alwaysKB` (classic Windows "always KB"), `view.sizeUnits = binary | decimal` (default binary). Every size string in the app (status bar, properties, dialogs, tooltips) follows `view.sizeUnits`. |
| D-03 | Size source | Logical size = `totalFileSizeKey` (data + resource fork, like Finder); "Size on disk" = `totalFileAllocatedSizeKey`. |
| D-04 | Size buckets | Appendix C §C.3.2 (Microsoft `System.Size` schema boundaries) is authoritative for grouping, column filters and AQS size keywords; tests use its exact boundary values. |
| D-05 | Global "Win+E" shortcut | Default **⌥⌘E** (changed by the owner from ⌃⇧⌘E; ⌘E stays free for other apps; ⌃⌥ combinations belong to VoiceOver). The system-wide hot key takes ⌥⌘E before MacExplorer sees it, so Eject All moved from ⌥⌘E to **⌥⇧⌘E** in both presets and is a normal File menu item below Eject instead of its `[⌥]` alternate. Only the built-in default changed: a chord the user stored is kept (no settings migration). |
| D-06 | Settings window | The tab structure of Appendix B is authoritative (it supersedes the tab list in §4.2/§5.4). Default file manager integration is a section of the Advanced tab. |
| D-07 | Delete/Backspace key | `keyboard.deleteKeyAction` default **Back** (Windows); alternative *Move to Trash* is not offered for plain ⌫ (too dangerous); ⌘⌫ always moves to the Trash outside the Trash, independent of `keyboard.deleteKeyAction`; inside the Trash see Appendix A §3.4 (Delete Permanently… in the Windows preset, Restore in the Finder preset). |
| D-08 | File name extensions | Shown by default (deliberate deviation from the Windows default; safer, and matches Finder's "Show all filename extensions" for power users). |
| D-09 | Launch at login | Default off; the onboarding offers it (principle 5: no automatic system changes). |
| D-10 | Confirmations | *Clear History* and *Restore Defaults* ask for confirmation (Windows applies immediately). Permanent delete always confirms. Moving to the Trash confirms only with `files.confirmTrash` (default off, Windows 11). |
| D-11 | Alias naming | New aliases are named with the duplicate naming style: Windows style `Name - Alias` / German `Name - Alias`; Finder style `Name alias` / German `Name Alias`. |
| D-12 | German terminology | Mac terms for Mac concepts, Windows terms for Windows-only concepts, **and** these fixed choices: Share = **Teilen**, Paste = **Einsetzen**, Mount = **Aktivieren**, Eject = **Auswerfen**, Properties = **Eigenschaften** (the dialog is the Windows Properties dialog in both languages; the ⌘I menu item reads "Properties…"/"Eigenschaften …"), item/items = **Objekt/Objekte**, Trash = **Papierkorb**, Desktop = **Schreibtisch**, Applications = **Programme**, tab = **Tab**, folder = **Ordner**, alias = **Alias**. *Share = Teilen* covers the Share command and menu (`share.share`, `share.shareMenu`) and sharing items with people („Geteilt“, „Mit dir geteilt“, „Teilen-Status“). Network file sharing keeps **Freigabe**, the term of both macOS and Windows German: SMB network shares („Versteckte Freigaben anzeigen ($)“, „Freigegebener Ordner“), the Properties *Sharing* tab („Freigabe“, "Not Shared" / „Nicht freigegeben“, „Erweiterte Freigabe …“) and Screen Sharing („Bildschirmfreigabe“). *Paste = Einsetzen* is the macOS term, which AppKit's own Edit and text-field menus also use („Einsetzen“, „Einsetzen und Stil anpassen“); it applies to every paste command and to running text: „Einsetzen“ / „%lld Objekte einsetzen“ / „In Ordner einsetzen“, „Alias einsetzen“, „Als neue Datei einsetzen“, „Einsetzen und öffnen“, „setze sie ein“. The Windows term „Einfügen“ is not used for pasting. The informal "du" is used throughout (current macOS style). German ellipsis style: "Eigenschaften …" (space before the ellipsis, as macOS German does). |
| D-13 | Cloud wording | Windows OneDrive wording: "Always Keep on This Device" / "Immer auf diesem Gerät beibehalten", "Free Up Space" / "Speicherplatz freigeben", "Download Now" / "Jetzt laden". |
| D-14 | Filter ▾ | The Filter menu is part of the base command bar in every location (in folders it filters by kind), not only on Home. |
| D-15 | Columns (Miller) layout | Not part of 1.0 (not a Windows feature); no command, no reserved shortcut. |
| D-16 | Updates | Revised for 1.0.4: an own minimal updater without third-party code (D-31) and without an update server of its own. It reads the latest GitHub Release, asks before any automatic check (one question at the first launch, `advanced.checkForUpdates`), offers a newer version with Install and Relaunch, Remind Me Later and Skip This Version, and installs it the way the copy was installed: the verified disk image (checksum and the running copy's signing requirement) or `brew upgrade --cask` for a Homebrew installation (MAC-G070). Builds without a signing certificate never check. |
| D-17 | Command bar customization | *View ▸ Customize Command Bar…* opens MacExplorer's own sheet (the chrome is custom, not an `NSToolbar`). |
| D-18 | Tab strip double-click | Double-click on empty tab-strip space performs the system title-bar action; new tabs come from `+`, ⌘T, middle-click on empty strip space and the strip's context menu. |
| D-19 | ⌃+digit shortcuts | Never assigned by default (Mission Control "Switch to Desktop n"). Finder's ⌃1–⌃7 tag shortcuts are not adopted; tags are applied from menus, the details pane and the tag editor. |
| D-20 | Focus cycling | F6 / ⇧F6 and the *Window ▸ Move Focus to Next/Previous Pane* commands; no ⌥⌘⇥ alternative. ⇧⌘M opens the context menu of the focused item (Menu key / ⇧F10 equivalent). |
| D-21 | Browser-only keys in menus | ⌦, Space and ↩ are shown in menus by setting the key equivalent in `menuWillOpen(_:)` and clearing it in `menuDidClose(_:)`; the keys themselves are handled by the item views. |
| D-22 | Date column format | Windows style: the locale's short date with a four-digit year plus short time without comma (German `25.09.2026 14:03`, English `9/25/2026 2:03 PM`), built from the locale's patterns (Appendix C §C.4.3). |
| D-23 | Date accessed | Crawled scopes use the file access time; Spotlight scopes use `kMDItemLastUsedDate` (documented difference). |
| D-24 | Tags vs keywords | The Windows *Tags* property maps to Finder tags; embedded document keywords are a separate *Keywords* property; AQS `tags:` and `keywords:` match both. |
| D-25 | Comments | Shows the Finder comment, falls back to the embedded comment read-only; editing writes the Finder comment. |
| D-26 | Metadata writing | ExplorerOperations gains a `PropertyWriter` job kind (tags, Finder comment, rating, title/authors/keywords for PDF (PDFKit) and images (ImageIO, lossless for JPEG), EXIF date and GPS, audio tags for M4A (AVFoundation), ID3v2.4 for MP3 with an own minimal writer, OOXML core properties with an own ZIP rewriter on the Compression framework). Everything without a system API is P2. |
| D-27 | Name range buckets | 0–9, A–H, I–P, Q–Z plus one bucket per non-Latin script (localized script name), then Other. |
| D-28 | Home *Recent* columns | Name, Date accessed (recent-use date), Location. |
| D-29 | Git status of folders | A folder shows the highest-priority status of its contents (like VS Code); clean folders show nothing. |
| D-30 | Stores | ExplorerStores additionally owns the tag registry, key bindings (`KeyBindings.json`), command bar customization and custom actions. |
| D-31 | Third-party code | Still none. Features that research proposed with third-party libraries (ZIPFoundation, TagLib, Sparkle) use system frameworks or own minimal implementations (the updater of MAC-G070 instead of Sparkle). |
| D-32 | New tabs take focus | Tabs opened by middle-click, ⌘-click or *Open in New Tab* become the active tab (Windows; `general.tabs.openInBackground` default false). Appendix A §3.5 wording "background tab" is wrong and is corrected. |
| D-33 | Recents | There is no separate Recents location: `go.recents` (⇧⌘F), `shell:Recent` and typing "Recents" open Home with the *Recent* section focused. |
| D-34 | Drag-expanded tree nodes | Navigation-pane nodes that expanded during a drag collapse again after the drop (Mac behaviour, Appendix B). |
| D-35 | Go to Folder | ⇧⌘G opens the Finder-style *Go to Folder* sheet (with completion and history); ⌘L/⌥D focuses the address bar in edit mode. Both use the same `AddressResolver`. |
| D-36 | Frequent/recent folders privacy | `privacy.showFrequentFolders` also gates recording of *Go ▸ Recent Folders*. |
| D-37 | Components | §4.2 lists the main components only; components introduced in §6 belong to the package named in their feature's `owner:`. Cross-service needs go through protocols declared in ExplorerCore (e.g. `FileSystemAccess`, `DirectoryEnumerating`, `ArchiveListing`, `ProcessRunning`) implemented by the owning service and injected by ExplorerModel/the app. Core may wrap trivial Darwin calls without I/O semantics (e.g. `setiopolicy_np` in `withIOPolicy`). |
| D-38 | Log categories | `app`, `ui`, `nav`, `fs`, `ops`, `search`, `preview`, `system`, `stores`. |
| D-39 | German "Paste" | **Einsetzen** (macOS German: Ausschneiden, Kopieren, Einsetzen); "Paste Shortcut" = "Alias einsetzen". |
| D-40 | German pane names | Navigation pane = **Navigationsbereich**, Details pane = **Detailbereich**, Preview pane = **Vorschaubereich** (Windows 11 German), command bar = **Befehlsleiste**, address bar = **Adressleiste**, status bar = **Statusleiste**. |
| D-41 | File conflicts dialog | Windows semantics: rows with neither box checked are skipped; *Continue* is always enabled. The *Replace or Skip Files* dialog has no default button; initial keyboard focus is on *Skip* (non-destructive). |
| D-42 | Error model | `ExplorerError` gains the classes the areas need (readFailed, corrupt, writeFailed, deviceGone, deviceNotReady, networkLost, sourceChanged, tooManyOpenFiles, fileInUse, privacyDenied, protectedBySystem, fileTooLarge, trashUnavailable, cloudProvider, specialFile). |
| D-43 | UI test target | No XCUITest target in 1.0 (it needs Accessibility/automation permissions for the runner). Performance is measured with signposts and timers inside the hosted `AppTests`; behaviours that need the real text checker are manual checks. |
| D-44 | New ▸ built-ins | Folder, Alias, Text Document, Rich Text Document, Markdown Document, Bitmap Image (valid BMP), Compressed (zipped) Folder, plus user templates from the Templates folder. |
| D-45 | Esc and a pending cut | ⎋ in the item list cancels a pending cut (ghosting ends, the pasteboard keeps the items as a copy). Documented under "Coming from Windows". |
| D-46 | German "expand to open folder" | "Zum geöffneten Ordner erweitern" in both catalogs. |
| D-47 | Trash restore wording | "Restore" / "Wiederherstellen" everywhere (Windows); Finder's "Put Back" is not used. |
| D-48 | Fixed behaviours without settings | Details pane computes folder sizes automatically for local volumes (network: *Calculate* link); previews never autoplay media; Properties always uses OK/Cancel/Apply. The order of the navigation-pane sections was fixed as well until D-136. |
| D-49 | Gallery slider | The Gallery always shows its thumbnail size slider; other views show the status-bar slider only with `view.statusBar.iconSizeSlider`. |
| D-50 | Finder preset extras | ⌃⌘I (Show Summary Info) is an alternate of `file.properties` in the Finder-compatible preset. |
| D-51 | Finder comments | Writing a comment sets the `kMDItemFinderComment` extended attribute and, when Automation permission for Finder is granted, also asks Finder via Apple Event so Finder shows it. |
| D-52 | Location cases | `Location` gains `tag(TagRef)` (name + color, case- and normalization-insensitive equality), `allTags`, `special(SpecialFolderID)` (union folders: `applications` = /Applications ∪ ~/Applications ∪ /System/Applications, `utilities` = /Applications/Utilities ∪ /System/Applications/Utilities, like Finder) and `device(DeviceID, innerPath:)` (cameras/phones via ImageCaptureCore, browsable like archives). |
| D-53 | Archive engine | `/usr/bin/tar` (bsdtar/libarchive) and `ditto`; no bundled libarchive. Zstandard archives are unsupported unless the system bsdtar supports them; encrypted 7z/RAR show a clear "not supported" error; compressed sizes are shown only where bsdtar lists them. ZIP writing with options bsdtar lacks uses an own writer on system zlib + CommonCrypto (system libraries are allowed under D-31). |
| D-54 | Add to Dock | `tools.addToDock` is kept behind a confirmation ("The Dock will restart"). |
| D-55 | Privileged operations | No privileged helper daemon in 1.0. Operations needing administrator rights run through the system authentication prompt (`NSAppleScript` "do shell script … with administrator privileges") only after the user chooses *Continue as Administrator*. |
| D-56 | Additional commands | Appendix A gains: `file.resumeCopy`, `file.newHardLink`, `window.gatherWindows`, `window.closeAll` (also in the Dock menu), `drive.unlock`, `network.forgetPassword`, `trash.emptyVolume`, `archive.filenameEncoding`, `tools.defaultApps`, `view.navigationPaneWider/Narrower`, `view.sidePaneWider/Narrower` (no default keys), `tag.addToFavorites`, `tag.removeFromFavorites`, `file.previewAnyway`, `help.uninstall`, `search.copySearchLink`, `search.showAllWithColor`, and `group.menu` inside the Sort ▾ pull-down. `image.eraseObjects` is not applicable (no system API). |
| D-57 | Extract titles | "Extract All…" / "Alle extrahieren …", "Extract Here" / "Hier extrahieren", "Extract to “%@”" / "Nach „%@“ extrahieren". |
| D-58 | Search Again In | This Mac, Home, iCloud Drive, each volume, Libraries, File Contents, Internet, Custom… (SRCH-013). |
| D-59 | Saved searches in the pane | No separate Searches node; saved searches appear in the navigation pane when pinned to Quick access. |
| D-60 | VoiceOver and ⌃⌥ chords | Sort By keeps Finder's ⌃⌥⌘1…7; when VoiceOver is detected the app suggests `keyboard.avoidVoiceOverKeys` once (no automatic remap). |
| D-61 | Documentation language | Repository docs and the in-app help are English only (explicit user instruction). The help is structured so a translation can be added later (docs/LOCALIZATION.md). |
| D-62 | Copyright | No copyright holder is invented: `NSHumanReadableCopyright` is omitted; the About window shows name, version and build. |
| D-63 | Performance budgets | The VIEWS-G222 budget table supersedes §4.9. |
| D-64 | Details view class | `DetailsViewController` uses `NSOutlineView` (group rows and collapsible groups). |
| D-65 | Zoom | Continuous icon zoom draws at the actual size (no 16 pt quantization of the small band); ⌘0 restores the preset size of the checked icon layout (disabled in List, Details, Tiles, Content). |
| D-66 | Misc view rules | Keypad expand/collapse keys are not bound in the item list; view records of virtual locations are keyed by `FolderType`; text size steps 85/100/125/150/175/200/225 %; `view.dateFormat` = short/relative/medium is the single date model; the status bar shows "N items (filtered)" with a clear button (PANE-102). |
| D-67 | Tabs misc | *Reopen Closed Tab* reads *Reopen Closed Window* when the newest entry is a window; ⌘W on the last tab closes the window; a 0.5 s press on a tab's icon starts a proxy drag to other apps; with a hidden tab bar the navigation bar moves into the title-bar row; session restore uses session.json as the single source of truth (AppKit restoration only for Space placement). |
| D-68 | Command-surface misc | *Send To* folder targets always copy; *Choose Application* offers *Just Once* (default) / *Always* (type-wide), per-file defaults via *Always Open With ▸*; `files.confirmOpeningMoreThan` applies to Open, Print and Edit; Services items go at the end of context menus. |
| D-69 | Finder sidebar import | Read-only import of Finder's sidebar favorites from the shared file list file when it can be decoded; no deprecated LSSharedFileList API. P2. |
| D-70 | Uninstall | `help.uninstall` and `scripts/uninstall.sh` also reset the default folder handler, `NSFileViewer`, the login item and the global shortcut. |
| D-71 | Volume capacity cache | `volume-capacity.json` owned by ExplorerSystem (for offline network volumes in This Mac). |
| D-72 | Process runner | The Foundation-`Process`-based `ProcessRunner` (implementation of `ProcessRunning`) lives in ExplorerCore as a documented exception to Core's no-I/O rule, because four service packages run tools and may not import each other. It uses private serial dispatch queues (they overcommit; global queues do not). |
| D-73 | Operation job contract | `OperationJob`/`OperationContext`/`FileConflict`/`OperationFailure`/`ErrorRecovery`/`OperationOutcome` in ExplorerOperations (`Jobs/OperationJob.swift`) are the contract between the engine and all jobs (archives, extraction, metadata, permissions included). |
| D-74 | German drop captions | The drop description (OPS-024, shown by NAV-019, PANE-026, VIEW-145 and A11Y-G110) uses the natural German word order of the German Windows drag captions: "Move to “%@”" / „Nach „%@“ verschieben“, "Copy to “%@”" / „Nach „%@“ kopieren“, "Create Alias in “%@”" / „Alias in „%@“ erstellen“ (ExplorerDesign `design.drop.move`, `design.drop.copy`, `design.drop.alias`). „Verschieben nach „%@““, „Kopieren nach „%@““ and „Alias erstellen in „%@““ are not used for captions. Command titles (`edit.moveTo` „Verschieben nach“, `edit.copyTo` „Kopieren nach“) and progress titles are not drop captions and keep their wording. |
| D-75 | Read-only cloud shares | A shared iCloud item the user can only view reads "View only" / „Nur anzeigen“ in its share status (ExplorerSystem `cloud.sharing.viewOnly`; PANE-074, DEV-070); read-write access keeps "You can make changes" / „Du kannst Änderungen vornehmen“ (`cloud.sharing.canMakeChanges`). „Nur Lesen“ is not used. macOS 27.0.1's share sheet (CloudSharingUI) labels the options for invited people "Can make changes" / „Bearbeitung erlauben“ and "Can view only" / „Darf nur ansehen“; the status line describes the viewer's own access, so it uses the short state form with the macOS verb „anzeigen“ (as in „Nur anzeigen und laden“). |
| D-76 | In-app help and repository docs | The bundled help in `App/Help/en/` (HTML pages and `topics.json`, English only under D-61) is the source of the in-app help: *Help ▸ MacExplorer Help*, the Help menu search and the "?" buttons of Settings and Properties. It is owned by the app and tested by `AppTests/HelpContentE2ETests` (with `AppTests/HelpE2ETests`). `docs/` is the repository manual: the user guide (`docs/USER_GUIDE.md`, `docs/guide/`), the references, the troubleshooting and developer documents and the release checklist. `make docs` (`scripts/render-docs.sh`) regenerates `docs/KEYBOARD_SHORTCUTS.md`, `docs/FEATURES.md` and `docs/features/*`, renders `build/docs/` and validates links; it never writes `App/Help`. Neither is generated from the other, so a behaviour that both describe (for example the OPS-G001 sentence) is changed in the help page and in the guide chapter in the same change. |
| D-77 | Rename undo title | After a rename of exactly one item, Undo and Redo name the item in its current display form (NAV-G002): "Undo Rename “AC/DC 2.txt”" / „„Umbenennen“ von „AC/DC 2.txt“ widerrufen“, "Redo Rename “a”" / „„Umbenennen“ von „a“ wiederholen“ (ExplorerModel `undo.menu.named %@ %@`). A batch rename of several items and every other operation name only the action ("Undo Rename" / „„Umbenennen“ widerrufen“, "Undo Move"). CHECK.md rows that quote "Undo Rename" / „„Umbenennen“ widerrufen“ after a one-item rename (OPS-106, CMD-273, CMD-502) mean this named form; the English title starts with "Undo Rename". |
| D-78 | System text size mapping | With `accessibility.textSize` = nil (A11Y-G080), the position of System Settings ▸ Accessibility ▸ Display ▸ Text size maps to the D-66 step nearest to its point size over MacExplorer's 13-pt body. The slider stores the short names `XXXS`, `XXS`, `XS`, `S`, `DEFAULT`, `M`, `L`, `XL`, `XXL`, `XXXL`, `AX1`–`AX5` in `com.apple.universalaccess` `FontSizeCategory` (labels 9, 10, 11, 12 pt, Default, 13, 14, 15, 16, 17, 20, 24, 29, 35, 42 pt; recorded on macOS 27.0.1 (26A434) from System Settings' size table): 9–12 pt → 85 %, Default and 13–14 pt → 100 %, 15–17 pt → 125 %, 20 pt → 150 %, 24 pt → 175 %, 29–42 pt → 225 %. The per-app values `UseGlobal` and `Custom` fall back to `global`; a missing, malformed or unknown value is 100 %. This replaces the wave 5 round 1 rule of one step per slider position, which assumed `UICTContentSizeCategory` names. |
| D-79 | Known limitations of 1.0 | 1.0 ships with these measured budget misses, documented in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations) and on the CHECK.md items, which stay unticked; the hosted tests keep their known-issue markers until a budget holds. Release on the reference Mac (Apple silicon) unless noted: 20 restored windows of 20 tabs show their first frames after 1,626 ms (budget 1,000 ms; TABS-G14); a warm switch with 200 tabs takes 37 ms (16 ms; Debug 62.4 ms against 48 ms; TABS-G16); a 100,000-item folder completes after 1,001.4 ms (1,000 ms) with a 59.5 ms main-thread block, and opening 10,000 items blocks for 72.0 ms (50 ms; VIEWS-G222); a 100,000-item re-sort takes 265.4 ms (250 ms) with a 141.6 ms block, grouping by date blocks 53.6 ms, and expanding 49 folders of 1,000 items blocks 952 ms (100 ms; VIEWS-G286); 100,000 streamed search hits block for up to 114.0 ms (50 ms; SRCH-020); 1,000 external changes in a 100,000-item folder apply 7.4 s after the last change (round 5, not re-measured; VIEW-204); the first `accessibilityChildren()` of 100,000 items takes about 870 ms in the app (200 ms; A11Y-G005, GATE-R1). Test-suite limits: a few wall-clock timing tests exceed their limits under parallel load and pass alone, the committed Release baselines predate the final round, and package test runs log CoreData errors from a system framework that tries to open the Contacts store. Each entry names its planned fix; none is accepted beyond 1.0. |
| D-80 | Descriptor stress scenario | OPS-G022 copies the 10 000 small files to the mounted APFS image and only the 400-level-deep tree to the FAT32 image; the 2 000 moved files come from the APFS image. macOS 26/27 mounts FAT32 images through FSKit, which writes only about 4–20 small files a second on a disk image, so 10 000 files to FAT32 would take 10–40 minutes per run. |
| D-81 | CI on GitHub Actions | `make lint` and `make test` are the gates (before a release also `make docs` and `swift scripts/l10n-check.swift --release`). The CI workflow (`.github/workflows/ci.yml`) runs `make lint` and `make l10n-check` for every push to `main` and every pull request; `make build` and `make test-ci` (the CI test plan: the packages whose tests need no windows, without coverage; the full `make test` took more than 100 minutes on a hosted runner, and its window and budget checks need an idle Mac with a foreground session) run there only when the workflow is started by hand, because they take 20 to 40 minutes of runner time; the Release workflow builds and signs every tagged version; developers run `make test` locally before a merge that touches the UI and before every release. A failure blocks the merge or the release. Where the specification or CHECK.md says "CI" (A11Y-G136, VIEWS-G286), it means these gates; the Performance plan (`make perf`) runs on the idle reference machine before a release ([docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#quality-gates)). |
| D-82 | Distribution | MacExplorer is open source under the GPL-3.0. Releases are published as GitHub Releases (https://github.com/drlocke/MacExplorer/releases); `make install` builds and installs from source. Not the Mac App Store. Pushing a tag `vX.Y.Z` runs the release workflow (`.github/workflows/release.yml`): a `DISTRIBUTION=1` build, signed (`scripts/sign-release.sh`) with the certificate from the secrets, then the GitHub Release with the disk image, its SHA-256 and the CHANGELOG.md section. Two modes: with only the self-signed "MacExplorer Release Signing" certificate the release is not notarized and users confirm the first launch of each version with Open Anyway, but TCC grants survive updates; with a Developer ID and an App Store Connect API key the app and disk image are also notarized and stapled and open without a prompt. Certificates and keys live only in GitHub Actions secrets, never in the repository; without a certificate the workflow publishes nothing ([docs/RELEASING.md](docs/RELEASING.md)). Development builds keep ad hoc or "MacExplorer Local Signing" signatures (§3). |
| D-83 | Identifiers | The bundle identifier is `de.macexplorer.MacExplorer`; log subsystem `de.macexplorer`, settings UTI `de.macexplorer.MacExplorer.settings`, hosted test bundle `de.macexplorer.MacExplorerTests`, and every private pasteboard type, extended attribute, cache folder, authorization right and Keychain service use the `de.macexplorer` prefix. Version 1.0 is unreleased, so nothing of the former `local.macexplorer` prefix is migrated, and no file keeps it except this entry and the changelog (enforced by `make lint`). Supersedes the §3 row and the §4.7 subsystem. |
| D-129 | Test infrastructure out of release builds, and unused code | Test doubles live in separate library targets that only test targets depend on (`ExplorerModelTestSupport`, `ExplorerDialogsUITestSupport`, `ExplorerDesignTestSupport`); the hosted test bundle compiles their sources. The snapshot mode with its own doubles, `AppConfiguration.snapshot` and the `--snapshot…`, `-MXTestForceNOFILE` and `-MXTestScreens` arguments are compiled only without the `DISTRIBUTION` compilation condition. Removed as unused after checking: `PopoverMenuButton`, `VirtualAccessibilityContainer`, `NetworkVolumeInspector`/`NetworkVolumeDetails`, `NetBIOSClient`, Unix owner IDs in ZIP files, `unmountAllSnapshots` and other duplicates; PANE-153 shows only the protocol family, DEV-041 has no NetBIOS fallback, and Quick Look previews encrypted archive entries only with a password remembered for the session (DEV-085: extract, update and open ask through a password sheet). Package tests check time budgets with `expectWithinBudget` (budget plus hard limit); AppKit event-loop tests run exclusively behind their package's gate. Also built in the round: DEV-154 (the explanation before Time Machine opens) and DEV-079 (drops onto non-ZIP archives refused with a message). The last five `Recording…` doubles of ExplorerDialogsUI and `SpyPasteboard` of ExplorerModel moved into their test-support targets later (D-132). |
| D-132 | Test doubles and view order (2026-11-04) | The last six test doubles moved into ExplorerDialogsUITestSupport and ExplorerModelTestSupport; the cut-items rotor and *Select Git changes* follow the view order instead of an unordered set; the main-thread budget of the slow-volume tests applies to blocking the scheduler does not explain (reference probe). |
| D-133 | AutoPlay off by default (2026-12-01) | `integrations.autoPlay.enabled` defaults to false, unlike Windows: on a Mac the chooser appeared for every drive the user connected, and every drive of a session queued another one. The user turns AutoPlay on in Settings ▸ Integrations ▸ AutoPlay; `drive.openAutoPlay` works either way. With AutoPlay on, one in-app chooser is shown at a time and the chooser, the waiting prompt and the notification of a drive that is unmounted, ejected or disconnected go away without an action (DEV-025). |
| D-134 | Server list (2026-12-23) | MacExplorer is a connection manager, not a remote client: files open inside MacExplorer through the file systems of macOS (SMB, NFS, WebDAV, FTP read-only), everything else opens the app that does it best (Terminal, Windows App, Screen Sharing). SFTP is not offered as long as macOS cannot mount it; the model keeps ways in it does not know. No password is taken over from an address; saving one is a choice of the user (D-137, which replaces "no password is ever stored"). Whether a server answers is checked only when it is opened, when its overview is shown or on request, never in the background, and a connection never waits for the check (SRV-008). `~/.ssh/config` is only read, on request (SRV-009). |
| D-135 | Freeing space of cloud files (2026-12-23) | MacExplorer frees the local copy of a cloud file only through `FileManager.evictUbiquitousItem(at:)` and only when macOS reports the file as uploaded, without error, conflict or transfer, unchanged, not pinned, not excluded and not open (DEV-211). An unknown status counts as "not uploaded". Freeing after the upload is a choice per cloud and **off by default**, because eviction is not verified with real accounts of other providers yet; the default is in one place, `AppSettings.CloudFreePolicy.standard`. The owner prefers "on" once [the manual procedure](docs/RELEASING.md#75-freeing-space-of-cloud-files) passed for OneDrive and Google Drive. Whether a provider keeps files online-only or mirrors them completely is a setting of its own app, which MacExplorer cannot change; the guide explains it. |
| D-136 | Order and folding of the pane's sections (2026-12-29) | Workspaces and Servers are the last sections of the navigation pane and folded by default, because they are empty at first and pushed the pins and drives down. The user can change the order (PANE-169), which replaces the fixed order of D-48. Order and folding are settings of the app, not of a tab or window: a section that is folded in one tab and open in the next one looks like a mistake. Folding is saved only when the user folds or unfolds a section, or adds something to it. Home and Gallery stay on top. The two move commands are not in the menu bar, because a heading cannot be selected; Settings ▸ Navigation is the way for the keyboard. |
| D-137 | Saved server passwords (2026-12-29) | A way in with a user can have a password, kept in the login keychain as an item of MacExplorer (not the internet passwords Finder shares, so deleting one here never affects Finder) and used automatically (SRV-011). It is bound to kind, user, server and port. Mounting tries it without a dialog and falls back to the dialog of macOS. Terminal gets it through a one-time pipe and `SSH_ASKPASS`, never on a command line, in the environment or in a file. Remote Desktop and Screen Sharing get none, because their only way in is a URL or file that may be logged or kept. |


## 6. Feature specification

The complete Windows File Explorer inventory (1 579 research IDs, see `docs/research/`) is specified in ten areas; further areas specify what Windows does not have, such as comparing (§6.11), automatic rules (§6.12), finding commands and folders (§6.13) and the server list (§6.14). Each area has a detailed specification file in `docs/plan/features/` with, for every feature: priority (P0 core / P1 standard / P2 extended), feasibility on macOS (full / partial / n/a with the Mac alternative), owner package and component, exact behaviour, Mac implementation and notes. Features whose topic belongs to another area are listed as cross-references. The tables below are the index; the Definition of Done of every ID is in `CHECK.md`.

### 6.1 Navigation, address bar and history

Detailed specification: [`docs/plan/features/01-nav.md`](docs/plan/features/01-nav.md) · acceptance: `CHECK.md` §1

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| NAV-001 | Unified location model | P0 | full | ExplorerCore |
| NAV-002 | Namespace hierarchy and parent rules | P0 | full | ExplorerCore |
| NAV-003 | Display names vs. parsing names | P0 | full | ExplorerFileSystem |
| NAV-004 | True-case canonicalisation of typed paths | P1 | full | ExplorerFileSystem |
| NAV-005 | Symlinks, aliases and shortcuts during navigation | P1 | full | ExplorerFileSystem |
| NAV-006 | Packages and bundles | P1 | full | ExplorerModel |
| NAV-007 | Archive paths inside the address bar | P2 | partial | ExplorerCore |
| NAV-008 | Firmlinks and system path normalisation | P0 | full | ExplorerFileSystem |
| NAV-009 | Cloud and File Provider roots in the path | P1 | full | ExplorerModel |
| NAV-G001 | One display/POSIX name rule (`FileNameCodec`) | P0 | full | ExplorerCore |
| NAV-G002 | Name surfaces use the display form (`/`) | P0 | full | ExplorerCore |
| NAV-G003 | Path surfaces use the POSIX form (`:`) | P0 | full | ExplorerCore |
| NAV-G004 | Typed paths and AutoSuggest with colon names | P0 | full | ExplorerCore |
| NAV-G005 | Rename and new-name rules for `/` and `:` | P0 | full | ExplorerCore |
| NAV-G006 | Search, type-ahead and hit highlighting with colon names | P1 | full | ExplorerSearch |
| NAV-G007 | Colon-name fixture suite and cross-surface tests | P0 | full | ExplorerFileSystem |
| NAV-010 | Breadcrumb segments | P0 | full | ExplorerChromeUI |
| NAV-011 | Location icon at the left edge of the address bar | P1 | full | ExplorerChromeUI |
| NAV-012 | Chevron subfolder dropdown per segment | P0 | full | ExplorerChromeUI |
| NAV-013 | Root chevron / namespace root dropdown | P1 | full | ExplorerChromeUI |
| NAV-014 | Overflow collapse for long paths | P0 | full | ExplorerChromeUI |
| NAV-015 | Click empty area to edit | P0 | full | ExplorerChromeUI |
| NAV-016 | Middle-click / ⌘-click on a segment opens a new tab | P1 | full | ExplorerChromeUI |
| NAV-017 | Address bar and segment context menu | P1 | full | ExplorerChromeUI |
| NAV-018 | Copy Address / Copy Address as Text / Copy as Path | P0 | full | ExplorerCommands |
| NAV-019 | Drag and drop onto breadcrumb segments | P0 | full | ExplorerChromeUI |
| NAV-020 | Dragging the location icon or a segment out | P2 | full | ExplorerChromeUI |
| NAV-021 | Cloud status indicator in the address bar | P2 | partial | ExplorerChromeUI |
| NAV-022 | Loading indicator and stop | P1 | full | ExplorerModel |
| NAV-030 | Entering edit mode | P0 | full | ExplorerChromeUI |
| NAV-031 | Edit-mode text content | P0 | full | ExplorerCore |
| NAV-032 | Commit, cancel and alternate commits | P0 | full | ExplorerChromeUI |
| NAV-033 | Input normalisation | P0 | full | ExplorerCore |
| NAV-034 | Text editing keys in the address field | P1 | full | ExplorerChromeUI |
| NAV-035 | Paste and Go | P2 | full | ExplorerCommands |
| NAV-036 | Optional "always show text path" mode | P2 | full | ExplorerChromeUI |
| NAV-040 | Absolute paths | P0 | full | ExplorerCore |
| NAV-041 | Relative paths | P0 | full | ExplorerCore |
| NAV-042 | Environment variables | P1 | full | ExplorerCore |
| NAV-043 | `shell:` commands | P1 | partial | ExplorerCore |
| NAV-044 | CLSID / `::{GUID}` locations | P2 | partial | ExplorerCore |
| NAV-045 | Namespace display names as input | P1 | full | ExplorerCore |
| NAV-046 | Typing a file path opens the file | P1 | full | ExplorerCommands |
| NAV-047 | Typing a program name launches it in the current folder | P1 | partial | ExplorerCommands |
| NAV-048 | Typing URLs | P1 | partial | ExplorerCommands |
| NAV-049 | UNC paths and network addresses | P1 | partial | ExplorerCore |
| NAV-050 | `search-ms:` and app-specific URIs | P2 | partial | ExplorerCore |
| NAV-051 | Input resolution order | P0 | full | ExplorerCore |
| NAV-052 | "Can't find" error | P0 | full | ExplorerDialogsUI |
| NAV-053 | Windows-style drive-letter paths (optional) | P2 | partial | ExplorerCore |
| NAV-060 | AutoSuggest dropdown while typing | P0 | full | ExplorerChromeUI |
| NAV-061 | Inline AutoComplete | P2 | full | ExplorerChromeUI |
| NAV-062 | Typed-path history | P1 | full | ExplorerStores |
| NAV-063 | History dropdown button and F4 | P1 | full | ExplorerChromeUI |
| NAV-064 | Deleting address-bar history and clearing MacExplorer history | P1 | full | ExplorerCommands |
| NAV-065 | AutoSuggest on/off setting | P2 | full | ExplorerChromeUI |
| NAV-066 | Tab completion in the address field (optional) | P2 | full | ExplorerChromeUI |
| NAV-070 | Back | P0 | full | ExplorerCommands |
| NAV-071 | Forward | P0 | full | ExplorerCommands |
| NAV-072 | Up | P0 | full | ExplorerCommands |
| NAV-073 | Refresh | P0 | full | ExplorerCommands |
| NAV-074 | Recent locations list (history menu) | P1 | full | ExplorerChromeUI |
| NAV-075 | Button states and tooltips | P1 | full | ExplorerChromeUI |
| NAV-076 | Go menu | P0 | full | ExplorerCommands |
| NAV-077 | Open in Terminal for the current folder | → | cross-reference | — |
| NAV-080 | Per-tab navigation history semantics | P0 | full | ExplorerCore |
| NAV-081 | View-state restoration on Back/Forward/Up | P0 | full | ExplorerModel |
| NAV-082 | History entries for search results and virtual locations | P1 | full | ExplorerModel |
| NAV-083 | History on duplicate tab, move tab and restart | P1 | full | ExplorerModel |
| NAV-084 | History entries whose location has disappeared | P1 | full | ExplorerModel |
| NAV-G010 | Spring session: revert on cancel, stay on drop | P0 | full | ExplorerModel |
| NAV-G011 | History for spring navigation (one entry or none) | P0 | full | ExplorerCore |
| NAV-G012 | Leaving the window, other tabs, other windows, navigation pane expansion | P1 | full | ExplorerModel |
| NAV-G013 | Spring-loaded Back, Forward and Up buttons | P2 | full | ExplorerChromeUI |
| NAV-G014 | Spring targets, triggers and defaults (reconciliation) | P1 | full | ExplorerModel |
| NAV-090 | Keyboard shortcut map (navigation) | P0 | full | ExplorerCore |
| NAV-091 | Backspace = Back | P0 | full | ExplorerBrowserUI |
| NAV-092 | F6 / Tab focus cycling | P1 | full | ExplorerChromeUI |
| NAV-093 | Type-ahead find in the item list | P0 | full | ExplorerBrowserUI |
| NAV-094 | Keyboard navigation inside the item list | → | cross-reference | — |
| NAV-095 | Keyboard access to the breadcrumb bar | P1 | full | ExplorerChromeUI |
| NAV-100 | Mouse Back/Forward buttons | P0 | full | ExplorerChromeUI |
| NAV-101 | Trackpad and Magic Mouse swipe navigation | P1 | full | ExplorerBrowserUI |
| NAV-102 | Opening folders: same window, new tab, new window | P1 | full | ExplorerCommands |
| NAV-110 | Window and tab title; full path in the title bar | P1 | full | ExplorerChromeUI |
| NAV-111 | Tab tooltip with full path | → | cross-reference | — |
| NAV-112 | Window title with tab count | P2 | full | ExplorerChromeUI |
| NAV-113 | Title-bar proxy icon and path menu | P1 | partial | ExplorerChromeUI |
| NAV-120 | "Open MacExplorer to" start location | P0 | full | ExplorerModel |
| NAV-121 | New window / new tab start locations | P0 | full | ExplorerCommands |
| NAV-122 | Global hotkey (Win+E) | → | cross-reference | — |
| NAV-123 | External open requests, default folder handler, CLI | → | cross-reference | — |
| NAV-124 | Restore previous folder windows at logon | → | cross-reference | — |
| NAV-125 | Open file location / reveal and select | P0 | full | ExplorerCommands |
| NAV-130 | Expand navigation pane to current folder | → | cross-reference | — |
| NAV-131 | Navigation pane selection sync | → | cross-reference | — |
| NAV-140 | Jump list (Dock menu) | → | cross-reference | — |
| NAV-141 | Recent folders | P1 | full | ExplorerStores |
| NAV-142 | Frequent-folder tracking | P1 | full | ExplorerStores |
| NAV-150 | "Location is not available" | P0 | full | ExplorerModel |
| NAV-151 | Access denied and privacy (TCC) | P0 | partial | ExplorerModel |
| NAV-152 | Current folder deleted, renamed or moved externally | P0 | full | ExplorerModel |
| NAV-153 | Volume ejected or unmounted while open | P0 | full | ExplorerModel |
| NAV-154 | Slow or unreachable locations (async navigation) | P1 | full | ExplorerModel |
| NAV-155 | Broken alias or symlink target | P1 | full | ExplorerDialogsUI |
| NAV-G020 | Folder access classification (r/w/x matrix) | P0 | full | ExplorerFileSystem |
| NAV-G021 | Drop-box and no-access icon badges | P1 | full | ExplorerPreview |
| NAV-G022 | Warning before putting items into a drop box | P1 | full | ExplorerModel |
| NAV-G023 | Permission empty state instead of an error loop | P0 | full | ExplorerBrowserUI |
| NAV-G024 | Typed paths through traverse-only folders | P1 | full | ExplorerFileSystem |
| NAV-G025 | File operations into write-only folders | P1 | full | ExplorerOperations |
| NAV-G026 | List-only folders (read without search) | P2 | partial | ExplorerFileSystem |
| NAV-G030 | "Start Navigation" click sound (optional parity) | P2 | full | ExplorerSystem |
| NAV-160 | Accessibility of navigation controls | P1 | full | ExplorerChromeUI |
| NAV-161 | Localisation of navigation strings and localised input | P1 | full | ExplorerCore |
| NAV-170 | Control Panel and other Windows-only virtual folders | P2 | n/a | ExplorerCore |
| NAV-171 | "Mobile device" start location | P2 | n/a | ExplorerModel |
| NAV-172 | Explorer address bar inside common file dialogs | P2 | n/a | ExplorerChromeUI |
| NAV-173 | Libraries in the path | P2 | partial | ExplorerCore |
| NAV-174 | Taking over "Reveal in Finder" from other apps | → | cross-reference | — |


### 6.2 Tabs, windows and session

Detailed specification: [`docs/plan/features/02-tabs.md`](docs/plan/features/02-tabs.md) · acceptance: `CHECK.md` §2

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| TAB-001 | Tab strip in the title bar | P0 | full | ExplorerChromeUI |
| TAB-019 | Tab title | P0 | full | ExplorerModel |
| TAB-020 | Tab icon | P1 | full | ExplorerChromeUI |
| TAB-021 | Tab tooltip | P1 | full | ExplorerChromeUI |
| TAB-022 | Live update of tab title and icon | P1 | full | ExplorerModel |
| TABS-G17 | Parent-folder suffix for tabs with the same name | P2 | full | ExplorerCore |
| TAB-024 | Tab overflow and scrolling | P0 | full | ExplorerChromeUI |
| TAB-025 | Tab width rules | P1 | full | ExplorerCore |
| TAB-007 | Tab width freezes while closing with the mouse | P1 | full | ExplorerChromeUI |
| TAB-026 | Empty tab-strip mouse behaviour | P1 | partial | ExplorerChromeUI |
| TAB-076 | Accessibility of tabs | P1 | full | ExplorerChromeUI |
| TAB-077 | Right-to-left layout of the tab strip | P2 | full | ExplorerChromeUI |
| TAB-002 | New tab | P0 | full | ExplorerCommands |
| TAB-003 | Placement and focus of new tabs | P0 | full | ExplorerModel |
| TAB-035 | Start location for new windows and tabs | P0 | full | ExplorerModel |
| TAB-004 | Close tab | P0 | full | ExplorerCommands |
| TAB-005 | Closing the last tab closes the window | P0 | full | ExplorerModel |
| TAB-006 | Selection after closing the active tab | P0 | full | ExplorerCore |
| TAB-008 | Tab context menu | P0 | full | ExplorerChromeUI |
| TAB-009 | Duplicate tab | P1 | full | ExplorerModel |
| TAB-010 | Close other tabs | P0 | full | ExplorerCommands |
| TAB-011 | Close tabs to the right | P0 | full | ExplorerCommands |
| TAB-012 | Switch tab by click | P0 | full | ExplorerChromeUI |
| TAB-013 | Next / previous tab | P0 | full | ExplorerCommands |
| TAB-014 | Jump to tab by number | P0 | full | ExplorerCommands |
| TAB-015 | Keyboard focus in the tab strip | P1 | full | ExplorerChromeUI |
| TAB-023 | Independent per-tab state | P0 | full | ExplorerModel |
| TAB-080 | Reopen closed tab or window | P2 | full | ExplorerModel |
| TAB-016 | Reorder tabs by drag | P0 | full | ExplorerChromeUI |
| TAB-017 | Tear a tab out into a new window | P0 | full | ExplorerChromeUI |
| TAB-018 | Drag tabs between windows (merge) | P1 | full | ExplorerChromeUI |
| TAB-081 | Move Tab to New Window / Merge All Windows | P2 | full | ExplorerCommands |
| TAB-082 | Drag a tab to other apps | P2 | full | ExplorerChromeUI |
| TAB-083 | Two folders side by side in one tab | P1 | full | ExplorerModel |
| TAB-084 | Copy and move to the other side | P1 | full | ExplorerCommands |
| TAB-085 | Workspaces: saved sets of tabs | P1 | full | ExplorerModel |
| TAB-086 | Manage workspaces | P1 | full | ExplorerCommands |
| TAB-029 | Drag files onto a tab | P0 | full | ExplorerChromeUI |
| TAB-027 | "Open in New Tab" command | P0 | full | ExplorerCommands |
| TAB-028 | Middle-click and ⌘-click open a folder in a new tab | P0 | full | ExplorerModel |
| TAB-030 | New window | P0 | full | ExplorerCommands |
| TAB-032 | Open in new window | P0 | full | ExplorerCommands |
| TAB-033 | Browse folders: same window, own window or own tab | P1 | full | ExplorerModel |
| TAB-034 | External folder links open in a new tab | P0 | full | ExplorerModel |
| TAB-031 | Global "open file manager" shortcut (Win+E) | P1 | partial | App |
| TAB-075 | Becoming the system's folder handler | → | cross-reference | — |
| TAB-045 | Close window | P0 | full | ExplorerCommands |
| TAB-046 | Close all windows | P2 | full | ExplorerCommands |
| TAB-047 | Multiple independent windows | P0 | full | App |
| TAB-048 | Window title | P0 | full | ExplorerModel |
| TABS-G18 | Disambiguated window titles | P2 | full | ExplorerModel |
| TAB-049 | Display the full path in the title bar and tabs | P2 | full | ExplorerModel |
| TAB-050 | Taskbar, thumbnails, Alt+Tab → Dock and Mission Control | P2 | partial | App |
| TAB-051 | Jump list → Dock menu | P2 | partial | App |
| TAB-054 | Minimize, maximize, snap | P2 | partial | ExplorerChromeUI |
| TAB-055 | Full screen | P1 | full | ExplorerChromeUI |
| TAB-056 | Compact view | → | cross-reference | — |
| TAB-057 | Launch folder windows in a separate process | P2 | n/a | App |
| TAB-058 | Windows 10 ribbon File menu (window items) | P2 | full | App |
| TAB-059 | Behaviour with no windows open | P0 | full | App |
| TAB-053 | Window size and position memory | P1 | full | App |
| TABS-G1 | Display-independent storage of window frames | P0 | full | ExplorerCore |
| TABS-G2 | Off-screen rescue and clamping (reachable-window invariant) | P0 | full | ExplorerCore |
| TABS-G3 | Per-display-configuration frame memory | P1 | full | ExplorerStores |
| TABS-G4 | Live display reconfiguration | P1 | full | App |
| TABS-G5 | Move windows back when a display is reconnected | P2 | full | App |
| TABS-G6 | Minimize windows when a display is disconnected | P2 | full | App |
| TABS-G7 | Zoomed, full-screen and minimized windows across display changes | P1 | full | App |
| TABS-G8 | Spaces and Stage Manager | P2 | partial | App |
| TABS-G9 | Window rescue commands | P2 | full | ExplorerCommands |
| TAB-070 | Restore previous windows and tabs | P1 | full | ExplorerStores |
| TAB-071 | Login launch and the macOS restore settings | P1 | full | App |
| TAB-072 | Crash and restart recovery | P2 | full | App |
| TABS-G14 | Lazy session restore | P1 | full | App |
| TABS-G10 | Tab activity tiers and visibility detection | P0 | full | ExplorerModel |
| TABS-G11 | Watcher and file-descriptor budget | P0 | full | ExplorerFileSystem |
| TABS-G12 | Background suspension of work | P1 | full | ExplorerModel |
| TABS-G13 | Catch-up refresh when a tab becomes visible | P0 | full | ExplorerModel |
| TABS-G15 | Memory pressure, thermal state and Low Power Mode | P1 | full | ExplorerModel |
| TABS-G16 | Performance and energy budgets for many tabs | P1 | full | App |


### 6.3 Views, layouts, columns, sorting, grouping, filtering, selection and visual states

Detailed specification: [`docs/plan/features/03-views.md`](docs/plan/features/03-views.md) · acceptance: `CHECK.md` §3

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| VIEW-001 | Layout model (eight layouts, per folder) | P0 | full | ExplorerBrowserUI |
| VIEW-002 | Extra large icons | P0 | full | ExplorerBrowserUI |
| VIEW-003 | Large icons | P0 | full | ExplorerBrowserUI |
| VIEW-004 | Medium icons | P0 | full | ExplorerBrowserUI |
| VIEW-005 | Small icons | P1 | full | ExplorerBrowserUI |
| VIEW-006 | List | P1 | full | ExplorerBrowserUI |
| VIEW-007 | Details | P0 | full | ExplorerBrowserUI |
| VIEW-008 | Tiles | P1 | full | ExplorerBrowserUI |
| VIEW-009 | Content | P1 | full | ExplorerBrowserUI |
| VIEW-010 | Layout keyboard shortcuts | P0 | full | ExplorerCore |
| VIEW-011 | Continuous icon zoom (⌘-scroll, pinch, ⌘+/⌘−) | P1 | full | ExplorerBrowserUI |
| VIEW-012 | Compact view | P1 | full | ExplorerDesign |
| VIEW-013 | Status bar layout buttons | → | cross-reference | — |
| VIEW-014 | Icon label layout and truncation | P1 | full | ExplorerBrowserUI |
| VIEW-015 | Auto arrange / Align icons to grid | P2 | n/a | docs |
| VIEW-016 | Gallery layout | → | cross-reference | — |
| VIEW-017 | Drive tiles with capacity bar | → | cross-reference | — |
| VIEWS-G230 | Disclosure triangles in Details | P1 | full | ExplorerBrowserUI |
| VIEWS-G231 | Expand / collapse with keyboard and mouse | P1 | full | ExplorerBrowserUI |
| VIEWS-G232 | Recursive expansion with limits | P2 | full | ExplorerModel |
| VIEWS-G233 | Lazy child enumeration, placeholders, live updates | P1 | full | ExplorerModel |
| VIEWS-G234 | Sorting, grouping, filtering and type-ahead per level | P1 | full | ExplorerModel |
| VIEWS-G235 | Selection across levels and operation normalization | P1 | full | ExplorerModel |
| VIEWS-G236 | Drag and drop onto expanded rows | P1 | full | ExplorerBrowserUI |
| VIEWS-G237 | Expansion state memory | P2 | full | ExplorerStores |
| VIEW-020 | Default columns per folder type | P0 | full | ExplorerCore |
| VIEW-021 | Column header context menu | P0 | full | ExplorerBrowserUI |
| VIEW-022 | Choose Details sheet | P0 | full | ExplorerDialogsUI |
| VIEW-023 | Property/column catalog and Mac data sources | P1 | partial | ExplorerCore |
| VIEW-024 | Reorder columns by dragging | P0 | full | ExplorerBrowserUI |
| VIEW-025 | Resize columns | P0 | full | ExplorerBrowserUI |
| VIEW-026 | Size Column to Fit / Size All Columns to Fit | P1 | full | ExplorerBrowserUI |
| VIEW-027 | Column value formatting | P0 | full | ExplorerCore |
| VIEW-028 | Name column specifics | P0 | full | ExplorerBrowserUI |
| VIEW-029 | Folder and package sizes in the Size column | P2 | full | ExplorerFileSystem |
| VIEW-030 | Ribbon "Current view" group (Windows 10) | P2 | full | ExplorerCore |
| VIEW-040 | Header-click sorting with sort indicator | P0 | full | ExplorerBrowserUI |
| VIEW-041 | Sort By menu | P0 | full | ExplorerCommands |
| VIEW-042 | Multi-level sort (⇧-click header) | P2 | full | ExplorerBrowserUI |
| VIEW-043 | Natural (logical) sort order | P0 | full | ExplorerCore |
| VIEW-044 | Folders-first rule | P0 | full | ExplorerCore |
| VIEW-045 | Sort in non-Details layouts | P0 | full | ExplorerModel |
| VIEW-046 | Tie-breaking, missing values, collation | P1 | full | ExplorerCore |
| VIEW-047 | Option: turn off numerical sorting | P2 | full | ExplorerCore |
| VIEW-050 | Group By menu | P0 | full | ExplorerCommands |
| VIEW-051 | Group headers | P0 | full | ExplorerBrowserUI |
| VIEW-052 | Collapse / expand groups | P1 | full | ExplorerBrowserUI |
| VIEW-053 | Name group ranges | P1 | full | ExplorerCore |
| VIEW-054 | Date group buckets | P0 | full | ExplorerCore |
| VIEW-055 | Size group buckets | P1 | full | ExplorerCore |
| VIEW-056 | Type and other value groups | P1 | full | ExplorerCore |
| VIEW-057 | Grouping in every layout | P1 | full | ExplorerBrowserUI |
| VIEW-058 | Downloads grouped by Date modified by default | P1 | full | ExplorerCore |
| VIEW-059 | Library arrangement ("Arrange by") | → | cross-reference | — |
| VIEW-060 | Column-header filter drop-down | P1 | full | ExplorerBrowserUI |
| VIEW-061 | Name filter ranges | P1 | full | ExplorerCore |
| VIEW-062 | Date filter (calendar + buckets) | P1 | full | ExplorerBrowserUI |
| VIEW-063 | Size filter buckets | P1 | full | ExplorerCore |
| VIEW-064 | Type and other value filters | P1 | full | ExplorerCore |
| VIEW-065 | Filter combination, indicator, clearing, lifetime | P1 | full | ExplorerModel |
| VIEW-070 | Per-folder view memory | P0 | full | ExplorerStores |
| VIEW-071 | Folder type templates | P1 | full | ExplorerCore |
| VIEW-072 | Automatic folder type detection | P1 | full | ExplorerCore |
| VIEW-073 | "Optimize this folder for" and "Also apply this template to all subfolders" | P1 | full | ExplorerCore |
| VIEW-074 | Apply to Folders | P1 | full | ExplorerCommands |
| VIEW-075 | Reset Folders | P1 | full | ExplorerCommands |
| VIEW-076 | Global vs per-folder state | P0 | full | ExplorerModel |
| VIEW-077 | Special location default views | P1 | partial | ExplorerCore |
| VIEWS-G240 | View Options panel (⌘J) | P1 | full | ExplorerDialogsUI |
| VIEWS-G241 | Text size per layout family and accessibility text size | P1 | full | ExplorerDesign |
| VIEWS-G242 | Show item info | P2 | full | ExplorerBrowserUI |
| VIEWS-G243 | Show icon preview (per folder) vs global veto | P2 | full | ExplorerCore |
| VIEWS-G244 | Label position (Bottom / Right) | P2 | full | ExplorerBrowserUI |
| VIEWS-G245 | Grid spacing | P2 | full | ExplorerBrowserUI |
| VIEWS-G246 | Icon-view background | P2 | full | ExplorerBrowserUI |
| VIEWS-G247 | Use relative dates | P2 | full | ExplorerCore |
| VIEWS-G248 | Always open in this view (pinned folder view) | P2 | full | ExplorerStores |
| VIEWS-G249 | Use as Defaults / Restore to Defaults / Apply to Sub-folders | P1 | full | ExplorerCommands |
| VIEWS-G250 | Show Library Folder | P2 | full | ExplorerDialogsUI |
| VIEWS-G251 | Details icon size (small / large) | P2 | full | ExplorerBrowserUI |
| VIEWS-G252 | Calculate all sizes (per folder) | P2 | full | ExplorerDialogsUI |
| VIEWS-G253 | Scope matrix and resolution order | P1 | full | ExplorerCore |
| VIEW-080 | Show ▸ Navigation pane | → | cross-reference | — |
| VIEW-081 | Show ▸ Details pane | → | cross-reference | — |
| VIEW-082 | Show ▸ Preview pane | → | cross-reference | — |
| VIEW-083 | Show ▸ Item check boxes | P1 | full | ExplorerCommands |
| VIEW-084 | Show ▸ File name extensions | P0 | full | ExplorerCommands |
| VIEW-085 | Show ▸ Hidden items | P0 | full | ExplorerModel |
| VIEW-086 | Hide selected items | P1 | full | ExplorerCommands |
| VIEW-087 | Status bar contents | → | cross-reference | — |
| VIEW-090 | Open File Explorer to | → | cross-reference | — |
| VIEW-091 | Browse folders (same window / own window) | → | cross-reference | — |
| VIEW-092 | Click items as follows (single / double click) | P1 | full | ExplorerBrowserUI |
| VIEW-093 | Privacy: Show recently used files | → | cross-reference | — |
| VIEW-094 | Privacy: Show frequently used folders | → | cross-reference | — |
| VIEW-095 | Privacy: Show files from Office.com / account-based insights | → | cross-reference | — |
| VIEW-096 | Clear File Explorer history | → | cross-reference | — |
| VIEW-097 | Folder Options shell = Settings window | P0 | full | ExplorerDialogsUI |
| VIEW-100 | Always show icons, never thumbnails | P1 | full | ExplorerPreview |
| VIEW-101 | Always show menus | P2 | n/a | docs |
| VIEW-102 | Decrease space between items (compact view) | P1 | full | ExplorerDialogsUI |
| VIEW-103 | Display file icon on thumbnails | P2 | full | ExplorerDesign |
| VIEW-104 | Display file size information in folder tips | P2 | full | ExplorerBrowserUI |
| VIEW-105 | Display the full path in the title bar | → | cross-reference | — |
| VIEW-106 | Hidden files and folders (radio) | P0 | full | ExplorerDialogsUI |
| VIEW-107 | Hide empty drives | → | cross-reference | — |
| VIEW-108 | Hide extensions for known file types | P0 | full | ExplorerCore |
| VIEW-109 | Hide folder merge conflicts | → | cross-reference | — |
| VIEW-110 | Hide protected operating system files (Recommended) | P1 | full | ExplorerFileSystem |
| VIEW-111 | Launch folder windows in a separate process | → | cross-reference | — |
| VIEW-112 | Restore previous folder windows at logon | → | cross-reference | — |
| VIEW-113 | Show drive letters | P2 | partial | ExplorerSystem |
| VIEW-114 | Show compressed or encrypted files in color | P2 | partial | ExplorerDesign |
| VIEW-115 | Show pop-up description for items | P1 | full | ExplorerBrowserUI |
| VIEW-116 | Show preview handlers in preview pane | → | cross-reference | — |
| VIEW-117 | Show status bar | → | cross-reference | — |
| VIEW-118 | Show sync provider notifications | P2 | n/a | docs |
| VIEW-119 | Use check boxes to select items | P1 | full | ExplorerDialogsUI |
| VIEW-120 | Use Sharing Wizard (Recommended) | P2 | n/a | docs |
| VIEW-121 | When typing into list view | → | cross-reference | — |
| VIEW-122 | Navigation pane: Always show availability status | → | cross-reference | — |
| VIEW-123 | Navigation pane: Expand to open folder | → | cross-reference | — |
| VIEW-124 | Navigation pane: Show all folders | → | cross-reference | — |
| VIEW-125 | Navigation pane: Show libraries | → | cross-reference | — |
| VIEW-126 | Navigation pane: Show network | → | cross-reference | — |
| VIEW-127 | Navigation pane: Show This PC | → | cross-reference | — |
| VIEW-128 | Keep all legacy Advanced settings | P1 | full | ExplorerDialogsUI |
| VIEW-135 | Search tab: Don't use the index when searching in file folders for system files | → | cross-reference | — |
| VIEW-136 | Search tab: Include system directories | → | cross-reference | — |
| VIEW-137 | Search tab: Include compressed files (ZIP, CAB…) | → | cross-reference | — |
| VIEW-138 | Search tab: Always search file names and contents | → | cross-reference | — |
| VIEW-140 | Hidden items drawn semi-transparent | P0 | full | ExplorerDesign |
| VIEW-141 | Cut items drawn semi-transparent | P0 | full | ExplorerModel |
| VIEW-142 | Selection highlight (active / inactive) | P0 | full | ExplorerDesign |
| VIEW-143 | Hover highlight | P1 | full | ExplorerBrowserUI |
| VIEW-144 | Keyboard focus ring | P1 | full | ExplorerBrowserUI |
| VIEW-145 | Drop-target highlight | P1 | full | ExplorerBrowserUI |
| VIEW-146 | Dark mode, accent color, accessibility display options | P0 | full | ExplorerDesign |
| VIEW-150 | File type icons | P0 | full | ExplorerPreview |
| VIEW-151 | Image thumbnails | P0 | full | ExplorerPreview |
| VIEW-152 | Video thumbnails | P0 | full | ExplorerPreview |
| VIEW-153 | PDF and document thumbnails | P0 | full | ExplorerPreview |
| VIEW-154 | Other thumbnail formats | P1 | partial | ExplorerPreview |
| VIEW-155 | Folder thumbnails with contents preview | P1 | full | ExplorerPreview |
| VIEW-156 | Custom folder picture and folder icon | → | cross-reference | — |
| VIEW-157 | Thumbnail pipeline, cache and placeholders | P0 | full | ExplorerPreview |
| VIEW-158 | Thumbnails on network, removable and cloud locations | P1 | partial | ExplorerPreview |
| VIEW-159 | 3D model thumbnails (STL, 3MF) | P1 | full | ExplorerPreview |
| VIEW-160 | Alias and symbolic link arrow overlay | P0 | full | ExplorerPreview |
| VIEW-161 | Sync / availability status overlays and Status column | → | cross-reference | — |
| VIEW-162 | Shared overlay | → | cross-reference | — |
| VIEW-163 | Lock / encrypted / compressed overlays | P2 | partial | ExplorerDesign |
| VIEW-164 | Mac-specific badges (quarantine, broken link, tags) | P2 | full | ExplorerDesign |
| VIEW-165 | Overlay positions and priority | P1 | full | ExplorerDesign |
| VIEW-170 | File info tips | P1 | full | ExplorerBrowserUI |
| VIEW-171 | Folder info tips | P1 | full | ExplorerBrowserUI |
| VIEW-172 | Volume info tips | P2 | full | ExplorerBrowserUI |
| VIEW-173 | Truncated-name tooltip | P1 | full | ExplorerBrowserUI |
| VIEW-180 | Click / click on empty space | P0 | full | ExplorerBrowserUI |
| VIEW-181 | ⌘-click toggle | P0 | full | ExplorerBrowserUI |
| VIEW-182 | ⇧-click range, ⌘⇧-click additive range | P0 | full | ExplorerBrowserUI |
| VIEW-183 | Rubber-band (marquee) selection | P0 | full | ExplorerBrowserUI |
| VIEW-184 | Keyboard navigation per layout | P0 | full | ExplorerBrowserUI |
| VIEW-185 | ⇧+arrow range extension and anchor | P0 | full | ExplorerBrowserUI |
| VIEW-186 | Focus-only move (⌥+arrows) and ⌥Space | P1 | full | ExplorerBrowserUI |
| VIEW-187 | Type-ahead selection | P0 | full | ExplorerBrowserUI |
| VIEW-188 | Select All | P0 | full | ExplorerModel |
| VIEW-189 | Select None | P0 | full | ExplorerModel |
| VIEW-190 | Invert Selection | P1 | full | ExplorerModel |
| VIEW-191 | Check-box selection and header "select all" box | P1 | full | ExplorerBrowserUI |
| VIEW-192 | Secondary-click selection semantics | P0 | full | ExplorerBrowserUI |
| VIEW-193 | Selection persistence | P0 | full | ExplorerModel |
| VIEW-194 | Selection feedback (count, size, announcements) | P0 | full | ExplorerModel |
| VIEW-195 | Open the selection (double-click / Return) | P0 | full | ExplorerCommands |
| VIEW-200 | "This folder is empty." | P0 | full | ExplorerBrowserUI |
| VIEW-201 | "No items match your search." | P1 | full | ExplorerBrowserUI |
| VIEW-202 | "Working on it…" loading state | P1 | full | ExplorerModel |
| VIEW-203 | Refresh | P0 | full | ExplorerCommands |
| VIEW-204 | Automatic refresh on file system changes | P0 | full | ExplorerFileSystem |
| VIEW-205 | Large-folder performance and virtualization | P0 | full | ExplorerFileSystem |
| VIEW-206 | Inaccessible / unavailable folder states | P0 | full | ExplorerBrowserUI |
| VIEW-210 | Finder tags in views | P2 | full | ExplorerDesign |
| VIEW-211 | Optional Finder-style extras | P2 | partial | ExplorerBrowserUI |
| VIEW-212 | Use Finder's hidden-files / extensions preferences | P2 | full | ExplorerStores |
| VIEWS-G220 | Setting "Enable window preloading for faster launch times" | P1 | full | App |
| VIEWS-G221 | Prewarmed hidden window and warm caches | P1 | full | App |
| VIEWS-G222 | Launch and window-open time budgets | P0 | full | App |
| VIEWS-G260 | No-wake-up I/O policy | P0 | full | ExplorerSystem |
| VIEWS-G261 | Volume capacity cache and refresh triggers | P1 | full | ExplorerSystem |
| VIEWS-G262 | Lazy expansion on sleeping, slow or network volumes | P1 | full | ExplorerSystem |
| VIEWS-G263 | "Waking disk…" / slow-volume state | P1 | full | ExplorerModel |
| VIEWS-G264 | Automount and unreachable-server safety | P0 | full | ExplorerSystem |
| VIEWS-G265 | I/O audit test ("zero wake-ups") | P1 | full | ExplorerFileSystem |
| VIEWS-G270 | Volume performance classes | P1 | full | ExplorerSystem |
| VIEWS-G271 | Metadata tiers and loading policy | P0 | full | ExplorerFileSystem |
| VIEWS-G272 | Visible-rows-only loading, prefetch and cancellation | P0 | full | ExplorerModel |
| VIEWS-G273 | Defaults on network and slow volumes | P1 | full | ExplorerModel |
| VIEWS-G274 | Dataless (cloud) files are never materialized by view code | P0 | full | ExplorerFileSystem |
| VIEWS-G275 | `FileSystemAccess` layer and latency-injected tests | P1 | full | ExplorerFileSystem |
| VIEWS-G280 | Item model memory layout and per-item budget | P0 | full | ExplorerCore |
| VIEWS-G281 | Model budget across tabs, shared directory models | P0 | full | ExplorerModel |
| VIEWS-G282 | Thumbnail and icon caches with byte limits | P0 | full | ExplorerPreview |
| VIEWS-G283 | Release of off-screen tab views | P1 | full | ExplorerBrowserUI |
| VIEWS-G284 | Memory-pressure handling | P1 | full | ExplorerModel |
| VIEWS-G285 | Signpost instrumentation and performance HUD | P1 | full | ExplorerCore |
| VIEWS-G286 | Performance baselines and CI budget checks | P0 | full | App |


### 6.4 File operations, clipboard, drag and drop, rename, delete, new items, undo

Detailed specification: [`docs/plan/features/04-ops.md`](docs/plan/features/04-ops.md) · acceptance: `CHECK.md` §4

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| OPS-001 | Copy items to the clipboard | P0 | full | ExplorerModel |
| OPS-002 | Cut items (mark for move) | P0 | full | ExplorerModel |
| OPS-003 | Cut-state lifecycle | P0 | full | ExplorerModel |
| OPS-004 | Paste | P0 | full | ExplorerCommands |
| OPS-005 | Paste a copy into the same folder | P0 | full | ExplorerOperations |
| OPS-006 | Copy-name generation algorithm | P0 | full | ExplorerCore |
| OPS-007 | Paste or drop file promises | P1 | partial | ExplorerModel |
| OPS-008 | Paste as New File | P2 | full | ExplorerCommands |
| OPS-009 | Paste Alias (Windows "Paste shortcut") | P1 | full | ExplorerCommands |
| OPS-010 | Clipboard interoperability with Finder and other apps | P0 | partial | ExplorerModel |
| OPS-011 | Selection after paste, drop and create | P1 | full | ExplorerModel |
| OPS-012 | Pasteboard privacy compliance | P1 | full | ExplorerModel |
| OPS-013 | Copy/cut from search results and virtual views | P1 | full | ExplorerOperations |
| OPS-014 | Copy as Path | P0 | full | ExplorerCommands |
| OPS-015 | Copy address from the address bar | → | cross-reference | — |
| OPS-016 | Copy name and other path variants | P2 | full | ExplorerCommands |
| OPS-017 | Move To | P1 | full | ExplorerCommands |
| OPS-018 | Copy To | P1 | full | ExplorerCommands |
| OPS-019 | Recent destinations list | P2 | full | ExplorerStores |
| OPS-020 | Send To submenu | → | cross-reference | — |
| OPS-021 | Duplicate | P1 | full | ExplorerCommands |
| OPS-022 | Default drop effect | P0 | full | ExplorerModel |
| OPS-023 | Modifier keys while dragging | P0 | full | ExplorerModel |
| OPS-024 | Drop description label and cursor badges | P1 | partial | ExplorerDesign |
| OPS-025 | Drop menu (secondary-button drag) | P1 | partial | ExplorerDesign |
| OPS-026 | Drop onto folders and items in the content area | P0 | full | ExplorerBrowserUI |
| OPS-027 | Drop onto breadcrumb segments | → | cross-reference | — |
| OPS-028 | Drop onto navigation pane nodes, with auto-expand | → | cross-reference | — |
| OPS-029 | Drop onto tabs | → | cross-reference | — |
| OPS-030 | Drag onto another window / taskbar button | P2 | n/a | App |
| OPS-031 | Drop onto applications | P1 | full | ExplorerBrowserUI |
| OPS-032 | Drop onto archives | P2 | partial | ExplorerBrowserUI |
| OPS-033 | Drop onto Trash, volumes and special targets | P1 | full | ExplorerChromeUI |
| OPS-034 | Drag from MacExplorer to other apps | P0 | full | ExplorerBrowserUI |
| OPS-035 | Drag into MacExplorer from other apps | P1 | full | ExplorerModel |
| OPS-036 | Multi-item drag image with count badge | P1 | full | ExplorerBrowserUI |
| OPS-037 | Autoscroll, drag threshold and cancel | P1 | full | ExplorerBrowserUI |
| OPS-038 | Drags within the same folder | P1 | full | ExplorerModel |
| OPS-039 | Invalid drop targets | P0 | full | ExplorerModel |
| OPS-040 | Drag Tray (share while dragging) | → | cross-reference | — |
| OPS-041 | File Operations window: compact view | P0 | full | ExplorerDialogsUI |
| OPS-042 | File Operations window: More details | P1 | full | ExplorerDialogsUI |
| OPS-043 | Several concurrent operations | P0 | full | ExplorerOperations |
| OPS-044 | Pause, resume and cancel | P0 | full | ExplorerOperations |
| OPS-045 | Dock tile progress | P1 | full | ExplorerDialogsUI |
| OPS-046 | Discovery and pre-flight checks | P0 | full | ExplorerOperations |
| OPS-047 | Parallelism and queueing | P2 | full | ExplorerOperations |
| OPS-048 | Network interruption handling | P1 | partial | ExplorerOperations |
| OPS-049 | Sleep prevention and quit protection | P0 | full | App |
| OPS-050 | Completion notifications and sounds | P2 | full | ExplorerModel |
| OPS-051 | Progress visible to other apps | P2 | full | ExplorerOperations |
| OPS-052 | Dialog theming | P1 | full | ExplorerDialogsUI |
| OPS-053 | Move and copy mechanics | P0 | full | ExplorerOperations |
| OPS-054 | Metadata preservation | P0 | full | ExplorerOperations |
| OPS-055 | Encryption loss warning | P2 | n/a | ExplorerOperations |
| OPS-056 | Links, packages, hard links, sparse and special files | P1 | full | ExplorerOperations |
| OPS-057 | Long path and long name handling | P1 | full | ExplorerOperations |
| OPS-058 | Cloud placeholder (dataless) files | P1 | partial | ExplorerOperations |
| OPS-G005 | Temp-then-rename publishing | P0 | full | ExplorerOperations |
| OPS-G006 | Rename capabilities per volume (FAT32 swap trap) | P0 | full | ExplorerOperations |
| OPS-G007 | Replace without data loss on every file system | P0 | full | ExplorerOperations |
| OPS-G008 | Durability barriers | P0 | full | ExplorerOperations |
| OPS-G009 | Operation journal | P0 | full | ExplorerOperations |
| OPS-G010 | Recovery at relaunch | P0 | full | ExplorerOperations |
| OPS-G011 | Temp and backup naming and hygiene | P1 | full | ExplorerOperations |
| OPS-G012 | Resume interrupted copies | P2 | partial | ExplorerOperations |
| OPS-G013 | Finder busy and in-progress markers | P2 | full | ExplorerFileSystem |
| OPS-G014 | Detect a source that changed while being copied | P1 | full | ExplorerOperations |
| OPS-G015 | "File Changed While Copying" dialog and policy | P1 | full | ExplorerDialogsUI |
| OPS-G016 | Busy items: downloads and files being written | P1 | full | ExplorerOperations |
| OPS-G017 | Consistency warnings for open databases and libraries | P2 | partial | ExplorerOperations |
| OPS-G018 | Raise the soft descriptor limit at launch | P0 | full | App |
| OPS-G019 | Central descriptor budget | P0 | full | ExplorerCore |
| OPS-G020 | Bounded descriptors in the copy engine | P1 | full | ExplorerOperations |
| OPS-G021 | EMFILE and ENFILE handling | P0 | full | ExplorerOperations |
| OPS-G022 | Descriptor stress test | P0 | full | App |
| OPS-059 | "Replace or Skip Files" dialog | P0 | full | ExplorerDialogsUI |
| OPS-060 | "File Conflicts" detailed dialog | P0 | full | ExplorerDialogsUI |
| OPS-061 | Keep both naming | P0 | full | ExplorerCore |
| OPS-062 | Folder merge and "Confirm Folder Replace" | P0 | full | ExplorerOperations |
| OPS-063 | File/folder type collision | P1 | full | ExplorerOperations |
| OPS-064 | Same source and destination; destination inside source | P0 | full | ExplorerOperations |
| OPS-065 | Error dialog framework | P0 | full | ExplorerDialogsUI |
| OPS-066 | Access denied and administrator elevation | P1 | partial | ExplorerOperations |
| OPS-067 | File in use | P2 | partial | ExplorerOperations |
| OPS-068 | Path or name too long | P1 | full | ExplorerOperations |
| OPS-069 | Destination full; file too large for the file system | P0 | full | ExplorerOperations |
| OPS-070 | Source item missing | P0 | full | ExplorerOperations |
| OPS-071 | Read-only or write-protected destination | P1 | full | ExplorerOperations |
| OPS-072 | Privacy (TCC) denials | P0 | full | ExplorerOperations |
| OPS-073 | Names invalid on the destination file system | P1 | full | ExplorerCore |
| OPS-074 | Unexpected errors | P0 | full | ExplorerDialogsUI |
| OPS-G029 | Classification of read, write and device errors | P0 | full | ExplorerOperations |
| OPS-G030 | "Can't read from the source file or disk" | P0 | full | ExplorerDialogsUI |
| OPS-G031 | "The file or directory is corrupted and unreadable" | P1 | full | ExplorerDialogsUI |
| OPS-G032 | Device removed or not ready during an operation | P0 | full | ExplorerOperations |
| OPS-G033 | Smaller-block retries, rescue copy, escalation | P1 | full | ExplorerOperations |
| OPS-G034 | End-of-operation summary of skipped and failed items | P1 | full | ExplorerDialogsUI |
| OPS-G023 | Cloud provider detection for operations | P1 | full | ExplorerSystem |
| OPS-G024 | Offline writes are "waiting to upload", not errors | P1 | full | ExplorerModel |
| OPS-G025 | Post-copy upload monitoring and deferred errors | P1 | partial | ExplorerSystem |
| OPS-G026 | Provider error catalogue | P1 | partial | ExplorerOperations |
| OPS-G027 | Names, sizes and items that providers reject or exclude | P2 | partial | ExplorerCore |
| OPS-G028 | Provider-side renames and conflict copies | P2 | partial | ExplorerModel |
| OPS-075 | Move to Trash | P0 | full | ExplorerOperations |
| OPS-076 | Delete Permanently | P0 | full | ExplorerOperations |
| OPS-077 | "Display delete confirmation dialog" setting | P1 | full | ExplorerCommands |
| OPS-078 | Items that can't be moved to the Trash | P0 | full | ExplorerOperations |
| OPS-079 | Recycle Bin settings per volume | → | cross-reference | — |
| OPS-080 | Delete progress and discovery | P1 | full | ExplorerOperations |
| OPS-081 | Deleting locked, protected or hidden items | P1 | full | ExplorerOperations |
| OPS-082 | Delete feedback sound | P2 | full | ExplorerModel |
| OPS-083 | Start rename | P0 | full | ExplorerBrowserUI |
| OPS-084 | Initial text selection | P0 | full | ExplorerBrowserUI |
| OPS-085 | Commit, cancel, Tab to next item | P0 | full | ExplorerBrowserUI |
| OPS-086 | Invalid characters | P0 | full | ExplorerDesign |
| OPS-087 | Name normalisation rules | P1 | full | ExplorerCore |
| OPS-088 | Extension change warning | P0 | full | ExplorerModel |
| OPS-089 | Name conflict on rename | P1 | full | ExplorerModel |
| OPS-090 | Case-only rename | P1 | full | ExplorerOperations |
| OPS-091 | Rename several items at once | P1 | full | ExplorerModel |
| OPS-092 | Rename with hidden extensions | P1 | full | ExplorerModel |
| OPS-093 | Names beginning with a dot | P1 | full | ExplorerModel |
| OPS-094 | Batch Rename dialog | P2 | full | ExplorerDialogsUI |
| OPS-G001 | Name and path fields never change what the user types | P0 | full | ExplorerDesign |
| OPS-G002 | Paste, drop and dictation into name fields | P1 | full | ExplorerDesign |
| OPS-G003 | Text-service menus and the Tab key in name fields | P1 | full | ExplorerDesign |
| OPS-G004 | Verbatim-input tests | P0 | full | ExplorerDesign |
| OPS-095 | New Folder | P0 | full | ExplorerCommands |
| OPS-096 | New item submenu (templates) | P1 | partial | ExplorerOperations |
| OPS-097 | Template default names | P1 | full | ExplorerOperations |
| OPS-098 | User-defined templates | P2 | full | ExplorerOperations |
| OPS-099 | New in the navigation pane and background menus | P1 | full | ExplorerChromeUI |
| OPS-100 | New Folder with Selection | P2 | full | ExplorerCommands |
| OPS-101 | Create Alias | P1 | full | ExplorerOperations |
| OPS-102 | New Alias wizard | P1 | full | ExplorerDialogsUI |
| OPS-103 | Internet shortcuts | P2 | partial | ExplorerOperations |
| OPS-104 | Symbolic and hard links | P2 | full | ExplorerOperations |
| OPS-105 | Alias name edge cases | P2 | full | ExplorerCore |
| OPS-106 | Undo | P0 | full | ExplorerModel |
| OPS-107 | Redo | P0 | full | ExplorerModel |
| OPS-108 | Undo action names | P1 | full | ExplorerModel |
| OPS-109 | Undo semantics per operation | P0 | full | ExplorerOperations |
| OPS-110 | Undo validation and confirmations | P1 | full | ExplorerOperations |
| OPS-111 | Undo history scope and depth | P1 | full | ExplorerModel |
| OPS-112 | Select all | → | cross-reference | — |
| OPS-113 | Select none | → | cross-reference | — |
| OPS-114 | Invert selection | → | cross-reference | — |
| OPS-115 | Item check boxes | → | cross-reference | — |
| OPS-116 | Keyboard selection model | → | cross-reference | — |
| OPS-117 | Hidden and system files in operations | P1 | full | ExplorerOperations |
| OPS-118 | POSIX read-only vs Locked | P1 | full | ExplorerOperations |
| OPS-119 | Packages and bundles as single items | P0 | full | ExplorerOperations |
| OPS-120 | Quarantine survives copies | P1 | full | ExplorerOperations |
| OPS-121 | Operations on removable, network, device and archive locations | P2 | partial | ExplorerOperations |
| OPS-122 | Command bar placement of file commands | → | cross-reference | — |
| OPS-123 | Context-menu placement of file commands | → | cross-reference | — |
| OPS-124 | Menu bar Edit menu | → | cross-reference | — |
| OPS-G035 | String Catalog architecture | P0 | full | ExplorerCore |
| OPS-G036 | Terminology glossary | P0 | full | ExplorerCore |
| OPS-G037 | German and English style rules | P0 | full | ExplorerCore |
| OPS-G038 | Message catalogue for the OPS area | P0 | full | ExplorerDialogsUI |
| OPS-G039 | Inconsistencies across the research files | P1 | full | ExplorerCore |
| OPS-G040 | String-coverage and localization tests | P0 | full | ExplorerCore |
| OPS-G041 | Verification procedure for unverified strings | P1 | full | ExplorerCore |


### 6.5 Navigation pane, Home, Gallery, details pane, preview pane, status bar, Properties

Detailed specification: [`docs/plan/features/05-panes.md`](docs/plan/features/05-panes.md) · acceptance: `CHECK.md` §5

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| PANE-001 | Navigation pane container | P0 | full | ExplorerChromeUI |
| PANE-002 | Root node order, grouping and separators | P0 | full | ExplorerModel |
| PANE-003 | Home node | P0 | full | ExplorerModel |
| PANE-004 | Gallery node | P1 | full | ExplorerModel |
| PANE-005 | Cloud provider nodes | → | cross-reference | — |
| PANE-006 | Pinned Quick access folders | P0 | full | ExplorerStores |
| PANE-007 | This Mac node with volumes | P0 | full | ExplorerSystem |
| PANE-008 | Removable drives as root nodes | P0 | full | ExplorerModel |
| PANE-009 | Network node | P1 | full | ExplorerSystem |
| PANE-010 | Linux node (WSL) | P2 | n/a | ExplorerModel |
| PANE-011 | Libraries node | P2 | full | ExplorerStores |
| PANE-012 | Trash node | P1 | full | ExplorerFileSystem |
| PANE-013 | "Show all folders" mode | P2 | full | ExplorerModel |
| PANE-014 | Connected devices node (phones, cameras) | P2 | partial | ExplorerSystem |
| PANE-015 | Windows 10 layout (Quick access node) | P2 | full | ExplorerModel |
| PANE-016 | Node icons, overlays and availability status | P1 | full | ExplorerChromeUI |
| PANE-017 | Showing and hiding root nodes | P1 | full | ExplorerModel |
| PANE-018 | Lazy tree expansion, folders only | P0 | full | ExplorerModel |
| PANE-019 | Hover-fading disclosure triangles | P2 | full | ExplorerChromeUI |
| PANE-020 | Expand to open folder | P1 | full | ExplorerModel |
| PANE-021 | Expand to current folder (one-shot) | P1 | full | ExplorerCommands |
| PANE-022 | Keyboard navigation in the tree | P0 | full | ExplorerChromeUI |
| PANE-023 | Keypad and recursive expand/collapse | P2 | full | ExplorerChromeUI |
| PANE-024 | Open in new tab / new window from the tree | P0 | full | ExplorerChromeUI |
| PANE-025 | Rename, delete, new folder and clipboard on nodes | P0 | full | ExplorerCommands |
| PANE-026 | Drag and drop onto tree nodes | P0 | full | ExplorerChromeUI |
| PANE-027 | Spring-loaded expansion while dragging | P1 | full | ExplorerChromeUI |
| PANE-028 | Pin by drag and reorder pins | P1 | full | ExplorerChromeUI |
| PANE-029 | Context menu: folder node | P0 | full | ExplorerCore |
| PANE-030 | Context menu: pinned folder node | P1 | full | ExplorerCore |
| PANE-031 | Context menu: volume node | P1 | partial | ExplorerCore |
| PANE-032 | Context menu: This Mac node | P1 | partial | ExplorerCore |
| PANE-033 | Context menu: Network node and hosts | P2 | partial | ExplorerCore |
| PANE-034 | Context menu: Trash node | P1 | full | ExplorerCore |
| PANE-035 | Context menu: Home, Gallery and cloud nodes | P2 | partial | ExplorerCore |
| PANE-036 | Context menu: empty pane area | P1 | full | ExplorerCore |
| PANE-037 | Live updates of the tree | P0 | full | ExplorerModel |
| PANE-038 | Focus, accessibility and tooltips of the tree | P1 | full | ExplorerChromeUI |
| PANE-039 | Tree nodes as drag sources | P1 | full | ExplorerChromeUI |
| PANE-040 | Home page layout and collapsible sections | P0 | full | ExplorerBrowserUI |
| PANE-041 | Quick access section (folder tiles) | P0 | full | ExplorerBrowserUI |
| PANE-042 | Frequent folders | P0 | full | ExplorerStores |
| PANE-043 | Pin to / Unpin from Quick Access everywhere | P0 | full | ExplorerCommands |
| PANE-044 | Remove from Quick Access (frequent folders) | P1 | full | ExplorerStores |
| PANE-045 | Favorites section | P1 | full | ExplorerStores |
| PANE-046 | Recent section | P0 | full | ExplorerStores |
| PANE-047 | Remove from Recent | P1 | full | ExplorerStores |
| PANE-048 | Recommended section | P2 | partial | ExplorerModel |
| PANE-049 | Shared section and activity (iCloud) | P2 | partial | ExplorerModel |
| PANE-050 | Privacy settings for Home | P1 | full | ExplorerModel |
| PANE-051 | Clear File Explorer history | → | cross-reference | — |
| PANE-052 | Home search scope | → | cross-reference | — |
| PANE-053 | Home item actions | P0 | full | ExplorerBrowserUI |
| PANE-054 | Home view options and sorting | P2 | full | ExplorerBrowserUI |
| PANE-055 | AI assistance on Home and Details | → | cross-reference | — |
| PANE-056 | Landing page (Open File Explorer to) | → | cross-reference | — |
| PANE-057 | Gallery view (photo timeline) | P1 | full | ExplorerBrowserUI |
| PANE-058 | Gallery collection and Collection filter | P1 | full | ExplorerModel |
| PANE-059 | Manage Collection sheet | P1 | full | ExplorerDialogsUI |
| PANE-060 | Timeline scrubber | P1 | full | ExplorerBrowserUI |
| PANE-061 | Thumbnail size in Gallery | P1 | full | ExplorerBrowserUI |
| PANE-062 | Gallery ordering by date taken | P1 | full | ExplorerModel |
| PANE-063 | Videos in Gallery | P2 | full | ExplorerBrowserUI |
| PANE-064 | Add Phone Photos | P2 | partial | ExplorerDialogsUI |
| PANE-065 | Gallery commands and context menu | P1 | full | ExplorerCore |
| PANE-066 | Gallery live updates, cloud files, performance | P1 | full | ExplorerModel |
| PANE-067 | Opening Gallery items | P1 | full | ExplorerBrowserUI |
| PANE-068 | Gallery in system file dialogs | P2 | n/a | ExplorerBrowserUI |
| PANE-069 | Details pane toggle, placement, exclusivity | P0 | full | ExplorerChromeUI |
| PANE-070 | Details pane header and actions | P0 | partial | ExplorerChromeUI |
| PANE-071 | Details pane properties | P0 | full | ExplorerChromeUI |
| PANE-072 | Details pane Activity section | P2 | partial | ExplorerChromeUI |
| PANE-073 | Details pane Related section | P2 | partial | ExplorerChromeUI |
| PANE-074 | Details pane share status and Share button | P1 | partial | ExplorerChromeUI |
| PANE-075 | Details pane editable properties | P1 | full | ExplorerOperations |
| PANE-076 | Details pane multiple selection and batch edit | P1 | full | ExplorerChromeUI |
| PANE-077 | Details pane: folder or nothing selected | P1 | full | ExplorerChromeUI |
| PANE-078 | Details pane: volume selected | P1 | full | ExplorerChromeUI |
| PANE-079 | Details pane: Trash items, network hosts | P2 | full | ExplorerChromeUI |
| PANE-080 | Details pane thumbnails of cloud-only files | P1 | full | ExplorerPreview |
| PANE-081 | Preview pane toggle, placement, state | P0 | full | ExplorerChromeUI |
| PANE-082 | Image preview | P0 | full | ExplorerPreview |
| PANE-083 | Text and source code preview | P0 | full | ExplorerPreview |
| PANE-084 | PDF preview | P0 | full | ExplorerPreview |
| PANE-085 | Office and iWork preview | P0 | full | ExplorerPreview |
| PANE-086 | HTML, MHT and web archive preview | P1 | full | ExplorerPreview |
| PANE-087 | Video and audio preview | P0 | full | ExplorerPreview |
| PANE-088 | Font preview | P1 | full | ExplorerPreview |
| PANE-089 | Email preview (.eml, .emlx, .msg) | P2 | partial | ExplorerPreview |
| PANE-090 | Alias, symlink and internet shortcut preview | P1 | partial | ExplorerPreview |
| PANE-091 | Markdown, SVG, JSON, XML, CSV preview | P1 | full | ExplorerPreview |
| PANE-092 | 3D model preview | P2 | full | ExplorerPreview |
| PANE-093 | Archive contents preview | P2 | full | ExplorerPreview |
| PANE-094 | Preview states and messages | P0 | full | ExplorerPreview |
| PANE-095 | Preview security for downloaded files | P0 | full | ExplorerPreview |
| PANE-096 | "Show preview handlers" option | P2 | full | ExplorerPreview |
| PANE-097 | Preview of folders and multiple items | P2 | full | ExplorerPreview |
| PANE-098 | Interaction inside the preview | P1 | full | ExplorerPreview |
| PANE-099 | Preview performance, cancellation, no locking | P0 | full | ExplorerPreview |
| PANE-100 | Status bar visibility | P0 | full | ExplorerChromeUI |
| PANE-101 | Item count | P0 | full | ExplorerChromeUI |
| PANE-102 | Selection count and size | P0 | full | ExplorerChromeUI |
| PANE-103 | View buttons in the status bar | P1 | full | ExplorerChromeUI |
| PANE-104 | Status bar extras (free space, activity, slider) | P2 | full | ExplorerChromeUI |
| PANE-105 | Pop-up info tips | → | cross-reference | — |
| PANE-106 | Opening Properties | P0 | full | ExplorerCommands |
| PANE-107 | Properties window framework | P0 | full | ExplorerDialogsUI |
| PANE-108 | Renaming from the General tab | P0 | full | ExplorerDialogsUI |
| PANE-109 | Type of file and icon | P0 | full | ExplorerDialogsUI |
| PANE-110 | Opens with and Change… | P0 | full | ExplorerDialogsUI |
| PANE-111 | Location | P0 | full | ExplorerDialogsUI |
| PANE-112 | Size and Size on disk | P0 | full | ExplorerDialogsUI |
| PANE-113 | Created, Modified, Accessed | P0 | full | ExplorerDialogsUI |
| PANE-114 | Attributes Read-only and Hidden | P0 | full | ExplorerDialogsUI |
| PANE-115 | Advanced Attributes: archive and index | P2 | partial | ExplorerDialogsUI |
| PANE-116 | Advanced Attributes: compress contents | P2 | partial | ExplorerOperations |
| PANE-117 | Advanced Attributes: encrypt contents (EFS) | P2 | n/a | ExplorerDialogsUI |
| PANE-118 | Security: Unblock (quarantine) | P1 | full | ExplorerDialogsUI |
| PANE-119 | Mac General extras (Get Info parity) | P1 | full | ExplorerDialogsUI |
| PANE-120 | Security tab (basic view) | P1 | full | ExplorerDialogsUI |
| PANE-121 | Edit permissions | P1 | full | ExplorerDialogsUI |
| PANE-122 | Advanced Security: owner | P2 | full | ExplorerOperations |
| PANE-123 | Advanced Security: entries and inheritance | P2 | full | ExplorerDialogsUI |
| PANE-124 | Advanced Security: Effective Access | P2 | partial | ExplorerDialogsUI |
| PANE-125 | Advanced Security: Auditing | P2 | n/a | ExplorerDialogsUI |
| PANE-126 | Access-denied flows and elevation | → | cross-reference | — |
| PANE-127 | Details tab property list | P1 | full | ExplorerDialogsUI |
| PANE-128 | Editing in the Details tab | P1 | full | ExplorerDialogsUI |
| PANE-129 | Remove Properties and Personal Information | P2 | full | ExplorerOperations |
| PANE-130 | Previous Versions tab | P2 | partial | ExplorerDialogsUI |
| PANE-131 | Restore Previous Versions command | P2 | partial | ExplorerCommands |
| PANE-132 | Digital Signatures (Signature tab) | P2 | full | ExplorerDialogsUI |
| PANE-133 | Compatibility tab | P2 | n/a | ExplorerDialogsUI |
| PANE-134 | Custom tab (Office custom properties) | P2 | partial | ExplorerDialogsUI |
| PANE-135 | Folder General tab (Contains, live) | P0 | full | ExplorerFileSystem |
| PANE-136 | Confirm Attribute Changes | P1 | full | ExplorerOperations |
| PANE-137 | Sharing tab (network sharing) | P2 | partial | ExplorerDialogsUI |
| PANE-138 | Customize: Optimize this folder for | P1 | full | ExplorerDialogsUI |
| PANE-139 | Customize: folder picture | P2 | full | ExplorerDialogsUI |
| PANE-140 | Customize: folder icon | P1 | full | ExplorerDialogsUI |
| PANE-141 | Location tab of known folders | P2 | n/a | ExplorerDialogsUI |
| PANE-142 | Multiple-item Properties (General) | P0 | full | ExplorerDialogsUI |
| PANE-143 | Multiple-item Details tab | P1 | full | ExplorerDialogsUI |
| PANE-144 | Volume General tab | P0 | full | ExplorerDialogsUI |
| PANE-145 | Volume cleanup and storage details | P2 | partial | ExplorerDialogsUI |
| PANE-146 | Volume compression and indexing | P2 | partial | ExplorerDialogsUI |
| PANE-147 | Tools: error checking | → | cross-reference | — |
| PANE-148 | Tools: optimize and defragment | P2 | n/a | ExplorerDialogsUI |
| PANE-149 | Hardware tab | → | cross-reference | — |
| PANE-150 | Quota tab | P2 | n/a | ExplorerDialogsUI |
| PANE-151 | ReadyBoost tab | P2 | n/a | ExplorerDialogsUI |
| PANE-152 | Volume Sharing, Security, Previous Versions, Customize | P2 | partial | ExplorerDialogsUI |
| PANE-153 | Network volume properties | P2 | full | ExplorerSystem |
| PANE-154 | Alias tab (shortcut properties) | P1 | partial | ExplorerDialogsUI |
| PANE-155 | Open File Location / Show Original | → | cross-reference | — |
| PANE-156 | Change icon of an alias | P2 | full | ExplorerDialogsUI |
| PANE-157 | Run as administrator (shortcut) | P2 | n/a | ExplorerDialogsUI |
| PANE-158 | Internet shortcut Link tab | P2 | full | ExplorerDialogsUI |
| PANE-159 | Broken shortcut handling | → | cross-reference | — |
| PANE-160 | Recycle Bin Properties | → | cross-reference | — |
| PANE-161 | Trash item Properties | P1 | full | ExplorerDialogsUI |
| PANE-162 | This Mac Properties | P2 | full | ExplorerDialogsUI |
| PANE-163 | Network Properties | P2 | full | ExplorerCommands |
| PANE-164 | Library Properties | P2 | full | ExplorerDialogsUI |
| PANE-165 | Localization of pane strings and formats | P0 | full | all |
| PANE-166 | TCC onboarding for panes | → | cross-reference | — |
| PANE-167 | Accessibility of panes and dialogs | P1 | full | all |
| PANE-168 | Terminology (Windows vs Mac wording) | P1 | full | ExplorerCore |
| PANE-169 | Order and folding of the sections | P1 | full | ExplorerModel |


### 6.6 Search and filtering

Detailed specification: [`docs/plan/features/06-search.md`](docs/plan/features/06-search.md) · acceptance: `CHECK.md` §6

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| SRCH-001 | Search box in the navigation bar | P0 | full | ExplorerChromeUI |
| SRCH-002 | Focus the search box | P0 | full | ExplorerCommands |
| SRCH-003 | Typing behaviour: live results and Enter | P0 | full | ExplorerChromeUI |
| SRCH-004 | Clear button and Esc sequence | P0 | full | ExplorerChromeUI |
| SRCH-005 | Keyboard navigation between box, drop-down and list | P1 | full | ExplorerChromeUI |
| SRCH-006 | When typing into list view | → | cross-reference | — |
| SRCH-007 | Per-tab search and history entry | P0 | full | ExplorerModel |
| SRCH-008 | Coloured recognised keywords | P2 | full | ExplorerChromeUI |
| SRCH-009 | Text editing in the search box | P0 | full | ExplorerChromeUI |
| SRCH-010 | Default scope: current folder and subfolders | P0 | full | ExplorerSearch |
| SRCH-011 | Current folder only | P1 | full | ExplorerSearch |
| SRCH-012 | This Mac (This PC) | P0 | full | ExplorerSearch |
| SRCH-013 | Search Again In | P1 | full | ExplorerChromeUI |
| SRCH-014 | Home search | P1 | partial | ExplorerModel |
| SRCH-015 | Library search | P2 | full | ExplorerSearch |
| SRCH-016 | Network locations | P1 | partial | ExplorerSearch |
| SRCH-017 | Search inside archives | P1 | full | ExplorerSearch |
| SRCH-018 | Search in Trash, Recent and Gallery | P2 | partial | ExplorerModel |
| SRCH-019 | Search in system file dialogs | P2 | n/a | App |
| SEARCH-G001 | "When performing a search" setting (default search scope) | P1 | full | ExplorerCore |
| SEARCH-G002 | "Use the Previous Search Scope" semantics | P1 | full | ExplorerModel |
| SEARCH-G003 | Effective initial scope per location kind | P1 | full | ExplorerCore |
| SEARCH-G004 | Find menu items that reflect the default scope | P2 | full | ExplorerCommands |
| SEARCH-G005 | "Shared" scope (connected server volumes) | P2 | partial | ExplorerSearch |
| SEARCH-G006 | Finder's preference, onboarding choice and managed configuration | P2 | full | ExplorerStores |
| SRCH-099 | Indexed vs crawled dispatch and result merging | P0 | full | ExplorerSearch |
| SRCH-020 | Incremental results and progress | P0 | full | ExplorerSearch |
| SRCH-021 | Empty result state | P0 | full | ExplorerBrowserUI |
| SRCH-022 | Non-indexed location notice | P1 | partial | ExplorerBrowserUI |
| SRCH-023 | Result columns and the Folder column | P0 | full | ExplorerBrowserUI |
| SRCH-024 | Hit highlighting | P1 | partial | ExplorerBrowserUI |
| SRCH-025 | Relevance order and Search ranking | P1 | full | ExplorerSearch |
| SRCH-026 | Open File Location | P0 | full | ExplorerCommands |
| SRCH-027 | File operations on results | P0 | full | ExplorerCommands |
| SRCH-028 | Refresh and live updating | P1 | full | ExplorerModel |
| SRCH-029 | Status bar count | P1 | full | ExplorerChromeUI |
| SRCH-030 | Close Search | P0 | full | ExplorerModel |
| SRCH-031 | Hidden and system items in results | P0 | full | ExplorerSearch |
| SRCH-032 | Inaccessible folders and permission errors | P0 | full | ExplorerSearch |
| SRCH-033 | Traversal rules, cancellation and performance | P0 | full | ExplorerSearch |
| SRCH-107 | Refining a search (search within results) | P1 | full | ExplorerModel |
| SRCH-108 | Results in every layout and pane | P0 | full | ExplorerBrowserUI |
| SRCH-109 | Search in a new tab | P2 | full | ExplorerCommands |
| SRCH-034 | Plain-term matching (name, properties, contents) | P0 | full | ExplorerCore |
| SRCH-035 | Multiple terms (implicit AND) | P0 | full | ExplorerCore |
| SRCH-036 | Wildcards `*` and `?` | P0 | full | ExplorerCore |
| SRCH-037 | Quoted phrases | P0 | partial | ExplorerCore |
| SRCH-038 | Fuzzy name matching | P2 | partial | ExplorerCore |
| SRCH-039 | Windows 7 search options (partial matches, natural language, subfolders) | P2 | full | ExplorerDialogsUI |
| SRCH-040 | AQS grammar, Boolean operators and precedence | P0 | full | ExplorerCore |
| SRCH-041 | Property restrictions `prop:value` and value groups | P0 | full | ExplorerCore |
| SRCH-042 | Comparison and range operators | P0 | full | ExplorerCore |
| SRCH-043 | String operators | P2 | full | ExplorerCore |
| SRCH-044 | Empty value `[]` | P2 | full | ExplorerCore |
| SRCH-045 | Negation `NOT` and `-term` | P1 | full | ExplorerCore |
| SRCH-046 | Canonical and raw property names | P2 | full | ExplorerCore |
| SRCH-047 | Localised keywords | P1 | full | ExplorerCore |
| SRCH-048 | `store:` keyword | P2 | partial | ExplorerCore |
| SRCH-049 | `name:` / `filename:` / `file:` | P0 | full | ExplorerSearch |
| SRCH-050 | `ext:` / `fileext:` and `type:` | P0 | full | ExplorerSearch |
| SRCH-051 | `kind:` and all kind values | P0 | partial | ExplorerCore |
| SRCH-052 | `size:` buckets, units and comparisons | P0 | full | ExplorerCore |
| SRCH-053 | Date properties | P0 | partial | ExplorerSearch |
| SRCH-054 | Relative date keywords | P0 | full | ExplorerCore |
| SRCH-055 | Absolute dates, ranges and ISO 8601 | P0 | full | ExplorerCore |
| SRCH-056 | `author:` / `authors:` / `by:` | P1 | full | ExplorerSearch |
| SRCH-057 | `tags:` / `tag:` / `keywords:` | P1 | full | ExplorerSearch |
| SRCH-058 | `rating:` | P2 | partial | ExplorerSearch |
| SRCH-059 | `content:` / `contents:` | P1 | partial | ExplorerSearch |
| SRCH-060 | Document and general properties | P2 | partial | ExplorerSearch |
| SRCH-061 | Media properties (music, pictures, video) | P2 | full | ExplorerSearch |
| SRCH-062 | Mail, contact and Boolean properties | P2 | partial | ExplorerSearch |
| SRCH-063 | `folder:` / `under:` / `path:` / `in:` / `foldername:` | P1 | full | ExplorerSearch |
| SRCH-064 | Filter suggestions while typing | P2 | full | ExplorerChromeUI |
| SRCH-065 | Natural language search | P2 | partial | ExplorerSearch |
| SRCH-066 | File Contents option | P1 | full | ExplorerSearch |
| SRCH-067 | System Files option | P1 | full | ExplorerSearch |
| SRCH-068 | Zipped (Compressed) Folders option | P1 | full | ExplorerSearch |
| SRCH-069 | Change Indexed Locations | P1 | partial | ExplorerCommands |
| SRCH-070 | Don't use the index when searching folders | P1 | full | ExplorerSearch |
| SRCH-071 | Settings ▸ Search (Folder Options ▸ Search) and Restore Defaults | P1 | full | ExplorerDialogsUI |
| SRCH-072 | Content search engine for non-indexed locations (IFilter equivalent) | P1 | partial | ExplorerSearch |
| SRCH-073 | Search scope bar (Windows 10 Search Tools tab) | P1 | full | ExplorerChromeUI |
| SRCH-074 | Location group | P1 | full | ExplorerChromeUI |
| SRCH-075 | Refine ▸ Date Modified | P1 | full | ExplorerCommands |
| SRCH-076 | Refine ▸ Kind | P1 | full | ExplorerCommands |
| SRCH-077 | Refine ▸ Size | P1 | full | ExplorerCommands |
| SRCH-078 | Refine ▸ Other Properties | P2 | full | ExplorerCommands |
| SRCH-079 | Recent Searches menu | P1 | full | ExplorerCommands |
| SRCH-080 | Advanced Options menu | P1 | full | ExplorerCommands |
| SRCH-081 | Save Search and Open File Location buttons | P1 | full | ExplorerChromeUI |
| SRCH-082 | Search Options menu (Windows 11) | P1 | full | ExplorerCommands |
| SRCH-083 | Command bar while searching (Close Search and See more) | P1 | full | ExplorerChromeUI |
| SRCH-084 | Recent searches drop-down | P1 | full | ExplorerStores |
| SRCH-085 | Remove one history entry | P2 | full | ExplorerChromeUI |
| SRCH-086 | Clear Search History | P1 | full | ExplorerCommands |
| SRCH-087 | Turn off search history | P2 | full | ExplorerStores |
| SRCH-088 | File suggestions while typing | P1 | full | ExplorerSearch |
| SRCH-089 | Save Search | P1 | full | ExplorerStores |
| SRCH-090 | Opening and pinning saved searches | P1 | full | ExplorerModel |
| SRCH-091 | .search-ms import and Finder Smart Folder interoperability | P2 | partial | ExplorerStores |
| SRCH-092 | Search URLs and search-ms: URIs | P2 | full | ExplorerCore |
| SRCH-093 | External entry points (Services, Shortcuts, global hotkey) | P2 | full | App |
| SRCH-094 | Search connectors and federated search (OpenSearch) | P2 | partial | ExplorerSearch |
| SRCH-095 | Column header filter drop-down | → | cross-reference | — |
| SRCH-096 | Date column filter with calendar and relative groups | → | cross-reference | — |
| SRCH-097 | Filter indicators, breadcrumb and reset | → | cross-reference | — |
| SRCH-098 | Stack by (Windows Vista/7) | P2 | n/a | ExplorerCore |
| SRCH-100 | Index status display | P2 | partial | ExplorerSearch |
| SRCH-101 | Classic vs Enhanced indexing ("Find my files") | P2 | partial | ExplorerSearch |
| SRCH-102 | Excluded folders / Add to index | P2 | partial | ExplorerCommands |
| SRCH-103 | Advanced indexing options (rebuild, diacritics) | P2 | partial | ExplorerSearch |
| SRCH-104 | Automatically add relevant locations (2026) | P2 | partial | ExplorerSearch |
| SRCH-105 | Background indexing resource behaviour | P2 | partial | ExplorerSearch |
| SRCH-106 | MacExplorer name index for locations Spotlight doesn't index | P2 | full | ExplorerSearch |
| SEARCH-G007 | Tag view: live tag query across This Mac | P1 | full | ExplorerSearch |
| SEARCH-G008 | Tag view result presentation | P1 | full | ExplorerBrowserUI |
| SEARCH-G009 | Commands, drag and drop, and tag edits inside a tag view | P1 | full | ExplorerCommands |
| SEARCH-G010 | Refining a tag view (searching within a tag) | P1 | full | ExplorerModel |
| SEARCH-G011 | History entry, breadcrumb, address bar and session restore for tag views | P1 | full | ExplorerModel |
| SEARCH-G012 | Tab title, window title, icon and accessibility of a tag view | P1 | full | ExplorerChromeUI |
| SEARCH-G013 | Tag name matching, legacy colour labels and tags in other languages | P1 | full | ExplorerCore |
| SEARCH-G014 | Live updates, tag rename or delete, and performance | P1 | partial | ExplorerModel |
| SEARCH-G015 | Empty state, Spotlight coverage gaps and non-indexed volumes | P1 | partial | ExplorerBrowserUI |
| SEARCH-G016 | Saving, linking and reusing a tag view | P2 | full | ExplorerStores |
| SEARCH-G017 | Tag suggestions in the search box | P2 | full | ExplorerChromeUI |
| SRCH-110 | Localisation of all search UI and messages | P0 | full | ExplorerCore |


### 6.7 Command surfaces: command bar, ribbon mapping, context menus, Send To, Open With, keyboard

Detailed specification: [`docs/plan/features/07-menus.md`](docs/plan/features/07-menus.md) · acceptance: `CHECK.md` §7

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| CMD-001 | Command bar container | P0 | full | ExplorerChromeUI |
| CMD-012 | See more (…) menu | P1 | full | ExplorerChromeUI |
| CMD-019 | Command bar button states and tooltips | P1 | full | ExplorerChromeUI |
| CMD-048 | Quick Access Toolbar (QAT) → Customize Command Bar | P1 | full | ExplorerDialogsUI |
| CMD-510 | Default toolbar and command bar layout (Windows 11 order) | P0 | full | ExplorerCore |
| CMD-002 | New ▾ menu | → | cross-reference | — |
| CMD-003 | Cut | → | cross-reference | — |
| CMD-004 | Copy | → | cross-reference | — |
| CMD-005 | Paste | → | cross-reference | — |
| CMD-006 | Rename | → | cross-reference | — |
| CMD-007 | Share | → | cross-reference | — |
| CMD-008 | Delete (split: Recycle / Permanently delete) | → | cross-reference | — |
| CMD-009 | Sort ▾ menu | → | cross-reference | — |
| CMD-010 | View ▾ menu | → | cross-reference | — |
| CMD-011 | Filter ▾ (Home / Recommended) | → | cross-reference | — |
| CMD-013 | Undo (command) | → | cross-reference | — |
| CMD-014 | Pin to Quick access (command bar) | → | cross-reference | — |
| CMD-015 | Select all / Select none / Invert selection | → | cross-reference | — |
| CMD-016 | Properties (command) | → | cross-reference | — |
| CMD-017 | Options (Folder Options) | → | cross-reference | — |
| CMD-018 | Details toggle button (23H2+) | → | cross-reference | — |
| CMD-020 | Set as background (images) | → | cross-reference | — |
| CMD-021 | Rotate left / Rotate right (images) | → | cross-reference | — |
| CMD-022 | Extract all (compressed folders) | → | cross-reference | — |
| CMD-023 | Empty Recycle Bin (Recycle Bin location) | → | cross-reference | — |
| CMD-024 | Restore all items / Restore the selected items (Recycle Bin) | → | cross-reference | — |
| CMD-025 | Recycle Bin properties (Recycle Bin location) | → | cross-reference | — |
| CMD-026 | Mount (disk images) | → | cross-reference | — |
| CMD-027 | Eject (removable, optical, mounted images) | → | cross-reference | — |
| CMD-028 | Open in Terminal (folder / background) | → | cross-reference | — |
| CMD-029 | Search options ▾ / Close search (search results) | → | cross-reference | — |
| CMD-030 | AI actions / Ask Copilot (contextual, 24H2/25H2) | → | cross-reference | — |
| CMD-031 | Network / This PC contextual commands in the command bar | → | cross-reference | — |
| CMD-032 | Gallery contextual commands | → | cross-reference | — |
| CMD-033 | Drag Tray / share-on-drag (25H2) | → | cross-reference | — |
| CMD-175 | Optional "Ribbon panel" UI and the ribbon-to-menu mapping | P2 | n/a | ExplorerCore |
| CMD-047 | Ribbon minimise/expand, "Show the ribbon", Ctrl+F1 | P2 | n/a | docs |
| CMD-049 | KeyTips (Alt navigation of the ribbon) | P2 | n/a | App |
| CMD-105 | Share › Send › Fax | P2 | n/a | docs |
| CMD-040 | File menu › Open new window ▸ (Open new window / Open new window in new process) | → | cross-reference | — |
| CMD-041 | File menu › Open Windows PowerShell ▸ (Open Windows PowerShell / Open Windows PowerShell as administrator) | → | cross-reference | — |
| CMD-042 | File menu › Change folder and search options (Options) | → | cross-reference | — |
| CMD-043 | File menu › Help ▸ (Help / About Windows) and the ribbon "?" button | → | cross-reference | — |
| CMD-044 | File menu › Delete history ▸ (Recent location list / Address bar history) | → | cross-reference | — |
| CMD-045 | File menu › Close | → | cross-reference | — |
| CMD-046 | File menu › Frequent places (right column) | → | cross-reference | — |
| CMD-060 | Home › Clipboard › Pin to Quick access | → | cross-reference | — |
| CMD-061 | Home › Clipboard › Copy | → | cross-reference | — |
| CMD-062 | Home › Clipboard › Paste | → | cross-reference | — |
| CMD-063 | Home › Clipboard › Cut | → | cross-reference | — |
| CMD-064 | Home › Clipboard › Copy path | → | cross-reference | — |
| CMD-065 | Home › Clipboard › Paste shortcut | → | cross-reference | — |
| CMD-066 | Home › Organize › Move to ▾ | → | cross-reference | — |
| CMD-067 | Home › Organize › Copy to ▾ | → | cross-reference | — |
| CMD-068 | Home › Organize › Delete ▾ (Recycle / Permanently delete / Show recycle confirmation) | → | cross-reference | — |
| CMD-069 | Home › Organize › Rename | → | cross-reference | — |
| CMD-070 | Home › New › New folder | → | cross-reference | — |
| CMD-071 | Home › New › New item ▾ | → | cross-reference | — |
| CMD-072 | Home › New › Easy access ▾ | → | cross-reference | — |
| CMD-073 | Home › Open › Properties ▾ (Properties / Remove properties) | → | cross-reference | — |
| CMD-074 | Home › Open › Open ▾ (Open / Open with list / Choose another app) | → | cross-reference | — |
| CMD-075 | Home › Open › Edit | → | cross-reference | — |
| CMD-076 | Home › Open › History (File History) | → | cross-reference | — |
| CMD-077 | Home › Select › Select all / Select none / Invert selection | → | cross-reference | — |
| CMD-100 | Share › Send › Share | → | cross-reference | — |
| CMD-101 | Share › Send › Email | → | cross-reference | — |
| CMD-102 | Share › Send › Zip | → | cross-reference | — |
| CMD-103 | Share › Send › Burn to disc | → | cross-reference | — |
| CMD-104 | Share › Send › Print | → | cross-reference | — |
| CMD-106 | Share › Share with › Remove access / Specific people… / (Homegroup view / view and edit / Stop sharing) | → | cross-reference | — |
| CMD-107 | Share › Share with › Advanced security | → | cross-reference | — |
| CMD-120 | View › Panes › Navigation pane ▾ (Navigation pane / Expand to open folder / Show all folders / Show libraries) | → | cross-reference | — |
| CMD-121 | View › Panes › Preview pane | → | cross-reference | — |
| CMD-122 | View › Panes › Details pane | → | cross-reference | — |
| CMD-123 | View › Layout gallery (8 view modes) | → | cross-reference | — |
| CMD-124 | View › Current view › Sort by ▾ | → | cross-reference | — |
| CMD-125 | View › Current view › Group by ▾ | → | cross-reference | — |
| CMD-126 | View › Current view › Add columns ▾ | → | cross-reference | — |
| CMD-127 | View › Current view › Size all columns to fit | → | cross-reference | — |
| CMD-128 | View › Show/hide › Item check boxes | → | cross-reference | — |
| CMD-129 | View › Show/hide › File name extensions | → | cross-reference | — |
| CMD-130 | View › Show/hide › Hidden items | → | cross-reference | — |
| CMD-131 | View › Show/hide › Hide selected items | → | cross-reference | — |
| CMD-132 | View › Options ▾ (Change folder and search options) | → | cross-reference | — |
| CMD-133 | Compact view / Show ▸ (Windows 11 View ▾ extras) | → | cross-reference | — |
| CMD-140 | Search Tools › Search › Location group (This PC / Current folder / All subfolders / Search again in ▾) | → | cross-reference | — |
| CMD-141 | Search Tools › Search › Refine group (Date modified ▾ / Kind ▾ / Size ▾ / Other properties ▾) | → | cross-reference | — |
| CMD-142 | Search Tools › Search › Options group (Recent searches ▾ / Advanced options ▾ / Save search / Open file location) | → | cross-reference | — |
| CMD-143 | Search Tools › Search › Close search | → | cross-reference | — |
| CMD-144 | Picture Tools › Manage › Rotate left / Rotate right | → | cross-reference | — |
| CMD-145 | Picture Tools › Manage › Slide show | → | cross-reference | — |
| CMD-146 | Picture Tools › Manage › Set as background | → | cross-reference | — |
| CMD-147 | Picture/Music/Video Tools › Cast to device ▾ (Play To) | → | cross-reference | — |
| CMD-148 | Music Tools › Play › Play all / Play / Add to playlist | → | cross-reference | — |
| CMD-149 | Video Tools › Play › Play all / Play / Add to playlist | → | cross-reference | — |
| CMD-150 | Computer tab › Network › Map network drive ▾ (Map network drive… / Disconnect network drive…) | → | cross-reference | — |
| CMD-151 | Computer tab › Network › Disconnect network drive… | → | cross-reference | — |
| CMD-152 | Computer tab › Network › Add a network location | → | cross-reference | — |
| CMD-153 | Computer tab › Network › Access media ▾ (Connect to a media server / media server list) | → | cross-reference | — |
| CMD-154 | Computer tab › Location › Properties / Open / Rename | → | cross-reference | — |
| CMD-155 | Computer tab › System › Open Settings / Uninstall or change a program / System properties / Manage | → | cross-reference | — |
| CMD-156 | Network tab (Network folder) | → | cross-reference | — |
| CMD-157 | Drive Tools › Manage › Protect › BitLocker ▾ (Turn on BitLocker / Manage BitLocker / Unlock drive / Back up recovery key / Change password…) | → | cross-reference | — |
| CMD-158 | Drive Tools › Manage › Optimize | → | cross-reference | — |
| CMD-159 | Drive Tools › Manage › Cleanup (Disk Cleanup) | → | cross-reference | — |
| CMD-160 | Drive Tools › Manage › Format | → | cross-reference | — |
| CMD-161 | Drive Tools › Media › AutoPlay | → | cross-reference | — |
| CMD-162 | Drive Tools › Media › Eject | → | cross-reference | — |
| CMD-163 | Drive Tools › Media › Finish burning / Erase this disc | → | cross-reference | — |
| CMD-164 | Compressed Folder Tools › Extract › Extract To gallery / Extract all | → | cross-reference | — |
| CMD-165 | Recycle Bin Tools › Manage › Empty Recycle Bin / Recycle Bin properties; Restore › Restore all items / Restore the selected items | → | cross-reference | — |
| CMD-166 | Library Tools › Manage › Manage library | → | cross-reference | — |
| CMD-167 | Library Tools › Manage › Set save location ▾ | → | cross-reference | — |
| CMD-168 | Library Tools › Manage › Optimize library for ▾ (General items / Documents / Music / Pictures / Videos) | → | cross-reference | — |
| CMD-169 | Library Tools › Manage › Show in navigation pane / Change icon / Restore settings | → | cross-reference | — |
| CMD-170 | Shortcut Tools › Manage › Open file location | → | cross-reference | — |
| CMD-171 | Application Tools › Manage › Pin to taskbar | → | cross-reference | — |
| CMD-172 | Application Tools › Manage › Run as administrator ▾ (Run as administrator / Troubleshoot compatibility) | → | cross-reference | — |
| CMD-173 | Disk Image Tools › Manage › Mount / Burn | → | cross-reference | — |
| CMD-174 | Homegroup tab (Windows 7 to 10 1709) | → | cross-reference | — |
| CMD-357 | Ribbon toggle | → | cross-reference | — |
| CMD-358 | KeyTips | → | cross-reference | — |
| CMD-190 | Windows 11 modern context menu (structure) | P0 | full | ExplorerDesign |
| CMD-191 | "Show more options" (classic Windows 10 context menu) | P0 | full | ExplorerDesign |
| CMD-256 | "Show more options" item (itself) | P0 | full | ExplorerCore |
| CMD-192 | Extended verbs (Shift held while opening the menu) | P1 | full | ExplorerDesign |
| CMD-246 | Icon row commands (Cut / Copy / Paste / Rename / Share / Delete) | P0 | full | ExplorerDesign |
| CMD-205 | "Manage file ▸" flyout | P2 | full | ExplorerCore |
| CMD-194 | Context menu customisation | P2 | full | ExplorerDialogsUI |
| CMD-193 | Access keys in context menus and menus | P2 | partial | ExplorerDesign |
| CMD-196 | Multi-selection limit for Open/Print/Edit (MultipleInvokePromptMinimum) | P2 | full | ExplorerCommands |
| CMD-336 | Context menu (Shift+F10) | P1 | full | ExplorerCommands |
| CMD-366 | Menu (Application) key | P2 | partial | ExplorerBrowserUI |
| CMD-418 | Touch: long-press / press-and-hold = right-click | P2 | n/a | docs |
| CMD-511 | Context menu default layout (Mac compact style) | P0 | full | ExplorerCore |
| CMD-270 | Single file | P0 | full | ExplorerCore |
| CMD-271 | Multiple files | P0 | full | ExplorerCore |
| CMD-272 | Folder | P0 | full | ExplorerCore |
| CMD-273 | Folder background (empty area of a folder view) | P0 | full | ExplorerCore |
| CMD-277 | Shortcut (`.lnk`, Finder alias, symlink) | P1 | full | ExplorerCore |
| CMD-278 | Executable / Mac application bundle / script | P1 | partial | ExplorerCore |
| CMD-253 | Install verbs (fonts, certificates, packages, drivers) | P2 | partial | ExplorerCommands |
| CMD-279 | Image file | P1 | full | ExplorerCore |
| CMD-280 | Zip archive (and `.7z/.rar/.tar*`) | P1 | full | ExplorerCore |
| CMD-282 | Disk image | P1 | full | ExplorerCore |
| CMD-274 | Drive / volume (internal, in This PC and the navigation pane) | → | cross-reference | — |
| CMD-275 | Removable drive (USB stick, SD card, external disk) / optical drive | → | cross-reference | — |
| CMD-276 | Network location (mapped drive, network share, network computer, Network root) | → | cross-reference | — |
| CMD-281 | Navigation pane background (empty area of the tree) | → | cross-reference | — |
| CMD-283 | Recycle Bin (the Recycle Bin object in the navigation pane, on Home, or in This PC) | → | cross-reference | — |
| CMD-284 | Items in the Recycle Bin | → | cross-reference | — |
| CMD-285 | Column headers (Details view) | → | cross-reference | — |
| CMD-286 | "Choose Details" dialog | → | cross-reference | — |
| CMD-287 | Navigation pane items | → | cross-reference | — |
| CMD-288 | Address bar and breadcrumb segments | → | cross-reference | — |
| CMD-289 | Tabs | → | cross-reference | — |
| CMD-290 | Group headers (grouped views) | → | cross-reference | — |
| CMD-291 | Home items (Quick access tiles, Favorites, Recent, Recommended) and section headers | → | cross-reference | — |
| CMD-292 | Column header filter dropdown (Details view) | → | cross-reference | — |
| CMD-293 | Search result items | → | cross-reference | — |
| CMD-294 | Items inside a zip (browsing a Compressed Folder) | → | cross-reference | — |
| CMD-295 | Window title bar / tab strip empty area and toolbar background | → | cross-reference | — |
| CMD-204 | Open in new tab / Open in new window | → | cross-reference | — |
| CMD-206 | Open file location / Open folder location | → | cross-reference | — |
| CMD-207 | Edit in Notepad / Edit with Photos / Edit with Paint / Edit with Clipchamp | → | cross-reference | — |
| CMD-208 | Compress to ▸ (ZIP File / 7z File / TAR File / Additional options) and the "Create Archive" wizard | → | cross-reference | — |
| CMD-212 | Copy as path | → | cross-reference | — |
| CMD-214 | Include in library ▸ | → | cross-reference | — |
| CMD-215 | Restore previous versions | → | cross-reference | — |
| CMD-219 | Add to Favorites / Remove from Favorites (files, Windows 11 22H2+) | → | cross-reference | — |
| CMD-221 | Create shortcut | → | cross-reference | — |
| CMD-222 | Give access to ▸ (Remove access / Specific people… / Advanced sharing…) | → | cross-reference | — |
| CMD-223 | Pin to Start / Unpin from Start | → | cross-reference | — |
| CMD-224 | Pin to taskbar / Unpin from taskbar | → | cross-reference | — |
| CMD-225 | Unpin from Quick access / Remove from Quick access | → | cross-reference | — |
| CMD-226 | Remove from Recent (Home › Recent files) | → | cross-reference | — |
| CMD-227 | Scan with Microsoft Defender… | → | cross-reference | — |
| CMD-228 | Share (context menu) / Nearby sharing | → | cross-reference | — |
| CMD-229 | Send to My Phone (Phone Link) | → | cross-reference | — |
| CMD-230 | Print (context menu) | → | cross-reference | — |
| CMD-231 | Set as desktop background (context menu) | → | cross-reference | — |
| CMD-232 | Rotate right / Rotate left (context menu) | → | cross-reference | — |
| CMD-233 | Extract All… (context menu) | → | cross-reference | — |
| CMD-234 | Mount / Burn disc image (context menu) | → | cross-reference | — |
| CMD-235 | Run as administrator / Troubleshoot compatibility / Run as different user | → | cross-reference | — |
| CMD-236 | Cloud provider items (OneDrive ▸: Always keep on this device / Free up space / View online / Version history / Share / Manage access) | → | cross-reference | — |
| CMD-237 | Always available offline (network files, Offline Files) | → | cross-reference | — |
| CMD-238 | Map network drive… / Disconnect network drive… / Disconnect (context menu) | → | cross-reference | — |
| CMD-239 | Drive verbs (Format… / Eject / Turn on BitLocker / Unlock drive / Open AutoPlay… / Open as Portable Device) | → | cross-reference | — |
| CMD-240 | Customize this folder… | → | cross-reference | — |
| CMD-241 | Refresh | → | cross-reference | — |
| CMD-242 | Background menu: Paste / Paste shortcut / Undo <action> / Redo <action> | → | cross-reference | — |
| CMD-243 | Background menu: New ▸ | → | cross-reference | — |
| CMD-244 | Background menu: View ▸ / Sort by ▸ / Group by ▸ | → | cross-reference | — |
| CMD-245 | Properties (context menu) | → | cross-reference | — |
| CMD-247 | Empty Recycle Bin (context menu of the Recycle Bin) | → | cross-reference | — |
| CMD-248 | Restore (context menu of items in the Recycle Bin) | → | cross-reference | — |
| CMD-249 | AI actions ▸ / Ask Copilot (context menu) | → | cross-reference | — |
| CMD-250 | Open in Terminal (context menu) | → | cross-reference | — |
| CMD-251 | Edit (classic verb) | → | cross-reference | — |
| CMD-252 | Preview (legacy image verb) | → | cross-reference | — |
| CMD-254 | Script verbs (Run with PowerShell, Edit, Merge (.reg), Open with Code, Git Bash Here) | → | cross-reference | — |
| CMD-255 | Media verbs (Play, Add to play queue, Play with Media Player, Add to Media Player play queue) | → | cross-reference | — |
| CMD-209 | Send to ▸ (mechanics) | P1 | full | ExplorerCommands |
| CMD-210 | Send to › Compressed (zipped) folder | P1 | full | ExplorerCommands |
| CMD-211 | Send to › Desktop (create shortcut) | P1 | full | ExplorerCommands |
| CMD-213 | Send to › Documents | P1 | full | ExplorerCommands |
| CMD-216 | Send to › Mail recipient | P2 | full | ExplorerCommands |
| CMD-217 | Send to › Fax recipient | P2 | n/a | docs |
| CMD-218 | Send to › Bluetooth device | P2 | partial | ExplorerCommands |
| CMD-220 | Send to › Removable / optical / network drives | P1 | full | ExplorerCommands |
| CMD-201 | Open with ▸ | P0 | full | ExplorerCommands |
| CMD-202 | "Choose another app" dialog | P1 | full | ExplorerDialogsUI |
| CMD-203 | "Always use this app" / change default app | P1 | full | ExplorerSystem |
| CMD-200 | Open (default verb) | → | cross-reference | — |
| CMD-195 | Third-party context menu extensions → Quick Actions and custom actions | P2 | partial | ExplorerCommands |
| CMD-257 | Mac-native context menu additions (Quick Look, Tags, Services …) | P1 | full | ExplorerDesign |
| CMD-500 | MacExplorer (application) menu | P0 | full | App |
| CMD-501 | File menu | P0 | full | App |
| CMD-502 | Edit menu | P0 | full | App |
| CMD-503 | Edit › Find submenu (Search Tools) | P1 | full | App |
| CMD-504 | View menu | P0 | full | App |
| CMD-505 | Go menu | P0 | full | App |
| CMD-506 | Tools menu | P1 | partial | App |
| CMD-507 | Window menu | P0 | full | App |
| CMD-508 | Help menu | P1 | full | App |
| CMD-509 | Dock menu | → | cross-reference | — |
| CMD-000 | Keymap policy and presets | P0 | full | ExplorerCore |
| CMD-520 | Complete binding table (Windows preset) | P0 | full | ExplorerCore |
| CMD-377 | Mac standard app shortcuts | P0 | full | App |
| MENUS-G2 | Canonical versus effective shortcut in the KeyBindingRegistry | P0 | full | ExplorerModel |
| MENUS-G3 | Shortcut reachability probe and "Shortcut Diagnostics" window | P1 | full | ExplorerModel |
| MENUS-G15 | Runtime detection of system shortcuts (symbolic hotkeys) | P1 | full | ExplorerSystem |
| MENUS-G16 | Additions to the reserved-combination list | P0 | full | ExplorerCore |
| MENUS-G22 | Services shortcuts and user App Shortcuts (NSUserKeyEquivalents) | P2 | full | ExplorerModel |
| MENUS-G23 | Corrected default bindings (delta to CMD-520 and the other areas) | P0 | full | ExplorerCore |
| MENUS-G14 | Keyboard layout test matrix | P0 | full | App |
| MENUS-G1 | Automatic key-equivalent localization (measured on German) and policy | P0 | full | App |
| MENUS-G4 | Zoom and "Size all columns to fit" with `+`, `-`, `=` on all layouts | P1 | full | App |
| MENUS-G5 | Bracket bindings: Back/Forward and Previous/Next Tab | P0 | full | ExplorerCore |
| MENUS-G6 | `.` `/` `?` `\` `` ` `` `<` bindings, the Help shortcut and the window-cycling key | P1 | full | App |
| MENUS-G7 | Digit-row bindings on AZERTY | P0 | full | App |
| MENUS-G8 | Option-produced characters must stay typeable | P0 | full | ExplorerCore |
| MENUS-G11 | Input methods, dead keys and marked text | P1 | full | ExplorerBrowserUI |
| MENUS-G12 | F-key bindings on Mac keyboards (fn/Globe, standard function keys, Touch Bar) | P1 | full | ExplorerDesign |
| MENUS-G13 | Numpad-only Windows bindings on keyboards without a keypad | P2 | full | ExplorerChromeUI |
| MENUS-G9 | Function keys, arrows, Return and Forward Delete versus text fields | P0 | full | ExplorerBrowserUI |
| MENUS-G10 | Cut/Copy/Paste/Undo must be nil-targeted standard actions | P0 | full | App |
| CMD-349 | Cancel (Esc) | P0 | full | ExplorerBrowserUI |
| MENUS-G17 | VoiceOver: keep default bindings out of the VO namespace (⌃⌥) | P1 | full | ExplorerCore |
| MENUS-G19 | Mission Control, Spaces and window tiling versus view, group and navigation bindings | P0 | full | ExplorerCore |
| MENUS-G20 | Full Keyboard Access and "Keyboard navigation" | P1 | partial | ExplorerChromeUI |
| MENUS-G21 | Screenshot shortcuts versus Windows Ctrl+Shift+digit | P0 | full | ExplorerCore |
| MENUS-G24 | System and assistive-technology collision matrix | P0 | full | App |
| MENUS-G18 | Global "open MacExplorer" hotkey (Win+E) and other global hotkeys | P1 | partial | App |
| CMD-350 | Menu bar focus | P2 | n/a | App |
| CMD-354 | Screenshot | P2 | n/a | ExplorerCore |
| CMD-433 | Win+X Quick Link menu › File Explorer | P2 | n/a | docs |
| CMD-436 | Win+. (emoji) in rename and address fields | P2 | full | App |
| CMD-437 | Win+V (clipboard history) | P2 | n/a | docs |
| CMD-440 | Win+Ctrl+F | P2 | n/a | docs |
| CMD-442 | Win+PrtScn / Win+Shift+S | P2 | n/a | ExplorerCore |
| CMD-430 | Win+E | → | cross-reference | — |
| CMD-431 | Taskbar jump list for File Explorer | → | cross-reference | — |
| CMD-432 | Win+R (Run) with paths | → | cross-reference | — |
| CMD-434 | Win+S / Win+Q (search) | → | cross-reference | — |
| CMD-435 | Win+D / Win+M (desktop) | → | cross-reference | — |
| CMD-438 | Win+arrows (Snap) | → | cross-reference | — |
| CMD-439 | Win+number / Shift+click (new instance) | → | cross-reference | — |
| CMD-441 | Win+Pause | → | cross-reference | — |
| CMD-443 | Explorer as the system file manager (Finder replacement) | → | cross-reference | — |
| CMD-450 | F4 in dialogs | P2 | full | ExplorerDialogsUI |
| CMD-451 | Ctrl+Tab / Ctrl+Shift+Tab in tabbed dialogs | P1 | full | ExplorerDialogsUI |
| CMD-452 | Ctrl+1…9 in tabbed dialogs | P2 | full | ExplorerDialogsUI |
| CMD-453 | Tab / Shift+Tab | P1 | full | ExplorerDialogsUI |
| CMD-454 | Alt+underlined letter | P2 | n/a | ExplorerDialogsUI |
| CMD-455 | Spacebar on a check box | P2 | full | ExplorerDialogsUI |
| CMD-456 | Backspace in Open/Save dialogs | P2 | full | ExplorerDialogsUI |
| CMD-457 | Arrow keys in option groups | P2 | full | ExplorerDialogsUI |
| CMD-458 | Enter / Esc in dialogs | P0 | full | ExplorerDialogsUI |
| CMD-300 | Focus address bar (Alt+D) | → | cross-reference | — |
| CMD-301 | Properties (Alt+Enter) | → | cross-reference | — |
| CMD-302 | Back (Alt+Left / Backspace) | → | cross-reference | — |
| CMD-303 | Create shortcut by drag (Alt+drag) | → | cross-reference | — |
| CMD-304 | Preview pane (Alt+P) | → | cross-reference | — |
| CMD-305 | Forward (Alt+Right) | → | cross-reference | — |
| CMD-306 | Details pane (Alt+Shift+P) | → | cross-reference | — |
| CMD-307 | Up one level (Alt+Up) | → | cross-reference | — |
| CMD-308 | Move focus without selecting + toggle (Ctrl+Arrow+Space) | → | cross-reference | — |
| CMD-309 | Delete to Recycle Bin (Ctrl+D / Delete) | → | cross-reference | — |
| CMD-310 | Focus search box (Ctrl+E / Ctrl+F) | → | cross-reference | — |
| CMD-311 | Focus address bar (Ctrl+L) | → | cross-reference | — |
| CMD-312 | Copy by drag (Ctrl+drag) | → | cross-reference | — |
| CMD-313 | Icon size by wheel (Ctrl+scroll) | → | cross-reference | — |
| CMD-314 | New window (Ctrl+N) | → | cross-reference | — |
| CMD-315 | View mode (Ctrl+Shift+1…8) | → | cross-reference | — |
| CMD-316 | Expand tree to current folder (Ctrl+Shift+E) | → | cross-reference | — |
| CMD-317 | Go to tab n (Ctrl+1…9) | → | cross-reference | — |
| CMD-318 | Size all columns to fit (Ctrl+Plus) | → | cross-reference | — |
| CMD-319 | New folder (Ctrl+Shift+N) | → | cross-reference | — |
| CMD-320 | Previous tab (Ctrl+Shift+Tab) | → | cross-reference | — |
| CMD-321 | New tab (Ctrl+T) | → | cross-reference | — |
| CMD-322 | Close tab (Ctrl+W) | → | cross-reference | — |
| CMD-323 | Next tab (Ctrl+Tab) | → | cross-reference | — |
| CMD-324 | End | → | cross-reference | — |
| CMD-325 | Rename (F2) | → | cross-reference | — |
| CMD-326 | Search (F3) | → | cross-reference | — |
| CMD-327 | Address bar (F4) | → | cross-reference | — |
| CMD-328 | Refresh (F5) | → | cross-reference | — |
| CMD-329 | Cycle focus (F6) | → | cross-reference | — |
| CMD-330 | Full screen (F11) | → | cross-reference | — |
| CMD-331 | Home | → | cross-reference | — |
| CMD-332 | Left arrow (tree) | → | cross-reference | — |
| CMD-333 | Right arrow (tree) | → | cross-reference | — |
| CMD-334 | Extend selection (Shift+arrows) | → | cross-reference | — |
| CMD-335 | Permanent delete (Shift+Delete) | → | cross-reference | — |
| CMD-337 | Move by drag (Shift+drag) | → | cross-reference | — |
| CMD-338 | Extended menu (Shift+right-click) | → | cross-reference | — |
| CMD-339 | Open Explorer (Win+E) | → | cross-reference | — |
| CMD-340 | Cut | → | cross-reference | — |
| CMD-341 | Copy | → | cross-reference | — |
| CMD-342 | Paste | → | cross-reference | — |
| CMD-343 | Undo | → | cross-reference | — |
| CMD-344 | Select all | → | cross-reference | — |
| CMD-345 | Refresh | → | cross-reference | — |
| CMD-346 | Redo | → | cross-reference | — |
| CMD-347 | Close document/tab | → | cross-reference | — |
| CMD-348 | Close window | → | cross-reference | — |
| CMD-351 | Open selected item (Enter) | → | cross-reference | — |
| CMD-352 | Window menu | → | cross-reference | — |
| CMD-353 | App switching | → | cross-reference | — |
| CMD-355 | Copy as path | → | cross-reference | — |
| CMD-356 | Help | → | cross-reference | — |
| CMD-359 | Expand all below (tree) | → | cross-reference | — |
| CMD-360 | Expand/collapse (tree) | → | cross-reference | — |
| CMD-361 | Expand/collapse all groups | → | cross-reference | — |
| CMD-362 | Page navigation | → | cross-reference | — |
| CMD-363 | Type-to-select | → | cross-reference | — |
| CMD-364 | Space | → | cross-reference | — |
| CMD-365 | Extend to start/end | → | cross-reference | — |
| CMD-367 | Rename-mode keys | → | cross-reference | — |
| CMD-368 | Address bar keys | → | cross-reference | — |
| CMD-369 | Search box keys | → | cross-reference | — |
| CMD-370 | Open in new window/tab (keyboard) | → | cross-reference | — |
| CMD-371 | Mouse back/forward buttons | → | cross-reference | — |
| CMD-372 | Properties by Alt+double-click | → | cross-reference | — |
| CMD-373 | Click selection modifiers | → | cross-reference | — |
| CMD-374 | Duplicate (Mac-only) | → | cross-reference | — |
| CMD-375 | Reopen closed tab (Mac bonus) | → | cross-reference | — |
| CMD-376 | Duplicate tab | → | cross-reference | — |
| CMD-378 | Finder "Go" shortcuts (Mac bonus) | → | cross-reference | — |
| CMD-379 | "Open File Explorer to" start location | → | cross-reference | — |
| CMD-400 | Double-click | → | cross-reference | — |
| CMD-401 | Right-button drag (drop menu) | → | cross-reference | — |
| CMD-402 | Ctrl+Shift+drag | → | cross-reference | — |
| CMD-403 | Drop onto a program | → | cross-reference | — |
| CMD-404 | Drop onto an archive | → | cross-reference | — |
| CMD-405 | Drop onto the Recycle Bin | → | cross-reference | — |
| CMD-406 | Hover during drag (spring-loading) | → | cross-reference | — |
| CMD-407 | Drop targets in the window chrome | → | cross-reference | — |
| CMD-408 | Rubber-band (marquee) selection | → | cross-reference | — |
| CMD-409 | Slow click to rename | → | cross-reference | — |
| CMD-410 | Hover infotip | → | cross-reference | — |
| CMD-411 | Middle-click | → | cross-reference | — |
| CMD-412 | Cancel drag | → | cross-reference | — |
| CMD-413 | Drag feedback text | → | cross-reference | — |
| CMD-414 | Drag to and from other apps (virtual files) | → | cross-reference | — |
| CMD-415 | Default drop effect rules | → | cross-reference | — |
| CMD-416 | Open in new tab or window by click | → | cross-reference | — |
| CMD-417 | Trackpad gestures (Mac bonus) | → | cross-reference | — |


### 6.8 Drives, devices, network, cloud, archives, Trash, libraries, special folders and integrations

Detailed specification: [`docs/plan/features/08-devices.md`](docs/plan/features/08-devices.md) · acceptance: `CHECK.md` §8

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| DEV-001 | This Mac root view | P0 | full | ExplorerBrowserUI |
| DEV-002 | Drive tiles with capacity bar and free-space text | P0 | full | ExplorerDesign |
| DEV-003 | Drive naming, type labels and icons | P0 | partial | ExplorerSystem |
| DEV-004 | This Mac Details view columns | P1 | full | ExplorerCore |
| DEV-005 | Hide empty drives | P2 | partial | ExplorerSystem |
| DEV-006 | Filtering system, hidden and helper volumes | P0 | full | ExplorerSystem |
| DEV-007 | Live tracking of mounts, renames and capacity | P0 | full | ExplorerSystem |
| DEV-008 | This Mac command bar and context menu | P1 | full | ExplorerCommands |
| DEV-009 | Drive nodes in the navigation pane with eject buttons | P0 | full | ExplorerChromeUI |
| DEV-010 | Drive context menu | P0 | full | ExplorerCore |
| DEV-011 | Unformatted or unreadable media | P1 | full | ExplorerBrowserUI |
| DEV-012 | Read-only file systems | P1 | partial | ExplorerSystem |
| DEV-013 | File system constraints when copying to drives | P1 | full | ExplorerOperations |
| DEV-014 | Eject | P0 | full | ExplorerSystem |
| DEV-015 | Eject All | P2 | full | ExplorerCommands |
| DEV-016 | Rename a volume | P1 | full | ExplorerSystem |
| DEV-017 | Format drive | P1 | partial | ExplorerDialogsUI |
| DEV-018 | Volume Properties: General | P1 | partial | ExplorerDialogsUI |
| DEV-019 | Check for errors (First Aid) | P2 | full | ExplorerSystem |
| DEV-020 | Optimize and defragment drive | P2 | n/a | — |
| DEV-021 | Disk Cleanup (Clean Up…) | P2 | partial | ExplorerDialogsUI |
| DEV-022 | Hardware section | P2 | full | ExplorerDialogsUI |
| DEV-023 | Other volume tabs (Sharing, Security, Previous Versions, Quota, ReadyBoost, Customize) | P2 | partial | ExplorerDialogsUI |
| DEV-024 | BitLocker → FileVault and APFS encryption | P2 | partial | ExplorerSystem |
| DEV-025 | AutoPlay | P2 | partial | ExplorerSystem |
| DEV-026 | Change volume icon | P2 | full | ExplorerOperations |
| DEV-027 | USB drives and memory cards | P0 | full | ExplorerSystem |
| DEV-028 | Cameras and phones (PTP) as browsable devices | P2 | partial | ExplorerSystem |
| DEV-029 | iPhone and iPad | P2 | partial | ExplorerSystem |
| DEV-030 | Android and other MTP devices | P2 | partial | ExplorerSystem |
| DEV-031 | Import pictures and videos | P2 | full | ExplorerOperations |
| DEV-032 | Phone Link wireless phone node | P2 | n/a | — |
| DEV-033 | Mount ISO and IMG images | P1 | full | ExplorerSystem |
| DEV-034 | Mount VHD / VHDX | P2 | partial | ExplorerSystem |
| DEV-035 | Mac disk images (DMG, sparse, CDR) incl. encrypted | P1 | full | ExplorerSystem |
| DEV-036 | Eject a disk image and show its source | P1 | full | ExplorerSystem |
| DEV-037 | Burn disc image | P2 | partial | ExplorerSystem |
| DEV-038 | Burn files to disc, Finish burning, Erase disc | P2 | partial | ExplorerSystem |
| DEV-039 | New disk image from a folder | P2 | full | ExplorerSystem |
| DEV-040 | Optical drives and audio CDs | P2 | full | ExplorerSystem |
| DEV-041 | Network discovery | P1 | full | ExplorerSystem |
| DEV-042 | Local network access banner | P1 | full | ExplorerBrowserUI |
| DEV-043 | Browse a server: share list | P1 | full | ExplorerSystem |
| DEV-044 | Map network drive | P1 | partial | ExplorerDialogsUI |
| DEV-045 | Reconnect at login | P1 | full | ExplorerSystem |
| DEV-046 | Credentials and Keychain | P1 | full | ExplorerSystem |
| DEV-047 | "Connect to a Web site…" link | P2 | full | ExplorerDialogsUI |
| DEV-048 | Disconnect network drive | P1 | full | ExplorerCommands |
| DEV-049 | Add a network location | P2 | full | ExplorerDialogsUI |
| DEV-050 | UNC and network path syntax | P1 | full | ExplorerCore |
| DEV-051 | Protocol support matrix | P1 | partial | ExplorerSystem |
| DEV-052 | Disconnected mapped drives and offline behaviour | P1 | full | ExplorerSystem |
| DEV-053 | Network error messages | P1 | full | ExplorerCore |
| DEV-054 | Deleting on network locations | P0 | full | ExplorerSystem |
| DEV-055 | Characters Windows doesn't allow on SMB | P2 | full | ExplorerOperations |
| DEV-056 | Share a folder on the network | P2 | partial | ExplorerSystem |
| DEV-057 | Media devices, routers and device webpage | P2 | partial | ExplorerSystem |
| DEV-058 | Offline Files and Sync Center | P2 | n/a | — |
| DEV-059 | HomeGroup | P2 | n/a | — |
| DEV-060 | Performance and hygiene on network volumes | P0 | full | ExplorerFileSystem |
| DEVICES-G1 | Computer header in the Network view | P1 | full | ExplorerBrowserUI |
| DEVICES-G2 | Share Screen… | P1 | full | ExplorerSystem |
| DEVICES-G3 | Remote Desktop… | P2 | partial | ExplorerSystem |
| DEVICES-G4 | Remote-access capability detection and host merging | P2 | full | ExplorerSystem |
| DEVICES-G5 | Remote-access addresses in Connect to Server and remote aliases | P2 | full | ExplorerCore |
| DEV-061 | Cloud provider nodes | P0 | full | ExplorerSystem |
| DEV-062 | Availability status icons and the Status column | P0 | full | ExplorerSystem |
| DEV-063 | Availability status text column | P1 | full | ExplorerCore |
| DEV-064 | Always Keep on This Device | P1 | partial | ExplorerSystem |
| DEV-065 | Free Up Space | P1 | full | ExplorerSystem |
| DEV-066 | Download on open, Download Now and progress | P1 | full | ExplorerSystem |
| DEV-067 | Preventing accidental hydration | P0 | full | ExplorerCore |
| DEV-068 | Sync errors and conflicts | P1 | full | ExplorerSystem |
| DEV-069 | Pause and resume syncing | P2 | partial | ExplorerSystem |
| DEV-070 | Shared-item indicators | P2 | full | ExplorerSystem |
| DEV-071 | Provider-specific actions | P2 | partial | ExplorerCommands |
| DEV-072 | Cloud storage quota | P2 | partial | ExplorerCommands |
| DEV-073 | Don't Sync This Item | P2 | full | ExplorerSystem |
| DEV-074 | Legacy `.icloud` placeholder files | P2 | full | ExplorerFileSystem |
| DEV-075 | iCloud Desktop & Documents (Known Folder Backup) | P2 | partial | ExplorerBrowserUI |
| DEV-076 | OneDrive Personal Vault | P2 | n/a | — |
| DEV-077 | Storage Sense dehydration schedule | P2 | n/a | — |
| DEV-078 | Browse a ZIP file as a folder | P0 | full | ExplorerFileSystem |
| DEV-079 | Browse other archive formats (read-only) | P1 | partial | ExplorerFileSystem |
| DEV-080 | Opening a file inside an archive | P1 | full | ExplorerFileSystem |
| DEV-081 | Copy or drag items out of an archive | P0 | full | ExplorerModel |
| DEV-082 | Add, delete, rename and create folders inside a ZIP | P1 | full | ExplorerOperations |
| DEV-083 | Extract All | P0 | full | ExplorerDialogsUI |
| DEV-084 | Extract Here and Extract to "Name" | P2 | full | ExplorerOperations |
| DEV-085 | Password-protected archives | P1 | full | ExplorerFileSystem |
| DEV-086 | Compress to ZIP | P0 | full | ExplorerOperations |
| DEV-087 | Compress to 7z and TAR | P1 | full | ExplorerOperations |
| DEV-088 | Create Archive (Additional Options…) | P1 | partial | ExplorerDialogsUI |
| DEV-089 | Unicode names and legacy code pages | P1 | full | ExplorerCore |
| DEV-090 | Archive security | P0 | full | ExplorerCore |
| DEV-091 | macOS metadata in archives | P1 | full | ExplorerOperations |
| DEV-092 | Archive engine | P0 | full | ExplorerCore |
| DEV-093 | Archive progress, cancellation and errors | P0 | full | ExplorerOperations |
| DEV-094 | Trash as a special folder | P0 | full | ExplorerFileSystem |
| DEV-095 | Moving to the Trash: targets and ledger | P0 | full | ExplorerOperations |
| DEV-096 | Delete confirmation setting | → | cross-reference | — |
| DEV-097 | Permanent delete | → | cross-reference | — |
| DEV-098 | Trash columns: Original Location and Date Deleted | P0 | full | ExplorerFileSystem |
| DEV-099 | Restore and Restore All Items | P0 | full | ExplorerOperations |
| DEV-100 | Empty Trash | P0 | full | ExplorerOperations |
| DEV-101 | Trash settings (Recycle Bin Properties) | P2 | partial | ExplorerDialogsUI |
| DEV-102 | Automatic removal after 30 days | P2 | full | ExplorerDialogsUI |
| DEV-103 | Empty and full Trash icon | P2 | full | ExplorerChromeUI |
| DEV-104 | Undo delete | → | cross-reference | — |
| DEV-105 | "Too big to recycle" and trash-unavailable cases | → | cross-reference | — |
| DEV-106 | Full Disk Access dependency of the Trash | P0 | full | ExplorerModel |
| DEVICES-G6 | Delete policy on removable drives | P1 | full | ExplorerOperations |
| DEVICES-G7 | Eject when the drive's Trash has items | P1 | full | ExplorerCommands |
| DEVICES-G8 | Trash view when a volume leaves or returns | P1 | full | ExplorerModel |
| DEVICES-G9 | Undo entries that depend on a disconnected volume | P1 | full | ExplorerModel |
| DEVICES-G10 | Eject while MacExplorer uses the volume | P1 | full | ExplorerCommands |
| DEVICES-G11 | Trash items from other users, other Macs and Windows | P2 | partial | ExplorerFileSystem |
| DEVICES-G12 | Eject for Windows | P2 | full | ExplorerOperations |
| DEV-107 | Libraries root and default libraries | P2 | full | ExplorerStores |
| DEV-108 | Library Properties | P2 | full | ExplorerDialogsUI |
| DEV-109 | Include in Library | P2 | full | ExplorerCommands |
| DEV-110 | Merged library view and Arrange By | P2 | full | ExplorerModel |
| DEV-111 | New library, show/hide, restore default libraries | P2 | full | ExplorerCommands |
| DEV-112 | Saving into a library | P2 | partial | ExplorerModel |
| DEV-113 | Standard user folders | P0 | full | ExplorerModel |
| DEV-114 | Mac-only special locations | P0 | full | ExplorerModel |
| DEV-115 | Localized folder names | P0 | full | ExplorerFileSystem |
| DEV-116 | Screenshots, Camera Roll, Saved Pictures | P2 | partial | ExplorerModel |
| DEV-117 | Gallery | → | cross-reference | — |
| DEV-118 | `shell:` monikers and environment variables | → | cross-reference | — |
| DEV-119 | Known-folder Location tab | P2 | n/a | — |
| DEV-120 | Send To folder customization | P2 | full | ExplorerCommands |
| DEV-121 | Hiding OS metadata files | → | cross-reference | — |
| DEV-122 | Linux (WSL) node | → | cross-reference | — |
| DEV-123 | Git: enabling repositories | P2 | full | ExplorerSystem |
| DEV-124 | Git: repository information in the details pane | P2 | full | ExplorerSystem |
| DEV-125 | Git: per-file status and last-commit columns | P2 | full | ExplorerSystem |
| DEV-126 | Git: status-bar summary | P2 | full | ExplorerChromeUI |
| DEV-127 | Git: safety, performance and tooling | P2 | full | ExplorerSystem |
| DEV-128 | Open in Terminal | P1 | full | ExplorerSystem |
| DEV-129 | Command-line launching | P1 | full | App |
| DEV-130 | AI Actions submenu and settings | P2 | full | ExplorerSystem |
| DEV-131 | Visual Look Up | P2 | partial | ExplorerSystem |
| DEV-132 | Blur Background | P2 | full | ExplorerSystem |
| DEV-133 | Erase Objects | P2 | partial | ExplorerCommands |
| DEV-134 | Remove Background | P2 | full | ExplorerSystem |
| DEV-135 | Summarize a document | P2 | full | ExplorerSystem |
| DEV-136 | Ask About This File | P2 | partial | ExplorerSystem |
| DEV-137 | AI availability, privacy and localization | P2 | full | ExplorerSystem |
| DEV-138 | Share | P1 | full | ExplorerCommands |
| DEV-139 | AirDrop (Nearby sharing) | P1 | full | ExplorerCommands |
| DEV-140 | Drop tray (share while dragging) | P2 | partial | ExplorerBrowserUI |
| DEV-141 | Mail Recipient with picture resizing | P2 | full | ExplorerCommands |
| DEV-142 | Send To submenu | P1 | full | ExplorerCommands |
| DEV-143 | Send to My Phone | P2 | partial | ExplorerCommands |
| DEV-144 | Set as Desktop Picture | P2 | partial | ExplorerSystem |
| DEV-145 | Rotate Left and Rotate Right | P1 | full | ExplorerSystem |
| DEV-146 | Slide Show | P2 | full | ExplorerPreview |
| DEV-147 | Print | P2 | full | ExplorerCommands |
| DEV-148 | Cast to Device (AirPlay) | P2 | partial | ExplorerPreview |
| DEV-149 | Play, Play All, Add to Music Playlist | P2 | partial | ExplorerCommands |
| DEV-150 | Edit with … | P2 | full | ExplorerCommands |
| DEV-151 | Pin to Start | P2 | n/a | — |
| DEV-152 | Previous Versions | P2 | partial | ExplorerSystem |
| DEV-153 | Document versions (NSFileVersion) | P2 | full | ExplorerSystem |
| DEV-154 | Time Machine backups | P2 | partial | ExplorerSystem |
| DEV-155 | Local snapshots | P2 | partial | ExplorerSystem |
| DEV-156 | File History settings → Time Machine | P2 | partial | ExplorerDialogsUI |
| DEV-157 | Security tab: viewing permissions | P1 | full | ExplorerFileSystem |
| DEV-158 | Editing permissions | P1 | full | ExplorerOperations |
| DEV-159 | Advanced security settings | P2 | partial | ExplorerDialogsUI |
| DEV-160 | Take Ownership | P2 | full | ExplorerOperations |
| DEV-161 | Administrator permission prompts | P1 | full | ExplorerOperations |
| DEV-162 | "You don't currently have permission to access this folder" | P1 | full | ExplorerBrowserUI |
| DEV-163 | Read-only attribute ↔ Locked | P1 | full | ExplorerOperations |
| DEV-164 | Hidden attribute | P1 | full | ExplorerOperations |
| DEV-165 | System and Archive attributes | P2 | n/a | — |
| DEV-166 | Compressed attribute ↔ APFS/HFS+ compression | P2 | full | ExplorerOperations |
| DEV-167 | Encrypt attribute (EFS) | P2 | n/a | — |
| DEV-168 | Content indexing ↔ Spotlight | P2 | partial | ExplorerDialogsUI |
| DEV-169 | Unblock ↔ quarantine | P1 | full | ExplorerFileSystem |
| DEV-170 | Scan with Microsoft Defender → Check Security | P2 | partial | ExplorerSystem |
| DEV-171 | Ignore ownership on this volume | P2 | full | ExplorerSystem |
| DEV-172 | Attributes column | P2 | partial | ExplorerCore |
| DEV-173 | Create alias | → | cross-reference | — |
| DEV-174 | Drag modifiers and the right-drag menu | → | cross-reference | — |
| DEV-175 | New ▸ Alias wizard | → | cross-reference | — |
| DEV-176 | Opening aliases, symbolic links and their targets | P0 | full | ExplorerFileSystem |
| DEV-177 | Alias properties and Show Original | P1 | partial | ExplorerDialogsUI |
| DEV-178 | Broken aliases and links | P1 | full | ExplorerModel |
| DEV-179 | Symbolic links and hard links | P1 | full | ExplorerFileSystem |
| DEV-180 | Internet shortcuts (.url, .webloc, .inetloc) | P2 | full | ExplorerFileSystem |
| DEV-181 | Windows .lnk files | P2 | partial | ExplorerCore |
| DEV-182 | Alias and link overlay arrow | → | cross-reference | — |
| DEV-183 | Alias name suffix and "Create Aliases Here" in the drop menu | → | cross-reference | — |
| DEV-184 | Open with the default app | P0 | full | ExplorerSystem |
| DEV-185 | Open With submenu | P0 | full | ExplorerSystem |
| DEV-186 | Choose Another App (Just Once / Always) | → | cross-reference | — |
| DEV-187 | Properties "Opens with" | P1 | full | ExplorerDialogsUI |
| DEV-188 | Default apps management | P2 | full | ExplorerDialogsUI |
| DEV-189 | No associated app | P1 | full | ExplorerCommands |
| DEV-190 | Executables, scripts, Uninstall | P2 | partial | ExplorerCommands |
| DEV-191 | Accept folder open requests | P0 | full | App |
| DEV-192 | Make MacExplorer the default folder handler | P0 | full | ExplorerSystem |
| DEV-193 | `NSFileViewer` and reveal requests | P0 | partial | ExplorerSystem |
| DEV-194 | Services menu and Quick Actions | P1 | full | App |
| DEV-195 | URL scheme, App Intents and AppleScript | P2 | full | App |
| DEV-196 | Launch at login, keep running, Dock reopen | P1 | full | App |
| DEV-197 | Global hot key (Win+E) | → | cross-reference | — |
| DEV-198 | Coexisting with Finder | P1 | partial | docs |
| DEV-199 | Full Disk Access onboarding | P0 | full | ExplorerSystem |
| DEV-200 | TCC prompts and stable signing | P0 | full | App |
| DEV-201 | Local Network privacy | P1 | full | ExplorerSystem |
| DEV-202 | Automation (Apple Events) permission | P2 | full | ExplorerSystem |
| DEV-203 | Show in Finder | P1 | full | ExplorerSystem |
| DEV-204 | Privileged operations | P1 | full | ExplorerOperations |
| DEV-205 | Preferred external apps | P2 | full | ExplorerStores |
| DEV-206 | Disk space analysis | P2 | full | ExplorerModel |
| DEV-207 | Largest files | P2 | full | ExplorerModel |
| DEV-208 | Find duplicates | P2 | full | ExplorerFileSystem |
| DEV-209 | Remove duplicates safely | P2 | full | ExplorerModel |
| DEV-210 | Free up space after uploading | P1 | partial | ExplorerModel |
| DEV-211 | Conditions for freeing a cloud file | P0 | full | ExplorerSystem |
| DEV-212 | Free Up Space in a whole cloud | P1 | full | ExplorerDialogsUI |
| DEV-213 | Cloud-only items explained, known providers | P2 | full | ExplorerSystem |


### 6.9 Mac-specific must-haves of a Finder replacement

Detailed specification: [`docs/plan/features/09-mac.md`](docs/plan/features/09-mac.md) · acceptance: `CHECK.md` §9

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| MAC-G001 | Quick Look panel host and responder-chain control | P0 | full | ExplorerPreview |
| MAC-G002 | Quick Look data source (selection, folder, collection) | P0 | full | ExplorerPreview |
| MAC-G003 | Keyboard and selection coupling between panel and file view | P0 | full | ExplorerBrowserUI |
| MAC-G004 | Zoom transition from and to the item | P1 | full | ExplorerBrowserUI |
| MAC-G005 | Opening, closing and toggling keys | P0 | full | ExplorerCore |
| MAC-G006 | Full screen, index sheet and slideshow | P1 | full | ExplorerPreview |
| MAC-G007 | Panel lifecycle | P0 | full | ExplorerPreview |
| MAC-G008 | Quick Look from every surface | P0 | full | ExplorerModel |
| MAC-G009 | Panel tools available to third-party hosts | P1 | partial | ExplorerCommands |
| MAC-G010 | Quick Look and downloaded (quarantined) web files | P1 | partial | ExplorerModel |
| MAC-G011 | Coexistence with the preview pane | P1 | full | ExplorerPreview |
| MAC-G012 | Quick Look accessibility (VoiceOver, keyboard-only) | → | cross-reference | — |
| MAC-G020 | Tags section in the navigation pane | P1 | full | ExplorerChromeUI |
| MAC-G021 | Dropping items on a tag | P1 | full | ExplorerChromeUI |
| MAC-G022 | Tag registry and seeding from Finder | P1 | partial | ExplorerStores |
| MAC-G023 | Tag management (Settings › Navigation › Tags) | P1 | full | ExplorerDialogsUI |
| MAC-G024 | Favorite tags from the menu (Finder ⌃1…⌃7, ⌃0 not adopted) | P1 | full | ExplorerCommands |
| MAC-G025 | Tags in the Home view | P2 | full | ExplorerBrowserUI |
| MAC-G026 | Tags in Properties for multiple items | P2 | full | ExplorerDialogsUI |
| MAC-G030 | Import of Finder sidebar Favorites into Quick access | P1 | partial | ExplorerSystem |
| MAC-G031 | Import of Connect to Server favorites and recent servers | P2 | partial | ExplorerSystem |
| MAC-G032 | Pins and Finder's sidebar (no automatic mirroring) | P2 | partial | ExplorerSystem |
| MAC-G040 | "Show warning before removing from iCloud Drive" setting | P1 | full | ExplorerStores |
| MAC-G041 | Warning when moving items out of iCloud Drive | P0 | full | ExplorerOperations |
| MAC-G042 | Warning when deleting items in iCloud Drive | P0 | full | ExplorerOperations |
| MAC-G043 | Shared iCloud items: move and delete warnings | P1 | partial | ExplorerOperations |
| MAC-G044 | Desktop & Documents in iCloud: same protection | P1 | full | ExplorerOperations |
| MAC-G045 | Declared warnings of other File Provider domains (OneDrive, Google Drive, …) | P2 | partial | ExplorerSystem |
| MAC-G050 | Subscribing to other apps' file progress in visible folders | P1 | full | ExplorerFileSystem |
| MAC-G051 | Presenting other apps' progress (icons, Status column, cancel) | P1 | full | ExplorerBrowserUI |
| MAC-G052 | Partial download files without published progress | P2 | full | ExplorerFileSystem |
| MAC-G053 | Items with foreign progress are busy | → | cross-reference | — |
| MAC-G060 | Finder-compatible AppleScript dictionary subset | P1 | full | App |
| MAC-G061 | Pointing launchers and automation tools at MacExplorer | P2 | partial | App |
| MAC-G062 | Reveal requests and what stays with Finder | P1 | partial | App |
| MAC-G070 | Update mechanism (self-updater) | P1 | full | App |
| MAC-G071 | Crash reporting (MetricKit and local crash logs) | P1 | full | App |
| MAC-G072 | "Collect Diagnostics…" bundle and logging policy | P1 | full | App |
| MAC-G073 | Settings schema versioning and migration | P0 | full | ExplorerStores |
| MAC-G074 | Reset All Settings | P1 | full | ExplorerStores |
| MAC-G075 | Export and import of settings | P1 | full | ExplorerStores |
| MAC-G076 | Uninstall flow (in-app, headless, `make uninstall`) | P0 | full | ExplorerSystem |
| MAC-G077 | Launch-time integration health check | P1 | full | ExplorerSystem |
| MAC-G080 | `InfoPlist.xcstrings` (bundle name, usage strings) | P0 | full | App |
| MAC-G081 | Services menu titles | P1 | full | App |
| MAC-G082 | App Intents and App Shortcuts phrases | P1 | full | App |
| MAC-G083 | Accessibility labels, tooltips and help tags | → | cross-reference | — |
| MAC-G084 | Help in both languages | P1 | full | App |
| MAC-G085 | DMG window text | P1 | full | App |
| MAC-G086 | Language selection (system list, per-app override, English fallback) | P0 | full | App |
| MAC-G087 | Locale formats for dates, numbers and sizes | P0 | full | ExplorerCore |
| MAC-G088 | Localization test suite | P0 | full | ExplorerCore |
| MAC-G090 | "Folder Actions Setup…" | P2 | full | ExplorerCommands |
| MAC-G091 | Terminal's "New Terminal (Tab) at Folder" services | P2 | full | ExplorerSystem |
| MAC-G092 | AppKit Services section in context menus | P1 | full | ExplorerBrowserUI |


### 6.10 Accessibility, keyboard-only use, performance and robustness

Detailed specification: [`docs/plan/features/10-a11y.md`](docs/plan/features/10-a11y.md) · acceptance: `CHECK.md` §10

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| A11Y-G001 | Accessibility element model and shared item descriptor | P0 | full | ExplorerDesign |
| A11Y-G002 | Item announcement grammar | P0 | full | ExplorerCore |
| A11Y-G003 | Item verbosity levels and "more content" | P1 | partial | ExplorerDesign |
| A11Y-G004 | Details view table semantics, column headers, sort direction | P0 | full | ExplorerBrowserUI |
| A11Y-G005 | Icon, List, Tiles, Content and Gallery list/grid semantics with position | P0 | full | ExplorerBrowserUI |
| A11Y-G006 | Group headers as headings with collapsed state | P1 | full | ExplorerBrowserUI |
| A11Y-G007 | Navigation pane tree semantics | P0 | full | ExplorerChromeUI |
| A11Y-G008 | Item custom actions | P0 | full | ExplorerDesign |
| A11Y-G009 | VoiceOver custom rotors | P1 | full | ExplorerChromeUI |
| A11Y-G010 | Home page sections | P1 | full | ExplorerBrowserUI |
| A11Y-G011 | Navigation bar, command bar, address bar, search and status bar semantics | P0 | full | ExplorerChromeUI |
| A11Y-G012 | Progress window rows | P0 | full | ExplorerDialogsUI |
| A11Y-G013 | "Replace or Skip Files" dialog | P0 | full | ExplorerDialogsUI |
| A11Y-G014 | "File Conflicts" and folder-merge dialogs | P1 | full | ExplorerDialogsUI |
| A11Y-G015 | Properties window tabs and fields | P1 | full | ExplorerDialogsUI |
| A11Y-G016 | Preview pane and Details pane | P1 | partial | ExplorerPreview |
| A11Y-G017 | Quick Look panel integration | P1 | full | ExplorerPreview |
| A11Y-G018 | Empty, loading, error and permission states | P1 | full | ExplorerBrowserUI |
| A11Y-G019 | Localized and speakable accessibility strings | P0 | full | ExplorerCore |
| A11Y-G020 | Announcement service | P0 | full | ExplorerModel |
| A11Y-G021 | File operation announcements | P0 | full | ExplorerModel |
| A11Y-G022 | Folder content change announcements | P1 | full | ExplorerModel |
| A11Y-G023 | Search progress and result announcements | P1 | full | ExplorerModel |
| A11Y-G024 | Selection count announcements | P1 | full | ExplorerModel |
| A11Y-G025 | Type-ahead feedback | P2 | full | ExplorerBrowserUI |
| A11Y-G026 | Rename commit and error announcements | P0 | full | ExplorerBrowserUI |
| A11Y-G027 | Clipboard state announcements | P0 | full | ExplorerModel |
| A11Y-G028 | Navigation, tab and view-change announcements | P1 | full | ExplorerModel |
| A11Y-G029 | Focus notifications, frames and hit testing for Zoom, Hover Text and FKA | P0 | full | ExplorerDesign |
| A11Y-G040 | Keyboard alternative matrix for mouse-only interactions | P0 | full | ExplorerCore |
| A11Y-G041 | Keyboard selection instead of rubber band | P0 | full | ExplorerBrowserUI |
| A11Y-G042 | Keyboard move, copy and alias instead of drag and drop | P0 | full | ExplorerCommands |
| A11Y-G043 | Move Left/Right commands for tabs, pinned items and columns | P1 | full | ExplorerCommands |
| A11Y-G044 | Column width by keyboard | P1 | full | ExplorerDialogsUI |
| A11Y-G045 | Context menu and drop-menu keyboard alternatives | P0 | full | ExplorerDesign |
| A11Y-G046 | Hover-only affordances on keyboard focus | P1 | full | ExplorerDesign |
| A11Y-G047 | Full Keyboard Access and Tab order | P0 | full | ExplorerChromeUI |
| A11Y-G048 | Visible focus rings on custom views | P0 | full | ExplorerDesign |
| A11Y-G049 | No keyboard traps | P0 | full | ExplorerPreview |
| A11Y-G050 | Shortcut conflicts with assistive technologies | P1 | full | ExplorerCore |
| A11Y-G060 | Label-in-name for every actionable element | P0 | full | ExplorerDesign |
| A11Y-G061 | Item names for "Click <file name>" | P0 | full | ExplorerDesign |
| A11Y-G062 | Voice Control drag and drop | P2 | partial | ExplorerBrowserUI |
| A11Y-G063 | Switch Control, Accessibility Keyboard and Dwell | P1 | full | ExplorerDesign |
| A11Y-G064 | Non-timed alternative to spring-loading | P1 | full | ExplorerDesign |
| A11Y-G065 | Timed-interaction inventory | P1 | full | ExplorerBrowserUI |
| A11Y-G066 | Minimum target sizes | P1 | full | ExplorerDesign |
| A11Y-G080 | System Text Size (per-app) | P1 | partial | ExplorerSystem |
| A11Y-G081 | App-wide text size setting | P1 | full | ExplorerDesign |
| A11Y-G082 | Honour the system "Sidebar icon size" | P1 | full | ExplorerChromeUI |
| A11Y-G083 | Scalable layout metrics without clipping | P1 | full | ExplorerDesign |
| A11Y-G090 | Contrast themes mapped to Increase Contrast | P1 | full | ExplorerDesign |
| A11Y-G091 | Reduce Transparency, Liquid Glass, Show Borders, Reduce Highlighting Effects | P1 | full | ExplorerDesign |
| A11Y-G092 | Differentiate Without Colour inventory | P1 | full | ExplorerDesign |
| A11Y-G093 | Minimum contrast for secondary text and ghosted items | P1 | full | ExplorerDesign |
| A11Y-G094 | Invert Colours and colour filters for thumbnails and previews | P2 | partial | ExplorerPreview |
| A11Y-G100 | Animation inventory with Reduce Motion fallbacks | P1 | full | ExplorerDesign |
| A11Y-G101 | Animated images, video autoplay and flashing lights | P2 | full | ExplorerPreview |
| A11Y-G102 | Scroll bar preferences in custom scrolling surfaces | P1 | full | ExplorerDesign |
| A11Y-G103 | Overlay scrollers must not cover the last row or column | P1 | full | ExplorerBrowserUI |
| A11Y-G110 | Pointer size scaling for drag labels, badges and cursors | P2 | partial | ExplorerDesign |
| A11Y-G111 | Modifier-dependent drags at drop time and Sticky Keys | P1 | full | ExplorerModel |
| A11Y-G112 | Slow Keys, Mouse Keys and timing-sensitive input | P1 | full | ExplorerBrowserUI |
| A11Y-G113 | Single-button and trackpad alternatives | P1 | full | ExplorerBrowserUI |
| A11Y-G120 | Captions, subtitles and audio descriptions in previews | P1 | full | ExplorerPreview |
| A11Y-G121 | Visual equivalents for error beeps | P1 | full | ExplorerModel |
| A11Y-G122 | Image descriptions in previews | P2 | partial | ExplorerPreview |
| A11Y-G130 | Automated accessibility audits per window state | P0 | full | App |
| A11Y-G131 | Accessibility Inspector audit runs | P1 | full | App |
| A11Y-G132 | Scripted VoiceOver walkthroughs (English and German) | P0 | full | App |
| A11Y-G133 | Keyboard-only smoke test | P0 | full | App |
| A11Y-G134 | Voice Control and Switch Control smoke tests | P1 | full | App |
| A11Y-G135 | Display-settings test matrix | P1 | full | App |
| A11Y-G136 | Accessibility unit and UI tests in CI | P0 | full | App |
| A11Y-G140 | Settings ▸ Accessibility tab | P1 | full | ExplorerDialogsUI |
| A11Y-G141 | Accessibility chapter in the help and documentation | P1 | full | App |

### 6.11 Comparing folders and files

Detailed specification: [`docs/plan/features/11-compare.md`](docs/plan/features/11-compare.md) · acceptance: `CHECK.md` §11

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| CMP-001 | Comparison tab for two folders or two files | P1 | full | ExplorerModel |
| CMP-002 | Folder comparison: two trees side by side | P1 | full | ExplorerBrowserUI |
| CMP-003 | States of a pair | P1 | full | ExplorerCore |
| CMP-004 | Filters with counts | P1 | full | ExplorerBrowserUI |
| CMP-005 | Content comparison with progress and cancel | P1 | full | ExplorerFileSystem |
| CMP-006 | Text comparison with aligned lines | P1 | full | ExplorerBrowserUI |
| CMP-007 | Comparison options | P1 | full | ExplorerCommands |
| CMP-008 | Copy to the other side with a preview | P1 | full | ExplorerDialogsUI |
| CMP-009 | Image comparison | P1 | full | ExplorerBrowserUI |
| CMP-010 | Byte comparison of other files | P1 | full | ExplorerBrowserUI |
| CMP-011 | Ways to start a comparison | P1 | full | ExplorerCommands |
| CMP-012 | Differences and copying by keyboard | P1 | full | ExplorerCommands |
| CMP-013 | Comparisons with VoiceOver | P1 | full | ExplorerBrowserUI |

### 6.12 Automatic rules

Detailed specification: [`docs/plan/features/12-rules.md`](docs/plan/features/12-rules.md) · acceptance: `CHECK.md` §12

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| RULE-001 | Automatic Rules window with the list of rules | P1 | full | ExplorerDialogsUI |
| RULE-002 | What starts a rule | P1 | full | ExplorerModel |
| RULE-003 | A rule as a sentence, with templates | P1 | full | ExplorerDialogsUI |
| RULE-004 | Conditions | P1 | full | ExplorerCore |
| RULE-005 | Actions | P1 | full | ExplorerModel |
| RULE-006 | Taken names and no permanent deletion | P1 | full | ExplorerOperations |
| RULE-007 | Live preview, activity list and Undo | P1 | full | ExplorerModel |
| RULE-008 | New rules are off, existing items only on request | P1 | full | ExplorerModel |
| RULE-009 | Protection against loops | P1 | full | ExplorerCore |
| RULE-010 | Complete files, missing folders and running | P1 | full | ExplorerModel |
| RULE-011 | Export and import | P2 | full | ExplorerModel |
| RULE-012 | Rules by keyboard and with VoiceOver | P1 | full | ExplorerDialogsUI |
| RULE-013 | Free up space in cloud folders | P1 | partial | ExplorerModel |
| RULE-014 | Rules never download cloud-only files | P0 | full | ExplorerModel |

### 6.13 Finding commands and folders

Detailed specification: [`docs/plan/features/13-command-finder.md`](docs/plan/features/13-command-finder.md) · acceptance: `CHECK.md` §13

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| PAL-001 | One field for commands, folders and settings | P1 | full | ExplorerChromeUI |
| PAL-002 | Entries and where they come from | P1 | full | ExplorerModel |
| PAL-003 | Tolerant matching in both languages | P1 | full | ExplorerCore |
| PAL-004 | Running a command from the panel | P1 | full | ExplorerModel |
| PAL-005 | Folders, tabs, settings and typed paths | P1 | full | ExplorerCommands |
| PAL-006 | Recently and often used entries | P1 | full | ExplorerStores |
| PAL-007 | Keyboard and VoiceOver in the panel | P1 | full | ExplorerChromeUI |

### 6.14 Servers

Detailed specification: [`docs/plan/features/14-servers.md`](docs/plan/features/14-servers.md) · acceptance: `CHECK.md` §14

| ID | Feature | Priority | Feasibility | Owner |
|---|---|---|---|---|
| SRV-001 | Servers in the navigation pane | P1 | full | ExplorerModel |
| SRV-002 | Order, groups, names and removing | P1 | full | ExplorerModel |
| SRV-003 | Connecting | P1 | full | ExplorerCommands |
| SRV-004 | Overview of a group and of all servers | P1 | full | ExplorerBrowserUI |
| SRV-005 | Ways in | P1 | partial | ExplorerCore |
| SRV-006 | Editor for a server | P1 | full | ExplorerDialogsUI |
| SRV-007 | Addresses fill in the fields | P1 | full | ExplorerCore |
| SRV-008 | Whether a server answers | P1 | full | ExplorerModel |
| SRV-009 | Taking over servers | P1 | full | ExplorerCommands |
| SRV-010 | Undo, saving and transfer | P1 | full | ExplorerStores |
| SRV-011 | Saved passwords | P1 | partial | ExplorerSystem |


## 7. Finder replacement integration

macOS does not allow a third-party app to *remove* Finder (it owns the desktop, the Dock's Finder icon and the system open/save panels). MacExplorer replaces Finder everywhere the system allows it:

| Mechanism | Implementation | User control |
|---|---|---|
| Default folder handler | LaunchServices: register `public.folder` (role *Viewer*/*All*) via `NSWorkspace.setDefaultApplication(at:toOpen:)` and `LSSetDefaultRoleHandlerForContentType` as fallback; `CFBundleDocumentTypes` declares `public.folder`, `public.directory`, `com.apple.mount-point`, `public.volume`. Folders opened from the Dock, Spotlight, Terminal (`open ~/Documents`), other apps and Launchpad open in MacExplorer. | *Settings ▸ Advanced ▸ Use MacExplorer as the default file manager* (toggle, restore Finder) |
| "Show in Finder" / "Reveal" requests | `NSFileViewer` global default set to our bundle identifier; handle the `mvis`/`reveal` and `odoc` Apple Events and `NSWorkspace.selectFile` style requests: open the parent folder in a new tab and select the item. | Same toggle |
| Services | `NSServices`: "Open in MacExplorer", "New MacExplorer Tab Here", "Reveal in MacExplorer" for files and folders (text paths too). | System Settings ▸ Keyboard ▸ Shortcuts ▸ Services |
| URL scheme | `macexplorer://open?path=…`, `macexplorer://reveal?path=…`, `macexplorer://search?scope=…&q=…` | — |
| Command line | `mxopen` helper script installed optionally (`make install-cli`) that calls the URL scheme | Optional |
| Global shortcut (Win+E) | Carbon `RegisterEventHotKey` (no Accessibility permission required), default `⌥⌘E` (D-05), opens a new window at the start location | *Settings ▸ General ▸ Global shortcut* |
| Launch at login + restore windows | `SMAppService.mainApp`, session restore ("Restore previous folder windows at logon") | *Settings ▸ General* |
| Dock menu | New Window, New Tab, recent locations | — |
| Desktop | Stays with Finder (documented limitation); MacExplorer shows *Desktop* in the navigation pane | — |
| Open/Save panels of other apps | Stay Apple's (documented limitation) | — |

The app never changes these system defaults on its own; every change is triggered by the user and is reversible ("Restore Finder as default").

## 8. Localization

- String Catalogs (`.xcstrings`) per package: each package owns exactly one table named after the package (e.g. `ExplorerCore.xcstrings` → table `ExplorerCore`), stored in `Sources/<Package>/Resources/`. The app target owns `Localizable.xcstrings` (menus built in the app) and `InfoPlist.xcstrings` (usage descriptions, bundle display name).
- Access through one helper per package: `func loc(_ key: String.LocalizationValue) -> String` (internal) that calls `String(localized:table:bundle: .module)`. Keys are semantic (`command.cut.title`, `conflict.replace.title`) — never English sentences — so missing translations are detectable.
- Plurals and counts use String Catalog plural variations (`status.items %lld`). Formatting of numbers, sizes and dates always uses the current `Locale` (German: `1.234 KB`, `25.09.2026 14:03`).
- Languages: **English (development language, fallback) and German**. The app declares `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations = [en, de]`; macOS picks the language from the system preference order, and anything unsupported falls back to English. Adding a language = adding its column to every catalog (documented in `docs/LOCALIZATION.md`).
- Windows-derived names are localized the way Windows localizes them (German: "Neuer Ordner", "Neuer Ordner (2)", "Name - Kopie.txt", "Name - Kopie (2).txt", "Papierkorb" is presented as "Papierkorb" in German and "Trash" in English; macOS system folder names use the system-provided localized names via `URLResourceValues.localizedName`).
- Quality gates (`make l10n-check`, also run as unit tests): every key in every catalog has an English and a German value marked *translated*; every plural variation has `one` and `other`, and German is pluralized wherever English is; placeholders (`%@`, `%lld`, positional, substitutions) match between languages per variation path; every key used in source (`loc("…")`) exists in its catalog; no catalog key is unused; no user-facing string literal bypasses `loc` (lint of `NSMenuItem(title:`, `Text("`, `.title =`, `NSAlert().messageText =` patterns in UI packages).
- Screenshots of the main window, Settings, Properties and the conflict dialog are rendered in both languages by `make snapshots` for review.

## 9. Testing strategy

| Level | Where | What |
|---|---|---|
| Unit (pure) | `Packages/ExplorerCore/Tests` | Sorting (natural order, folders first, stability), grouping buckets (all date/size/name ranges, boundaries, time zones), filters, name generation (all Windows and Finder variants, German/English), name validation, bulk rename rules, AQS parser/evaluator (every operator, property, keyword, error recovery), address resolution (env vars, `~`, `shell:` aliases, relative paths, URLs), navigation history, breadcrumb building, size/date formatting in both locales, settings coding + migration, command catalog integrity (unique IDs, unique shortcuts per scope, every menu/context menu entry references an existing command, every command has a symbol and localized title), localization audit. |
| Unit (I/O) | Service packages | Against temporary directories created per test (`TemporaryDirectory` fixture): listing incl. hidden/packages/symlinks/aliases/permissions, watcher change sets, folder sizes, trash inventory with a fake trash root, DS_Store put-back parsing with fixture files, archive listing/creation/extraction (zip/7z/tar.gz, Unicode names, password zip), copy/move/merge/conflict matrix, cross-volume move (via a temporary disk image created with `hdiutil` in the test), rename/bulk rename/undo round trips, attributes/tags/permissions, stores persistence + corruption recovery, Spotlight query translation (predicate strings), crawler search, metadata extraction from fixture media files, thumbnail generation, preview provider selection, Git status parsing with a temporary repository. **Tests never touch the user's real Trash, home folders or settings**: all roots are injectable. |
| Model | `Packages/ExplorerModel/Tests` | Tab/window models, location providers with fake services, clipboard (cut/copy/paste state machine with a private `NSPasteboard(name:)`), selection model, undo coordinator, command registry validation. |
| Commands | `Packages/ExplorerCommands/Tests` | Every command handler against fake UI contracts and temporary folders: enabled/disabled/checked states for representative contexts; side effects. |
| UI components | UI packages' tests | Views instantiated off-screen: layout switching, column management, header filters, breadcrumb segmentation and overflow, tab strip reorder/close logic, command bar contextual groups, navigation tree expansion, dialogs' view models. |
| End to end (hosted) | `AppTests` (test host = MacExplorer.app) | Real windows on temporary folders: open/navigate/back/forward/up, address bar typing, `⌘X`→`⌘V` moves, `⌘C`→`⌘V` copies with Windows copy naming, conflict dialog auto-answered through the test presenter, tabs (new/close/reorder/duplicate/move to new window), view switching, search, rename with `F2`, undo/redo, trash (fake root) and restore, Quick Look panel opens, properties window opens, localization switch (`-AppleLanguages (de)`), session restore. Key events are sent through `NSApp.sendEvent` so menu key equivalents are exercised. |
| Snapshots | `make snapshots` | Renders main window states (all layouts, panes, Home, This Mac, dialogs) in light/dark and en/de to `build/snapshots/*.png` for visual review. |
| Performance | Tagged tests | Budgets from §4.9 with generated folders (10 000 / 100 000 items). |
| Static | `make lint` | Localization lint, no `print(` in production code, no `try!`/`fatalError` outside allowed places, dependency-rule check between packages. |

`make test` runs all package tests and the hosted tests and fails on the first failing suite. The acceptance checklist `CHECK.md` references the tests that prove each item.

## 10. Build, install and distribution

| Command | Result |
|---|---|
| `make` | `make build test` |
| `make project` | `xcodegen generate` → `MacExplorer.xcodeproj` |
| `make build` | Release build → `build/Products.noindex/MacExplorer.app` (universal), signed with the local identity if present, otherwise ad hoc; first runs the localization release gate (`swift scripts/l10n-check.swift --release`, OPS-G041), which stops the build while a Windows-verbatim glossary term is unverified |
| `make debug` | Debug build (arm64) |
| `make test` | All package tests + hosted app tests |
| `make test-<Package>` (for example `make test-ExplorerCore`), `make test-app` | One package; the hosted app tests only |
| `make run` | Build and open `build/Products.noindex/MacExplorer.app` |
| `make install` | Build, quit a running instance, copy to `/Applications/MacExplorer.app` (override with `PREFIX=~/Applications`), register with LaunchServices |
| `make uninstall` | Run the installed app's headless `--reset-integration` (Finder as folder handler, `NSFileViewer`, login item, privacy grants; MAC-G076), then unregister and remove the app from `PREFIX` and `~/Applications`; `make uninstall PURGE=1` adds `--purge` and removes settings, data, caches, logs and temporary files |
| `make dmg` | `build/MacExplorer-<version>.dmg`: compressed (UDZO/ULFO) read-only image with the app, an `Applications` symlink, a generated background with an arrow and the English and German install hint (MAC-G085), arranged icon layout, volume icon, and a signed image when the local identity exists; verified with `hdiutil verify` |
| `make bump VERSION=x.y.z` | Version and build number in `project.yml`, release-notes skeleton in `CHANGELOG.md` (docs/RELEASING.md) |
| `make snapshots` | Visual review renders |
| `make lint`, `make l10n-check` | Static checks |
| `make icon` | Compiles the Icon Composer document `App/Resources/AppIcon.icon` with actool (fails on warnings), renders all six appearances with `ictool` into `build/icon` and refreshes `docs/images/app-icon.png` (`scripts/render-icon.sh`) |
| `make docs` | Renders `docs/*.md` into the in-app help (HTML) |
| `make clean` | Removes `build/` and the generated project |
| `make signing-identity` | Runs `scripts/create-signing-identity.sh` (asks for the keychain password; optional) |

Versioning: `MARKETING_VERSION` (`CFBundleShortVersionString`, semantic version) and `CURRENT_PROJECT_VERSION` in `project.yml`; the DMG name and About window use them. `CURRENT_PROJECT_VERSION` increases with every release.

Releases: pushing a tag `vX.Y.Z` makes the release workflow publish a signed disk image (notarized once a Developer ID is available) as a GitHub Release at https://github.com/drlocke/MacExplorer/releases (D-82); the steps, the one-time signing setup and the manual release checklist are in [docs/RELEASING.md](docs/RELEASING.md).

## 11. Documentation

| Document | Audience | Content |
|---|---|---|
| `README.md` | Everyone | What MacExplorer is, screenshots, installation (DMG and `make install`), first steps, feature highlights, links |
| `docs/USER_GUIDE.md` | Users | Complete guide by task: navigating, tabs, views, selecting, copying/moving (cut & paste), renaming, deleting and restoring, searching (with AQS reference), previews, properties, archives, drives and network, cloud files, settings reference, making MacExplorer the default file manager |
| `docs/KEYBOARD_SHORTCUTS.md` | Users | Every shortcut, with the Windows equivalent |
| `docs/FEATURES.md` | Users/reviewers | Windows File Explorer → MacExplorer feature matrix (every PLAN.md feature ID with status and where to find it) |
| `docs/TROUBLESHOOTING.md` | Users | Permissions (Full Disk Access, Desktop/Documents prompts, Local Network), default file manager, network mounts, Quick Look plug-ins, resetting settings |
| `docs/ARCHITECTURE.md` | Developers | Package map, data flow, command system, concurrency, persistence |
| `docs/DEVELOPMENT.md` | Developers | Build/test/debug, adding a command, a column/property, a preview provider, a location type, a language |
| `docs/LOCALIZATION.md` | Translators | Catalog layout, conventions, checks |
| `CHANGELOG.md` | Everyone | Release notes |
| `docs/RELEASING.md` | Maintainers | Building the DMG, publishing a signed GitHub Release through the release workflow, its signing modes and one-time setup, the manual release checklist |
| `CLAUDE.md`, `INSIGHTS.md` | Future maintainers/agents | Rules and hard-won findings |
| In-app help | Users | *Help ▸ MacExplorer Help* (`⌘?`) opens the bundled HTML rendering of the user guide and shortcut reference in a help window; the Help menu search finds menu commands (native). |


## 12. Implementation waves and work packages

The implementation follows the package dependency graph (§4.1). Every wave builds on the merged, green result of the previous wave; packages of the same wave do not depend on each other and are developed in parallel. A work package (WP) is owned by exactly one developer (agent) and only touches its own paths.

| Wave | Work packages | Depends on | Exit criteria |
|---|---|---|---|
| 0 — Scaffold | WP-0: repository layout, `project.yml`, 13 package manifests, `Makefile`, scripts (build, test, install, uninstall, DMG, icon, signing, lint, l10n-check), app skeleton, hosted test target | — | `make build`, `make test`, `make lint` green on the empty skeleton |
| 1 — Core | WP-1a Core model (Location, FileItem, PropertyKey/PropertyCatalog, sorting, grouping, filters, formatting, errors, logging, localization infrastructure) → then in parallel WP-1b Core language (AQS parser/evaluator, AddressResolver, NameGenerator, NameValidator, RenamePlan), WP-1c Core commands (CommandCatalog, KeyShortcut, key binding presets, MenuLayout, ContextMenuLayout, CommandBarLayout), WP-1d Core state (AppSettings, ViewSettings + folder templates, SessionState, NavigationHistory, BreadcrumbModel, UndoRecord, operation value types) | 0 | ExplorerCore tests green, catalogs complete against appendices A–C |
| 2 — Services | WP-2a ExplorerFileSystem, WP-2b ExplorerOperations (engine) + WP-2c ExplorerOperations (trash, archives write side, templates, privileged), WP-2d ExplorerSystem (volumes, network, cloud) + WP-2e ExplorerSystem (apps, default viewer, versions, Git, image/AI actions, permissions, links), WP-2f ExplorerStores, WP-2g ExplorerSearch, WP-2h ExplorerPreview | 1 | Each package's tests green; no test touches real user data |
| 3 — Model & design | WP-3a ExplorerModel (app/window/tab models, folder contents, selection, history, clipboard, undo coordinator, command registry, UI contracts) + WP-3b ExplorerModel (location providers for all virtual locations), WP-3c ExplorerDesign | 2 | Model tests green incl. clipboard state machine and providers with fakes |
| 4 — UI & commands | WP-4a BrowserUI details view, WP-4b BrowserUI icon layouts + rename/drag/drop/selection, WP-4c BrowserUI special pages (Home, This Mac, Network, Gallery, Trash, search, archive); WP-4d ChromeUI window/tab strip/navigation bar/address bar/search field, WP-4e ChromeUI command bar/navigation pane/details pane/status bar/preview host; WP-4f DialogsUI operations (progress, conflicts, errors, delete), WP-4g DialogsUI Properties, WP-4h DialogsUI Settings and remaining dialogs; WP-4i/4j ExplorerCommands handlers; WP-4k App shell (AppDelegate, menus, window assembly, Apple Events, Services, URL scheme, global hot key, session restore, Dock menu) | 3 | Each package green; app builds and launches with all panes |
| 5 — Integration | WP-5a end-to-end hosted tests (P0 flows first), WP-5b snapshot renderer and visual review (en/de, light/dark), WP-5c performance tests and tuning, WP-5d localization review (German terminology pass) | 4 | `make test` green, snapshots reviewed, budgets met |
| 6 — Hardening | Review workflow per area against CHECK.md (find → verify → fix loops until no confirmed findings remain), security/privacy review, accessibility audit (VoiceOver pass, keyboard-only pass) | 5 | No open confirmed findings, all P0/P1 CHECK items ticked |
| 7 — Release | WP-7a documentation (README, user guide, shortcuts, features matrix, troubleshooting, architecture, development, localization, changelog, in-app help), WP-7b DMG + install verification on a clean user account, WP-7c final acceptance run through CHECK.md | 6 | CHECK.md complete, DMG and `make install` verified |

### 12.1 Rules for every work package

1. **Scope**: implement the features whose `owner:` in §6 is the WP's package/component, completely, with the Definition of Done from CHECK.md.
2. **Tests first-class**: every public behaviour has tests; I/O tests use temporary directories and injectable roots; UI logic is split into testable view models.
3. **Localization**: all user-facing text goes through `loc(...)` with semantic keys; English and German values are added to the package catalog in the same change; `make l10n-check` passes.
4. **Quality gates** before a WP is done: the package builds without warnings, its tests pass, `make lint` passes for its paths, public API has documentation comments, no `TODO` without an issue reference in `INSIGHTS.md`.
5. **Findings** that affect other packages are written to `INSIGHTS.md` (pitfalls) or the WP report (API requests), never patched silently in foreign code.

### 12.2 Traceability

- Every feature ID in §6 names its owner package and component; appendix D lists the features per package.
- Every test suite name listed in CHECK.md exists after wave 5; the final acceptance run (WP-7c) ticks each CHECK item with a reference to the passing test or the manual procedure.

## 13. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| TCC prompts (Desktop, Documents, Downloads, removable/network volumes, Local Network) interrupt the user or repeat after rebuilds | Poor first-run experience; permissions lost after each build | Onboarding explains Full Disk Access once; stable signing identity (`make signing-identity`); usage descriptions localized; tests never access protected folders |
| Trash contents require Full Disk Access on current macOS | Trash view empty without it | Detect and show an inline explanation with a button to the Privacy pane; operations that trash items still work (FileManager API) |
| Finder's put-back data format (`.DS_Store` `ptbL`/`ptbN`) is undocumented | Restore of items trashed by Finder may fail | Our own trash ledger for everything MacExplorer trashes; tolerant DS_Store reader with fixtures; fall back to asking Finder via Apple Events ("put back") when the user allows it; otherwise "Restore to…" folder picker |
| Default folder handler and `NSFileViewer` behaviour changes between macOS releases | Folders from other apps still open in Finder | Use both LaunchServices and `NSFileViewer`; verify on the running macOS; document limitations; always offer "Restore Finder as default" |
| Large folders (100 000+ items) and slow network volumes | Hangs | Streaming enumeration, off-main sorting, generation counters, timeouts, cancellation, lazy extended metadata |
| Custom title-bar chrome (tabs in the title bar) interacting with full screen, Stage Manager, window tiling, RTL | Visual glitches | Snapshot tests for these states; use system metrics (`standardWindowButton` frames) instead of constants |
| `NSPasteboard` interoperability with Finder for cut/paste | Wrong operation when mixing apps | Explicit cut marker type bound to the pasteboard change count; Finder-originated content is always a copy unless pasted with `⌥⌘V`; E2E tests on a private pasteboard |
| Swift 6 strict concurrency with AppKit callbacks (FSEvents, NetFS, Quick Look, copyfile callbacks) | Runtime isolation traps | Callbacks built in `nonisolated` factories, explicit `@Sendable`, regression tests that invoke callbacks off the main thread (see `INSIGHTS.md` of the sibling project) |
| Scope size (≈1 600 features) | Features silently missing | Stable IDs, owner per feature, CHECK.md per ID, automated coverage check (every §6 ID appears in CHECK.md and vice versa), review waves until dry |
| Apple Intelligence / Foundation Models unavailable (Intel Macs, region, disabled) | AI actions do nothing | Availability checks; commands hidden or disabled with an explanation |
| Universal build: frameworks unavailable on x86_64 (Foundation Models) | Build failures | `#if arch(arm64) && canImport(FoundationModels)` guards |


## 14. Appendices

| Appendix | Content |
|---|---|
| [A — Commands, keyboard, menus](docs/plan/appendix-a-commands.md) | The command catalog (every command with ID, English/German title, SF Symbol, Mac shortcut for the Windows and Finder presets, Windows shortcut, feature IDs), keys handled outside menus, the complete menu bar, context menus per target kind, command bar layouts and the shortcut conflict audit |
| [B — Settings](docs/plan/appendix-b-settings.md) | Every setting (key, type, default, Windows equivalent, English/German label, Settings tab), UI state, per-folder view settings and folder type templates, migrations |
| [C — Properties](docs/plan/appendix-c-properties.md) | Every property/column (key, titles, type, data source, width, sort/group/filter behaviour, AQS names, editability), default columns per folder type and location, grouping/filter buckets, value formatting |
| [D — Features by package](docs/plan/appendix-d-features-by-package.md) | Every specified feature grouped by owner package (input for the work packages of §12) |
| [Research](docs/research/) | The raw Windows File Explorer research by area, including the gap analysis (Mac-specific must-haves, accessibility) |
