[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.5 Navigation pane, Home, Gallery, details pane, preview pane, status bar, Properties

This area covers everything around the content view of a tab: the **navigation pane** (the left tree: Home, Gallery, cloud roots, Quick access pins, This Mac with volumes, devices, Network, Libraries, Tags, Trash), the **Home** page (Quick access tiles with pinned and frequent folders, Favorites, Recent, optional Recommended and Shared sections), the **Gallery** photo timeline, the right-side **details pane** and **preview pane** (mutually exclusive by default, like Windows), the **status bar**, and the **Properties** window family (files, folders, multiple items, volumes, aliases and links, Trash items, This Mac, Network, Libraries). Behaviour follows Windows 11 File Explorer; presentation, frameworks and permissions follow macOS 26. Commands are referenced by Command ID (Appendix A), settings by key (Appendix B), properties by key (Appendix C). Binding decisions applied here: D-02/D-03 (sizes), D-07 (Delete key), D-10 (confirmations), D-12/D-39/D-40 (German terms: *Eigenschaften*, *Objekt/Objekte*, *Auswerfen*, *Teilen*, *Einsetzen*, the pane names, informal „du“, „… “ with a space), D-13 (cloud wording), D-22 (dates), D-24/D-25/D-26/D-51 (tags, comments, metadata writing), D-28 (Home Recent columns), D-31 (no third-party code), D-32 (new tabs take focus), D-33 (no Recents location), D-34 (drag-expanded nodes collapse), D-36 (frequent-folder privacy), D-37 (component placement), D-41 (conflict dialogs), D-42 (error classes), D-43 (no XCUITest target), D-46 (Expand to Open Folder wording), D-47 (Restore), D-48 (fixed behaviours), D-49 (Gallery slider), D-50 (`⌃⌘I`), D-52 (Location cases), D-53 (archive engine), D-55 (no privileged helper daemon), D-56 (additional commands), D-57 (extract titles), D-59 (saved searches as pins), D-61 (English documentation), D-62 (no copyright holder), D-63 (performance budgets), D-64 (Details view class), D-65 (zoom), D-66 (keypad keys, filtered status), D-67 (session state), D-68 (Choose Application, Services), D-69 (Finder sidebar import), D-71 (volume capacity cache). German names of the areas (D-40): Navigationsbereich, Start, Katalog, Schnellzugriff, Favoriten, Zuletzt verwendet, Detailbereich, Vorschaubereich, Statusleiste, Eigenschaften.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| PANE-001 | Navigation pane container | P0 | full | ExplorerChromeUI |
| PANE-002 | Root node order, grouping and separators | P0 | full | ExplorerModel |
| PANE-003 | Home node | P0 | full | ExplorerModel |
| PANE-004 | Gallery node | P1 | full | ExplorerModel |
| PANE-005 | Cloud provider nodes | — | — | → DEV-061 |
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
| PANE-051 | Clear File Explorer history | — | — | → NAV-064 |
| PANE-052 | Home search scope | — | — | → SRCH-014 |
| PANE-053 | Home item actions | P0 | full | ExplorerBrowserUI |
| PANE-054 | Home view options and sorting | P2 | full | ExplorerBrowserUI |
| PANE-055 | AI assistance on Home and Details | — | — | → DEV-130 |
| PANE-056 | Landing page (Open File Explorer to) | — | — | → NAV-120 |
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
| PANE-105 | Pop-up info tips | — | — | → VIEW-170 |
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
| PANE-126 | Access-denied flows and elevation | — | — | → DEV-162 |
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
| PANE-147 | Tools: error checking | — | — | → DEV-019 |
| PANE-148 | Tools: optimize and defragment | P2 | n/a | ExplorerDialogsUI |
| PANE-149 | Hardware tab | — | — | → DEV-022 |
| PANE-150 | Quota tab | P2 | n/a | ExplorerDialogsUI |
| PANE-151 | ReadyBoost tab | P2 | n/a | ExplorerDialogsUI |
| PANE-152 | Volume Sharing, Security, Previous Versions, Customize | P2 | partial | ExplorerDialogsUI |
| PANE-153 | Network volume properties | P2 | full | ExplorerSystem |
| PANE-154 | Alias tab (shortcut properties) | P1 | partial | ExplorerDialogsUI |
| PANE-155 | Open File Location / Show Original | — | — | → NAV-125 |
| PANE-156 | Change icon of an alias | P2 | full | ExplorerDialogsUI |
| PANE-157 | Run as administrator (shortcut) | P2 | n/a | ExplorerDialogsUI |
| PANE-158 | Internet shortcut Link tab | P2 | full | ExplorerDialogsUI |
| PANE-159 | Broken shortcut handling | — | — | → DEV-178 |
| PANE-160 | Recycle Bin Properties | — | — | → DEV-101 |
| PANE-161 | Trash item Properties | P1 | full | ExplorerDialogsUI |
| PANE-162 | This Mac Properties | P2 | full | ExplorerDialogsUI |
| PANE-163 | Network Properties | P2 | full | ExplorerCommands |
| PANE-164 | Library Properties | P2 | full | ExplorerDialogsUI |
| PANE-165 | Localization of pane strings and formats | P0 | full | all UI packages |
| PANE-166 | TCC onboarding for panes | — | — | → DEV-200 |
| PANE-167 | Accessibility of panes and dialogs | P1 | full | all UI packages |
| PANE-168 | Terminology (Windows vs Mac wording) | P1 | full | ExplorerCore |
| PANE-169 | Order and folding of the sections | P1 | full | ExplorerModel |

#### 6.5.1 Navigation pane: structure and root nodes

**PANE-001 · Navigation pane container** — `P0` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: A resizable tree on the leading side of every window, shown by default. Visibility is global (every window updates at once); the width is dragged at the splitter or changed in 20-pt steps with Make Navigation Pane Wider / Narrower (D-56), clamped to 150–480 pt (default 220 pt); the last width the user set is used for new windows, open windows keep their own width. Labels truncate with an ellipsis; truncated rows show the full name as an expansion tooltip. Each tab keeps its own tree expansion and scroll position; a new tab inherits the expansion of the tab it was opened from. Toggling off hides the pane and moves focus to the content if the tree had focus.
- Mac implementation: `NSSplitViewItem(sidebarWithViewController:)` (`canCollapse = true`, min/max thickness as above, Liquid Glass sidebar material on macOS 26) hosting an `NSOutlineView` (`style = .sourceList`). Command `view.navigationPane` "Navigation Pane" / „Navigationsbereich“ (`⌃⌘S`, hidden `⌥⌘S`), also View ▸ Navigation Pane ▸ and the command bar View ▸ Show. `view.navigationPaneWider` / `view.navigationPaneNarrower` "Make Navigation Pane Wider" / „Navigationsbereich verbreitern“, "Make Navigation Pane Narrower" / „Navigationsbereich verschmälern“ (D-56; 20-pt steps within the limits, disabled while the pane is hidden or at a limit, no default key equivalents, assignable in Settings ▸ Keyboard). State: `ui.navigationPane.visible` (default true), `ui.navigationPane.width`; per window `navigationPaneWidth`; per tab `navigationPaneExpansion`, `navigationPaneScroll` (session.json, the single source of truth for session restore, D-67).
- Notes: Windows has no default shortcut; `⌃⌘S` is the AppKit/Finder sidebar toggle. Related: VIEW-080.

**PANE-002 · Root node order, grouping and separators** — `P0` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Windows 11 order, top to bottom: **Home**, **Gallery**, cloud roots (iCloud Drive first, then File Provider domains sorted by display name) · separator · **Quick access pins** in pin order · separator · **This Mac**, removable drives at top level (PANE-008), connected devices (PANE-014), system root `/` (PANE-010, off by default), **Network**, **Libraries** (off by default) · separator · **Tags** (MAC-G020; tag rows open `Location.tag(TagRef)`, "All Tags…" opens `Location.allTags`, D-52) · **Trash** · **Workspaces** (TAB-085) · **Servers** (SRV-001). Workspaces and Servers have a heading in every style and are folded by default; the user can change the order of the sections and what is folded (PANE-169). There is no Searches node: saved searches appear in the tree only when they are pinned to Quick access (D-59). Hidden roots (PANE-017) leave no empty separator (two adjacent separators collapse into one; no separator at the top or bottom). Frequent folders never appear in the tree (only on Home, PANE-042). With `navigation.pane.sectionStyle = headings` the separators are replaced by section headings "Cloud", "Quick access", "Locations", "Tags" (German „Cloud“, „Schnellzugriff“, „Orte“, „Tags“), and the Trash belongs to Locations; each heading is collapsible like a Finder sidebar section.
- Mac implementation: `NavigationTreeModel` (`@Observable`, `@MainActor`) produces sections `.home, .gallery, .cloud([CloudRoot]), .pinned([Pin]), .thisMac, .removable([Volume]), .devices([Device]), .systemRoot, .network, .libraries, .tags, .trash`; separators are non-selectable rows with a custom row view. Device roots open `Location.device(DeviceID)` (D-52). Settings: `navigation.pane.layout` (windows11), `navigation.pane.sectionStyle` (separators). Pins are bookmark records in `QuickAccessStore` (PANE-006).
- Notes: Tags and Trash are Mac additions (Trash is shown by default, PANE-012). "Show all folders" replaces the structure (PANE-013); the Windows 10 layout inserts a Quick access node (PANE-015).

**PANE-003 · Home node** — `P0` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: First root; opens the Home page (PANE-040) in the current tab. No children, no disclosure triangle, cannot be renamed, deleted or dragged into folders. Address bar shows "Home" / „Start“ with the `house` symbol.
- Mac implementation: Virtual location `Location.home`. Command `go.home` "Home" / „Start“ (`⌥⇧⌘H`); `⇧⌘H` stays Finder's Home Folder (`go.homeFolder`). Visibility `navigation.pane.showHome` (default true), also `nav.showHome` in the pane background menu. Context menu per Appendix A §5.19 (Home row).
- Notes: Windows can hide Home only through the registry; MacExplorer offers a real toggle. The research proposal `⇧⌘H` for Home is superseded (Appendix A §7 row 45). "Pin to Start" is not applicable.

**PANE-004 · Gallery node** — `P1` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Second root; opens the Gallery (PANE-057). No children; same restrictions as Home.
- Mac implementation: `Location.gallery`, symbol `photo.on.rectangle`. Command `go.gallery` "Gallery" / „Katalog“ (no default shortcut; `⇧⌘G` is Go to Folder). Visibility `navigation.pane.showGallery` (default true), `nav.showGallery`.
- Notes: Windows hides Gallery only through the registry.

**PANE-005 · Cloud provider nodes** → specified in the Devices area: DEV-061 (`P0` · `full`; one root per cloud below Home and Gallery: iCloud Drive and every File Provider domain under `~/Library/CloudStorage`, labelled with the provider's display name, for example "OneDrive – Personal" with an en dash; live add and remove; `navigation.pane.showCloudProviders`, default true). This area adds only the tree integration: the position of the cloud roots in the root order (PANE-002: iCloud Drive first, then by display name), lazy expansion (PANE-018), the status glyphs drawn on the nodes (PANE-016, states and glyphs per DEV-062, `navigation.pane.alwaysShowAvailabilityStatus` per DEV-063) and the node context menu (PANE-035; D-13 commands DEV-064…DEV-066; provider-specific actions DEV-071).

**PANE-006 · Pinned Quick access folders** — `P0` · `full` · owner: ExplorerStores(QuickAccessStore)
- Behaviour: Default pins in this order: the home folder, Desktop, Downloads, Documents, Pictures, Music, Movies (German names are the system's localized names: Schreibtisch, Downloads, Dokumente, Bilder, Musik, Filme). Lists from versions before the home folder was a default get it once at the top (`defaultsRevision`); unpinning it lasts. Any folder, volume root, network share, cloud folder or virtual location (Trash, Libraries, This Mac) can be pinned; files cannot (they go to Favorites, PANE-045). Pinned rows show a dimmed trailing pin glyph; order = pin order, changed by drag (PANE-028) or `nav.movePinUp`/`nav.movePinDown`. Pins survive renames and moves of their target. A pin whose target no longer exists stays listed, dimmed with a warning badge; opening it shows the "Location is not available" / „Speicherort nicht verfügbar“ sheet of NAV-150 (same String Catalog keys, the path as `%@`). The same list is the first part of the Home Quick access tiles (PANE-041) and syncs across all windows immediately.
- Mac implementation: `QuickAccessStore` persists `{bookmark, order, dateAdded}` records as versioned JSON in Application Support; bookmarks from `URL.bookmarkData(options: [], includingResourceValuesForKeys: [.nameKey, .volumeURLKey])`, resolved with `URL(resolvingBookmarkData:bookmarkDataIsStale:)` and refreshed when stale. Defaults from `FileManager.urls(for:.desktopDirectory/.downloadsDirectory/.documentDirectory/.picturesDirectory/.musicDirectory/.moviesDirectory, in:.userDomainMask)`. Symbols: `menubar.dock.rectangle`, `arrow.down.circle`, `doc`, `photo`, `music.note`, `film`; pin glyph `pin.fill`. `nav.resetDefaultPins` "Restore Default Pinned Folders" restores the six defaults (keeps user pins). Section visibility `navigation.pane.showQuickAccess` (default true). First-run import of Finder sidebar favorites: MAC-G030 (`nav.importFinderFavorites`).
- Notes: Desktop/Documents/Downloads trigger TCC prompts without Full Disk Access (DEV-200).

**PANE-007 · This Mac node with volumes** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: Root "This Mac" / „Dieser Mac“ (or the computer name with `navigation.pane.thisMacLabel = computerName`). Opens the This Mac page (DEV-001). Children: the standard folders (Desktop, Documents, Downloads, Music, Pictures, Movies, when `navigation.thisMac.showFolders` is on) followed by the mounted volumes: the startup volume first ("Macintosh HD", shown as `/`, the Data volume merged), then the others by name. Empty card readers and optical drives without media are hidden while `view.hideEmptyDrives` is on (default true). Volumes appear, disappear and rename live. Ejectable volumes show a trailing ⏏ button (`drive.eject`).
- Mac implementation: `FileManager.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .effectiveIconKey], options: [.skipHiddenVolumes])`; updates from `NSWorkspace` `didMount/didUnmount/didRenameVolumeNotification` and DiskArbitration appear/disappear callbacks. Node symbol `desktopcomputer` or `laptopcomputer` from `hw.model`; volumes use `effectiveIcon`. Optional BSD name ("disk3s1") with `view.showDeviceIdentifiers` (default false). Command `go.thisMac` (Windows preset unbound; Finder preset `⇧⌘C`). Visibility `navigation.pane.showThisMac` (default true).
- Notes: Drive letters are not applicable (Windows "Show drive letters" maps to `view.showDeviceIdentifiers`). Windows 11 no longer lists user folders under This PC; MacExplorer shows them by default (§5.5, Appendix B open issue 2). Research `⇧⌘C` superseded (`⇧⌘C` = Copy as Path in the Windows preset, Appendix A §7 row 10).

**PANE-008 · Removable drives as root nodes** — `P0` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: USB sticks, SD cards, external disks and mounted disk images appear under This Mac **and** as separate roots directly below This Mac, with an inline ⏏ button, live on insert and removal. Eject failures show "The disk “%@” wasn't ejected because one or more programs may be using it." / „Das Volume „%@“ wurde nicht ausgeworfen, da es von einem oder mehreren Programmen verwendet wird.“
- Mac implementation: Filter `volumeIsRemovable || volumeIsEjectable || !volumeIsInternal` (local volumes only). Eject through `drive.eject` (`⌘E`; `⌥⇧⌘E` = `drive.ejectAll`) → `NSWorkspace.unmountAndEjectDevice(at:)` off the main actor. Setting `navigation.pane.removableDrivesAtTopLevel` (default true).
- Notes: Eject semantics and the "Removable Volumes" consent: DEV-009, DEV-014, DEV-200.

**PANE-009 · Network node** — `P1` · `full` · owner: ExplorerSystem(NetworkBrowser)
- Behaviour: Root "Network" / „Netzwerk“; opens the Network page. Expands to discovered hosts (computers, NAS, devices); expanding a host lists its shares; mounted shares also appear under This Mac ▸ Network locations. When Local Network permission is denied the Network page shows the permission banner (DEV-042) and the node has no children.
- Mac implementation: Discovery and share listing are owned by DEV-041 (`NWBrowser` for `_smb._tcp`, `_afpovertcp._tcp`, `_nfs._tcp`, `_webdav._tcp`, `_webdavs._tcp`, `_sftp-ssh._tcp`, device model from `_device-info._tcp`); mount through `NetworkMounter` (NetFS with system auth UI). Commands `go.network` (`⇧⌘K`), `network.connectToServer` (`⌘K`), `network.mapNetworkDrive`. Visibility `navigation.pane.showNetwork` (default true). Symbols `network`, host icons `macbook`, `pc`, `externaldrive.connected.to.line.below`.
- Notes: Requires `NSLocalNetworkUsageDescription` and `NSBonjourServices` (DEV-201).

**PANE-010 · Linux node (WSL)** — `P2` · `n/a` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Not applicable: there is no WSL on macOS. Closest alternative: the optional root **"/"** ("Macintosh HD" system root) for Unix-level browsing, off by default; VM/container shares (UTM, OrbStack, Docker) appear as ordinary volumes or network shares when mounted.
- Mac implementation: `navigation.pane.showSystemRoot` (default false) adds a root row for `/` below the connected devices.
- Notes: Documented in docs/FEATURES.md as not applicable.

**PANE-011 · Libraries node** — `P2` · `full` · owner: ExplorerStores(LibraryStore)
- Behaviour: Hidden by default (Windows 10/11). When shown, "Libraries" / „Bibliotheken“ lists the libraries; expanding a library shows its included folders. Default libraries: Documents, Music, Pictures, Movies (Camera Roll and Saved Pictures are not created). Libraries with "Show in navigation pane" off are omitted.
- Mac implementation: App-level libraries in `LibraryStore` (name, icon, location bookmarks, default save location, optimize-for, show in navigation pane); model and commands owned by DEV-107…DEV-112 (`go.libraries`, `tools.newLibrary`, `tools.restoreDefaultLibraries`, `tools.libraryShowInNavigationPane`). Visibility `navigation.pane.showLibraries` (default false), `nav.showLibraries`. Symbol `books.vertical`.
- Notes: No OS concept on macOS; the public save location is not applicable (single user).

**PANE-012 · Trash node** — `P1` · `full` · owner: ExplorerFileSystem(TrashInventory)
- Behaviour: Root "Trash" / „Papierkorb“, last in the tree, shown by default (≠ Windows, where the Recycle Bin appears only with "Show all folders" or when pinned). The icon reflects empty/full across all trash folders. Opening it shows the Trash location (DEV-094, columns per Appendix C §C.2.2). The node is a drop target: dropping moves items to the Trash, `⌥` held at the drop = `file.deletePermanently` with confirmation.
- Mac implementation: `TrashInventory` aggregates `~/.Trash` and `/Volumes/*/.Trashes/<uid>`; icon `NSImage.trashEmptyName` / `trashFullName`. Commands `go.trash` (`⇧⌘B`), `trash.empty` (`⇧⌘⌫`, always confirms, D-10). Visibility `navigation.pane.showTrash` (default true), `nav.showTrash`. Listing `~/.Trash` needs Full Disk Access (DEV-106).
- Notes: Finder's `⌥⇧⌘⌫` (empty without confirmation) is not offered (D-10; Appendix A open issue 5).

**PANE-013 · "Show all folders" mode** — `P2` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Off by default. When on, Home, Gallery and the pins stay on top, and the rest of the tree becomes one hierarchy rooted at **Desktop**: its children are the user's home folder, iCloud Drive, This Mac, Libraries, Network, System Settings (a leaf that opens System Settings, the Control Panel equivalent), Trash, then the folders on the desktop. The Desktop root takes the place of the section Locations in the order of PANE-169; Workspaces and Servers stay sections of their own. Hidden folders appear only when hidden items are shown.
- Mac implementation: Alternative tree model; System Settings leaf → `NSWorkspace.open(URL(string: "x-apple.systempreferences:")!)`. Setting `navigation.pane.showAllFolders` (default false), command `nav.showAllFolders` (View ▸ Navigation Pane and the pane background menu).
- Notes: Control Panel is launched, not embedded.

**PANE-014 · Connected devices node (phones, cameras)** — `P2` · `partial` · owner: ExplorerSystem(DeviceBrowser)
- Behaviour: Connected iPhones, iPads, cameras and PTP-mode Android phones appear as roots below the removable drives, live on connect/disconnect. Their camera roll is read-only: browse, Quick Look, Import (copy to a folder) and Delete where the device allows it. Wireless Android access (Windows "Mobile devices") is not available.
- Mac implementation: ImageCaptureCore (`ICDeviceBrowser`, `browsedDeviceTypeMask = [.camera, .local, .remote]`, `ICCameraDevice.requestContentsAuthorization`, `requestDownloadFile`); behaviour owned by DEV-028/DEV-029. Visibility `navigation.pane.showDevices` (default true).
- Notes: Partial: no MTP file system, no iPhone app file sharing (private framework).

**PANE-015 · Windows 10 layout (Quick access node)** — `P2` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Optional layout: the tree starts with a **Quick access** node (star icon) that expands to the pins (with pin glyph) followed by the frequent folders (up to `navigation.home.frequentFolderLimit`, no glyph); Home and Gallery rows are replaced by it; clicking the node opens Home. The node stays at the top; the rest of the order is unchanged (PANE-002, PANE-169).
- Mac implementation: `navigation.pane.layout = windows10` (default `windows11`); section `.quickAccessGroup` fed by `QuickAccessStore` and `RecentItemsStore` (PANE-042).
- Notes: Windows 11 shows this layout only when Home is disabled by policy.

**PANE-016 · Node icons, overlays and availability status** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Known locations use SF Symbols tinted with the accent color by default; `fullColor` uses the real file-system icons. Overlays: cloud status (DEV-062), lock for encrypted volumes, shared badge for folders shared over SMB from this Mac, warning badge for missing pin targets. Cloud nodes show the status glyph at the trailing edge while `navigation.pane.alwaysShowAvailabilityStatus` is on.
- Mac implementation: `SymbolCatalog` (ExplorerDesign) for known locations; `URLResourceValues.effectiveIcon` / `NSWorkspace.icon(forFile:)` otherwise (`IconService` cache). Encryption from `VolumeService` (`encryptionStatus`, Appendix C §C.1.18); share points from `sharing -l`. Setting `navigation.pane.iconStyle` (default `symbols`, ≠ Windows full-colour).
- Notes: Honours the system "Sidebar icon size" (A11Y-G082).

**PANE-017 · Showing and hiding root nodes** — `P1` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: One switch per root, applied immediately to all windows: Home, Gallery, cloud providers, Quick access pins, This Mac, removable drives at top level, connected devices, system root, Network, Libraries, Tags, Trash. Hiding a root never deletes its data (pins stay stored). If the active tab shows a hidden root's location, the tab keeps it; only the tree row disappears.
- Mac implementation: Keys `navigation.pane.showHome`, `.showGallery`, `.showCloudProviders`, `.showQuickAccess`, `.showThisMac`, `.removableDrivesAtTopLevel`, `.showDevices`, `.showSystemRoot`, `.showNetwork`, `.showLibraries`, `.showTags`, `.showTrash` (Settings ▸ Navigation ▸ Navigation pane, Windows group first). Toggles `nav.showHome`, `nav.showGallery`, `nav.showThisMac`, `nav.showNetwork`, `nav.showLibraries`, `nav.showTags`, `nav.showTrash` in View ▸ Navigation Pane and the pane background menu; `nav.settings` opens the Navigation tab.
- Notes: A hidden section keeps its place in the order of PANE-169.

#### 6.5.2 Navigation pane: behaviour, keyboard, drag and drop, context menus

**PANE-018 · Lazy tree expansion, folders only** — `P0` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: The tree lists folders only, never files. Packages (`.app`, `.bundle`, `.photoslibrary` …) are files and do not expand. Archives (`.zip` and the other formats of the archive browser) appear as expandable nodes while `navigation.pane.archivesAsFolders` is on (default true). Children load on expand; a disclosure triangle is shown only when the folder has at least one visible subfolder (determined asynchronously; on network volumes a provisional triangle may disappear after enumeration). Hidden folders (dot names, `UF_HIDDEN`) follow `view.showHiddenItems`; protected system folders follow `view.hideProtectedSystemFiles`. Sort order: natural name order (`view.naturalSort`), not configurable.
- Mac implementation: `NSOutlineViewDataSource` backed by `NavigationTreeModel`; enumeration by `DirectoryLister` off the main actor with `[.isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .localizedNameKey]` and `.skipsPackageDescendants`; the has-subfolder probe stops at the first subdirectory (`getattrlistbulk`); names compared with `localizedStandardCompare`. Archive nodes are listed through `ArchiveReader` (DEV-078).
- Notes: Commands `nav.expand` / `nav.collapse`. Symlinks to folders expand to their target's contents.

**PANE-019 · Hover-fading disclosure triangles** — `P2` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: With `navigation.pane.disclosureTriangles = onHover` the triangles fade in while the pointer is over the pane or the pane has keyboard focus, and fade out otherwise (Windows). Default `always` (Mac source-list convention, keyboard users).
- Mac implementation: `NSTrackingArea` on the outline view; animate the alpha of the disclosure button view (`NSOutlineViewDisclosureButtonKey`); Reduce Motion switches to an immediate change.
- Notes: A11Y-G046.

**PANE-020 · Expand to open folder** — `P1` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: Off by default. When on, every navigation of the active tab (address bar, double-click, Back/Forward, search result "Open file location") expands the tree to reveal the current folder, selects its row and scrolls it into view. When off, the tree keeps its state and highlights the current folder only if its row is already visible. The matching root is chosen as: a pin equal to the path wins, then a cloud root, then This Mac ▸ volume ▸ path components. Firmlinks and symlinks are resolved first.
- Mac implementation: `expandItem(_:)` along the ancestor chain, `selectRowIndexes`, `scrollRowToVisible`; `URL.resolvingSymlinksInPath()` and `volumeURL` to pick the volume. Setting `navigation.pane.expandToOpenFolder` (default false), command `nav.expandToOpenFolder` (View ▸ Navigation Pane, pane background menu).
- Notes: Selection sync details: NAV-131. See the open issue on the German label.

**PANE-021 · Expand to current folder (one-shot)** — `P1` · `full` · owner: ExplorerCommands(NavigationCommands)
- Behaviour: Reveals the current folder in the tree with the PANE-020 routine, expands the current folder one level, selects it and gives the tree focus. Enabled when the tree is visible and the location is a folder; for virtual locations it selects the matching root.
- Mac implementation: Command `nav.expandToCurrentFolder` "Expand to Current Folder" / „Bis zum aktuellen Ordner erweitern“, `⇧⌘E` (Windows Ctrl+Shift+E).
- Notes: NAV-130.

**PANE-022 · Keyboard navigation in the tree** — `P0` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: `↑`/`↓` move the selection and navigate the tab to the selected node after a 150 ms pause (fast arrowing does not load every folder). `→` expands a collapsed node or moves to the first child; `←` collapses an expanded node or moves to the parent. `Home`/`End` (`fn←`/`fn→`) jump to the first/last row, `PgUp`/`PgDn` page. Type-ahead selects the next row starting with the typed text. `↩` opens the node (Finder preset or *Return key renames*: rename). `F2` renames, `⌦` and `⌘⌫` move the folder to the Trash, `⇧⌦` deletes permanently (confirms), `⌫` goes back (`keyboard.deleteKeyAction`, D-07), `Space` toggles Quick Look for the node, `⌥↩` opens Properties, `⇧F10`/`⇧⌘M`/Menu key opens the node's context menu, `F6`/`⇧F6` and `⇥` move focus to the next area. `⌘X`/`⌘C`/`⌘V` act on the node (PANE-025).
- Mac implementation: `NSOutlineView` subclass (`keyDown(with:)` for keys not handled by AppKit); type-select via `outlineView(_:typeSelectStringFor:item:)`; bindings are the Appendix A §3.1 entries with scope N (`file.open`, `file.rename`, `nav.expand`, `nav.collapse`, `file.moveToTrash`, `file.deletePermanently`, `go.back`, `file.quickLook`, `file.properties`, `window.showContextMenu`, `window.focusNextArea`).
- Notes: Windows Space-select is replaced by Quick Look (Appendix A §3.1). VoiceOver announcement: PANE-038.

**PANE-023 · Keypad and recursive expand/collapse** — `P2` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Keypad `*` expands all folders below the selection, keypad `+` expands one level, keypad `−` collapses (only the keypad key codes 0x43/0x45/0x4E; main-row `* + -` remain type-ahead). Without a keypad: `⌥→` expand all below, `⌥←` collapse all below, `⌥`-click on a triangle. Recursive expansion is asynchronous and breadth-first, stops after 10,000 nodes and asks "Continue expanding?" / „Weiter erweitern?“, is cancellable with `⎋` and shows its progress in the status bar activity area.
- Mac implementation: Custom async expansion instead of `expandItem(_:expandChildren: true)` (which enumerates synchronously). Commands `nav.expandAll` "Expand All Below" / „Alle darunter erweitern“, `nav.collapseAll` "Collapse All Below" / „Alle darunter reduzieren“, `nav.expand`, `nav.collapse`.
- Notes: MENUS-G13 (keypad codes).

**PANE-024 · Open in new tab / new window from the tree** — `P0` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Click navigates the current tab; `⌘`-click or middle-click opens the node in a new tab; `⌥⌘`-click opens a new window. Whether the new tab takes focus follows `general.tabs.openInBackground` (default false = foreground); `⇧` at click time inverts. Virtual nodes (Home, Gallery, This Mac, Network, Trash, Libraries, tags) open the same way. The context menu starts with "Open in New Tab" / "Open in New Window".
- Mac implementation: `otherMouseDown` (button 2) and `NSEvent.modifierFlags` on click; commands `file.openInNewTab` (`⌘↩`), `file.openInNewWindow` (`⌥⌘↩`).
- Notes: TAB-027, TAB-028, NAV-016. See the open issue on middle-click background tabs.

**PANE-025 · Rename, delete, new folder and clipboard on nodes** — `P0` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: Folder and pin nodes support the same operations as the item list: rename in place (`F2`, context menu; same validation, messages and conflict handling as inline rename, OPS-083…OPS-090), Move to Trash, Delete Permanently, Cut/Copy (the folder itself), Paste (**into** the node's folder), New Folder (`⇧⌘N`, created inside the selected node and put into rename mode in the tree). Renaming a pin node renames the target folder. Volume nodes rename the volume label (`file.rename` title "Rename Volume…", DEV-016). Virtual nodes (Home, Gallery, This Mac, Network, Libraries root, Trash) cannot be renamed, cut or deleted: the items are disabled. Undo (`⌘Z`) covers every operation.
- Mac implementation: Cell `NSTextField` editing via `editColumn(_:row:with:select:)`; operations go through `FileOperationEngine` and `FileClipboard` (OPS area) with the node as `CommandContext.clickedItem`. Commands `file.rename`, `file.moveToTrash`, `file.deletePermanently`, `edit.cut`, `edit.copy`, `edit.paste` (title "Paste Into Folder"), `file.newFolder`.
- Notes: Invalid characters and Windows-compatibility warnings: OPS-086, DEV-055.

**PANE-026 · Drag and drop onto tree nodes** — `P0` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Dropping items onto a folder, pin, volume or cloud node: same volume → move, other volume → copy; `⌥` copy, `⌘` (also `⇧`) move, `⌥⌘` create alias. The drop caption is the shared drop-description label of OPS-024 with its strings and String Catalog keys (move, copy, create alias, move to Trash), filled with the node's display name; this area defines no caption strings of its own. Onto the Trash node: move to Trash (`⌥` held: Delete Permanently… with confirmation). Onto a volume node: into its root folder. Onto other virtual nodes (Home, Gallery, This Mac, Network, Libraries root): refused. Secondary-button drag, `⌃⌥` held at the drop, or `keyboard.alwaysAskOnDrop` shows the drop menu Move Here / Copy Here (default in bold), Create Alias Here, Extract Here (archives), Cancel. Collisions go through the conflict dialogs of the operations engine.
- Mac implementation: `registerForDraggedTypes([.fileURL, .URL, promise types])`; `validateDrop` computes the operation from `draggingSourceOperationMask`, the modifiers and `volumeIdentifier`, and retargets with `setDropItem(_:dropChildIndex: NSOutlineViewDropOnItemIndex)`; caption through the shared drop-description HUD (OPS-024). Pin-area insertion drops: PANE-028.
- Notes: Windows Shift/Ctrl/Alt map to macOS modifiers (§5.8, OPS-023); the research's `⌃`-drag menu is superseded (Appendix A §7 row 32). OPS-028.

**PANE-027 · Spring-loaded expansion while dragging** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Hovering a drag over a collapsed node for the system spring-loading delay expands it; `Space` or a force click springs immediately; hovering near the top or bottom edge auto-scrolls. Nodes expanded only by the drag collapse again after the drop or when the drag leaves or is cancelled; a section that the drag unfolded stays folded in the settings (PANE-169).
- Mac implementation: `NSOutlineView` drag auto-expansion with the delay from the system setting; `outlineView(_:shouldCollapseAutoExpandedItemsForDeposited:)` returns true. Trigger follows `accessibility.springLoading` (followSystem · off · spaceBarOnly); tree hover springing is always on (Appendix B open issue 3).
- Notes: Collapsing after the drop is fixed behaviour (Appendix B §B.6). NAV-G014.

**PANE-028 · Pin by drag and reorder pins** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Dropping one or more **folders** between pin rows (insertion line) pins them at that position ("Pin to Quick access" caption); files dropped there are refused. Dragging a pin up or down reorders it. Dropping **onto** a pin moves or copies into the target folder (PANE-026). Keyboard/VoiceOver alternative: `nav.movePinUp` / `nav.movePinDown` "Move Up" / „Nach oben verschieben“, "Move Down" / „Nach unten verschieben“ (disabled at the ends).
- Mac implementation: In `validateDrop` a child index inside the pinned section with external folders = `.link` (pin), with the internal pin pasteboard type (`de.macexplorer.pin`) = `.move` (reorder); `QuickAccessStore.move(from:to:)`.
- Notes: Order syncs to Home tiles and all windows immediately. The drop area is where the pins are, wherever the user put the section Quick access (PANE-169); a dragged section heading is never taken for a pin.

**PANE-029 · Context menu: folder node** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.19 "Folder (tree child)": Expand/Collapse · Open group (Open, Open in New Tab, Open in New Window) · Cut, Copy, Paste, Rename · Pin to Quick Access (or Unpin), Share ▸, Compress to ▸, Copy as Path · Open in Terminal · New Folder (inside this folder) · Tags · More Options ▸ · Move to Trash · Properties…. One Mac menu, no "Show more options" split. Opened by secondary click, `⌃`-click, `⇧F10`, Menu key or `⇧⌘M`.
- Mac implementation: `menu(for:)` in the outline view builds from `ContextMenuLayout` with the node as clicked item; commands `edit.copyAsPath` (`⇧⌘C`, hidden `⌥⌘C`), `tools.openInTerminal`, `archive.compressToMenu`, `share.shareMenu`, `file.pinToQuickAccess`, `file.properties`.
- Notes: Not applicable: Pin to Start, Give access to (network sharing is in Properties, PANE-137), Include in library (in More Options ▸ as `file.includeInLibrary`). Restore previous versions: PANE-131.

**PANE-030 · Context menu: pinned folder node** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.19 "Quick access pin": as a folder but with "Unpin from Quick Access" / „Von Schnellzugriff lösen“, Move Up, Move Down, and without Cut. A pin whose target is missing shows only Unpin and Properties. Default pins can be unpinned and re-pinned; `nav.resetDefaultPins` is in the pane background menu and on the Home Quick access header.
- Mac implementation: Same builder with `isPinned`/`isMissing` state from `QuickAccessStore`.
- Notes: —

**PANE-031 · Context menu: volume node** — `P1` · `partial` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.11 (internal), §5.12 (removable), §5.13 (network) preceded by Expand/Collapse: open group, Pin to Quick Access, Eject (removable/network), Rename Volume…, Format… (`drive.format`), Encrypt “%@”… (`drive.encrypt`), Check for Errors… (`drive.firstAid`), Open in Terminal, Properties…. `F2` renames the label. Destructive items are at the bottom.
- Mac implementation: Command semantics owned by DEV-010, DEV-014, DEV-016, DEV-017, DEV-024.
- Notes: Partial: BitLocker maps to Encrypt (APFS), "Scan with Microsoft Defender" → `tools.checkSecurity`, AutoPlay per DEV-025.

**PANE-032 · Context menu: This Mac node** — `P1` · `partial` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.19 "This Mac": Expand/Collapse · Open in New Tab, Open in New Window · Pin to Quick Access · Connect to Server… (`⌘K`), Map Network Drive…, Disconnect Network Drive…, Add Network Location… · Eject All · Disk Utility (Windows "Manage"), About This Mac (Windows "Properties", PANE-162) · Show This Mac.
- Mac implementation: Commands `network.connectToServer`, `network.mapNetworkDrive`, `network.disconnectNetworkDrive`, `network.addNetworkLocation`, `drive.ejectAll`, `tools.diskUtility`, `tools.aboutThisMac`, `nav.showThisMac`.
- Notes: Partial: no drive letters; reconnect at login is app-managed (DEV-045).

**PANE-033 · Context menu: Network node and hosts** — `P2` · `partial` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Network node (Appendix A §5.19): Expand/Collapse · Open in New Tab/Window · Pin to Quick Access · Connect to Server…, Map Network Drive…, Disconnect Network Drive… · Network Settings… (`network.settings`, PANE-163) · Show Network. Host and share nodes: Appendix A §5.14 (Open, Connect As…, Map Network Drive…, Pin, Properties).
- Mac implementation: Host commands owned by DEV-041…DEV-047 and DEVICES-G1/G2.
- Notes: "Always available offline" (Offline Files) is not applicable.

**PANE-034 · Context menu: Trash node** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Appendix A §5.19 "Trash": Open group · Pin to Quick Access · Empty Trash… · Trash Settings… · Show Trash. Empty Trash asks for confirmation with the number of items (D-10) and runs as a cancellable job with progress; locked items are unlocked first; items that cannot be removed are reported by name.
- Mac implementation: `trash.empty` (`⇧⌘⌫`), `trash.settings` (opens Settings ▸ Files ▸ Delete and Trash, Appendix B §B.1.2). Emptying semantics: DEV-100.
- Notes: Windows "Properties" on the Recycle Bin maps to Trash Settings… (PANE-160 → DEV-101).

**PANE-035 · Context menu: Home, Gallery and cloud nodes** — `P2` · `partial` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Home: Open in New Tab, Open in New Window · Customize Home… · Show Home. Gallery: Open in New Tab, Open in New Window · Manage Collection… · Show Gallery. Cloud root: Open group · Pin to Quick Access · Download Now, Always Keep on This Device, Free Up Space (D-13; German „Jetzt laden“, „Immer auf diesem Gerät beibehalten“, „Speicherplatz freigeben“) · Open %@ (provider app), iCloud Settings… (iCloud only) · Copy as Path, Open in Terminal · Properties…. Commands that do not apply to a virtual node are hidden, not disabled.
- Mac implementation: `view.customizeHome`, `view.manageCollection`, `cloud.downloadNow`, `cloud.keepOnDevice`, `cloud.freeUpSpace`, `cloud.openProviderApp` (`NSWorkspace.urlForApplication(withBundleIdentifier:)`), `cloud.iCloudSettings`.
- Notes: Partial: provider-specific commands (View online, Version history, Manage backup) are replaced by "Open %@". Pin to Start n/a.

**PANE-036 · Context menu: empty pane area** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Secondary click below the last row (or on no row) shows the check items of Appendix A §5.19 "Pane background": Show Libraries, Show All Folders, Expand to Open Folder · Show Home, Show Gallery, Show This Mac, Show Network, Show Tags, Show Trash · Restore Default Section Order (PANE-169) · Restore Default Pinned Folders, Import Finder Sidebar Favorites… · Navigation Pane Settings…. Check marks reflect the current keys.
- Mac implementation: `NSOutlineView.menu` when `clickedRow == -1`.
- Notes: Windows 24H2 set plus the Mac additions.

**PANE-037 · Live updates of the tree** — `P0` · `full` · owner: ExplorerModel(NavigationTreeModel)
- Behaviour: The tree reflects folder creation, deletion and renames, volume mounts/unmounts/renames, device connection, pin changes from other windows and cloud root changes without a manual refresh, preserving selection, expansion and scroll position (a renamed selected folder stays selected). Changes are visible within 300 ms (§4.9). Network volumes, which deliver no remote change events, are re-listed every 10 s while an expanded node of that volume is visible. `view.refresh` (`⌘R`, `F5`) also re-lists the expanded nodes of the tree.
- Mac implementation: `DirectoryWatcher` (FSEvents, latency 0.1 s, coalesced `ChangeSet`) on expanded folders only; `VolumeService` notifications; stores are `@Observable` and shared by all windows. Row changes animate with `.effectFade` (no animation with Reduce Motion).
- Notes: —

**PANE-038 · Focus, accessibility and tooltips of the tree** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: The pane is one stop of the `F6` focus cycle (tab strip → navigation bar → command bar → navigation pane → content → right pane → status bar) and reachable with `⇥`. VoiceOver reads "<name>, level N, expanded/collapsed" plus the pin/eject/cloud state; virtual nodes have explicit labels. Truncated names show the full name as expansion tooltip; volume rows show "Space free: %@, Total size: %@" / „Freier Speicher: %@, Gesamtgröße: %@“; missing pins show their path.
- Mac implementation: `window.focusNextArea` / `window.focusPreviousArea`; `NSOutlineView` supplies outline/row/disclosure roles; `setAccessibilityLabel` for virtual nodes; the ⏏ button is a separate accessibility element "Eject %@" / „%@ auswerfen“; `allowsExpansionToolTips = true` plus `outlineView(_:toolTipFor:…)`.
- Notes: A11Y-G007, A11Y-G047.

**PANE-039 · Tree nodes as drag sources** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: Folder, pin, cloud and volume nodes can be dragged into the item list, other windows, tabs, the Dock or other apps (move/copy/alias per the PANE-026 modifiers). Virtual nodes (Home, Gallery, This Mac, Network, Libraries root, Trash) cannot be dragged. A section heading is dragged only within the pane (PANE-169). Dragging a pin out of the pane onto empty space does **not** unpin it (Windows; Finder would remove it). Volume nodes dropped into a folder create an alias (Windows creates a shortcut to the drive).
- Mac implementation: `outlineView(_:pasteboardWriterForItem:)` returns the `NSURL` for real folders and volumes, nil for virtual nodes; drag image = node icon + label.
- Notes: —

#### 6.5.3 Home page and Quick access

**PANE-040 · Home page layout and collapsible sections** — `P0` · `full` · owner: ExplorerBrowserUI(HomeViewController)
- Behaviour: Home ("Home" / „Start“) is a scrolling page of stacked sections. Default order (`navigation.home.sections`): **Recommended** (only when enabled, PANE-048), **Quick access** (tiles), **Tags** (shown automatically when tagged items exist, MAC-G025), **Favorites**, **Recent**, **Shared** (only when there are iCloud shared items, PANE-049). Each header has a chevron; the collapsed/expanded state of every section is remembered globally (Windows 2026 behaviour). Empty sections show a one-line hint instead of disappearing (Favorites: "After you've favorited some files, we'll show them here." / „Nachdem du Dateien zu den Favoriten hinzugefügt hast, werden sie hier angezeigt.“), except Recommended, Tags and Shared, which hide. Command bar on Home: New disabled, clipboard group for the selection, Sort, View, Filter (D-14), "…" (Appendix A §6.2). Keyboard: `←`/`→` on a focused section header collapse/expand it, `↩`/`Space` toggle; `⇥` moves between sections; arrow keys move inside a section.
- Mac implementation: `HomeViewController` (AppKit: one `NSCollectionView` with a compositional layout for the tile sections and `NSTableView`-backed list sections, so type-select, drag and drop and context menus match the item list) driven by `HomeModel` (`@Observable`). State `ui.home.expandedSections` (default all expanded). `view.customizeHome` "Customize Home…" / „Start anpassen …“ opens a sheet to reorder, show or hide sections (writes `navigation.home.sections`). Home has no `ViewSettings` (Appendix B §B.4).
- Notes: Reordering and hiding sections is a Mac extra (Windows order is fixed). Sections are accessibility groups with heading traits (A11Y-G010).

**PANE-041 · Quick access section (folder tiles)** — `P0` · `full` · owner: ExplorerBrowserUI(HomeViewController)
- Behaviour: Responsive grid of tiles: large folder icon (with contents preview when `view.icons.folderContentPreviews` is on), folder name, and the parent path (`~`-abbreviated) or the cloud status as subtitle. Pinned folders come first in pin order with a pin glyph; frequent folders follow (PANE-042) with a clock badge. Double-click or `↩` opens; `⌘`-click, middle-click open in a new tab, `⌥⌘`-click in a new window; `⌥↩` opens Properties. Tiles are drop targets (move/copy into the folder); dropping a folder on empty section space pins it; dragging tiles reorders pins; frequent tiles cannot be reordered. Context menus per Appendix A §5.17 (pinned tile, frequent tile).
- Mac implementation: `NSCollectionView` items with hover highlight on a rounded material; icons from `IconService`, folder peek composited from the first two `QLThumbnailGenerator` thumbnails. Data from `QuickAccessStore` and `RecentItemsStore`.
- Notes: Tile layout per Appendix C §C.2.2 (lines `name`, `location`; not sortable).

**PANE-042 · Frequent folders** — `P0` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: MacExplorer records a folder visit when a folder is shown in a tab for at least 2 s or an item inside it is opened. Score = Σ exp(−age / 7 days) over the visits. The highest-scoring folders that are not pinned and not removed (PANE-044) fill the Quick access section after the pins, up to `navigation.home.frequentFolderLimit` (default 10, range 0–50). Folders that no longer exist are dropped. Unpinning a folder that is still frequent keeps it as a frequent tile. With `privacy.showFrequentFolders` off (default on) no frequent folders are shown **and no visits are recorded**. The same data feeds `go.frequentFolders`, Go ▸ Recent Folders and the Dock menu.
- Mac implementation: `RecentItemsStore` (JSON, debounced writes, base directory injectable): `{bookmark, visits[], lastVisit, score}` plus a `hiddenFrequent` set. Optional one-time seeding from Finder's `FXRecentFolders` (read-only) on first launch.
- Notes: Windows 11's exact cap is not documented; the Windows 10 value 10 is used.

**PANE-043 · Pin to / Unpin from Quick Access everywhere** — `P0` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: Available for folders, volumes, network shares, cloud folders and virtual locations (Trash, Libraries, This Mac) from the item list, tree, Home tiles, breadcrumb segments, tabs, the File menu and the command bar "…" (current folder when nothing is selected). Several folders can be pinned at once; they are appended in selection order. The title switches to "Unpin from Quick Access" when every targeted folder is pinned; for a mixed selection it pins the unpinned ones. Files: disabled (use Add to Favorites). No limit on the number of pins.
- Mac implementation: `file.pinToQuickAccess` "Pin to Quick Access" / „An Schnellzugriff anheften“ (`⌃⌘T`, toggle) → `QuickAccessStore.pin(_:)` / `unpin(_:)`; registered with the window's `UndoCoordinator`.
- Notes: Mirroring pins to Finder's sidebar: MAC-G032.

**PANE-044 · Remove from Quick Access (frequent folders)** — `P1` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: On a frequent (not pinned) tile, "Remove from Quick Access" / „Aus Schnellzugriff entfernen“ hides the folder from the frequent list permanently, until the history is cleared (NAV-064) or `privacy.showFrequentFolders` is turned off and on again. The action is undoable with `⌘Z`. Not shown for pins (they use Unpin).
- Mac implementation: `file.removeFromQuickAccess` → `RecentItemsStore.hideFrequent(_:)`.
- Notes: —

**PANE-045 · Favorites section** — `P1` · `full` · owner: ExplorerStores(FavoritesStore)
- Behaviour: Any **file** can be added with "Add to Favorites" / „Zu Favoriten hinzufügen“ (context menu, File menu); the title switches to "Remove from Favorites" / „Aus Favoriten entfernen“ for favorites. Favorites appear on Home as a list with the columns Name, Date accessed (recent-use date) and Location, newest first; header click sorts. Favorites survive renames and moves; a missing target is shown dimmed with the state "Not available" and can be removed. Folders cannot be favorites (they are pinned). With `navigation.home.tagFavoriteFiles` on (default off) adding a favorite also applies the Finder tag "Favorite" / „Favorit“ through a `PropertyWriter` job.
- Mac implementation: `FavoritesStore` (file bookmarks, versioned JSON); command `file.addToFavorites` (toggle); columns per Appendix C §C.2.2 (`name` 300, `dateAccessed` 130, `location` 250); symbol `star`.
- Notes: Office.com/OneDrive favorites sync is not applicable.

**PANE-046 · Recent section** — `P0` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: A details list of recently opened files, newest first, up to `navigation.home.recentFileLimit` entries (default 20, range 5–100). Columns (D-28): **Name** (icon, name, tag dots), **Date accessed** (the recent-use date), **Location** (parent folder, `~`-abbreviated, full path as tooltip); the header menu adds Date modified, Type, Size, Tags, Times opened. Header click sorts (Mac extra); the default order returns when the page is reopened. Sources: files opened from any app within the last 30 days (Spotlight) when `privacy.includeOtherAppsRecents` is on, plus every file opened from MacExplorer (also on non-indexed and network volumes). Folders, applications and executables are excluded. Entries removed by the user (PANE-047) or older than the recents baseline set by Clear History stay hidden until the file is opened again. With `privacy.showRecentFiles` off (default on) the section is hidden and nothing is recorded. Offline or missing files are dimmed. `⌦`/`⌘⌫` on a row move the **file** to the Trash (Windows); removing only the entry is menu-only.
- Mac implementation: `NSMetadataQuery` with `kMDItemLastUsedDate >= now − 30 days`, scope `NSMetadataQueryUserHomeScope` plus indexed mounted volumes, sorted by `kMDItemLastUsedDate` descending, live via `NSMetadataQueryDidUpdate`, merged with MacExplorer's own open records in `RecentItemsStore`; `dateAccessed` VL source = the newer of both (Appendix C §C.1.2). When Spotlight indexing is off for the home volume (`mdutil -s`), a footnote says "Recent files from other apps need Spotlight indexing." / „Zuletzt verwendete Dateien anderer Apps benötigen die Spotlight-Indizierung.“ Command `go.recents` (`⇧⌘F`) opens Home with this section focused; the Go menu owner NAV-076 specifies it, and there is no separate Recents location (plan §4.3 has no `recents` case).
- Notes: The research's "Last opened" + "Date modified" column set is superseded by D-28. Office.com items and the Activity column are not applicable.

**PANE-047 · Remove from Recent** — `P1` · `full` · owner: ExplorerStores(RecentItemsStore)
- Behaviour: "Remove from Recent" / „Aus „Zuletzt verwendet“ entfernen“ hides the selected entries (multiple selection supported) without touching the files; undoable with `⌘Z`. An entry reappears when the file is opened again after the removal (its last-use date is newer than the removal date).
- Mac implementation: `file.removeFromRecent` → `RecentItemsStore.hideRecent(bookmark, hiddenAt:)`; `kMDItemLastUsedDate` itself cannot be reset.
- Notes: No keyboard shortcut by design (⌦ trashes the file, Appendix A §5.17).

**PANE-048 · Recommended section** — `P2` · `partial` · owner: ExplorerModel(HomeModel)
- Behaviour: Off by default (`privacy.showRecommended = false`). When on, a horizontally scrolling row of cards at the top of Home (above Quick access): thumbnail, name and a reason line — "You opened this often" / „Du hast diese Datei oft geöffnet“ (use count ≥ 3 within 14 days), "Recently downloaded" / „Kürzlich geladen“ (Downloads, downloaded within 7 days), "Shared with you" / „Mit dir geteilt“ (iCloud shared items, only with `privacy.includeICloudFiles`). At most 8 cards; context menu per Appendix A §5.17 (Open, Open File Location, Remove from Recent).
- Mac implementation: Spotlight `kMDItemUseCount`, `kMDItemLastUsedDate`, `kMDItemDownloadedDate`/`kMDItemWhereFroms`; iCloud sharing keys (`ubiquitousSharedItemCurrentUserRole`). Reason lines are fixed localized templates.
- Notes: Partial: no Microsoft Graph signals. FoundationModels-generated reasons are not part of 1.0.

**PANE-049 · Shared section and activity (iCloud)** — `P2` · `partial` · owner: ExplorerModel(HomeModel)
- Behaviour: With `privacy.includeICloudFiles` on (default on), a "Shared" / „Geteilt“ section lists iCloud Drive items shared with or by the user, with the columns Name, Shared by, Date modified, Location (Appendix C §C.2.2), newest first; hidden when there are none. The Shared by value reads "Shared by %@" / „Geteilt von %@“ or "You" / „Du“.
- Mac implementation: `ubiquitousItemIsShared`, `ubiquitousSharedItemCurrentUserRole`, `ubiquitousSharedItemOwnerNameComponents`, `ubiquitousSharedItemMostRecentEditorNameComponents` via `CloudStatusService`, with a Spotlight query over iCloud Drive for candidates.
- Notes: Partial: Microsoft 365 activity and people cards are not applicable. Shared-item badges: DEV-070.

**PANE-050 · Privacy settings for Home** — `P1` · `full` · owner: ExplorerModel(HomeModel)
- Behaviour: Settings ▸ Privacy ▸ Home: "Show recently used files" (`privacy.showRecentFiles`, on), "Show frequently used folders" (`privacy.showFrequentFolders`, on), "Include files opened in other apps" (`privacy.includeOtherAppsRecents`, on), "Include iCloud Drive recents and shared files" (`privacy.includeICloudFiles`, on), "Show recommended section" (`privacy.showRecommended`, off), followed by [Clear MacExplorer History…] (NAV-064). Turning a switch off hides the section immediately in every window and stops recording that kind of history; turning frequent folders back on also resets the removed-frequent exclusions (Windows).
- Mac implementation: Keys from Appendix B §B.2.4 observed by `HomeModel` and `RecentItemsStore`.
- Notes: The settings rows are also specified by VIEW-093…VIEW-095.

**PANE-051 · Clear File Explorer history** → specified in the Navigation area: NAV-064 (`tools.clearHistory`, also in Settings ▸ Privacy; confirmation per D-10 and Appendix B §B.1.4; it sets the recent-files baseline used by PANE-046 and clears the frequent folders and their exclusions, PANE-042/PANE-044). VIEW-096 is a cross-reference to this entry.

**PANE-052 · Home search scope** → specified in the Search area: SRCH-014 (placeholder "Search Home" / „Start durchsuchen“; results grouped like Home).

**PANE-053 · Home item actions** — `P0` · `full` · owner: ExplorerBrowserUI(HomeViewController)
- Behaviour: Every Home item is fully interactive: open (double-click, `↩`), Open With ▸, Open File Location (navigates the tab to the parent folder and selects the file), Quick Look (`Space`), Share ▸, Copy as Path, Tags, Properties… (`⌘I`, `⌥↩`), drag out to folders, tabs and other apps (copy across volumes, move on the same volume, per PANE-026 modifiers), `⌘`-click/middle-click on folder tiles for a new tab. Context menus exactly per Appendix A §5.17 (pinned tile, frequent tile, favorite, recent item, recommended card, section headers, Home background).
- Mac implementation: `file.openFileLocation` "Open File Location" / „Dateipfad öffnen“ (`⌥⌘R`; Finder preset `⌘R`; specified by NAV-125), selection handed to the target tab's `SelectionModel`; drag sources write `NSURL`.
- Notes: Research `⌘R` for Open File Location is superseded (`⌘R` = Refresh, Appendix A §7 row 8).

**PANE-054 · Home view options and sorting** — `P2` · `full` · owner: ExplorerBrowserUI(HomeViewController)
- Behaviour: Layouts on Home are fixed (tiles for Quick access, details lists for Favorites, Recent, Shared); the layout commands and status-bar view buttons are disabled on Home. Favorites, Recent and Shared can be sorted by header click (Mac extra); there is no grouping. The Filter menu filters all Home lists by kind (D-14).
- Mac implementation: `view.layout*` validation returns disabled for `Location.home`; `view.filterMenu` applies the kind predicates to the Home lists.
- Notes: Windows applies View only in a limited way on Home.

**PANE-055 · AI assistance on Home and Details** → specified in the Devices area: DEV-130 (AI Actions ▸ submenu, `tools.intelligenceMenu`, `tools.summarize`; a summary result is shown in the details pane "Summary" section defined in PANE-071).

**PANE-056 · Landing page (Open File Explorer to)** → specified in the Navigation area: NAV-120 (`general.startLocation`, default Home).

#### 6.5.4 Gallery

**PANE-057 · Gallery view (photo timeline)** — `P1` · `full` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: Shows every picture and video of the collection folders (PANE-058) as a justified grid (each row scaled to the full width, each thumbnail keeps its aspect ratio after EXIF orientation, rounded 4 pt corners, **no file names**), newest first, grouped by month with sticky headers ("September 2026" / „September 2026“, localized month names). Hover tooltip: name · date · dimensions. Selection: click, `⌘`-click, `⇧`-click, rubber band, `⌘A`; item check boxes when `view.itemCheckBoxes` is on. The scroll position is kept when the Gallery is reopened in the same tab. Right-to-left layouts mirror the grid and the scrubber. Command bar: the base layout plus "Collection ▾" and "Add Phone Photos…" (Appendix A §6.2).
- Mac implementation: `NSCollectionView` with a custom `NSCollectionViewLayout` (rows of target height = `ui.gallery.thumbnailSize`; aspect ratios from ImageIO pixel sizes, cached); section headers by `Calendar.dateComponents([.year, .month])`; thumbnails from `ThumbnailService` (`QLThumbnailGenerator`, memory cache), prefetching via `NSCollectionViewPrefetching`. Keys: `Home`/`End` jump to newest/oldest, `PgUp`/`PgDn` page (Appendix A §3.1).
- Notes: `Space` opens Quick Look instead of toggling selection (Appendix A §3.1). VIEW-016, A11Y-G005.

**PANE-058 · Gallery collection and Collection filter** — `P1` · `full` · owner: ExplorerModel(GalleryModel)
- Behaviour: The collection defaults to Pictures, Desktop and Downloads (§5.5; ≠ Windows Pictures library only). Subfolders are included recursively; packages (e.g. `.photoslibrary`) are skipped. The "Collection ▾" menu lists "All Collections" / „Alle Sammlungen“ followed by one entry per collection folder (check mark on the active filter) and "Manage Collection…". Choosing a folder narrows the grid to it; the choice is kept per tab. Optional source: the Photos library (`navigation.gallery.includePhotosLibrary`, default off) whose assets offer only Open in Photos, Export and Share.
- Mac implementation: `navigation.gallery.collection` (bookmarks, `†` not reset by Restore Defaults), per-tab `galleryCollectionFilter`; content from `NSMetadataQuery` (`kMDItemContentTypeTree` conforms to `public.image` or `public.movie`, `searchScopes` = the collection) with a crawler fallback (`FileManager.enumerator` + `UTType.conforms(to:)`) for non-indexed volumes. PhotoKit (`PHPhotoLibrary.requestAuthorization(for: .readWrite)`, `PHCachingImageManager`) only when the Photos source is on (`NSPhotoLibraryUsageDescription`). Commands `view.galleryCollection` (dynamic list), `view.manageCollection`.
- Notes: Deviation documented (Appendix B open issue 2).

**PANE-059 · Manage Collection sheet** — `P1` · `full` · owner: ExplorerDialogsUI(ManageCollectionSheet)
- Behaviour: Sheet "Manage Collection" / „Sammlung verwalten“ with the explanation "Folders you include appear in the Gallery. Their files stay where they are." / „Eingeschlossene Ordner erscheinen im Katalog. Ihre Dateien bleiben, wo sie sind.“, a list of folders (icon, name, path), [+] (folder chooser, multiple selection) and [−] (disabled when one folder remains), [Cancel] [OK]. OK restarts the Gallery query; duplicates and subfolders of already included folders are accepted but not listed twice.
- Mac implementation: SwiftUI sheet in `NSHostingController`; `NSOpenPanel` (`canChooseDirectories = true`, `allowsMultipleSelection = true`); writes `navigation.gallery.collection`. Also reachable from Settings ▸ Navigation ▸ Gallery [Manage Collection…].
- Notes: —

**PANE-060 · Timeline scrubber** — `P1` · `full` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: A vertical timeline at the trailing edge with proportional year and month marks, shown once the content scrolls. Hovering shows a month/year label bubble; clicking or dragging scrolls the grid to that month. VoiceOver exposes it as an adjustable element whose value is the month ("March 2025" / „März 2025“); increment/decrement moves one month.
- Mac implementation: Overlay `NSView` independent of the scroller; marks from the layout's section offsets; drag maps y to a section and calls `scrollToItems(at:scrollPosition: .top)`; label bubble on a glass capsule; `accessibilityRole = .slider`.
- Notes: Mirrors to the leading edge in right-to-left layouts.

**PANE-061 · Thumbnail size in Gallery** — `P1` · `full` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: Row height 80–400 pt (default 180 pt), changed continuously with `⌘`+scroll wheel, pinch, `view.zoomIn` (`⌘+`) / `view.zoomOut` (`⌘−`), and the status-bar size slider when shown. The value is global and persists. Thumbnails are regenerated only when the size grows beyond the cached pixel size.
- Mac implementation: `ui.gallery.thumbnailSize`; `magnify(with:)`; status bar slider per `view.statusBar.iconSizeSlider` / `view.statusBarZoomSlider` (PANE-104).
- Notes: See the open issue on the slider default.

**PANE-062 · Gallery ordering by date taken** — `P1` · `full` · owner: ExplorerModel(GalleryModel)
- Behaviour: Items are ordered by the `date` property: images by Date taken (EXIF `DateTimeOriginal` with `OffsetTimeOriginal`), videos by Media created, falling back to Date created; newest first. The Sort menu in Gallery offers Date Taken (Newest First) (default), Date Taken (Oldest First), Date Modified, Name; month headers follow the chosen date.
- Mac implementation: `ui.gallery.sort` (dateTakenNewest · dateTakenOldest · dateModified · name); dates from Spotlight `kMDItemContentCreationDate`, ImageIO EXIF, `AVURLAsset.load(.creationDate)`, cached per file identity and modification date. Grouping by `date` MONTH (Appendix C §C.3.8).
- Notes: Windows' order is fixed; the extra sort orders are Mac extras.

**PANE-063 · Videos in Gallery** — `P2` · `full` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: Videos appear in the timeline with a `play.fill` badge; the duration capsule ("1:23") is shown when `view.icons.videoDurationBadge` is on (default off). Double-click plays the video in the default app. With `navigation.gallery.playVideosOnHover` (default off) hovering plays a muted preview; Reduce Motion disables it.
- Mac implementation: Poster frames from `QLThumbnailGenerator`; duration from `kMDItemDurationSeconds` or `AVURLAsset.load(.duration)`; hover playback in an `AVPlayerLayer`.
- Notes: —

**PANE-064 · Add Phone Photos** — `P2` · `partial` · owner: ExplorerDialogsUI(AddPhonePhotosSheet)
- Behaviour: "Add Phone Photos…" / „Telefonfotos hinzufügen …“ opens a sheet with three choices: "Show the Photos Library (iCloud Photos)" (turns on the Photos source, PANE-058), "Import from a Connected iPhone or Camera" (ImageCaptureCore import into a folder of the collection, default `~/Pictures/Imported`), "Take Photo with iPhone" (Continuity Camera; the image is saved into `~/Pictures/Imported`).
- Mac implementation: `image.addPhonePhotos`, `image.importFromDevice` (system Continuity Camera items via `NSMenuItem.importFromDeviceIdentifier`); `ICDeviceBrowser`, `ICCameraDevice.requestDownloadFile`.
- Notes: Partial: different mechanism for the same goal; no OneDrive Camera Roll QR flow.

**PANE-065 · Gallery commands and context menu** — `P1` · `full` · owner: ExplorerCore(ContextMenuLayout)
- Behaviour: Context menu of a Gallery item per Appendix A §5.27: Open group · Rotate Left, Rotate Right, Set as Desktop Picture · Cut/Copy/Paste group · Share ▸, Copy as Path, Add to Favorites · Open File Location · AI Actions ▸ · Tags · Quick Actions ▸ · More Options ▸ · Move to Trash, Properties…. Rotation is lossless (orientation metadata) where the format allows it; other formats are re-encoded after a confirmation. The image contextual group of the command bar (Set as Desktop Picture, Rotate Left, Rotate Right) appears when only images are selected.
- Mac implementation: `image.rotateLeft`, `image.rotateRight` (no default shortcut), `image.setDesktopPicture`, `tools.quickActions`, `file.openFileLocation`; semantics owned by DEV-144, DEV-145.
- Notes: The research proposal `⌥⌘L`/`⌥⌘R` is not adopted (Appendix A §7 row 44).

**PANE-066 · Gallery live updates, cloud files, performance** — `P1` · `full` · owner: ExplorerModel(GalleryModel)
- Behaviour: Added, changed and removed photos appear without refresh; `view.refresh` restarts the query. Cloud-only files show the provider thumbnail (never downloading the file) with a cloud badge. With 100,000 items scrolling stays at 60 fps with placeholder-first thumbnails and the decoded thumbnail memory stays below 256 MB.
- Mac implementation: `NSMetadataQueryDidUpdate` (added/changed/removed) or `DirectoryWatcher` for crawled sources; dataless check via `ubiquitousItemDownloadingStatus` before any content read; `NSCache` with `totalCostLimit` 256 MB and downsampled CGImages (`kCGImageSourceThumbnailMaxPixelSize`).
- Notes: Hydration safety rules: DEV-067.

**PANE-067 · Opening Gallery items** — `P1` · `full` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: Double-click or `↩` opens the item in its default app. `Space` opens Quick Look; with one item selected, `←`/`→` in the panel move to the previous/next item of the Gallery in timeline order (the grid selection follows); with several selected, the panel pages through the selection.
- Mac implementation: `file.open`, `file.quickLook` with the `QuickLookPanelController` data source in timeline order (MAC-G002).
- Notes: —

**PANE-068 · Gallery in system file dialogs** — `P2` · `n/a` · owner: ExplorerBrowserUI(GalleryViewController)
- Behaviour: Not applicable: third-party apps cannot add locations to the system `NSOpenPanel`/`NSSavePanel` of other apps. Closest alternative: the Photos (Media) section that the system panels already show, and the Gallery inside MacExplorer itself.
- Mac implementation: —
- Notes: Documented in docs/FEATURES.md.

#### 6.5.5 Details pane

**PANE-069 · Details pane toggle, placement, exclusivity** — `P0` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The details pane ("Details pane" / „Detailbereich“) docks at the trailing edge of the window, below the chrome rows and above the status bar. It is toggled with View ▸ Details Pane, the command bar "Details" button (pressed state while shown) and `⌥⌘I`. It is **mutually exclusive** with the preview pane: turning one on turns the other off, unless `view.preview.showWithDetailsPane` is on (default off), which stacks the details pane above the preview pane. The on/off state is global (all windows update); the width is resizable (220–600 pt, default 300 pt), remembered for new windows, each open window keeps its own width. It follows the selection of the active tab with a 100 ms debounce.
- Mac implementation: Trailing `NSSplitViewItem(inspectorWithViewController:)` hosting either `DetailsPaneView` (SwiftUI in `NSHostingController`), `PreviewPaneViewController`, or a vertical split of both. Command `view.detailsPane` (`⌥⌘I`, hidden `⌥⇧⌘P`, Windows Alt+Shift+P); `ui.rightPane` (none · details · preview, default none); `ui.detailsPane.width`; per window `rightPaneWidth`.
- Notes: `⌥⇧P` cannot be used (types a character). VIEW-081, A11Y-G016.

**PANE-070 · Details pane header and actions** — `P0` · `partial` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: For one selected item: a large thumbnail (Quick Look thumbnail at twice the pane width, icon while loading or when none exists), the name (with extension unless hidden, selectable; double-click starts rename), the subtitle "type · size", and a button row **Open**, **Share**, **Quick Look**, **Properties…**. Share opens the system share picker anchored to the button (AirDrop, Mail, Messages, iCloud collaboration where the system offers it). Buttons are disabled when the action is not possible (for example Open on a missing target).
- Mac implementation: `ThumbnailService` (`QLThumbnailGenerator`, `.thumbnail` representation); `share.share` → `NSSharingServicePicker(items:).show(relativeTo:of:preferredEdge:)`; `file.open`, `file.quickLook`, `file.properties`.
- Notes: Partial: Microsoft 365 "Copy link"/"Manage access" are not applicable; iCloud collaboration comes only through the system share picker.

**PANE-071 · Details pane properties** — `P0` · `full` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: Below the header, grouped sections (General, Content, Origin, Camera, Media, Sharing and sync, Activity, Git, Volume, Trash item, Network) show label/value pairs. Which properties appear, in which order, is defined per item family by Appendix C §C.2.4 (first matching family wins; empty values omitted except editable ones, which show placeholders). Location is a clickable path that navigates the tab. Values are selectable; the context menu of a row offers Copy ("Label: value"). Values load asynchronously by cost tier (Appendix C §C.0.3); T3 values fade in without re-layout. When an AI summary was requested (DEV-135) a "Summary" / „Zusammenfassung“ section at the top shows it with a [Copy] button.
- Mac implementation: `DetailsPaneModel` in ExplorerModel resolves `PropertyKey`s through `PropertyCatalog` and the providers of ExplorerFileSystem (`URLResourceValues`), ExplorerSearch `MetadataProvider` (Spotlight, ImageIO, AVFoundation, PDFKit, OOXML, mail headers), ExplorerSystem (cloud, Git, volumes); formatting per Appendix C §C.4 (sizes D-02, dates D-22). Two-column `Grid` with trailing-aligned secondary labels.
- Notes: The Windows 2026 regrouping corresponds to the section order of §C.0.4.

**PANE-072 · Details pane Activity section** — `P2` · `partial` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: An "Activity" / „Aktivität“ section with up to 5 entries, newest first: "Last edited by %@, %@" (iCloud shared items), "You opened this %@" / „Du hast dies %@ geöffnet“ (Date last opened), "Downloaded from %@ on %@" / „Von %@ geladen am %@“ (Where from, Date downloaded), "Version saved %@" / „Version gesichert %@“ (document versions). Hidden when no entry exists.
- Mac implementation: `lastEditedBy`, `dateLastOpened`, `whereFrom`, `dateDownloaded`, `useCount` (Appendix C), `NSFileVersion.otherVersionsOfItem(at:)` via `FileVersionService`; relative times via `RelativeDateTimeFormatter`.
- Notes: Partial: no Microsoft Graph activity.

**PANE-073 · Details pane Related section** — `P2` · `partial` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: A "Related" / „Verwandt“ section with up to 5 items that navigate and select on click: files with the same base name in the same folder (`IMG_1234.HEIC` + `IMG_1234.MOV`, `.psd` + `.png` exports), and for Mail attachments an "Open Original Email" / „Original-E-Mail öffnen“ link when Where from contains a `message:` URL. Hidden when empty.
- Mac implementation: Sibling lookup in the loaded folder contents (no extra I/O); `NSWorkspace.open(messageURL)`.
- Notes: Partial: Microsoft Graph insights are not applicable.

**PANE-074 · Details pane share status and Share button** — `P1` · `partial` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: A status line with `person.2`: iCloud items "Shared by you" / „Von dir geteilt“, "Shared by %@" / „Geteilt von %@“ followed by " · " and the permission ("You can make changes" / „Du kannst Änderungen vornehmen“ or "View only" / „Nur anzeigen“, D-75; this is the details-pane line of DEV-070, which owns the strings, so there is only one set); folders shared over SMB from this Mac "Shared on the network as “%@”" / „Im Netzwerk als „%@“ freigegeben“; otherwise "Not shared" / „Nicht geteilt“. The Share button is PANE-070's.
- Mac implementation: `ubiquitousItemIsShared`, `ubiquitousSharedItemCurrentUserRole`, `ubiquitousSharedItemCurrentUserPermissions`, owner name; SMB share points from `sharing -l`; property `sharingStatus`, `sharedBy` (Appendix C §C.1.16).
- Notes: Partial: iCloud and SMB only.

**PANE-075 · Details pane editable properties** — `P1` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: Editable fields show placeholders when empty ("Add a tag" / „Tag hinzufügen“, "Add an author" / „Autor hinzufügen“, "Add comments" / „Kommentare hinzufügen“, "Add a title" / „Titel hinzufügen“). Clicking a value edits it inline; the rating is five clickable stars. **Save** and **Cancel** buttons appear at the bottom as soon as a value changed; `↩` saves, `⎋` cancels. Saving writes into the file (or its metadata) atomically, keeps extended attributes, tags and the creation date, is undoable with `⌘Z` and reports failures with the item name ("The property couldn't be saved because the file is read-only." / „Die Eigenschaft konnte nicht gesichert werden, da die Datei schreibgeschützt ist.“). Fields are read-only on read-only volumes, locked files, and formats without a writer. Coverage (D-24, D-25, D-26): **Tags** = Finder tags (with autocomplete from the tag registry); **Comments** = Finder comment (the embedded comment is shown read-only as fallback); **Rating** = XMP `xmp:Rating` for images, the Spotlight rating attribute for other files; **Title/Subject/Authors/Keywords** for PDF (PDFKit) and images (ImageIO, lossless for JPEG); **Date taken** and GPS for images (EXIF); audio fields (Title, Contributing artists, Album, Album artist, Year, #, Genre, Composers) for M4A (AVFoundation); **P2**: MP3 (own ID3v2.4 writer), OOXML core properties (own ZIP rewriter on the Compression framework), FLAC (Vorbis comment writer).
- Mac implementation: Every save is a `PropertyWriter` job of `FileOperationEngine` (temporary file in the same directory + `FileManager.replaceItemAt`; tags via `NSURL.setResourceValue(_:forKey: .tagNamesKey)`; Finder comment via the `com.apple.metadata:kMDItemFinderComment` xattr, plus an Apple Event to Finder when the user granted Automation for Finder, so Finder's Get Info shows it; images via `CGImageDestinationCopyImageSource` with merged `CGImageMetadata`; PDF via `PDFDocument.documentAttributes` + `write(to:)`; M4A via `AVAssetExportSession` passthrough with metadata). Editable keys per Appendix C "Edit" column; the rating control is an `NSLevelIndicator` (rating style) exposed as a slider.
- Notes: The Windows 11 modern pane is read-only; this restores the Windows 10 behaviour. No third-party code (D-31: no TagLib, no ZIPFoundation).

**PANE-076 · Details pane multiple selection and batch edit** — `P1` · `full` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: With several items selected: header "%lld items selected" / „%lld Objekte ausgewählt“ with a fan of the first three thumbnails; then total size of the selected files (folders are summed in the background, cancellable, with "Calculating…" / „Wird berechnet …“), the Date modified range ("9/1/2026 – 9/25/2026"), and the common values of the family's editable properties; differing values show "Multiple values" / „Mehrere Werte“. Editing a common field writes it to every selected file that supports it: one progress sheet, per-file error list, one undo group. For mixed types only the intersection of editable keys is offered.
- Mac implementation: Aggregation off the main actor on the selection snapshot; batch writes as one `PropertyWriter` job with multiple targets.
- Notes: Windows 11 shows only the count; this restores Windows 10 behaviour.

**PANE-077 · Details pane: folder or nothing selected** — `P1` · `full` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: Folder selected: icon, name, Type "Folder" / „Ordner“, Location, Date modified, Date created, Size, Items (Contains), Tags, Comments, sharing status. On local volumes the size is computed automatically and counts up while computing ("Calculating…" first); on network volumes a "Calculate" / „Berechnen“ link starts it. Nothing selected: the current folder's icon and name, the number of items in the view ("%lld items" / „%lld Objekte“) and the free space of its volume ("%@ available" / „%@ verfügbar“).
- Mac implementation: `FolderSizeCalculator` (async, cancellable on selection change; hard links counted once); `itemCount` and `freeSpace` properties (Appendix C §C.2.4 rows Folder and Nothing selected).
- Notes: Windows shows no folder size here; the automatic local computation is a Mac extra with a network-volume guard (VIEWS-G273).

**PANE-078 · Details pane: volume selected** — `P1` · `full` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: Volume icon, name, Type (Internal Disk, External Disk, Disk Image, Network Volume, Optical Disc), File system, a capacity bar with "%@ free of %@" / „%@ frei von %@“ (the bar turns red above 90 % use), Encryption status, Protocol (network), Mount point, and the buttons [Eject] (ejectable volumes) and [Properties…] (German [Auswerfen] [Eigenschaften …]).
- Mac implementation: Properties `type`, `fileSystem`, `totalSize`, `freeSpace`, `encryptionStatus`, `protocol`, `mountPoint` from `VolumeService` (Appendix C §C.1.18); `drive.eject`, `file.properties`.
- Notes: —

**PANE-079 · Details pane: Trash items, network hosts** — `P2` · `full` · owner: ExplorerChromeUI(DetailsPaneView)
- Behaviour: Trash item: Original Location, Date Deleted, Size, Item type, plus a [Restore] / [Wiederherstellen] button (restores to the original location with the operations engine's conflict handling). Network host: Category, Services, IP address, Model, Network location, plus [Connect] / [Verbinden] (or [Disconnect] for connected shares). Home/Recent items show the real file's details with its real location.
- Mac implementation: `originalLocation`, `dateDeleted` from `TrashInventory` (ledger, then Finder `.DS_Store` put-back records); `trash.restore`; host properties from `NetworkBrowser` (Appendix C §C.1.22).
- Notes: See the open issue on "Put Back" vs "Restore".

**PANE-080 · Details pane thumbnails of cloud-only files** — `P1` · `full` · owner: ExplorerPreview(ThumbnailService)
- Behaviour: For dataless (cloud-only) files the header thumbnail comes from the provider without downloading the file; while loading, a placeholder is shown; if the provider offers none, the file icon with a cloud badge is used. No content-derived (T3) property is read from a dataless file.
- Mac implementation: `QLThumbnailGenerator` (uses the File Provider thumbnail extension); check `ubiquitousItemDownloadingStatus` before any `CGImageSource`/content access.
- Notes: DEV-067.

#### 6.5.6 Preview pane

**PANE-081 · Preview pane toggle, placement, state** — `P0` · `full` · owner: ExplorerChromeUI(ExplorerWindowController)
- Behaviour: The preview pane ("Preview pane" / „Vorschaubereich“) occupies the same trailing split item as the details pane and is mutually exclusive with it (PANE-069). Toggled with View ▸ Preview Pane, the command bar View ▸ Show, and `⇧⌘P`. The on/off state is global and persists; the width is 220–900 pt (default 360 pt), remembered for new windows. It previews the selected item of the active tab; selection changes are debounced by 100 ms and cancel the previous rendering before the next one starts. With nothing selected it shows "Select a file to preview." (PANE-094).
- Mac implementation: **Chrome part** (ExplorerChromeUI, the "preview pane host" of plan §4.2): the trailing `NSSplitViewItem(inspectorWithViewController:)` of PANE-069 hosts the pane; `ExplorerWindowController` performs the toggle and the exclusivity with the details pane (and the stacked layout with `view.preview.showWithDetailsPane`), persists `ui.rightPane` (none · details · preview) and `ui.previewPane.width`, and hands the active tab's selection to the pane after the 100 ms debounce (the same rule as PANE-069). Command `view.previewPane` (`⇧⌘P`, Windows Alt+P). **Rendering part** (ExplorerPreview): `PreviewPaneViewController` receives the item from the host, chooses the renderer through `PreviewProviderRegistry` from the item's `UTType`, runs each render as a cancellable `Task` and cancels the running render before it starts the next one; renderers, states and performance are PANE-082…PANE-099.
- Notes: `⌥P` types "π" and cannot be used. Coexistence with the Quick Look panel: MAC-G011. VIEW-082.

**PANE-082 · Image preview** — `P0` · `full` · owner: ExplorerPreview(ImagePreviewProvider)
- Behaviour: Fit to the pane keeping the aspect ratio (never upscaled beyond 100 %), EXIF orientation applied, checkerboard behind transparency. Formats: JPEG, PNG, GIF and APNG (animated), TIFF (multi-page with a page stepper "Page %lld of %lld" / „Seite %lld von %lld“), BMP, ICO/ICNS, HEIC/HEIF, AVIF, WebP (animated), JPEG XL, PSD (flattened), OpenEXR, DNG and camera RAW, TGA, SVG (PANE-091), EPS/PDF (PANE-084). A small overlay shows dimensions and color profile. Pinch or `⌘`-scroll zooms (Mac extra); double-click opens the file in its default app.
- Mac implementation: ImageIO `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceThumbnailMaxPixelSize` = pane size × backing scale, `kCGImageSourceCreateThumbnailWithTransform`; animation via `CGAnimateImageAtURLWithBlock`; RAW through ImageIO embedded previews (full decode with `CIRAWFilter` only on zoom); profile from `kCGImagePropertyProfileName`.
- Notes: Windows has no zoom; Windows needs Store codecs for HEIC/WebP/AVIF/RAW.

**PANE-083 · Text and source code preview** — `P0` · `full` · owner: ExplorerPreview(TextPreviewProvider)
- Behaviour: Plain text and source files render in a selectable, scrollable monospaced view (SF Mono 11 pt) with optional line numbers and word wrap (toggles in the pane's bar), syntax highlighting for the 40 most common languages (theme adapts to light/dark), and a header bar showing language, encoding, line endings (LF/CRLF/CR) and line count. JSON and XML can be pretty-printed ("Format" toggle). Only the first 2 MB are read; larger files show "Preview truncated: showing the first %@ of %@. Open the file to see everything." / „Vorschau gekürzt: Die ersten %@ von %@ werden angezeigt. Öffne die Datei, um alles zu sehen.“. Files with NUL bytes in the first 8 KB are treated as binary and shown as a hex dump (Mac extra) instead of garbage text.
- Mac implementation: `NSTextView` (TextKit 2, non-editable); encoding detection with `NSString.stringEncoding(for:encodingOptions:convertedString:usedLossyConversion:)` (candidates UTF-8, UTF-16 with BOM, Windows-1252, ISO-8859-1) honouring the `com.apple.TextEncoding` xattr; own regex tokenizer for highlighting (no tree-sitter, D-31); `JSONSerialization` `.prettyPrinted`, `XMLDocument(…).xmlData(options: .nodePrettyPrint)`; hex view in an `NSTableView`.
- Notes: PowerToys Monaco parity; `⌘A`/`⌘C` copy text while the pane has focus (PANE-098).

**PANE-084 · PDF preview** — `P0` · `full` · owner: ExplorerPreview(PDFPreviewProvider)
- Behaviour: Continuous scrolling pages with page breaks, auto-scaled to the width, text selection and copy, page indicator "Page %lld of %lld", a bottom toolbar shown on hover (zoom out, zoom in, fit width, page n/N), optional thumbnail strip, and search with `⌘F` while the pane has focus. Password-protected PDFs show a password field ("This PDF is locked." / „Dieses PDF ist geschützt.“) and unlock on ↩. The file is never modified.
- Mac implementation: PDFKit `PDFView` (`autoScales`, `.singlePageContinuous`, `displaysPageBreaks`), `PDFThumbnailView`, `PDFDocument.findString(_:withOptions:)`, `unlock(withPassword:)`; loaded off the main actor.
- Notes: Downloaded PDFs preview automatically (Windows 2026 behaviour, PANE-095).

**PANE-085 · Office and iWork preview** — `P0` · `full` · owner: ExplorerPreview(QuickLookPreviewProvider)
- Behaviour: Word (`.doc`, `.docx`), Excel (`.xls`, `.xlsx`, with sheet tabs), PowerPoint (`.ppt`, `.pptx`, with slide navigation), RTF/RTFD, Pages, Numbers, Keynote, OpenDocument and every other type for which a Quick Look preview extension is installed render inside the pane with the Quick Look controls; no Office installation is required.
- Mac implementation: `QLPreviewView(frame:style: .normal)`, `previewItem = url as NSURL`, `refreshPreviewItem()` on change, `shouldCloseWithWindow = false`, `close()` on teardown; the generic fallback provider for any `UTType` Quick Look can preview.
- Notes: Windows needs Office installed.

**PANE-086 · HTML, MHT and web archive preview** — `P1` · `full` · owner: ExplorerPreview(WebPreviewProvider)
- Behaviour: `.htm`, `.html`, `.webarchive`, `.mht`/`.mhtml` render with JavaScript disabled and all network loads blocked; the banner "Remote content and scripts are blocked in the preview." / „Externe Inhalte und Skripte sind in der Vorschau blockiert.“ offers [Load Remote Content] (per file, for the session). Links do not navigate; `⌘`-click opens them in the default browser. Quarantined files first show the warning of PANE-095 with [Preview Anyway].
- Mac implementation: `WKWebView` with `defaultWebpagePreferences.allowsContentJavaScript = false`, a `WKContentRuleList` blocking `^https?://` and `file:` outside the file's folder, `loadFileURL(_:allowingReadAccessTo:)` the parent folder, `WKNavigationDelegate` cancelling navigations; web archives via `load(_:mimeType: "application/x-webarchive"…)`; MHT converted in memory to a web archive by an own RFC 2557 parser.
- Notes: —

**PANE-087 · Video and audio preview** — `P0` · `full` · owner: ExplorerPreview(MediaPreviewProvider)
- Behaviour: Video and audio play inline with native controls (play/pause, scrubber, volume, full screen, Picture in Picture). No autoplay: playback starts only on user action. `Space` toggles play/pause while the pane has focus. Playback stops and the player is released when the selection changes or the pane closes. Audio shows the artwork and the title/artist metadata. Supported: MP4, MOV, M4V, M4A, MP3, WAV, AIFF, CAF, FLAC, AAC, ALAC, HEVC, ProRes, AV1 (hardware-dependent); unsupported containers (MKV, AVI, WMV, most WebM) show "No preview available." with "Open the file with an app that supports this format." / „Öffne die Datei mit einer App, die dieses Format unterstützt.“
- Mac implementation: AVKit `AVPlayerView` (`controlsStyle = .inline`, `showsFullScreenToggleButton = true`, PiP), `AVPlayer`; `replaceCurrentItem(with: nil)` on change; artwork from `AVMetadataItem`. The pane's player pauses when the Quick Look panel opens on the same item (MAC-G011).
- Notes: Autoplay is not a setting (see open issues). Container support differs from Windows. A11Y-G120 (captions).

**PANE-088 · Font preview** — `P1` · `full` · owner: ExplorerPreview(FontPreviewProvider)
- Behaviour: `.ttf`, `.otf`, `.ttc`, `.otc`, `.dfont` show a specimen: full name, version, copyright, the alphabet, digits and punctuation, and the localized sample sentence at 12, 18, 24, 36, 48, 60 and 72 pt ("The quick brown fox jumps over the lazy dog" / „Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich“). Collections get a face pop-up. [Install Font] / [Schrift installieren] registers it for the user; the button reads "Installed" / „Installiert“ when it already is.
- Mac implementation: `CTFontManagerCreateFontDescriptorsFromURL`, `CTFontCreateWithFontDescriptor`, `CTFontCopyName` (full name, version, copyright); install with `CTFontManagerRegisterFontURLs(_:.user, true, nil)`.
- Notes: —

**PANE-089 · Email preview (.eml, .emlx, .msg)** — `P2` · `partial` · owner: ExplorerPreview(MailPreviewProvider)
- Behaviour: `.eml` and `.emlx` show a header block (From, To, Cc, Subject, Date), the body (HTML sanitized with the PANE-086 rules, or plain text) and an attachments list whose entries can be opened or saved (extracted to a temporary folder). `.msg` (Outlook) shows the same fields read-only (P2).
- Mac implementation: Own MIME parser (RFC 822/2045; `.emlx` without the byte-count first line); `.msg` via an own MS-CFB + MS-OXMSG reader (`PidTagSubject`, `PidTagSenderName`, `PidTagBody`, `PidTagHtml`, attachments). Quick Look is the fallback for `.eml`.
- Notes: Partial: `.msg` depends on an own parser (P2).

**PANE-090 · Alias, symlink and internet shortcut preview** — `P1` · `partial` · owner: ExplorerPreview(LinkPreviewProvider)
- Behaviour: Aliases and symlinks preview their target with a banner "Alias of %@" / „Alias von %@“ (or "Symbolic link to %@" / „Symbolischer Link auf %@“) and a [Show Original] button; broken links show the link card with "The original item can't be found." / „Das Original wurde nicht gefunden.“. `.webloc`, `.url`, `.inetloc` show a link card (icon, URL, [Open]) without fetching anything. Windows `.lnk` files on shared volumes show "Shortcut to %@" with the stored target path, arguments and working folder (read-only).
- Mac implementation: `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`, `destinationOfSymbolicLink(atPath:)`; `.webloc` via `PropertyListSerialization` (key `URL`), `.url` INI parse; MS-SHLLINK parser for `.lnk` (DEV-181). [Show Original] = `file.openFileLocation` on the link.
- Notes: Partial: `.lnk` targets on Windows drives cannot be resolved on the Mac.

**PANE-091 · Markdown, SVG, JSON, XML, CSV preview** — `P1` · `full` · owner: ExplorerPreview(StructuredPreviewProviders)
- Behaviour: Markdown renders as HTML (GitHub-like styles, light/dark; remote images blocked with the PANE-086 banner); SVG renders with scripts off; JSON shows a collapsible tree; XML and property lists (including binary plists) show an outline; CSV/TSV show a table (delimiter detected: comma, semicolon, tab; RFC 4180 quoting; first row as header toggle; first 10,000 rows, then "Showing the first 10,000 rows." / „Die ersten 10.000 Zeilen werden angezeigt.“). A segmented control "Rendered | Source" / „Gerendert | Quelle“ switches Markdown, SVG, JSON and XML to the text preview of PANE-083. G-code shows its embedded thumbnail; QOI images decode.
- Mac implementation: Own CommonMark renderer to HTML (no swift-cmark dependency, D-31; `AttributedString(markdown:)` is not sufficient for tables) into the sandboxed `WKWebView`; SVG via `WKWebView` (scripts off); `JSONSerialization` into an `NSOutlineView`; `XMLDocument`/`PropertyListSerialization` outlines; CSV in an `NSTableView`; own QOI decoder.
- Notes: PowerToys add-on parity.

**PANE-092 · 3D model preview** — `P2` · `full` · owner: ExplorerPreview(ModelPreviewProvider)
- Behaviour:
  - `.usdz`, `.usda`, `.usdc`, `.reality` preview through Quick Look; `.3mf`, `.stl`, `.obj`, `.ply`, `.abc` load into an interactive view that opens with the same view as the thumbnail (VIEW-159). glTF/GLB are previewed when the system can load them, otherwise "No preview available.".
  - Drag rotates around the vertical axis and tilts, right-drag, middle-drag or ⇧-drag moves, pinch and scroll zoom, a two-finger rotation turns, a two-finger double-tap resets. The bar has [Zoom Out], [Zoom In] and [Reset View] / [Ansicht zurücksetzen].
  - Keyboard: the arrow keys rotate, with ⇧ they move, + and − zoom, 0 resets. VoiceOver finds one image element "3D model <name>" with the facts as its value and custom actions for rotating, tilting, zooming and resetting.
  - The bar shows the width, depth and height in millimetres (STL, which has no unit: one unit is one millimetre; 3MF: converted from the unit of the file; no size for OBJ, PLY and ABC), the number of triangles and the number of objects (STL and 3MF).
  - "No preview available." says why: "The 3D model is damaged or incomplete.", "The file contains no 3D model." or "This 3D model is too large for the preview. Open the file with another app." (limits of VIEW-159). A sliced 3MF file without a model (`.gcode.3mf`) shows the picture of its plate.
- Mac implementation: `QLPreviewView` for USD; own readers for STL and 3MF (VIEW-159), Model I/O `MDLAsset(url:)` for the other formats, on two background queues; RealityKit `RealityView` with a `LowLevelMesh` (not SceneKit) inside an `NSView` that handles the events.
- Notes: glTF support depends on the system loader (open issue). Colours and materials of 3MF files are not shown.

**PANE-093 · Archive contents preview** — `P2` · `full` · owner: ExplorerPreview(ArchivePreviewProvider)
- Behaviour: For zip, 7z, rar, tar and compressed tar archives: a read-only tree of the entries (name, size, date modified), totals "%lld items, %@ (compressed %@)" / „%lld Objekte, %@ (komprimiert %@)“, and [Extract All…] / [Alle extrahieren …]. Password-protected archives list what the format exposes and mark encrypted entries.
- Mac implementation: `ArchiveReader` (own ZIP central-directory reader, `bsdtar -tvf` for other formats); `archive.extractAll`.
- Notes: Mac extra (Windows shows "No preview available." for archives).

**PANE-094 · Preview states and messages** — `P0` · `full` · owner: ExplorerPreview(PreviewPaneViewController)
- Behaviour: Every non-content state is a centred secondary-label message with a large symbol: nothing selected "Select a file to preview." / „Wähle die Datei aus, die in der Vorschau angezeigt werden soll.“; no renderer "No preview available." / „Keine Vorschau verfügbar.“; renderer error "This file can't be previewed because of an error in the %@ previewer." / „Für diese Datei kann aufgrund eines Fehlers in der Vorschau „%@“ keine Vorschau angezeigt werden.“ with [Try Again]; loading spinner after 300 ms; too large or slow (PANE-099); multiple selection (PANE-097); folder (PANE-097); cloud-only "This file is stored in %@. Download it to preview." / „Diese Datei ist in %@ gespeichert. Lade sie, um eine Vorschau anzuzeigen.“ with [Download Now]; missing permission "MacExplorer doesn't have permission to read this file." / „MacExplorer hat keine Berechtigung, diese Datei zu lesen.“ with [Open Privacy Settings] when TCC denied it; blocked by quarantine (PANE-095).
- Mac implementation: `PreviewState` enum (`.empty, .loading, .content, .unsupported, .error(String), .blockedQuarantine, .tooLarge(Int64), .multiple(Int), .folder(URL), .offline(provider), .noPermission`); symbols `doc.questionmark`, `exclamationmark.triangle`, `icloud.and.arrow.down`, `lock`.
- Notes: German texts use „du“ (D-12) instead of German Windows' „Sie“.

**PANE-095 · Preview security for downloaded files** — `P0` · `full` · owner: ExplorerPreview(PreviewProviderRegistry)
- Behaviour: Windows 2026 policy: quarantined (downloaded) files of **active formats** — HTML, MHT, web archives, SVG, Markdown — show "The file you are attempting to preview could harm your computer. If you trust the file and the source you received it from, open it to view its contents." / „Die Datei, die du in der Vorschau anzeigen möchtest, könnte deinem Computer schaden. Wenn du der Datei und ihrer Quelle vertraust, öffne sie, um den Inhalt anzuzeigen.“ with [Preview Anyway] / [Trotzdem anzeigen] (this file, this session) and [Open]. Every other quarantined format (PDF, images, Office …) previews normally because no renderer fetches remote resources. With `view.preview.blockDownloadedWebFiles` off (default on) no warning is shown. Removing the quarantine (Unblock, PANE-118) takes effect immediately.
- Mac implementation: Quarantine from `URLResourceValues.quarantineProperties` or the `com.apple.quarantine` xattr; symbol `exclamationmark.shield`. The same key gates Quick Look (MAC-G010).
- Notes: Windows requires a new sign-in after Unblock; MacExplorer applies it at once.

**PANE-096 · "Show preview handlers" option** — `P2` · `full` · owner: ExplorerPreview(PreviewProviderRegistry)
- Behaviour: With `view.showRichPreviews` off (default on) the pane shows only image previews and the large thumbnail/icon for other files; text, PDF, Office, web, media, font and structured renderers are not used.
- Mac implementation: The registry filters providers to `ImagePreviewProvider` + thumbnail fallback. Label "Show rich previews in the preview pane" / „Ausführliche Vorschauen im Vorschaubereich anzeigen“ (Settings ▸ View ▸ Advanced settings).
- Notes: VIEW-116.

**PANE-097 · Preview of folders and multiple items** — `P2` · `full` · owner: ExplorerPreview(PreviewPaneViewController)
- Behaviour: A selected folder shows "No preview available." (Windows) unless `view.preview.folderContents` is on (default off): then the item count and a mosaic of the first 9 image thumbnails. Several selected items show "%lld items selected" / „%lld Objekte ausgewählt“ (`view.preview.multipleSelection = summary`, default) or the focused item (`focusedItem`, Finder behaviour).
- Mac implementation: Keys from Appendix B §B.2.2; mosaic from `ThumbnailService`.
- Notes: —

**PANE-098 · Interaction inside the preview** — `P1` · `full` · owner: ExplorerPreview(PreviewPaneViewController)
- Behaviour: Clicking into the pane gives it keyboard focus (focus ring); `F6` also reaches it. While it has focus `⌘A`/`⌘C` select and copy text in text, PDF, web and table previews, and `⌘C` does not copy files; while the item list has focus they act on files as usual. `⎋` returns focus to the item list. Previews are read-only. Images and text selections can be dragged out (images as file promises). Double-click on an image or a media poster opens the file in its default app.
- Mac implementation: The pane's views accept first responder only on click or focus cycling; menu validation of `edit.copy`/`select.all` routes to the focused responder.
- Notes: —

**PANE-099 · Preview performance, cancellation, no locking** — `P0` · `full` · owner: ExplorerPreview(PreviewProviderRegistry)
- Behaviour: Previews never block the UI and never block rename, move or delete of the previewed file: files are read without locks and closed as soon as rendering finishes; the preview is cancelled when the selection changes. On network volumes a render that takes longer than 10 s shows "Preview is taking too long." / „Die Vorschau dauert zu lange.“ with [Try Again], and files larger than `view.network.previewAutoLoadLimitMB` (default 50 MB) show [Load Preview] / [Vorschau laden] instead of loading automatically. A spinner appears only after 300 ms.
- Mac implementation: All loading off the main actor; memory mapping (`Data(contentsOf:options: .alwaysMapped)`) only for local files; no advisory locks; `FileHandle` closed after decoding; Quick Look renders out of process.
- Notes: Windows preview handlers are a known cause of "file is open in another program" errors; this is explicitly avoided.

#### 6.5.7 Status bar

**PANE-100 · Status bar visibility** — `P0` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: A thin bar (24 pt) at the bottom of every window, shown by default; hiding or showing applies to all windows at once and persists. Its context menu (Appendix A §5.28) offers Details, Large Icons, Show Free Space in Status Bar, Show Zoom Slider in Status Bar, File Operations, Hide Status Bar.
- Mac implementation: `StatusBarView` below the split view on the window's bottom material. Command `view.statusBar` "Status Bar" / „Statusleiste“ (`⌘/`, title "Hide Status Bar" while shown); key `view.showStatusBar` (default true).
- Notes: VIEW-087, VIEW-117.

**PANE-101 · Item count** — `P0` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: Leading segment "%lld items" with plural variants (English "1 item", "5 items"; German "1 Objekt", "5 Objekte", D-12), counting the items currently visible in the view: hidden items only when shown, after the active filter or search. While a column filter or the command bar kind filter is active (VIEW-065), the segment reads "%lld items (filtered)" / „%lld Objekte (gefiltert)“ (singular "1 item (filtered)" / „1 Objekt (gefiltert)“) and is followed by a small clear (×) button; clicking it performs View ▸ Filter ▸ Clear All Filters / „Alle Filter löschen“ (removes every column filter and the kind filter), after which the plain count returns and the button disappears. The button's tooltip and accessibility label are "Clear All Filters" / „Alle Filter löschen“, and it is reachable with the keyboard like the other status bar segments. While a folder is still loading the number counts up as batches arrive; network folders update while enumerating. On Home the count is the number of items in all sections; in Gallery the number of photos and videos after the Collection filter.
- Mac implementation: Bound to `FolderContents.arrangedCount` through `ObservationTracker`; String Catalog plural variations (`status.items %lld`, filtered variant `status.itemsFiltered %lld`); the filtered variant is chosen while the tab's active navigation entry has column filters or a kind filter (`TabState.history[].columnFilters`, VIEW-065); the clear button is a borderless `NSButton` with the command's symbol (`xmark.circle`, Appendix A) invoking `view.clearFilters`. Numbers with locale grouping ("1,234" / „1.234“).
- Notes: "Working on it…" belongs to the item list (views area), not the status bar. The filtered text and its clear button are assigned to the status bar by VIEW-065 (03-views open issue 12).

**PANE-102 · Selection count and size** — `P0` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: With a selection a second segment shows "%lld items selected" / „%lld Objekte ausgewählt“ (singular "1 item selected" / „1 Objekt ausgewählt“) followed by the total logical size of the selected **files**, formatted per D-02 (adaptive binary by default, three significant digits truncated: "4.21 MB" / „4,21 MB“). Folders are not summed and a folder-only selection shows only the count; packages count as files and are summed in the background ("Calculating…" until done). Updates live while the selection changes (coalesced to at most 10 updates per second). Items hidden by a filter leave the selection (VIEW-065), so count and size always cover visible items; the "(filtered)" item count and its clear (×) button belong to the item-count segment (PANE-101).
- Mac implementation: Sum of `totalFileSize` (D-03) of non-folder items; package sizes from `FolderSizeCalculator`; `SizeFormatter` honouring `view.sizeUnits` (binary · decimal).
- Notes: The research default "decimal" is superseded by D-02. Folder sizes in the selection are not added (Windows).

**PANE-103 · View buttons in the status bar** — `P1` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: Two toggle buttons at the trailing edge, always shown: **Details** (tooltip "Displays information about each item in the window. (⌃⇧6)") and **Large icons** (tooltip "Displays items by using large thumbnails. (⌃⇧2)"); German „Details“ („Zeigt Informationen zu jedem Objekt im Fenster an. (⌃⇧6)“) and „Große Symbole“ („Zeigt Objekte mit großen Miniaturansichten an. (⌃⇧2)“). The button of the current layout is pressed; other layouts leave both unpressed. Disabled on Home and in Gallery.
- Mac implementation: Borderless `NSSegmentedControl` (`.selectOne`, symbols `list.bullet` and `square.grid.2x2`) invoking `view.layoutDetails` (`⌃⇧6`) and `view.layoutLargeIcons` (`⌃⇧2`); tooltips with the effective chord (Appendix A §1.6).
- Notes: Not switchable off (Appendix B §B.6). VIEW-013.

**PANE-104 · Status bar extras (free space, activity, slider)** — `P2` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: Mac additions, each with its own toggle: free space of the current folder's volume "%@ available" / „%@ verfügbar“ (`view.statusBar.freeSpace`, default on; Finder parity); background activity — running file operations, searches, folder size calculations, recursive tree expansion — as a compact progress item that opens the File Operations window on click (`view.statusBar.backgroundActivity`, default on); an icon size slider in icon layouts and Gallery (`view.statusBar.iconSizeSlider`, default off).
- Mac implementation: Free space from `volumeAvailableCapacityForImportantUsage` via the `VolumeService` capacity cache (VIEWS-G261); activity from `FileOperationEngine` progress snapshots and search state; slider bound to the icon size / `ui.gallery.thumbnailSize`. Menu toggles `view.statusBarFreeSpace`, `view.statusBarZoomSlider`; `window.fileOperations`.
- Notes: Not in Windows 10/11.

**PANE-105 · Pop-up info tips** → specified in the Views area: VIEW-170 (file info tips; folder tips VIEW-171, volume tips VIEW-172; settings `view.showInfoTips`, `view.folderTipSize`; per-family tip properties in Appendix C §C.2.4).

#### 6.5.8 Properties: framework and file General tab

**PANE-106 · Opening Properties** — `P0` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: Properties opens for the selection from `⌘I`, `⌥↩`, `⌥`-double-click (Windows preset, `keyboard.optionDoubleClick = properties`), the last item of every context menu, the command bar "…", the File menu, the details pane [Properties…] button and the volume details. It works for files, folders, packages, volumes, aliases and links, multiple selections (one combined window, PANE-142), Trash items, and virtual locations (This Mac → PANE-162, Network → PANE-163, Libraries/library → PANE-164, Trash → Trash Settings, DEV-101). With nothing selected it targets the current folder (also from the folder background context menu). Double-click on a Trash item opens its Properties (`files.trash.doubleClick = properties`).
- Mac implementation: Command `file.properties` "Properties…" / „Eigenschaften …“ (`⌘I`, `⌥↩`[L], `⌥`-double-click); `DialogPresenting.showProperties(items:tab:)` → `PropertiesWindowController` factory taking `[ItemRef]` (file URLs, volume URLs, virtual locations). `files.contextMenu.propertiesAtBottom` (default true) keeps it last.
- Notes: D-12 fixes "Properties" / „Eigenschaften“ (not "Get Info" / „Informationen“). Finder preset: `⌥`-double-click keeps Finder's meaning.

**PANE-107 · Properties window framework** — `P0` · `full` · owner: ExplorerDialogsUI(PropertiesWindowController)
- Behaviour: A modeless utility window titled "%@ Properties" / „Eigenschaften von %@“ (multiple items: "%@, %@, … Properties" / „Eigenschaften von %@, %@, …“). Tabs depend on the object: file — General, Security, Details, Previous Versions (+ Signature for code, Alias for aliases/links, Link for internet shortcuts, Windows Shortcut for `.lnk`); folder — General, Sharing, Security, Previous Versions, Customize; volume — General, Tools, Hardware, Sharing, Security, Previous Versions, Customize; multiple items — General, Details (+ Security when all items are in one folder). Buttons at the bottom trailing edge: [Apply] … [Cancel] [OK]; OK is the default button; Apply is disabled until something changed; OK applies and closes, Cancel discards. Several Properties windows can be open; invoking Properties again for the same item set brings its existing window to the front. `⌃⇥`/`⌃⇧⇥` and `⇧⌘]`/`⇧⌘[` switch tabs, `⌘1`…`⌘9` select tab n, `↩` = OK, `⎋` = Cancel, `⌘W` closes and asks "Discard changes?" / „Änderungen verwerfen?“ when edits are pending. The window tracks its item across renames and moves (title updates); if the item is deleted it shows "The item no longer exists." / „Das Objekt existiert nicht mehr.“ and disables Apply/OK. The window is not resizable except the Details tab's height.
- Mac implementation: `NSWindowController` + `NSTabViewController` (`tabStyle = .segmentedControlOnTop`), tabs as SwiftUI views in `NSHostingController`; `PropertiesModel` (`pendingChanges`, `apply()`), registry `[ItemSetKey: PropertiesWindowController]`, `isReleasedWhenClosed = false`; identity by `fileResourceIdentifier` + bookmark. Key handling per Appendix A §3.3 scope P.
- Notes: No instant-apply "Mac mode": Properties keeps Windows' OK/Cancel/Apply (Appendix B §B.4.5). A11Y-G015.

**PANE-108 · Renaming from the General tab** — `P0` · `full` · owner: ExplorerDialogsUI(PropertiesModel)
- Behaviour: The first field of the General tab is the editable name next to the large icon. The new name is applied on Apply/OK with exactly the inline-rename rules: invalid characters (OPS-086), reserved and trailing-dot names (OPS-087), extension-change confirmation (OPS-088: the same alert with the same String Catalog key, text and [Use “.%@”] / [Keep “.%@”] buttons as inline rename, governed by `files.warnOnExtensionChange`; Keep applies the new base name with the old extension, `⎋` returns to the name field), name conflicts (OPS-089), case-only renames (OPS-090). The extension check respects hidden extensions (OPS-092). For volumes the field edits the volume label (PANE-144). Virtual objects have a read-only name.
- Mac implementation: The name is validated and confirmed through `RenameCoordinator` (ExplorerModel, OPS-088), so the Properties window defines no rename strings of its own; then a rename job of `FileOperationEngine` (`FileManager.moveItem(at:to:)` in the same directory), undoable.
- Notes: —

**PANE-109 · Type of file and icon** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: Large icon (32 pt, thumbnail for images) at the top leading corner. "Type of file:" / „Dateityp:“ shows the localized type description plus the extension in parentheses ("Plain Text Document (.txt)" / „Reines Textdokument (.txt)“); without an extension "File" / „Datei“; unknown extensions "%@ File (.%@)" / „%@-Datei (.%@)“. Folders show "Type:" / „Typ:“ "Folder" / „Ordner“, aliases "Alias", symlinks "Symbolic link" / „Symbolischer Link“. Row order: Type of file, Opens with, Location, Size, Size on disk, Created, Modified, Accessed, Attributes, with trailing-aligned labels.
- Mac implementation: `URLResourceValues.localizedTypeDescription` (`type` property, Appendix C §C.1.1); icon `NSWorkspace.icon(forFile:)`; SwiftUI `Grid`.
- Notes: Windows' „Dateiordner“ is replaced by the macOS term „Ordner“ (D-12).

**PANE-110 · Opens with and Change…** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: "Opens with:" / „Öffnen mit:“ shows the default app's icon and name and a [Change…] / [Ändern …] button. Change… opens the Choose Application sheet listing the apps that can open the file plus "Other…" / „Andere …“; choosing an app sets the default **for all files of this type** (Windows semantics); the check box "Only for this file" / „Nur für diese Datei“ sets it for this file only (Finder's per-file choice). The row updates immediately after the change. Files that no app can open show "Unknown application" / „Unbekanntes Programm“ with [Change…].
- Mac implementation: `NSWorkspace.urlForApplication(toOpen:)`, `urlsForApplications(toOpen:)`, `setDefaultApplication(at:toOpen: UTType)` (async throws), `setDefaultApplication(at:toOpenFileAt:)`; "Other…" = `NSOpenPanel` in `/Applications` with `allowedContentTypes = [.application]` (ExplorerSystem `ApplicationService`). Applied immediately (not deferred to OK, like Windows).
- Notes: DEV-185 owns Open With in menus.

**PANE-111 · Location** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: "Location:" / „Ort:“ shows the full POSIX path of the parent folder as selectable text; clicking the path icon navigates a tab to it (Mac extra); the context menu offers Copy. Items reached through a library, search or Home show their real folder.
- Mac implementation: Property `folderPath` in POSIX form (NAV-G003; `:` in names stays as stored), selectable `Text` with `.textSelection(.enabled)`.
- Notes: —

**PANE-112 · Size and Size on disk** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: "Size:" / „Größe:“ and "Size on disk:" / „Größe auf Datenträger:“ each show the adaptive value plus the exact byte count: "1.50 MB (1,573,376 bytes)" / „1,50 MB (1.573.376 Bytes)“ (Appendix C §C.4.2, `view.sizeUnits`). Size = logical size (data + resource fork); Size on disk = allocated size (smaller for transparently compressed files, about 0 for cloud-only files, possibly larger than real use for APFS clones). Packages and folders are summed recursively and live (PANE-135).
- Mac implementation: `totalFileSize` / `totalFileAllocatedSize` (D-03); `SizeFormatter` (truncating three-significant-digit binary algorithm) + `NumberFormatter` (`.decimal`) for the byte count with plural "byte"/"bytes".
- Notes: The research option "data fork only" is not adopted (D-03).

**PANE-113 · Created, Modified, Accessed** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: "Created:" / „Erstellt:“, "Modified:" / „Geändert:“, "Accessed:" / „Letzter Zugriff:“ in the long form with weekday and seconds ("Friday, September 25, 2026 at 2:03:15 PM" / „Freitag, 25. September 2026 um 14:03:15“). A "More dates" / „Weitere Datumsangaben“ disclosure adds Date added, Date last opened and Date attributes changed. Accessed may lag because APFS updates it lazily. Editing Created/Modified is a P2 Mac extra (date pickers, applied on OK).
- Mac implementation: `dateCreated`, `dateModified`, `dateAccessed`, `dateAdded`, `dateLastOpened`, `dateAttributesChanged` (Appendix C §C.1.2); `Date.FormatStyle(date: .complete, time: .standard)` (Appendix C §C.4.3); writes via `URLResourceValues.creationDate`/`contentModificationDate` as `PropertyWriter` jobs.
- Notes: —

**PANE-114 · Attributes Read-only and Hidden** — `P0` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: "Attributes:" / „Attribute:“ with check boxes **Read-only** / „Schreibgeschützt“ and **Hidden** / „Versteckt“ and an [Advanced…] / [Erweitert …] button (PANE-115). Read-only sets the macOS **Locked** flag; its help text reads "Locked items can't be changed, renamed or deleted." / „Geschützte Objekte können nicht geändert, umbenannt oder gelöscht werden.“ Hidden sets the hidden flag; for dot-prefixed names the box is checked and disabled with the help "Hidden because the name begins with a period." / „Versteckt, weil der Name mit einem Punkt beginnt.“ For folders the Read-only box is tri-state ("Only applies to files in folder" / „Gilt nur für Dateien im Ordner“, PANE-135) and changes ask the Confirm Attribute Changes question (PANE-136). Applied on Apply/OK; locking a file the user does not own asks for an administrator.
- Mac implementation: `URLResourceValues.isUserImmutable` (UF_IMMUTABLE) and `isHidden` (UF_HIDDEN) through `URL.setResourceValues` as attribute jobs; mapping owned by DEV-163 and DEV-164.
- Notes: The System attribute is not settable without root (DEV-165).

**PANE-115 · Advanced Attributes: archive and index** — `P2` · `partial` · owner: ExplorerDialogsUI(AdvancedAttributesSheet)
- Behaviour: The "Advanced Attributes" / „Erweiterte Attribute“ sheet offers the Mac-relevant options: "Include in Time Machine backups" / „In Time Machine-Backups einschließen“ (in place of Windows' archive bit), "Allow Spotlight to index this folder" / „Spotlight-Indizierung dieses Ordners erlauben“ (folders on external volumes; on the startup volume the box is replaced by a [Spotlight Settings…] link), "Compress contents to save disk space" (PANE-116), and "Encrypt contents to secure data" (disabled, PANE-117). [Cancel] [OK]; changes are applied with the Properties window's Apply/OK. For folders the Confirm Attribute Changes question follows (PANE-136).
- Mac implementation: `URLResourceValues.isExcludedFromBackup` (inverse); `.metadata_never_index` marker file for external folders; Spotlight settings deep link `x-apple.systempreferences:com.apple.Spotlight-Settings.extension`. DEV-165, DEV-168.
- Notes: Partial: no archive bit; files cannot be excluded individually from Spotlight.

**PANE-116 · Advanced Attributes: compress contents** — `P2` · `partial` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: "Compress contents to save disk space" / „Inhalt komprimieren, um Speicherplatz zu sparen“ applies transparent APFS/HFS+ compression to the file (or, for folders, to the files inside, with progress); unchecking decompresses. Only on local APFS/HFS+ volumes (otherwise disabled). A note says "Files are decompressed when an app rewrites them." / „Dateien werden dekomprimiert, wenn eine App sie neu schreibt.“ Compressed items are drawn in blue when `view.colorCompressedEncrypted` is on (default off). Size on disk reflects the result.
- Mac implementation: `ditto --hfsCompression --nocache` into a temporary sibling, verify, `FileManager.replaceItemAt` preserving metadata; `ditto --nohfsCompression` to decompress; state from `UF_COMPRESSED`. DEV-166.
- Notes: Partial: apps rewriting a file decompress it.

**PANE-117 · Advanced Attributes: encrypt contents (EFS)** — `P2` · `n/a` · owner: ExplorerDialogsUI(AdvancedAttributesSheet)
- Behaviour: Not applicable: macOS has no per-file encryption (FileVault encrypts whole volumes). The check box is disabled with "Encryption is managed per disk on macOS. This disk is encrypted: Yes" / „Die Verschlüsselung wird unter macOS pro Volume verwaltet. Dieses Volume ist verschlüsselt: Ja“ (or No / Nein). Closest alternative: [Create Encrypted Disk Image…] / [Verschlüsseltes Image erstellen …].
- Mac implementation: Volume encryption status from `VolumeService`; disk image via `hdiutil create -encryption AES-256 -srcfolder … -stdinpass` with a password sheet. DEV-167.
- Notes: Documented in docs/FEATURES.md.

**PANE-118 · Security: Unblock (quarantine)** — `P1` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: For quarantined (downloaded) files the bottom of the General tab reads "Security: This file came from another computer and might be blocked to help protect this computer." / „Sicherheit: Die Datei stammt von einem anderen Computer. Der Zugriff wurde aus Sicherheitsgründen eventuell blockiert.“ with the check box **Unblock** / „Zulassen“, plus a "Where from:" / „Woher:“ row ("Downloaded by %@ from %@ on %@"). Applying removes the quarantine immediately (previews unblock at once, PANE-095). For apps an extra warning appears before applying: "Removing this protection lets the app open without the macOS security check. Only do this if you trust the source." / „Wenn du diesen Schutz entfernst, wird die App ohne die Sicherheitsprüfung von macOS geöffnet. Tu das nur, wenn du der Quelle vertraust.“ Files not owned by the user ask for an administrator.
- Mac implementation: `URLResourceValues.quarantineProperties` (agent, origin URL, data URL, timestamp) and `kMDItemWhereFroms`; unblock with `setResourceValues` (`quarantineProperties = nil`) or `removexattr(path, "com.apple.quarantine", 0)`; elevated through `PrivilegedExecutor`. DEV-169.
- Notes: —

**PANE-119 · Mac General extras (Get Info parity)** — `P1` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: A Tags token field at the top of the General tab (Finder parity; D-24) and a collapsible "More Info" / „Weitere Informationen“ group below Attributes with: Hide extension / „Erweiterung ausblenden“ (check box), Stationery pad / „Formularblock“ (check box), Where from, Last opened, Comments (Finder comment, D-25), and for apps Version, Copyright and Architecture ("Apple silicon", "Intel", "Universal"), plus the read-only hint "To open this app using Rosetta, use Finder's Get Info window." / „Um diese App mit Rosetta zu öffnen, verwende das Informationsfenster des Finder.“ Changes are applied on Apply/OK.
- Mac implementation: `hasHiddenExtension` (settable); stationery = Finder flag `kIsStationery` in `com.apple.FinderInfo`; tags via `TagReader` / `PropertyWriter`; `Bundle(url:)` Info.plist `CFBundleShortVersionString`, `NSHumanReadableCopyright`; `Bundle.executableArchitectures`.
- Notes: Rosetta has no public setter; Prevent App Nap is obsolete.

#### 6.5.9 Properties: Security tab

**PANE-120 · Security tab (basic view)** — `P1` · `full` · owner: ExplorerDialogsUI(SecurityTab)
- Behaviour: Default view = Finder's "Sharing & Permissions" table (Name | Privilege: Read & Write / Read only / Write only (Drop Box) / No Access; German „Lesen & Schreiben“, „Nur lesen“, „Nur schreiben (Briefkasten)“, „Keine Rechte“) listing the owner, the group, "everyone" and every ACL principal. The toggle "Windows-style permissions" / „Berechtigungen im Windows-Stil“ switches to the Windows layout: "Object name:" with the path, "Group or user names:" list, "Permissions for %@" grid with Allow/Deny columns for Full control, Modify, Read & execute, List folder contents (folders only), Read, Write, Special permissions, and the buttons [Edit…] and [Advanced]. Both views show the same data. Without read permission on the security information: "You must have Read permissions to view the properties of this object. Click Advanced to continue." / „Du benötigst Leseberechtigungen, um die Eigenschaften dieses Objekts anzuzeigen. Klicke auf „Erweitert“, um fortzufahren.“
- Mac implementation: `FileManager.attributesOfItem` (owner, group, POSIX mode) and `acl_get_link_np(ACL_TYPE_EXTENDED)` iterated with `acl_get_entry`, `acl_get_tag_type`, `acl_get_qualifier` (`mbr_uuid_to_id` → `getpwuid`/`getgrgid`), `acl_get_permset`, `acl_get_perm_np`, `acl_get_flagset_np` (ExplorerFileSystem `ItemAttributes`). The pure mapping of POSIX bits + ACL rights onto the Windows basic columns (Read = read data/list + read attributes/extended attributes/security; Write = write data/add file + append/add subdirectory + write attributes/extended attributes; Read & execute = Read + execute/search; Modify = Read & execute + Write + delete; Full control = everything incl. change permissions and owner; anything else = Special) lives in ExplorerCore `PermissionSummary`. Properties `owner`, `group`, `permissions`. DEV-157.
- Notes: —

**PANE-121 · Edit permissions** — `P1` · `full` · owner: ExplorerDialogsUI(SecurityTab)
- Behaviour: [Edit…] (Windows view) or the lock button (Finder view) makes the table editable: [+] adds users or groups through the system identity picker, [−] removes the selected principal (the owner cannot be removed), the privilege pop-up or the Allow/Deny check boxes change rights. The gear menu offers "Apply to Enclosed Items…" / „Auf alle Unterobjekte anwenden …“ (background job with progress and per-item errors), "Make “%@” the Owner" and "Revert Changes". Changes are written on Apply/OK; items the user does not own require administrator authentication. Errors: "Unable to save permission changes on “%@”. Access is denied." / „Die Berechtigungsänderungen für „%@“ konnten nicht gespeichert werden. Zugriff verweigert.“
- Mac implementation: `CBIdentityPicker` (Collaboration) with multiple selection → `CBIdentity.uuidString` as ACL qualifier; writes with `acl_init`, `acl_create_entry_np`, `acl_set_tag_type`, `acl_set_qualifier`, `acl_add_perm`, `acl_set_flagset_np`, `acl_set_link_np`; POSIX via `FileManager.setAttributes([.posixPermissions:])`; privileged writes through `PrivilegedExecutor`. DEV-158.
- Notes: —

**PANE-122 · Advanced Security: owner** — `P2` · `full` · owner: ExplorerOperations(PrivilegedExecutor)
- Behaviour: The "Advanced Security Settings for %@" sheet shows "Owner: %@ [Change…]" with a lock badge when administrator rights are needed, and for folders the check box "Replace owner on subcontainers and objects" / „Besitzer der Objekte und untergeordneten Container ersetzen“. Changing the owner asks for administrator authentication and runs recursively with progress when the check box is on. Changing the group to a group the user belongs to needs no administrator.
- Mac implementation: `lchown`/`fchownat(AT_SYMLINK_NOFOLLOW)` in the privileged helper (`SMAppService.daemon` + XPC with code-signing requirement checks, authorization right `de.macexplorer.chown` with rule `authenticate-admin`); group change via `FileManager.setAttributes([.groupOwnerAccountName:])`. Command `file.takeOwnership` "Take Ownership…" / „Besitz übernehmen …“. DEV-159, DEV-160.
- Notes: —

**PANE-123 · Advanced Security: entries and inheritance** — `P2` · `full` · owner: ExplorerDialogsUI(AdvancedSecuritySheet)
- Behaviour: Permissions table with the columns Type (Allow/Deny), Principal, Access (Full control / Modify / Read & execute / Special), Inherited from (parent path or "None" / „Keine“), Applies to (This folder, subfolders and files · This folder only · This folder and subfolders · This folder and files · Subfolders and files only · Subfolders only · Files only); buttons [Add] [Remove] [Edit], [Disable inheritance] / [Enable inheritance], and "Replace all child object permission entries with inheritable permission entries from this object". Disabling inheritance asks "What would you like to do with the current inherited permissions?" with "Convert inherited permissions into explicit permissions on this object." / "Remove all inherited permissions from this object.". The entry editor lists the 14 advanced rights (Full control, Traverse folder / execute file, List folder / read data, Read attributes, Read extended attributes, Create files / write data, Create folders / append data, Write attributes, Write extended attributes, Delete subfolders and files, Delete, Read permissions, Change permissions, Take ownership) plus "Only apply these permissions to objects and/or containers within this container". The POSIX mode is shown as pseudo-entries "Owner/Group/Everyone (POSIX)". Labels are the Windows labels in both languages (German Windows wording).
- Mac implementation: 1:1 mapping to `ACL_EXECUTE`/`ACL_SEARCH`, `ACL_READ_DATA`/`ACL_LIST_DIRECTORY`, `ACL_READ_ATTRIBUTES`, `ACL_READ_EXTATTRIBUTES`, `ACL_WRITE_DATA`/`ACL_ADD_FILE`, `ACL_APPEND_DATA`/`ACL_ADD_SUBDIRECTORY`, `ACL_WRITE_ATTRIBUTES`, `ACL_WRITE_EXTATTRIBUTES`, `ACL_DELETE_CHILD`, `ACL_DELETE`, `ACL_READ_SECURITY`, `ACL_WRITE_SECURITY`, `ACL_CHANGE_OWNER` (`ACL_SYNCHRONIZE` hidden); inheritance flags `ACL_ENTRY_INHERITED`, `ACL_ENTRY_FILE_INHERIT`, `ACL_ENTRY_DIRECTORY_INHERIT`, `ACL_ENTRY_LIMIT_INHERIT`, `ACL_ENTRY_ONLY_INHERIT` give the seven "Applies to" values; disable inheritance = `ACL_FLAG_NO_INHERIT`; "Replace child entries" = recursive background job. DEV-159.
- Notes: Finder has no ACL UI; power-user feature.

**PANE-124 · Advanced Security: Effective Access** — `P2` · `partial` · owner: ExplorerDialogsUI(AdvancedSecuritySheet)
- Behaviour: "User/Group: [Select a user]" [View effective access] → table "Effective access (✓/✗) | Permission | Access limited by" for the 14 rights, where "Limited by" is ACL / POSIX / Locked / System Integrity Protection / Read-only volume. A footnote states that privacy permissions (TCC) are not included.
- Mac implementation: For the current user `faccessat(…, AT_EACCESS)`; for any user an evaluation of the ACL in order (first matching allow/deny per right) before the POSIX bits, group membership via `mbr_check_membership`, immutable flags, read-only volumes, and a fixed list of SIP-protected paths (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`). Pure evaluator in ExplorerCore.
- Notes: Partial: TCC and sandbox effects are not computable.

**PANE-125 · Advanced Security: Auditing** — `P2` · `n/a` · owner: ExplorerDialogsUI(AdvancedSecuritySheet)
- Behaviour: Not applicable: macOS has no per-object audit entries (SACLs); OpenBSM auditing is deprecated system-wide. The Auditing tab is omitted. Closest alternative: none in the file manager (Endpoint Security products).
- Mac implementation: —
- Notes: Documented in docs/FEATURES.md.

**PANE-126 · Access-denied flows and elevation** → specified in the Devices area: DEV-162 (empty-state view for POSIX/ACL denial vs. TCC denial with [Open Privacy Settings]; elevation DEV-161).

#### 6.5.10 Properties: Details, Previous Versions and other file tabs

**PANE-127 · Details tab property list** — `P1` · `full` · owner: ExplorerDialogsUI(DetailsTab)
- Behaviour: A two-column table "Property | Value" / „Eigenschaft | Wert“ grouped under headings in this order: Description, Origin, Content, Image, Camera, Advanced photo, GPS, Media, Audio, Video, File, macOS, More (Spotlight). It lists every property of the item's family (Appendix C §C.2.4) including empty editable fields; "More (Spotlight)" lists every other `kMDItem*` attribute present, raw. Values are selectable; `⌘C` copies "Property: Value" lines of the selected rows. GPS rows offer "Show in Maps" / „In Karten zeigen“. The link "Remove Properties and Personal Information" / „Eigenschaften und persönliche Informationen entfernen“ sits at the bottom (PANE-129).
- Mac implementation: Headings = Appendix C §C.0.4 PD codes (`Desc`, `Orig`, `Cont`, `Img`, `Cam`, `AdvP`, `GPS`, `Med`, `Aud`, `Vid`, `File`, `Mac`, `Spot`); values from `MetadataProvider` and file-system providers, formatted per Appendix C §C.4 (exposure "1/250 sec.", focal length "50 mm", GPS "48; 8; 12.35 N", flash bitfield decoded); `maps://?ll=` for Show in Maps. SwiftUI `Table` with header rows.
- Notes: —

**PANE-128 · Editing in the Details tab** — `P1` · `full` · owner: ExplorerDialogsUI(DetailsTab)
- Behaviour: Editable values (Appendix C "Edit" column) turn into a text field on double-click or on a click into a selected row; Rating uses a star control. Changes are collected and written on Apply/OK with the PANE-075 writers; validation per field: Year is a number of up to 4 digits, # is "n" or "n/m", dates must parse. Unsupported formats show all values read-only.
- Mac implementation: `PropertyWriter` jobs (one per file, grouped into one undo action); field validators in ExplorerCore.
- Notes: —

**PANE-129 · Remove Properties and Personal Information** — `P2` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: The "Remove Properties" / „Eigenschaften entfernen“ sheet: ( ) "Create a copy with all possible properties removed" (the copy is named with the duplicate naming style, "Name - Copy.ext" / „Name - Kopie.ext“) or (•) "Remove the following properties from this file:" with a check list (Property | Value) and [Select All]; [Cancel] [OK]. Only properties a writer can remove are listed; macOS extras are included: Where from, Date downloaded, quarantine, Finder comment, tags, GPS location. Works for multiple files (one job, one undo group). Formats that must be re-encoded to remove metadata show a warning first.
- Mac implementation: Images: `CGImageDestinationCopyImageSource` with filtered `CGImageMetadata` (`CGImageMetadataRemoveTagWithPath`), `kCGImageMetadataShouldExcludeGPS`; PDF: clear `documentAttributes` (XMP stream removal P2); OOXML core.xml blanked (P2, own ZIP rewriter); audio tag frames removed (M4A; MP3 P2); xattrs via `removexattr`. Command `file.removeProperties` "Remove Properties…". Copy naming per `files.copyNaming` (OPS area).
- Notes: —

**PANE-130 · Previous Versions tab** — `P2` · `partial` · owner: ExplorerDialogsUI(PreviousVersionsTab)
- Behaviour: Text "Previous versions come from Time Machine backups and app versions." / „Vorgängerversionen stammen aus Time Machine-Backups und App-Versionen.“, a list "File versions:" / "Folder versions:" with Name, Date modified, Source (Version, Time Machine, Snapshot), and the buttons [Open ▾] (Open, Open in Time Machine), [Restore ▾] (Restore, Restore To…). Empty state "There are no previous versions available." / „Es sind keine Vorgängerversionen verfügbar.“. Restore asks "Are you sure you want to restore the previous version of “%@”?" / „Möchtest du die Vorgängerversion von „%@“ wirklich wiederherstellen?“ and then uses the replace/skip/keep-both conflict flow. Open opens a read-only copy; for folders Open browses the backup copy read-only in a new tab.
- Mac implementation: `FileVersionService`: `NSFileVersion.otherVersionsOfItem(at:)` / `replaceItem(at:options:)`; Time Machine via `tmutil listbackups -m` and the backup path mapping (APFS backups under `/Volumes/.timemachine/…`), versions listed when their modification date differs; local snapshots via `tmutil listlocalsnapshots /` are not mounted in 1.0 (D-55: no privileged helper); the list shows DEV-155's note that points to File ▸ Browse Time Machine Backups…. "Open in Time Machine" launches the Time Machine app. DEV-152…DEV-155.
- Notes: Partial: Time Machine needs Full Disk Access and a connected backup disk; local snapshots are browsed in Time Machine (DEV-155).

**PANE-131 · Restore Previous Versions command** — `P2` · `partial` · owner: ExplorerCommands(FileCommands)
- Behaviour: "Restore Previous Versions…" / „Vorgängerversionen wiederherstellen …“ in the item context menu (More Options ▸) opens Properties directly on the Previous Versions tab. It is enabled when a version probe (run asynchronously when the menu opens, 300 ms budget) found versions or has not finished; otherwise disabled.
- Mac implementation: `file.restorePreviousVersions` → `DialogPresenting.showProperties(items:tab: .previousVersions)`.
- Notes: Partial as PANE-130.

**PANE-132 · Digital Signatures (Signature tab)** — `P2` · `full` · owner: ExplorerDialogsUI(SignatureTab)
- Behaviour: A "Signature" / „Signatur“ tab appears only for app bundles, Mach-O executables, installer packages and disk images. It shows the signer ("Developer ID Application: %@ (%@)"), team identifier, identifier, timestamp, flags (hardened runtime, ad hoc), validity ("This signature is valid." / „Diese Signatur ist gültig.“ or the error), notarization and Gatekeeper assessment, and [Show Certificate…].
- Mac implementation: `SecStaticCodeCreateWithPath`, `SecCodeCopySigningInformation` (`kSecCodeInfoIdentifier`, `kSecCodeInfoTeamIdentifier`, `kSecCodeInfoCertificates`, `kSecCodeInfoTimestamp`, `kSecCodeInfoFlags`), `SecStaticCodeCheckValidity(… [.checkAllArchitectures, .strictValidate])`, notarization requirement `notarized`, `spctl --assess -vv --type execute`, `pkgutil --check-signature`; certificate sheet `SFCertificatePanel`.
- Notes: Signed PDFs and Office macros are out of scope.

**PANE-133 · Compatibility tab** — `P2` · `n/a` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: Not applicable: Windows compatibility modes, DPI overrides and "Run as administrator" have no macOS equivalent. Closest alternative: the app's architectures and the Rosetta hint in the General tab's More Info group (PANE-119).
- Mac implementation: —
- Notes: Documented in docs/FEATURES.md.

**PANE-134 · Custom tab (Office custom properties)** — `P2` · `partial` · owner: ExplorerDialogsUI(DetailsTab)
- Behaviour: Custom document properties of OOXML files (name, type, value) appear read-only in the Details tab under a "Custom" / „Benutzerdefiniert“ heading instead of a separate tab.
- Mac implementation: Read `docProps/custom.xml` from the ZIP central directory (ExplorerSearch `MetadataProvider`).
- Notes: Partial: read-only.

#### 6.5.11 Properties: folders and multiple items

**PANE-135 · Folder General tab (Contains, live)** — `P0` · `full` · owner: ExplorerFileSystem(FolderSizeCalculator)
- Behaviour: Folder General tab: icon and name, "Type: Folder", Location, **Size**, **Size on disk**, "Contains: %lld Files, %lld Folders" / „Enthält: %lld Dateien, %lld Ordner“ (plural variants), Created, Attributes (Read-only tri-state "Only applies to files in folder", Hidden, Advanced…). Size, Size on disk and Contains are computed **live** from the folder's subtree: the numbers count up while the window is open (updated at most 10 times per second) and the computation stops when the window closes or the item changes. Symlinks are not followed; hard-linked files are counted once; packages count as one file in Contains but add their inner sizes to Size. Unreadable subfolders are skipped and reported as "Some items couldn't be read." / „Einige Objekte konnten nicht gelesen werden.“ A small spinner shows while counting.
- Mac implementation: `FolderSizeCalculator` (actor; `getattrlistbulk` with `ATTR_CMN_OBJTYPE`, `ATTR_FILE_TOTALSIZE`, `ATTR_FILE_ALLOCSIZE`, `ATTR_CMN_FILEID`; dedupe `(st_dev, st_ino)` when `st_nlink > 1`; cooperative cancellation) publishing an `AsyncStream` of snapshots to the `@Observable` `PropertiesModel`.
- Notes: Windows counts packages as folders; MacExplorer follows Finder semantics for packages.

**PANE-136 · Confirm Attribute Changes** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine)
- Behaviour: Applying a Read-only, Hidden or Advanced attribute change to a folder (or a selection containing folders) asks "Confirm Attribute Changes" / „Änderungen der Attribute bestätigen“: "You have chosen to make the following attribute change(s): %@. Do you want to apply this change to this folder only, or do you want to apply it to all subfolders and files as well?" with (•) "Apply changes to this folder only" / „Änderungen nur für diesen Ordner übernehmen“ and ( ) "Apply changes to this folder, subfolders and files" / „Änderungen für diesen Ordner, Unterordner und Dateien übernehmen“, [Cancel] [OK]. The recursive variant runs as a job "Applying attributes…" / „Attribute werden übernommen …“ with progress; per-item errors offer [Ignore] [Ignore All] [Try Again] [Cancel] ("An error occurred applying attributes to the file: %@" + reason). Unlocking processes parents before children; locking processes children before parents.
- Mac implementation: Attribute job of `FileOperationEngine` using `URL.setResourceValues` (`isUserImmutable`, `isHidden`, `isExcludedFromBackup`), error handling through `ErrorResolver`, undo as one group.
- Notes: —

**PANE-137 · Sharing tab (network sharing)** — `P2` · `partial` · owner: ExplorerDialogsUI(SharingTab)
- Behaviour: Folder "Sharing" / „Freigabe“ tab: "Network File and Folder Sharing" with the state "Not Shared" / „Nicht freigegeben“ or "Shared" and the network path as `smb://<LocalHostName>.local/<share>` with a copy button; [Share…] (`share.specificPeople`: pick users and a permission level Read / Read & Write, applied to the folder's permissions like Finder's File Sharing) and [Advanced Sharing…] (`share.advancedSharing`: "Share this folder" check box, share name). When File Sharing is off: "File Sharing is turned off. Turn it on in System Settings." / „Die Dateifreigabe ist deaktiviert. Aktiviere sie in den Systemeinstellungen.“ with [Open Sharing Settings…]. Adding or removing a share asks for administrator authentication.
- Mac implementation: `/usr/sbin/sharing -l` (parse), `sharing -a <path> -S <name> -s 001` / `sharing -r <name>` through `PrivilegedExecutor`; `SCDynamicStoreCopyLocalHostName`; deep link `x-apple.systempreferences:com.apple.Sharing-Settings.extension`. DEV-056.
- Notes: Partial: no simultaneous-user limit, no offline caching, the global File Sharing switch stays in System Settings. German uses „Freigabe“ for network sharing (Appendix A open issue 8).

**PANE-138 · Customize: Optimize this folder for** — `P1` · `full` · owner: ExplorerDialogsUI(CustomizeTab)
- Behaviour: "What kind of folder do you want?" / „Welche Art von Ordner möchtest du?“ — "Optimize this folder for:" pop-up General items · Documents · Pictures · Music · Videos (German Allgemeine Objekte · Dokumente · Bilder · Musik · Videos) and "Also apply this template to all subfolders" / „Vorlage auch für alle Unterordner übernehmen“, applied on Apply/OK. A preview line lists the template's columns ("Columns: Name, Date, Tags, Size, Rating"). Choosing a type resets the folder's preset fields to the new template (unless pinned) and wins over automatic detection.
- Mac implementation: Writes `folderType` (source `user`) in `ViewSettingsStore`; the subfolder option stores a subtree rule (Appendix B §B.4.3, §B.4.5); templates per Appendix C §C.2.1. Also `view.optimizeFolderFor` (View ▸ Folder View ▸, applied at once) and `file.customizeFolder` "Customize This Folder…" (opens this tab).
- Notes: VIEW-071…VIEW-073. Settings are app-level, never in `.DS_Store`.

**PANE-139 · Customize: folder picture** — `P2` · `full` · owner: ExplorerDialogsUI(CustomizeTab)
- Behaviour: "Folder pictures: Choose a file to show on this folder icon." with [Choose File…] / [Datei auswählen …] and [Restore Default] / [Standard wiederherstellen] and a thumbnail preview. The chosen image appears on the folder's thumbnail in icon layouts and on Home tiles. Applied on Apply/OK.
- Mac implementation: Per-folder `folderPicture` bookmark in `ViewSettingsStore` (Appendix B §B.4.1); `NSOpenPanel` with `allowedContentTypes = [.image]`; `ThumbnailService` composes it onto the folder icon.
- Notes: VIEW-156. Setting a real custom macOS icon is PANE-140.

**PANE-140 · Customize: folder icon** — `P1` · `full` · owner: ExplorerDialogsUI(CustomizeTab)
- Behaviour: "Folder icons: You can change the icon to show a different icon. If you change the icon, it will no longer show a preview of the folder's contents." with [Change Icon…] / [Anderes Symbol …], which opens a sheet with the sources Images (any image or `.icns` file), Symbols (an SF Symbol composited on the folder template with a tint colour), Emoji, Apps (an app's icon) and Paste (clipboard image), plus [Restore Default]. The custom icon is a real macOS custom icon, visible in Finder and other apps. Requires write access (otherwise the button is disabled with an explanation).
- Mac implementation: `NSWorkspace.setIcon(_:forFile:options:)` (writes `Icon\r` for folders), `setIcon(nil, …)` to restore; composites rendered with `NSImage` drawing. DEV-026 (volume icons).
- Notes: macOS 26 Finder folder colour/symbol customization is used only if exposed through public API (open issue).

**PANE-141 · Location tab of known folders** — `P2` · `n/a` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: Not applicable: macOS does not support relocating Desktop, Documents, Downloads and the other standard folders (TCC and iCloud Desktop & Documents depend on the fixed paths). Closest alternative: a read-only row "iCloud Desktop & Documents: On/Off" / „iCloud – Schreibtisch & Dokumente: Ein/Aus“ in the General tab of these folders with a link to iCloud settings.
- Mac implementation: Detect whether `~/Desktop` resolves into `~/Library/Mobile Documents/com~apple~CloudDocs/Desktop`.
- Notes: Documented in docs/FEATURES.md.

**PANE-142 · Multiple-item Properties (General)** — `P0` · `full` · owner: ExplorerDialogsUI(PropertiesModel)
- Behaviour: One combined window for the whole selection (not one per item): multi-item icon, "%lld Files, %lld Folders" / „%lld Dateien, %lld Ordner“, "Type: All of type %@" / „Typ: Alle vom Typ %@“ or "Multiple types" / „Verschiedene Typen“, "Location: All in %@" / „Ort: Alle in %@“ or "Various folders" / „Verschiedene Ordner“, Size and Size on disk computed live including folder contents (PANE-135 engine, summed), Attributes Read-only and Hidden as **tri-state** check boxes (mixed = indeterminate). Applying attribute changes asks the Confirm Attribute Changes question when folders are included.
- Mac implementation: `PropertiesModel(items:)` aggregates type and parent sets; tri-state via `NSButton.allowsMixedState` wrapped for SwiftUI. Opened by `file.properties` (`⌘I`) with a multiple selection.
- Notes: Finder's `⌃⌘I` Summary Info is not bound (see open issues). MAC-G026 (tags for multiple items).

**PANE-143 · Multiple-item Details tab** — `P1` · `full` · owner: ExplorerDialogsUI(DetailsTab)
- Behaviour: Lists the properties shared by all selected files; differing values show "Multiple values" / „Mehrere Werte“; read-only mixed values are dimmed. Editing a value sets it on every selected file on Apply/OK, as one `PropertyWriter` job with a progress sheet, a per-file error list and one undo group.
- Mac implementation: Batch writers of PANE-075.
- Notes: —

#### 6.5.12 Properties: volumes

**PANE-144 · Volume General tab** — `P0` · `full` · owner: ExplorerDialogsUI(VolumeGeneralTab)
- Behaviour: Volume icon and editable **label** (renames the volume on Apply/OK; administrator only where the system requires it). "Type:" Internal Disk · External Disk · Disk Image · Network Volume · Optical Disc; "File system:" (e.g. "APFS (Encrypted)", "Mac OS Extended (Journaled)", "ExFAT", "MS-DOS (FAT32)", "NTFS" read-only); rows "Used space:", "Free space:", "Capacity:" each with the exact bytes and the adaptive value ("123,456,789,012 bytes  114 GB"), plus the Mac extra "Purgeable:" when non-zero; a **donut chart** (used = accent colour, free = secondary, purgeable = striped) with matching colour swatches and the caption "%@" (volume name); [Details…] (Storage settings) and [Clean Up…] (PANE-145); "Allow Spotlight to index this disk" (PANE-146); Mac extras "Mount point:" and, for external volumes, "Ignore ownership on this volume" (administrator). Encryption status appears as a lock badge and a row.
- Mac implementation: `volumeName` (settable via `setResourceValues`, fallback `diskutil rename`), `volumeLocalizedFormatDescription`, `volumeTypeName`, `volumeTotalCapacity`, `volumeAvailableCapacity`, `volumeAvailableCapacityForImportantUsage` (purgeable = important − available), DiskArbitration device model ("Disk Image"); Swift Charts `SectorMark(innerRadius: .ratio(0.6))`; `diskutil apfs list -plist` for encryption; `diskutil enableOwnership/disableOwnership` via the helper (DEV-171). Rename = `file.rename` "Rename Volume…". DEV-018, DEV-016.
- Notes: Accessibility value of the donut: "Used %@ of %@" / „%@ von %@ belegt“ (PANE-167).

**PANE-145 · Volume cleanup and storage details** — `P2` · `partial` · owner: ExplorerDialogsUI(VolumeGeneralTab)
- Behaviour: [Details…] opens System Settings ▸ General ▸ Storage. [Clean Up…] / [Bereinigen …] opens the Clean Up sheet of DEV-021 for this volume, which owns its categories, thresholds and actions (this volume's Trash, MacExplorer's caches, user caches, files of 1 GB or more, Downloads added more than 90 days ago); nothing is removed without an explicit [Clean Up]. No system cleanup.
- Mac implementation: Deep link `x-apple.systempreferences:com.apple.settings.Storage`; command `drive.cleanUp`; sizes via `FolderSizeCalculator`. DEV-021.
- Notes: Partial: system cleanup belongs to macOS Storage settings.

**PANE-146 · Volume compression and indexing** — `P2` · `partial` · owner: ExplorerDialogsUI(VolumeGeneralTab)
- Behaviour: "Allow Spotlight to index this disk" / „Spotlight-Indizierung dieses Volumes erlauben“ with the status "Indexing enabled" / "Indexing disabled" / "Indexing…"; changing it asks for administrator authentication (or, on external volumes without authentication, writes the root marker file that takes effect at the next mount, stated in a note). The Windows "Compress this drive" check box is omitted.
- Mac implementation: `mdutil -s` to read, `mdutil -i on|off <volume>` via `PrivilegedExecutor`; `.metadata_never_index` at the volume root. DEV-168.
- Notes: Partial: APFS has no volume compression switch (per-file compression: PANE-116).

**PANE-147 · Tools: error checking** → specified in the Devices area: DEV-019 (`drive.firstAid` "Check for Errors…" / „Auf Fehler überprüfen …“: a progress sheet that verifies the volume with `diskutil verifyVolume` and offers [Repair] when errors are found; a repair that needs administrator rights runs through `PrivilegedExecutor` with the system authentication prompt (D-55, DEV-204); the startup volume can only be verified, and repair shows "Repair the startup disk from macOS Recovery." / „Repariere das Startvolume in der macOS-Wiederherstellung.“; [Show Details] reveals the raw log). The S.M.A.R.T. status belongs to the Hardware section (DEV-022, PANE-149).

**PANE-148 · Tools: optimize and defragment** — `P2` · `n/a` · owner: ExplorerDialogsUI(VolumeToolsTab)
- Behaviour: Not applicable: APFS on SSDs needs no defragmentation and TRIM is automatic. Closest alternative: an informational row "macOS optimizes drives automatically." / „macOS optimiert Laufwerke automatisch.“ with the media type (SSD/HDD) and "TRIM support: Yes/No".
- Mac implementation: `diskutil info -plist` (`SolidState`), `system_profiler SPNVMeDataType SPSerialATADataType -json` for TRIM. DEV-020.
- Notes: Documented in docs/FEATURES.md.

**PANE-149 · Hardware tab** → specified in the Devices area: DEV-022 (Properties ▸ Hardware lists the disks of the volume with Name, Type and the key/value block Vendor, Model, Connection, Bus, Media name, Media size, Removable, Internal, Solid state, SMART status, Partition scheme; [System Information…] opens System Information; data from DiskArbitration and `diskutil info -plist`).

**PANE-150 · Quota tab** — `P2` · `n/a` · owner: ExplorerDialogsUI(VolumeGeneralTab)
- Behaviour: Not applicable: macOS has no per-user disk quotas on APFS. Closest alternative: when an APFS volume has a quota or reserve, the General tab shows a read-only row "Volume quota: %@ · Reserve: %@" / „Volume-Kontingent: %@ · Reserve: %@“.
- Mac implementation: `diskutil apfs list -plist` → `CapacityQuota`, `CapacityReserve`. DEV-023.
- Notes: Documented in docs/FEATURES.md.

**PANE-151 · ReadyBoost tab** — `P2` · `n/a` · owner: ExplorerDialogsUI(VolumeGeneralTab)
- Behaviour: Not applicable: macOS has no ReadyBoost equivalent; no alternative is offered (memory management is automatic). The tab is omitted.
- Mac implementation: —
- Notes: Documented in docs/FEATURES.md. DEV-023.

**PANE-152 · Volume Sharing, Security, Previous Versions, Customize** — `P2` · `partial` · owner: ExplorerDialogsUI(PropertiesWindowController)
- Behaviour: Volumes reuse the tab components: Sharing (share the volume root, PANE-137), Security (permissions of the mount point, PANE-120…PANE-123), Previous Versions (Time Machine backups of the volume, PANE-130), Customize (custom volume icon, PANE-140). Tabs whose data source is unavailable (for example Security on FAT/exFAT without permissions) are omitted.
- Mac implementation: Same tab views with a volume `ItemRef`; custom volume icons write `.VolumeIcon.icns` via `NSWorkspace.setIcon` (HFS+/APFS). DEV-023, DEV-026.
- Notes: Partial: inherits the limits of each reused tab.

**PANE-153 · Network volume properties** — `P2` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: A mounted share's General tab shows Type "Network Volume" / „Netzwerkvolume“, "Server: smb://nas.local/Photos", "Connected as: %@", "Protocol: SMB" (the protocol family: SMB, NFS, WebDAV, AFP, FTP), the capacity chart, and [Disconnect] / [Trennen]; tabs General, Security, Previous Versions, Customize.
- Mac implementation: `volumeURLForRemounting` / `NetFSCopyURLForRemountingVolume`, `volumeTypeName` (smbfs, nfs, webdav, afpfs) and the remount URL's scheme (`VolumeNaming.protocolName`); `network.disconnect`. The SMB dialect, signing and encryption (`smbutil statshares`) are not shown in 1.0.
- Notes: —

#### 6.5.13 Properties: aliases, links and special locations

**PANE-154 · Alias tab (shortcut properties)** — `P1` · `partial` · owner: ExplorerDialogsUI(AliasTab)
- Behaviour: Aliases get an "Alias" tab: "Kind: Alias", "Original: %@" (POSIX path, or "Not found" / „Nicht gefunden“), [Select New Original…] / [Neues Original auswählen …] (re-creates the alias bookmark to the chosen item), [Show Original] / [Original zeigen], [Change Icon…] (PANE-156), and Comment (stored as the Finder comment). Symbolic links get "Kind: Symbolic link" and an editable "Target:" field (validated; the link is re-created atomically on Apply/OK, relative targets stay relative). Windows `.lnk` files on shared volumes get a read-only "Windows Shortcut" tab with target, arguments, start in, shortcut key, run mode, comment and icon location.
- Mac implementation: `URL.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`, `URL(resolvingAliasFileAt:)`; `FileManager.createSymbolicLink` / `destinationOfSymbolicLink`; MS-SHLLINK reader (DEV-181). Properties `linkTarget`, `linkStatus`. DEV-176, DEV-177, DEV-179.
- Notes: Partial: Start in, Run and Shortcut key have no meaning for aliases; `.lnk` is read-only.

**PANE-155 · Open File Location / Show Original** → specified in the Navigation area: NAV-125 (`file.openFileLocation`, `⌥⌘R`, Finder preset `⌘R`; navigates the current tab to the parent folder and selects the item; titled "Show Original" / „Original zeigen“ for aliases and symlinks). Alias-specific rule added here: an alias is resolved without `.withoutMounting`, so an original on an unmounted server volume is remounted first (with the system authentication UI) and the tab navigates only after the mount succeeded; a broken alias or link shows the DEV-178 alert instead of navigating. The command also appears as [Show Original] in the Alias tab (PANE-154, DEV-177) and in the link preview (PANE-090).

**PANE-156 · Change icon of an alias** — `P2` · `full` · owner: ExplorerDialogsUI(IconPickerSheet)
- Behaviour: [Change Icon…] on the Alias tab opens the icon sheet of PANE-140 for the alias file itself (the original keeps its icon); [Restore Default] removes the custom icon.
- Mac implementation: `NSWorkspace.setIcon(_:forFile:options:)` on the alias file.
- Notes: —

**PANE-157 · Run as administrator (shortcut)** — `P2` · `n/a` · owner: ExplorerDialogsUI(AliasTab)
- Behaviour: Not applicable: macOS has no per-alias elevation and GUI apps are not launched as root. Closest alternative: none; administrator actions are requested per operation through the system authentication dialog. The "Advanced…" button of the Windows Shortcut tab is omitted.
- Mac implementation: —
- Notes: Documented in docs/FEATURES.md.

**PANE-158 · Internet shortcut Link tab** — `P2` · `full` · owner: ExplorerDialogsUI(LinkTab)
- Behaviour: `.webloc`, `.inetloc`, `.url` (and `.ftploc`, `.mailloc`) get a "Link" / „Link“ tab with an editable "URL:" field (validated as an absolute URL; invalid input disables Apply with "Enter a valid URL." / „Gib eine gültige URL ein.“), [Open] and [Change Icon…]. The favicon is fetched only when the user clicks [Load Icon] / [Symbol laden].
- Mac implementation: `.webloc`/`.inetloc` as property list (key `URL`) written with `PropertyListSerialization` in the file's existing format (XML or binary); `.url` INI (`[InternetShortcut]` / `URL=`); `URL(string:)` validation. DEV-180.
- Notes: Windows "Visits" and "Shortcut key" are not applicable.

**PANE-159 · Broken shortcut handling** → specified in the Devices area: DEV-178 (alert with [Delete Alias] [Fix Alias…] [OK], `file.fixAlias`).

**PANE-160 · Recycle Bin Properties** → specified in the Devices area: DEV-101 (MacExplorer has no Trash Properties sheet: `trash.settings` and Properties on the Trash open Settings ▸ Files ▸ Delete and Trash, Appendix B §B.1.2; keys `files.trash.removeImmediately`, `files.trash.maxSizeGB`, `files.confirmTrash`).

**PANE-161 · Trash item Properties** — `P1` · `full` · owner: ExplorerDialogsUI(GeneralTab)
- Behaviour: Properties of an item in the Trash: General tab with name, "Origin:" / „Ursprung:“ (the original folder), Type, Size, Size on disk, Created, Modified, Accessed, "Deleted:" / „Gelöscht:“ (date), attributes read-only, and a [Restore] / [Wiederherstellen] button that moves the item back to its origin (missing parent folders are re-created after asking; conflicts use the operations engine's dialogs) and closes the window. The name cannot be edited. Items trashed by Finder whose origin is unknown show "Origin: Unknown" / „Ursprung: Unbekannt“ and Restore is replaced by Restore To…
- Mac implementation: Origin from `TrashInventory` (MacExplorer `TrashLedger`, then Finder `.DS_Store` `ptbL`/`ptbN`); Deleted = `addedToDirectoryDate`; `trash.restore`, `trash.restoreTo`. Needs Full Disk Access (DEV-106).
- Notes: Double-click on a Trash item opens this window (`files.trash.doubleClick`). See the open issue on "Put Back".

**PANE-162 · This Mac Properties** — `P2` · `full` · owner: ExplorerDialogsUI(AboutThisMacWindow)
- Behaviour: Properties on This Mac (or `tools.aboutThisMac` "About This Mac" / „Über diesen Mac“) opens MacExplorer's own window with the groups "Device specifications" / „Gerätespezifikationen“ (Computer name, Model with marketing name, Chip, Memory, Serial number — hidden until clicked —, Startup disk, Uptime) and "macOS specifications" / „macOS-Spezifikationen“ (version with marketing name, build), and the buttons [Copy] (all values as text), [More Info…] (System Settings About), [System Report…] (System Information). Renaming the computer links to System Settings ▸ General ▸ Sharing.
- Mac implementation: `SCDynamicStoreCopyComputerName`, `sysctlbyname("hw.model")`, `system_profiler SPHardwareDataType -json` (`machine_name`), `machdep.cpu.brand_string`, `ProcessInfo.physicalMemory`, IOKit `IOPlatformSerialNumber`, `ProcessInfo.operatingSystemVersionString`; deep link `x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension`. DEV-008.
- Notes: —

**PANE-163 · Network Properties** — `P2` · `full` · owner: ExplorerCommands(NetworkCommands)
- Behaviour: Properties on the Network node or page opens System Settings ▸ Network (Windows opens Settings ▸ Network & internet); no MacExplorer window.
- Mac implementation: `network.settings` "Network Settings…" / „Netzwerkeinstellungen …“ → `NSWorkspace.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)`.
- Notes: —

**PANE-164 · Library Properties** — `P2` · `full` · owner: ExplorerDialogsUI(LibraryPropertiesWindow)
- Behaviour: "Library locations:" list with the default save location marked by a check mark, [Set save location] / [Speicherort festlegen], [Add…] / [Hinzufügen …], [Remove] / [Entfernen]; "Optimize this library for:" General items · Documents · Pictures · Music · Videos; "Size of files in library: %@" (summed live across locations, PANE-135 engine); "Attributes: [x] Shown in navigation pane"; [Change library icon…] (PANE-140 sheet), [Restore Defaults]; OK/Cancel/Apply.
- Mac implementation: `LibraryStore` (PANE-011); `tools.manageLibrary` "Manage Library…" also opens it. DEV-108.
- Notes: "Set public save location" and "Shared" are omitted (single-user).

#### 6.5.14 Cross-cutting concerns for the panes

**PANE-165 · Localization of pane strings and formats** — `P0` · `full` · owner: all UI packages (ExplorerChromeUI, ExplorerBrowserUI, ExplorerDialogsUI, ExplorerPreview)
- Behaviour: Every pane label, section heading, property name, message, placeholder and tooltip exists in English and German; the system language decides, English is the fallback. Counts use plural variations ("%lld items" / „%lld Objekte“, "%lld items selected", "Contains %lld Files, %lld Folders"). Sizes follow D-02 (`view.sizeUnits`), dates D-22 and Appendix C §C.4, numbers use the locale ("1,234" / „1.234“). German texts follow D-12 (Eigenschaften, Objekt/Objekte, Auswerfen, Teilen, „du“, „… “ with a space). Layouts mirror correctly in right-to-left languages (Gallery scrubber, pane order) so that adding such a language needs no layout work.
- Mac implementation: One String Catalog per package with semantic keys (`pane.details.multipleValues`, …); property titles are catalog keys of `PropertyCatalog`, never raw Spotlight names; `make l10n-check` and `LocalizationAudit`; pseudo-localization (double-length strings) and forced RTL runs in snapshot tests.
- Notes: MAC-G086, MAC-G087, MAC-G088, OPS-G037.

**PANE-166 · TCC onboarding for panes** → specified in the Devices area: DEV-200 (usage strings, pre-prompt explanations and the Full Disk Access onboarding; the panes show the denial states of PANE-094 and DEV-162).

**PANE-167 · Accessibility of panes and dialogs** — `P1` · `full` · owner: all UI packages (ExplorerChromeUI, ExplorerBrowserUI, ExplorerDialogsUI, ExplorerPreview)
- Behaviour: Every custom control has a VoiceOver label, value and help: tree rows (PANE-038), Home sections as headed groups, Gallery thumbnails ("%@, %@" name and date) and scrubber (adjustable), details-pane rows ("Label, value"), the rating control (adjustable 0–5, value "3 stars" / „3 Sterne“), capacity bars and the donut ("Used %@ of %@" / „%@ von %@ belegt“), status bar segments, preview states. All panes and Properties tabs are reachable and operable with the keyboard (F6 cycling, `⇥`, Full Keyboard Access). Increase Contrast, Reduce Transparency and Reduce Motion are honoured; the tree honours the system sidebar icon size. Operation and calculation completions are announced.
- Mac implementation: `NSAccessibility` protocols on AppKit views, SwiftUI accessibility modifiers; `NSWorkspace.accessibilityDisplayShouldIncreaseContrast` / `…ShouldReduceTransparency` / `…ShouldReduceMotion`; automated audits with `XCUIApplication.performAccessibilityAudit()` in hosted UI tests.
- Notes: A11Y-G005, A11Y-G007, A11Y-G010, A11Y-G011, A11Y-G015, A11Y-G016, A11Y-G082. Windows Alt mnemonics are not applicable (Full Keyboard Access instead).

**PANE-168 · Terminology (Windows vs Mac wording)** — `P1` · `full` · owner: ExplorerCore(L10n)
- Behaviour: There is **no terminology setting** (Appendix B §B.6): one vocabulary per language, fixed by D-12. For this area: Properties / Eigenschaften (dialog and ⌘I item "Properties…" / „Eigenschaften …“), Trash / Papierkorb, This Mac / Dieser Mac, Home / Start, Gallery / Katalog, Quick access / Schnellzugriff, Favorites / Favoriten, Recent / Zuletzt verwendet, Navigation pane / Navigationsbereich, Details pane / Detailbereich, Preview pane / Vorschaubereich, Status bar / Statusleiste, Eject / Auswerfen, Share / Teilen, item / Objekt, alias / Alias, Open File Location / Dateipfad öffnen, Show Original / Original zeigen, Restore / Wiederherstellen; macOS names for system folders (Movies, Schreibtisch, Programme) come from the system's localized names.
- Mac implementation: Terms are ordinary catalog strings; a glossary test in `LocalizationAudit` fails when a pane string uses a banned variant (for example „Element“, „Informationen“ for Properties, „Get Info“).
- Notes: Research proposal of a Windows/Mac wording switch is superseded (D-12). OPS-G036.

**PANE-169 · Order and folding of the sections** — `P1` · `full` · owner: ExplorerModel(NavigationTreeModel) with ExplorerChromeUI(NavigationPaneViewController) and ExplorerCore(NavigationSectionOrder)
- Behaviour:
  - The sections are Cloud, Quick access, Locations, Tags, Workspaces and Servers, by default in this order. Home and Gallery stay on top and are no section. Workspaces and Servers are the last rows of the pane in every style and layout, below the Trash.
  - The user drags a section by its heading: an insertion line shows only between sections, never inside one, and the section moves with its rows. Every section has a heading with *Headings*; with *Lines* these are Workspaces and Servers, which can be put between any two groups. Dropping a heading at its own place does nothing. A heading is never taken for a pin, a server or a file, and none of these for a section.
  - The menu of a heading has **Move Up** / „Nach oben bewegen“ and **Move Down** / „Nach unten bewegen“ (disabled at the ends) and **Restore Default Section Order** / „Standardreihenfolge der Abschnitte wiederherstellen“, which is also in View ▸ Navigation Pane and in the menu of the pane background. VoiceOver has the moves as actions of the heading and announces the new position. For the keyboard, Settings ▸ Navigation ▸ Navigation pane lists all sections with buttons to move them.
  - The order is one setting for all windows and applies at once. A section that is hidden or empty keeps its place; a move in the pane goes past it, so that every move is visible. Names this version does not know (from a newer one) stay in the setting; sections it lacks are added at their default place.
  - The Trash is the last row of Locations with *Headings*. With *Lines* it stands below Tags, or below Locations when the user puts Locations further down.
  - Workspaces and Servers are folded by default, whether they have rows or not; the other sections are unfolded. What the user folds or unfolds is saved, is the same in every tab and window and survives a relaunch. A section that a drag or *Expand to Current Folder* unfolds is not saved as unfolded.
  - A new workspace, server or server group unfolds its section, so that the new row is visible and can be renamed. The + button of the Servers heading works while the section is folded. Each heading has its own chevron at the trailing edge that follows `navigation.pane.disclosureTriangles` like the other triangles; AppKit's button for group rows shows only under the pointer, which makes a folded section look empty.
- Mac implementation: `navigation.pane.sectionOrder` and `ui.navigationPane.expandedSections`; `NavigationSectionOrder` (ExplorerCore) reads the stored names, `NavigationTreeModel.sectionSpans` maps the root rows to sections. Private pasteboard type `de.macexplorer.navigationSection`; the drop position comes from the pointer and the middle of the sections, and `setDropItem(nil, dropChildIndex:)` puts the line between them. Commands `nav.moveSectionUp`, `nav.moveSectionDown`, `nav.resetSectionOrder`. The rows glide with `moveItem(at:inParent:to:inParent:)`; with Reduce Motion they change at once.
- Notes: Mac extension (the order of Windows is fixed); replaces the fixed order of D-48 (D-136). The menu of the first breadcrumb chevron (NAV-013) keeps its fixed order.

#### 6.5.15 Open issues

1. **Middle-click background tab.** Appendix A §3.5 says middle-click on a navigation-pane node, breadcrumb segment, Home tile or folder opens a **background** tab, while Appendix B `general.tabs.openInBackground` (default false) states that tabs from middle-click and ⌘-click open in the foreground. PANE-024 and PANE-041 follow Appendix B; the two appendices must agree.
2. **German label of Expand to Open Folder.** Appendix A titles `nav.expandToOpenFolder` „Erweitern, um Ordner zu öffnen“; Appendix B labels `navigation.pane.expandToOpenFolder` „Zum geöffneten Ordner erweitern“. One wording (German Windows uses „Erweitern, um Ordner zu öffnen“) must be chosen for both.
3. **"Put Back" vs "Restore".** Appendix C §C.2.4 names the details-pane button of Trash items [Put Back], while Appendix A's `trash.restore` is titled "Restore" / „Wiederherstellen“. PANE-079 and PANE-161 use the command title; Appendix C should be aligned.
4. **Settings the research proposes but the catalog lacks.** Treated as fixed behaviour here: automatic folder size in the details pane (on for local, "Calculate" link on network volumes, PANE-077); no autoplay in the media preview (PANE-087); Properties always OK/Cancel/Apply (PANE-107). If any of these should be user-configurable, Appendix B needs keys.
5. **Gallery size slider default.** Plan §5.5 describes Gallery with a size slider, but the slider lives in the status bar and `view.statusBar.iconSizeSlider` defaults to off (Appendix B). PANE-061 follows Appendix B (pinch, ⌘-scroll and ⌘+/⌘− always work); decide whether Gallery should show the slider regardless of the key.
6. **Finder's `⌃⌘I` (Show Summary Info).** Research PANE-142 maps it to the combined multi-item Properties window; Appendix A binds nothing to `⌃⌘I`. Adding it as a hidden alternate of `file.properties` in the Finder preset would keep Finder muscle memory.
7. **Finder comment writing (D-25).** Finder displays the comment stored in `.DS_Store`; the `kMDItemFinderComment` xattr alone is visible to Spotlight and MacExplorer but not in Finder's Get Info. PANE-075 adds an Apple Event to Finder when Automation permission is granted; confirm that this optional Automation prompt is acceptable under §4.10.
8. **Rating for non-image files.** PANE-075 stores the rating of non-image files in the `com.apple.metadata:kMDItemStarRating` xattr; whether Spotlight imports it (so that `rating:` searches and the Rating column of other tools see it) must be verified on macOS 26.
9. **macOS 26 folder customization API and glTF loading.** Whether Finder's folder colour/symbol customization (PANE-140) and RealityKit glTF loading (PANE-092) are exposed through public API on macOS 26 is unverified; the fallbacks (custom icon composite, "No preview available.") are specified.
10. **Unverified Windows strings.** The preview messages (PANE-094), the status-bar button tooltips (PANE-103), the Favorites empty-state text (PANE-040) and the Confirm Attribute Changes wording (PANE-136) are quoted from research marked "(verify)"; the German texts are MacExplorer translations in the „du“ form and deliberately differ from German Windows („Sie“).
11. **Filtered count owner.** VIEW-065 and 03-views open issue 12 name PANE-102 for the "N items (filtered)" text and its clear (×) button. This area specifies both in the item-count segment (PANE-101), and PANE-102 points there; VIEW-065 should reference PANE-101.
12. **`go.recents` in DEV-114.** NAV-076 (and check/01-nav) map `go.recents` (`⇧⌘F`) to Home with the Recent section focused, and plan §4.3 has no `recents` location; PANE-046 follows NAV-076. DEV-114 still lists Recents as a separate Mac-only location with its own query; it should drop that location and reference NAV-076.
13. **Cycle and chain around Clear History.** PANE-051 now points to NAV-064, the full specification. VIEW-096 still points to PANE-051 (two hops); it should point to NAV-064 directly. DEV-061's note "depends on PANE-005" now points to a cross-reference and can be removed.
14. **Volume Properties tab list.** PANE-107 lists the volume tabs General, Tools, Hardware, Sharing, Security, Previous Versions, Customize, and PANE-148 places an informational row on the Tools tab. DEV-018 lists General · Hardware · Sharing · Security · Previous Versions · Customize, with [Check for Errors…] (DEV-019) on the General tab and no Tools tab. One tab list must be chosen. Until then PANE-147 names no entry point of its own.
15. **Hardware details dropped with PANE-149.** DEV-022 now owns the Hardware tab. The former PANE-149 also proposed a physical disk → container → volume tree, Revision and BSD name rows and German button text; DEV-022 should add them if they are wanted.
16. **German "View only" for iCloud sharing.** Resolved by D-75: read-only access reads "View only" / „Nur anzeigen“ and read-write access "You can make changes" / „Du kannst Änderungen vornehmen“ in PANE-074, DEV-070 and the ExplorerSystem catalog (`cloud.sharing.viewOnly`, `cloud.sharing.canMakeChanges`). Verified on macOS 27.0.1: the share sheet's options for invited people read „Bearbeitung erlauben“ (Can make changes) and „Darf nur ansehen“ (Can view only); they describe invitees, while the status line describes the viewer's own access.
