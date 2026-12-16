# Research gaps: Accessibility (A11Y-G)

This file closes the accessibility gaps that the completeness critic found in the MacExplorer feature inventory (A11Y-GAP-1 to A11Y-GAP-10). Until now, accessibility was spread over NAV-160 (navigation controls), TAB-076 (tab strip), PANE-167 (panes and dialogs), VIEW-140/141 (ghosted items) and a few design notes. This document turns it into one specification that PLAN.md and CHECK.md can use directly. It covers VoiceOver semantics for every main surface, a fixed announcement grammar and verbosity model, live announcements, keyboard-only operation (with a matrix of every mouse-only interaction), Voice Control and Switch Control, text scaling, contrast and colour, motion and scrolling, pointer and modifier handling, media accessibility, and acceptance tests. Each entry records the Windows behaviour (Narrator / UI Automation, Windows accessibility settings), the proposed Mac shortcut, the concrete macOS implementation (AppKit NSAccessibility, the Accessibility framework, MediaAccessibility, AVKit, XCUIAutomation), Mac design notes, feasibility and priority. The target is macOS 26+, Swift 6, AppKit + SwiftUI, non-sandboxed. The development machine runs macOS 27.0 with Xcode 26.6 and the macOS 26.5 SDK, and several API facts below were checked directly against those SDK headers.

Conventions:
- Mac shortcut symbols: ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, VO = the VoiceOver modifier (⌃⌥ or Caps Lock).
- **(verify)** / **(unverified)** marks a detail from memory that could not be confirmed with a source in this session. The implementation must test it before relying on it.
- "SDK header" means the file in `MacOSX26.5.sdk` that I read in this session. Those facts count as verified.
- Cross-references use the IDs of the other research files (NAV, TAB, VIEW, PANE, OPS, CMD, SRCH, …). This file defines only the accessibility part of a feature. The owning feature keeps its visual and behavioural definition.
- German strings are proposals for the String Catalog, following Windows German wording ("Elemente", "ausgewählt"), and are to be reviewed.

---

## Summary index

| ID | Feature | Feasibility | Priority |
|---|---|---|---|
| A11Y-G001 | Accessibility element model and shared item descriptor | full | P0 |
| A11Y-G002 | Item announcement grammar (name, states, kind, properties) | full | P0 |
| A11Y-G003 | Item verbosity levels and "more content" | partial | P1 |
| A11Y-G004 | Details view: table/outline semantics, column headers, sort direction | full | P0 |
| A11Y-G005 | Icon, List, Tiles, Content, Gallery layouts: list/grid semantics with position | full | P0 |
| A11Y-G006 | Group headers as headings with collapsed state | full | P1 |
| A11Y-G007 | Navigation pane tree semantics | full | P0 |
| A11Y-G008 | Item custom actions (Open, Quick Look, Rename, Copy, Cut, Move to Trash, Show menu) | full | P0 |
| A11Y-G009 | VoiceOver custom rotors (Headings, Selected Items, Cut Items, Tabs) | full | P1 |
| A11Y-G010 | Home page sections | full | P1 |
| A11Y-G011 | Toolbar, command bar, address bar, search and status bar semantics | full | P0 |
| A11Y-G012 | Progress window rows | full | P0 |
| A11Y-G013 | "Replace or Skip Files" dialog | full | P0 |
| A11Y-G014 | "File Conflicts" and folder-merge dialogs | full | P1 |
| A11Y-G015 | Properties dialog tabs and fields | full | P1 |
| A11Y-G016 | Preview pane and Details pane | partial | P1 |
| A11Y-G017 | Quick Look panel integration | full | P1 |
| A11Y-G018 | Empty, loading, error and permission states | full | P1 |
| A11Y-G019 | Localised and speakable accessibility strings | full | P0 |
| A11Y-G020 | Announcement service (priority, throttling, coalescing) | full | P0 |
| A11Y-G021 | File operation announcements | full | P0 |
| A11Y-G022 | Folder content change announcements | full | P1 |
| A11Y-G023 | Search progress and result announcements | full | P1 |
| A11Y-G024 | Selection count announcements | full | P1 |
| A11Y-G025 | Type-ahead feedback | full | P2 |
| A11Y-G026 | Rename commit and error announcements | full | P0 |
| A11Y-G027 | Clipboard state announcements | full | P0 |
| A11Y-G028 | Navigation, tab and view-change announcements | full | P1 |
| A11Y-G029 | Focus notifications, frames and hit testing for Zoom, Hover Text and FKA | full | P0 |
| A11Y-G040 | Keyboard alternative matrix for mouse-only interactions | full | P0 |
| A11Y-G041 | Keyboard selection instead of rubber band | full | P0 |
| A11Y-G042 | Keyboard move, copy and alias instead of drag and drop | full | P0 |
| A11Y-G043 | Move Left/Right commands for tabs, pinned items and columns | full | P1 |
| A11Y-G044 | Column width by keyboard (Choose Details width field) | full | P1 |
| A11Y-G045 | Context menu and drop-menu keyboard alternatives | full | P0 |
| A11Y-G046 | Hover-only affordances on keyboard focus | full | P1 |
| A11Y-G047 | Full Keyboard Access and Tab order | full | P0 |
| A11Y-G048 | Visible focus rings on custom views | full | P0 |
| A11Y-G049 | No keyboard traps (web, PDF, text and media previews) | full | P0 |
| A11Y-G050 | Shortcut conflicts with assistive technologies | full | P1 |
| A11Y-G060 | Label-in-name for every actionable element | full | P0 |
| A11Y-G061 | Item names for "Click <file name>" | full | P0 |
| A11Y-G062 | Voice Control drag and drop | partial | P2 |
| A11Y-G063 | Switch Control, Accessibility Keyboard and Dwell | full | P1 |
| A11Y-G064 | Non-timed alternative to spring-loading | full | P1 |
| A11Y-G065 | Timed-interaction inventory (slow-click rename, type-ahead, tooltips, auto-closing popovers) | full | P1 |
| A11Y-G066 | Minimum target sizes | full | P1 |
| A11Y-G080 | System Text Size (per-app) investigation | partial | P1 |
| A11Y-G081 | App-wide text size setting | full | P1 |
| A11Y-G082 | Honour the system "Sidebar icon size" | full | P1 |
| A11Y-G083 | Scalable layout metrics without clipping (largest size, German) | full | P1 |
| A11Y-G090 | Contrast themes mapped to Increase Contrast | full | P1 |
| A11Y-G091 | Reduce Transparency, Liquid Glass, Show Borders, Reduce Highlighting Effects | full | P1 |
| A11Y-G092 | Differentiate Without Colour inventory | full | P1 |
| A11Y-G093 | Minimum contrast for secondary text and ghosted items (measured) | full | P1 |
| A11Y-G094 | Invert Colours and colour filters for thumbnails and previews | partial | P2 |
| A11Y-G100 | Animation inventory with Reduce Motion fallbacks | full | P1 |
| A11Y-G101 | Animated images, video autoplay and flashing lights | full | P2 |
| A11Y-G102 | Scroll bar preferences in custom scrolling surfaces | full | P1 |
| A11Y-G103 | Overlay scrollers must not cover the last row or column | full | P1 |
| A11Y-G110 | Pointer size scaling for drag images, badges and custom cursors | partial | P2 |
| A11Y-G111 | Modifier-dependent drags at drop time and Sticky Keys | full | P1 |
| A11Y-G112 | Slow Keys, Mouse Keys and timing-sensitive input | full | P1 |
| A11Y-G113 | Single-button and trackpad alternatives (right-drag, middle-click) | full | P1 |
| A11Y-G120 | Captions, subtitles and audio descriptions in previews | full | P1 |
| A11Y-G121 | Visual equivalents for error beeps (and Flash Screen) | full | P1 |
| A11Y-G122 | Image descriptions in previews | partial | P2 |
| A11Y-G130 | Automated accessibility audits per window state | full | P0 |
| A11Y-G131 | Accessibility Inspector audit runs | full | P1 |
| A11Y-G132 | Scripted VoiceOver walkthroughs (English and German) | full | P0 |
| A11Y-G133 | Keyboard-only smoke test | full | P0 |
| A11Y-G134 | Voice Control and Switch Control smoke tests | full | P1 |
| A11Y-G135 | Display-settings test matrix | full | P1 |
| A11Y-G136 | Accessibility unit and UI tests in CI | full | P0 |
| A11Y-G140 | Settings > Accessibility page | full | P1 |
| A11Y-G141 | Accessibility chapter in the help and documentation | full | P1 |

---

### VoiceOver semantics (A11Y-GAP-1)

#### A11Y-G001 · Accessibility element model and shared item descriptor
- **id:** A11Y-G001
- **name:** One accessibility model for every surface that shows file items
- **windows:** File Explorer exposes its surfaces through UI Automation. The item view ("Items View") is a list of ListItems in icon layouts and a DataGrid/Table with column headers in Details. The navigation pane is a Tree of TreeItems with ExpandCollapse. Group headers are Group elements with ExpandCollapse. Items report name, position (PositionInSet/SizeOfSet, spoken as "3 of 20") and selection state. Narrator reads these values **(unverified in detail; Microsoft's Narrator guide documents the verbosity model, not Explorer's tree)**.
- **shortcut:** n/a
- **mac:**
  - A single `AXItemDescriptor` value type, built from the same `FileItem` model the views render, produces `label`, `inputLabels`, `value`, `help`, `roleDescription`, `customContent` and `customActions`. Every surface (Details, icon layouts, Home, Gallery, search results, nav pane, File Conflicts rows, Properties header, preview-pane title) uses it, so wording stays consistent and one unit-test suite covers it (A11Y-G136).
  - Native controls first: `NSTableView`/`NSOutlineView` for Details and the nav pane, `NSCollectionView` for icon layouts. They bring their own roles, selection and row notifications. Only custom-drawn parts (tab strip, breadcrumb, capacity bars, Gallery scrubber, Home cards, drop labels) get `NSAccessibilityElement` subclasses or `NSView` overrides of the `NSAccessibilityProtocol` getters.
  - Virtual elements (items drawn without a view, cells in a custom-drawn grid) are `NSAccessibilityElement` objects with `accessibilityParent` set, `accessibilityFrameInParentSpace` kept up to date, and stable identity across reloads (cached by `FileID`, which is inode plus volume UUID). A new object on every reload makes VoiceOver lose its place.
  - `accessibilityIdentifier` scheme for UI tests (not localised): `fileList`, `fileList.item.<fileID>`, `navPane.node.<path-hash>`, `breadcrumb.segment.<index>`, `tabStrip.tab.<tabID>`, `progress.row.<opID>`, `conflict.choice.replace|skip|compare`, `properties.tab.general|sharing|security|details|versions`.
  - SwiftUI surfaces (Settings, Home cards, Properties) use `.accessibilityElement(children:)`, `.accessibilityLabel`, `.accessibilityValue`, `.accessibilityAction(named:)`, `.accessibilityInputLabels` (macOS 11+, confirmed in Apple docs) and `.accessibilityAddTraits(.isHeader)`.
- **design:** The accessibility tree follows the visual reading order: tab strip, toolbar, address bar, search, nav pane, content, preview/details pane, status bar. Group decorative containers away (`isAccessibilityElement = false` on pure layout views), so VoiceOver never says "group, group, group".
- **feasibility:** full
- **priority:** P0

#### A11Y-G002 · Item announcement grammar
- **id:** A11Y-G002
- **name:** Fixed format for what is spoken for a file or folder item
- **windows:** Narrator reads the item name first, then (at the default verbosity level 3, "All control details") control details such as the other visible properties, the position and "selected". Narrator has five verbosity levels, cycled with Narrator + V (Microsoft Narrator guide, chapter 4). The exact Explorer order is **(unverified)**.
- **shortcut:** n/a
- **mac:** The descriptor composes the parts in this fixed order, joined with a localised list separator (", "):
  1. **Name**: the displayed name. If extensions are hidden (VIEW setting), append the extension only when the setting "Speak file extensions" is on (A11Y-G140; default **on**, because the displayed name alone hides whether "report" is a .pdf or a .docx).
  2. **States**, only those that are set, always in this order: `cut` ("ausgeschnitten"), `hidden` ("versteckt"), `locked` ("geschützt"), `alias` or `shortcut` following the terminology mode (PANE-168) ("Alias"/"Verknüpfung"), plus `broken` ("Ziel fehlt") for an alias or symlink whose target is missing, `package` for bundles shown as files. States come straight after the name because they change what an action will do. For example, ⌘V moves a `cut` item.
  3. **Kind**: the localised kind (`URLResourceValues.localizedTypeDescription`), e.g. "PDF document", "Folder".
  4. **Properties**, by verbosity (A11Y-G003): size (files: `Measurement<UnitInformationStorage>` formatted with `.wide` units, e.g. "2.1 megabytes", because "MB" can be spoken inconsistently; folders: "12 items" when known), date ("modified yesterday at 14:03", from the view's primary date column, formatted with the full date style, not the compact column form), tags ("tags: Red, Work"), sync status ("online only", "available on this Mac", "always keep on this Mac", "syncing, 45 percent", "sync error").
  5. **Position**, only in layouts where VoiceOver does not already speak it (A11Y-G005): "12 of 340".
  - **Selected** is not part of the label. It is exposed via `isAccessibilitySelected` / the table's selected rows, so VoiceOver says it once, natively. A test asserts that "selected" is spoken exactly once (A11Y-G132).
  - `accessibilityRoleDescription` stays the system default ("row", "cell", "image"). Kind names such as "folder" go into the label, not the role description, so Voice Control and the rotor still see standard roles.
  - `accessibilityHelp` holds the action hint: "Press Return to open. Press Space for Quick Look." or, with the Finder Return preference, "Press Return to rename." (OPS-083).
- **design:** One example per locale for the documentation and tests:
  - EN: "Quarterly Report.pdf, cut, PDF document, 2.1 megabytes, modified yesterday at 14:03, tags: Red"
  - DE: "Quarterly Report.pdf, ausgeschnitten, PDF-Dokument, 2,1 Megabyte, geändert gestern um 14:03, Tags: Rot"
- **feasibility:** full
- **priority:** P0

#### A11Y-G003 · Item verbosity levels and "more content"
- **id:** A11Y-G003
- **name:** How much item detail VoiceOver hears, and where the rest lives
- **windows:** Narrator verbosity levels 1 "Text only", 2 "Some control details", 3 "All control details" (default), 4 "Some text details", 5 "All text details" (Microsoft Narrator guide, chapter 4). Explorer does not have its own verbosity setting.
- **shortcut:** n/a (VoiceOver's own verbosity: VO-V, VoiceOver Utility > Verbosity)
- **mac:**
  - App setting "Item descriptions" in Settings > Accessibility (A11Y-G140): **Brief** = name + states; **Standard** (default) = name + states + kind; **Full** = name + states + kind + size + date + tags + sync status.
  - In Details view, every visible column is its own cell element, so VoiceOver reads the columns natively. There the setting only controls what the Name cell label adds (states always; kind only if the Type column is hidden).
  - The rest of the properties go into `accessibilityCustomContent` (`AXCustomContent(label:value:)`, `importance = .default`; `.high` for sync errors), via the `AXCustomContentProvider` protocol (SDK header AXCustomContent.h: macOS 11+; `accessibilityCustomContentBlock` macOS 14+ for lazy loading). **(verify)** that VoiceOver on macOS reads AXCustomContent from AppKit elements. If it does not, put the remaining properties into `accessibilityHelp`, which VoiceOver speaks after a pause or with VO-⇧-H.
  - The setting is independent of VoiceOver's own verbosity, which still applies on top.
- **design:** The Standard default keeps arrowing through 340 items fast. Users who want Windows-like detail choose Full.
- **feasibility:** partial (AXCustomContent consumption by VoiceOver on macOS is unverified)
- **priority:** P1

#### A11Y-G004 · Details view: table/outline semantics, column headers, sort direction
- **id:** A11Y-G004
- **name:** Details layout as an accessible table with headers and sort state
- **windows:** Details view is a grid with column headers (Name, Date modified, Type, Size, …). Narrator reads the header name with the cell value. The sort column shows an arrow. Whether UIA exposes the sort direction is **(unverified)**.
- **shortcut:** n/a (column header interactions: A11Y-G043/G044; sort via View > Sort By, VIEW-041)
- **mac:**
  - `NSTableView` (or `NSOutlineView` when inline expansion is on) gives role `AXTable`/`AXOutline`, rows `AXRow` (subrole `AXTableRow`/`AXOutlineRow`), `AXColumn`s and a header with `accessibilityColumnHeaderUIElements`. `accessibilityRowCount`/`accessibilityColumnCount` and `isAccessibilityOrderedByRow` exist in `NSAccessibilityProtocol` (confirmed in Apple docs).
  - Each cell is a view (`NSTableCellView`) whose `textField` carries the formatted value. The Name cell label follows A11Y-G002 (name + states). Other cells: the value as displayed, with spoken-friendly expansions (A11Y-G019), e.g. Size "2.1 megabytes".
  - **Sort direction:** set `accessibilitySortDirection` (`.ascending`/`.descending`/`.unknown`; property exists in `NSAccessibilityProtocol`) on the sorted column's header element, and give the header a label "Name, sorted ascending" / "Name, aufsteigend sortiert" as a fallback. The header elements of `NSTableHeaderView` are AppKit-private, so either subclass `NSTableHeaderCell` and override its accessibility getters, or expose our own header elements through `accessibilityColumnHeaderUIElements` **(verify which one VoiceOver reads on macOS 26)**. On a sort change, post `.valueChanged` on the header and announce "Sorted by Size, descending" (A11Y-G028).
  - Column header actions: `accessibilityPerformPress` sorts (as a click does), and `accessibilityPerformShowMenu` opens the header menu (Size Column to Fit, column list, More…, VIEW-021).
  - Group rows (`tableView(_:isGroupRow:)`) are headings (A11Y-G006).
- **design:** Do not replace the table with a custom-drawn list. Native tables get VoiceOver's table navigation (VO-arrows by cell, interact with table) for free.
- **feasibility:** full
- **priority:** P0

#### A11Y-G005 · Icon, List, Tiles, Content and Gallery layouts: list/grid semantics with position
- **id:** A11Y-G005
- **name:** Non-Details layouts as accessible lists or grids that report position
- **windows:** In icon layouts, items are ListItems. Narrator speaks position ("12 of 340") from PositionInSet/SizeOfSet and "selected" **(unverified)**.
- **shortcut:** arrows, ⇧-arrows, ⌥-arrows, ⌥Space (VIEW-184 to VIEW-186)
- **mac:**
  - `NSCollectionView` container: role `AXList` with subrole `AXCollectionList` (`NSAccessibilityCollectionListSubrole`, macOS 10.13, SDK header). When grouped, each section is an `AXList` with subrole `AXSectionList` (`NSAccessibilitySectionListSubrole`), whose first child is the heading (A11Y-G006).
  - Items: `accessibilityRole = .cell` for grids, or `.group` with the label from A11Y-G002 and `isAccessibilityElement = true`, so the icon and label subviews are not read separately. `accessibilityIndex` (index in display order), `isAccessibilitySelected`, `accessibilityPerformPress` = Open, `accessibilityPerformShowMenu` = context menu.
  - Grid geometry for Large/Medium/Small icons and Gallery: the container reports `accessibilityRowCount`/`accessibilityColumnCount` (items per row from the layout), and each item reports `accessibilityRowIndexRange`/`accessibilityColumnIndexRange`, so VO table navigation works up and down **(verify that VoiceOver uses these on an AXList; fallback: role `.grid`, `NSAccessibilityGridRole`, macOS 10.5)**.
  - Position: if VoiceOver on macOS 26/27 does not speak "12 of 340" for collection-list children **(verify)**, append it to the label (A11Y-G002 part 5). Always put "340 items" in the container's `accessibilityValue`, e.g. "Downloads, 340 items, 3 selected".
  - Virtualisation (VIEW-205): `accessibilityChildren` returns every item element (cheap cached descriptors), not only the visible ones, so VO can reach item 340 without scrolling. `accessibilityVisibleChildren` returns only the on-screen ones. When VO moves to an off-screen item, scroll it into view (`scrollToItems(at:scrollPosition:)`). The `NSAccessibilityScrollToVisibleAction` (macOS 26.0, SDK header) is handled the same way.
  - Gallery: items labelled "Photo, IMG_4211.HEIC, taken 3 March 2026 at 10:14, 4032 × 3024"; month headers are headings; the scrubber is an `AXSlider` whose value is the month ("March 2026"), adjustable with VO-arrows (`accessibilityPerformIncrement`/`Decrement`).
- **design:** The same item descriptor as Details, so switching layout (⇧⌘1…8) does not change what users hear.
- **feasibility:** full
- **priority:** P0

#### A11Y-G006 · Group headers as headings with collapsed state
- **id:** A11Y-G006
- **name:** Group headers (VIEW-051/052) exposed as collapsible headings
- **windows:** Group headers ("Today", "Last week", "Folders", …) are UIA groups with an expand/collapse state. Left/Right on a focused header collapses or expands it (VIEW-052). Narrator announces "collapsed"/"expanded" **(unverified)**.
- **shortcut:** ←/→ on the focused header; View > Collapse All Groups / Expand All Groups; ⌥-click chevron = all (VIEW-052)
- **mac:**
  - macOS 26 added `NSAccessibilityHeadingRole` and `NSAccessibilityHeadingLevelAttribute` (both `API_AVAILABLE(macos(26.0))`, SDK header NSAccessibilityConstants.h), which matches our deployment target. Header element: role `.heading`, heading level 2 (Home section titles are level 1 when both appear), label "Last week", value "12 items, collapsed" / "12 Elemente, reduziert".
  - Expanded state: `isAccessibilityExpanded`. Press action = toggle. Custom actions "Collapse Group"/"Expand Group", "Collapse All Groups", "Expand All Groups".
  - Post `.rowCollapsed`/`.rowExpanded` (Details, `NSAccessibilityRowCollapsedNotification`) or `.layoutChanged` with `.uiElements` = [header] (collection views) after toggling.
  - The disclosure chevron is not a separate element (the header carries the state), so VoiceOver does not visit a "disclosure triangle" and then the header.
  - Rotor: all headers appear in the Headings rotor (A11Y-G009).
- **design:** Headings let VoiceOver users jump from group to group (VO-⌘-H in web content; in our app through the rotor), which is the Mac equivalent of skimming groups visually.
- **feasibility:** full
- **priority:** P1

#### A11Y-G007 · Navigation pane tree semantics
- **id:** A11Y-G007
- **name:** Navigation pane as an accessible outline with levels and disclosure
- **windows:** The navigation pane is a UIA Tree. TreeItems carry the level, expand/collapse state and position ("Documents, collapsed, level 2, 3 of 8") **(unverified wording)**. Left collapses or goes to the parent, Right expands or goes to the first child. Ctrl+Shift+E expands to the current folder (NAV).
- **shortcut:** ←/→/↑/↓, Home/End, ⌥→ expand all (Mac outline convention), ⇧⌘E Expand to Current Folder (NAV mapping)
- **mac:**
  - `NSOutlineView` (source-list style) gives `AXOutline`, rows with `accessibilityDisclosureLevel`, `isAccessibilityExpanded`, `accessibilityDisclosedRows`/`accessibilityDisclosedByRow`, and the disclosure triangle as `AXDisclosureTriangle`. Keep this native behaviour. Do not flatten the tree.
  - Section headers ("Quick Access", "This Mac", "Network", "Home", "Gallery"): group rows that are headings (A11Y-G006) with level 1.
  - Row label = display name ("Downloads"), value = states: "pinned" ("angeheftet"), "ejectable", "offline", "current folder" (the node synced to the content view, NAV sync). The eject button is its own `.button` element labelled "Eject USB Stick" / "„USB Stick“ auswerfen" (A11Y-G060).
  - Custom actions per node: Open, Open in New Tab, Open in New Window, Pin/Unpin, Move Up/Move Down (pinned items, A11Y-G043), Eject (volumes), Show context menu.
  - Children loaded lazily: when a row expands, post `.rowExpanded`, and after children arrive, `.rowCountChanged` so VO can read the new count.
  - Drive capacity in the tree (optional bar): the value reads "114 gigabytes free of 494 gigabytes".
- **design:** PANE-019 fading chevrons: triangles are always exposed to accessibility, even while visually faded, and become visible on keyboard focus (A11Y-G046).
- **feasibility:** full
- **priority:** P0

#### A11Y-G008 · Item custom actions
- **id:** A11Y-G008
- **name:** Actions rotor on every item: Open, Quick Look, Rename, Copy, Cut, Move to Trash, Show context menu
- **windows:** Narrator users open the context menu with Shift+F10 or the Menu key and invoke items through UIA Invoke. There is no per-item action list.
- **shortcut:** VoiceOver: VO-⌘-Space (Actions menu), VO-⇧-M (Show menu); FKA: Tab-H shows commands (Apple FKA guide)
- **mac:**
  - Standard actions: `accessibilityPerformPress` = Open (the same as double-click / Return in Windows mode), `accessibilityPerformShowMenu` = the item's context menu, positioned at the item (`NSMenu.popUp(positioning:at:in:)`), with the item selected first, following the right-click rule (VIEW-192).
  - `accessibilityCustomActions` (`NSAccessibilityCustomAction(name:handler:)`, macOS 10.13, Apple docs), in this order: **Open**, **Quick Look** ("Übersicht"), **Open in New Tab** (folders), **Rename** ("Umbenennen"), **Copy** ("Kopieren"), **Cut** ("Ausschneiden"), **Paste Into Folder** (folders, when the clipboard has files), **Copy as Path**, **Move to Trash** ("In den Papierkorb legen"), **Show in Enclosing Folder** (search results, Home, Recents), **Properties** ("Eigenschaften"/"Informationen", by terminology mode), **Show Context Menu**.
  - "Show Context Menu" duplicates AXShowMenu on purpose. VoiceOver shows AXShowMenu in the Actions menu as its own entry **(verify)**. If it does and the entry appears twice, drop the custom one.
  - Each handler runs the same command object as the menu item (`CommandRouter.perform(.cut, on: [item])`), acting on **that item**, not on the current selection. Exception: when the item is part of a multi-selection, it acts on the whole selection and says so in the action name: "Cut 3 Items" ("3 Elemente ausschneiden"), just as a right-click inside the selection keeps it (VIEW-192).
  - Handlers return `false` when the action is not possible (e.g. Rename on a read-only volume), and the reason is announced (A11Y-G026).
  - Actions are rebuilt when state changes (e.g. "Unpin" instead of "Pin"). Names are localised String Catalog keys.
- **design:** The action names match the menu item titles word for word, so Voice Control users can say the same words (A11Y-G060).
- **feasibility:** full
- **priority:** P0

#### A11Y-G009 · VoiceOver custom rotors
- **id:** A11Y-G009
- **name:** Rotors for Headings, Selected Items, Cut Items and Tabs
- **windows:** Narrator's scan mode offers heading and landmark navigation for web-like content (H, D keys; Microsoft Narrator guide, chapter 3). Explorer has no custom rotor equivalent.
- **shortcut:** VO-U (rotor), then ←/→ to switch rotor, ↑/↓ to choose
- **mac:**
  - `NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate:)` on the window's content area. The rotor types include `heading`, `headingLevel1…6`, `list`, `table`, `landmark` and `custom` (Apple docs, RotorType). It returns Home section titles, group headers, Properties section titles and nav-pane section headers in reading order.
  - `NSAccessibilityCustomRotor(label: "Selected Items", itemSearchDelegate:)` ("Ausgewählte Elemente"): jumps between selected items, useful after ⌘A or a search.
  - `NSAccessibilityCustomRotor(label: "Cut Items", …)` ("Ausgeschnittene Elemente"): jumps between ghosted cut items, so users can check what ⌘V will move.
  - `NSAccessibilityCustomRotor(label: "Tabs", …)`: lists the open tabs by title; choosing one selects the tab.
  - `NSAccessibilityCustomRotorItemSearchDelegate.rotor(_:resultFor:)` handles `.next`/`.previous` from the `currentItem`. For items that are not realised (virtualised rows), use `NSAccessibilityElementLoading` to load them lazily (Apple docs).
  - Attach with `setAccessibilityCustomRotors(_:)` on the window content view.
- **design:** Custom rotor labels are localised. Keep the list short: four rotors besides the system ones.
- **feasibility:** full
- **priority:** P1

#### A11Y-G010 · Home page sections
- **id:** A11Y-G010
- **name:** Accessible Home (PANE-040): section headings, collapse, items, hover actions
- **windows:** Home has collapsible sections (Quick access, Favorites, Recent, Shared with you, Recommended) with a chevron. Items show hover actions such as a check box and "…" **(unverified detail)**. Keyboard users reach the sections with Tab and arrows.
- **shortcut:** ←/→ on a focused section heading collapses/expands (as for group headers)
- **mac:**
  - Each section title is a heading level 1 (A11Y-G006) with `isAccessibilityExpanded`, label "Recent", value "20 items, expanded". Toggling posts `.layoutChanged`.
  - Section contents: the Quick Access card grid is `AXList`/`AXCollectionList` of folder cards ("Downloads, folder, pinned"). Recent/Favorites/Shared are tables (`AXTable`) with the A11Y-G004 semantics. Columns: Name, Date modified/opened, Location, Activity.
  - Hover-only buttons on cards (Pin, Open file location, "…") become custom actions on the card element (Pin to Quick Access / Unpin, Open File Location, Remove from Recent, Show Context Menu). They are also visible on keyboard focus (A11Y-G046).
  - Empty sections read "No recent files" as static text inside the section, not as a missing section.
  - The Headings rotor lists all sections (A11Y-G009).
- **design:** SwiftUI implementation: `.accessibilityAddTraits(.isHeader)` plus `.accessibilityHeading(.h1)` on the titles. **(verify)** that SwiftUI maps these to `NSAccessibilityHeadingRole` on macOS 26. If it does not, wrap the titles in an `NSViewRepresentable` with the AppKit role.
- **feasibility:** full
- **priority:** P1

#### A11Y-G011 · Toolbar, command bar, address bar, search and status bar semantics
- **id:** A11Y-G011
- **name:** Consolidated semantics for window chrome (extends NAV-160, TAB-076)
- **windows:** Narrator reads the command bar buttons by name (New, Cut, Copy, Paste, Rename, Share, Delete, Sort, View, Filter, "See more"), the address bar ("Address: Documents"), the search box ("Search Documents") and the status bar ("12 items, 3 items selected 4.2 MB") **(unverified wording)**.
- **shortcut:** F6 region cycling (NAV-092), ⌘L address, ⌘F search
- **mac:**
  - Toolbar: standard `NSToolbarItem`s get `AXToolbar` children with labels from `NSToolbarItem.label`. Every icon-only item has a label and a `toolTip` that match (A11Y-G060). Menu-style items (Sort, View, New, "…") are `AXMenuButton` with the current choice in the value: "View, Details" / "Ansicht, Details".
  - Breadcrumb (NAV-160 has the base): the container is `.group` "Address" / "Adresse" with value = the full path ("Macintosh HD › Users › alex › Downloads"). Segments are `.button`s with label = segment name and `accessibilityHelp` "Path component 3 of 5". Chevrons are `.menuButton` "Subfolders of Users" / "Unterordner von Users". The overflow "«" button is labelled "Show hidden path components" / "Ausgeblendete Pfadelemente anzeigen". The edit field is `AXTextField` "Address" with an autocomplete list announced as `AXList` "Suggestions".
  - Search field: `NSSearchField` labelled "Search Downloads" / "Downloads durchsuchen" (the placeholder is the visible text). Scope and filter chips are `.checkBox`/`.radioButton` with state.
  - Status bar: a `.group` labelled "Status bar" / "Statusleiste" containing static texts ("340 items", "3 items selected, 4.2 MB") and the view switch buttons (PANE-103), as a `.radioGroup` "Layout" with radio buttons "Details" and "Large icons", value = selected. The status texts are not live regions (Windows does not announce them). Selection count announcements come from A11Y-G024.
  - The tab strip follows TAB-076.
- **design:** Keep toolbar labels short and identical to the Customize Toolbar palette names.
- **feasibility:** full
- **priority:** P0

#### A11Y-G012 · Progress window rows
- **id:** A11Y-G012
- **name:** Accessible file-operation progress (OPS-041/042)
- **windows:** The progress dialog title reads "3% complete". The compact view shows "Copying 12 items from Documents to Downloads", a progress bar, Pause, Cancel and "More details". "More details" shows speed, remaining time and items. Narrator reads the dialog when it opens and the progress bar value when focused **(unverified)**.
- **shortcut:** Esc = Cancel the focused operation (with confirmation for moves) **(design decision)**; Space on Pause
- **mac:**
  - Each operation row is a `.group` whose label is the operation sentence ("Copying 12 items from Documents to Downloads" / "12 Elemente werden von „Dokumente“ nach „Downloads“ kopiert").
  - Children: `NSProgressIndicator` (role `AXProgressIndicator`) with value 0–100 and `accessibilityValueDescription` "45 percent, about 2 minutes remaining, 34 megabytes per second"; buttons "Pause"/"Resume" and "Cancel" with `accessibilityHelp` naming the operation ("Cancel copying to Downloads"); a disclosure button "More details"/"Fewer details" with its expanded state; the current file as static text ("Now copying: IMG_4211.HEIC").
  - Throttle `.valueChanged` posts to at most one per second, and to 5-percent steps. VoiceOver reads updates only for the focused indicator, so no announcement is posted for progress ticks. Start, finish and failure are announced separately (A11Y-G021).
  - When the window opens, it does **not** take focus away from the file list (Windows keeps focus in Explorer too). Post `.windowCreated` and a medium-priority announcement "Copying 12 items to Downloads" (A11Y-G021). The window is reachable with ⌘` (Cycle Through Windows), Window menu > "File Operations" and F6.
  - Paused state: value "Paused, 45 percent". Errors inside a row (e.g. "Access denied") are an `AXStaticText` plus "Skip" / "Try Again" buttons in the row, announced at high priority.
- **design:** The progress window is a normal panel with a title ("File Operations" / "Dateivorgänge"), so the Window menu and VoiceOver's Window Chooser (VO-F2 twice) list it.
- **feasibility:** full
- **priority:** P0

#### A11Y-G013 · "Replace or Skip Files" dialog
- **id:** A11Y-G013
- **name:** Accessible conflict dialog (OPS-059)
- **windows:** Title "Replace or Skip Files". Text "Copying 3 items from Documents to Downloads" and "The destination already has a file named 'report.docx'". Three command links: "Replace the file in the destination", "Skip this file", "Compare info for both files". A "Do this for the next N conflicts" check box. Narrator reads the title and text when it opens **(unverified)**.
- **shortcut:** Return = the focused choice; Esc = Cancel the whole operation **(verify Windows)**; R/S/C letter keys **(design decision; Windows command links have no mnemonics — unverified)**
- **mac:**
  - Presented as a sheet on the progress window, or as a standalone dialog window (subrole `AXDialog`) when no progress window is visible. The title is the window title, so VoiceOver reads it on appearance. Post `.sheetCreated`/`.windowCreated`.
  - The explanatory text is an `AXStaticText` linked as the dialog's `accessibilityTitleUIElement`, so VoiceOver reads "Replace or Skip Files, The destination already has a file named report.docx".
  - The three choices are real `.button`s (not clickable text): label = the main text ("Replace the file in the destination"), `accessibilityHelp` = the secondary text with file names ("report.docx, 14 kilobytes, modified 3 March 2026 from Documents").
  - Initial focus is on "Replace the file in the destination" **(verify Windows default)**. Tab order: Replace → Skip → Compare → "Do this for the next 2 conflicts" check box → Cancel.
  - "Do this for all" check box label contains the count ("Do this for the next 2 conflicts" / "Für die nächsten 2 Konflikte übernehmen").
  - After a choice, the dialog closes and focus returns to the progress window row or the file list, and VO hears the next state (next conflict dialog or completion announcement).
- **design:** The whole dialog works with Return/Tab/Space only, and with Voice Control ("Click Skip this file").
- **feasibility:** full
- **priority:** P0

#### A11Y-G014 · "File Conflicts" and folder-merge dialogs
- **id:** A11Y-G014
- **name:** Accessible detailed conflict list (OPS-060) and "Confirm Folder Replace" (OPS-062)
- **windows:** "File Conflicts" dialog: "Which files do you want to keep?" with two columns of check boxes ("Files from Documents", "Files already in Downloads"), one row per file with thumbnail, date and size, a "Skip N files with the same date and size" check box, and Continue/Cancel. Explorer marks the newer date and the larger size in the text **(verify exact marking, e.g. "(newer)")**.
- **shortcut:** Space toggles the focused check box; ⌘A/⇧⌘A are not used here
- **mac:**
  - The list is an `NSTableView` with two check-box columns. Each check box has a full label, so it can be understood out of context: "Keep report.docx from Documents, 14 kilobytes, modified 3 March 2026, newer" / "report.docx aus „Dokumente“ behalten, 14 Kilobyte, geändert am 3. März 2026, neuer".
  - "Newer" and "larger" are words in the label, never only bold text or colour (A11Y-G092).
  - Column header check boxes "Files from Documents" / "Files already in Downloads" select all. Their value is mixed (`NSControl.StateValue.mixed`) when partially checked, and VoiceOver speaks "mixed".
  - A live summary text under the list ("3 of 12 files will be replaced, 2 skipped") is updated on each toggle and exposed as a static text. The toggles do not announce it (VO already speaks the check-box state). The summary is read when focus reaches Continue.
  - Continue is disabled until every row has at least one check. The disabled reason is in `accessibilityHelp` ("Choose at least one version of each file").
  - Folder merge confirmation: a standard alert (`NSAlert`), which is accessible out of the box, with text "This destination already contains a folder named 'Photos'. If any files have the same names, you'll be asked if you want to replace those files." **(verify Windows wording)**.
- **design:** Thumbnails in the rows are decorative (`isAccessibilityElement = false`).
- **feasibility:** full
- **priority:** P1

#### A11Y-G015 · Properties dialog tabs and fields
- **id:** A11Y-G015
- **name:** Accessible Properties window (PANE-107 onwards)
- **windows:** Property sheets are tab controls (General, Sharing, Security, Details, Previous Versions, Customize). Labels and values are paired, and Alt mnemonics work. The usage pie chart has text next to it. Narrator reads "Type of file: PDF Document" **(unverified)**.
- **shortcut:** ⌃Tab / ⌃⇧Tab switch tabs (Windows Ctrl+Tab); ⌘1…⌘9 select a tab directly **(design decision; Mac Settings-style)**; Return = OK, Esc = Cancel
- **mac:**
  - `NSTabView` (or SwiftUI `TabView`) gives `AXTabGroup` with `AXRadioButton` tabs, labels "General", "Sharing", "Security", "Details", "Previous Versions" / "Allgemein", "Freigabe", "Sicherheit", "Details", "Vorgängerversionen".
  - Every value has its visible label as `accessibilityTitleUIElement` (AppKit) or `.accessibilityLabeledPair(role:id:in:)` (SwiftUI), so VO reads "Size: 2.1 megabytes (2,210,441 bytes)".
  - Read-only values are selectable static text (users can copy them with VO), and editable ones are text fields with labels.
  - Usage chart (drive/folder General tab): `.image` with label "Used 114 gigabytes of 494 gigabytes, 23 percent" (PANE-167).
  - Attribute check boxes (Read-only, Hidden, Locked) with mixed state for multi-selection.
  - The Details tab table (property / value) is an `AXTable` with two columns, and editable cells are text fields.
  - Apply/OK/Cancel: standard buttons. After Apply, announce "Changes applied" / "Änderungen übernommen" (low priority).
  - The window title is "report.pdf Properties" / "Eigenschaften von report.pdf", so the Window Chooser can tell several open Properties windows apart.
- **design:** Section titles inside tabs (e.g. "Attributes", "Advanced") are headings (A11Y-G009).
- **feasibility:** full
- **priority:** P1

#### A11Y-G016 · Preview pane and Details pane
- **id:** A11Y-G016
- **name:** Accessible preview pane (PANE-081 to PANE-087) and Details pane (PANE-069 onwards)
- **windows:** Alt+P toggles the preview pane and Alt+Shift+P the details pane. Narrator announces the details-pane file name (improved in build 23471, PANE-167). Preview handlers are separate controls: text previews are readable, images less so **(unverified)**.
- **shortcut:** Win Alt+P → Mac ⇧⌘P (PANE-081), Win Alt+Shift+P → Mac ⌥⌘I (PANE-069); F6 reaches the pane
- **mac:**
  - The pane is a `.group` labelled "Preview: report.pdf" / "Vorschau: report.pdf". The label updates on selection change (`.titleChanged`). The item change is not announced (VO already reads the newly focused item in the list); the pane is read when the user moves into it.
  - Content by type:
    - PDF (`PDFView`, accessible through PDFKit);
    - text and code (read-only, selectable `NSTextView`, fully readable, VO text navigation works);
    - images (`.image` element labelled with the file name plus the image description if available, A11Y-G122, and the dimensions "4032 × 3024 pixels");
    - media (`AVPlayerView` with accessible transport controls and captions, A11Y-G120);
    - web/HTML (`WKWebView`, accessible web area);
    - Quick Look based (`QLPreviewView`, **(verify)** its accessibility tree for Office/iWork files; fallback: expose the extracted text via a hidden `AXTextArea`).
  - "No preview available." / "Keine Vorschau verfügbar." and "The file is too large to preview" are static texts, not empty space.
  - The details pane uses the Properties pairing rules (A11Y-G015). The editable rating is an `AXSlider` ("Rating, 3 stars", adjustable), and the tags field is a token field with each tag as an element.
- **design:** The preview never steals focus when the selection changes (Windows behaviour). Keyboard focus enters it only with F6/Tab.
- **feasibility:** partial (QLPreviewView accessibility for third-party generators is not under our control)
- **priority:** P1

#### A11Y-G017 · Quick Look panel integration
- **id:** A11Y-G017
- **name:** Accessible Quick Look (Space) and return of focus
- **windows:** No direct equivalent (the preview pane, or Space-to-preview via PowerToys Peek, a separate app).
- **shortcut:** Space / ⌘Y opens and closes; ←/→ or ↑/↓ move through the selection; ⌥Space full screen
- **mac:**
  - `QLPreviewPanel` is a system panel with its own accessibility. Our job: data source `previewItemTitle` = display name (so VO reads "report.pdf" and not the URL), `previewItemURL` set, and the current index kept in sync with the list selection.
  - On open, VoiceOver focus moves to the panel (system behaviour, **verify** on macOS 26/27). On close (`endPreviewPanelControl`), make the file list first responder again and post `.focusedUIElementChanged` for the item that was previewed, so VO and Zoom land on it (A11Y-G029).
  - Moving through items with arrows while Quick Look is open changes our selection. Post `.selectedChildrenChanged` so VO speaks the new item when focus returns.
  - Reduce Motion: the zoom-from-icon animation (`previewPanel(_:sourceFrameOnScreenFor:)` / transition image) is skipped by returning `.zero` so the panel fades (A11Y-G100).
- **design:** Quick Look remains the Mac-native large preview. Its accessibility is Apple's. We only make the hand-off clean.
- **feasibility:** full
- **priority:** P1

#### A11Y-G018 · Empty, loading, error and permission states
- **id:** A11Y-G018
- **name:** Accessible view states (VIEW-200 to VIEW-206)
- **windows:** "This folder is empty.", "Working on it...", "No items match your search.", access-denied dialogs ("You don't currently have permission to access this folder.") **(wording partly from VIEW area)**.
- **shortcut:** n/a
- **mac:**
  - The empty-state text is an `AXStaticText` child of the list container (not a sibling overlay the list does not contain), and the container's value is "Empty folder" / "Leerer Ordner". When a navigation ends in an empty folder, the navigation announcement says so ("Downloads, empty folder", A11Y-G028).
  - Loading: the container has an `AXBusyIndicator` child ("Loading…" / "Wird geladen…") while enumerating. If loading takes longer than 1 s, announce once (low) "Loading Downloads", and when it finishes announce the count.
  - Permission errors (TCC or POSIX): a static text plus a button "Open Privacy & Security Settings" (Full Disk Access) or "Try Again". The button is focused automatically, and the error is announced at high priority.
- **design:** Never leave VoiceOver in an empty container with nothing to read.
- **feasibility:** full
- **priority:** P1

#### A11Y-G019 · Localised and speakable accessibility strings
- **id:** A11Y-G019
- **name:** Every accessibility string localised (EN/DE) and written for speech
- **windows:** Narrator reads localised UI strings. Units are spoken as displayed.
- **shortcut:** n/a
- **mac:**
  - All labels, values, help texts, custom action names, rotor names and announcements are String Catalog keys (`accessibility.item.state.cut`, `accessibility.announce.copy.finished`, …) with English (fallback) and German. Plurals use the catalog's plural variations ("1 item"/"12 items", "1 Element"/"12 Elemente").
  - Speakable forms: sizes with wide units ("2.1 megabytes"), dates with the full style ("3 March 2026 at 10:14"), no "…" (VoiceOver may say "ellipsis"), no symbols such as "›" in labels (the breadcrumb value uses a localised "›" only in the visible text; the AX value uses ", " or "in"), and no emoji.
  - Mixed-language file names: set `NSAccessibilityLanguageAttribute` (macOS 26.0, SDK header) only where we know the language (e.g. localised system folder names). Leave file names untagged.
  - The UI test suite runs the audits in both languages (A11Y-G130), and a lint test fails if an accessibility key is missing a German translation.
- **design:** German strings are longer: check that labels are not truncated visually (A11Y-G083). Spoken strings may be longer than visible ones.
- **feasibility:** full
- **priority:** P0

### Announcements and live regions (A11Y-GAP-2)

#### A11Y-G020 · Announcement service
- **id:** A11Y-G020
- **name:** Central queue for VoiceOver announcements with priority, throttling and coalescing
- **windows:** Modern Explorer surfaces raise UIA notification events (`UiaRaiseNotificationEvent`) with a processing hint (ImportantAll, MostRecent, …), which Narrator speaks without moving focus. Which Explorer events use it is **(unverified)**. WCAG 4.1.3 "Status Messages" (AA) requires status messages to reach assistive technology without receiving focus (W3C WCAG 2.2).
- **shortcut:** n/a
- **mac:**
  - API: `NSAccessibility.post(element: NSApp, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])`. The SDK header (NSAccessibilityConstants.h) says the notification "should be posted for the application element", that the priority key "is required" for it, and that VoiceOver uses the priority to decide whether to speak immediately or after current speech. The levels are `low = 10`, `medium = 50`, `high = 90`. The Swift alternative is `AccessibilityNotification.Announcement(AttributedString)` from the Accessibility framework (macOS 14+, Swift interface), with the priority in the attribute `accessibilitySpeechAnnouncementPriority` (`.low`, `.default`, `.high`).
  - `AnnouncementCenter` (a `@MainActor` singleton) accepts `Announcement(category:, key:, text:, priority:)`:
    - **Coalescing:** a pending announcement with the same `category + key` (e.g. `folderChanges/<tabID>`, `selection/<tabID>`, `operation/<opID>`) is replaced, so the latest one wins.
    - **Throttling:** at most one announcement per 0.5 s overall. Low-priority items older than 3 s are dropped. High priority bypasses the gap and cancels pending low items.
    - **Scope:** only events of the key window's active tab, plus global events (operations, clipboard). Background tabs and other windows stay quiet.
    - **Suppression:** no announcement for a change the user just caused and that VoiceOver already speaks. Moving the selection with an arrow key makes VO read the new item, so there is no "1 item selected".
    - **Gate:** the service is active while `NSWorkspace.shared.isVoiceOverEnabled` is true (KVO-observable, SDK header), or when the setting "Post announcements for other screen readers" is on (A11Y-G140). Posting is cheap, but the gate keeps the event log clean.
  - Every announcement is also written to a debug log (`Logger(subsystem:category: "accessibility")`), which UI tests read to check that the right text was posted (A11Y-G136).
- **design:** Announcements are short, start with the verb or result, and never repeat what the focused element says.
- **feasibility:** full
- **priority:** P0

#### A11Y-G021 · File operation announcements
- **id:** A11Y-G021
- **name:** Start, finish and failure of copy/move/delete/compress/extract
- **windows:** The progress dialog appears after a short delay for long operations. Narrator reads the dialog when it opens. There is no spoken completion message for fast operations **(unverified)**.
- **shortcut:** n/a
- **mac:** Through A11Y-G020, category `operation`, key = operation ID:
  - **Start** (low): only when the operation still runs after 1 s (the same threshold at which the progress UI appears). "Copying 12 items to Downloads" / "12 Elemente werden nach „Downloads“ kopiert".
  - **Finish** (medium): "Copied 12 items to Downloads" / "12 Elemente nach „Downloads“ kopiert"; "Moved 3 items to Documents" / "3 Elemente nach „Dokumente“ verschoben"; "Moved 1 item to the Trash" / "1 Element in den Papierkorb gelegt"; "Deleted 2 items permanently" / "2 Elemente endgültig gelöscht"; "Compressed 5 items into Archive.zip" / "5 Elemente in „Archive.zip“ komprimiert"; "Extracted Archive.zip" / "„Archive.zip“ extrahiert". Fast operations (< 1 s) get only the finish announcement.
  - **Partial** (medium): "Copied 10 of 12 items to Downloads. 2 items were skipped." / "10 von 12 Elementen nach „Downloads“ kopiert. 2 Elemente wurden übersprungen."
  - **Failure** (high): "Copy failed: There is not enough space on USB Stick." / "Kopieren fehlgeschlagen: Auf „USB Stick“ ist nicht genug Speicherplatz frei." The error dialog opens at the same time and takes focus. The announcement covers the case where the dialog is behind another window.
  - **Cancelled** (medium): "Copy cancelled" / "Kopieren abgebrochen".
  - **Undo/Redo** (medium): "Undo Move of 3 items" / "Verschieben von 3 Elementen widerrufen" (the OPS-108 action names).
  - Progress milestones are not announced, to avoid noise (VoiceOver reads the focused progress bar, A11Y-G012). The setting "Announce progress every 25 percent" (default off) enables them.
- **design:** Destination names are the display names (localised folder names, e.g. "Schreibtisch"), never POSIX paths.
- **feasibility:** full
- **priority:** P0

#### A11Y-G022 · Folder content change announcements
- **id:** A11Y-G022
- **name:** Coalesced announcements when items appear or disappear in the current folder
- **windows:** Explorer refreshes automatically (VIEW-204). Narrator does not announce external changes **(unverified)**.
- **shortcut:** n/a
- **mac:**
  - Source: the FSEvents / `DispatchSource` refresh pipeline (VIEW-204) emits diffs (inserted, removed, renamed, modified) per tab.
  - Only external changes are announced, not ones caused by our own operation in this tab. Those are covered by A11Y-G021/G026.
  - A 2 s coalescing window, category `folderChanges`, key = tab ID, low priority. One item: "report.pdf added" / "„report.pdf“ hinzugefügt"; "report.pdf removed" / "„report.pdf“ entfernt". Several: "3 items added, 1 removed" / "3 Elemente hinzugefügt, 1 entfernt". Downloads finishing: "IMG_4211.HEIC finished downloading" **(design proposal, detected by the `.download` extension disappearing / quarantine xattr)**.
  - When the VoiceOver cursor is on an item that was removed, move focus to the next item (or the previous one if it was last), post `.focusedUIElementChanged`, and include "Focus moved to <name>" in the announcement.
  - Post `.rowCountChanged` (tables) or `.layoutChanged` with `.uiElements` (collections) after the diff is applied.
  - Setting "Announce folder changes" (default on) in Settings > Accessibility.
- **design:** Busy folders (e.g. a build output folder) stay tolerable: at most one announcement every 2 s, and after five consecutive windows with changes the service pauses for 30 s and says "Folder is changing frequently. Announcements paused." / "Ordner ändert sich häufig. Ansagen pausiert."
- **feasibility:** full
- **priority:** P1

#### A11Y-G023 · Search progress and result announcements
- **id:** A11Y-G023
- **name:** Spoken search status (SRCH area)
- **windows:** While searching, the address bar shows a green progress animation and the view fills progressively. At the end it shows "No items match your search." if nothing was found. Narrator announcement of the result count is **(unverified)**.
- **shortcut:** ⌘F / ⌘E focus search (SRCH mapping)
- **mac:**
  - On the first query change after typing pauses (the search debounce, about 300 ms): nothing is announced, because VO is echoing the typed characters.
  - When results start: low "Searching Documents" / "„Dokumente“ wird durchsucht" (only when the search is still running after 1 s).
  - When results settle (the `NSMetadataQuery` `didFinishGathering`, or the last batch of our own walker): medium "23 results" / "23 Ergebnisse"; "No items match your search." / "Keine Suchergebnisse." (the VIEW-201 string).
  - While live-updating (`NSMetadataQueryDidUpdate`): coalesced like A11Y-G022, "2 more results".
  - The search field's `accessibilityValue` holds the query. The result list container's value is "23 results".
  - Search suggestions / history dropdown: `AXList` "Suggestions", with arrows moving the selection and VO reading each suggestion.
- **design:** The result count comes after the search, not while each character is typed.
- **feasibility:** full
- **priority:** P1

#### A11Y-G024 · Selection count announcements
- **id:** A11Y-G024
- **name:** Debounced "N items selected" for bulk selection changes
- **windows:** The status bar shows "3 items selected 4.2 MB" (VIEW-194). Narrator reads it only when the user moves to the status bar **(unverified)**.
- **shortcut:** ⌘A, ⌥⌘A (Select None), Invert Selection, ⇧-arrows, ⌥Space
- **mac:**
  - Announced (category `selection`, key = tab ID, debounced 0.75 s after the last change, low priority) only for bulk changes: Select All, Select None, Invert Selection, ⇧-arrow/⇧-click range extension (after the debounce), rubber band, "Select files by type/date", selections restored after paste (OPS-011) or search.
  - Text: "12 items selected, 48.3 megabytes" / "12 Elemente ausgewählt, 48,3 Megabyte"; "All 340 items selected" / "Alle 340 Elemente ausgewählt"; "Selection cleared" / "Auswahl aufgehoben".
  - Not announced for single-item focus moves (VO reads the item), nor for ⌥Space toggles (VO speaks "selected"/"deselected" for the focused item natively).
  - Post `.selectedRowsChanged` (tables) / `.selectedChildrenChanged` (collections) on every change (AppKit does it for native selection; custom anchor logic must post it too).
- **design:** Same numbers and wording as the status bar (VIEW-194), so users hear what sighted users see.
- **feasibility:** full
- **priority:** P1

#### A11Y-G025 · Type-ahead feedback
- **id:** A11Y-G025
- **name:** Spoken result of type-to-select (VIEW-187, NAV-093)
- **windows:** Typing a prefix selects the first matching item. Narrator then reads the newly focused item. No match: nothing happens (whether Explorer beeps is **unverified**).
- **shortcut:** printable keys in the list
- **mac:**
  - Match: move focus and selection, and post `.focusedUIElementChanged` + `.selectedRowsChanged`. VoiceOver reads the item, so there is no extra announcement.
  - VoiceOver key echo: VoiceOver may speak typed characters ("Speak characters" setting). That is VoiceOver's choice. We do not suppress it.
  - No match: low-priority announcement "No item starts with 'xyz'" / "Kein Element beginnt mit „xyz“", no beep by default (the beep is optional and always paired with this text, A11Y-G121).
  - Timing: see A11Y-G112 for Slow Keys (a longer buffer timeout).
- **design:** No visual change is needed. Optionally show the typed prefix in the status bar ("Typing: rep…") for sighted keyboard users. That is the Mac Finder behaviour **(verify Finder shows nothing; then it is our extension)**.
- **feasibility:** full
- **priority:** P2

#### A11Y-G026 · Rename commit and error announcements
- **id:** A11Y-G026
- **name:** Spoken rename outcome (OPS-083 to OPS-092)
- **windows:** After rename, Narrator reads the renamed item. Invalid characters show a balloon ("A file name can't contain any of the following characters: \ / : * ? " < > |") and a beep (OPS-086). A name conflict asks via a dialog (OPS-089).
- **shortcut:** F2 / Return (Finder mode) starts; Return commits; Esc cancels; Tab commits and renames the next item (Windows) **(OPS mapping)**
- **mac:**
  - Start: the field editor becomes first responder, and VoiceOver reads "edit text, report.pdf". The base name (without extension) is selected (OPS-083), and VO reads the selection ("report selected").
  - Commit success (medium): "Renamed to report-final.pdf" / "Umbenannt in „report-final.pdf“". Focus stays on the renamed item, which moves to its new sort position. Post `.focusedUIElementChanged` so VO and Zoom follow it.
  - Invalid character: the OPS-086 popover text is also announced (high): "A file name can't contain the character ':'" / "Ein Dateiname darf das Zeichen „:“ nicht enthalten". The popover stays open until the next valid keystroke, not only 5 s (A11Y-G065).
  - Too long (OPS-057): "The name is too long." / "Der Name ist zu lang." (high).
  - Conflict: the dialog opens (standard sheet, read by VO).
  - Cancel (Esc): "Rename cancelled" / "Umbenennen abgebrochen" (low).
  - Changing the extension triggers the confirmation alert (standard `NSAlert`, accessible).
- **design:** Error text is identical in the popover, the announcement and the tooltip.
- **feasibility:** full
- **priority:** P0

#### A11Y-G027 · Clipboard state announcements
- **id:** A11Y-G027
- **name:** Spoken ⌘X/⌘C/⌘V state (the user's key requirement)
- **windows:** Ctrl+X ghosts the items (VIEW-141) and Ctrl+C gives no feedback. Narrator reads nothing for either **(unverified)**.
- **shortcut:** ⌘X, ⌘C, ⌘V, ⌥⌘V, ⌥⌘C (Copy as Path)
- **mac:** Category `clipboard`, medium priority:
  - ⌘X: "3 items cut" / "3 Elemente ausgeschnitten". One item: "report.pdf cut" / "„report.pdf“ ausgeschnitten".
  - ⌘C: "3 items copied" / "3 Elemente kopiert".
  - ⌥⌘C Copy as Path: "Path copied" / "Pfad kopiert" (for several: "3 paths copied").
  - ⌘V: no separate announcement. The operation announcement (A11Y-G021) says "Moved 3 items to Documents" or "Copied …".
  - A cut that is invalidated because the pasteboard changed elsewhere (VIEW-141 polling) is announced at low priority, but only if the app is active: "Cut cancelled. The clipboard changed." / "Ausschneiden aufgehoben. Die Zwischenablage wurde geändert."
  - ⌘V with nothing pasteable: "Nothing to paste" / "Nichts zum Einfügen" (low), plus the standard disabled menu item.
  - The cut state is also in each item's label (A11Y-G002) and in the Cut Items rotor (A11Y-G009).
- **design:** Visible feedback for everyone: the same text briefly in the status bar (2 s). Ghosting alone is colour/opacity-only (A11Y-G092).
- **feasibility:** full
- **priority:** P0

#### A11Y-G028 · Navigation, tab and view-change announcements
- **id:** A11Y-G028
- **name:** Consolidated announcements for navigation (NAV-160), tabs (TAB-076) and view changes
- **windows:** Narrator reads the new window/tab title and the focused item after navigation. It announces "New tab added" for tabs (TAB-076).
- **shortcut:** ⌘[ / ⌘] / ⌘↑, ⌘T, ⌘W, ⌃Tab, ⇧⌘1…8
- **mac:** Medium priority unless noted:
  - Navigation finished: "Downloads, 42 items" / "Downloads, 42 Elemente"; "Downloads, empty folder"; with a filter: "Downloads, 42 items, 5 shown" **(design)**. VoiceOver also reads the window title change, so the announcement is posted after focus lands in the list, and only the count is added if VO has already read the name **(verify, to avoid a double "Downloads")**.
  - Tabs: "New tab, Home" / "Neuer Tab, Start"; "Tab closed. Documents tab selected" / "Tab geschlossen. Tab „Dokumente“ ausgewählt"; "Tab moved to position 2 of 5" (A11Y-G043); "Tab moved to new window"; reopen closed tab: "Reopened Downloads".
  - Layout change (⇧⌘1…8): "Large icons view" / "Ansicht: Große Symbole".
  - Sort change: "Sorted by Size, descending" / "Nach Größe sortiert, absteigend".
  - Group change: "Grouped by Type" / "Nach Typ gruppiert"; "Groups collapsed".
  - Hidden files toggle: "Hidden items shown" / "Ausgeblendete Elemente werden angezeigt".
  - Pane toggles: "Preview pane shown" / "Vorschaufenster eingeblendet".
- **design:** These replace the ad-hoc notes in NAV-160 and TAB-076. Those entries should point here.
- **feasibility:** full
- **priority:** P1

#### A11Y-G029 · Focus notifications, frames and hit testing for Zoom, Hover Text and FKA
- **id:** A11Y-G029
- **name:** Custom-drawn views report focus, frames and hit tests so magnifiers and FKA follow them
- **windows:** Magnifier follows keyboard focus and the text cursor through UIA focus events. Narrator's cursor follows focus.
- **shortcut:** Zoom ⌥⌘8 (system, if enabled), Hover Text ⌘-hover (system)
- **mac:**
  - Whenever the logical focus moves inside a custom view (the focused item in a collection, the ⌥-arrow focus without selection from VIEW-186, a breadcrumb segment, a tab, a Home card), post `NSAccessibility.post(element: newFocusedElement, notification: .focusedUIElementChanged)` and return that element from the container's `accessibilityFocusedUIElement`. Zoom's "Follow keyboard focus" (System Settings > Accessibility > Zoom > Advanced) and FKA's focus highlight use the focused element's frame.
  - `accessibilityFrame` must be in screen coordinates and exact. For virtual elements use `NSAccessibility.screenRect(fromView:rect:)` or `accessibilityFrameInParentSpace`. Frames are updated on scroll, zoom (icon size) and window move. Wrong frames make Zoom jump to the wrong place.
  - `accessibilityHitTest(_:)` on custom-drawn containers returns the item element under the point. Hover Text (System Settings > Accessibility > Hover Text) reads the element under the pointer through this.
  - Text insertion: the rename editor and address field are standard `NSTextField`s, so Zoom follows the caret automatically. Honour `AXPrefersNonBlinkingTextInsertionIndicator` (Accessibility framework, macOS 15+, SDK header AXSettings.h) in any custom-drawn caret. We have none planned, but a custom breadcrumb editor would need it.
  - Selection and focus ring drawing (A11Y-G048) happens in the same run-loop turn as the notification, so the magnified view and the notification agree.
- **design:** Required for low-vision users who work at 4–8× zoom. Test with Zoom at 8× (A11Y-G135).
- **feasibility:** full
- **priority:** P0

---

### Keyboard-only operation (A11Y-GAP-3)

#### A11Y-G040 · Keyboard alternative matrix for mouse-only interactions
- **id:** A11Y-G040
- **name:** Every mouse-only Windows/Finder interaction has a documented keyboard path
- **windows:** Explorer is largely keyboard-operable (Shift+F10, F2, F6, Alt+P, Ctrl+Shift+N, Alt+Enter, Move to/Copy to). Gaps in Windows: no keyboard tab reordering (TAB-016), no keyboard column reordering except Choose Details, no right-drag equivalent. WCAG 2.1.1 "Keyboard" (Level A) requires all functionality to be operable through a keyboard without specific timings (W3C WCAG 2.2).
- **shortcut:** see the table
- **mac:** The matrix below goes verbatim into CHECK.md as the keyboard-only acceptance list (A11Y-G133). Each row: mouse interaction → keyboard path → where it lives.

| # | Mouse-only interaction (Windows / Finder) | Keyboard path in MacExplorer | Menu / location | Related |
|---|---|---|---|---|
| K1 | Rubber-band (marquee) selection | ⇧-arrows, ⇧Home/End, ⇧PgUp/PgDn (range); ⌥-arrows + ⌥Space (non-contiguous); ⌘A; ⌥⌘A Select None; Invert Selection | Edit menu | VIEW-183, VIEW-185, VIEW-186, A11Y-G041 |
| K2 | ⌘-click / Ctrl+click toggle | ⌥-arrows to move focus, ⌥Space to toggle | Edit menu (Select), help | VIEW-181, VIEW-186 |
| K3 | Drag to move (same volume) | ⌘X then ⌘V at the destination; or Edit > Move to… (folder chooser); or ⌘C then ⌥⌘V (Move Item Here) | Edit menu, context menu | OPS-002, OPS-004, OPS-017 |
| K4 | Drag to copy (⌥-drag / other volume) | ⌘C then ⌘V; or Edit > Copy to… | Edit menu, context menu | OPS-018 |
| K5 | ⌥⌘-drag to make alias / Alt-drag shortcut | ⌘C then Edit > Paste Shortcut; or File > Create Shortcut / Make Alias | Edit, File menus | OPS-009, OPS-101 |
| K6 | Right-drag menu (Copy Here / Move Here / Create Shortcuts Here) | The same three outcomes via Paste, Move Item Here, Paste Shortcut after ⌘C | Edit menu | OPS-025, A11Y-G045 |
| K7 | Drop onto breadcrumb segment, tab or nav-pane node | Move to… / Copy to… list open tabs, pinned folders and recent destinations as the first choices | Move to… / Copy to… submenus | OPS-027/028/029, A11Y-G042 |
| K8 | Drop onto an app (Dock / program file) | File > Open With > <app> | File menu, context menu | OPS-031 |
| K9 | Drop onto Trash / drive | ⌘⌫ Move to Trash; Move to… > <volume> | Edit/File menu | OPS-033 |
| K10 | Drag tab to reorder | Window > Move Tab Left / Move Tab Right | Window menu, tab context menu | TAB-016, A11Y-G043 |
| K11 | Tear tab out / merge windows | Window > Move Tab to New Window; Window > Merge All Windows | Window menu | TAB-017, TAB-018, TAB-081 |
| K12 | Drag pinned item in nav pane to reorder | Context menu Move Up / Move Down (and custom actions) | nav-pane context menu | PANE area, A11Y-G043 |
| K13 | Drag column header to reorder | Header menu Move Column Left / Right; Choose Details Move Up / Move Down | header context menu, View > Choose Details… | VIEW-022, VIEW-024, A11Y-G043 |
| K14 | Drag column divider to resize | Choose Details "Width of selected column"; Size Column to Fit; Size All Columns to Fit (⌘ keypad +, ⌥⌘0) | header menu, View menu | VIEW-025, VIEW-026, A11Y-G044 |
| K15 | Double-click column divider (fit) | Size Column to Fit (header menu, reached with the header focused + VO-⇧-M or ⇧F10) | header menu | VIEW-026 |
| K16 | Click column header to sort | View > Sort By > <column>, Ascending/Descending | View menu | VIEW-040, VIEW-041 |
| K17 | Hover ▾ filter on column header | View > Filter > <column>… opens the same filter popover, keyboard-operable | View menu | VIEW-060 to VIEW-065 |
| K18 | Click group chevron | ←/→ on the focused header; View > Collapse/Expand All Groups | View menu | VIEW-052, A11Y-G006 |
| K19 | Click breadcrumb chevron | Focus the breadcrumb (F6 / Tab), ←/→ between segments, ↓ or Space opens the chevron menu | address bar | NAV area, A11Y-G011 |
| K20 | Drag splitter (nav pane / preview pane width) | View > Pane Width > Narrower / Wider (⌃⌘[ / ⌃⌘] **(verify conflicts)**); VO: the splitter is an `AXSplitter` with increment/decrement | View menu | PANE-069, PANE-081 |
| K21 | Middle-click folder → new tab | File > Open in New Tab (context menu, custom action). ⌘↩ is Open in New Window (TAB-032), not new tab. Proposal: ⌥⌘↩ = Open in New Tab **(verify with the TAB area)** | File menu | TAB-027, TAB-028, TAB-032 |
| K22 | Middle-click tab → close | Focus the tab, ⌘W closes the active tab; the focused-but-inactive tab closes with ⌫ or the "Close Tab" custom action | tab strip | TAB-004, A11Y-G046 |
| K23 | Hover close "×" on tabs | Visible on keyboard focus; ⌘W; custom action | tab strip | A11Y-G046 |
| K24 | Hover actions on Home cards | Visible on focus; custom actions; context menu | Home | PANE-053, A11Y-G010 |
| K25 | Infotips on hover | Visible after keyboard focus rests (setting); the same data in the Details pane (⌥⌘I) and VO help | view | VIEW-170 to VIEW-172, A11Y-G046 |
| K26 | Slow-click on name to rename | F2 / Return (Finder mode) / File > Rename | File menu | OPS-083, A11Y-G065 |
| K27 | Spring-loaded folders while dragging | Not needed with ⌘X/⌘V. During a drag: Space springs immediately (Finder) | drag session | PANE-027, A11Y-G064 |
| K28 | Swipe back/forward (trackpad) | ⌘[ / ⌘], ⌘↑ | Go menu | NAV-101 |
| K29 | ⌥-click chevron = expand all | ⌥→ on a focused row (outline); View > Expand All Groups | outline / View menu | VIEW-052 |
| K30 | Gallery scrubber drag | Focus the scrubber, ↑/↓ by month, PgUp/PgDn by year **(design)**, Home/End | Gallery | PANE-057 |
| K31 | Resize thumbnails with the slider | ⌘+ / ⌘- (VIEW-011), View > Icon Size | View menu | VIEW-011 |
| K32 | Drag window edges / title bar | System (Window > Move & Resize on macOS 15+ **(verify)**; FKA; Accessibility Keyboard) | Window menu | system |
| K33 | Drag item into another app | Copy (⌘C) and paste in the other app (file URLs on the pasteboard) | Edit menu | OPS-034 |
| K34 | Drag files from another app into ours | Copy in the other app, ⌘V in MacExplorer (OPS-007 virtual contents) | Edit menu | OPS-035, OPS-007 |

- **design:** Every row is also in the help chapter's "Using MacExplorer without a mouse" page (A11Y-G141).
- **feasibility:** full
- **priority:** P0

#### A11Y-G041 · Keyboard selection instead of rubber band
- **id:** A11Y-G041
- **name:** Complete keyboard selection model in every layout
- **windows:** Shift+arrows extend from the anchor. Ctrl+arrows move focus only, and Ctrl+Space toggles (VIEW-185/186). There is no keyboard rubber band.
- **shortcut:** ⇧-arrows / ⇧Home / ⇧End / ⇧PgUp / ⇧PgDn, ⌥-arrows, ⌥Space, ⌘A, ⌥⌘A, Invert Selection (no default key; menu)
- **mac:**
  - Details (`NSTableView`): native range extension. Add the focus-without-selection model (VIEW-186) by drawing our own focus row and handling ⌥-arrows in `keyDown`. Post `.focusedUIElementChanged` for the focus row (A11Y-G029).
  - Collections: our anchor + focus model (VIEW-185). ⇧-arrow in a grid selects the reading-order range, as Windows does. For a rectangular block (what a rubber band gives), the optional ⌥⇧-arrows "extend as rectangle" **(design extension; P2)**.
  - VoiceOver path: VoiceOver selects the item under the VO cursor with VO-Space and adds to the selection with a modifier variant (for example VO-⌘-Space) **(verify exact keys on macOS 26/27)**. Whatever the keys, VoiceOver changes the selection through `setAccessibilitySelected(_:)` / `setAccessibilitySelectedChildren(_:)` (tables: `setAccessibilitySelectedRows(_:)`). Our views must implement and honour those setters, including for virtual elements.
- **design:** Document the ⌥ mapping clearly: Windows users expect Ctrl, which is taken by Mission Control on Mac.
- **feasibility:** full
- **priority:** P0

#### A11Y-G042 · Keyboard move, copy and alias instead of drag and drop
- **id:** A11Y-G042
- **name:** Move to… / Copy to… with fast destination choice
- **windows:** Windows 10 ribbon Home > Move to / Copy to show a list of recent and pinned locations plus "Choose location…" (OPS-017/018). The Windows 11 context menu hides them under "Show more options" **(OPS area)**.
- **shortcut:** Windows has none (ribbon access keys Alt, H, M / Alt, H, C). OPS-017 suggests ⌃⌥⌘M for Move to…. **Conflict:** while VoiceOver runs, every ⌃⌥⌘+key is a VO-⌘+key command (VoiceOver's "find next" family, e.g. VO-⌘-H next heading), so VoiceOver swallows it **(verify for M)**. Recommendation: no default key equivalent for Move to… / Copy to…, only the menu (rebindable in App Shortcuts). ⌥⇧⌘C is already Copy as Pathname (menus.md).
- **mac:**
  - Submenus "Move to" / "Copy to" list, in order: the folders of the other open tabs in this window (so "drag to another tab" has a keyboard twin), pinned Quick Access folders, the five most recent destinations, "Choose Location…" (an `NSOpenPanel` in folder mode, `canCreateDirectories = true`). All are standard menu items, so they are keyboard-, VoiceOver- and Voice Control-accessible.
  - After the operation, focus stays in the source view on the item after the moved ones (Windows keeps the view and selects nothing **(verify)**), and the announcement (A11Y-G021) names the destination.
  - Paste Shortcut / Make Alias: see OPS-009/101.
- **design:** The submenus make the drag-to-tab and drag-to-pinned-folder workflows equally fast by keyboard.
- **feasibility:** full
- **priority:** P0

#### A11Y-G043 · Move Left/Right commands for tabs, pinned items and columns
- **id:** A11Y-G043
- **name:** Keyboard reordering without drag
- **windows:** None for tabs (TAB-016) and pins (drag only). Columns: Choose Details has Move Up / Move Down (VIEW-022).
- **shortcut:** Tabs: **⌃⇧PgUp / ⌃⇧PgDn** ("Move Tab Left/Right", the Chrome/Edge convention on Windows; on Mac laptops fn+⌃⇧↑/↓) **(verify that fn+⌃↑ is not taken by Mission Control)**; pins and columns: no default shortcut (menu and custom actions only; rebindable through System Settings > Keyboard > App Shortcuts)
- **mac:**
  - Window menu: "Move Tab Left", "Move Tab Right" (disabled at the ends), also in the tab context menu and as custom actions on each tab (TAB-076). Announce "Tab moved to position 2 of 5" (A11Y-G028).
  - Nav pane pinned items: context menu "Move Up" / "Move Down" ("Nach oben" / "Nach unten") and custom actions; the new position is announced ("Downloads moved to position 3 of 8").
  - Columns: the header context menu gets "Move Column Left" / "Move Column Right" for the header the menu was opened on; Choose Details keeps Move Up / Move Down. `NSTableView.moveColumn(_:toColumn:)`; announce "Size column moved to position 3".
  - Reorders go through the same model methods as drag, so persistence (per-folder view memory VIEW-070, pins, tab order) is identical.
- **design:** This goes beyond Windows. It is needed for VoiceOver and Switch Control users, and costs little.
- **feasibility:** full
- **priority:** P1

#### A11Y-G044 · Column width by keyboard
- **id:** A11Y-G044
- **name:** Choose Details "Width of selected column" and fit commands
- **windows:** Choose Details has "Width of selected column (in pixels):" (Microsoft KB 310297, cited in views.md). Ctrl+Numpad Plus fits all columns (VIEW-026).
- **shortcut:** Size All Columns to Fit: ⌘ keypad + / ⌥⌘0 (VIEW-026)
- **mac:**
  - Choose Details dialog (VIEW-022): a numeric field "Width of selected column (in points):" / "Breite der ausgewählten Spalte (in Punkt):" with a stepper (`NSStepper`, 10-pt steps, ↑/↓ arrow keys), range 30…2000 pt, validated on commit.
  - Header menu: "Size Column to Fit", "Size All Columns to Fit".
  - VoiceOver: each `AXColumn` exposes its width. Setting it through accessibility is not supported by AppKit **(verify)**. The dialog is the supported path.
- **design:** "points" instead of "pixels", because Mac layouts use points (1 pt = 2 px on Retina). The help text explains it.
- **feasibility:** full
- **priority:** P1

#### A11Y-G045 · Context menu and drop-menu keyboard alternatives
- **id:** A11Y-G045
- **name:** Keyboard access to every context menu, and a replacement for the right-drag menu
- **windows:** Shift+F10 or the Menu key opens the context menu for the selection or the focused element (address bar, nav pane, header). The right-drag menu has no keyboard equivalent.
- **shortcut:** ⇧F10 (with standard function keys; fn+⇧F10 on laptops) (VIEW-192); VO-⇧-M (VoiceOver); ⌃↩ **(design alias, verify conflicts)**
- **mac:**
  - Every view with a context menu implements `accessibilityPerformShowMenu` and handles ⇧F10 in `keyDown` (or through a hidden menu item with that key equivalent): selection in the list, focused node in the nav pane, focused breadcrumb segment, focused tab, focused column header, focused group header, Home card, the view background when nothing is selected.
  - The menu opens at the focused element (not at the mouse pointer), via `NSMenu.popUp(positioning:at:in:)` at the element frame's bottom-left, and the first item is highlighted so arrows work at once.
  - Right-drag menu replacement: the Edit menu already offers every outcome (A11Y-G040 K6). The optional setting "Ask what to do when dropping" (A11Y-G111) shows the OPS-025 menu for every drop, which also helps users who cannot hold modifier keys.
- **design:** The ⇧F10 alias is a Windows habit. Mac users use ⌃-click, and VoiceOver users VO-⇧-M. All three work.
- **feasibility:** full
- **priority:** P0

#### A11Y-G046 · Hover-only affordances on keyboard focus
- **id:** A11Y-G046
- **name:** Anything that appears on hover also appears on keyboard focus
- **windows:** Nav-pane chevrons fade in on hover or focus (PANE-019). Tab close buttons appear on the selected tab and on hover. Home items show hover actions. Infotips appear on hover only. WCAG 1.4.13 "Content on Hover or Focus" (AA) requires such content to be dismissible, hoverable and persistent (W3C WCAG 2.2).
- **shortcut:** Esc dismisses an info tip
- **mac:** One helper, `HoverOrFocusState`, drives the visibility of these affordances from `mouseEntered/Exited` **or** first-responder / accessibility focus changes:
  - Nav-pane disclosure triangles (PANE-019): visible whenever the outline is first responder, not only on hover. The setting default is "Always" anyway.
  - Tab close "×": visible on the focused tab and on the active tab. When FKA or keyboard navigation is on (`NSApp.isFullKeyboardAccessEnabled`, SDK header NSApplication.h), all tabs show it.
  - Home card actions (Pin, Open file location, "…"): visible on the focused card.
  - Breadcrumb chevrons: always visible on the focused segment.
  - Column-header filter ▾ (VIEW-060): visible on the focused header.
  - Info tips (VIEW-170): setting "Show info tips for keyboard focus" (default on). The tip appears 1 s after focus rests on an item, disappears on Esc, focus change or typing, stays while the pointer is over it (hoverable), and never takes focus. It is `accessibilityElement = false` (VoiceOver users get the same data through A11Y-G003).
  - Hover highlight (VIEW-143) is decorative. The focus ring (A11Y-G048) is the keyboard counterpart.
- **design:** Keyboard users see what mouse users see, without needing to move the pointer.
- **feasibility:** full
- **priority:** P1

#### A11Y-G047 · Full Keyboard Access and Tab order
- **id:** A11Y-G047
- **name:** Tab order through every region with macOS Full Keyboard Access and Keyboard navigation
- **windows:** F6 cycles the main regions and Tab moves inside the command bar and toolbar (NAV-092).
- **shortcut:** Tab / ⇧Tab, F6 / ⇧F6; FKA commands (Apple FKA guide): Tab-H help, Tab-F find, ⌃Tab / ⌃⇧Tab move between items, fn-⌃-F2 menu bar, ⌃⌥⌘P pass-through
- **mac:**
  - Two system modes. **Keyboard navigation** (System Settings > Keyboard; `NSApp.isFullKeyboardAccessEnabled`) makes Tab visit all controls. **Full Keyboard Access** (System Settings > Accessibility > Motor > Keyboard, per Apple's guide) adds its own focus highlight (customisable colour, contrast and size) and command set.
  - Tab order (explicit `nextKeyView` chain, `window.autorecalculatesKeyViewLoop = false`, NAV-092): 1 tab strip (one stop; ←/→ between tabs; the "+" button is the next stop) → 2 toolbar (Back, Forward, Up, Refresh, then the command-bar items; each is a stop in keyboard-navigation mode, following the Mac convention) → 3 address bar (one stop; ←/→ between segments; ⌘L or Return edits) → 4 search field → 5 nav pane (one stop, arrows inside) → 6 content view (one stop, arrows inside) → 7 preview/details pane (the stops of its controls: player controls, PDF view, editable properties) → 8 status bar (layout buttons) → back to 1.
  - With keyboard navigation off (the macOS default), Tab visits only the text fields and lists: address edit field, search field, nav pane, content view. This is standard Mac behaviour and must keep working.
  - F6 / ⇧F6 jump between regions regardless of mode (NAV-092).
  - Dialogs (Properties, conflicts, Choose Details, Settings): Tab order follows the visual order. The default button reacts to Return and Cancel to Esc. There is no initial focus on a destructive button (e.g. "Delete Permanently" is never the default).
  - FKA's own highlight is drawn by the system around the focused element's `accessibilityFrame`. This requires correct frames (A11Y-G029) for custom elements.
- **design:** Test in three configurations: keyboard navigation off, on, and Full Keyboard Access on (A11Y-G133).
- **feasibility:** full
- **priority:** P0

#### A11Y-G048 · Visible focus rings on custom views
- **id:** A11Y-G048
- **name:** Focus indicators for every custom-drawn control
- **windows:** The Windows 11 focus visual is a two-tone rectangle around the focused item, drawn when the keyboard is used (VIEW-144). WCAG 2.4.7 "Focus Visible" (AA), 2.4.11 "Focus Not Obscured (Minimum)" (AA).
- **shortcut:** n/a
- **mac:**
  - Custom `NSView`s: `focusRingType = .exterior`, `drawFocusRingMask()` (the item shape, e.g. rounded rect of the icon+label), `focusRingMaskBounds`, and `noteFocusRingMaskChanged()` when the focused item or its frame changes (all in NSView.h, SDK header). The system then draws the standard, accent-coloured focus ring, which follows Increase Contrast.
  - Collection items (VIEW-144): the focused item gets the ring even when it is also selected. The Windows "focus without selection" (⌥-arrows) state is a ring without fill.
  - Breadcrumb segments, tabs, Home cards, capacity tiles, the Gallery scrubber, the status-bar layout buttons, header cells: all use the same mechanism.
  - Not obscured: when a focused item scrolls under the floating Liquid Glass toolbar or the status bar, scroll it fully into view (content insets from `NSScrollView.contentInsets` / the safe area, A11Y-G103).
  - Contrast: the system focus ring is `keyboardFocusIndicatorColor`, which measured 1.66:1 against white at its default 50 % alpha in light mode, and 4.01:1 in dark mode (A11Y-G093 measurement). With Increase Contrast the system draws it stronger **(verify)**. When Increase Contrast is on, we add a 2-pt `labelColor` outline for custom items as a second indicator.
- **design:** The ring appears only for keyboard focus, not after a mouse click (the Windows and Mac behaviour).
- **feasibility:** full
- **priority:** P0

#### A11Y-G049 · No keyboard traps
- **id:** A11Y-G049
- **name:** Focus can always leave previews, web views, text views and popovers
- **windows:** WCAG 2.1.2 "No Keyboard Trap" (A). Explorer's preview handlers can hold focus (e.g. inside an Office preview) and F6 gets out **(unverified)**.
- **shortcut:** F6 / ⇧F6, ⌃Tab (tabs), Esc (popovers), ⌃F6 **(avoid: system "move focus to floating window")**
- **mac:**
  - `WKWebView` (HTML preview) and `PDFView` consume Tab for their internal navigation. F6 and ⇧F6 are handled by the window (`performKeyEquivalent` / a menu item key equivalent) before the web view, so they always leave the pane. Verify for `WKWebView`, which handles keys in a separate process **(verify)**.
  - The text preview is a non-editable `NSTextView`. Make sure Tab is not inserted and moves to the next key view (`isFieldEditor = false`, `isEditable = false`; override `keyDown` for Tab/⇧Tab to call `window.selectNextKeyView`) **(verify default behaviour)**.
  - `QLPreviewView` in the pane: test Tab/⇧Tab and F6. If it traps focus, wrap it and intercept.
  - Popovers (filters, info tips, invalid-character popover): Esc closes them and focus returns to the control that opened them.
  - The address bar's autocomplete list: Esc closes it (first press), then Esc reverts the edit (second press) (NAV area).
  - Modal dialogs are traps by design and are left with Esc/Cancel.
- **design:** A UI test tabs through every pane state 30 times and asserts that focus visits the list again (A11Y-G133).
- **feasibility:** full
- **priority:** P0

#### A11Y-G050 · Shortcut conflicts with assistive technologies
- **id:** A11Y-G050
- **name:** Keep app shortcuts clear of VoiceOver, FKA, Zoom and other assistive shortcuts
- **windows:** Narrator uses Caps Lock or Insert as its modifier. WCAG 2.1.4 "Character Key Shortcuts" (A) requires that single-character shortcuts can be turned off or remapped, or are active only when the component has focus.
- **shortcut:** see the list
- **mac:**
  - Reserved by the system or assistive features: ⌘F5 / Touch ID triple-press (VoiceOver toggle); VO = ⌃⌥ (any ⌃⌥+key combination while VoiceOver runs); ⌥⌘F5 (Accessibility Shortcuts panel); ⌥⌘8, ⌥⌘=, ⌥⌘- (Zoom, if enabled); ⌃⌥⌘8 (Invert Colours, if enabled); ⌃⌥⌘P (FKA pass-through, Apple guide); ⌃F2 to ⌃F8 (menu bar, Dock, toolbar, floating window focus); ⌃↑/⌃↓/⌃←/⌃→ (Mission Control, Spaces); ⌘Space / ⌃Space (Spotlight, input source); ⌘⇥ (app switcher); fn-A / fn-C (Dock, Control Centre on recent macOS).
  - Rules: no app shortcut uses ⌃⌥ or ⌃⌥⌘ as its modifiers. While VoiceOver runs, ⌃⌥+key is a VO command, and ⌃⌥⌘+key is a VO-⌘ command (e.g. VO-⌘-H next heading, VO-⌘-L next link), so VoiceOver intercepts both. This affects the OPS-017 proposal ⌃⌥⌘M. No shortcut uses ⌥⌘= (VIEW-026 already avoids it). F-key shortcuts (F2, F5, F6, ⇧F10) have menu alternatives, because F-keys need fn on many Macs.
  - Single-key shortcuts (Space = Quick Look, ⌫ = Back (NAV-091), letters = type-ahead) are active only while the file list has focus. That satisfies WCAG 2.1.4. The setting "Delete key navigates back" (NAV-091) lets users turn off the ⌫ one.
  - All shortcuts are real menu items, so users can remap them in System Settings > Keyboard > Keyboard Shortcuts > App Shortcuts.
  - With Full Keyboard Access on, ⌃Tab is "move between items" (Apple guide), and our Next Tab also uses ⌃Tab (TAB mapping). Menu key equivalents fire first, so tabs still switch **(verify with FKA on)**. The alternative ⇧⌘] always works.
- **design:** A generated shortcut reference (help, A11Y-G141) lists each shortcut with its menu path.
- **feasibility:** full
- **priority:** P1

---

### Voice Control and Switch Control (A11Y-GAP-4)

#### A11Y-G060 · Label-in-name for every actionable element
- **id:** A11Y-G060
- **name:** Accessibility labels that match the visible text or tooltip, so "Click Back" works
- **windows:** Windows voice access (Windows 11 22H2+) uses UIA names for "Click <name>" and offers "Show numbers" and "Show grid" overlays **(unverified command list)**. WCAG 2.5.3 "Label in Name" (A): the accessible name contains the visible text (W3C WCAG 2.2).
- **shortcut:** Voice Control: "Click <name>", "Show names", "Show numbers", "Show grid", "Show window grid" (Apple Voice Control commands guide)
- **mac:**
  - Rule: for every button, menu button, segment, tab, chevron and check box, the `accessibilityLabel` **starts with** the visible text, or with the tooltip for icon-only controls. The same words are in the `toolTip`, so sighted Voice Control users know what to say.
  - Icon-only controls and their labels (EN / DE): Back / Zurück; Forward / Vorwärts; Up / Nach oben ("Up to Users" in help); Refresh / Aktualisieren; New / Neu; Cut / Ausschneiden; Copy / Kopieren; Paste / Einfügen; Rename / Umbenennen; Share / Teilen; Move to Trash / In den Papierkorb legen; Sort / Sortieren; View / Ansicht; Filter / Filter; More / Mehr ("…" button, Windows "See more"); New Tab / Neuer Tab ("+"); Close Tab / Tab schließen ("×", with help "Close Downloads"); Scroll Tabs Left/Right; Show Preview Pane / Vorschaufenster; Show Details Pane / Detailbereich; Eject / Auswerfen; breadcrumb chevron "Subfolders of Users" / "Unterordner von Users"; breadcrumb overflow "Show hidden path components"; search "Search Downloads"; clear search "Clear" / "Löschen"; Home section chevrons "Collapse Recent" / "Recent reduzieren".
  - `accessibilityUserInputLabels` (NSAccessibilityProtocol, `API_AVAILABLE(macos(14.0))` in the SDK header) or SwiftUI `.accessibilityInputLabels` gives short spoken alternatives, most important first: the tab close button gets ["Close Tab", "Close"]; the Up button ["Up", "Parent Folder"]; the "…" button ["More", "See More"] (Windows wording); breadcrumb segments [segment name]; items see A11Y-G061.
  - For elements with several identical visible names (two "Downloads" in sidebar and list), Voice Control shows numbers for disambiguation automatically.
  - `AccessibilityRequest.current?.technology` (Accessibility framework, macOS 15+, SDK header AXRequest.h; values include `.voiceControl`, `.voiceOver`, `.fullKeyboardAccess`, `.switchControl`, `.hoverText`, `.zoom`) can shorten labels for Voice Control's "Show names" overlay, which otherwise shows long item descriptions. Prefer `accessibilityUserInputLabels`, and use `technology` only if the overlay is unreadable **(verify on macOS 26)**.
- **design:** A unit test walks the accessibility tree of each window state and checks that every button with a tooltip has a label beginning with the tooltip text, and that no actionable element has an empty label (A11Y-G136).
- **feasibility:** full
- **priority:** P0

#### A11Y-G061 · Item names for "Click <file name>"
- **id:** A11Y-G061
- **name:** Files and folders addressable by name in Voice Control
- **windows:** Voice access can click list items by their UIA name **(unverified)**.
- **shortcut:** "Click report", "Double-click report", "Right-click Downloads" (Voice Control supports click variants; **verify** "Double-click" and "Right-click" phrase names in the Apple command list)
- **mac:**
  - Each item element's `accessibilityUserInputLabels` = [display name, name without extension, name with extension] (deduplicated), so "Click Quarterly Report" works whether extensions are shown or not. The rich label from A11Y-G002 remains the `accessibilityLabel` for VoiceOver.
  - Long names: Voice Control matches input labels as spoken phrases. For names with punctuation, digits or underscores ("IMG_4211.HEIC"), add a spoken-friendly variant ("IMG 4211") **(verify matching behaviour)**. "Show numbers" is the fallback.
  - Virtualised items: Voice Control only offers on-screen elements (`accessibilityVisibleChildren`) **(verify)**. "Scroll down" then "Click …" is the documented workflow.
  - Items respond to `accessibilityPerformPress` (open) and `accessibilityPerformShowMenu` ("Right-click"/"Show menu"). A single "Click" selects, as a mouse click does, because Voice Control synthesises a mouse click at the element's activation point **(verify)**. Set `accessibilityActivationPoint` to the icon centre so the synthetic click hits the item and not the empty space in its row.
- **design:** The input labels come from the same descriptor as the VoiceOver label (A11Y-G001), so a rename updates both.
- **feasibility:** full
- **priority:** P0

#### A11Y-G062 · Voice Control drag and drop
- **id:** A11Y-G062
- **name:** "Drag <item> to <location>" with our NSDraggingSource/NSDraggingDestination
- **windows:** Voice access supports dragging through the mouse grid **(unverified)**.
- **shortcut:** Voice Control "Drag <item name or number> to <location name or number>" (Apple Voice Control commands guide)
- **mac:**
  - Voice Control performs the drag by synthesising mouse-down, drag and mouse-up events between the two elements' positions **(verify)**. Our drag source starts an `NSDraggingSession` from `mouseDragged` after the 3-pt threshold, so it should work unchanged. Test it: drag a file onto a folder in the list, onto a nav-pane node, onto a breadcrumb segment and onto a tab.
  - Destination elements must have correct `accessibilityFrame`s and input labels (nav nodes, breadcrumb segments, tabs), so Voice Control resolves "to Documents".
  - Spring-loading must not require hovering during a synthetic drag (A11Y-G064). Drops must not depend on modifier keys, which Voice Control cannot hold during a drag (A11Y-G111: the "Ask what to do when dropping" option and Move to…/Copy to… are the alternatives).
  - If synthetic drags fail with our session (e.g. because the synthetic drag moves too fast to pass the threshold), document "Cut and Paste" as the supported path. The keyboard matrix (A11Y-G040) already covers every drag.
- **design:** Drag is a convenience for Voice Control users. Cut/Copy/Paste by voice ("Click Cut", "Press Command V") is the primary path.
- **feasibility:** partial (depends on Voice Control's event synthesis, to be verified)
- **priority:** P2

#### A11Y-G063 · Switch Control, Accessibility Keyboard and Dwell
- **id:** A11Y-G063
- **name:** Every function reachable without drag, hover or timing
- **windows:** Windows has on-screen keyboard and eye control. There is no Switch Control equivalent in Explorer.
- **shortcut:** n/a (Switch Control scans elements; the Accessibility Keyboard sends keys and menu commands; Dwell clicks after the pointer rests)
- **mac:**
  - Switch Control scans the accessibility hierarchy and activates elements with AXPress / AXShowMenu / custom actions. With the item custom actions (A11Y-G008) and complete menus, every file command is reachable by scanning. `NSWorkspace.shared.isSwitchControlEnabled` (KVO, SDK header) can adapt behaviour. For example, it can keep the tab "×" visible on all tabs (A11Y-G046).
  - Accessibility Keyboard (System Settings > Accessibility > Keyboard > Accessibility Keyboard) and custom panels send keystrokes. All commands have menu items, and the keyboard's menu access (the panel's app menu **(verify)**) reaches them.
  - Dwell (Accessibility Keyboard / Pointer Control; the `AccessibilitySettings.Feature.dwellControl` settings deep link exists, macOS 26.0, SDK header AXSettings.h): the pointer resting on something performs a click. Our hover behaviours must not trigger actions on hover alone. Info tips and hover highlights are fine. Spring-loading on hover during a drag is fine (a drag is active). A "hover to expand" in the nav pane outside a drag must not exist.
  - Timed interactions have alternatives (A11Y-G065). No action requires a double-click within the double-click interval: every double-click action has a menu item (Open, Open in New Tab, …) and Return.
  - `AccessibilitySettings.prefersActionSliderAlternative` (macOS 26.1, SDK header): we have no swipe-to-act controls. If one is added (e.g. swipe-to-delete in a list), it must offer a button alternative when this is true.
- **design:** Principle for the plan: "no action lives only in a gesture, a hover or a drag".
- **feasibility:** full
- **priority:** P1

#### A11Y-G064 · Non-timed alternative to spring-loading
- **id:** A11Y-G064
- **name:** Open a folder during a drag without waiting
- **windows:** Hovering during a drag expands tree nodes after about 1 s (PANE-027). The content area does not spring-open folders (OPS-026).
- **shortcut:** Space while dragging over a folder, tab or node springs it immediately (the Finder convention, PANE-027); Force Click on Force Touch trackpads
- **mac:**
  - `NSSpringLoadingDestination` on folders, nav nodes, breadcrumb segments and tabs. The SDK header (NSDragging.h) says `NSSpringLoadingEnabled` activates "via Force Click release and hover timeout depending on user preferences", `NSSpringLoadingContinuousActivation` activates on Force Click press, and `NSSpringLoadingNoHover` disables hover activation.
  - The system delay comes from the global default `com.apple.springing.delay` (0.5 on this machine) and `com.apple.springing.enabled` (1), set in System Settings (Accessibility > Pointer Control > "Spring-loading delay" **(verify location on macOS 26/27)**). Never use a hard-coded delay.
  - Space during a drag: the drag session keeps key focus in our app, so a `keyDown` for Space while a drag is over a spring-loadable target calls `springLoadingActivated(true, …)` at once **(verify that key events reach the app during an `NSDraggingSession`; Finder does this)**.
  - Setting "Spring-loading: Follow system / Off / Space key only" (A11Y-G140). "Space key only" returns `[.enabled, .noHover]`, so nothing opens by merely resting the pointer (useful for Dwell and tremor users).
  - With Reduce Motion, the flash before opening (`springLoadingHighlight` emphasised) is shown as a static highlight (A11Y-G100).
- **design:** Spring-loading stays optional. Cut/Paste and Move to… are the non-drag paths.
- **feasibility:** full
- **priority:** P1

#### A11Y-G065 · Timed-interaction inventory
- **id:** A11Y-G065
- **name:** Every time-dependent interaction has a non-timed alternative or an adjustable time
- **windows:** Slow-click rename, type-ahead reset (about 1 s, NAV-093), infotip delay, invalid-character balloon that hides after a few seconds (OPS-086), drag hover-expand. WCAG 2.2.1 "Timing Adjustable" (A).
- **shortcut:** n/a
- **mac:**

| Timed behaviour | Where | Alternative / adjustment |
|---|---|---|
| Slow-click rename (second click after `NSEvent.doubleClickInterval`) | OPS-083, CMD-409 | F2, Return (Finder mode), File > Rename, custom action "Rename". Setting "Rename by clicking a selected name" (default on) to avoid accidental renames for Mouse Keys / Dwell users (A11Y-G112) |
| Double-click to open | VIEW-195 | Return / ⌘↓ / File > Open / AXPress. The double-click speed follows the system setting (`NSEvent.doubleClickInterval`, adjustable in System Settings) |
| Type-ahead buffer timeout (≈1 s) | VIEW-187, NAV-093 | Setting "Type-ahead delay" 0.5–5 s; auto-extended when Slow Keys is on (A11Y-G112) |
| Spring-loading hover delay | PANE-027, OPS-026 | System delay; Space springs immediately; "Space key only" mode (A11Y-G064) |
| Invalid-character popover auto-closes after 5 s | OPS-086 | Stays open until the next valid keystroke or Esc; the text is announced (A11Y-G026) |
| Info tip delay and auto-hide | VIEW-170 | Persistent while hovered or focused; Esc dismisses; same data in the Details pane (A11Y-G046) |
| Status-bar transient messages (2 s) | A11Y-G027 | Also announced; the message history is in the File Operations window **(design)** |
| Undo availability after an operation | OPS-106 | Not timed (Undo stays available until the next operation), as in Windows |
| Tooltip delays (system `NSView.toolTip`) | all | System-managed |
| "Working on it…" loading | VIEW-202 | No timeout; Esc / ⌘. stops loading (NAV area) |
| Notification toasts, if any (e.g. "Copied path") | — | Toasts never carry the only copy of information; everything is also in the status bar or an announcement |

- **design:** The table is part of CHECK.md. Each row is tested with the alternative.
- **feasibility:** full
- **priority:** P1

#### A11Y-G066 · Minimum target sizes
- **id:** A11Y-G066
- **name:** Hit targets large enough for pointer, trackpad, Dwell and head-pointer users
- **windows:** WinUI controls follow a 40×40 epx touch target guideline for many controls, while Explorer's list rows are dense (Compact view, VIEW-012) **(unverified numbers)**. WCAG 2.5.8 "Target Size (Minimum)" (AA): at least 24×24 CSS px, with spacing exceptions (W3C WCAG 2.2).
- **shortcut:** n/a
- **mac:** Apple HIG for macOS: default control size 28×28 pt, minimum 20×20 pt (Apple HIG Accessibility). Rules:
  - Toolbar buttons use the standard toolbar sizes (≥ 28 pt with Liquid Glass).
  - Tab close "×": 16-pt glyph, but a ≥ 20×20-pt hit area. The whole tab is the target for selecting.
  - Breadcrumb chevrons: ≥ 20 pt wide hit area, even if the glyph is 8 pt.
  - Nav-pane eject buttons: ≥ 20×20 pt.
  - Details rows: the default row height follows the text size (A11Y-G083). Compact view (VIEW-012) may go below 20 pt row height. The rows are full-width targets, so they meet the spacing exception, and the setting remains the user's choice.
  - Hit areas can be larger than the drawing: override `hitTest(_:)` or use an invisible larger button frame, and keep `accessibilityFrame` equal to the hit area.
- **design:** Measure in the UI tests: XCUITest `frame` of each icon-only button ≥ 20×20 pt (A11Y-G136). The audit's `.hitRegion` check covers part of this (A11Y-G130).
- **feasibility:** full
- **priority:** P1

---

### Text scaling (A11Y-GAP-5)

#### A11Y-G080 · System Text Size (per-app) investigation
- **id:** A11Y-G080
- **name:** Can MacExplorer follow System Settings > Accessibility > Display > Text size?
- **windows:** Settings > Accessibility > Text size scales text from 100 % to 225 % (Microsoft Learn: `UISettings.TextScaleFactor` "ranges from 1 to 2.25"; the Text scaling guide shows "100% to 225%"). WinUI apps scale automatically, and Win32 support "is limited to menus, icons, and toolbars" (Microsoft Learn, Text scaling). File Explorer's WinUI parts scale; which classic dialogs do is **(unverified)**.
- **shortcut:** n/a
- **mac:**
  - Apple's guide: the Text size slider sets "a single preferred size for text across multiple apps and on the desktop", applies "in app sidebars, and in the apps listed (if they are set to Use Preferred Reading Size)", and apps can show "Customized in App" (Apple Support, Make text and icons bigger). The guide says nothing about third-party apps.
  - Observed on this machine: the preference lives in `com.apple.universalaccess` → `FontSizeCategory`, a dictionary with `global = DEFAULT`, `version = "3.0"` and one entry per supported app: `com.apple.finder`, `com.apple.mail`, `com.apple.MobileSMS`, `com.apple.Notes`, `com.apple.iCal`, `com.apple.iBooksX`, `com.apple.journal`, `com.apple.reminders`, `com.apple.stocks`, `com.apple.weather`, `com.apple.Magnifier`, `com.apple.accessibility.AccessibilityReader`, each `UseGlobal`. Third-party apps are not listed, and no public AppKit API to register one exists in the 26.5 SDK (no Dynamic Type for AppKit; the XCUITest `.dynamicType` audit type is declared for macOS 14+, but has no AppKit counterpart).
  - Finder is on the list. So a Finder replacement should follow the global value to match what users set for Finder. Proposal: setting "Text size: Follow system (Accessibility) | Custom", where "Follow system" reads `FontSizeCategory.global` with `CFPreferencesCopyAppValue("FontSizeCategory" as CFString, "com.apple.universalaccess" as CFString)` and maps its category names to a scale factor. The value names other than `DEFAULT` are **unverified** (to record by changing the slider during implementation). Listen with `DistributedNotificationCenter` for a change notification **(unverified name)**, or re-read on app activation.
  - This is a private, undocumented preference. It is readable by non-sandboxed apps (verified with `defaults read`). It can change in any macOS release, so the code must treat unknown values as "DEFAULT" and never crash. If Apple ships a public API, switch to it.
  - The "app sidebars" part is automatic: an `NSOutlineView` source list in the sidebar gets the system sizes (A11Y-G082) **(verify that the Text size slider affects third-party source lists too)**.
- **design:** Default "Follow system", because MacExplorer replaces Finder, which follows it.
- **feasibility:** partial (private preference; public API absent)
- **priority:** P1

#### A11Y-G081 · App-wide text size setting
- **id:** A11Y-G081
- **name:** One text scale for all MacExplorer text, plus the per-view Finder text size
- **windows:** Windows scales all Explorer text with the system Text size. Explorer has no own setting. Finder has "Text size" 10–16 pt per view in View Options (VIEW-GAP-3).
- **shortcut:** ⌥⌘+ / ⌥⌘- are Zoom (system), so they must not be used. Proposal: View > Text Size > Bigger (⌃⌘= **verify**) / Smaller (⌃⌘-) / Actual Size (⌃⌘0), and the Settings slider.
- **mac:**
  - `TextScale` (observable, `@MainActor`): factor 0.85 … 2.25 (100 % = the Mac default 13-pt body), steps 85/100/115/130/150/175/200/225 %, which matches Windows' 225 % maximum. Its source is "Follow system" (A11Y-G080) or a Custom value.
  - All fonts come from a `Typography` token set: `.body` (13 × scale), `.secondary` (11 × scale, never below 10 pt, the HIG minimum), `.headline`, `.caption`, `.statusBar`. Custom views use these tokens, never literal sizes. SwiftUI views get the scale through the environment and use `.font(.system(size:))` with the scaled value. `NSFont.preferredFont(forTextStyle:)` sizes are the base.
  - The per-view Finder text size (VIEW-GAP-3, 10–16 pt) is multiplied by the app scale for that folder's list only.
  - Menus and system dialogs (`NSAlert`, `NSOpenPanel`) are system-drawn and do not scale. This is a known limitation, the same as in Windows for classic dialogs.
  - Changing the scale relayouts live: table row heights (`tableView.rowHeight` and `noteHeightOfRows`), collection item sizes (`invalidateLayout`), and the toolbar/tab strip heights.
- **design:** Settings > Accessibility > "Text size" slider with a live preview row ("Quarterly Report.pdf — PDF document — 2.1 MB").
- **feasibility:** full
- **priority:** P1

#### A11Y-G082 · Honour the system "Sidebar icon size"
- **id:** A11Y-G082
- **name:** Nav pane row and icon size from System Settings > Appearance > Sidebar icon size
- **windows:** The navigation pane follows the system text scale and DPI.
- **shortcut:** n/a
- **mac:**
  - The global default `NSTableViewDefaultSizeMode` (1 = small, 2 = medium, 3 = large; value 1 on this machine) is Apple's "Sidebar icon size" (Apple Support names the pop-up in System Settings > Appearance). `NSOutlineView` with `style = .sourceList` and `rowSizeStyle = .default` follows it automatically (PANE-167). Never set a fixed `rowSizeStyle` or `rowHeight` in the nav pane.
  - Custom cell views in the sidebar use `NSTableCellView` with `imageView` + `textField`, whose fonts and sizes AppKit adjusts per row size style **(verify that custom drawing, e.g. capacity bars, reads `effectiveRowSizeStyle`)**.
  - React to changes: AppKit re-tiles source lists automatically. Our custom sidebar elements observe `NSOutlineView.effectiveRowSizeStyle` and recompute.
  - The app text scale (A11Y-G081) applies on top when it is above 100 %: the sidebar rows use `max(system size, scaled size)`.
- **design:** Mac users expect the sidebar to follow this setting, as in Finder and Mail.
- **feasibility:** full
- **priority:** P1

#### A11Y-G083 · Scalable layout metrics without clipping
- **id:** A11Y-G083
- **name:** Every surface grows with text: rows, labels, breadcrumb, tabs, status bar, dialogs
- **windows:** Microsoft's text-scaling guidance: containers must resize and reflow; prefer wrapping; if trimming, clip the end, not the beginning, and provide a tooltip with the full text (Microsoft Learn, Text scaling). WCAG 1.4.4 "Resize Text" (AA): up to 200 % without loss of content or function.
- **shortcut:** n/a
- **mac:**
  - Details rows: `rowHeight = ceil(font line height × 1.25) + 4`, recomputed on scale change; icon size in rows = 16 pt up to 130 %, 20 pt up to 175 %, 32 pt above.
  - Icon layouts: the label area height = 2 lines of the scaled font (3 lines when "Show full names" is on), item width grows with the icon size, and the name truncates in the middle with "…" (VIEW-014) and a truncation tooltip (VIEW-173). VoiceOver always gets the full name.
  - Breadcrumb: the height follows the font. More segments collapse into the "«" overflow earlier at large sizes (NAV area). The current folder segment is never truncated to less than 8 characters plus "…".
  - Tab strip: the tab height follows the font, the minimum tab width grows with the scale, and overflow scrolling (TAB-024) handles the rest.
  - Status bar: the height follows the font. At large sizes, secondary text ("4.2 MB") moves to a second line or is dropped before the item count, never clipped mid-word.
  - Dialogs (Properties, conflicts, Choose Details, Settings): Auto Layout with no fixed heights. Labels have `lineBreakMode = .byWordWrapping` and `preferredMaxLayoutWidth`. Windows grow vertically. SwiftUI dialogs use `.fixedSize(horizontal: false, vertical: true)`.
  - Toolbar: the system draws toolbar labels. Our custom toolbar views use intrinsic content sizes.
  - Test at 225 % and at the largest Finder size with German strings (the longest locale shipped) in every window state, with screenshot comparison and the `.textClipped` audit (A11Y-G130/G135).
- **design:** The rule for PLAN.md: no literal point sizes or fixed heights in layouts. All metrics derive from `Typography` and `TextScale`.
- **feasibility:** full
- **priority:** P1

---

### Contrast and colour (A11Y-GAP-6)

#### A11Y-G090 · Contrast themes mapped to Increase Contrast
- **id:** A11Y-G090
- **name:** Windows contrast themes → macOS Increase Contrast
- **windows:** Settings > Accessibility > Contrast themes offers Aquatic, Desert, Dusk and Night sky **(names from memory; the Microsoft page does not list them)**. Left Alt + left Shift + Print Screen toggles high contrast. The colours can be customised for Background, Text, Hyperlinks, Inactive Text, Selected Text and Button Text (Microsoft Support, Change color contrast in Windows). Explorer then uses those system colours, including for selection and focus.
- **shortcut:** macOS has no default shortcut for Increase Contrast; it can be added to the Accessibility Shortcuts panel (⌥⌘F5)
- **mac:**
  - `NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast` (macOS 10.10). The SDK header says UI should then use "a less subtle color palette or bolder lines". Observe `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`, which is posted to **NSWorkspace's notification center** (`NSWorkspace.shared.notificationCenter`, SDK header).
  - System colours adapt automatically (the high-contrast appearances `accessibilityHighContrastAqua` / `DarkAqua`). Our custom tokens get explicit high-contrast variants through asset-catalog "High Contrast" slots or `NSColor(name:dynamicProvider:)` checking `appearance.bestMatch(from: [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua, .aqua, .darkAqua])`.
  - With Increase Contrast: separators and grid lines use `labelColor` at 45 % (instead of `separatorColor`); a 1-pt `labelColor` border around the selection fill; a 2-pt outline added to custom focus rings (A11Y-G048); hover highlights get a border; ghosted items get their badges (A11Y-G092); the capacity bar gets a border around its track; the breadcrumb segments get visible separators; toolbar/tab-strip glass is solid (A11Y-G091).
  - The user's own colours: macOS has no user-defined palette like Windows. Our tokens therefore never assume a specific accent colour. Measured on this machine (green accent): `selectedContentBackgroundColor` against white was 3.29:1, and white text on it 3.29:1. This depends on the user's accent choice and is a platform property. We do not override it.
- **design:** Mac users expect Increase Contrast to be enough. A separate app theme is not needed.
- **feasibility:** full
- **priority:** P1

#### A11Y-G091 · Reduce Transparency, Liquid Glass, Show Borders, Reduce Highlighting Effects
- **id:** A11Y-G091
- **name:** Glass surfaces become solid; borders and highlight effects follow the new macOS 26.x settings
- **windows:** Settings > Accessibility > Visual effects > "Transparency effects" off makes Mica/Acrylic surfaces opaque **(names from memory)**.
- **shortcut:** n/a
- **mac:**
  - `accessibilityDisplayShouldReduceTransparency` (SDK header: "backgrounds should not be semi-transparent; they should be opaque"). Standard toolbars, sidebars, popovers and `NSGlassEffectView`-based surfaces (macOS 26 Liquid Glass) follow it automatically. Our own `NSVisualEffectView`/glass views (tab strip, floating status, drop-description HUD from OPS-024, info tips, Gallery scrubber) switch to `windowBackgroundColor` / `controlBackgroundColor` fills.
  - `AccessibilitySettings.showBordersEnabled` (Accessibility framework, `AXShowBordersEnabled`, macOS 26.1, SDK header AXSettings.h; change notification `showBordersEnabledStatusDidChangeNotification`): the system setting to show borders around buttons. Custom icon-only buttons (tab close, breadcrumb chevrons, Home card actions, status-bar layout buttons) draw a visible 1-pt border when it is true. Standard controls follow automatically **(verify)**.
  - `AccessibilitySettings.isReduceHighlightingEffectsEnabled` (`AXReduceHighlightingEffectsEnabled`, macOS 26.4, SDK header; the header calls it "reduce bright effects"): our custom glow or specular highlights (e.g. drop-target glow, selection shine) are turned off when it is true. Guard it with `if #available(macOS 26.4, *)`.
  - Test all three together with Increase Contrast (A11Y-G135).
- **design:** Solid surfaces are also easier to read with low vision, and cost nothing.
- **feasibility:** full
- **priority:** P1

#### A11Y-G092 · Differentiate Without Colour inventory
- **id:** A11Y-G092
- **name:** Every colour-only or opacity-only signal gets a shape, glyph or text
- **windows:** Explorer relies on ghosting (hidden, cut), colour (blue compressed / green encrypted names, VIEW-114; red capacity bar, VIEW-017) and the cloud status icons (VIEW-161), which differ in shape. WCAG 1.4.1 "Use of Color" (A).
- **shortcut:** n/a
- **mac:** `NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor` (Apple docs; macOS 10.10: "use shapes or glyphs"). Inventory and non-colour signal (always in the VoiceOver label; visual glyph when the setting is on, or always where noted):

| Signal | Colour/opacity signal | Non-colour signal |
|---|---|---|
| Cut items (VIEW-141) | icon and label at 50 % opacity | `scissors` mini-badge on the icon (always when DWC or Increase Contrast is on); status-bar text "3 items cut"; VO state "cut" |
| Hidden items (VIEW-140) | 50 % opacity | `eye.slash` mini-badge (VIEW-140 already specifies it for Increase Contrast; extend it to DWC); VO state "hidden" |
| Compressed / encrypted names (VIEW-114) | blue / green name text | `archivebox` / `lock` mini-badge (VIEW-163) and, in Details, a text suffix in the Attributes column; VO text |
| Sync status (VIEW-161) | green / blue / red glyphs | already distinct shapes: `icloud` (online only), `checkmark.circle` (available), `checkmark.circle.fill` (always keep), `arrow.triangle.2.circlepath` (syncing), `exclamationmark.triangle.fill` (error). Status column text; VO text |
| Finder tags (VIEW-210) | coloured dots | tag names in the Tags column and tooltip. With DWC, the dots get distinct shapes per colour (circle, square, triangle, diamond, hexagon, star, ring) **(design proposal)**; VO text "tags: Red, Work" |
| Drive capacity bar (VIEW-017) | red below 10 % free | `exclamationmark.triangle.fill` glyph and the text "Low disk space" / "Wenig Speicherplatz" next to "X GB free of Y GB" |
| Drop target validity (OPS-039) | highlight colour vs none | the "no" badge (`NSDragOperation` = none → system cursor) and the OPS-024 label text |
| Selection active vs inactive (VIEW-142) | accent vs grey fill | platform convention; the focus ring shows the active view |
| File Conflicts "newer / larger" (A11Y-G014) | bold | the words "newer" / "larger" |
| Errors in progress rows (A11Y-G012) | red text | `exclamationmark.triangle.fill` glyph + text |
| Search hit highlighting in names | yellow background | underline + bold of the matched range **(design)** |
| Required / invalid fields in dialogs | red border | text message under the field |

- **design:** DWC also turns on the badges for users who never enabled Increase Contrast. The badges use SF Symbols in `labelColor`, not tinted.
- **feasibility:** full
- **priority:** P1

#### A11Y-G093 · Minimum contrast for secondary text and ghosted items
- **id:** A11Y-G093
- **name:** Measured contrast of system colours, and fixes where WCAG fails
- **windows:** Windows 11 secondary text and disabled text use theme brushes that target WCAG in contrast themes **(unverified)**. WCAG 1.4.3 (AA): 4.5:1 for normal text, 3:1 for large text (≥ 18 pt, or 14 pt bold); 1.4.11 (AA): 3:1 for UI components and graphical objects (W3C WCAG 2.2). Apple HIG: 4.5:1 up to 17 pt, 3:1 at 18 pt or bold.
- **shortcut:** n/a
- **mac:** Measured on this machine with a Swift script that resolves `NSColor`s in the aqua/darkAqua appearances and composites them over `controlBackgroundColor` (white, or #1E1E1E in dark), macOS 27.0:

| Colour | Light (on white) | Dark (on #1E1E1E) | Verdict for 13-pt text |
|---|---|---|---|
| `labelColor` (α 0.85) | 14.94:1 | 12.23:1 | pass |
| `secondaryLabelColor` (α 0.50 / 0.55) | **3.95:1** | 5.89:1 | **fails 4.5:1 in light mode** |
| `tertiaryLabelColor` | 1.88:1 | 2.26:1 | fails; never for text we need read |
| `labelColor` at 50 % extra opacity (ghosted name) | **3.07:1** | **4.07:1** | **fails** in both |
| `secondaryLabelColor` at 50 % (ghosted secondary text) | 1.83:1 | 2.48:1 | fails |
| `linkColor` | 5.26:1 | 5.89:1 | pass |
| `systemBlue` (compressed names, VIEW-114) | 3.52:1 | 5.16:1 | fails in light |
| `systemGreen` (encrypted names) | 2.22:1 | 8.25:1 | fails in light |
| `systemRed` (low capacity bar) | 3.57:1 | 4.86:1 | passes 3:1 for the bar; text must not be red only |
| `systemBlue` bar vs `quaternaryLabelColor` track | 2.82:1 | 3.85:1 | fails 3:1 in light (needs a border) |
| `keyboardFocusIndicatorColor` (α 0.5) | 1.66:1 | 4.01:1 | system ring; add an outline with Increase Contrast |
| `unemphasizedSelectedContentBackgroundColor` vs background | 1.37:1 | 1.77:1 | platform convention for inactive selection |

  - Fixes:
    - (a) Secondary text in lists (Date, Type, Size columns, status bar) uses `secondaryLabelColor`, as Finder does. It fails 4.5:1 in light mode (3.95:1). Decision for the plan: offer "Increase text contrast" (default **on** when Increase Contrast is on, otherwise off). It switches secondary text to black/white at α 0.65 (6.98:1 on white, computed). Record the platform deviation in CHECK.md instead of silently failing.
    - (b) Ghosted items: the item **name** is drawn at `labelColor` α 0.85 × 0.7 = 0.595 (5.63:1 on white, computed), not × 0.5 (3.07:1), and the icon carries the ghosting (0.5). The second indicator is the badge (A11Y-G092). Only the icon is required to look ghosted for Windows parity.
    - (c) VIEW-114 coloured names use darker custom tokens in light mode (e.g. blue #0040C0 = 8.42:1 and green #1A7F37 = 5.08:1 on white, computed), and system colours in dark mode.
    - (d) The capacity bar track gets a 1-pt `separatorColor` border in light mode, or with Increase Contrast, so the fill boundary reaches 3:1 against its surroundings.
  - The measurement script is part of the test suite: a unit test asserts that the resolved custom tokens meet the thresholds (A11Y-G136).
- **design:** The Increase Contrast appearances could not be resolved in a script without the system setting on. Measure them on a machine with the setting enabled **(verify)**.
- **feasibility:** full
- **priority:** P1

#### A11Y-G094 · Invert Colours and colour filters for thumbnails and previews
- **id:** A11Y-G094
- **name:** Photos, thumbnails and video under Invert Colours; colour filters
- **windows:** Windows colour filters (Settings > Accessibility > Colour filters: grayscale, inverted, deuteranopia, protanopia, tritanopia **(from memory)**) apply to the whole screen. Apps cannot opt out.
- **shortcut:** system (⌃⌥⌘8 if enabled)
- **mac:**
  - `NSWorkspace.shared.accessibilityDisplayShouldInvertColors` (macOS 10.12, SDK header: "it may be needed for UI drawing to be adjusted in order to display optimally when inverted").
  - SwiftUI `.accessibilityIgnoresInvertColors(_:)` is available on macOS 11+ (Apple docs: "ignores the system Smart Invert setting"). AppKit has no equivalent property on `NSView` (not in the SDK headers). Whether macOS 26/27 Invert Colours is "smart" (skips views marked this way) or classic (inverts the whole framebuffer) is **(unverified)**. Test by hosting a thumbnail in an `NSHostingView` with the modifier while Invert Colours is on.
  - If macOS does a classic whole-screen invert, an app-level counter-inversion would be possible (a `CIFilter.colorInvert()` on thumbnail layers while inversion is on), but it risks double inversion if Apple adds smart invert later. **Decision for the plan:** do not counter-invert by default, and offer an option "Keep photos in original colours when Invert Colours is on" only if the SwiftUI modifier proves effective.
  - Colour filters (System Settings > Accessibility > Display > Colour filters) are whole-screen. No opt-out exists. A11Y-G092 ensures that no information depends on hue.
  - Dark-mode thumbnails: never invert or tint thumbnails for dark mode (the Finder behaviour).
- **design:** Low priority: Invert Colours users typically also prefer dark mode, which we fully support.
- **feasibility:** partial (no AppKit opt-out; SwiftUI modifier effect on macOS unverified)
- **priority:** P2

---

### Motion and scrolling (A11Y-GAP-7)

#### A11Y-G100 · Animation inventory with Reduce Motion fallbacks
- **id:** A11Y-G100
- **name:** Every animation listed, each with its Reduce Motion behaviour
- **windows:** Settings > Accessibility > Visual effects > "Animation effects" (the `UISettings.AnimationsEnabled` value, Microsoft Learn) turns off window, list and control animations. WCAG 2.3.3 "Animation from Interactions" (AAA).
- **shortcut:** n/a
- **mac:** `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` (macOS 10.12, SDK header: "avoid large animations, especially those that simulate the third dimension"). HIG: tighten springs, replace x/y/z transitions with fades, avoid animating into and out of blurs (Apple HIG Accessibility). A single `Motion.current` wrapper decides `duration` and style: `.full`, `.reduced` (fade ≤ 0.15 s, no movement) or `.none`.

| Animation | Owner | Normal | Reduce Motion |
|---|---|---|---|
| Tab slide while reordering | TAB-016 | spring move of neighbouring tabs | instant reposition; the dragged tab still follows the pointer (direct manipulation) |
| Tab tear-out into a window | TAB-017 | snapshot window follows the pointer | same (tracks the gesture directly); no bounce on drop |
| New tab / close tab | TAB-003/004 | width grow/shrink | instant; 0.1 s cross-fade |
| Tab overflow scroll | TAB-024 | animated scroll | instant jump |
| Spring-loading flash | PANE-027, A11Y-G064 | blinking highlight before opening | one static emphasised highlight, no blink |
| Group collapse / expand | VIEW-052 | rows slide, chevron rotates | rows removed instantly, chevron switches without rotation |
| Home section collapse | PANE-040 | height animation | instant |
| Insert/remove rows on refresh | VIEW-204 | `NSTableView` `.effectFade`/`.slideDown`, collection animated batch updates | `NSTableView.AnimationOptions()` (none); collection `performBatchUpdates` without animator |
| Icon → thumbnail crossfade | VIEW-157 | 0.2 s cross-fade | instant swap (a fade is allowed by HIG, but thumbnails arriving in bulk cause flicker; use instant) |
| Icon size zoom (⌘+/-) | VIEW-011 | animated relayout | instant relayout |
| Layout switch (⇧⌘1…8) | VIEW-001 | cross-fade | instant |
| Quick Look open/close zoom | A11Y-G017 | zoom from the item's frame | fade (return `.zero` source frame) |
| Swipe navigation | NAV-101 | page slides with the fingers | tracks the fingers, but on release it completes with a fade instead of a slide **(design)** |
| Back/Forward page transition | NAV area | none planned | none |
| Progress window expand ("More details") | OPS-042 | height animation | instant |
| Progress bar | OPS-041 | determinate fill; indeterminate barber pole | determinate unchanged; indeterminate: `NSProgressIndicator` handles it (system) |
| Breadcrumb overflow / edit-mode switch | NAV area | cross-fade | instant |
| Drag image "slide back" on cancel | OPS-037 | `animatesToDestination` / slide back | `NSDraggingSession.animatesToDestination = false`; the system snap-back remains (system) |
| Drop-description HUD | OPS-024 | fade in/out | instant |
| Info tips / popovers | VIEW-170 | fade | system popovers follow Reduce Motion (system) |
| Gallery scrubber | PANE-057 | smooth scroll to month | jump |
| Selection highlight | VIEW-142 | none | none |
| Sidebar show/hide | PANE area | system split-view animation | system (follows Reduce Motion) |
| Rename field appear | OPS-083 | none | none |
| Home card hover lift (if any) | PANE-040 | scale/shadow | none |
| Liquid Glass morphing (toolbar groups) | system | system | system (follows Reduce Motion) |

  - Scrolling: `scrollToItems` / `scrollRowToVisible` with animation → use `NSAnimationContext` with `duration = 0` when Reduce Motion is on.
  - A unit test enumerates `Motion` call sites through a registry and fails if an animation has no declared reduced behaviour (A11Y-G136).
- **design:** An in-app override "Reduce motion: Follow system / Always" (A11Y-G140), for users who want less motion in MacExplorer only.
- **feasibility:** full
- **priority:** P1

#### A11Y-G101 · Animated images, video autoplay and flashing lights
- **id:** A11Y-G101
- **name:** Preview pane respects "Auto-play animated images", no video autoplay, "Dim flashing lights"
- **windows:** The preview pane plays GIF animations. Media previews need a click to play **(unverified)**. WCAG 2.3.1 "Three Flashes or Below Threshold" (A).
- **shortcut:** Space (play/pause in the preview when it has focus)
- **mac:**
  - `AccessibilitySettings.animatedImagesEnabled` (Accessibility framework, macOS 15+; the older `AXAnimatedImagesEnabled()` since macOS 14; change notification `animatedImagesEnabledDidChangeNotification`, SDK header/Swift interface). When false, GIF/APNG/animated WebP/HEICS previews and thumbnails show the first frame with a "Play" button (`NSImageView.animates = false`; `CGAnimateImageAtURLWithBlock` only on demand).
  - Video and audio never autoplay in the preview pane (a "Play" button first), as in Windows. Quick Look is system-controlled.
  - `MADimFlashingLightsEnabled()` (MediaAccessibility, macOS 13.3+, SDK header MAVideoAccommodations.h, notification `kMADimFlashingLightsChangedNotification`): system players (`AVPlayerView`) apply the mitigation themselves **(verify)**. We do not render video ourselves, so no `MAFlashingLightsProcessor` is needed. If a custom renderer is ever added (e.g. a frame-by-frame scrubber), it must use `MAFlashingLightsProcessor` (macOS 14+, SDK header).
  - Video thumbnails (VIEW-152) are stills. Hover-scrubbing previews, if added, count as animation (A11Y-G100).
- **design:** No surprises: nothing moves or makes sound until the user asks.
- **feasibility:** full
- **priority:** P2

#### A11Y-G102 · Scroll bar preferences in custom scrolling surfaces
- **id:** A11Y-G102
- **name:** Honour "Show scroll bars" and "Click in the scroll bar to" everywhere
- **windows:** Settings > Accessibility > Visual effects > "Always show scrollbars" (Windows 10: Ease of Access > Display > "Automatically hide scroll bars in Windows", the `UISettings.AutoHideScrollBars` value, Microsoft Learn) keeps scroll bars visible.
- **shortcut:** n/a
- **mac:**
  - System Settings > Appearance > "Show scroll bars: Automatically based on mouse or trackpad / When scrolling / Always" and "Click in the scroll bar to: Jump to the next page / Jump to the spot that's clicked". The global defaults `AppleShowScrollBars` (absent = Automatic on this machine) and `AppleScrollerPagingBehavior` are read by AppKit.
  - `NSScroller.preferredScrollerStyle` and `NSPreferredScrollerStyleDidChangeNotification` (SDK header NSScroller.h: AppKit "notifies all NSScrollView instances … which causes each NSScrollView to automatically re-tile"). Standard `NSScrollView`s (list, collection, nav pane, preview text, Properties) are automatic. Never force `scrollerStyle = .overlay`.
  - Custom scrolling surfaces must follow `preferredScrollerStyle`:
    - Tab strip overflow (TAB-024): with `.legacy` (Always), show permanent ◀ ▶ scroll buttons and a thin track; with `.overlay`, hide them until hovered or overflowed.
    - Breadcrumb overflow: the "«" menu is the always-visible affordance (no scroller needed).
    - Gallery scrubber (PANE-057): always visible when `.legacy`.
    - Horizontal scroll in Details view (wide columns): a standard `NSScrollView`, so automatic.
  - "Jump to the spot that's clicked": custom scrollers (if any) read `UserDefaults.standard.bool(forKey: "AppleScrollerPagingBehavior")` and implement both behaviours. Prefer the standard `NSScroller`, which handles it.
- **design:** With "Always", the UI must not look broken: the legacy scroller takes layout space, and our content insets adapt (A11Y-G103).
- **feasibility:** full
- **priority:** P1

#### A11Y-G103 · Overlay scrollers must not cover the last row or column
- **id:** A11Y-G103
- **name:** Content insets so overlays, glass bars and scrollers never hide items
- **windows:** Windows' auto-hiding thin scroll bars overlay the content. The last row remains reachable by keyboard **(unverified)**.
- **shortcut:** n/a
- **mac:**
  - Overlay scrollers draw on top of the last column/row when they appear. Collection and table views get `contentInsets.bottom/right` ≥ the overlay scroller thickness (`NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)`), so the last item can scroll fully into view.
  - macOS 26 floating Liquid Glass toolbars and our status bar: set `automaticallyAdjustsContentInsets = true` on scroll views under the toolbar, and add the status-bar height to the bottom inset when it overlays content.
  - Keyboard focus on the last item scrolls it fully into view, including the inset (A11Y-G048 "not obscured").
  - The status bar, drop HUD and info tips never cover the focused item. Info tips flip above the item when it is near the bottom.
- **design:** A UI test selects the last item in each layout, with scroll bars set to Always and to Automatic, and asserts that its frame is inside the visible, uncovered rect (A11Y-G136).
- **feasibility:** full
- **priority:** P1

---

### Pointer and modifier accessibility (A11Y-GAP-8)

#### A11Y-G110 · Pointer size scaling for drag images, badges and custom cursors
- **id:** A11Y-G110
- **name:** Our drag feedback stays visible and uncovered with a large pointer
- **windows:** Settings > Accessibility > Mouse pointer and touch > Size (1–15) and colour styles scale the system pointers. Drag images and drop descriptions (OPS-024) are drawn by the shell next to the pointer **(unverified whether they scale)**.
- **shortcut:** n/a
- **mac:**
  - System Settings > Accessibility > Display > Pointer > "Pointer size" (a slider up to 4× **(verify range)**) and the pointer outline/fill colours. The value is the private key `mouseDriverCursorSize` in `com.apple.universalaccess` (on this machine the key is absent, which means the default 1.0). Read it with `CFPreferencesCopyAppValue`, treat a missing or unknown value as 1.0, and re-read on app activation.
  - System cursors (`NSCursor.arrow`, `.dragCopy`, `.dragLink`, `.operationNotAllowed`, `.contextualMenu`, `.disappearingItem`, `.closedHand`, and the macOS 15 `.columnResize(directions:)`, `.rowResize(directions:)`, `.frameResize(position:directions:)`, `.zoomIn`/`.zoomOut`, all in the SDK header NSCursor.h) scale and take the user's pointer colours automatically. **Rule: use only system cursors.** The column-divider cursor in Details uses `NSCursor.columnResize(directions:)`, not a custom image.
  - If a custom cursor is unavoidable, the window server scales it with the pointer size too **(verify)**. Supply it as a vector (PDF/SF Symbol-rendered) `NSImage` with representations up to 4× so it stays sharp. It will not take the user's pointer colours, which is another reason to avoid it.
  - Drag images are not cursors, so the system does not scale them **(verify)**. Our additions scale by the factor: the OPS-024 floating "Move to Documents" label (font and padding × min(factor, 2.5)) and the count badge on multi-item drags (OPS-036). The label's offset from the hotspot is `16 pt × factor + 8 pt`, so it is never hidden under an enlarged pointer.
  - "Shake mouse pointer to locate" needs no support.
- **design:** The Settings > Accessibility page offers "Drag label size: Follow pointer size / Large / Off" as an override for when the private key cannot be read.
- **feasibility:** partial (the pointer size is a private preference; drag-image scaling is our own)
- **priority:** P2

#### A11Y-G111 · Modifier-dependent drags at drop time and Sticky Keys
- **id:** A11Y-G111
- **name:** ⌥ copy, ⌘ move, ⌥⌘ alias read at drop time; latched modifiers; a no-modifier alternative
- **windows:** Holding Ctrl (copy), Shift (move) or Alt / Ctrl+Shift (link) during a drag changes the effect, and the state at the moment of the drop decides (OPS-023). Sticky Keys (Shift ×5) latches or locks modifiers for users who cannot hold them.
- **shortcut:** Mac: ⌥ copy, ⌘ force move, ⌥⌘ alias (OPS-023 Mac scheme)
- **mac:**
  - The operation is computed in `performDragOperation(_:)` from `draggingInfo.draggingSourceOperationMask` (SDK header NSDragging.h), which AppKit derives from the modifier keys at that moment. It is not computed from cached `draggingUpdated` values. The OPS-024 label is updated in `draggingUpdated` from the same mask, and a unit test checks that the label and the performed operation always agree.
  - For drags that start in MacExplorer, `draggingSession(_:sourceOperationMaskFor:)` returns all allowed operations. AppKit narrows the mask by modifiers.
  - Sticky Keys (System Settings > Accessibility > Keyboard > Sticky Keys): a latched modifier applies to the next key press or click. **(verify)** whether a latched ⌥ is still reported in the modifier flags during the whole drag and at the drop (the latch may be released at mouse-down). A locked modifier (pressed twice) stays down and works. Test both states and document the result in the help.
  - Alternative that needs no modifiers at all: the setting "When dropping: Use modifier keys (default) / Always ask" (A11Y-G140). "Always ask" shows the OPS-025 drop menu (Copy Here / Move Here / Create Shortcuts Here / Cancel) for every drop, with the default operation in bold. The menu is keyboard- and VoiceOver-accessible.
  - The keyboard paths (Cut/Paste, Move to…, Paste Shortcut) need no held modifiers (A11Y-G042).
- **design:** The drop menu option is also the best choice for Voice Control users (A11Y-G062) and for single-hand trackpad use.
- **feasibility:** full
- **priority:** P1

#### A11Y-G112 · Slow Keys, Mouse Keys and timing-sensitive input
- **id:** A11Y-G112
- **name:** Type-ahead, slow-click rename and double-click stay usable with Slow Keys and Mouse Keys
- **windows:** Filter Keys (Slow Keys / Bounce Keys) and Mouse Keys. Explorer's type-ahead timeout is fixed at about 1 s (NAV-093) **(unverified whether it follows system timing)**.
- **shortcut:** n/a
- **mac:**
  - Slow Keys (System Settings > Accessibility > Keyboard > Slow Keys) delays each key until held for the acceptance delay, so typing a prefix takes far longer than 1 s between keys. The type-ahead buffer timeout therefore:
    1. has a setting "Type-ahead delay" (0.5–5 s, default 1.0 s);
    2. is at least `3 × NSEvent.keyRepeatDelay` (SDK header NSEvent.h; users with motor impairments often lengthen it);
    3. is extended to 3 s when Slow Keys is on. The state is the private key `slowKey` in `com.apple.universalaccess` **(verify key name)**, read defensively.
  - Repeat-key protection: type-ahead ignores auto-repeated keys (`event.isARepeat`), so a key held too long by a user with tremor does not cycle through items.
  - Mouse Keys (keypad or keys move the pointer, a key clicks) and Dwell produce slow double-clicks. The system double-click interval (`NSEvent.doubleClickInterval`, user-adjustable) decides. We never use a shorter hard-coded value.
  - Slow-click rename risk: a slowly performed double-click on a selected item looks like "click, pause, click" and starts a rename. Mitigations: the rename triggers only when the second click is at least `doubleClickInterval` and at most `doubleClickInterval + 1.5 s` after the first (Finder-like); both clicks must hit the name text; there is no rename while `NSWorkspace.shared.isSwitchControlEnabled` **(design)**; and the setting "Rename by clicking a selected name" can be turned off (A11Y-G065).
  - Bounce Keys equivalent ("Ignore repeated keys", if present in macOS 26/27 **(verify)**): system-handled.
- **design:** The help chapter explains the type-ahead delay setting for Slow Keys users.
- **feasibility:** full
- **priority:** P1

#### A11Y-G113 · Single-button and trackpad alternatives
- **id:** A11Y-G113
- **name:** Right-drag (OPS-025) and middle-click (TAB-028) without the buttons
- **windows:** Right-drag needs a right button, and middle-click needs a wheel button. Touchpads offer a two-finger tap for right-click, and three-finger taps can be configured as middle-click.
- **shortcut:** ⌃-click = secondary click; two-finger click/tap; ⌘-click / ⌘-double-click = open in new tab (TAB-028); ⌃-drag = drop menu (OPS-025 proposal, verify the conflict with ⌃ link semantics)
- **mac:**
  - Secondary click: ⌃-click and the trackpad's secondary click work everywhere a right-click works (standard `menu(for:)` / `rightMouseDown`). Views must not treat ⌃-click as a primary click with ⌃ held.
  - Middle-click equivalents: ⌘-click on sidebar and breadcrumb items and ⌘-double-click on content items open in a new tab (TAB-028). Middle-click on a tab closes it: the equivalents are the close button, ⌘W, and the context menu "Close Tab".
  - Right-drag equivalent: "Always ask" drop mode (A11Y-G111), and ⌃-drag starting the drop-menu drag if the OPS area confirms no conflict.
  - Mouse settings where the Magic Mouse secondary click is off: ⌃-click remains.
  - All of this is written in the help chapter "Using a trackpad or one-button mouse" (A11Y-G141), and in the tooltip of the tab strip "+" button ("Tip: ⌘-click a folder to open it in a new tab").
- **design:** Mac users rarely have a middle button. The ⌘-click conventions are Finder's and Safari's.
- **feasibility:** full
- **priority:** P1

---

### Media and audio accessibility (A11Y-GAP-9)

#### A11Y-G120 · Captions, subtitles and audio descriptions in previews
- **id:** A11Y-G120
- **name:** Preview pane and Quick Look video honour caption and audio-description preferences
- **windows:** The Explorer preview pane video uses the system media preview handler. Whether it shows embedded captions is **(unverified)**. Windows has Settings > Accessibility > Captions (caption style) for supporting apps. WCAG 1.2.2 "Captions (Prerecorded)" (A).
- **shortcut:** in the player: the subtitles menu button; Space = play/pause
- **mac:**
  - `AVPlayer.appliesMediaSelectionCriteriaAutomatically` is `true` by default on macOS 10.9+, and "by default, the AVPlayer instance applies selection criteria based on system accessibility preferences", which include closed captions/SDH and audio descriptions (Apple docs). Keep the default. Never set `closedCaptionDisplayEnabled` (deprecated since macOS 10.13 per the SDK header AVPlayer.h).
  - `AVPlayerView` (AVKit) in the preview pane with `controlsStyle = .inline` shows the media-options (subtitles/audio) button when the asset has legible or audible alternatives **(verify on macOS 26)**. The caption rendering uses the system caption style (System Settings > Accessibility > Captions).
  - MediaAccessibility (SDK headers): `MACaptionAppearanceGetDisplayType(.user)` (automatic / always on / forced only), `MACaptionAppearanceCopyPreferredCaptioningMediaCharacteristics`, `MACaptionAppearanceCopySelectedLanguages`, `MAAudibleMediaCopyPreferredCharacteristics()` for audio descriptions, and the notifications `kMACaptionAppearanceSettingsChangedNotification` / `kMAAudibleMediaSettingsChangedNotification`. Use them only if we build custom selection UI. `AVPlayer` handles the preferences itself.
  - Sidecar subtitles (`movie.srt` / `.vtt` next to `movie.mp4`): AVFoundation does not load them automatically. Optional (P2): compose an `AVMutableComposition` with a text track, or render WebVTT through `AVPlayerItemLegibleOutput`.
  - Quick Look (`QLPreviewPanel`) uses the system player. Its captions follow the system preferences (system).
  - The deep link `AccessibilitySettings.openSettings(for: .captionStyles)` (macOS 26.4, SDK header) can back a "Caption Settings…" button in the player's context menu.
  - Audio files: the preview shows title, artist and duration as text. The transport controls are accessible `AVPlayerView` controls.
- **design:** Nothing to configure in the app. The system preferences rule.
- **feasibility:** full
- **priority:** P1

#### A11Y-G121 · Visual equivalents for error beeps (and Flash Screen)
- **id:** A11Y-G121
- **name:** Every beep comes with a visible message
- **windows:** Invalid characters trigger a beep plus the balloon (OPS-086). Windows can flash the screen for audio notifications (Settings > Accessibility > Audio, "Flash my screen during audio notifications" **(wording from memory)**).
- **shortcut:** n/a
- **mac:**
  - Beeps (`NSSound.beep()`) are only allowed with a visible message at the same place and time, and the message is also announced (A11Y-G020). Inventory:
    - invalid character in rename (OPS-086 popover, A11Y-G026);
    - name too long;
    - disabled command invoked by key (e.g. ⌘V with an empty clipboard): status-bar message "Nothing to paste" plus the announcement;
    - type-ahead with no match (optional beep, A11Y-G025, with the status-bar message);
    - drop refused (system "no" cursor, no beep);
    - Back/Forward at the end of history: no beep (the button is disabled).
  - `NSSound.beep()` plays the user's alert sound, and System Settings > Accessibility > Audio > "Flash the screen when an alert sound occurs" flashes the screen for it automatically **(verify that it applies to `NSSound.beep()`; it should, as the system alert sound)**. Never play custom sounds as errors (they would not trigger the flash).
  - Completion sounds (if any, e.g. a copy-finished sound) are off by default and always paired with the announcement and a visual state.
- **design:** Deaf and hard-of-hearing users never miss an error, and hearing users get a clearer explanation than a beep.
- **feasibility:** full
- **priority:** P1

#### A11Y-G122 · Image descriptions in previews
- **id:** A11Y-G122
- **name:** Spoken descriptions for images in the preview pane, Gallery and Properties
- **windows:** Narrator can generate image descriptions on Copilot+ PCs ("Narrator + Ctrl + D", 2025) **(unverified for Explorer)**. Explorer exposes the Title/Subject/Tags properties.
- **shortcut:** VoiceOver: VO-⇧-L describes the image under the cursor (system image descriptions) **(verify binding)**
- **mac:**
  - Embedded accessibility descriptions: `MAImageCaptioningCopyCaption(url, &error)` (MediaAccessibility, macOS 10.15+, SDK header MAImageCaptioning.h) reads the caption stored in the image metadata. When present, it goes into the image element's label: "Photo, IMG_4211.HEIC, 'Two people on a beach at sunset'".
  - Otherwise, metadata: the IPTC/XMP description or title (`kCGImagePropertyIPTCCaptionAbstract`, ImageIO) and Finder comments (`kMDItemFinderComment`).
  - Generated descriptions: VoiceOver's own image description feature works on any `AXImage` element, so we keep previews as real `AXImage`s (not only a layer) so VoiceOver can describe them. We do not generate descriptions ourselves by default. The optional Vision / FoundationModels "Describe" action is the AI feature area's (PANE-055) and must be labelled as generated.
  - `MAImageCaptioningSetCaption` could let users add a description in Properties > Details ("Accessibility description"). **P2 extension**, writing to the file, so it requires write access.
- **design:** Images are otherwise just "IMG_4211.HEIC, image", which says nothing. Existing metadata makes previews useful for blind users at no cost.
- **feasibility:** partial (it depends on metadata being present)
- **priority:** P2

---

### Accessibility acceptance criteria (A11Y-GAP-10)

#### A11Y-G130 · Automated accessibility audits per window state
- **id:** A11Y-G130
- **name:** XCUITest `performAccessibilityAudit()` on every main state, in English and German
- **windows:** Microsoft's equivalent tooling is Accessibility Insights for Windows (FastPass) **(tool name from memory)**.
- **shortcut:** n/a
- **mac:**
  - API: `try XCUIApplication().performAccessibilityAudit(for: .all) { issue in … return shouldIgnore }` (XCUIAutomation; macOS 14+). Audit types (Apple docs, XCUIAccessibilityAuditType, all listed for macOS 14+): `.action`, `.contrast`, `.dynamicType`, `.elementDetection`, `.hitRegion`, `.parentChild`, `.sufficientElementDescription`, `.textClipped`, `.trait`, `.all`. On macOS, `.dynamicType` issues on AppKit text are expected because AppKit has no Dynamic Type. The issue handler may ignore only `.dynamicType` issues, and each ignore is logged with `issue.compactDescription`. Every other issue fails the test.
  - States (each a separate test, run twice: `-AppleLanguages (en)` and `-AppleLanguages (de) -AppleLocale de_DE`):
    1. Details view of a fixture folder (grouped and ungrouped, sorted descending);
    2. Large icons, List, Tiles, Content;
    3. search results (with results and with "No items match your search.");
    4. Home (all sections expanded and one collapsed);
    5. Gallery;
    6. This Mac (drive tiles);
    7. nav pane fully expanded to a deep folder;
    8. tab strip with overflow (15 tabs);
    9. preview pane showing image, PDF, text, video and "No preview available";
    10. Details pane;
    11. Properties: every tab (General, Sharing, Security, Details, Previous Versions);
    12. Replace or Skip Files dialog;
    13. File Conflicts dialog;
    14. progress window compact and expanded, including a paused and an error row;
    15. rename in progress with the invalid-character popover;
    16. Choose Details dialog;
    17. Move to… chooser;
    18. Settings (every page);
    19. empty folder;
    20. access-denied folder;
    21. address bar in edit mode with suggestions.
  - Fixtures: a generated test folder tree (the ops test fixtures), with files carrying tags, cut state, hidden flag, locked flag, aliases, long German names ("Jahresabschlussprüfungsunterlagen 2026 – endgültige Fassung.xlsx") and cloud placeholders where possible.
- **design:** CI gate: zero unfiltered audit issues on every state in both languages.
- **feasibility:** full
- **priority:** P0

#### A11Y-G131 · Accessibility Inspector audit runs
- **id:** A11Y-G131
- **name:** Manual Accessibility Inspector audit and inspection per release
- **windows:** n/a (Accessibility Insights / Inspect.exe on Windows)
- **shortcut:** n/a
- **mac:**
  - Xcode > Open Developer Tool > Accessibility Inspector > target MacExplorer > Audit > Run Audit, for the same state list as A11Y-G130. Export the results and attach them to the release checklist.
  - Inspection pass: with the Inspector's pointer mode, check the label, value, role, help, actions and custom actions of each element type listed in A11Y-G001 to G018. Also check the frames (the highlight must match the drawn element) and the hierarchy (no unlabelled groups).
  - Also run the Inspector's "Settings" panel toggles (Increase Contrast, Reduce Transparency, Reduce Motion, DWC, font size where available) to spot-check A11Y-G135.
- **design:** One checklist row per state in CHECK.md: "Inspector audit: 0 issues (or each remaining issue justified)".
- **feasibility:** full
- **priority:** P1

#### A11Y-G132 · Scripted VoiceOver walkthroughs (English and German)
- **id:** A11Y-G132
- **name:** Step-by-step VoiceOver scripts for the core flows with expected speech
- **windows:** n/a
- **shortcut:** VoiceOver ⌘F5; VO keys
- **mac:** Each script lists keystrokes and the expected speech (EN; the DE run uses the German strings). A tester runs them with VoiceOver on, at default verbosity, and repeats them in German with the system language set to German. Partial automation: VoiceOver's AppleScript support (VoiceOver Utility > General > "Allow VoiceOver to be controlled with AppleScript"), where `tell application "VoiceOver" to get content of last phrase` returns the last spoken text **(verify on macOS 26/27)**, lets a script compare the expected speech automatically.
  1. **Navigate by path:** ⌘L → "Address, edit text, …" → type `~/Downloads` → Return → hears "Downloads, 42 items" (A11Y-G028), and focus is in the list on the first item.
  2. **Copy/paste with a conflict:** select `report.docx` → ⌘C → "report.docx copied" → ⌘[ back to Documents, where a `report.docx` already exists → ⌘V → the dialog: "Replace or Skip Files, The destination already has a file named report.docx" → Tab to "Skip this file" → Return → "No items copied. 1 item was skipped." / "Keine Elemente kopiert. 1 Element wurde übersprungen." (A11Y-G013/G021).
  3. **Cut/paste move:** select 3 files → ⌘X → "3 items cut" → the items read "…, cut, …" → open a folder → ⌘V → "Moved 3 items to Archive" (A11Y-G027).
  4. **Rename:** F2 → "edit text, report selected" → type `report:final` → hears the invalid-character message → fix the name → Return → "Renamed to report-final.docx" (A11Y-G026).
  5. **Delete/restore:** ⌘⌫ → "Moved 1 item to the Trash" → ⌘Z → "Undo Move to Trash" → the item is back, and focus is on it.
  6. **Search:** ⌘F → "Search Documents, search text field" → type `invoice` → "23 results" → ↓ to the results → items read with "Show in Enclosing Folder" in the Actions menu (VO-⌘-Space).
  7. **Tabs:** ⌘T → "New tab, Home" → ⌃Tab → "Documents tab selected" → Window > Move Tab Right → "Tab moved to position 2 of 2" → ⌘W → "Tab closed. Documents tab selected".
  8. **Groups and rotor:** View > Group By > Date Modified → "Grouped by Date modified" → VO-U → Headings rotor lists "Today", "Yesterday", "Last week" → choose one → ← collapses it → "Last week, 12 items, collapsed".
  9. **Nav pane:** F6 to the nav pane → "Quick Access, heading" → ↓ "Downloads, pinned" → ⇧F10 → context menu → "Move Down" → "Downloads moved to position 4 of 8".
  10. **Properties:** ⌘I (or the Windows-mode key) → "report.docx Properties, window" → Tab through General: "Size: 14 kilobytes (14,336 bytes)" → ⌃Tab to Details.
  11. **Preview:** ⇧⌘P → "Preview pane shown" → F6 into the pane → "Preview: report.pdf" → VO reads the PDF text.
  12. **Custom actions:** on any item VO-⌘-Space lists Open, Quick Look, Open in New Tab (folders), Rename, Copy, Cut, Copy as Path, Move to Trash, Properties, Show Context Menu, and each works.
  - Pass criteria: every expected phrase is heard (wording may differ only in VoiceOver's own additions, such as "row 3 of 42"); nothing is announced twice; focus never ends up in an unlabelled element; "selected" is spoken exactly once per item.
- **design:** These scripts go into CHECK.md as the VoiceOver acceptance list, and into the help as a short "Using MacExplorer with VoiceOver" tutorial (A11Y-G141).
- **feasibility:** full
- **priority:** P0

#### A11Y-G133 · Keyboard-only smoke test
- **id:** A11Y-G133
- **name:** Complete the core flows without a pointing device
- **windows:** n/a
- **shortcut:** see A11Y-G040
- **mac:**
  - Manual: disconnect or ignore the mouse/trackpad and work through every row K1–K34 of the matrix (A11Y-G040) in three configurations: (a) Keyboard navigation off, (b) Keyboard navigation on (System Settings > Keyboard), (c) Full Keyboard Access on (System Settings > Accessibility > Motor > Keyboard). Record pass/fail per row in CHECK.md.
  - Automated (XCUITest): tests that use only `typeKey(_:modifierFlags:)`, no `click()`:
    - Tab-cycle test: from the list, press Tab 30 times and ⇧Tab 30 times and assert that the focused element visits each region in the documented order and returns (A11Y-G047), with no trap (A11Y-G049) in each preview type;
    - F6-cycle test;
    - the copy/cut/paste/rename/delete/undo flows by keyboard;
    - Move Tab Left/Right; Move Up/Down for pins; Move Column Left/Right; Choose Details width field;
    - ⇧F10 context menus for list, nav pane, breadcrumb, tab, header, group header.
  - Focus-ring check: a screenshot test per region with keyboard focus, compared with a reference, so a missing ring fails (A11Y-G048).
- **design:** No flow in CHECK.md may be marked done if it passes only with a mouse.
- **feasibility:** full
- **priority:** P0

#### A11Y-G134 · Voice Control and Switch Control smoke tests
- **id:** A11Y-G134
- **name:** Manual tests with Voice Control, Switch Control and the Accessibility Keyboard
- **windows:** n/a
- **shortcut:** Voice Control commands (Apple guide)
- **mac:**
  - Voice Control (System Settings > Accessibility > Voice Control), in English, and in German with the German Voice Control language **(verify availability)**:
    1. "Show names": every toolbar, command-bar, breadcrumb, tab and status-bar control shows a name that matches its tooltip (A11Y-G060).
    2. "Click Back", "Click Forward", "Click Up", "Click New Tab", "Click Close Tab", "Click Downloads" (sidebar), "Click Quarterly Report" (list item), "Click More".
    3. "Show numbers", then "Click 12".
    4. "Show grid", then "Click 5".
    5. "Drag Quarterly Report to Archive" (A11Y-G062; record the result).
    6. "Press Command X", "Click Documents", "Press Command V" (the voice cut/paste path).
    7. "Right-click Quarterly Report" → the context menu → "Click Rename" → dictate a new name → "Press Return".
  - Switch Control (System Settings > Accessibility > Switch Control) with a single keyboard switch (Space): scan to an item, open its Actions (custom actions), perform Cut, scan to a folder, Paste. Close a tab. Open Properties and change an attribute. None of these may require hover, drag or a timed double action (A11Y-G063).
  - Accessibility Keyboard with Dwell: hover over items must not trigger actions other than a click. Rename by slow-click is off or harmless (A11Y-G112).
- **design:** Results go into CHECK.md as a checklist with the macOS version tested.
- **feasibility:** full
- **priority:** P1

#### A11Y-G135 · Display-settings test matrix
- **id:** A11Y-G135
- **name:** Screenshots and checks under every display accommodation
- **windows:** n/a (Windows: contrast themes, text size 225 %, animation effects off)
- **shortcut:** n/a
- **mac:** For the state list of A11Y-G130, capture screenshots (UI tests with `XCTAttachment`) under:
  - light / dark mode;
  - Increase Contrast on;
  - Reduce Transparency on;
  - Show Borders on (macOS 26.1+);
  - Reduce Highlighting Effects on (macOS 26.4+);
  - Differentiate Without Colour on (the badges from A11Y-G092 are visible);
  - Reduce Motion on (manual: watch the animation list A11Y-G100);
  - app text size 225 %, and "Follow system" at the largest system size, with German strings (A11Y-G083: nothing clipped, `.textClipped` audit clean);
  - Sidebar icon size Large (A11Y-G082);
  - Show scroll bars: Always (A11Y-G102/G103);
  - Invert Colours and a colour filter (manual spot check, A11Y-G094);
  - Pointer size maximum (manual: drag label visible, A11Y-G110);
  - Zoom 8× with Follow keyboard focus (manual: arrow through the list and the view follows, A11Y-G029).

  The display settings cannot all be set by a test. Use a manual checklist for those, and the XCUITest-controllable ones (app-level settings, languages, app text size) automatically.
- **design:** The matrix is a CHECK.md table: rows = settings, columns = pass/fail + screenshot link.
- **feasibility:** full
- **priority:** P1

#### A11Y-G136 · Accessibility unit and UI tests in CI
- **id:** A11Y-G136
- **name:** Automated tests that keep the accessibility contract from regressing
- **windows:** n/a
- **shortcut:** n/a
- **mac:** Swift Testing / XCTest suites:
  - `AXItemDescriptorTests`: the label grammar (A11Y-G002) for every state combination and both languages. Plurals. Wide units. Extensions shown/hidden. Verbosity levels (A11Y-G003).
  - `AnnouncementCenterTests`: coalescing, throttling, priority ordering, suppression rules, the folder-change pause after five busy windows (A11Y-G020/G022), with a fake clock.
  - `AnnouncementTextTests`: every announcement template in EN and DE (A11Y-G021 to G028).
  - `LabelInNameTests`: walk the accessibility tree of each window state (via XCUIElement queries) and assert tooltip-prefix labels and no empty labels on buttons (A11Y-G060).
  - `CustomActionTests`: each item exposes the documented actions in order, and each performs the right command (A11Y-G008).
  - `ContrastTokenTests`: resolve every custom colour token in light/dark (and high-contrast when resolvable) and assert the thresholds from A11Y-G093.
  - `MotionRegistryTests`: every animation site has a reduced variant (A11Y-G100).
  - `LayoutMetricsTests`: for text scales 85–225 %, row heights and label areas fit the font's line height (A11Y-G083).
  - `LastItemVisibleTests`: the last item is fully visible after keyboard focus, with scroll bars Always/Automatic (A11Y-G103).
  - `TargetSizeTests`: icon-only buttons ≥ 20×20 pt (A11Y-G066).
  - `LocalizationCompletenessTests`: every `accessibility.*` String Catalog key has a German translation (A11Y-G019).
  - `DragOperationTests`: label and performed operation agree for each modifier combination (A11Y-G111).
- **design:** These run in `make test` and in CI with the other suites.
- **feasibility:** full
- **priority:** P0

---

### Settings and documentation

#### A11Y-G140 · Settings > Accessibility page
- **id:** A11Y-G140
- **name:** One settings page for the app-level accessibility options
- **windows:** Explorer has no own accessibility settings. It follows Windows Settings > Accessibility.
- **shortcut:** ⌘, then the Accessibility tab
- **mac:** A Settings tab "Accessibility" / "Bedienungshilfen" (SwiftUI `Form`), each option with a one-line explanation:
  - **Text:** Text size (Follow system / Custom slider 85–225 %) (A11Y-G080/G081); Increase text contrast (A11Y-G093).
  - **VoiceOver:** Item descriptions (Brief / Standard / Full) (A11Y-G003); Speak file extensions (A11Y-G002); announcements for file operations, folder changes, search results, selection changes and progress every 25 % (A11Y-G021 to G024); Post announcements for other screen readers (A11Y-G020).
  - **Keyboard and pointer:** Show info tips for keyboard focus (A11Y-G046); Type-ahead delay (A11Y-G112); Rename by clicking a selected name (A11Y-G065); When dropping (Use modifier keys / Always ask) (A11Y-G111); Spring-loading (Follow system / Off / Space key only) (A11Y-G064); Drag label size (A11Y-G110).
  - **Motion:** Reduce motion (Follow system / Always) (A11Y-G100).
  - **Buttons:** "Open System Accessibility Settings…" (`x-apple.systempreferences:com.apple.preference.universalaccess` URL **(verify on macOS 26/27)**, or `AccessibilitySettings.openSettings(for:)` for the supported features).
  - All values are stored in `UserDefaults` (app domain) and observed live. No restart is needed.
- **design:** Keep system accessibility settings in System Settings. This page holds only what the app itself decides.
- **feasibility:** full
- **priority:** P1

#### A11Y-G141 · Accessibility chapter in the help and documentation
- **id:** A11Y-G141
- **name:** User documentation for accessibility features and alternatives
- **windows:** Microsoft documents Narrator with File Explorer ("Use a screen reader to explore and navigate File Explorer in Windows", linked from the Narrator guide).
- **shortcut:** Help menu (⇧⌘/) > "Accessibility"
- **mac:** Pages in the app's help (Apple Help Book or the in-app documentation from the user request), in English and German:
  1. "Using MacExplorer with VoiceOver": regions, the item description format, rotors, custom actions, announcements and their settings (from A11Y-G002 to G028), and the tutorial from A11Y-G132.
  2. "Using MacExplorer without a mouse": the keyboard matrix (A11Y-G040), F6/Tab order, and the shortcut reference with menu paths (A11Y-G050).
  3. "Voice Control and Switch Control": what to say for common tasks, including cut/paste by voice (A11Y-G060 to G063).
  4. "Using a trackpad or one-button mouse": ⌃-click, ⌘-click for new tabs, the "Always ask" drop menu instead of right-drag (A11Y-G113).
  5. "Seeing the screen": text size, sidebar icon size, contrast, Differentiate Without Colour badges and what each means, Reduce Motion, scroll bars (A11Y-G080 to G103).
  6. "Hearing": captions in previews, the visible messages behind beeps (A11Y-G120/G121).
  - The accessibility statement lists known limitations: system dialogs do not scale with the app text size; Quick Look content accessibility depends on the file's Quick Look extension; the Increase Contrast measurements are pending.
- **design:** The help is itself accessible (HTML with headings, alt text, no information in images only).
- **feasibility:** full
- **priority:** P1

---

## Cross-reference updates for existing entries

- **NAV-160, TAB-076, PANE-167:** keep their element details, and point to A11Y-G011 (chrome semantics), A11Y-G028 (announcements) and A11Y-G130 (audits) as the consolidated specification.
- **VIEW-140 / VIEW-141:** the ghosting now has a second indicator under DWC and Increase Contrast, and the name opacity is 0.7 instead of 0.5 (A11Y-G092/G093).
- **VIEW-114:** light-mode colours need darker tokens (A11Y-G093).
- **VIEW-017:** the capacity bar needs a glyph + text for low space and a track border (A11Y-G092/G093).
- **OPS-086:** the popover must not auto-close after 5 s. It stays until the next valid key or Esc (A11Y-G065).
- **OPS-017:** the ⌃⌥⌘M proposal conflicts with VoiceOver (A11Y-G050).
- **TAB-016:** add Move Tab Left/Right (A11Y-G043) instead of leaving it to App Shortcuts only.
- **PANE-019:** chevrons appear on keyboard focus and are always exposed to accessibility (A11Y-G046).
- **VIEW-022 / VIEW-025:** Choose Details width field in points (A11Y-G044).
- **OPS-024 / OPS-036:** drag label and badge scale with the pointer size (A11Y-G110).

---

## Sources

Web pages fetched in this session:
- Apple Developer, XCUIAccessibilityAuditType (audit types and availability): https://developer.apple.com/documentation/xcuiautomation/xcuiaccessibilityaudittype
- Apple Developer, NSAccessibilityCustomRotor and RotorType: https://developer.apple.com/documentation/appkit/nsaccessibilitycustomrotor , https://developer.apple.com/documentation/appkit/nsaccessibilitycustomrotor/rotortype
- Apple Developer, NSAccessibilityCustomAction: https://developer.apple.com/documentation/appkit/nsaccessibilitycustomaction
- Apple Developer, NSAccessibilityPriorityLevel: https://developer.apple.com/documentation/appkit/nsaccessibilityprioritylevel
- Apple Developer, NSAccessibilityProtocol (member list): https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol
- Apple Developer, accessibilityDisplayShouldDifferentiateWithoutColor: https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayshoulddifferentiatewithoutcolor
- Apple Developer, SwiftUI accessibilityIgnoresInvertColors(_:): https://developer.apple.com/documentation/swiftui/view/accessibilityignoresinvertcolors(_:)
- Apple Developer, SwiftUI accessibilityInputLabels(_:): https://developer.apple.com/documentation/swiftui/view/accessibilityinputlabels(_:)
- Apple Developer, AVPlayer.appliesMediaSelectionCriteriaAutomatically: https://developer.apple.com/documentation/avfoundation/avplayer/appliesmediaselectioncriteriaautomatically
- Apple Developer, Media Accessibility framework: https://developer.apple.com/documentation/mediaaccessibility
- Apple Human Interface Guidelines, Accessibility (macOS control sizes, contrast table, Reduce Motion guidance): https://developer.apple.com/design/human-interface-guidelines/accessibility
- Apple Support, Make text and icons bigger on Mac (Text size, Sidebar icon size): https://support.apple.com/guide/mac-help/make-text-and-icons-bigger-mchld786f2cd/mac
- Apple Support, Voice Control commands on Mac: https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/mac
- Apple Support, Navigate your Mac using Full Keyboard Access: https://support.apple.com/guide/mac-help/navigate-your-mac-using-full-keyboard-access-mchlc06d1059/mac
- Microsoft Support, Change the size of text in Windows: https://support.microsoft.com/en-us/windows/change-the-size-of-text-in-windows-1d5830c3-eee3-8eaa-836b-abcc37d99b9a
- Microsoft Support, Change color contrast in Windows: https://support.microsoft.com/en-us/windows/change-color-contrast-in-windows-fedc744c-90ac-69df-aed5-c8a90125e696
- Microsoft Support, Complete guide to Narrator: https://support.microsoft.com/en-us/windows/complete-guide-to-narrator-e4397a0d-ef4f-b386-d8ae-c172f109bdb1
- Microsoft Support, Narrator chapter 4: Reading text (verbosity levels): https://support.microsoft.com/en-us/windows/chapter-4-reading-text-8054c6cd-dccf-5070-e405-953f036e4a15
- Microsoft Learn, UISettings.TextScaleFactor (range 1 to 2.25): https://learn.microsoft.com/en-us/uwp/api/windows.ui.viewmanagement.uisettings.textscalefactor
- Microsoft Learn, UISettings.AutoHideScrollBars: https://learn.microsoft.com/en-us/uwp/api/windows.ui.viewmanagement.uisettings.autohidescrollbars
- Microsoft Learn, UISettings.AnimationsEnabled: https://learn.microsoft.com/en-us/uwp/api/windows.ui.viewmanagement.uisettings.animationsenabled
- Microsoft Learn, Text scaling (100 %–225 %, UX guidance): https://learn.microsoft.com/en-us/windows/apps/design/input/text-scaling
- W3C, Web Content Accessibility Guidelines (WCAG) 2.2: https://www.w3.org/TR/WCAG22/
- Microsoft Support KB 310297, Choose Details / "Width of selected column" (cited from views.md): https://support.microsoft.com/en-us/help/310297/how-to-change-column-settings-in-windows-explorer

Local primary sources (read in this session on the development Mac: macOS 27.0, Xcode 26.6, MacOSX26.5.sdk):
- AppKit headers: `NSAccessibilityConstants.h` (`NSAccessibilityHeadingRole` and `NSAccessibilityHeadingLevelAttribute` macOS 26.0; `NSAccessibilityScrollToVisibleAction` macOS 26.0; `NSAccessibilityLanguageAttribute` macOS 26.0; announcement notification, priority key requirement and levels 10/50/90; collection/section list subroles), `NSAccessibility.h` (NSWorkspace display options, VoiceOver/Switch Control state, `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification` on the workspace notification center), `NSAccessibilityProtocols.h` (`accessibilityUserInputLabels` macOS 14.0), `NSDragging.h` (spring-loading options and `draggingSourceOperationMask`), `NSScroller.h` (`preferredScrollerStyle`, `NSPreferredScrollerStyleDidChangeNotification`), `NSEvent.h` (`doubleClickInterval`, `keyRepeatDelay`), `NSApplication.h` (`isFullKeyboardAccessEnabled`), `NSView.h` (focus ring mask API), `NSCursor.h` (system cursors incl. macOS 15 resize cursors).
- Accessibility framework: `AXSettings.h` (`AXShowBordersEnabled` 26.1, `AXReduceHighlightingEffectsEnabled` 26.4, `AXPrefersNonBlinkingTextInsertionIndicator` 15.0, `AXPrefersActionSliderAlternative` 26.1, `AXAnimatedImagesEnabled` 14.0, settings features incl. `DwellControl` 26.0 and `CaptionStyles` 26.4), `AXRequest.h` / `AXTechnology.h` (macOS 15.0), `AXCustomContent.h`, and the Swift interface (`AccessibilityNotification.Announcement`, `AnnouncementPriority`).
- MediaAccessibility headers: `MACaptionAppearance.h`, `MAAudibleMedia.h`, `MAVideoAccommodations.h` (`MADimFlashingLightsEnabled` 13.3), `MAFlashingLightsProcessing.h` (macOS 14.0), `MAImageCaptioning.h` (macOS 10.15).
- AVKit `AVPlayerView.h` and AVFoundation `AVPlayer.h` (`appliesMediaSelectionCriteriaAutomatically`, deprecated `closedCaptionDisplayEnabled`).
- `defaults read com.apple.universalaccess FontSizeCategory` (per-app Text size registry: Apple apps only, Finder included), `defaults read -g com.apple.springing.delay` (0.5), `com.apple.springing.enabled` (1), `NSTableViewDefaultSizeMode` (1), `AppleShowScrollBars` / `AppleScrollerPagingBehavior` (absent = defaults).
- Contrast measurements: a Swift script compositing resolved `NSColor`s over `controlBackgroundColor` in aqua and darkAqua (WCAG relative-luminance formula), run on this machine, plus a Python check of the proposed custom tokens.
