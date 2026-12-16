# MacExplorer research: Mac-integration gaps (MAC-G)

This file closes the gaps that the completeness review found in the Mac-integration part of the inventory (MAC-GAP-1 to MAC-GAP-9). It covers the Quick Look panel, Finder tags beyond the column, importing Finder's sidebar, iCloud Drive safety warnings, showing other apps' file progress, AppleScript interoperability with tools that target Finder, production readiness (updates, crash diagnostics, settings migration, uninstall), localisation outside `Localizable.xcstrings`, and the Services-based Finder habits. Each entry uses the same fields as the main inventory: Windows behaviour, shortcut, macOS implementation, Mac design, feasibility and priority. Most of these features have no Windows counterpart, because they exist only because MacExplorer replaces Finder on a Mac. For those, the Windows field names the closest Windows concept or says "not applicable".

Target platform: macOS 26 or later, Swift 6, AppKit plus SwiftUI, not sandboxed. Many facts were checked on the development machine (macOS 27.0 build 26A428, Xcode 26.6 SDK) with small probe programs. These are marked **(verified locally)**. Items marked **verify** still need a check on a live system before sign-off. Several findings here correct statements in the existing inventory. They are listed at the end under "Corrections to existing entries".

Cross-references: CMD-252/CMD-364 (Quick Look entry points), PANE-095 (quarantine preview policy), NAV-172 (Open/Save panels), DEV-064 (Keep Downloaded pin), DEV-070 (shared-item indicators), DEV-075 (Desktop & Documents sync), DEV-128 (Open in Terminal), DEV-191 to DEV-204 (Finder replacement), OPS-051 (publishing progress), OPS-077 (delete confirmation), VIEW-210 (tag dots/column), PANE-006 (Quick access pins), PANE-045 (Favorites). SRCH-GAP-2 (live tag query) and OPS-GAP-3 (busy items) are being specified in parallel gap files.

**Conventions:** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return, ⎋ Escape. "Finder preset" and "Windows preset" are the two keyboard schemes defined in the menus area. Priorities: P0 core, P1 standard, P2 extended or optional.

---

### 1. Quick Look panel (MAC-GAP-1)

#### MAC-G001 — Quick Look panel host and responder-chain control
- **Windows:** File Explorer has no Quick Look. The closest equivalents are the Preview pane (Alt+P) and PowerToys Peek (Ctrl+Space by default). MacExplorer offers both the preview pane (PANE area) and the system Quick Look panel, because Mac users expect Space to open Quick Look.
- **Shortcut:** Space (see MAC-G005 for all keys and conflicts).
- **Mac:** `QLPreviewPanel.shared()` (QuickLookUI, one instance per app, cannot be subclassed). The panel walks the responder chain and asks each responder `acceptsPreviewPanelControl(_:)`. The first one that returns true receives `beginPreviewPanelControl(_:)`, where it sets `panel.dataSource` and `panel.delegate`, and later `endPreviewPanelControl(_:)`, where it clears them. Per the SDK header, the panel re-finds its controller automatically whenever the main or key window changes. Call `panel.updateController()` when the responder chain changes without a window change, for example on a tab switch or when focus moves between the navigation pane and the file view. Implement the controller in the per-tab `FileViewController` (it owns the selection), not in the window controller, so every tab controls the panel independently. Never touch the panel's state unless `panel.currentController === self`. Toggle: `if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }`. Use `reloadData()` when the item list changes and `refreshCurrentPreviewItem()` when the current file's content changed on disk (FSEvents). Before switching items, save `panel.displayState` per URL and restore it through `QLPreviewItem.previewItemDisplayState`, so the page, zoom or playback position comes back. (API surface verified locally in the SDK header `QLPreviewPanel.h`.)
- **Design:** File ▸ Quick Look "<name>" (Finder wording) and the context menu item (CMD-252). The panel floats above the window, and like Finder it hides when MacExplorer is deactivated and returns on reactivation.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G002 — Quick Look data source (selection, folder, collection)
- **Windows:** Not applicable (the preview pane shows only the focused item; Peek pages through the folder).
- **Shortcut:** none
- **Mac:** `QLPreviewPanelDataSource`: `numberOfPreviewItems(in:)` and `previewPanel(_:previewItemAt:)`, returning `QLPreviewItem` objects (`previewItemURL`, `previewItemTitle`, `previewItemDisplayState`). Three models:
  1. **Selection model (default, Finder parity):** items = the selected items in view order. A single selection yields one item, and moving the list selection replaces it (MAC-G003). A multiple selection yields N items with the panel's own previous/next and index-sheet controls. `currentPreviewItemIndex` starts at the focused (anchor) item.
  2. **Folder model (setting "Quick Look browses the whole folder", off by default):** for a single selection, items = every visible item in view order and `currentPreviewItemIndex` = the selected item. ←/→ then page through the folder inside the panel, and the index sheet shows the folder. This is how PowerToys Peek behaves, so the setting is offered for Windows users.
  3. **Collection model:** the Gallery view and the slide show always use the whole visible collection (see the Gallery entries in the PANE area).
  Item rules: aliases and symlinks preview their resolved target (`URL.resolvingAliasFileAt(_:options: [.withoutUI, .withoutMounting])`), while broken ones preview the alias itself. `previewItemTitle` = the display name as shown in the view (localized names, hidden extensions, original names in the Recycle Bin). Virtual items without a file URL (This Mac, Network, a search-scope token) are skipped, and if nothing remains, Space beeps (`NSSound.beep()`). The data source is a value snapshot (`[PreviewEntry]`) taken when the panel opens or reloads. It is not a live view of the table, so a background directory refresh cannot change indices under the panel.
- **Design:** Setting in Settings ▸ Preview: "Quick Look shows: ( ) Selected items only (Mac) ( ) All items in the folder". The panel title shows "3 of 12" only when N > 1 (system behaviour).
- **Feasibility:** full
- **Priority:** P0

#### MAC-G003 — Keyboard and selection coupling between the panel and the file view
- **Windows:** Not applicable.
- **Shortcut:** ↑/↓ (list and details), ←/→/↑/↓ (icon views), Page Up/Down, Home/End, type-select letters, ⌘⌫ (delete), ⌘O/⌘↓ (open), ⌘C, all while the panel is key.
- **Mac:** `QLPreviewPanelDelegate.previewPanel(_:handle:)` receives the events that the panel does not handle itself. With one item, the panel ignores arrow keys, so the delegate forwards `keyDown` events to the controlling file view (`fileView.keyDown(with: event)`) and returns true. The view moves its selection, the controller rebuilds its snapshot, and it calls `panel.reloadData()`. The panel therefore follows the list, and the list follows the arrow keys pressed in the panel. With several items, the panel consumes ←/→ for its own previous/next navigation. Observe `currentPreviewItemIndex` through KVO (it is a KVO-compliant property; **verify**), then move the view's focus ring (not the selection) to that item and scroll it into view, so the closing zoom lands on the right icon (MAC-G004). Forward ↑/↓ in multi-item mode as well. Finder's behaviour here (whether ↑/↓ collapses the multiple selection) is to be **verified**, and MacExplorer copies it. Forward type-select characters to the shared `TypeSelectEngine`, and forward ⌘⌫, ⌘O, ⌘↓, ⌘C and ⌘X to the view's menu actions so they work with the panel open (Finder allows delete with the panel open). Selection changes coming from the view itself (a click in the window behind the panel, or a rubber band) also trigger `reloadData()`. Coalesce reloads to one per run-loop turn, so holding an arrow key does not flood the Quick Look service.
- **Design:** Exactly like Finder: holding ↓ in the details view with the panel open flips through the files.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G004 — Zoom transition from and to the item
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** `previewPanel(_:sourceFrameOnScreenFor:)` returns the item's icon rectangle in screen coordinates. For the details or list view, use the row's `NSTableCellView.imageView` frame. For icon, tiles and content views, use the collection item's image view (`window.convertToScreen(view.convert(rect, to: nil))`). Clip the rectangle to the scroll view's visible rect, and return `.zero` when the item is scrolled out of view, collapsed in a group, or in another tab. `.zero` makes the panel fade instead of zoom (header documented). `previewPanel(_:transitionImageFor:contentRect:)` returns the cached thumbnail or icon `NSImage` and writes the content rectangle inside it. For icons, which have transparent padding, use the alpha bounding box computed once per icon size. For thumbnails, use the drawn image rect. Honour Reduce Motion (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` → return `.zero`).
- **Design:** The panel grows out of the icon and shrinks back into it, which Mac users expect.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G005 — Opening, closing and toggling keys
- **Windows:** Peek uses Ctrl+Space. File Explorer's own Space selects the focused item (CMD-364).
- **Shortcut:**
  - Space toggles the panel in both presets (CMD-364 deviation, already accepted).
  - ⎋ closes (the panel handles `cancelOperation:`). ⌘W while the panel is key closes the panel, not the tab.
  - ⌘Y: Finder preset = toggle Quick Look (Finder's documented shortcut). Windows preset = Redo (CMD-346), so there Quick Look stays on Space only.
  - ⌥Space: Finder opens Quick Look directly in full screen. This is widely used but missing from Apple's current shortcut list (**verify** on macOS 26). **Conflict:** CMD-364 and VIEW (views.md "Toggle focused item") currently give ⌥Space to "toggle the focused item's selection". Proposal: in the Finder preset, ⌥Space = full-screen Quick Look and "toggle focused item" moves to ⇧Space (**verify** that ⇧Space is free in `NSTableView` and `NSCollectionView`). The Windows preset keeps ⌥Space = toggle item.
  - ⌥⌘Y: Finder's "Quick Look slideshow". It is already bound to the Windows Slide show (menus area). For a selection that contains non-image items, fall back to full-screen Quick Look (`panel.enterFullScreenMode(nil, withOptions: nil)`), which per the header goes straight to full screen when the panel is not yet visible.
  - Inside the panel (system behaviour, Apple Quick Look guide): ⌘↩ = index sheet (grid) for several items, ⌘+/⌘− = zoom images, ←/→ = previous/next.
- **Mac:** Menu items with key equivalents in the File menu (`NSMenuItem` "Quick Look" with Space is not a valid key equivalent in a menu, so handle Space in the file view's `keyDown` and display it as a custom shortcut label; **verify** how Finder shows it).
- **Design:** The keyboard help page lists the Quick Look keys per preset.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G006 — Full screen, index sheet and slideshow
- **Windows:** Not applicable (the Windows slide show is a separate feature).
- **Shortcut:** ⌥Space / ⌥⌘Y (MAC-G005); ⌘↩ in the panel (index sheet).
- **Mac:** Full screen: `enterFullScreenMode(_:withOptions:)` (pass nil for both parameters), `exitFullScreenMode(options:)`, `isInFullScreenMode`. The index sheet (grid of all items), the full-screen Play (slideshow) button and the previous/next segmented control are system UI. There is no public API to open the index sheet programmatically. With two items in a third-party host, the panel shows an "Index Sheet" button (accessibility label "Grid view", identifier `QLControlIndexsheet`) and a previous/next segmented control **(verified locally)**.
- **Design:** No custom UI. The help page explains ⌘↩.
- **Feasibility:** full (index sheet only by user action)
- **Priority:** P1

#### MAC-G007 — Panel lifecycle: empty selection, tab and window changes, live file changes
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Rules:
  1. **Selection becomes empty** (click in empty space, deselect all, all selected items deleted): close the panel (`orderOut`). Selection model only. In the folder and collection models, keep it open while items remain.
  2. **Tab switch:** call `panel.updateController()`. The new tab's file view accepts control and supplies its own selection. If that selection is empty, close the panel. Expected Finder parity: the panel follows the new tab (**verify** in Finder).
  3. **Window switch:** handled automatically by the panel (it re-finds its controller on key or main window changes). The same empty-selection rule applies.
  4. **Tab or window closed:** `endPreviewPanelControl(_:)` runs. If no other responder accepts, the panel closes.
  5. **App deactivation:** the panel hides with the app and returns on reactivation (system `hidesOnDeactivate`).
  6. **Live changes:** FSEvents on the current item. Rename → rebuild the snapshot and keep the index. Content change → `refreshCurrentPreviewItem()`. Deletion → remove the item, and if the list is now empty, close. Unmount of the volume → close before `willUnmountNotification` returns, so Quick Look does not hold files open (see the volume-change hygiene rule in the DEV area).
  7. **Navigation** (the folder changes in the controlling tab): close the panel.
- **Design:** Predictable and quiet. No alerts.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G008 — Quick Look from every surface
- **Windows:** Not applicable.
- **Shortcut:** Space in each surface.
- **Mac:** One `QuickLookController` protocol, adopted by every item-bearing view:
  - **Folder views** (all layouts), **search results**, **Home** (Quick access tiles, Favorites, Recent), **Gallery** (collection model), **This Mac** (volumes preview as disk icons with capacity) and **Network** (mounted shares only): plain file URLs.
  - **Recycle Bin:** items in `.Trash` (Full Disk Access is needed to list them at all, DEV-199). `previewItemTitle` = the original name, because the Trash may have renamed the file on collision. Quick Look renders out of process. Whether the Quick Look service can read Trash items through the host's sandbox extension when the host has FDA is to be **verified**. Fallback: copy the item to the temporary preview folder (see the next bullet).
  - **Archive entries** (virtual archive folders in the DEV area): extract the entry on demand, keeping its file name (Quick Look picks the generator by extension), into `FileManager.default.temporaryDirectory/MacExplorer/QuickLook/<session-uuid>/<archive-hash>/<entry-path>`. Make it read-only (`chmod 0444`, so edits cannot be lost silently), copy the archive's `com.apple.quarantine` xattr onto extracted entries (Archive Utility propagates quarantine the same way), and delete the folder when the panel closes, at the next launch, and for anything older than 24 hours. While a large entry is extracting, return `previewItemURL = nil`, which shows the panel's loading state (SDK header: a nil URL shows a "loading" view), then call `refreshCurrentPreviewItem()` once it is ready.
  - **Navigation pane:** Space on a focused folder, drive or pin row previews that folder or volume (Quick Look shows the icon, item count and size). Virtual nodes beep. Finder does not support this, so it is a harmless extension.
  - **Cloud-only (dataless) files:** Quick Look reads the file, so the file provider downloads it (Finder behaves the same). Keep Finder parity by default. A setting "Download cloud-only files for Quick Look" (default on) shows only the thumbnail (`QLThumbnailGenerator`) when turned off, in line with the no-hydration policy for background work (DEV-067).
- **Design:** Space works everywhere a file is selectable. Where it cannot work, it beeps, like Finder.
- **Feasibility:** full (Trash access **verify**)
- **Priority:** P0

#### MAC-G009 — Panel tools available to third-party hosts
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** **Verified locally** (probe app hosting `QLPreviewPanel` on macOS 27): for a PNG in a third-party host, the panel shows only **Share** (`QLControlShare`) and **Open with Preview** (`QLControlOpen`, which names the default app), plus the window's close and full-screen buttons. With two items it adds **Index Sheet** and the previous/next control. **Markup, Rotate and Trim are not offered to third-party hosts.** Finder shows them (Apple's Quick Look guide documents Markup, Rotate Left/Right and Trim, as well as Copy Subject by Control-click, for Finder's panel). MacExplorer substitutes:
  - **Rotate Left/Right:** MacExplorer's own image rotation (the image actions in the menus area) in the context menu and the command bar, not inside the panel.
  - **Markup:** the system Markup extension `com.apple.MarkupUI.Markup` is installed (verified with `pluginkit`). Invoke it as a sharing or action service through `NSSharingService(named: NSSharingService.Name("com.apple.MarkupUI.Markup"))` (**verify** that it is reachable and saves back to the file). Otherwise offer "Open with Preview" (Preview has Markup).
  - **Trim:** not applicable in the panel. Offer "Open with QuickTime Player" for audio and video.
  - **Copy Subject / Remove Background:** the Intelligence image actions (AI actions in the DEV area) through Vision (`VNGenerateForegroundInstanceMaskRequest`).
- **Design:** The context menu of an image contains Rotate and Markup even though the panel lacks them. The help page states that Markup inside Quick Look is Finder-only.
- **Feasibility:** partial (Markup/Rotate/Trim buttons inside the panel are reserved to Finder)
- **Priority:** P1

#### MAC-G010 — Quick Look and downloaded (quarantined) files
- **Windows:** Since October 2025 the Windows preview pane blocks the preview of Mark-of-the-Web files, relaxed in 2026 so that only HTML needs "Preview anyway" (PANE-095).
- **Shortcut:** none
- **Mac:** Quick Look generators run out of process in the system's sandboxed Quick Look service. Whether that sandbox denies network access to remote references in HTML and SVG is to be **verified**. MacExplorer's policy mirrors PANE-095. If the setting "Block previews of downloaded web files" is on and the item is quarantined (`URLResourceValues.quarantineProperties != nil`) and conforms to `public.html`, `com.apple.webarchive`, `public.svg-image` or MHT, the data source substitutes a local placeholder: a PNG generated once per session with the file icon (`NSWorkspace.shared.icon(forFile:)`) and the localized text "Preview blocked for a downloaded web file". It has the real name as `previewItemTitle`, and the "Open with …" button still targets the placeholder, so the panel's open button must not be relied on. Offer "Preview Anyway" in the preview pane and the context menu, which adds the URL to a session allow-list and reloads. Other quarantined types preview normally, as in the 2026 Windows behaviour.
- **Design:** Consistent with the preview pane. No dialogs.
- **Feasibility:** partial (the panel itself has no hook for a warning button)
- **Priority:** P1

#### MAC-G011 — Coexistence with the preview pane
- **Windows:** The Windows preview pane (Alt+P) is the only preview surface.
- **Shortcut:** Alt+P → the preview pane toggle defined in the PANE area. Space → the panel.
- **Mac:** Both can be visible at once. When the panel opens on the item that the preview pane is playing (AVPlayer media) or rendering heavily (a large PDF), pause the pane's player (`player.pause()`) so audio does not play twice. Do not resume automatically. The pane keeps following the list selection while the panel is open. Keyboard focus belongs to the panel (it becomes key), and forwarded keys (MAC-G003) keep both in sync. The preview pane never opens the panel by itself. A double-click in the preview pane opens the file in its default app (PANE area), not the panel.
- **Design:** Windows users get the pane they know, and Mac users get Space.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G012 — Quick Look accessibility (VoiceOver, keyboard-only)
- **Windows:** Not applicable.
- **Shortcut:** VoiceOver standard.
- **Mac:** The panel's controls are accessible: Share, "Open with <App>" and "Grid view" labels were read from the panel's accessibility tree **(verified locally)**. The content is a remote view (`NSRemoteView`). Whether VoiceOver can read PDF and text content inside it is to be **verified**. When the current item changes through MAC-G003 or MAC-G002, post `NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: "<name>, 3 of 12", .priority: NSAccessibilityPriorityLevel.medium.rawValue])` (localized). The panel must be fully operable without a mouse (MAC-G005 keys), and focus must return to the file view with the same selection after it closes.
- **Design:** VoiceOver users hear the file name and the position.
- **Feasibility:** full (content readability depends on the system generator)
- **Priority:** P1

---

### 2. Finder tags beyond the column (MAC-GAP-2)

#### MAC-G020 — Tags section in the navigation pane
- **Windows:** Not applicable. Windows "Tags" (System.Keywords) is a per-file metadata property of JPEG and Office files with no navigation node.
- **Shortcut:** none
- **Mac:** A collapsible "Tags" group in the navigation pane (Finder calls it "Tags", and Finder's sidebar settings also offer "Recent Tags" and an "All Tags…" row; the labels were verified in Finder's localized strings). Rows: the tags whose `showInSidebar` flag is set in the tag registry (MAC-G022; default = the seven colour tags), then the recent tags (last 5 applied through MacExplorer, when "Recent Tags" is on), then "All Tags…". The row icon is SF Symbol `circle.fill` tinted with `NSWorkspace.shared.fileLabelColors[index]`, or `circle` (outline) for colourless tags. A click navigates to `Location.tag(name)`, a live Spotlight query (SRCH-GAP-2): `NSMetadataQuery` with `NSPredicate(fromMetadataQueryString: "kMDItemUserTags == \"<escaped name>\"")`, scope `NSMetadataQueryLocalComputerScope` plus indexed external volumes. Escape `\`, `"` and `*` in names. **Pitfall (verified locally):** `NSPredicate(format: "kMDItemUserTags == '*'")` matched nothing, while `NSPredicate(fromMetadataQueryString: "kMDItemUserTags == '*'")` matched the tagged test file. Always use the metadata-query-string form. "All Tags…" opens `Location.allTags`: a virtual folder of tag items (icon = colour dot, Details columns Name, Colour, Items), where a double-click opens the tag query. Context menu on a tag row: Open in New Tab · Open in New Window | Rename "<tag>"… · Delete Tag "<tag>"… · colour picker row | Remove from Sidebar · Add to/Remove from Favorite Tags.
- **Design:** Placement follows PANE-002: after Network and Libraries, before the Recycle Bin, as a group with a header in both sidebar styles. Setting in Settings ▸ Sidebar ▸ Tags: a check box per tag, "Recent Tags", and "Show Tags section".
- **Feasibility:** full (Spotlight-indexed volumes only; non-indexed volumes show a note in the query view)
- **Priority:** P1

#### MAC-G021 — Dropping items on a sidebar tag
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** The sidebar outline's `validateDrop` accepts file URLs (`public.file-url`) on a tag row with `NSDragOperation.generic` and highlights the row. File promises and non-file drags are rejected. `acceptDrop` adds the tag to each item without moving it: read the current `tagNames`, append the tag if it is missing, and write with `(url as NSURL).setResourceValue(newTags, forKey: .tagNamesKey)`. The Swift `URLResourceValues.tagNames` is get-only. Register one undo group that restores each item's previous tag array. Errors (read-only volumes, locked files, `EPERM`) are collected and shown once. On FAT/exFAT and some SMB servers, tags are stored as AppleDouble `._` files (the DEV area's xattr notes apply). Finder supports dropping on sidebar tags. The same applies to tag items in "All Tags…" and to Home tag chips (MAC-G025).
- **Design:** The cursor shows the generic drop badge, not copy (+), because nothing is copied.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G022 — Tag registry: names, colours, favourites, and seeding from Finder
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** There is no public API for Finder's tag database. MacExplorer keeps its own `TagRegistry` (JSON in Application Support; entries `{name, colorIndex 0…7, showInSidebar, favoriteSlot 1…7?, lastUsed}`). Facts **(verified locally)**:
  1. On disk, a tag is a string in the binary-plist array xattr `com.apple.metadata:_kMDItemUserTags` in the form `"<name>\n<colorIndex>"`. Setting `["Rot", "Projekt X"]` through `tagNamesKey` wrote `["Rot\n6","Projekt X\n0"]`, and `labelNumberKey` became 6. The system resolves known tag names to their colour from the user's tag database when they are set through the URL API.
  2. `NSWorkspace.shared.fileLabels` returned English names ("Red", …) in an English-language process, while the user's colour tags were German ("Rot", …). **Never derive tag names from `fileLabels`.** Use the names stored on files and in Finder's preferences.
  3. `com.apple.finder` → `FavoriteTagNames` (readable with `CFPreferencesCopyAppValue`) holds the favourite tags in order, with an empty placeholder as the first element. On the dev machine these were the German colour names.
  4. Spotlight value lists give every distinct tag with its item count: `NSMetadataQuery.valueListAttributes = ["kMDItemUserTags"]`, then `valueLists["kMDItemUserTags"]` (`NSMetadataQueryAttributeValueTuple` value and count).
  Seeding at first launch, and merging at each launch: favourites from `FavoriteTagNames`, all tags from the Spotlight value list, and colours from the xattr suffix of one sample item per tag. Tags without items get their colour by writing the name to a scratch file in the app's caches and reading `labelNumberKey` back (the system resolves it, see fact 1). Changes that MacExplorer makes to colours or favourites are not written back to Finder's database (no API), so Finder's sidebar may show a different colour until Finder is edited too. Show this in the help.
- **Design:** Invisible plumbing. It powers the context-menu tag row (CMD tag row), the sidebar, Properties and the shortcuts.
- **Feasibility:** partial (one-way with Finder's own registry; no iCloud sync of the registry in v1, because `NSUbiquitousKeyValueStore` needs an iCloud entitlement and provisioning profile)
- **Priority:** P1

#### MAC-G023 — Tag management (Settings ▸ Tags)
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** A settings pane modelled on Finder Settings ▸ Tags (Apple's tag guide: click a tag's name to rename it, click its colour to change it, select it and use Remove ▸ Delete Tag, the blue check box shows it in the sidebar, and drag a tag onto one of up to seven Favorite Tags slots to replace it or drag it out to remove it):
  - **List:** colour pop-up (8 colours including none) · name (inline edit) · "Show in sidebar" check box · item count (value list).
  - **Favorite Tags strip:** 7 slots. Drag to reorder or replace, drag out to remove. It drives the context-menu tag row and ⌃1…⌃7 (MAC-G024).
  - **Rename everywhere:** run a Spotlight query for the old name, then rewrite each item's xattr array, replacing the name while keeping its colour suffix and position. If the item already has the new name, drop the duplicate. A case-only rename is allowed. The operation runs as a normal background operation with progress and cancel (OPS area), and its undo is one group, available for the session only.
  - **Change colour everywhere:** rewrite the suffix digit on each tagged item and update the registry.
  - **Delete tag:** confirmation "Delete Tag "<tag>"…" (Finder wording), with the text "The tag will be removed from N items." Then remove it from every item found.
  - **Coverage warning:** items on volumes that Spotlight does not index (check `mdutil -s` or `volumeSupportsExtendedSecurity`/indexing state) keep the old tag. Offer "Also scan a folder…" for a manual recursive pass (enumerator with `.skipsPackageDescendants`).
- **Design:** Settings ▸ Tags, with the same labels in German. The destructive buttons use `.destructive` roles.
- **Feasibility:** full (bounded by Spotlight coverage; Finder's registry not updated, see MAC-G022)
- **Priority:** P1

#### MAC-G024 — Keyboard application of favourite tags (⌃1…⌃7, ⌃0)
- **Windows:** Not applicable.
- **Shortcut:** **⌃1…⌃7** toggle favourite tag 1…7 on the selection, and **⌃0** removes all tags. Apple's tag guide documents these for Finder: Control-1 to Control-7 add or remove favourite tags, and Control-0 removes all tags. Same in both presets.
- **Mac:** Menu items in File ▸ Tags ▸ (favourite names with ⌃-number equivalents) so they are discoverable and the menu bar resolves them. Toggle rule: if every selected item already has the tag, remove it from all; otherwise add it to the items that lack it (**verify** that Finder does the same for mixed selections). One undo group.
  **Conflicts:** (1) Mission Control "Switch to Desktop N" uses ⌃N when enabled, and the system then consumes the key before any app, so Finder's tag keys stop working too. On the dev machine, symbolic hot key 118 (Desktop 1, ⌃1) was disabled and 119–126 were absent (read from `com.apple.symbolichotkeys` → `AppleSymbolicHotKeys`, **verified locally**). Detect enabled entries 118–126 at launch and show a note in Settings ▸ Keyboard: "⌃1–⌃7 are used by Mission Control on this Mac." (2) Internal: the existing plan uses ⌃⇧digits or ⌃⌘digits for views and groups, and ⌘digits for tabs, so plain ⌃digits are free. (3) Text fields: when a rename or address field is first responder, the menu equivalents still fire. Disable the Tags menu items while a field editor is active.
- **Design:** File ▸ Tags submenu, plus the keyboard help.
- **Feasibility:** full (system Spaces shortcuts can pre-empt)
- **Priority:** P1

#### MAC-G025 — Tags in the Home view
- **Windows:** Windows Home has Quick access, Favorites and Recent. It has no tags.
- **Shortcut:** none
- **Mac:** An optional Home section "Tags" with chips for the favourite tags (colour dot, name, item count from the value list). A click opens the tag query (MAC-G020), and dropping files on a chip applies the tag (MAC-G021). The Recent and Favorites lists show tag dots after the name (VIEW-210 renderer) and offer a "Tags" column.
- **Design:** Shown automatically when the value list reports at least one tagged item, otherwise hidden. It can be toggled in the Home view's section menu. Below Quick access, above Favorites.
- **Feasibility:** full
- **Priority:** P2

#### MAC-G026 — Tags in Properties for multiple items
- **Windows:** For a multiple selection, the Windows Properties dialog (Details tab) edits "Tags" (keywords) for all selected files that support the property, and shows "(multiple values)" where they differ.
- **Shortcut:** ⌘I / ⌥↩ (Properties)
- **Mac:** The multi-item Properties sheet (PANE area) gets a "Tags" `NSTokenField`. Tags common to all items are normal tokens. Tags present on only some items are "mixed" tokens with a dashed outline and the tooltip "On 3 of 7 items". Adding a token applies it to all items, and deleting a normal token removes it from all. A mixed token's menu offers "Add to All Items" and "Remove from All Items". Changes are applied on OK/Apply (Windows Properties semantics) in one undo group, with per-item errors listed. Autocomplete comes from the tag registry. Whether Finder's multi-item info window has a tags field is to be **verified** (parity is not required, because this is the Windows Properties model).
- **Design:** Same position as in the single-item sheet (top of the General tab, Finder Get Info style).
- **Feasibility:** full
- **Priority:** P2

---

### 3. Importing and syncing Finder's sidebar (MAC-GAP-3)

#### MAC-G030 — First-run import of Finder sidebar Favorites into Quick access
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** **Verified locally on macOS 27:** the deprecated `LSSharedFileList` API still reads Finder's sidebar without Full Disk Access. `LSSharedFileListCreate(nil, kLSSharedFileListFavoriteItems, nil)`, then `LSSharedFileListCopySnapshot`, then per item `LSSharedFileListItemCopyDisplayName` and `LSSharedFileListItemCopyResolvedURL(item, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, nil)` returned all 8 Favorites in sidebar order, with localized display names (for example "Programme" for `/Applications`). `kLSSharedFileListFavoriteVolumes` returned the "Locations" entries, including special URLs such as `nwnode://domain-AirDrop`, `x-finder:Trash`, `com-apple-sfl://…IsRemoteDisc`, the startup volume, the home folder and cloud-storage roots. The backing store `~/Library/Application Support/com.apple.sharedfilelist/` (NSKeyedArchiver `.sfl3`, newer releases possibly `.sfl4`) is TCC-protected: listing it failed with `Operation not permitted` without FDA **(verified locally)**. So parse the files only as a fallback when the API fails and FDA is granted. `sfltool` no longer has an add or dump command (only `archive`, `list`, `clear`, `resetlist` and others, verified locally), so do not use it.
  Mapping: file URLs → pins (bookmark data, PANE-006), deduplicated against the default pins. `nwnode://domain-AirDrop` → the AirDrop node if MacExplorer has one, otherwise skipped. Recents → Home. `x-finder:` and `com-apple-sfl:` URLs → skipped. Unresolvable items (volume not mounted) → pinned as "unavailable". The Locations list tells MacExplorer whether to show Home, iCloud Drive and the computer in its tree. Wrap every call in a small `FinderSidebarReader` with a timeout and full failure tolerance, because the API is marked "No longer supported" since 10.11.
- **Design:** An onboarding step "Bring your Finder favorites?" with a checklist (all checked, in Finder order), [Import] [Skip]. Settings ▸ Sidebar ▸ "Import from Finder…" repeats it at any time (merge, no duplicates).
- **Feasibility:** partial (deprecated API, read-only; works as of macOS 27)
- **Priority:** P1

#### MAC-G031 — Import of Connect to Server favourites and recent servers
- **Windows:** Map network drive and network locations (DEV area) have their own recent list.
- **Shortcut:** none
- **Mac:** The same API with list names `"com.apple.LSSharedFileList.FavoriteServers"` and `"com.apple.LSSharedFileList.RecentServers"` (passed as `CFString`). Both lists opened successfully on macOS 27, but held 0 items on the dev machine, so decoding real server entries is still to be **verified**. Import them into MacExplorer's Connect to Server favourites and recents (DEV area) as URLs (`smb://`, `afp://` is dropped because AFP was removed in macOS 27, `nfs://`, `ftp://`, `https://` WebDAV). Never import credentials. The Keychain supplies them at connect time.
- **Design:** Part of the import checklist ("Server favorites (3)").
- **Feasibility:** partial (deprecated API; entries unverified)
- **Priority:** P2

#### MAC-G032 — Mirroring pins back to Finder's sidebar
- **Windows:** Not applicable.
- **Shortcut:** Finder: ⌃⌘T = File ▸ Add to Sidebar (MacExplorer reuses ⌃⌘T for "Pin to Quick access", PANE-006).
- **Mac:** Decision: **no automatic mirroring in v1.** Writing needs `LSSharedFileListInsertItemURL` (deprecated since 10.11; whether it still writes on macOS 26/27 was not tested, because testing would modify the user's sidebar). Writing the `.sfl` store directly is unsupported and FDA-gated. Why it matters: Open/Save panels (NAV-172) show Finder's sidebar, so MacExplorer-only pins are missing there. Fallback: a context-menu item "Add to Finder Sidebar…" on pins and folders. It reveals the folder in Finder (DEV-203: `NSWorkspace.shared.open([parent], withApplicationAt: finderURL, …)` plus an Apple Event select) and shows a one-time tip: "In Finder, choose File ▸ Add to Sidebar (⌃⌘T)". An experimental setting "Also add new pins to Finder's sidebar" (off by default) may use the insert API only after a startup self-test (insert a temporary item, re-read the snapshot, remove it) proves that it works on the running OS. The self-test runs only when the user turns the setting on.
- **Design:** The tip explains why Open/Save dialogs show a different list.
- **Feasibility:** partial (manual route always works; automatic writing unverified)
- **Priority:** P2

---

### 4. iCloud Drive and File Provider safety warnings (MAC-GAP-4)

Facts **(verified locally)**: Finder's setting label is "Show warning before removing from iCloud Drive" (Finder's localized strings), stored as `FXEnableRemoveFromICloudDriveWarning` in `com.apple.finder` (key found in the Finder binary; unset means the default, which is on). The iCloud Drive File Provider extension (`/System/Library/PrivateFrameworks/CloudDocs.framework/PlugIns/com.apple.CloudDocs.iCloudDriveFileProvider.appex`) declares its warnings in `NSExtension ▸ NSFileProviderUserInteractions`: `NSPredicate` activation rules for the actions `Delete`, `Trash` and `Move`, with alert title and subtitle keys and recovery buttons ("Move Anyway", "Delete", "Cancel"). The English and German strings live in that extension's `InfoPlist-visionos.loctable` on macOS 27 (odd, but that is where they are). Finder's own delete warnings live in `FinderKit.framework/…/LocalizableMerged.loctable` (keys MT22–MT27, MT33, MT34, MT43). MacExplorer writes **its own wording** with the same meaning (proposed EN/DE below). Many of the provider's rules test private per-item `userInfo` fields, so a third-party app cannot evaluate them 1:1.

#### MAC-G040 — "Show warning before removing from iCloud Drive" setting
- **Windows:** OneDrive shows its own dialogs when you delete synced files (the "Deleted files are removed everywhere" notice; wording and trigger **verify** on Windows 11 25H2). Explorer has no setting for this.
- **Shortcut:** none
- **Mac:** A MacExplorer setting `warnBeforeRemovingFromICloudDrive` (default true), seeded at first launch from Finder's `FXEnableRemoveFromICloudDriveWarning` via `CFPreferencesCopyAppValue(… "com.apple.finder")`, so a user who switched Finder's warning off is not nagged. Every alert in MAC-G041 to MAC-G044 that is gated by it shows `NSAlert.showsSuppressionButton = true` with "Don't ask again" / "Nicht mehr fragen". Ticking it sets the setting to false. Shared-item alerts (MAC-G043) are never suppressible, because data of other people is at stake (the provider shows them independently of Finder's setting; **verify**).
- **Design:** Settings ▸ Advanced ▸ "Show warning before removing from iCloud Drive" / "Warnung vor dem Entfernen aus iCloud Drive anzeigen" (Finder's label, so users recognise it).
- **Feasibility:** full
- **Priority:** P1

#### MAC-G041 — Warning when moving items out of iCloud Drive
- **Windows:** Moving files out of the OneDrive folder in Explorer silently stops syncing them (no dialog; **verify**).
- **Shortcut:** applies to ⌘X/⌘V, drag-move, "Move to…".
- **Mac:** The check runs in the operation planner before any file is touched, once per operation (not per item). Trigger: a **move** (not a copy) where at least one source is ubiquitous (`URLResourceValues.isUbiquitousItem == true`, or located under `~/Library/Mobile Documents/`, or inside synced Desktop/Documents, MAC-G044) and the destination is not in iCloud Drive (destination folder `isUbiquitousItem == false` or another volume). Moves within iCloud Drive and copies out do not trigger it. Wording (MacExplorer's own; the provider has the equivalent keys `MOVE_ONE_PINNED_ITEM_TITLE` and `…_OUT_OF_ICLOUD_TEXT`):
  - EN title: `Move "<name>" out of iCloud Drive?` / `Move <n> items out of iCloud Drive?`. Text: "It will be removed from iCloud Drive and from your other devices." Add "It will no longer be kept downloaded." when the item is pinned (Keep Downloaded, DEV-064, pin xattr). Buttons [Move] [Cancel].
  - DE title: `„<Name>“ aus iCloud Drive bewegen?` / `<n> Objekte aus iCloud Drive bewegen?`. Text: „Das Objekt wird aus iCloud Drive und von deinen anderen Geräten entfernt.“ Add „Es wird nicht mehr als Download behalten.“ Buttons [Bewegen] [Abbrechen]. (Apple's German UI uses „bewegen“ and the informal „du“, verified in the provider strings. Follow that.)
  Cancel aborts the whole operation. Undo of a completed move out is an explicit user action and does not warn again.
- **Design:** A sheet on the window, not app-modal. It uses the plural forms from the string catalog.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G042 — Warning when deleting items in iCloud Drive
- **Windows:** OneDrive's "removed everywhere" notice (**verify**). The Recycle Bin confirmation is off by default (OPS-077).
- **Shortcut:** ⌘⌫ / ⌦ (Move to Recycle Bin); ⌥⌘⌫ / ⇧⌦ (delete permanently).
- **Mac:** When the setting is on and at least one item to be trashed is ubiquitous: EN title `Delete "<name>" from iCloud Drive?`, text "It will be moved to the Trash on this Mac and deleted from iCloud Drive and your other devices. You can recover it from the Trash for 30 days." (Finder's MT22/MT23/MT43 carry this meaning.) DE: `„<Name>“ aus iCloud Drive löschen?`, „Das Objekt wird in den Papierkorb dieses Mac bewegt und aus iCloud Drive und von deinen anderen Geräten gelöscht. Du kannst es 30 Tage lang aus dem Papierkorb wiederherstellen.“ Buttons [Delete] / [Löschen] (destructive) and [Cancel]. **Permanent delete** of ubiquitous items always asks, even when the setting is off: "It will be deleted immediately from iCloud Drive and all your devices. You can't undo this action." (the meaning of MT26/MT27). This replaces, and does not stack with, the generic confirmation of OPS-076/OPS-077: one dialog per operation. Whether Finder shows its trash warning for every trash in iCloud Drive, or only in some cases, is to be **verified**. MacExplorer follows the setting.
- **Design:** Same sheet style as MAC-G041.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G043 — Shared iCloud items: move and delete warnings
- **Windows:** OneDrive shows sharing-related prompts in its own UI, not in Explorer.
- **Shortcut:** as above.
- **Mac:** Detection with public keys: `ubiquitousItemIsSharedKey`, `ubiquitousSharedItemCurrentUserRoleKey` (`.owner` / `.participant`) and `ubiquitousSharedItemOwnerNameComponentsKey` (DEV-070). The share root is the nearest ancestor with `isShared == true`. The cases come from the iCloud provider's rules (verified locally):
  1. The owner deletes or trashes a shared item or folder. Title "Delete Shared Folder?" / "Delete Shared Item?"; text: other people lose access, and it is deleted from their devices.
  2. A participant deletes an item shared with them. The text says it is removed from your devices and that you can rejoin through the invitation link.
  3. A shared item is moved out of iCloud Drive. Title "Move Shared Item?"; text: sharing stops, and others lose access.
  4. A shared item is moved into a different shared folder. The text says only that folder's participants will have access, and names the folder.
  5. A folder containing shared items is moved out or deleted. The text says the shared items inside are affected too.
  Buttons: "Move Anyway" / „Trotzdem bewegen“, or "Delete" / „Löschen“, and "Cancel". Titles and buttons reuse these short labels. Body texts are MacExplorer's own, in EN and DE. Not suppressible. Rules that depend on the provider's private `userInfo` (zone and share-root identifiers) are approximated with the share root computed from the public keys.
- **Design:** One sheet per operation, listing up to 5 affected names.
- **Feasibility:** partial (approximation of private provider rules)
- **Priority:** P1

#### MAC-G044 — Desktop & Documents in iCloud: same protection
- **Windows:** Known Folder Backup moves Desktop/Documents/Pictures into OneDrive (DEV-075), and deletes there are removed everywhere.
- **Shortcut:** none
- **Mac:** When `~/Desktop` or `~/Documents` report `isUbiquitousItem == true` (DEV-075), their contents count as iCloud Drive for MAC-G041/G042. Extra rule: trashing a folder named `Desktop` or `Documents` at the iCloud Drive root, or a Mac-specific `Desktop - <Mac name>` / `Documents - <Mac name>` folder there, adds the sentence "Another Mac that stores its Desktop and Documents in iCloud Drive may need this folder." (Finder's MT34 has this meaning.)
- **Design:** Same sheets.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G045 — Other File Provider domains' declared warnings (OneDrive, Google Drive, …)
- **Windows:** OneDrive's own dialogs.
- **Shortcut:** none
- **Mac:** Third-party providers declare warnings the same way **(verified locally)**. OneDrive's extension blocks certain moves with `sourceItem.userInfo.restrictedMove == 1 AND … action == "Move"` (alert without recovery options, which means the move is prevented). Google Drive declares `MoveOut` (confirm with Continue/Cancel), `MoveIn`, and "not supported" alerts for `.gdoc`/`.gsheet`/… on `Copy`/`Create`/`Rename` and for shared-drive roots. MacExplorer:
  1. Enumerates provider extensions (`pluginkit -m -p com.apple.fileprovider-nonui -v`, verified to list the iCloud, OneDrive, Google Drive and Photos extensions, or LaunchServices).
  2. Maps an item to its provider: items under `~/Library/CloudStorage/<Provider>-<account>/` match the extension of the app whose name matches the folder prefix. There is no public domain key on URLs (checked in the SDK: only the `NSURLUbiquitousItem…`/`…SharedItem…` keys exist).
  3. Evaluates each rule as an `NSPredicate(format:)` (the rules use predicate syntax, including `UTI-CONFORMS-TO` and `MATCHES`) against a KVC object with `action`, `sourceItemsCount`, `sourceItem.filename`, `sourceItem.contentType.identifier`, `sourceItem.isFolder`, `destinationItem.…`. Any rule that references `userInfo`, `inheritedUserInfo` or `domainUserInfo` is skipped, because it cannot be evaluated.
  4. Shows the alert with strings from the extension bundle (`Bundle(url:).localizedString(forKey:value:table: "InfoPlist")`, **verify** the table lookup). An alert without recovery options blocks the action with OK only.
  Action mapping: `Move` (within the domain), `MoveOut`, `MoveIn`, `Copy`, `CopyIn`, `Create`, `Rename`, `Trash`, `Delete`.
- **Design:** The provider's own wording in its own language, so it matches what Finder shows.
- **Feasibility:** partial (only public-field rules; private-userInfo rules are left to the provider, which may reject the operation with an error that the OPS area then reports)
- **Priority:** P2

---

### 5. Showing other apps' in-flight file progress (MAC-GAP-5)

#### MAC-G050 — Subscribing to file progress in visible folders
- **Windows:** Explorer shows no per-file progress from other apps. Browser downloads appear as `.crdownload`/`.part` files without progress.
- **Shortcut:** none
- **Mac:** `Progress.addSubscriber(forFileURL:withPublishingHandler:)` on every folder that is visible: each tab's current folder, expanded folders in the details or list tree, and the parent folders of visible search results, capped at 64 subscriptions, with the most recently shown winning. SDK header: the handler fires for progress published for "the same item … or an item directly contained by it", on the main thread, and also for progress that was already published before subscribing ("level triggered"). `isOld` tells these apart and is used to skip the start animation. The handler returns an unpublishing block, which is called on `unpublish()`, when the publisher exits, or on `Progress.removeSubscriber(_:)`. Remove subscriptions when a folder leaves the screen. **Verified locally:**
  1. Cross-process publish/subscribe works: the subscriber received a proxy with `fractionCompleted`, `isCancellable`, `kind = .file`, `userInfo[.fileURLKey]` and `fileOperationKindKey = downloading`. `localizedDescription` was "Downloading “file.bin”…".
  2. In one run, the proxy's `fileURL` and `fileOperationKind` read as nil in the very first callback. Read `userInfo` again, or observe it through KVO, before keying the progress to an item.
  3. Calling `cancel()` on the proxy ran the publisher's `cancellationHandler`.
  4. **Progress that MacExplorer publishes itself (OPS-051) is delivered to its own subscriber.** Keep a set of the URLs our own operations publish and ignore those, because our own operation UI already shows them.
  Normalise URLs before matching (`standardizedFileURL`, resolve `/private` prefixes).
- **Design:** Invisible plumbing for MAC-G051.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G051 — Presenting foreign progress (icons, Status column, cancel)
- **Windows:** Not applicable (a Finder-parity Mac extension).
- **Shortcut:** none
- **Mac:** For each item with an active foreign progress:
  - **Icon, tiles and content views:** a thin progress bar over the lower part of the icon and an (x) cancel button at the icon's corner when `isCancellable` (Finder style).
  - **Details and list views:** the Status column (DEV-062) shows a determinate bar with the percentage and `localizedAdditionalDescription` ("12 MB of 80 MB — 2 minutes remaining"), or an indeterminate bar when `isIndeterminate`. The Name cell is dimmed.
  - **Preview pane and Properties:** "Being downloaded by another app (45%)".
  KVO on `fractionCompleted`, `isIndeterminate`, `localizedAdditionalDescription` and `isCancellable`, throttled to 10 Hz per item. Cancel calls `progress.cancel()` on the proxy (it reaches the publisher, verified). Show pause/resume only when `isPausable` (Chrome sets `pausable = NO`).
  Publishers **(verified in Chromium's `download_status_updater_mac.mm`)**: Chrome publishes `kind = .file`, `fileOperationKind = .downloading` for the current path (the `.crdownload` file while in progress), sets `cancellable = YES` with a handler that cancels the download, and unpublishes on completion or rename. Chrome's source also notes a macOS glitch where a renamed file can keep a stale indicator, so drop our overlay when the file's name changes. Safari (`.download` bundles), incoming AirDrop (receiving into Downloads), Finder copies, and apps that use `NSFileCoordinator` with Progress are expected to publish the same way (**verify** each).
- **Design:** Looks like Finder. VoiceOver reads "<name>, downloading, 45 percent".
- **Feasibility:** full (depends on the publisher)
- **Priority:** P1

#### MAC-G052 — Partial download files without published progress
- **Windows:** `.crdownload`, `.part` and `.partial` files appear as ordinary files.
- **Shortcut:** none
- **Mac:** Recognise in-flight download containers by type and extension: Safari `.download` bundles (a package; its `Info.plist` holds download bytes-so-far and total, readable as a fallback when no progress is published, for example when a download was interrupted; **verify** the key names on current Safari), Chrome/Edge `.crdownload`, Firefox `.part`, and generic `.partial`/`.download`. Without a live progress they get a "Partial download" badge and the Status text "Incomplete download". For Safari bundles, the context menu offers "Resume in Safari" (open with Safari) and "Show Contents".
- **Design:** An SF Symbol `arrow.down.circle.dotted` badge.
- **Feasibility:** full
- **Priority:** P2

#### MAC-G053 — Treating items with foreign progress as busy
- **Windows:** Explorer's "File In Use" dialog appears only when an operation fails.
- **Shortcut:** none
- **Mac:** While a foreign progress is active for an item, the operation planner (OPS-GAP-3) treats it as busy. Open, Rename, Move, Delete and Compress show "“<name>” is being written by another app. Wait until it finishes, or continue anyway?" [Wait] [Continue] [Cancel]. Wait resumes the operation automatically when the progress is unpublished. Copying it is allowed, with a warning that the copy may be incomplete. The publisher's app name is not available through NSProgress, so the text says "another app". Quick Look and the preview pane show the placeholder state instead of reading a half-written file.
- **Design:** One dialog per operation, not per item.
- **Feasibility:** full
- **Priority:** P1

---

### 6. Automation interop with tools that target Finder (MAC-GAP-6)

#### MAC-G060 — Finder-compatible AppleScript dictionary subset
- **Windows:** The closest concept is the `Shell.Application` COM automation (`Shell.Windows()` → `LocationURL`, `Document.SelectedItems()`), which AutoHotkey, Listary and scripts use to read Explorer's current folder and selection.
- **Shortcut:** none
- **Mac:** Cocoa Scripting: Info.plist `NSAppleScriptEnabled = YES` and `OSAScriptingDefinition = MacExplorer.sdef`. Reuse **Finder's four-character codes** (read from `/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.sdef`, **verified locally**), so scripts that are ported by changing only the application name keep working:
  - application `capp`: `selection` `sele` (read/write: list of `file`; setting it selects items), `insertion location` `pins` (read-only: the front window's folder, or the Desktop when no window is open), `home` `home`, `desktop` `desk`, `startup disk` `sdsk`, `frontmost` `pisf`, `name` `pnam`, `version` `vers`.
  - class `window` `cwin` with `index`, `bounds`, `name`, and class **`Finder window`** `brow` (with the synonym `explorer window`) inheriting from it, with `target` `fvtg` (read/write: the folder shown; setting it navigates) and `current view` `pvew` (enumeration mapped to the MacExplorer layouts). `target of front window` must work, so `window` elements of the application are browser windows.
  - commands: `open` `aevtodoc`, `reveal` `miscmvis`, `select` `miscslct`, `make new Finder window` (`corecrel`, with `to` = folder).
  Values are returned as `file` (typeFileURL, `«class furl»`), so `POSIX path of` works. Finder-specific coercions such as `selection as alias list` (type `alst`) request a type that only Finder defines. Declare `alias list` `alst` in the sdef and return a list of file URLs for it (**verify** with `osascript` that `as alias list` then succeeds, or document `as alias` per item). Terminology stays English only, as Finder's sdef is (it sits in `Resources/`, not in an `.lproj`). Clients need Automation consent for MacExplorer (TCC shows "“X” wants access to control “MacExplorer”"). MacExplorer itself needs no usage string for being scripted.
  Tests: an `osascript` suite covering the common snippets (`get selection`, `POSIX path of (target of front window as alias)`, `insertion location as alias`, `reveal POSIX file "/tmp/x"`, `set target of front window to …`, `make new Finder window to …`).
- **Design:** The help page "Scripting MacExplorer" shows Finder snippets side by side with their MacExplorer versions.
- **Feasibility:** full (Finder's object classes such as `document file` are not replicated; items are plain file references)
- **Priority:** P1

#### MAC-G061 — Pointing launchers and automation tools at MacExplorer
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Findings: Alfred's help references only Finder for file navigation. Its file-selection hotkey (⌥⌘\\ by default) works on "Finder or another application", so it may use a copy-based fallback. Keyboard Maestro's `%FinderInsertionLocation%` token is defined as Finder's front window location. No alternative-file-manager setting was found in Raycast's changelog. LaunchBar and BetterTouchTool: **verify**. Consequences and design:
  1. MacExplorer's ⌘C writes `public.file-url` items (and legacy `NSFilenamesPboardType`) to the pasteboard, so "copy the selection" fallbacks work (**verify** Alfred's hotkey in MacExplorer).
  2. MacExplorer ships ready-made integrations as documentation and sample files: an Alfred workflow and a Raycast Script Command ("MacExplorer: Get Selection", "Open in MacExplorer") built on `osascript -e 'tell application id "<bundle id>" to get POSIX path of (target of front window as alias)'`, a Keyboard Maestro macro template using "Execute AppleScript", and an Open-in-Terminal example.
  3. App Intents (DEV-195) add "Get Selected Items" and "Get Current Folder" actions returning `IntentFile` values, so Shortcuts-based tools work without AppleScript.
  4. The URL scheme (DEV-195) covers "open" and "reveal" for tools that can only open URLs.
- **Design:** Help ▸ "Using MacExplorer with Alfred, Raycast, Keyboard Maestro…", with copyable snippets.
- **Feasibility:** partial (tools hard-wired to `tell application "Finder"` cannot be redirected)
- **Priority:** P2

#### MAC-G062 — What still goes to Finder, and how reveal requests really arrive
- **Windows:** Not applicable (Explorer is the shell).
- **Shortcut:** none
- **Mac:** **Verified locally** with a probe app set as the viewer through the argument domain (`-NSFileViewer <bundle id>`), which touches no global setting:
  1. `NSWorkspace.selectFile(_:inFileViewerRootedAtPath: "")` and `activateFileViewerSelecting(_:)` both send a plain **`aevt/odoc`** event to the viewer, with a list of file bookmarks and an extra boolean parameter `aapd = false`. They send no `misc/mvis` (reveal) or `misc/slct` event. A reveal is therefore indistinguishable from "open these files with the viewer", and `NSWorkspace.open(_:withApplicationAt:)` also sends `odoc` with `aapd = false`. `open -a <app> <file>` sends `odoc` without `aapd`.
  2. `selectFile(nil, inFileViewerRootedAtPath: <folder>)` ("open this folder in the file viewer") sends only **`aevt/rapp`** (reopen) with `aapd = false`, **without the folder**. The path is lost.
  3. When `NSFileViewer` names an app that LaunchServices cannot find, AppKit logs "Finder replacement <id> not found; "defaults delete -g NSFileViewer" to remove" and reveals in Finder. `selectFile` still returned true. LaunchServices ignores apps inside temporary directories, so a copy in `/private/tmp` counts as not found.
  Policy for MacExplorer's `odoc` handler: **files → reveal** (open the parent folder and select the files), because a file viewer receives files almost only through reveal requests. **Folders → open the folder** (the default-folder-handler case, DEV-192). `rapp` → a new window at the start location (the requested folder is unknowable).
  Still handled by Finder (not replaceable): desktop icons, the Dock's Finder icon, Dock Trash, AirDrop window, Time Machine UI, device sync, Open/Save panels (NAV-172), `tell application "Finder"` scripts, and any app that sends Apple Events to Finder directly. To **verify**: Spotlight ⌘↩ ("Show in Finder"), Dock stack "Open in Finder", `open -R`, and Safari's Downloads "Show in Finder" (expected to honour `NSFileViewer`, because it goes through NSWorkspace).
- **Design:** The help table "What opens in MacExplorer and what stays in Finder", backed by this list.
- **Feasibility:** partial (system-owned surfaces)
- **Priority:** P1

---

### 7. Production readiness (MAC-GAP-7)

#### MAC-G070 — Update mechanism (Sparkle 2) and permission continuity
*Not adopted: MacExplorer has no self-updater and no update check (PLAN.md D-16, D-31); new versions are published as GitHub Releases. The proposal below is kept as research.*
- **Windows:** Explorer is updated through Windows Update. Not applicable.
- **Shortcut:** none (MacExplorer ▸ Check for Updates…)
- **Mac:** Decision: **Sparkle 2** (Swift Package `sparkle-project/Sparkle`), enabled only when the build sets a feed. Info.plist `SUFeedURL` (HTTPS appcast) and `SUPublicEDKey` (the Ed25519 public key from `generate_keys`; the private key stays in the release machine's login keychain, per Sparkle's documentation). Also set `SUVerifyUpdateBeforeExtraction = YES` and `SURequireSignedFeed = YES` (signed appcast). `SPUStandardUpdaterController` with a "Check for Updates…" item in the app menu below About. Sparkle asks for automatic checks on the second launch, and Settings ▸ General offers "Automatically check for updates" and "Automatically download and install". `generate_appcast` builds the feed, delta updates and release notes from the DMG/ZIP (a `make release` target). `CFBundleVersion` must increase monotonically. `SPUUpdaterDelegate.updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:)` postpones relaunch while file operations are running. `make install` developer builds have no feed, so the menu item is hidden. The DMG-only path (manual download) stays documented.
  Effects on grants: TCC stores the client's designated requirement. **Developer ID** builds (requirement on Team ID and bundle ID) keep Full Disk Access and folder grants across updates. The project's **self-signed "MacExplorer Local Signing"** certificate (`scripts/create-signing-identity.sh`, 10-year validity) keeps them as long as the same certificate signs every build. **Ad-hoc** builds lose them on every build. Switching identity once (for example local → Developer ID) resets all grants, so the release notes must say so. Sparkle clears quarantine on the installed update, so a non-notarized, self-signed app is not blocked again by Gatekeeper after updating. Security then rests on the EdDSA signature (**verify** on macOS 26). After an update: bundle-ID-based settings survive (the default folder handler, `NSFileViewer`, `SMAppService.mainApp`). Call `NSUpdateDynamicServices()` on the first launch of a new version. The privileged helper (DEV-204) must report its version over XPC, and the app asks an outdated helper to exit so that launchd starts the new binary. If the daemon plist changed, `unregister()` then `register()` (**verify** whether approval is needed again).
- **Design:** Standard Sparkle UI (Mac-native). Release notes are shown in the update dialog, in EN and DE.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G071 — Crash reporting (MetricKit and local crash logs)
- **Windows:** Windows Error Reporting. Not applicable.
- **Shortcut:** none
- **Mac:** Two local sources, with no upload server and no third-party SDK:
  1. **MetricKit:** `MXMetricManager.shared.add(subscriber)`, then `didReceive(_ payloads: [MXDiagnosticPayload])`. `MXCrashDiagnostic`, `MXHangDiagnostic`, `MXCPUExceptionDiagnostic` and `MXDiskWriteExceptionDiagnostic` are available on macOS 12+ (SDK headers verified locally). `MXAppLaunchDiagnostic` is iOS-only. Diagnostics arrive immediately on macOS 12+ (Apple MetricKit overview). Store `payload.jsonRepresentation()` in `~/Library/Logs/MacExplorer/Diagnostics/`, and read `pastDiagnosticPayloads` at launch. Apple's online documentation (fetched September 2026) lists `MXCrashDiagnostic` as deprecated in a newer SDK in favour of a `CrashDiagnostic` type, while the local Xcode 26.6 SDK has no deprecation. Wrap it behind a protocol. Whether delivery depends on "Share with app developers" in Analytics settings is to be **verified**.
  2. **System crash reports:** `~/Library/Logs/DiagnosticReports/MacExplorer-*.ips` (JSON header line plus body), readable without FDA **(verified locally)**.
  Clean-exit tracking: set `lastSessionEndedCleanly = false` at launch and true in `applicationWillTerminate`. If the next launch finds false plus a newer `.ips` or MetricKit crash, show a non-modal banner "MacExplorer quit unexpectedly last time." [Create Report…] [Don't Show Again]. Set `NSApplicationCrashOnExceptions = YES` so uncaught exceptions crash cleanly, with a report, instead of continuing in an undefined state.
- **Design:** No automatic sending. The user decides and attaches the report bundle (MAC-G072) to an issue or email.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G072 — "Collect Diagnostics…" bundle and logging policy
- **Windows:** Not applicable (Feedback Hub).
- **Shortcut:** none (Help ▸ Collect Diagnostics…)
- **Mac:** Logging: `Logger(subsystem: <bundle id>, category: <area>)` with the categories NAV, VIEW, OPS, SRCH, PANE, DEV, TABS, CMD, PREF and HELPER, plus `OSSignposter` intervals for directory loads, thumbnails and operations. Dynamic strings are `.private` by default in unified logging, so file names and paths appear as `<private>` unless explicitly marked. Mark only enums, counts, error codes and durations `.public`. The bundle (a ZIP created with `ditto -c -k --sequesterRsrc`, on the Desktop, named "MacExplorer Diagnostics <date>.zip") contains: app version and build, macOS version and hardware model, redacted settings (no paths, no server names), the last 5 `.ips` crash reports, MetricKit JSON, and logs. For logs: `OSLogStore(scope: .currentProcessIdentifier)` only covers the running process, and `OSLogStore.local()` "must be run by an admin account" (SDK header), so run `/usr/bin/log show --predicate 'subsystem == "<bundle id>"' --last 24h --style ndjson` through the ProcessRunner. This works for admin users; for others, include only the current-process store. Private values stay redacted. Option "Include file and folder names" (default off) adds a local-only name mapping. Before saving, show a summary of what will be included, then reveal the ZIP in MacExplorer.
- **Design:** Help menu item plus a sheet with check boxes. No network.
- **Feasibility:** full (full system logs need admin)
- **Priority:** P1

#### MAC-G073 — Settings schema versioning and migration
- **Windows:** Explorer settings live in the registry with no user-visible migration. Not applicable.
- **Shortcut:** none
- **Mac:** `SettingsStore` owns every key (a typed wrapper over `UserDefaults.standard`) plus `settingsSchemaVersion: Int`. At launch, before any UI, the stored version is compared with the current one, and ordered migrations run (`[1: migrate1to2, 2: migrate2to3, …]`, each idempotent). Before migrating, a backup `settings-v<n>-<date>.plist` is written to Application Support (keep the last 3). Files and databases carry their own versions: `pins.json`, `tags.json`, `keymap.json` and `customActions.json` have a `"version"` field, and the view-state SQLite DB uses `PRAGMA user_version`. A **newer** stored version (downgrade) is never rewritten. MacExplorer runs with defaults in memory and shows "These settings were saved by a newer version of MacExplorer." [Use Defaults This Time] [Reset Settings]. Tests: a fixture per historical version, migrated and compared to expected output, a downgrade fixture, and a corrupted-file fixture (it falls back to defaults and keeps the corrupt file as `.corrupt`).
- **Design:** Invisible unless something goes wrong.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G074 — Reset all settings
- **Windows:** Folder Options offers "Restore Defaults" per tab and "Reset Folders" (view settings). There is no global reset.
- **Shortcut:** none
- **Mac:** Settings ▸ Advanced ▸ "Reset All Settings…" confirms with check boxes: [x] Preferences and keyboard shortcuts · [x] Folder view settings · [ ] Quick access pins and favorites · [ ] Tags registry · [ ] Custom actions · [ ] Also restore Finder as the default file browser. It then calls `UserDefaults.standard.removePersistentDomain(forName: <bundle id>)`, deletes the selected stores, and relaunches (`NSWorkspace.openApplication(at:configuration:)` with `createsNewApplicationInstance`, then terminate). Launch argument `--reset-settings` does the same headless, for support. Holding ⌥ while launching shows "Start with default settings?" [Start Normally] [Reset…] (**verify** that there is no conflict with AppKit's own launch-time modifier handling).
- **Design:** Destructive button style. The per-tab "Restore Defaults" buttons in Settings stay.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G075 — Export and import of settings, pins, keymap and custom actions
- **Windows:** Not built in (users export registry keys by hand).
- **Shortcut:** none
- **Mac:** File format `.mexsettings`: JSON, UTType `<bundle id>.settings` conforming to `public.json`, with `schemaVersion`, `appVersion`, `exportedAt` and the sections `preferences` (allow-listed keys only), `keymap`, `customActions`, `pins` (path + display name + bookmark data in base64), `tags`, `networkFavorites` (URLs only, **never** passwords), `columnPresets` and `searches`. It excludes window frames and machine-specific paths such as caches. Export: Settings ▸ Advanced ▸ "Export Settings…" (NSSavePanel) with section check boxes. Import: a preview sheet with sections and counts, plus Merge / Replace. Pins resolve by bookmark first, then by path, and unresolved pins are listed as unavailable. **Security:** custom actions run commands, so an imported file that contains them shows each command for review, and they stay disabled until approved. Imports older than the current schema pass through the MAC-G073 migrations.
- **Design:** Useful for moving to a new Mac and for team setups.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G076 — Uninstall flow (in-app, `make uninstall`, headless reset)
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** One `IntegrationReset` routine, used by three entry points:
  1. Settings ▸ Advanced ▸ "Uninstall MacExplorer…" (also listed in the Help menu).
  2. `MacExplorer.app/Contents/MacOS/MacExplorer --reset-integration` (headless: parsed in `main.swift` before `NSApplicationMain`, no windows).
  3. `make uninstall`, which calls (2) before deleting the bundle.
  Steps:
  - Restore Finder as the folder handler: `NSWorkspace.shared.setDefaultApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), toOpen: .folder)`.
  - Remove the global `NSFileViewer` if it names MacExplorer (`CFPreferencesSetValue("NSFileViewer", nil, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)` plus synchronize).
  - `SMAppService.mainApp.unregister()` (login item) and `SMAppService.daemon(plistName:).unregister()` (helper).
  - Unregister from LaunchServices (`lsregister -u`), then `NSUpdateDynamicServices()`.
  - Optionally `tccutil reset All <bundle id>` (**verify** whether it clears the FDA entry without admin rights).
  - With "Also remove my data" / `PURGE=1`: `defaults delete <bundle id>`, `~/Library/Application Support/MacExplorer`, `~/Library/Caches/<bundle id>` (thumbnails, Sparkle), `~/Library/Saved Application State/<bundle id>.savedState`, `~/Library/HTTPStorages/<bundle id>`, `~/Library/WebKit/<bundle id>` (web previews), `~/Library/Logs/MacExplorer`, and the Quick Look temp folders. Keychain items created by MacExplorer (if any) are removed only after an explicit prompt.
  - The in-app flow finally moves the app to the Trash (`NSWorkspace.shared.recycle`) and quits.
  The current `scripts/uninstall.sh` only runs `lsregister -u`, removes the bundle and, with `PURGE=1`, some data. It lacks the folder-handler, `NSFileViewer`, login-item and helper steps.
  Deleting the app without uninstalling: reveal requests fall back to Finder (MAC-G062 point 3, verified; ForkLift's manual states the same for its app), so nothing breaks. Only a stale `NSFileViewer` key and a console message remain. The default folder handler falls back to another registered handler (Finder) when the app is gone (**verify**). A copy still in the Trash may still be found by LaunchServices (**verify**).
- **Design:** A confirmation listing exactly what will be restored and removed.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G077 — Launch-time integration health check
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** At each launch, compare `NSWorkspace.shared.urlForApplication(toOpen: .folder)` and the `NSFileViewer` value with `Bundle.main.bundleURL` and the bundle ID. Cases:
  - Running from a DMG (read-only volume) or an App Translocation path (contains `/AppTranslocation/`): never change system defaults, and offer "Move to Applications".
  - Another copy is registered as the handler (the path differs): "Another copy of MacExplorer at <path> is set as the default. Use this copy?"
  - The integration was turned off externally (someone ran `defaults delete -g NSFileViewer`): update the Settings state silently, without nagging.
- **Design:** An info bar in the first window, never a modal alert at launch.
- **Feasibility:** full
- **Priority:** P1

---

### 8. Localisation beyond `Localizable.xcstrings` (MAC-GAP-8)

The project already sets `developmentLanguage: en`, `CFBundleDevelopmentRegion: en`, `CFBundleLocalizations: [en, de]`, `LOCALIZATION_PREFERS_STRING_CATALOGS` and `SWIFT_EMIT_LOC_STRINGS` (`project.yml`, checked).

#### MAC-G080 — `InfoPlist.xcstrings` (bundle name, usage strings, help book, copyright)
- **Windows:** MUI resources localize Explorer's shell strings. Not applicable.
- **Shortcut:** none
- **Mac:** Add an `InfoPlist.xcstrings` string catalog (Xcode 15+ localizes Info.plist keys from it and compiles it into `<lang>.lproj/InfoPlist.strings`) with EN and DE values for: `CFBundleDisplayName` and `CFBundleName` ("MacExplorer" in both languages), `NSHumanReadableCopyright`, `CFBundleHelpBookName` ("MacExplorer Help" / "MacExplorer-Hilfe"), and every TCC usage string: `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription`, `NSNetworkVolumesUsageDescription`, `NSLocalNetworkUsageDescription`, `NSAppleEventsUsageDescription`, plus any keys DEV-200 adds (for example `NSPhotoLibraryUsageDescription`, and `NSFileProviderDomainUsageDescription` after verification). `NSBonjourServices` values are not localized. Do **not** set `CFBundleAllowMixedLocalizations`. Without it, system UI inside the app (panels, standard alert buttons) follows the app's language, which avoids mixed French/English windows (see MAC-G086). Test: launched with `-AppleLanguages (de)`, `Bundle.main.localizedInfoDictionary` must contain German values for all usage keys, and each one must differ from English.
- **Design:** Usage strings explain the benefit in one sentence, in the same voice as the pre-prompts (DEV-200).
- **Feasibility:** full
- **Priority:** P0

#### MAC-G081 — Services menu titles
- **Windows:** Not applicable (shell verbs are localized in the registry).
- **Shortcut:** none
- **Mac:** `NSServices` item titles (`NSMenuItem ▸ default`) are localized through a `ServicesMenu.strings` table per `.lproj`, keyed by the default title. **Verified locally:** Finder's `en.lproj/ServicesMenu.strings` maps `Finder/Reveal` to "Finder/Show in Finder" and the German file to "Finder/Im Finder zeigen". Terminal's and Folder Actions Setup's German `ServicesMenu.strings` do the same. MacExplorer adds a `ServicesMenu` table (as `ServicesMenu.xcstrings` if Xcode compiles a manual catalog to `ServicesMenu.strings`; **verify**, otherwise plain `.strings` files) for "MacExplorer/Open in MacExplorer", "MacExplorer/Open in New MacExplorer Tab" and "MacExplorer/Reveal in MacExplorer" (DEV-194). The default titles in Info.plist stay English (they are also the identifiers). After install, `NSUpdateDynamicServices()`, and for tests `/System/Library/CoreServices/pbs -update`.
- **Design:** German: „In MacExplorer öffnen“, „In neuem MacExplorer-Tab öffnen“, „In MacExplorer zeigen“.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G082 — App Intents and App Shortcuts phrases
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** Intent titles, descriptions, parameter titles and `parameterSummary` use `LocalizedStringResource`, which lives in `Localizable.xcstrings`. `AppShortcutsProvider` phrases go into `AppShortcuts.xcstrings` (Xcode's dedicated catalog for App Shortcut phrases), and every phrase contains `\(.applicationName)`. German phrases, for example "Öffne Downloads in \(.applicationName)". Test: the Shortcuts app with MacExplorer set to German (MAC-G086) shows German action names. Siri and Spotlight phrase matching in German is checked manually (**verify**).
- **Design:** Short, imperative phrases in both languages.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G083 — Accessibility labels, tooltips and help tags
- **Windows:** Narrator reads localized UIA names.
- **Shortcut:** none
- **Mac:** Every icon-only control (toolbar, command bar, tab bar, status bar toggles, breadcrumb chevrons) sets `setAccessibilityLabel(String(localized: …))` and a `toolTip`. Custom views set `accessibilityRoleDescription` where the role is not standard ("tab", "breadcrumb"), plus `accessibilityHelp` for non-obvious actions. Keep labels separate from `accessibilityIdentifier` (stable, English, used by UI tests). An automated audit in XCUITest (`XCUIApplication().performAccessibilityAudit()`, Xcode 15+) runs in EN and DE, plus an identifier-based sweep that fails on empty labels, on German labels identical to English (except an allow-list of brand terms: MacExplorer, iCloud, AirDrop, Spotlight), and on missing tooltips. The existing `scripts/l10n-check.swift` should extend its catalog check to accessibility strings.
- **Design:** Labels are sentence case ("Go back", „Zurück“).
- **Feasibility:** full
- **Priority:** P0

#### MAC-G084 — Help and documentation in both languages
- **Windows:** "Get help with File Explorer" opens the online help in the display language.
- **Shortcut:** ⌘? (Help menu search)
- **Mac:** The documentation sources live in `docs/en/` and `docs/de/` (Markdown) and are built into the app as either an Apple Help Book (`CFBundleHelpBookFolder` per `.lproj`, indexed with `hiutil -Caf`; **verify** that Help Viewer still ships and works on macOS 26) or local HTML opened in the default browser for `Bundle.main.preferredLocalizations.first`. The Help menu search can include documentation topics through `NSApp.registerUserInterfaceItemSearchHandler(_:)` (`NSUserInterfaceItemSearching`), backed by a small localized index. Context help buttons (the "?" in Settings panes, Properties tabs and dialogs) open the matching anchor. The repository README stays English (coding-project rule). The end-user documentation exists in both languages.
- **Design:** The same page structure in both languages. Screenshots are taken per language by the UI test suite.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G085 — DMG window text
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** A DMG cannot localize its window at mount time: the background image is static, and the volume name is not localized. So the background (`scripts/dmg-background.swift`) carries bilingual text: "Drag MacExplorer to Applications" and „MacExplorer in den Ordner „Programme“ ziehen“. Apple's German UI names the folder „Programme“, confirmed by the German display name returned for `/Applications` in MAC-G030. Optional files: "Read Me.rtf" / „Lies mich.rtf“ (install, Full Disk Access, and the uninstall reference). No licence agreement (SLA resources in UDIF are deprecated and not needed).
- **Design:** Arrow graphic from the app icon to the Applications alias, with the text above it in both languages.
- **Feasibility:** full
- **Priority:** P1

#### MAC-G086 — Language selection behaviour (system list, per-app override, English fallback)
- **Windows:** Explorer follows the Windows display language, and there is no per-app language for Explorer.
- **Shortcut:** none
- **Mac:** Standard bundle localization; no custom language logic. **Verified locally** with a probe bundle localized in en and de (`CFBundleDevelopmentRegion = en`):
  - Languages `(fr-FR)` → UI English, `Locale.current` = `en_FR`.
  - `(fr-FR, de-DE)` → UI **German** (`de_FR`). The fallback to English applies only when **no** language in the user's list is supported. Document this, because the requirement "fallback is always English" holds only in that sense, as in every Mac app.
  - `(it-IT)` → English (`en_IT`).
  - `(de-DE)` with region US → German (`de_US`).
  Per-app override: System Settings ▸ General ▸ Language & Region ▸ Applications ▸ + (Apple guide). A running app may need to be quit and reopened. The override is stored as `AppleLanguages` in the app's own defaults domain (**verify**; tests simulate it with `defaults write <bundle id> AppleLanguages -array de` and with the `-AppleLanguages` launch argument). MacExplorer shows no in-app language picker. Settings ▸ General shows the current language with a button "Change in System Settings…" that deep-links to Language & Region.
- **Design:** Follows Mac conventions, and the documentation explains the fallback rule.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G087 — Locale formats for dates, numbers and byte sizes
- **Windows:** Explorer uses the Windows region format, and sizes use 1024-based "KB/MB" with the regional decimal separator.
- **Shortcut:** none
- **Mac:** `Locale.current` combines the **app's UI language with the user's region**, as MAC-G086 shows. **Verified locally:** 1,500,000 bytes formatted with `.byteCount(style: .file)` give "1,5 MB" for `de_DE` and `en_DE`, and "1.5 MB" for `en_US` and `de_US` (the number format follows the region). `fr_FR` gives "1,5 Mo" (Foundation localizes units itself), but inside MacExplorer a French user sees `en_FR`, so "1,5 MB" with English units. Dates: `de_DE` "1.1.2026, 1:00"; `en_DE` abbreviated "1. Jan 2026". Numbers: `de_DE` "1.234.567,891". Always use `FormatStyle` or formatters with `Locale.autoupdatingCurrent`, never hard-coded patterns, and listen to `NSLocale.currentLocaleDidChangeNotification` to re-render. The Windows 1024-based size style is decided in the views area. Whichever style it picks goes through `ByteCountFormatStyle` (`.binary` vs `.file`), so separators stay localized.
- **Design:** No custom formats. Column widths accommodate the longest localized date.
- **Feasibility:** full
- **Priority:** P0

#### MAC-G088 — Localisation test suite (pseudo-localization, length, fallback, override)
- **Windows:** Not applicable.
- **Shortcut:** none
- **Mac:** **Verified locally** with the probe bundle:
  - `-NSDoubleLocalizedStrings YES` doubles every string ("Hallo Hallo").
  - `-NSAccentuateLocalizedStrings YES` adds diacritics.
  - `-NSSurroundLocalizedStrings YES` wraps strings as `[# … #]`, which shows clipping.
  - `-NSShowNonLocalizedStrings YES` upper-cases missing keys ("MISSING.KEY").
  - Both `NSLocalizedString` and `String(localized:)` honour these.
  Test matrix in the UI-test target (launch arguments per run):
  1. `-AppleLanguages (en)` and `(de)`: screenshot every main window, the Settings panes and the main dialogs. Assert no text is truncated (compare each `NSTextField`'s `intrinsicContentSize` with its frame through a test hook).
  2. `(de)` with `-NSShowNonLocalizedStrings YES`: scan the accessibility tree for all-caps dotted keys.
  3. `(de)` with `-NSDoubleLocalizedStrings YES`: no clipped buttons or menus, and the toolbar overflows gracefully.
  4. `-NSForceRightToLeftWritingDirection YES -AppleTextDirection YES`: layout sanity only (no RTL language ships).
  5. `(fr)` → English UI. `(fr, de)` → German UI (MAC-G086).
  6. Per-app override: `defaults write <bundle id> AppleLanguages -array de`, launch, check German, then delete the key.
  7. Unit tests for formats with fixed locales (MAC-G087).
  8. Catalog check (`scripts/l10n-check.swift`): every key in `Localizable`, `InfoPlist`, `ServicesMenu` and `AppShortcuts` has a translated German value, the same format specifiers and plural variants, and no stale keys.
  9. `Bundle.main.localizedInfoDictionary` test (MAC-G080).
  The same matrix runs in CI via `xcodebuild test -testLanguage de -testRegion DE` (**verify** the flag names for macOS test plans).
- **Design:** Test plan configurations "English", "German", "German double length", "Pseudo accented" and "Fallback French".
- **Feasibility:** full
- **Priority:** P0

---

### 9. Services-based Finder habits in context menus (MAC-GAP-9)

#### MAC-G090 — "Folder Actions Setup…" on folders and folder backgrounds
- **Windows:** Not applicable (Windows has no folder actions; the closest tools are Task Scheduler and scripts that watch folders).
- **Shortcut:** none
- **Mac:** Folder Actions run through the system dispatcher `/System/Library/CoreServices/FolderActionsDispatcher.app`, independently of Finder, so MacExplorer only needs the entry point **(verified locally:** the dispatcher, `Folder Actions Setup.app` at `/System/Library/CoreServices/Applications/` and `FolderActionsKit.framework` exist). The Setup app registers a service with title "Folder Actions Setup", message `openFilesFromPasteboard` and send type `NSFilenamesPboardType`. Its German menu title is „Ordneraktionen konfigurieren …“ (from its `de.lproj/ServicesMenu.strings`, verified). Invoke it with `NSPerformService("Folder Actions Setup", pboard)`, where `pboard` is a private `NSPasteboard(name:)` holding the folder as `NSFilenamesPboardType` (property list of paths) and `public.file-url`. The service name is the English default title (**verify** that `NSPerformService` also accepts the localized title).
- **Design:** In CMD-272 (folder) and CMD-273 (background) under "More Options ▸": "Folder Actions Setup…" / „Ordneraktionen konfigurieren …“. The critic rated it P3; it is kept optional.
- **Feasibility:** full
- **Priority:** P2

#### MAC-G091 — "New Terminal at Folder" and "New Terminal Tab at Folder"
- **Windows:** "Open in Terminal" is built into the Windows 11 context menu (DEV-128 already covers MacExplorer's own version).
- **Shortcut:** none by default (users can assign one in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services).
- **Mac:** Terminal's services **(verified locally in Terminal's Info.plist)**: "New Terminal at Folder" and "New Terminal Tab at Folder" (the tab variant passes `NSUserData = "New Tab"`), both with message `newTerminalAtFolder`, `NSSendFileTypes = [public.directory, com.apple.resolvable]`, `NSSendTypes = [public.plain-text]` and `NSRequiredContext = {NSTextContent: FilePath}`. The German titles are „Neues Terminal beim Ordner“ and „Neuer Terminal-Tab beim Ordner“. Whether these services are enabled is a user setting (System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services ▸ Files and Folders). Its storage (`pbs` → `NSServicesStatus`) is private and was absent on the dev machine, and the default state is to be **verified**. Therefore: (1) MacExplorer's own "Open in Terminal" (DEV-128) stays the top-level item. (2) The Terminal services appear automatically in the context menu's Services section (MAC-G092) exactly when the user has them enabled, so no private state is read.
- **Design:** Mac users who rely on these services find them where Finder shows them (context menu ▸ Services, or the bottom of the menu).
- **Feasibility:** full
- **Priority:** P2

#### MAC-G092 — AppKit Services section in file-view context menus
- **Windows:** Shell extensions add verbs to Explorer's classic menu ("Show more options").
- **Shortcut:** none
- **Mac:** AppKit adds applicable services to context menus when the view is a valid requestor. Implement `validRequestor(forSendType:returnType:)` on the file views and the navigation outline (return self for `.fileURL`, `NSPasteboard.PasteboardType("NSFilenamesPboardType")` and `.string`), and `writeSelection(to:types:)`, which writes the selected URLs (for background menus, the current folder URL). Keep `NSMenu.allowsContextMenuPlugIns = true` (the default). AppKit then lists the enabled services (Folder Actions Setup, Terminal services, Automator Quick Actions, third-party services), in the positions defined by CMD-272/CMD-273 ("Quick Actions ▸" / "Services ▸"). Services that return data (`returnType`) are not needed for files. Test: with the Terminal service enabled in a test account, the folder context menu shows it and invoking it opens Terminal at that path.
- **Design:** The Services items sit at the end of the menu, above Properties, as in Finder.
- **Feasibility:** full
- **Priority:** P1

---

### Corrections to existing entries (found while verifying)

1. **DEV-191:** it says files passed to MacExplorer "are opened with their default app". Reveal requests from `NSWorkspace` arrive as `aevt/odoc` events carrying the **files** (MAC-G062, verified). If MacExplorer opens them, every "Show in Finder" click in other apps would launch the file instead of revealing it. The default must be "files → reveal in parent, folders → open".
2. **DEV-193:** the Apple Event is plain `aevt/odoc` (with the parameter `aapd = false`), not `misc/mvis`. `selectFile(nil, inFileViewerRootedAtPath:)` sends `aevt/rapp` without the path. A missing viewer app falls back to Finder, with a console message.
3. **CMD-364, and the "Toggle focused item" row in views.md:** ⌥Space collides with Finder's full-screen Quick Look (MAC-G005). The proposal is to split the key by preset.
4. **Tag queries (SRCH area):** use `NSPredicate(fromMetadataQueryString:)`. `NSPredicate(format:)` with `'*'` wildcards returned nothing (MAC-G020).
5. **`scripts/uninstall.sh`:** it lacks the folder-handler, `NSFileViewer`, login-item and helper reset steps (MAC-G076).
6. **Shortcut tables:** the menus area (`⌃⇧1…9`) and the tabs and views areas (`⌃⌘1…8`) disagree on the view-mode keys. Not a MAC-G item, but noticed while checking ⌃-digit conflicts for MAC-G024.

### Items to verify on live systems

- Finder: ⌥Space full-screen Quick Look on macOS 26; whether ↑/↓ collapse a multiple selection with Quick Look open; the panel following a tab switch; mixed-selection toggle of ⌃1–⌃7; the Recent Tags setting; multi-item Info tags field; when the iCloud trash warning appears.
- Quick Look: KVO on `currentPreviewItemIndex`; reading Trash items with FDA; the network sandbox of the HTML generator; VoiceOver reading remote content; the Markup sharing service; whether Space can be shown as a menu key equivalent.
- iCloud and File Provider: whether shared-item alerts are independent of Finder's setting; the lookup of provider strings through `Bundle.localizedString(forKey:value:table:)`; OneDrive and Windows dialog wording.
- Progress: Safari `.download`, AirDrop receiving and Finder copy publishers; Safari bundle `Info.plist` key names.
- Automation: `as alias list` coercion; Alfred's selection hotkey with MacExplorer; LaunchBar and BetterTouchTool settings; Spotlight ⌘↩, Dock stacks and `open -R` with `NSFileViewer`.
- Production: Sparkle and Gatekeeper with a self-signed app on macOS 26; helper re-approval after a plist change; `tccutil reset All` without admin; LaunchServices fallback after the handler app is deleted, and apps in the Trash; MetricKit and the Analytics sharing setting; the `CrashDiagnostic` replacement.
- Localisation: `ServicesMenu.xcstrings` compilation; `NSPerformService` with localized names; Help Viewer on macOS 26; where the per-app language override is stored; the `xcodebuild -testLanguage` flags.
- Sidebar import: decoding FavoriteServers and RecentServers entries; the `LSSharedFileListInsertItemURL` write on macOS 26/27 (test account only).

### Sources

Web:
- Apple Support — Tag files and folders on Mac: https://support.apple.com/guide/mac-help/tag-files-and-folders-mchlp15236/mac
- Apple Support — View and edit files with Quick Look on Mac: https://support.apple.com/guide/mac-help/view-and-edit-files-with-quick-look-mh14119/mac
- Apple Support — Mac keyboard shortcuts: https://support.apple.com/en-us/102650
- Apple Support — Change the system language (per-app languages): https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac
- Apple Developer — MetricKit: https://developer.apple.com/documentation/metrickit
- Apple Developer — MXCrashDiagnostic: https://developer.apple.com/documentation/metrickit/mxcrashdiagnostic
- Apple Developer — Localizing and varying text with a string catalog: https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog
- Apple Developer — Preparing your app's text for translation: https://developer.apple.com/documentation/xcode/preparing-your-apps-text-for-translation
- Apple Developer — Testing localizations when running your app: https://developer.apple.com/documentation/xcode/testing-localizations-when-running-your-app
- Sparkle documentation: https://sparkle-project.org/documentation/
- Chromium — download_status_updater_mac.mm: https://raw.githubusercontent.com/chromium/chromium/main/chrome/browser/download/download_status_updater_mac.mm
- Alfred Help — File Search: https://www.alfredapp.com/help/features/file-search/
- Alfred Help — File Actions: https://www.alfredapp.com/help/features/actions/
- Keyboard Maestro Wiki — FinderInsertionLocation token: https://wiki.keyboardmaestro.com/token/FinderInsertionLocation
- Raycast changelog: https://www.raycast.com/changelog
- ForkLift manual (default file viewer): https://binarynights.com/manual
- Microsoft Support — Restore deleted files or folders in OneDrive: https://support.microsoft.com/en-us/office/restore-deleted-files-or-folders-in-onedrive-949ada80-0026-4db3-a953-c99083e6a84f

Local (macOS 27.0 build 26A428, Xcode 26.6 SDK):
- SDK headers: QuickLookUI `QLPreviewPanel.h` and `QLPreviewItem.h`; Foundation `NSProgress.h`, `NSURL.h` and `NSFileManager.h`; SharedFileList `LSSharedFileList.h`; MetricKit headers; OSLog `Store.h`.
- `/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.sdef` (AppleScript codes) and the Finder `LocalizableMerged.strings` and `ServicesMenu.strings` (EN/DE); strings from the Finder binary.
- `/System/Library/PrivateFrameworks/FinderKit.framework/Versions/A/Resources/LocalizableMerged.loctable` (EN/DE delete and iCloud strings).
- `/System/Library/PrivateFrameworks/CloudDocs.framework/PlugIns/com.apple.CloudDocs.iCloudDriveFileProvider.appex` (Info.plist `NSFileProviderUserInteractions`, `InfoPlist-visionos.loctable`).
- OneDrive and Google Drive File Provider extension `Info.plist` files (user-interaction rules).
- Terminal and Folder Actions Setup `Info.plist` (`NSServices`) and `de.lproj/ServicesMenu.strings`.
- `defaults read com.apple.finder` (`FavoriteTagNames`) and `com.apple.symbolichotkeys` (Mission Control keys), `sfltool`, `pluginkit`, `mdfind`.
- Probe programs (scratchpad): QLPreviewPanel toolbar dump, LSSharedFileList reader, NSFileViewer and Apple Event capture, NSProgress publish and subscribe, tag xattr and Spotlight value lists, localization and formatting bundle.
