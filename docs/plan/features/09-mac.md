[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.9 Mac-specific must-haves of a Finder replacement

This area specifies what a Mac user expects from any Finder replacement although Windows File Explorer has no counterpart: the system Quick Look panel, Finder tags beyond the Tags column, importing Finder's sidebar, the iCloud Drive and File Provider safety warnings, progress that other apps publish for files, AppleScript and launcher interoperability with tools that target Finder, production readiness (diagnostics, settings migration, export, reset, uninstall, integration health), localization of the system-facing surfaces (Info.plist, Services, App Intents, DMG; the in-app help is English only by D-61), and the Services-based Finder habits in context menus. The Windows column of each entry names the closest Windows concept; where there is none, the behaviour is Finder parity presented with MacExplorer's Windows semantics (Properties, command IDs, confirmations). The other topics this area owns (packages, AirDrop, Get Info parity, Go to Folder, Connect to Server, spring-loaded folders, Finder pasteboard interoperability, Dark Mode) are defined under their existing IDs in the navigation, operations, panes, views and devices research; this section references them and adds only the MAC-G features (see Open issues, item 1).

Conventions: German strings are given in „…“ and follow D-12, D-39, D-40 and D-47 (Übersicht = Quick Look, Objekt/Objekte, Papierkorb, Teilen, Einsetzen = Paste, „Alias einsetzen“ = Paste Shortcut, „Wiederherstellen“ = Restore (never Finder's "Put Back"), Navigationsbereich, Detailbereich, Vorschaubereich, Befehlsleiste, Adressleiste, Statusleiste; the variants „Einfügen“ (for pasting) and „Vorschaufenster“ are not used; informal „du“, "Name …" with a space before the ellipsis, stored as U+00A0 + U+2026). `%@` / `%lld` are String Catalog placeholders; count-dependent strings use plural variations. "Settings › Tab › Section" refers to the Appendix B tab structure (D-06).

| ID | Name | Priority | Feasibility | Owner package |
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
| MAC-G012 | Quick Look accessibility | P1 | full | → Accessibility (A11Y-G017) |
| MAC-G020 | Tags section in the navigation pane | P1 | full | ExplorerChromeUI |
| MAC-G021 | Dropping items on a tag | P1 | full | ExplorerChromeUI |
| MAC-G022 | Tag registry and seeding from Finder | P1 | partial | ExplorerStores |
| MAC-G023 | Tag management (Settings › Navigation › Tags) | P1 | full | ExplorerDialogsUI |
| MAC-G024 | Favorite tags from the menu (Finder ⌃1…⌃7 not adopted) | P1 | full | ExplorerCommands |
| MAC-G025 | Tags in the Home view | P2 | full | ExplorerBrowserUI |
| MAC-G026 | Tags in Properties for multiple items | P2 | full | ExplorerDialogsUI |
| MAC-G030 | Import of Finder sidebar Favorites into Quick access | P2 | partial | ExplorerSystem |
| MAC-G031 | Import of Connect to Server favorites and recent servers | P2 | partial | ExplorerSystem |
| MAC-G032 | Pins and Finder's sidebar (no automatic mirroring) | P2 | partial | ExplorerCommands |
| MAC-G040 | "Show warning before removing from iCloud Drive" setting | P1 | full | ExplorerStores |
| MAC-G041 | Warning when moving items out of iCloud Drive | P0 | full | ExplorerOperations |
| MAC-G042 | Warning when deleting items in iCloud Drive | P0 | full | ExplorerOperations |
| MAC-G043 | Shared iCloud items: move and delete warnings | P1 | partial | ExplorerOperations |
| MAC-G044 | Desktop & Documents in iCloud: same protection | P1 | full | ExplorerOperations |
| MAC-G045 | Declared warnings of other File Provider domains | P2 | partial | ExplorerSystem |
| MAC-G050 | Subscribing to other apps' file progress in visible folders | P1 | full | ExplorerFileSystem |
| MAC-G051 | Presenting other apps' progress (icons, Status column, cancel) | P1 | full | ExplorerBrowserUI |
| MAC-G052 | Partial download files without published progress | P2 | full | ExplorerFileSystem |
| MAC-G053 | Items with foreign progress are busy | P1 | full | → Operations (OPS-G016) |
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
| MAC-G083 | Accessibility labels, tooltips and help tags | P0 | full | → Accessibility (A11Y-G019) |
| MAC-G084 | Help in both languages | P1 | full | App |
| MAC-G085 | DMG window text | P1 | full | App (build scripts) |
| MAC-G086 | Language selection (system list, per-app override, English fallback) | P0 | full | App |
| MAC-G087 | Locale formats for dates, numbers and sizes | P0 | full | ExplorerCore |
| MAC-G088 | Localization test suite | P0 | full | ExplorerCore |
| MAC-G090 | "Folder Actions Setup…" | P2 | full | ExplorerCommands |
| MAC-G091 | Terminal's "New Terminal (Tab) at Folder" services | P2 | full | ExplorerSystem |
| MAC-G092 | AppKit Services section in context menus | P1 | full | ExplorerBrowserUI |

#### 6.9.1 Quick Look panel

**MAC-G001 · Quick Look panel host and responder-chain control** — `P0` · `full` · owner: ExplorerPreview(QuickLookPanelController)
- Behaviour:
  - `file.quickLook` toggles the system Quick Look panel for the selection of the focused surface: closed → opens with the items of MAC-G002; open → closes. Menu titles (File menu, context menus): "Quick Look" / "Quick Look “%@”" / "Quick Look %lld Items"; German „Übersicht“ / „Übersicht von „%@““ / „Übersicht von %lld Objekten“.
  - Each tab controls the panel on its own: after a tab switch, a window switch or a focus move between the navigation pane and the item list, the panel shows the items of the new controlling surface or closes (MAC-G007).
  - The panel floats above the browser windows, hides when MacExplorer is deactivated and returns on reactivation (system behaviour).
  - A surface that is not the current controller never changes the panel, even when its selection changes.
- Mac implementation:
  - `QLPreviewPanel.shared()` (QuickLookUI; one instance per app; not subclassed). The per-tab `BrowserViewController` (ExplorerBrowserUI) and `NavigationPaneViewController` (ExplorerChromeUI) implement `acceptsPreviewPanelControl(_:)` (true while they are first responder or its ancestor), `beginPreviewPanelControl(_:)` (sets `panel.dataSource`/`panel.delegate` to the tab's `QuickLookPanelController`) and `endPreviewPanelControl(_:)` (clears both). They reach the controller through the Model contract `PreviewControlling`.
  - The panel re-finds its controller itself when the key or main window changes; MacExplorer calls `panel.updateController()` on tab switches and on first-responder changes inside a window.
  - Every mutation is guarded by `panel.currentController === self`. Toggle: `if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }`.
  - `reloadData()` when the item list changes; `refreshCurrentPreviewItem()` when the current file's content changes on disk (`DirectoryWatcher` event).
  - Before switching items, `panel.displayState` is stored per URL for the session and returned through `QLPreviewItem.previewItemDisplayState`, so page, zoom and playback position come back.
  - All panel code is `@MainActor`.
- Notes: Windows has no Quick Look (closest: the preview pane, Alt+P, and PowerToys Peek, Ctrl+Space); MacExplorer offers both the preview pane and the panel. Entry points CMD-252, CMD-364. Depends on MAC-G002, MAC-G005, MAC-G007.

**MAC-G002 · Quick Look data source (selection, folder, collection)** — `P0` · `full` · owner: ExplorerPreview(QuickLookDataSource)
- Behaviour:
  - **Selection model** (default, `view.quickLook.scope = selection`, Finder parity): items = the selected items in view order; the panel starts at the focused (anchor) item. One selected item → one panel item that follows the list selection (MAC-G003). N > 1 → the panel's own previous/next control and index sheet; the title shows "3 of 12" (system, only when N > 1).
  - **Folder model** (`view.quickLook.scope = folder`): with exactly one selected item, items = every visible item of the view in view order (items in collapsed groups and filtered-out items excluded) and the panel starts at the selected item; ←/→ page through the folder. With several selected items the selection model applies.
  - **Collection model**: the Gallery and the slide show always use the whole visible collection, independent of the setting.
  - Aliases and symbolic links preview their resolved target; broken ones preview the alias or link file itself.
  - `previewItemTitle` = the display name exactly as the view shows it (localized folder names, extension hidden or shown per `view.fileNameExtensions`, original name for Trash items).
  - Virtual items without a file URL (This Mac, Network hosts, search scope tokens, tags) are skipped; if nothing remains, `file.quickLook` beeps and the panel does not open.
  - The item list is a value snapshot taken at open and at each reload; a background directory refresh never changes indices under the open panel.
- Mac implementation: `QLPreviewPanelDataSource` (`numberOfPreviewItems(in:)`, `previewPanel(_:previewItemAt:)`) over `[PreviewEntry]`, `PreviewEntry: NSObject, QLPreviewItem` (`previewItemURL`, `previewItemTitle`, `previewItemDisplayState`). Alias resolution `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])`. Setting `view.quickLook.scope` (Settings › View › Preview pane and Quick Look): "Quick Look shows: Selected items only · All items in the folder" / „Übersicht zeigt: Nur ausgewählte Objekte · Alle Objekte im Ordner“. Surface-specific URL rules: MAC-G008.
- Notes: the folder model reproduces PowerToys Peek for Windows users.

**MAC-G003 · Keyboard and selection coupling between panel and file view** — `P0` · `full` · owner: ExplorerBrowserUI(BrowserViewController)
- Behaviour:
  - While the panel is key, these keys act on the controlling view as if the panel were closed: ↑/↓ (list layouts), ←/→/↑/↓ (icon layouts), Page Up/Down, Home/End, type-ahead characters, ⌘⌫ (`file.moveToTrash`), ⌘O and ⌘↓ (`file.open`), ⌘C (`edit.copy`), ⌘X (`edit.cut`).
  - One panel item: every arrow key is forwarded; the view moves its selection and the panel shows the new item. Holding ↓ in Details view flips through the files.
  - Several panel items: ←/→ are consumed by the panel (previous/next inside the N items); the view moves its focus (not the selection) to the panel's current item and scrolls it into view, so the closing zoom lands on it. ↑/↓ are forwarded; the view applies its normal arrow behaviour (the multiple selection collapses to one item) and the panel switches to that single item.
  - Selection changes made in the window behind the panel (click, rubber band, Select All) reload the panel.
  - Reloads are coalesced to at most one per run-loop turn, so a held arrow key does not flood the Quick Look service.
- Mac implementation: `QLPreviewPanelDelegate.previewPanel(_:handle:)`: `keyDown` events the panel does not handle go to the item view's `keyDown(with:)` (returns true); key equivalents go through `NSApp.mainMenu?.performKeyEquivalent(with:)` so command validation applies. KVO on `currentPreviewItemIndex` updates `SelectionModel.focusedItem`. Type-ahead goes to the shared `TypeSelectEngine`. Key scope QL of Appendix A §3.
- Notes: Finder's exact ↑/↓ behaviour with several items is a verification item (Open issues, item 3). Depends on MAC-G001, MAC-G002, MAC-G004.

**MAC-G004 · Zoom transition from and to the item** — `P1` · `full` · owner: ExplorerBrowserUI(QuickLookTransitionProvider)
- Behaviour: the panel grows out of the item's icon and shrinks back into it when it closes or when the current item changes back. It fades instead of zooming when the item is scrolled out of view, is inside a collapsed group, belongs to another tab, or Reduce Motion is on.
- Mac implementation: `previewPanel(_:sourceFrameOnScreenFor:)` returns the icon rectangle in screen coordinates (`window.convertToScreen(view.convert(rect, to: nil))`): Details (`NSOutlineView`, D-64) and List → the row's `NSTableCellView.imageView` frame; icon, Tiles and Content layouts → the collection item's image view; clipped to the scroll view's visible rect; `.zero` (fade) in the cases above and when `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is true. `previewPanel(_:transitionImageFor:contentRect:)` returns the cached thumbnail or icon from `ThumbnailService`/`IconService` and the content rect: for icons the alpha bounding box computed once per icon size, for thumbnails the drawn image rect.
- Notes: the Reduce Motion rule is shared with A11Y-G017 and A11Y-G100.

**MAC-G005 · Opening, closing and toggling keys** — `P0` · `full` · owner: ExplorerCore(CommandCatalog)
- Behaviour:

  | Key (item list, navigation tree) | Windows preset (default) | Finder-compatible preset |
  |---|---|---|
  | Space | `file.quickLook` (toggle) | `file.quickLook` (toggle) |
  | ⌘Y | Redo (hidden alternate of `edit.redo`) | `file.quickLook` |
  | ⌥Space | `select.toggleFocused` | `file.quickLookFullScreen` |
  | ⇧Space | — | `select.toggleFocused` |
  | ⌥⌘Y | `media.slideShow` | `media.slideShow` |

  - `keyboard.commandYAction` (`redo` · `quickLook`; default `redo`, Finder preset `quickLook`) overrides the ⌘Y row independently of the preset.
  - With the panel key (scope QL): ⎋ and Space close it; ⌘W closes the panel, not the tab; ⌘↩ index sheet (≥ 2 items), ⌘+/⌘− zoom and ←/→ previous/next are system keys.
  - Space never opens Quick Look while a text field (rename, address, search) is first responder.
  - `media.slideShow` on a selection that contains no image opens Quick Look in full screen instead of beeping.
  - File ▸ Quick Look shows "Space" as its key while the menu is open (D-21); File ▸ Quick Look in Full Screen / „Übersicht im Vollbildmodus“ is its [⌥] alternate.
- Mac implementation: bindings as data in `CommandCatalog` (Appendix A: `file.quickLook` Space[L], Finder preset Space[L] · ⌘Y; `file.quickLookFullScreen` [⌥], Finder preset ⌥Space[L]); Space is a responder-level key handled in `keyDown(with:)` of the item list and the navigation tree; the menu display follows D-21 (`menuWillOpen(_:)` sets the key equivalent, `menuDidClose(_:)` clears it). Full screen: `panel.enterFullScreenMode(nil, withOptions: nil)`, which goes straight to full screen when the panel is not yet visible.
- Notes: Space deviates from Windows, where Space selects the focused item (CMD-364, accepted deviation). The keyboard help window (`help.keyboardShortcuts`) lists the Quick Look keys per preset. ⌥Space in Finder on macOS 26 is a verification item (Open issues, item 3).

**MAC-G006 · Full screen, index sheet and slideshow** — `P1` · `full` · owner: ExplorerPreview(QuickLookPanelController)
- Behaviour: `file.quickLookFullScreen` opens the panel in full screen, or switches an open panel to full screen; ⎋ leaves full screen and closes the panel. The index sheet (grid of all items), the full-screen Play (slideshow) button and the previous/next control are system UI; the index sheet opens only by user action (⌘↩ or its button). MacExplorer adds no panel UI; the help page explains ⌘↩.
- Mac implementation: `enterFullScreenMode(_:withOptions:)` (both nil), `exitFullScreenMode(options:)`, `isInFullScreenMode`. With two or more items the panel shows the "Index Sheet" button (identifier `QLControlIndexsheet`, accessibility label "Grid view") and the previous/next control. No public API opens the index sheet programmatically.
- Notes: the Windows slide show (`media.slideShow`, CMD-145) stays MacExplorer's own; Finder's ⌥⌘Y Quick Look slideshow maps to it (MAC-G005).

**MAC-G007 · Panel lifecycle** — `P0` · `full` · owner: ExplorerPreview(QuickLookPanelController)
- Behaviour (rules in this order):
  1. Selection becomes empty (click on empty space, Select None, all selected items deleted): the panel closes (selection model). In the folder and collection models it stays open while items remain.
  2. Tab switch: the new tab's view takes control and supplies its selection; empty selection → the panel closes.
  3. Window switch: the panel re-finds its controller; rule 2 applies.
  4. Tab or window closed: the panel closes unless another surface accepts control.
  5. App deactivated: the panel hides and returns on reactivation.
  6. Live changes of the current item: rename → snapshot rebuilt, index kept; content change → `refreshCurrentPreviewItem()`; deletion → item removed, panel closes when the list is empty; unmount of its volume → panel closes before `NSWorkspace.willUnmountNotification` handling returns, so Quick Look holds no file open (DEV volume-change hygiene).
  7. The controlling tab navigates to another location: the panel closes.
  - No alerts in any of these cases.
- Mac implementation: `panel.updateController()` on tab switch; `endPreviewPanelControl(_:)` on close; FSEvents from `DirectoryWatcher`; unmount observer in `VolumeService`.
- Notes: panel following a tab switch in Finder is a verification item (Open issues, item 3).

**MAC-G008 · Quick Look from every surface** — `P0` · `full` · owner: ExplorerModel(QuickLookItemResolver)
- Behaviour: Space works on every surface where a file can be selected; where it cannot work, it beeps.
  - Folder views (all eight layouts), search results, Home (Quick access tiles, Favorites, Recent), Gallery (collection model), This Mac (a volume previews its root: disk icon, item count, capacity) and Network (mounted shares only; hosts and unmounted shares beep): the item's file URL.
  - **Trash**: items in `~/.Trash` and `<volume>/.Trashes` (listing needs Full Disk Access, DEV-199); `previewItemTitle` = the original name (the Trash may have renamed the file). If the Quick Look service cannot read the item, it is cloned (`copyfile` with `COPYFILE_CLONE`, falling back to a copy) into the temporary preview folder and previewed from there.
  - **Archive entries** (archive locations): the entry is extracted on demand, keeping its file name, to `FileManager.default.temporaryDirectory/MacExplorer/QuickLook/<session-uuid>/<archive-hash>/<entry-path>`, made read-only (`chmod 0444`), and the archive's `com.apple.quarantine` attribute is copied onto it. While a large entry extracts, `previewItemURL = nil` shows the panel's loading state, then `refreshCurrentPreviewItem()`. The folder is deleted when the panel closes, at the next launch, and whenever anything in it is older than 24 hours.
  - **Navigation pane**: Space on a focused folder, drive or pin row previews that folder or volume; virtual nodes (Home, Gallery, This Mac, Network, Tags, Libraries, Trash root) beep. (Extension beyond Finder.)
  - **Cloud-only (dataless) files**: with `view.quickLook.downloadCloudFiles` on (default), Quick Look reads the file and the provider downloads it (Finder parity). Off: the panel shows only the thumbnail (`QLThumbnailGenerator`, representation `.thumbnail`, written to a temporary PNG whose title is the real name) and never triggers a download (no-hydration policy, DEV-067).
- Mac implementation: `QuickLookItemResolver` (ExplorerModel, because it combines `TrashInventory`, `ArchiveReader` and `CloudStatusService`) turns a `FileItem` plus its location into a `PreviewEntry`; BrowserUI and ChromeUI adopt the Model protocol `PreviewControlling`. Temporary folder cleanup runs at launch and on panel close. Setting `view.quickLook.downloadCloudFiles` (Settings › View › Preview pane and Quick Look): "Download cloud-only files for Quick Look" / „Nur in der Cloud gespeicherte Dateien für die Übersicht laden“.
- Notes: Quick Look access to Trash items with Full Disk Access is a verification item; the clone fallback covers a failure (Open issues, item 3). Busy items (being written) show a placeholder (OPS-G016, MAC-G053).

**MAC-G009 · Panel tools available to third-party hosts** — `P1` · `partial` · owner: ExplorerCommands(ImageCommands)
- Behaviour:
  - In a third-party host the panel offers only **Share** and **Open with <default app>** (plus the window's close and full-screen buttons; with two or more items also Index Sheet and previous/next). Markup, Rotate Left/Right, Trim and Copy Subject exist only in Finder's panel.
  - MacExplorer's substitutes, all outside the panel: Rotate → `image.rotateLeft` / `image.rotateRight` (context menu, command bar image group, Image menu); Markup → Quick Actions ▸ Markup (`tools.quickActions`, the system Markup extension) when available, otherwise `file.openWith` ▸ Preview; Trim → `file.openWith` ▸ QuickTime Player for audio and video; Copy Subject → `image.removeBackground` (DEV-134).
  - The help page states that Markup, Rotate and Trim inside Quick Look are available only in Finder.
- Mac implementation: the Markup extension (`com.apple.MarkupUI.Markup`) is listed in the Quick Actions list when `NSSharingService(named: NSSharingService.Name("com.apple.MarkupUI.Markup"))` exists and `canPerform(withItems:)` is true for the selection; Remove Background uses Vision `VNGenerateForegroundInstanceMaskRequest` (`ImageActions`, ExplorerSystem).
- Notes: partial because the panel's own buttons are reserved to Finder. Saving back through the Markup service is a verification item (Open issues, item 3).

**MAC-G010 · Quick Look and downloaded (quarantined) web files** — `P1` · `partial` · owner: ExplorerModel(QuickLookItemResolver)
- Behaviour:
  - While `view.preview.blockDownloadedWebFiles` is on (default true; the same setting gates the preview pane, PANE-095), a quarantined item that conforms to `public.html`, `com.apple.webarchive`, `public.svg-image` or MHTML (`.mht`, `.mhtml`) is shown in the panel as a placeholder: the file's icon and the text "Preview blocked for a downloaded web file" / „Vorschau für eine geladene Webdatei blockiert“. The panel title stays the real name.
  - "Preview Anyway" / „Trotzdem anzeigen“ in the preview pane (PANE-095) adds the URL to a session allow-list (cleared at quit) and reloads the preview pane and the panel.
  - All other quarantined types preview normally (Windows 2026 behaviour). No dialogs.
  - Known limitation: the panel's "Open with <app>" button opens the placeholder image, not the file (the panel has no hook for this); ⌘O opens the real file.
- Mac implementation: `URLResourceValues.quarantineProperties != nil`; the placeholder PNG is rendered once per session and file type from `NSWorkspace.shared.icon(forFile:)` into the temporary preview folder (MAC-G008).
- Notes: Windows blocks Mark-of-the-Web previews since October 2025 (HTML only since 2026, PANE-095). Whether the Quick Look HTML generator's sandbox blocks remote loads is unverified, so the placeholder does not depend on it. A context-menu command for Preview Anyway has no Command ID (Open issues, item 4).

**MAC-G011 · Coexistence with the preview pane** — `P1` · `full` · owner: ExplorerPreview(PreviewPaneViewController)
- Behaviour:
  - The preview pane (`view.previewPane`, ⇧⌘P) and the panel (Space) can be visible at the same time.
  - When the panel opens on the item that the preview pane is playing (audio or video), the pane's player pauses; it does not resume automatically.
  - The pane keeps following the list selection while the panel is open; keyboard focus belongs to the panel; forwarded keys (MAC-G003) keep both in sync.
  - The preview pane never opens the panel; a double-click in the preview pane opens the file in its default app (PANE area).
- Mac implementation: `QuickLookPanelController` posts "panel will show URL"; `PreviewPaneViewController` calls `player.pause()` when its current AVPlayer item has that URL.
- Notes: Windows users get the pane they know, Mac users get Space.

**MAC-G012 · Quick Look accessibility (VoiceOver, keyboard-only)** → specified in Accessibility: A11Y-G017 (carried over: when the current panel item changes through MAC-G002/MAC-G003, post `NSAccessibility.post(element:notification: .announcementRequested)` with "%@, %lld of %lld" / „%@, %lld von %lld“ at medium priority; the panel is fully operable with the MAC-G005 keys; after it closes, focus returns to the file view with the same selection).

#### 6.9.2 Finder tags beyond the column

**MAC-G020 · Tags section in the navigation pane** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour:
  - A collapsible group "Tags" / „Tags“ after Network and Libraries and before Trash, shown while `navigation.pane.showTags` is on (default true; also `nav.showTags` in the pane background menu).
  - Rows, in this order: (1) every registry tag with `showInSidebar` set, in registry order (default: the seven colour tags); (2) recent tags: the last 5 tags applied through MacExplorer that are not already listed, while `navigation.pane.showRecentTags` is on (default true); (3) "All Tags…" / „Alle Tags …“.
  - Row icon: SF Symbol `circle.fill` tinted with `NSWorkspace.shared.fileLabelColors[colorIndex]`; colourless tags use the outline `circle`.
  - Click or ↩ opens the tag view `Location.tag(name)` in the tab (SEARCH-G007); ⌘-click and middle-click open it in a new tab, ⌥-click in a new window (same rules as every navigation pane node).
  - "All Tags…" opens a virtual folder of tag items (icon = colour dot; Details columns Name, Colour, Items); double-click opens that tag's view; items accept drops (MAC-G021).
  - Context menu of a tag row (Appendix A §5, "Tag"): Open · Open in New Tab · Open in New Window | `nav.renameTag` · `nav.tagColor` ▸ · `nav.deleteTag` | `nav.removeFromNavigationPane` (clears `showInSidebar`) | `search.save` (saves the tag view).
  - Go ▸ Tags ▸ (`go.tags`) lists the same tags.
- Mac implementation: rows come from `TagRegistryStore` (MAC-G022) through `ExplorerModel`; item counts from the Spotlight value list. The tag query is SEARCH-G007's `TagQueryBuilder` (literal tag names through `NSPredicate(format:)`; the Spotlight wildcard `*` works only through `NSPredicate(fromMetadataQueryString:)`, verified). Volumes that Spotlight does not index are not covered; the tag view shows the note of SEARCH-G015. Settings › Navigation › Navigation pane holds "Show tags" / „Tags anzeigen“ and "Show recent tags" / „Zuletzt verwendete Tags anzeigen“; the per-tag check box is in Settings › Navigation › Tags (MAC-G023).
- Notes: Windows has no tags node; Windows "Tags" (System.Keywords) maps to the Keywords property (D-24). `Location` has no case for the All Tags folder yet (Open issues, item 5).

**MAC-G021 · Dropping items on a tag** — `P1` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour:
  - Dragging files or folders over a tag row highlights it; dropping adds the tag to every dropped item without moving or copying anything; items that already carry the tag stay unchanged.
  - The cursor shows the generic drop badge (no "+", nothing is copied). File promises and non-file drags are rejected (no highlight).
  - One undo step "Undo Add Tag" / „„Tag hinzufügen“ widerrufen“ restores each item's previous tag list.
  - Errors (read-only volume, locked item, permission denied) are collected and reported once after the job, naming up to 5 items and "and %lld more" / „und %lld weitere“.
  - The same drop works on tag items in All Tags, on Home tag chips (MAC-G025) and on tag views in content areas (Appendix A §3, "Drop … on a tag").
- Mac implementation: the outline's `validateDrop` accepts `public.file-url` with `NSDragOperation.generic`; `acceptDrop` enqueues a `PropertyWriter` job (D-26) that reads `tagNames`, appends the tag if missing and writes `(url as NSURL).setResourceValue(newTags, forKey: .tagNamesKey)` (the Swift `URLResourceValues.tagNames` is get-only); the registry's `lastUsed` is updated (recent tags). On FAT/exFAT and some SMB servers the system stores tags in AppleDouble `._` files.
- Notes: Finder parity.

**MAC-G022 · Tag registry and seeding from Finder** — `P1` · `partial` · owner: ExplorerStores(TagRegistryStore)
- Behaviour:
  - The registry holds one entry per tag: `{name, colorIndex 0…7, showInSidebar, favoriteSlot 1…7 or nil, lastUsed}`. Colour indices: 0 none, 1 gray, 2 green, 3 purple, 4 blue, 5 yellow, 6 red, 7 orange.
  - Seeding at first launch and an additive merge at every launch (never removes entries the user made): favourites in order from Finder's `FavoriteTagNames` (its empty first placeholder element is skipped), every tag in use from the Spotlight value list, and each tag's colour from the xattr suffix of one sample item; a tag without items gets its colour by writing the name to a scratch file in the app's Caches folder and reading `labelNumberKey` back (the system resolves known names from the user's tag database).
  - Tag names are never derived from `NSWorkspace.shared.fileLabels` (it returned English names in an English process while the user's colour tags were German).
  - Changes made in MacExplorer (colours, favourites, sidebar flags) are not written to Finder's tag database; Finder may show another colour until it is changed there too (stated in the help).
- Mac implementation:
  - On disk a tag is a string `"<name>\n<colorIndex>"` in the binary-plist array xattr `com.apple.metadata:_kMDItemUserTags`; writing `["Rot", "Projekt X"]` through `tagNamesKey` stored `["Rot\n6", "Projekt X\n0"]` and `labelNumberKey` became 6 (verified).
  - `CFPreferencesCopyAppValue("FavoriteTagNames" as CFString, "com.apple.finder" as CFString)`.
  - Value list: `NSMetadataQuery.valueListAttributes = ["kMDItemUserTags"]`, then `valueLists["kMDItemUserTags"]` (`NSMetadataQueryAttributeValueTuple`: value and item count); also the source of the item counts shown in MAC-G020/G023/G025.
  - Storage: versioned JSON `tags.json` in `~/Library/Application Support/MacExplorer` (D-30, B.5.3); base directory injectable. The `tags` property (Appendix C) takes spelling and colours from the registry.
- Notes: partial because synchronisation with Finder is one-way (read) and the registry is not synced through iCloud (`NSUbiquitousKeyValueStore` needs an iCloud entitlement and a provisioning profile).

**MAC-G023 · Tag management (Settings › Navigation › Tags)** — `P1` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour:
  - **List**: colour pop-up (none + 7 colours) · name (inline edit) · "Show in navigation pane" / „Im Navigationsbereich anzeigen“ check box · item count.
  - **Favorite Tags strip**: 7 slots. Dragging a tag onto a slot places or replaces it, dragging inside the strip reorders, dragging out removes. The strip drives the File ▸ Tags colour row, the context-menu tag row and `file.toggleFavoriteTag1`…`7` (MAC-G024).
  - **Rename everywhere** (`nav.renameTag`, also from the tag row and tag tokens): every item found by a Spotlight query for the old name gets its tag list rewritten with the name replaced in place (colour suffix and position kept); if an item already has the new name, the duplicate is dropped; a case-only rename is allowed. Runs as a background job with progress and Cancel; undo is one group, available for the session.
  - **Change colour everywhere** (`nav.tagColor`): rewrites the colour digit on every tagged item and updates the registry.
  - **Delete tag** (`nav.deleteTag`): alert title "Delete the tag “%@”?" / „Tag „%@“ löschen?“, text "The tag will be removed from %lld items." / „Das Tag wird von %lld Objekten entfernt.“ (plural variations), buttons [Delete Tag] (destructive) / [Tag löschen] and [Cancel] / [Abbrechen]; then the tag is removed from every item found and from the registry.
  - **Coverage**: items on volumes that Spotlight does not index keep the old tag; the job summary says so and offers "Also Scan a Folder…" / „Auch einen Ordner durchsuchen …“, a manual recursive pass over a chosen folder.
- Mac implementation: the item rewrites are `PropertyWriter` jobs of ExplorerOperations (D-26); the query uses SEARCH-G007's builder; the manual pass uses `FileManager.enumerator(at:includingPropertiesForKeys: [.tagNamesKey], options: [.skipsPackageDescendants])`; the per-volume index state comes from the Search tab's volume table (SRCH-100). Destructive buttons use the `.destructive` role. Open tag views follow renames and deletions live (SEARCH-G014).
- Notes: the research placed this pane at "Settings ▸ Tags"; Appendix B (binding) makes it the Tags section of the Navigation tab.

**MAC-G024 · Favorite tags from the menu (Finder ⌃1…⌃7, ⌃0 not adopted)** — `P1` · `full` · owner: ExplorerCommands(TagCommands)
- Behaviour:
  - File ▸ Tags shows an inline colour row of the favourite tags (`file.tags`; its items are `file.toggleFavoriteTag1`…`7`, titled with the tag name; empty slots are hidden), then Tags… (`file.editTags`) and Remove All Tags (`file.removeAllTags`). Context menus show the same [TAGS] block.
  - Toggle rule: when every selected item has the tag, it is removed from all of them; otherwise it is added to the items that lack it. Remove All Tags clears all tags of every selected item. Each command is one undo group.
  - No default key binding in either preset (D-19). A user may bind ⌃1…⌃7 or ⌃0 in Settings › Keyboard; the recorder then shows the badge "May be reserved by macOS" and, when Mission Control's "Switch to Desktop n" is enabled, the note "⌃1–⌃7 are used by Mission Control on this Mac." / „⌃1–⌃7 werden auf diesem Mac von Mission Control verwendet.“
  - The tag commands are disabled while a rename, address or search field is being edited.
- Mac implementation: `PropertyWriter` jobs (D-26); Mission Control state read at launch from `com.apple.symbolichotkeys` → `AppleSymbolicHotKeys`, entries 118–126 with `enabled = 1`.
- Notes: deviation from Finder's documented ⌃1–⌃7/⌃0 (D-19, Appendix A §7 row 47). The Finder behaviour for mixed selections is a verification item (Open issues, item 3).

**MAC-G025 · Tags in the Home view** — `P2` · `full` · owner: ExplorerBrowserUI(HomeViewController)
- Behaviour:
  - A Home section "Tags" / „Tags“ between Quick access and Favorites (`navigation.home.sections`, id `tags`) with one chip per favourite tag: colour dot, name, item count.
  - Shown automatically when the Spotlight value list reports at least one tagged item, hidden otherwise; the user can hide it with View ▸ Customize Home… (`view.customizeHome`).
  - A click on a chip opens the tag view (MAC-G020); dropping files on a chip applies the tag (MAC-G021).
  - The Favorites and Recent lists show tag dots after the name (VIEW-210) and offer a Tags column.
- Notes: Windows Home has Quick access, Favorites and Recent only.

**MAC-G026 · Tags in Properties for multiple items** — `P2` · `full` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour:
  - The multi-item Properties window (`file.properties`, ⌘I, ⌥↩) shows a "Tags" token field at the top of the General tab, like the single-item window.
  - Tags on all items are normal tokens; tags on some items are "mixed" tokens with a dashed outline and the tooltip "On %lld of %lld items" / „Bei %lld von %lld Objekten“.
  - Adding a token applies it to all items; deleting a normal token removes it from all; a mixed token's menu offers "Add to All Items" / „Allen Objekten hinzufügen“ and "Remove from All Items" / „Von allen Objekten entfernen“.
  - Changes apply on OK or Apply (Windows Properties semantics) as one undo group; items that fail are listed with their reasons.
  - Autocomplete offers registry tags.
- Mac implementation: `NSTokenField` in the SwiftUI Properties view model (via `NSViewRepresentable`); writes through `PropertyWriter`.
- Notes: Windows edits "Tags" (System.Keywords) for a multiple selection and shows "(multiple values)"; MacExplorer maps the Windows Tags property to Finder tags (D-24).

#### 6.9.3 Importing Finder's sidebar

**MAC-G030 · Import of Finder sidebar Favorites into Quick access** — `P1` · `partial` · owner: ExplorerSystem(FinderSidebarReader)
- Behaviour:
  - Onboarding step "Bring your Finder favorites?" / „Finder-Favoriten übernehmen?“: a checklist of Finder's sidebar Favorites in Finder order with Finder's localized display names (for example „Programme“), all checked; buttons [Import] / [Importieren] and [Skip] / [Überspringen]. The step is recorded in `ui.onboarding.completedSteps`.
  - `nav.importFinderFavorites` ("Import Finder Sidebar Favorites…" / „Favoriten der Finder-Seitenleiste importieren …“; Tools menu, navigation pane background menu, Home Quick access header, Settings › Navigation [Import Finder Sidebar…]) shows the same checklist at any time and merges without duplicates.
  - Mapping: file URLs → Quick access pins (bookmark data, PANE-006), deduplicated against existing pins by resolved file identity; unresolvable items (volume not mounted) → pinned and shown as unavailable; `nwnode://domain-AirDrop`, `x-finder:` and `com-apple-sfl:` URLs → skipped (MacExplorer has no AirDrop node); Finder's Recents → skipped (Home shows Recent).
  - Finder's Locations list is read too: a second checklist group "Locations" / „Orte“ shows only entries that map to a MacExplorer navigation-pane visibility setting, preset to Finder's state; unchecked rows leave MacExplorer's setting unchanged.
  - Any failure (API missing, 2-second timeout, no items) skips the step silently and logs it (`system` category).
- Mac implementation: `LSSharedFileListCreate(nil, kLSSharedFileListFavoriteItems, nil)`, `LSSharedFileListCopySnapshot`, per item `LSSharedFileListItemCopyDisplayName` and `LSSharedFileListItemCopyResolvedURL(item, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, nil)`; `kLSSharedFileListFavoriteVolumes` for Locations. Works without Full Disk Access (verified on macOS 27). The API is deprecated since 10.11 and marked "No longer supported": the functions and constants are resolved with `dlsym` at runtime, so the build stays free of deprecation warnings and the feature disables itself when the symbols disappear. Fallback only when the API fails and Full Disk Access is granted: decode the NSKeyedArchiver store `~/Library/Application Support/com.apple.sharedfilelist/*.sfl3` (`.sfl4` on newer releases), which is TCC-protected. `sfltool` is not used (it has no dump command). Pins are stored by `QuickAccessStore`.
- Notes: no Windows equivalent. Partial because the API is deprecated and read-only.

**MAC-G031 · Import of Connect to Server favorites and recent servers** — `P2` · `partial` · owner: ExplorerSystem(FinderSidebarReader)
- Behaviour:
  - Part of the import checklist: rows "Server favorites (%lld)" / „Serverfavoriten (%lld)“ and "Recent servers (%lld)" / „Zuletzt verwendete Server (%lld)“; a row is hidden when its count is 0.
  - Entries are imported into the favourites and recents of Connect to Server (`network.connectToServer`, DEV-043, DEV-044) as URLs with the schemes `smb`, `nfs`, `ftp` and `https`/`http` (WebDAV), deduplicated by normalized URL; `afp` entries are skipped (AFP was removed in macOS 27).
  - Credentials are never imported; the Keychain supplies them when connecting.
- Mac implementation: the same API with the list names `"com.apple.LSSharedFileList.FavoriteServers"` and `"com.apple.LSSharedFileList.RecentServers"` passed as `CFString`; stored by `NetworkLocationStore`.
- Notes: both lists opened on macOS 27 but were empty on the development machine, so decoding real entries is unverified (Open issues, item 3).

**MAC-G032 · Pins and Finder's sidebar (no automatic mirroring)** — `P2` · `partial` · owner: ExplorerSystem(FinderSidebarWriter)
- Behaviour:
  - MacExplorer pins are not written to Finder's sidebar by default. Consequence: Open and Save panels of other apps (NAV-172) show Finder's sidebar, not MacExplorer's pins.
  - The first time the user pins a folder (`file.pinToQuickAccess`, ⌃⌘T), a one-time tip explains it: "Folders pinned in MacExplorer don't appear in Open and Save dialogs. To add one there, choose Show in Finder, then File ▸ Add to Sidebar (⌃⌘T) in Finder." / „In MacExplorer angeheftete Ordner erscheinen nicht in den Dialogen zum Öffnen und Sichern. Wähle „Im Finder zeigen“ und dann im Finder „Ablage“ ▸ „Zur Seitenleiste hinzufügen“ (⌃⌘T).“ Buttons [Show in Finder] / [Im Finder zeigen] (`file.showInFinder`) and [OK]; "Don't show again" is stored in `ui.dismissedTips`.
  - Experimental setting `integrations.finder.addPinsToFinderSidebar` (default false; Settings › Integrations › Finder): turning it on runs a self-test (insert a temporary item, re-read the snapshot, remove it). Only if it passes are new pins also inserted into Finder's Favorites; if it fails, the setting turns itself off and shows "Finder's sidebar can't be changed on this Mac." / „Die Finder-Seitenleiste kann auf diesem Mac nicht geändert werden.“ Unpinning in MacExplorer never changes Finder's sidebar.
- Mac implementation: `LSSharedFileListInsertItemURL` (deprecated, resolved with `dlsym` like MAC-G030); the self-test runs only when the user turns the setting on. The `.sfl` store is never written directly (unsupported, TCC-protected). Show in Finder uses DEV-203.
- Notes: Finder's ⌃⌘T (Add to Sidebar) is reused by MacExplorer for Pin to Quick Access (PANE-006). The research's "Add to Finder Sidebar…" context-menu item has no Command ID; the tip plus `file.showInFinder` replaces it (Open issues, item 4).

#### 6.9.4 iCloud Drive and File Provider safety warnings

Common rules: the checks run in the operation planner of `FileOperationEngine` before any file is touched, once per operation (never per item); the planner asks through an async `ConfirmationResolver` callback that ExplorerDialogsUI implements via `DialogPresenting`; the alert is a sheet on the browser window (not app-modal); at most one dialog per operation (a cloud alert replaces the generic delete confirmation of OPS-076/OPS-077 instead of stacking with it); Cancel aborts the whole operation with nothing changed; "in iCloud Drive" means `URLResourceValues.isUbiquitousItem == true`, a location under `~/Library/Mobile Documents/`, or a location inside Desktop/Documents synced to iCloud (MAC-G044). The strings are MacExplorer's own; they carry the meaning of Finder's and the iCloud provider's alerts, whose texts are not reused.

**MAC-G040 · "Show warning before removing from iCloud Drive" setting** — `P1` · `full` · owner: ExplorerStores(SettingsStore)
- Behaviour:
  - `files.iCloud.warnBeforeRemoving` (Bool, default true), Settings › Files › Delete and Trash: "Show warning before removing from iCloud Drive" / „Warnung vor dem Entfernen aus iCloud Drive anzeigen“ (Finder's label, so users recognise it).
  - Seeded once at first launch from Finder's `FXEnableRemoveFromICloudDriveWarning` in `com.apple.finder` (unset = true), so a user who switched Finder's warning off is not asked; MacExplorer never writes Finder's key.
  - Every alert of MAC-G041, MAC-G042 (Move to Trash case) and MAC-G044 shows the check box "Don't ask again" / „Nicht mehr fragen“; confirming with it checked sets the setting to false.
  - Shared-item alerts (MAC-G043) and permanent-delete alerts are shown regardless of the setting and have no check box.
- Mac implementation: `CFPreferencesCopyAppValue("FXEnableRemoveFromICloudDriveWarning" as CFString, "com.apple.finder" as CFString)` during first-launch seeding (B.5.7); `NSAlert.showsSuppressionButton = true` (or the SwiftUI equivalent).
- Notes: Windows has no such option; OneDrive shows its own notices.

**MAC-G041 · Warning when moving items out of iCloud Drive** — `P0` · `full` · owner: ExplorerOperations(CloudRemovalCheck)
- Behaviour:
  - Trigger (while `files.iCloud.warnBeforeRemoving` is on): a **move** — ⌘X then ⌘V, `edit.moveItemHere` (⌥⌘V), drag-move, Move to… — where at least one source is in iCloud Drive and the destination is not (destination folder not ubiquitous, or another volume). Moves within iCloud Drive and copies out never trigger it.
  - Title: `Move “%@” out of iCloud Drive?` / `Move %lld items out of iCloud Drive?`; German `„%@“ aus iCloud Drive bewegen?` / `%lld Objekte aus iCloud Drive bewegen?`.
  - Text: "It will be removed from iCloud Drive and from your other devices." / plural "They will be removed from iCloud Drive and from your other devices."; German „Das Objekt wird aus iCloud Drive und von deinen anderen Geräten entfernt.“ / „Die Objekte werden aus iCloud Drive und von deinen anderen Geräten entfernt.“ When a source is kept downloaded (Always Keep on This Device, DEV-064), the text adds "It will no longer be kept downloaded." / „Es wird nicht mehr als Download behalten.“ (plural „Sie werden …“).
  - Buttons [Move] / [Bewegen] (default) and [Cancel] / [Abbrechen]; "Don't ask again" (MAC-G040).
  - Undoing a completed move out (it moves the items back) does not warn.
  - A move that involves shared items shows the MAC-G043 alert instead.
- Mac implementation: `isUbiquitousItemKey` on sources and the destination folder; pin state from the provider's pin attribute (DEV-064); plural variations in the ExplorerDialogsUI catalog.
- Notes: in Windows, moving out of the OneDrive folder silently stops syncing. The German verb „bewegen“ follows Apple's iCloud wording (Mac concept, D-12).

**MAC-G042 · Warning when deleting items in iCloud Drive** — `P0` · `full` · owner: ExplorerOperations(CloudRemovalCheck)
- Behaviour:
  - **Move to Trash** (`file.moveToTrash`, ⌘⌫ / ⌦) with at least one item in iCloud Drive, while the setting is on: title `Delete “%@” from iCloud Drive?` / `Delete %lld items from iCloud Drive?`; German `„%@“ aus iCloud Drive löschen?` / `%lld Objekte aus iCloud Drive löschen?`. Text "It will be moved to the Trash on this Mac and deleted from iCloud Drive and your other devices. You can recover it from the Trash for 30 days." / „Das Objekt wird in den Papierkorb dieses Mac bewegt und aus iCloud Drive und von deinen anderen Geräten gelöscht. Du kannst es 30 Tage lang aus dem Papierkorb wiederherstellen.“ (plural variants). Buttons [Delete] / [Löschen] (destructive) and [Cancel] / [Abbrechen]; "Don't ask again".
  - **Delete Permanently** (`file.deletePermanently`) of iCloud items always asks, whatever the setting, with the text "It will be deleted immediately from iCloud Drive and all your devices. You can't undo this action." / „Das Objekt wird sofort aus iCloud Drive und von allen deinen Geräten gelöscht. Du kannst diese Aktion nicht widerrufen.“; no "Don't ask again" (D-10).
  - The alert replaces the generic confirmation (`files.confirmTrash` confirmation, OPS-076/OPS-077): exactly one dialog per operation.
- Mac implementation: same planner check as MAC-G041.
- Notes: the OneDrive "removed everywhere" notice is the closest Windows concept. When exactly Finder shows its trash warning is a verification item (Open issues, item 3); MacExplorer follows the setting.

**MAC-G043 · Shared iCloud items: move and delete warnings** — `P1` · `partial` · owner: ExplorerOperations(CloudRemovalCheck)
- Behaviour: shown regardless of `files.iCloud.warnBeforeRemoving`, never suppressible, one sheet per operation listing up to 5 affected names plus "and %lld more" / „und %lld weitere“.

  | Case | Title (EN / DE) | Text (EN / DE) | Buttons |
  |---|---|---|---|
  | 1. Owner trashes or deletes a shared item or folder | "Delete Shared Folder?" / „Geteilten Ordner löschen?“; "Delete Shared Item?" / „Geteiltes Objekt löschen?“ | "People you shared it with will lose access, and it will be deleted from their devices." / „Personen, mit denen du es geteilt hast, verlieren den Zugriff, und es wird von ihren Geräten gelöscht.“ | [Delete] / [Löschen], [Cancel] / [Abbrechen] |
  | 2. Participant trashes or deletes an item shared with them | same titles | "It will be removed from your devices. You can join again with the invitation link." / „Es wird von deinen Geräten entfernt. Über den Einladungslink kannst du wieder teilnehmen.“ | [Delete], [Cancel] |
  | 3. Shared item moved out of iCloud Drive | "Move Shared Item?" / „Geteiltes Objekt bewegen?“ | "Sharing stops, and other people lose access." / „Das Teilen wird beendet, und andere Personen verlieren den Zugriff.“ | [Move Anyway] / [Trotzdem bewegen], [Cancel] |
  | 4. Shared item moved into a different shared folder | "Move Shared Item?" | "Only the participants of “%@” will have access." / „Nur die Teilnehmer von „%@“ haben dann Zugriff.“ (%@ = the destination's share root) | [Move Anyway], [Cancel] |
  | 5. A folder that contains shared items is moved out or deleted | as case 3 or case 1 | the case text plus "It contains shared items. They are affected too." / „Er enthält geteilte Objekte. Diese sind ebenfalls betroffen.“ | as the case |

- Mac implementation: public keys only — `ubiquitousItemIsSharedKey`, `ubiquitousSharedItemCurrentUserRoleKey` (`.owner` / `.participant`), `ubiquitousSharedItemOwnerNameComponentsKey` (DEV-070). The share root is the nearest ancestor with `isShared == true`. Case 5 needs a bounded scan of the folder for shared descendants (stops at the first hit).
- Notes: partial because the iCloud provider's own rules also test private per-item `userInfo` (zone and share-root identifiers), which the share-root computation approximates. Whether the provider shows these alerts independently of Finder's setting is a verification item.

**MAC-G044 · Desktop & Documents in iCloud: same protection** — `P1` · `full` · owner: ExplorerOperations(CloudRemovalCheck)
- Behaviour:
  - When `~/Desktop` or `~/Documents` report `isUbiquitousItem == true` (DEV-075), their contents count as iCloud Drive for MAC-G041 and MAC-G042.
  - Trashing or deleting a folder named `Desktop` or `Documents` at the iCloud Drive root, or a per-Mac folder `Desktop - <Mac name>` / `Documents - <Mac name>` there, adds the sentence "Another Mac that stores its Desktop and Documents in iCloud Drive may need this folder." / „Ein anderer Mac, der seinen Schreibtisch und seine Dokumente in iCloud Drive speichert, benötigt diesen Ordner möglicherweise.“
- Notes: Windows Known Folder Backup moves Desktop/Documents/Pictures into OneDrive (DEV-075); deletes there are removed everywhere.

**MAC-G045 · Declared warnings of other File Provider domains (OneDrive, Google Drive, …)** — `P2` · `partial` · owner: ExplorerSystem(FileProviderRuleEvaluator)
- Behaviour:
  - For items in a third-party File Provider domain, MacExplorer evaluates the provider's declared user-interaction rules before a Move (within the domain), MoveOut, MoveIn, Copy, CopyIn, Create, Rename, Trash or Delete.
  - A matching rule with recovery options shows its alert with the provider's own title, text and buttons, in the provider's localization (the same wording Finder shows); Cancel aborts the operation. A rule without recovery options blocks the action with a single [OK].
  - Rules that cannot be evaluated are skipped; the provider may then reject the operation itself, and the OPS error handling reports that error.
- Mac implementation:
  1. Enumerate provider extensions (`pluginkit -m -p com.apple.fileprovider-nonui -v` through the process runner, or LaunchServices) and read `NSExtension ▸ NSFileProviderUserInteractions` from each extension's Info.plist.
  2. Map an item to its provider: items under `~/Library/CloudStorage/<Provider>-<account>/` belong to the extension of the app whose name matches the folder prefix (URLs carry no public domain key).
  3. Evaluate each rule's activation predicate with `NSPredicate(format:)` (the rules use predicate syntax including `UTI-CONFORMS-TO` and `MATCHES`) against a KVC object with `action`, `sourceItemsCount`, `sourceItem.filename`, `sourceItem.contentType.identifier`, `sourceItem.isFolder` and `destinationItem.…`; rules that reference `userInfo`, `inheritedUserInfo` or `domainUserInfo` are skipped.
  4. Load the alert strings with `Bundle(url: extensionURL)?.localizedString(forKey:value:table: "InfoPlist")`.
  - Examples found locally: OneDrive blocks certain moves (`restrictedMove == 1`, no recovery options); Google Drive confirms `MoveOut` (Continue/Cancel) and declares "not supported" alerts for `.gdoc`/`.gsheet` on Copy/Create/Rename and for shared-drive roots.
- Notes: partial (public-field rules only). The string table lookup is a verification item.

#### 6.9.5 Other apps' in-flight file progress

**MAC-G050 · Subscribing to other apps' file progress in visible folders** — `P1` · `full` · owner: ExplorerFileSystem(ForeignProgressMonitor)
- Behaviour:
  - MacExplorer observes progress that other apps publish for files in every visible folder: each tab's current folder, folders expanded in Details or List trees, and the parent folders of visible search results.
  - At most 64 subscriptions; when more folders are visible, the most recently shown folders win. A folder that leaves the screen is unsubscribed.
  - Progress that MacExplorer's own operations publish (OPS-051) is ignored, because the File Operations window already shows it.
- Mac implementation:
  - `Progress.addSubscriber(forFileURL:withPublishingHandler:)` per folder; the handler fires on the main thread for progress of the folder or an item directly inside it, also for progress published before subscribing (`isOld` = true → no start animation); it returns the unpublishing block (called on `unpublish()`, publisher exit or `Progress.removeSubscriber(_:)`).
  - The proxy's `fileURL`/`fileOperationKind` can be nil in the first callback (seen once): read `userInfo[.fileURLKey]` again or observe it through KVO before keying the progress to an item.
  - `cancel()` on the proxy reaches the publisher's cancellation handler (verified).
  - URLs are normalized before matching (`standardizedFileURL`, `/private` prefix resolved). A set of URLs published by MacExplorer's own jobs filters them out.
  - The monitor is `@MainActor`; it publishes Sendable snapshots (`fraction`, `isIndeterminate`, `additionalDescription`, `isCancellable`, `isPausable`, `kind`) to ExplorerModel.
- Notes: Windows shows no progress of other apps (browser downloads appear as `.crdownload`/`.part` files).

**MAC-G051 · Presenting other apps' progress (icons, Status column, cancel)** — `P1` · `full` · owner: ExplorerBrowserUI(ForeignProgressOverlay)
- Behaviour, for each item with an active foreign progress:
  - Icon, Tiles and Content layouts: a thin progress bar over the lower part of the icon and, when the progress is cancellable, an (x) cancel button at the icon's corner (Finder style).
  - Details and List: the Status column (`cloudStatus` property, DEV-062) shows a determinate bar with the percentage and the publisher's additional description (for example "12 MB of 80 MB — 2 minutes remaining"), or an indeterminate bar; the Name cell is dimmed.
  - Preview pane and Properties: "Being downloaded by another app (45%)" / „Wird von einer anderen App geladen (45 %)“ for downloading/receiving progress, otherwise "Being written by another app (45%)" / „Wird von einer anderen App geschrieben (45 %)“.
  - Cancel calls `cancel()` on the proxy; Pause/Resume appear only when the progress is pausable (Chrome publishes non-pausable progress).
  - The overlay is dropped when the item's name changes (a renamed file can keep a stale indicator, noted in Chromium's source).
  - VoiceOver reads "%@, downloading, %lld percent" / „%@, wird geladen, %lld Prozent“.
- Mac implementation: KVO on `fractionCompleted`, `isIndeterminate`, `localizedAdditionalDescription`, `isCancellable`, throttled to 10 updates per second per item; the progress bar is part of `ItemIconView` (ExplorerDesign). Known publishers: Chrome (`kind = .file`, `fileOperationKind = .downloading`, on the `.crdownload` path, cancellable). Safari, incoming AirDrop, Finder copies and `NSFileCoordinator` users are expected to publish the same way (verification item).
- Notes: a Finder-parity Mac extension.

**MAC-G052 · Partial download files without published progress** — `P2` · `full` · owner: ExplorerFileSystem(PartialDownloadDetector)
- Behaviour:
  - In-flight download containers are recognised by type and extension: Safari `.download` bundles, Chrome/Edge `.crdownload`, Firefox `.part`, generic `.partial` and `.download`.
  - Without a live progress (MAC-G050) they show a "Partial download" / „Unvollständiger Download“ badge (SF Symbol `arrow.down.circle.dotted`) and the Status text "Incomplete download" / „Download unvollständig“.
  - For a Safari `.download` bundle, Open (`file.open`) hands it to Safari, which resumes the download, and `file.showPackageContents` shows its contents; the Status text uses the bytes-so-far and total from the bundle's `Info.plist` when present ("Incomplete download (12 MB of 80 MB)").
- Mac implementation: classification in `FileItemFactory` (UTType + extension table shared with OPS-G016); the Safari bundle's `Info.plist` key names are a verification item.
- Notes: in Windows these files are ordinary files.

**MAC-G053 · Items with foreign progress are busy** → specified in Operations: OPS-G016 (carried over: an item with an active foreign progress, MAC-G050, is busy for Open, Rename, Move, Delete and Compress, with the pre-flight text "“%@” is being written by another app. Wait until it finishes, or continue anyway?" / „„%@“ wird von einer anderen App geschrieben. Warten, bis der Vorgang abgeschlossen ist, oder trotzdem fortfahren?“ and [Wait] [Continue] [Cancel]; Wait resumes when the progress is unpublished; "another app" because NSProgress carries no publisher name; Quick Look and the preview pane show a placeholder instead of reading a half-written file).

#### 6.9.6 Automation interoperability with tools that target Finder

**MAC-G060 · Finder-compatible AppleScript dictionary subset** — `P1` · `full` · owner: App(ScriptingSupport)
- Behaviour:
  - MacExplorer is scriptable with Finder's four-character codes, so a script ported by changing only the application name (`tell application id "de.macexplorer.MacExplorer"` or `tell application "MacExplorer"`) keeps working:
    - application (`capp`): `selection` (`sele`, read/write list of `file`; setting it selects items in the front window), `insertion location` (`pins`, read-only: the front window's folder, or the Desktop when no window is open), `home` (`home`), `desktop` (`desk`), `startup disk` (`sdsk`), `frontmost` (`pisf`), `name` (`pnam`), `version` (`vers`);
    - class `window` (`cwin`) with `index`, `bounds`, `name`; class `Finder window` (`brow`, synonym `explorer window`) inheriting from it, with `target` (`fvtg`, read/write: the folder shown; setting it navigates) and `current view` (`pvew`, enumeration mapped to the eight layouts); the application's `window` elements are browser windows, so `target of front window` works;
    - commands `open` (`aevtodoc`), `reveal` (`miscmvis`), `select` (`miscslct`), `make new Finder window` (`corecrel`, `to` = folder).
  - Values are returned as `file` (`typeFileURL`, `«class furl»`), so `POSIX path of` works. `alias list` (`alst`) is declared and returns a list of file URLs, so `selection as alias list` works.
  - Terminology is English only, like Finder's (the sdef is not localized).
  - Scripts from other apps need Automation consent for MacExplorer (the system asks "“X” wants access to control “MacExplorer”"); MacExplorer needs no usage string to be scripted.
- Mac implementation: Info.plist `NSAppleScriptEnabled = YES`, `OSAScriptingDefinition = MacExplorer.sdef` (codes copied from `/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.sdef`); Cocoa Scripting KVC on `NSApplication` (`application(_:delegateHandlesKey:)`) and scriptable window objects backed by `WindowModel`/`TabModel`; commands dispatched to the command handlers (`go.*`, `file.open`).
- Notes: closest Windows concept: `Shell.Application` COM automation (`Shell.Windows()` → `LocationURL`, `Document.SelectedItems()`). Finder's object classes (`document file`, `folder` …) are not replicated; items are plain file references. The `as alias list` coercion is a verification item (fallback: document `as alias` per item).

**MAC-G061 · Pointing launchers and automation tools at MacExplorer** — `P2` · `partial` · owner: App(AppIntents)
- Behaviour:
  - ⌘C writes `public.file-url` items plus the legacy `NSFilenamesPboardType`, so launcher fallbacks that copy the selection work.
  - App Intents (DEV-195) "Get Selected Items" / „Ausgewählte Objekte abrufen“ and "Get Current Folder" / „Aktuellen Ordner abrufen“ return `IntentFile` values, so Shortcuts-based tools work without AppleScript.
  - The URL scheme (`macexplorer://open?path=…`, `macexplorer://reveal?path=…`, §7) covers tools that can only open URLs.
  - Ready-made integrations ship as documentation with sample files: an Alfred workflow and a Raycast Script Command ("MacExplorer: Get Selection", "Open in MacExplorer") built on `osascript -e 'tell application id "de.macexplorer.MacExplorer" to get POSIX path of (target of front window as alias)'`, a Keyboard Maestro macro template ("Execute AppleScript"), and an Open-in-Terminal example.
  - Help page "Using MacExplorer with Alfred, Raycast, Keyboard Maestro and other tools" with copyable snippets.
- Mac implementation: pasteboard writing in `FileClipboard` (OPS-010); intents in the app target; sample files in `docs/integrations/`.
- Notes: partial because tools hard-wired to `tell application "Finder"` (Keyboard Maestro's `%FinderInsertionLocation%`, Alfred's Finder-only file navigation) cannot be redirected.

**MAC-G062 · Reveal requests and what stays with Finder** — `P1` · `partial` · owner: App(AppleEventHandler)
- Behaviour (while MacExplorer is the file viewer, §7):
  - An `aevt/odoc` event with **files** is a reveal: the parent folder opens in a new tab of the frontmost browser window (a new window when none is open) with the files selected; files with the same parent share one tab. This applies whether or not the event carries `aapd = false`.
  - An `odoc` event with **folders** opens the folders (default folder handler case, DEV-192). Mixed lists: folders open, files are revealed.
  - `aevt/rapp` with `aapd = false` (sent by `selectFile(nil, inFileViewerRootedAtPath:)`, which drops the folder) opens a new window at the start location; `rapp` without it (Dock click) follows the reopen rule of DEV-196.
  - `misc/mvis` (AppleScript `reveal`, MAC-G060) reveals like `odoc` with files.
  - Still handled by Finder, listed in the help table "What opens in MacExplorer and what stays in Finder": desktop icons, the Dock's Finder icon, the Dock Trash, the AirDrop window, the Time Machine UI, device sync, Open/Save panels (NAV-172), `tell application "Finder"` scripts and every app that sends Apple Events to Finder directly.
- Mac implementation: `NSAppleEventManager` handlers for `kCoreEventClass`/`kAEOpenDocuments`, `kAEReopenApplication` and `misc`/`mvis`; the file list comes as bookmark/file URL descriptors. Verified: `NSWorkspace.selectFile(_:inFileViewerRootedAtPath: "")`, `activateFileViewerSelecting(_:)` and `open(_:withApplicationAt:)` send plain `odoc` with `aapd = false` (never `mvis`/`slct`); `open -a` sends `odoc` without `aapd`; when `NSFileViewer` names an app that LaunchServices cannot find, AppKit logs "Finder replacement <id> not found" and reveals in Finder.
- Notes: corrects DEV-191 (files must be revealed, not opened with their default app) and DEV-193 (the event is `odoc`, not `mvis`). Spotlight ⌘↩, Dock stacks, `open -R` and Safari's "Show in Finder" are expected to honour `NSFileViewer` (verification item).

#### 6.9.7 Production readiness

**MAC-G070 · Update mechanism (self-updater)** — `P1` · `full` · owner: App(MainMenuBuilder)
- Behaviour:
  - Consent first (D-16): nothing is contacted before the user allowed it. At the first normal launch with a window (after the first-run assistant) one question asks "Check for updates automatically?" / „Automatisch nach Updates suchen?" with [Check Automatically] and [Don't Check]; the answer sets `advanced.checkForUpdates` (Settings ▸ Advanced ▸ Updates, with a footnote on what is sent) and is asked only once (`ui.updates.asked`).
  - While allowed, MacExplorer asks GitHub for the latest release once a day (`ui.updates.lastCheck`); a failed automatic check is only logged. *MacExplorer ▸ Check for Updates…* (`app.checkForUpdates`) checks at once and also says when the copy is up to date or the check failed.
  - A newer release is offered in an alert: "MacExplorer 1.1.0 is available" with the running version, how it installs and the release notes (plain text, up to the release's installation notes), and [Install and Relaunch] [Remind Me Later] [Skip This Version]. Remind Me Later (also ⎋) postpones automatic offers by a day (`ui.updates.remindAfter`); Skip This Version (`ui.updates.skippedVersion`) is never offered automatically again, but Check for Updates… still offers it.
  - Install and Relaunch for a disk-image installation downloads `MacExplorer-<version>.dmg`, checks it against the release's `.sha256` file, mounts it read-only, checks that its app has the bundle identifier, the release's version and satisfies the running copy's designated requirement (same signing certificate), and copies it next to the app on the same volume while the app keeps running; then MacExplorer quits and a helper swaps the bundles (the previous copy comes back if that fails) and opens the new version. A Homebrew installation (the `macexplorer` cask in `/opt/homebrew` or `/usr/local`) quits and runs `brew update` and `brew upgrade --cask macexplorer`, then opens the app. The helper's output goes to `~/Library/Logs/MacExplorer/update.log`.
  - Failures explain themselves (no connection, damaged download, foreign signature, a folder MacExplorer may not write to) and offer [Open Release Page]; nothing is changed then.
  - Builds without a signing certificate (local ad-hoc builds) cannot verify an update: the command is hidden and nothing is checked. Snapshots and hosted tests never get the updater.
- Mac implementation: `UpdateService` (ExplorerSystem: GitHub's `releases/latest`, URLSession ephemeral, CryptoKit SHA-256, `hdiutil`, `ditto`, Security's `SecStaticCodeCheckValidity` with the requirement of `SecCodeCopySelf`, a detached `/bin/sh` helper), `UpdateCommands` (ExplorerCommands: command, scheduler, alerts), started by the app delegate for a normal launch. Permission continuity needs the same signing identity for every build of one installation ("MacExplorer Local Signing" or ad hoc for development builds, the project's release certificate or a Developer ID for published releases, D-82), and `CFBundleVersion` increases monotonically with every release.
- Notes: The research's Sparkle proposal is not adopted (no third-party code, D-31); the own updater replaces it.

**MAC-G071 · Crash reporting (MetricKit and local crash logs)** — `P1` · `full` · owner: App(DiagnosticsService)
- Behaviour:
  - Diagnostics are collected locally only; nothing is uploaded, no third-party SDK.
  - Clean-exit tracking: at launch the session marker is set to "running"; `applicationWillTerminate` sets it to "ended cleanly". If the next launch finds "running" plus a newer `.ips` report or MetricKit crash diagnostic, the first window shows a non-modal info bar "MacExplorer quit unexpectedly last time." / „MacExplorer wurde beim letzten Mal unerwartet beendet.“ with [Create Report…] / [Bericht erstellen …] (opens MAC-G072) and [Don't Show Again] / [Nicht mehr anzeigen] (`ui.dismissedTips`).
  - Uncaught Objective-C exceptions crash the app with a report instead of continuing in an undefined state.
- Mac implementation: `MXMetricManager.shared.add(subscriber)`; `didReceive(_ payloads: [MXDiagnosticPayload])` stores `payload.jsonRepresentation()` in `~/Library/Logs/MacExplorer/Diagnostics/` (at most 20 files, oldest removed); `pastDiagnosticPayloads` read at launch. Types used: `MXCrashDiagnostic`, `MXHangDiagnostic`, `MXCPUExceptionDiagnostic`, `MXDiskWriteExceptionDiagnostic` (macOS 12+); wrapped behind a `DiagnosticSource` protocol because newer SDK documentation deprecates `MXCrashDiagnostic` in favour of a `CrashDiagnostic` type. System crash reports: `~/Library/Logs/DiagnosticReports/MacExplorer-*.ips` (JSON header line plus body; readable without Full Disk Access). Info.plist `NSApplicationCrashOnExceptions = YES`. The marker lives in `session.json` (`SessionStore`).
- Notes: Windows Error Reporting is the closest concept. Whether MetricKit delivery depends on "Share with app developers" is a verification item.

**MAC-G072 · "Collect Diagnostics…" bundle and logging policy** — `P1` · `full` · owner: App(DiagnosticsCollector)
- Behaviour:
  - `help.collectDiagnostics` ("Collect Diagnostics…" / „Diagnosedaten sammeln …“, Help menu and Settings › Advanced › Maintenance) opens a sheet with check boxes and a summary of what will be included: app version and build, macOS version and hardware model, redacted settings (no paths, no server names), the last 5 `.ips` crash reports, MetricKit JSON (MAC-G071), and logs of the last 24 hours. Option "Include file and folder names" / „Datei- und Ordnernamen einbeziehen“ (default off): keeps paths and server names in the settings export and lists the open tabs' folders; log messages stay redacted.
  - [Create] writes "MacExplorer Diagnostics <yyyy-MM-dd HH.mm>.zip" / „MacExplorer-Diagnosedaten <yyyy-MM-dd HH.mm>.zip“ to the Desktop and reveals it in MacExplorer. No network access; the user decides whether to attach it to an issue or email.
- Mac implementation:
  - Logging (§4.7): `Logger(subsystem: "de.macexplorer", category:)` with the categories `app`, `ui`, `fs`, `ops`, `search`, `preview`, `system`, `stores`; dynamic strings stay `.private` (paths appear as `<private>`); only enums, counts, error codes and durations are `.public`. `OSSignposter` intervals for directory loads, thumbnails and operations.
  - Log export: `/usr/bin/log show --predicate 'subsystem == "de.macexplorer"' --last 24h --style ndjson` through the process runner (works for admin users); for non-admin users only `OSLogStore(scope: .currentProcessIdentifier)` (the running process) is included, because `OSLogStore.local()` requires an admin account.
  - ZIP: `/usr/bin/ditto -c -k --sequesterRsrc <folder> <zip>`.
- Notes: Feedback Hub is the closest Windows concept. The research's category names (NAV, VIEW, …) are replaced by the §4.7 categories.

**MAC-G073 · Settings schema versioning and migration** — `P0` · `full` · owner: ExplorerStores(SettingsStore)
- Behaviour (Appendix B §B.5.3/B.5.4 is authoritative):
  - Settings are one JSON document (`settings.v1` in `UserDefaults`) with `schemaVersion`; at launch, before any UI or service reads a setting, ordered idempotent migrations run from the stored version to the current one.
  - Before migrating, the raw document is copied to `~/Library/Application Support/MacExplorer/Backups/settings-v<n>-<yyyyMMdd-HHmmss>.json`; the last 3 backups are kept.
  - `KeyBindings.json`, `view-settings.json`, `tags.json` and the command bar and custom action files carry their own `version` and follow the same rules; `session.json` with an unknown version means "no restore".
  - A newer stored version (downgrade) is never rewritten or lowered; known keys are read best-effort, unknown keys preserved; the Settings window shows the one-line notice "Some settings were saved by a newer version of MacExplorer and are kept unchanged." / „Einige Einstellungen wurden von einer neueren Version von MacExplorer gespeichert und bleiben unverändert.“ (no modal alert).
  - An unreadable document is moved to `Backups/settings-corrupt-<date>.json`; the app starts with defaults and shows a one-time notice.
  - Invalid values fall back to their default for the session and are logged; the stored value stays until the user changes the setting.
- Mac implementation: migrations `[Int: (inout [String: JSONValue]) -> Void]`; `SettingsStore` takes its `UserDefaults` suite and base directory as parameters.
- Notes: the research's downgrade alert is replaced by Appendix B's notice (nothing is lost, nothing blocks the launch). Windows keeps Explorer settings in the registry without visible migration.

**MAC-G074 · Reset All Settings** — `P1` · `full` · owner: ExplorerStores(SettingsStore)
- Behaviour:
  - Settings › Advanced › Maintenance [Reset All Settings…] (also `debug.resetAllSettings` in the hidden Debug menu) opens a confirmation sheet (D-10) with check boxes: [x] Settings and keyboard shortcuts (`settings.v1` including `ui.*`, `KeyBindings.json`, the command bar layout) · [x] Folder view settings (`view-settings.json`) · [ ] Quick access pins and favorites · [ ] Tag registry · [ ] Custom actions · [ ] Also restore Finder as the default file manager. Buttons [Reset and Relaunch] / [Zurücksetzen und neu starten] (destructive) and [Cancel] / [Abbrechen].
  - It writes a backup first (MAC-G073), removes the selected data and relaunches the app.
  - Launch argument `--reset-settings` performs the default selection (the two checked rows) without UI, for support.
  - Holding ⌥ while MacExplorer launches shows "Start with default settings?" / „Mit Standardeinstellungen starten?“ with [Start Normally] / [Normal starten] and [Reset…] / [Zurücksetzen …] (opens the sheet).
  - The per-tab Restore Defaults buttons stay (B.5.6).
- Mac implementation: removal of the selected stores through their `reset()` APIs; relaunch with `NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration:)` (`createsNewApplicationInstance = true`), then `NSApp.terminate(nil)`; the ⌥ check reads `NSEvent.modifierFlags` in `applicationWillFinishLaunching`.
- Notes: Windows has only per-tab Restore Defaults and Reset Folders. A conflict of the ⌥-at-launch check with AppKit's own launch-time modifier handling is a verification item.

**MAC-G075 · Export and import of settings** — `P1` · `full` · owner: ExplorerStores(SettingsTransfer)
- Behaviour (Appendix B §B.5.8):
  - Settings › Advanced › Maintenance [Export Settings…] writes a `.mexsettings` file (save panel) with section check boxes: settings, key bindings, pins, tags, custom actions, network favorites (URLs only, never passwords), saved searches. The document contains `schemaVersion`, `appVersion`, `exportedAt` and the sections; excluded are `System` rows, `ui.*` (including the command bar layout), caches, window placement and any password.
  - [Import Settings…] shows a preview sheet (sections with counts) and Merge / Replace; imported documents run through the MAC-G073 migrations.
  - Pins resolve by bookmark data first, then by path; unresolved pins are listed and imported as unavailable.
  - Security: imported custom actions stay disabled until the user reviews and approves each command (they run commands).
- Mac implementation: UTType `de.macexplorer.MacExplorer.settings` conforming to `public.json`, declared in `UTExportedTypeDeclarations` with extension `mexsettings`; bookmarks as base64.
- Notes: Windows has no built-in export. Useful for moving to a new Mac and for team setups.

**MAC-G076 · Uninstall flow (in-app, headless, `make uninstall`)** — `P0` · `full` · owner: ExplorerSystem(IntegrationReset)
- Behaviour:
  - Three entry points share one `IntegrationReset` routine: Settings › Advanced › Maintenance [Uninstall MacExplorer…]; `MacExplorer.app/Contents/MacOS/MacExplorer --reset-integration` (headless, handled in `main.swift` before `NSApplicationMain`, no windows); `make uninstall`, which runs the headless form before deleting the bundle.
  - The in-app flow first shows a confirmation that lists exactly what will be restored and removed, with the check box "Also remove my data" / „Auch meine Daten entfernen“ (default off; `PURGE=1` for `make uninstall`).
  - Steps, in order: (1) restore Finder as the folder handler; (2) remove the global `NSFileViewer` if it names MacExplorer; (3) unregister the login item and the privileged helper if registered; (4) unregister from LaunchServices, then `NSUpdateDynamicServices()`; (5) `tccutil reset All de.macexplorer.MacExplorer` (if it fails without admin rights, the summary names the remaining grants and links to Privacy & Security); (6) with "Also remove my data": `defaults delete de.macexplorer.MacExplorer`, `~/Library/Application Support/MacExplorer`, `~/Library/Caches/de.macexplorer.MacExplorer`, `~/Library/Saved Application State/de.macexplorer.MacExplorer.savedState`, `~/Library/HTTPStorages/de.macexplorer.MacExplorer` (and its `.binarycookies` file), `~/Library/WebKit/de.macexplorer.MacExplorer`, `~/Library/Logs/MacExplorer` and the Quick Look temporary folders; Keychain items created by MacExplorer only after an explicit prompt; (7) the in-app flow moves the app to the Trash and quits.
  - Each step reports success or failure in the summary; a failed step never stops the following ones.
- Mac implementation: (1) `NSWorkspace.shared.setDefaultApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), toOpen: .folder)`; (2) `CFPreferencesSetValue("NSFileViewer" as CFString, nil, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)` + `CFPreferencesSynchronize`; (3) `SMAppService.mainApp.unregister()`, `SMAppService.daemon(plistName:).unregister()`; (4) `lsregister -u <bundle>`; (7) `NSWorkspace.shared.recycle([Bundle.main.bundleURL])`. `scripts/uninstall.sh` (used by `make uninstall`) runs each installed copy's `Contents/MacOS/MacExplorer --reset-integration` (plus `--purge` with `PURGE=1`) before `lsregister -u` and deleting the bundle; a missing or broken app only produces a warning, and with `PURGE=1` the script also removes the data locations of step 6 itself.
- Notes: deleting the app without uninstalling breaks nothing: reveal requests fall back to Finder (MAC-G062) and only a stale `NSFileViewer` key remains. LaunchServices' fallback after the handler app is deleted, and copies still in the Trash, are verification items.

**MAC-G077 · Launch-time integration health check** — `P1` · `full` · owner: ExplorerSystem(DefaultFileViewerService)
- Behaviour, at every launch (never a modal alert; an info bar in the first window):
  - Running from a disk image (read-only volume) or an App Translocation path (contains `/AppTranslocation/`): system defaults are never changed from this copy, [Make Default] is disabled, and the info bar offers "Move to Applications" / „In den Ordner „Programme“ bewegen“ (copies the app to `/Applications`, asking for administrator rights only when needed, relaunches the copy and quits).
  - Another copy is registered as the handler (different path): "Another copy of MacExplorer at %@ is set as the default file manager. Use this copy?" / „Eine andere Kopie von MacExplorer unter %@ ist als Standard-Dateimanager festgelegt. Diese Kopie verwenden?“ with [Use This Copy] / [Diese Kopie verwenden] and [Not Now] / [Jetzt nicht].
  - Integration switched off externally (for example `defaults delete -g NSFileViewer`): the Settings state (`advanced.defaultFileManager`) is updated silently.
  - First launch of a new `CFBundleVersion`: `NSUpdateDynamicServices()` runs; a registered privileged helper that reports an older version over XPC is asked to exit so launchd starts the new binary; if the helper's plist changed, it is unregistered and registered again.
- Mac implementation: compares `NSWorkspace.shared.urlForApplication(toOpen: .folder)` and the global `NSFileViewer` value with `Bundle.main.bundleURL` and the bundle identifier; the last-launched version is kept in `SessionStore`.
- Notes: whether re-registering a changed helper needs a new approval is a verification item.

#### 6.9.8 Localization of the system-facing surfaces

**MAC-G080 · `InfoPlist.xcstrings` (bundle name, usage strings)** — `P0` · `full` · owner: App(InfoPlist.xcstrings)
- Behaviour:
  - The app target's `InfoPlist.xcstrings` (§8) holds English and German values for `CFBundleDisplayName` and `CFBundleName` ("MacExplorer" in both), `NSHumanReadableCopyright`, and every privacy usage string: `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription`, `NSNetworkVolumesUsageDescription`, `NSLocalNetworkUsageDescription`, `NSAppleEventsUsageDescription`, plus any key the DEV area adds (DEV-200). `NSBonjourServices` values are not localized.
  - Each usage string explains the benefit in one sentence, in the voice of the onboarding pre-prompts (DEV-200); defaults: "MacExplorer shows and manages the files on your Desktop." / „MacExplorer zeigt und verwaltet die Dateien auf deinem Schreibtisch.“; "… in your Documents folder." / „… in deinem Ordner „Dokumente“.“; "… in your Downloads folder." / „… in deinem Ordner „Downloads“.“; "MacExplorer shows and manages files on external drives and memory cards." / „MacExplorer zeigt und verwaltet Dateien auf externen Laufwerken und Speicherkarten.“; "MacExplorer shows and manages files on connected servers." / „MacExplorer zeigt und verwaltet Dateien auf verbundenen Servern.“; "MacExplorer finds file servers and shared computers on your network." / „MacExplorer findet Dateiserver und freigegebene Computer in deinem Netzwerk.“; "MacExplorer asks Finder to put items back from the Trash when you choose to." / „MacExplorer bittet den Finder, Objekte aus dem Papierkorb zurückzulegen, wenn du das auswählst.“
  - `CFBundleAllowMixedLocalizations` is not set, so system UI inside the app (panels, standard alert buttons) follows the app's language (MAC-G086).
- Mac implementation: Xcode compiles the catalog into `<lang>.lproj/InfoPlist.strings`. No Apple Help Book keys (`CFBundleHelpBookName`/`CFBundleHelpBookFolder`): the help is the bundled HTML help window (§11, MAC-G084).
- Notes: the copyright holder text is not derived from the environment and must be decided (Open issues, item 8).

**MAC-G081 · Services menu titles** — `P1` · `full` · owner: App(ServicesProvider)
- Behaviour: the three services of §7 appear in the system Services menus in the user's language: "Open in MacExplorer" / „In MacExplorer öffnen“, "New MacExplorer Tab Here" / „Neuer MacExplorer-Tab hier“, "Reveal in MacExplorer" / „In MacExplorer zeigen“ (menu items `MacExplorer/Open in MacExplorer`, `MacExplorer/New MacExplorer Tab Here`, `MacExplorer/Reveal in MacExplorer`; DEV-194).
- Mac implementation: `NSServices` item titles (`NSMenuItem ▸ default`) stay English in Info.plist (they are also the identifiers) and are localized through a `ServicesMenu` table per `.lproj`, keyed by the default title (the Finder, Terminal and Folder Actions Setup bundles do the same: Finder's `Finder/Reveal` → „Finder/Im Finder zeigen“). The table is authored as `ServicesMenu.xcstrings` when Xcode compiles it to `ServicesMenu.strings`, otherwise as plain `.strings` files; a test checks the built bundle. After installation `NSUpdateDynamicServices()`; tests refresh with `/System/Library/CoreServices/pbs -update`.
- Notes: the plan's service titles (§7, §4.2) override the research's "Open in New MacExplorer Tab".

**MAC-G082 · App Intents and App Shortcuts phrases** — `P1` · `full` · owner: App(AppIntents)
- Behaviour: intent titles, descriptions, parameter titles and parameter summaries appear in the Shortcuts app in the app's language; every App Shortcut phrase exists in English and German and contains the application name, for example "Open Downloads in \(.applicationName)" / „Öffne Downloads in \(.applicationName)“. Phrases are short and imperative.
- Mac implementation: `LocalizedStringResource` keys in the app's `Localizable.xcstrings`; `AppShortcutsProvider` phrases in `AppShortcuts.xcstrings` (Xcode's dedicated catalog). The intents themselves are DEV-195.
- Notes: Siri and Spotlight phrase matching in German is checked manually.

**MAC-G083 · Accessibility labels, tooltips and help tags** → specified in Accessibility: A11Y-G019 (with A11Y-G060 and A11Y-G130; carried over: every icon-only control — command bar, tab strip, navigation bar, status bar toggles, breadcrumb chevrons — has a localized accessibility label and a tooltip; custom views set `accessibilityRoleDescription` ("tab", "breadcrumb") and `accessibilityHelp` for non-obvious actions; `accessibilityIdentifier` values are stable English identifiers separate from labels; the audit fails on empty labels, missing tooltips, and German labels identical to English outside the brand allow-list MacExplorer, iCloud, AirDrop, Spotlight; labels use sentence case, "Go back" / „Zurück“).

**MAC-G084 · Help in both languages** — `P1` · `full` · owner: App(HelpWindowController)
- Behaviour:
  - `help.macExplorerHelp` (⌘?, F1 hidden alternate) opens the bundled help window (§11) in the app's language: English or German pages with the same structure; unsupported languages get English.
  - The Help menu's system search field finds help topics next to menu commands, with localized topic titles.
  - Context help buttons ("?") in Settings panes, Properties tabs and dialogs open the matching help anchor.
  - Screenshots in the help are rendered per language by `make snapshots`.
- Mac implementation: `make docs` renders the Markdown sources to HTML resources per language inside the app bundle (English from `docs/USER_GUIDE.md` and `docs/KEYBOARD_SHORTCUTS.md`; German from localized help sources stored as app resources, not in `docs/`); `NSApp.registerUserInterfaceItemSearchHandler(_:)` with an `NSUserInterfaceItemSearching` object backed by a small localized topic index. No Apple Help Book / Help Viewer.
- Notes: the repository documentation (`README.md`, `docs/*.md`) stays English (project rule). Treating the German help pages as localized app resources needs confirmation (Open issues, item 9). Windows opens online help in the display language.

**MAC-G085 · DMG window text** — `P1` · `full` · owner: App(scripts/dmg-background.swift, `make dmg`)
- Behaviour: a DMG window cannot be localized at mount time (static background image, unlocalized volume name), so the generated background carries both languages above the arrow from the app icon to the `Applications` alias: "Drag MacExplorer to Applications" and „MacExplorer in den Ordner „Programme“ ziehen“. No licence agreement (UDIF SLA resources are deprecated and not needed). An optional "Read Me.rtf" covers installation, Full Disk Access and uninstalling.
- Mac implementation: `scripts/dmg-background.swift` renders the background (1× and 2×) used by `make dmg` (§10).
- Notes: German names the folder „Programme“ (the display name Finder returns for `/Applications`, MAC-G030).

**MAC-G086 · Language selection (system list, per-app override, English fallback)** — `P0` · `full` · owner: App(bundle localization)
- Behaviour:
  - The UI language is chosen by standard bundle localization from the user's preferred language list; there is no custom language logic and no in-app language picker.
  - The first supported language in the list wins; English is used only when no language in the list is supported. Verified examples: `(fr-FR)` → English (`Locale.current` = `en_FR`); `(fr-FR, de-DE)` → German (`de_FR`); `(it-IT)` → English (`en_IT`); `(de-DE)` with region US → German (`de_US`). The documentation explains this rule.
  - The per-app language of System Settings ▸ General ▸ Language & Region ▸ Applications applies; a running app may need to be reopened.
  - Settings › General › Language shows "Language: English (follows macOS)" / „Sprache: Deutsch (folgt macOS)“ and a button "Change in System Settings…" / „In den Systemeinstellungen ändern …“ that opens Language & Region.
- Mac implementation: `CFBundleDevelopmentRegion = en`, `CFBundleLocalizations = [en, de]` (§8); the button opens `x-apple.systempreferences:com.apple.Localization-Settings.extension`. Tests simulate the override with `-AppleLanguages (de)` and `defaults write de.macexplorer.MacExplorer AppleLanguages -array de`.
- Notes: Windows Explorer follows the Windows display language and has no per-app language.

**MAC-G087 · Locale formats for dates, numbers and sizes** — `P0` · `full` · owner: ExplorerCore(SizeFormatter)
- Behaviour:
  - `Locale.current` combines the app's UI language with the user's region (MAC-G086), and the number format follows the region: an English UI on a German region shows "1,50 MB" and "25.09.2026 14:03"; a German UI on a US region shows "1.50 MB".
  - Sizes follow Appendix C §C.4.2 (D-02, binary adaptive by default: 1,573,376 bytes → "1.50 MB" en_US / "1,50 MB" de_DE; decimal units through `ByteCountFormatStyle(style: .file)`); dates follow D-22 (Appendix C §C.4.3); numbers use the locale's grouping ("1.234.567" de_DE).
  - Every visible format re-renders when the locale or region changes, without relaunch.
  - Column default widths fit the longest localized date of the current locale.
- Mac implementation: formatters and `FormatStyle` with `Locale.autoupdatingCurrent`, never hard-coded patterns; observers of `NSLocale.currentLocaleDidChangeNotification` trigger a re-render. `SizeFormatter` and `DateFormatterStyle` live in ExplorerCore.
- Notes: Windows uses the Windows region format with 1024-based "KB/MB".

**MAC-G088 · Localization test suite** — `P0` · `full` · owner: ExplorerCore(LocalizationAudit)
- Behaviour: a test matrix (test plan configurations "English", "German", "German double length", "Pseudo accented", "Fallback French") that must pass before release:
  1. `-AppleLanguages (en)` and `(de)`: every main window state, the Settings panes and the main dialogs are rendered; no text field is truncated (each `NSTextField`'s `intrinsicContentSize` fits its frame, through a test hook).
  2. `(de)` with `-NSShowNonLocalizedStrings YES`: no all-caps dotted key appears in the accessibility tree.
  3. `(de)` with `-NSDoubleLocalizedStrings YES`: no clipped buttons or menus; the command bar overflows into "…".
  4. `-NSForceRightToLeftWritingDirection YES -AppleTextDirection YES`: layout sanity only (no right-to-left language ships).
  5. `(fr)` → English UI; `(fr, de)` → German UI.
  6. Per-app override written with `defaults write de.macexplorer.MacExplorer AppleLanguages -array de` → German, key deleted afterwards.
  7. Format unit tests with fixed locales (MAC-G087).
  8. Catalog check (`make l10n-check`, §8): every key of every package catalog, `Localizable`, `InfoPlist`, `ServicesMenu` and `AppShortcuts` has a translated German value, the same format specifiers and plural variants, and no stale keys.
  9. `Bundle.main.localizedInfoDictionary` test (MAC-G080).
- Mac implementation: `LocalizationAudit` (ExplorerCore test utility, §4.2) for catalog checks; the launch-argument runs are hosted AppTests (`xcodebuild test`, which compiles String Catalogs). `-NSAccentuateLocalizedStrings YES` drives the "Pseudo accented" configuration. The `-testLanguage`/`-testRegion` flag names for macOS test plans are a verification item.
- Notes: all flags above were verified with a probe bundle (`NSLocalizedString` and `String(localized:)` honour them).

#### 6.9.9 Services-based Finder habits in context menus

**MAC-G090 · "Folder Actions Setup…"** — `P2` · `full` · owner: ExplorerCommands(ToolsCommands)
- Behaviour: `tools.folderActionsSetup` ("Folder Actions Setup…" / „Ordneraktionen konfigurieren …“; File menu, folder and folder-background context menus under More Options ▸) opens the system Folder Actions Setup for the target folder (the selected folder, or the current folder for the background menu). The item is hidden when `/System/Library/CoreServices/Applications/Folder Actions Setup.app` does not exist. Folder Actions keep running through the system dispatcher independently of Finder and MacExplorer.
- Mac implementation: `NSPerformService("Folder Actions Setup", pboard)` with a private `NSPasteboard(name:)` holding the folder as `NSFilenamesPboardType` (property list of paths) and `public.file-url`; if it returns false, the Setup app is opened with `NSWorkspace.shared.openApplication(at:configuration:)`. The service name is the English default title.
- Notes: Windows has no folder actions (closest: Task Scheduler, watcher scripts). Whether `NSPerformService` also accepts the localized title is a verification item.

**MAC-G091 · Terminal's "New Terminal (Tab) at Folder" services** — `P2` · `full` · owner: ExplorerSystem(TerminalLauncher)
- Behaviour:
  - MacExplorer's own `tools.openInTerminal` (DEV-128) stays the top-level item; its [⌥] alternate `tools.openInTerminalTab` ("Open in Terminal (New Tab)" / „Im Terminal öffnen (neuer Tab)“) opens a new tab of the configured terminal at the folder.
  - Terminal's own services ("New Terminal at Folder" / „Neues Terminal beim Ordner“, "New Terminal Tab at Folder" / „Neuer Terminal-Tab beim Ordner“) appear in the context menu's Services section (MAC-G092) exactly when the user has enabled them in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services; MacExplorer reads no private services state.
- Mac implementation: for `integrations.terminalApp = com.apple.Terminal`, `tools.openInTerminalTab` performs `NSPerformService("New Terminal Tab at Folder", pboard)` (Terminal's service: message `newTerminalAtFolder`, `NSUserData = "New Tab"`, send types `public.directory`/`com.apple.resolvable` and `public.plain-text`); if the service call returns false, it falls back to opening a new Terminal window at the folder (`tools.openInTerminal` behaviour). Other terminal apps use their own tab mechanism in `TerminalLauncher`.
- Notes: Windows 11 has "Open in Terminal" built in (DEV-128).

**MAC-G092 · AppKit Services section in context menus** — `P1` · `full` · owner: ExplorerBrowserUI(ServicesRequestor)
- Behaviour:
  - Context menus of items and folder backgrounds in the file views and of navigation pane rows list the system services that apply to files and folders (Folder Actions Setup, Terminal services, Automator Quick Actions, third-party services), in the [EXTENSIONS] position of Appendix A §5 (`tools.quickActions` ▸ · `app.services` ▸), after [TAGS] and before More Options and Properties.
  - Services receive the selected items; the background menu passes the current folder.
  - Services that return data are not offered for files.
  - Settings › Files › Context menus can hide the Mac additions group (Quick Look, Tags, Show in Finder, Services).
  - MacExplorer › Services (`app.services`) is the standard system Services menu.
- Mac implementation: file views and the navigation outline implement `validRequestor(forSendType:returnType:)` (return self for `.fileURL`, `NSPasteboard.PasteboardType("NSFilenamesPboardType")` and `.string` with `returnType == nil`) and `writeSelection(to:types:)` (selected URLs; background: the current folder URL); `NSMenu.allowsContextMenuPlugIns` stays true; `NSApp.servicesMenu` is the app menu's Services submenu. The context-menu builder moves the items AppKit inserts into the [EXTENSIONS] position in `menuWillOpen(_:)` when AppKit has inserted them by then; otherwise they stay at the end of the menu (Open issues, item 7).
- Notes: Windows shell extensions add verbs to the classic menu ("Show more options").

#### Open issues

1. **Owned topics defined in other research files.** This area owns Quick Look, packages, tags, AirDrop, Services, Get Info parity, Go to Folder, Connect to Server, spring-loaded folders, Finder pasteboard interoperability and Dark Mode, but only the MAC-G IDs come from `research/gaps-mac.md`. The base behaviour of the other topics lives under these IDs, which this file references but does not specify: Quick Look entry points CMD-252, CMD-364, PANE-095; packages NAV-006, OPS-119, VIEW-029; tags VIEW-210, SRCH-057, SEARCH-G007–SEARCH-G017; AirDrop DEV-139; Services DEV-194; Get Info parity PANE-119; Go to Folder NAV-030, NAV-040–NAV-043 (`go.goToFolder`); Connect to Server DEV-043, DEV-044, DEVICES-G5 (`network.connectToServer`); spring-loaded folders PANE-027, NAV-G010–NAV-G014, VIEWS-G236, A11Y-G064; Finder pasteboard interoperability OPS-010, OPS-012; Dark Mode VIEW-146, A11Y-G091; Finder replacement DEV-191–DEV-204, TAB-075, NAV-174. The consolidation must check that each is specified in its home area; if a home area cross-references one of them to this area instead, the entry has to be added here.
2. **Research corrections to other areas.** DEV-191 (files passed by the system must be revealed, not opened, MAC-G062), DEV-193 (`odoc`, not `mvis`), CMD-364 and the views "Toggle focused item" row (⌥Space split by preset, already in Appendix A), SEARCH area tag queries (wildcards need `NSPredicate(fromMetadataQueryString:)`), and `scripts/uninstall.sh` (MAC-G076).
3. **Verification items (live system).** Finder's ↑/↓ behaviour with several items in Quick Look (MAC-G003; the rule above is binding until verified), ⌥Space full-screen Quick Look on macOS 26, the panel following a tab switch in Finder, Finder's toggle rule for mixed tag selections, Quick Look reading Trash items with Full Disk Access, KVO on `currentPreviewItemIndex`, the Markup sharing service saving back, decoding of server lists (MAC-G031), `as alias list` (MAC-G060), `NSFileViewer` handling of Spotlight ⌘↩ / Dock stacks / `open -R` (MAC-G062), `rapp` with and without `aapd` from the Dock (MAC-G062), provider string lookup (MAC-G045), Safari `.download` `Info.plist` keys (MAC-G052), publishers of foreign progress (MAC-G051), MetricKit delivery and the `CrashDiagnostic` successor (MAC-G071), `tccutil reset All` without admin and LaunchServices fallback after deletion (MAC-G076), helper re-approval (MAC-G077), `ServicesMenu.xcstrings` compilation (MAC-G081), `NSPerformService` with localized names (MAC-G090), the `xcodebuild -testLanguage` flags (MAC-G088).
4. **Commands proposed by the research without a Command ID in Appendix A:** "Preview Anyway" in context menus (MAC-G010; only the preview pane button exists), "Add to Finder Sidebar…" (MAC-G032; replaced by the tip and `file.showInFinder`), "Add to/Remove from Favorite Tags" in the tag row menu (MAC-G020; favourites are managed in Settings › Navigation › Tags), "Uninstall MacExplorer…" in the Help menu (MAC-G076; only the Settings button). Appendix A should either add them or confirm the omission.
5. **`Location` has no All Tags case.** MAC-G020's "All Tags…" folder needs a virtual location (proposal: `case allTags` in `ExplorerCore.Location`, §4.3) and a location provider; SEARCH-G011's breadcrumb "Tags" crumb opens the same view.
6. **Placement differences resolved in favour of Appendix B:** tag management in Navigation › Tags (research: "Settings ▸ Tags"), the iCloud warning setting in Files › Delete and Trash (research: Advanced), the downgrade notice instead of an alert (MAC-G073); logging categories of §4.7 instead of the research list (MAC-G072); Services titles of §7 (MAC-G081).
7. **Services position in context menus.** AppKit appends the services it adds to context menus itself; whether they can be moved into the [EXTENSIONS] position reliably must be verified. If not, Appendix A §5 should document them at the end of the menu (Finder shows them at the end too).
8. **Copyright line.** Resolved by D-62 (no copyright line is generated from a configuration file). `NSHumanReadableCopyright` (MAC-G080) is omitted: no copyright holder is invented, the About window shows name, version and build, and nothing is derived from the environment (`AppTests/InfoPlistTests.swift` checks that the key is absent). If a holder text is decided later, it is added by hand as `NSHumanReadableCopyright` in `App/Info.plist` with English and German values in `App/Resources/InfoPlist.xcstrings`, together with that test.
9. **German help pages.** MAC-G084 gives the in-app help a German version as localized app resources, while repository documentation stays English. Confirm that localized help content counts as UI localization and not as documentation under the "coding projects: always English" rule.
10. **Session marker and last-launched version** (MAC-G071, MAC-G077) have no Appendix B row; they are internal `SessionStore` state in `session.json`, not settings. Appendix B §B.3 may list them for completeness.
11. **Deprecated `LSSharedFileList`** (MAC-G030–MAC-G032) is loaded with `dlsym` to keep the "no warnings" quality gate (§12.1); if Apple removes the symbols, import and mirroring disable themselves and the onboarding step is skipped.
