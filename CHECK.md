# MacExplorer — Acceptance checklist (Definition of Done)

This checklist is the acceptance list for MacExplorer 1.0. It contains the Definition of Done for every feature ID of [`PLAN.md`](PLAN.md) §6 (detailed specification in `docs/plan/features/`) plus the global release gates below. An item is ticked (`- [x]`) only when the criterion was verified by the referenced automated test (passing in `make test`) or by the described manual procedure on the current build.

- Progress: `swift scripts/traceability.swift --status`
- Coverage (every research ID is specified and has a checklist entry): `swift scripts/traceability.swift`
- Cross-references (`- [ ] ID → see …`) are ticked when the referenced owner entry is complete.
- Manual procedures ("manual:" in a Verified-by line, "(manual)" criteria): steps, expected results and where each result is recorded are in [docs/RELEASING.md](docs/RELEASING.md). A manual result that a criterion says is recorded or attached to the release checklist goes into the release record described there.

## 0. Release gates

### G-01 · Build
- [x] `make build` produces `build/Products.noindex/MacExplorer.app` (Release, universal arm64 + x86_64, hardened runtime) with no errors and no warnings from project sources.
- [x] `make debug` produces a Debug build that launches from `build/Products.noindex/MacExplorer.app`.
- *Verification 2026-10-25:* `make debug` succeeded (BUILD SUCCEEDED, Debug arm64, `build/MacExplorer.app` 148 MB); the same Debug product (build/DerivedData/Build/Products/Debug) then launched as the test host of `ONLY=MacExplorerTests/AppE2E/RenameDeleteE2ETests scripts/test.sh` (9 tests passed). `make debug` replaces the Release app in `build/MacExplorer.app`; run `make build` again before checking G-01.1 or G-04.

### G-02 · Tests
- [ ] `make test` passes: every package test target and the hosted `MacExplorerTests` suite, with zero failures and no skipped P0 tests.
- [ ] No test reads or writes the user's real home folders, Trash, settings or general pasteboard (verified by review of the fixtures and injectable roots).
- [ ] Every test suite named in a "Verified by" line of this checklist exists.
- *Known limitation in 1.0 (D-79):* a few wall-clock timing tests (ItemSorterTests.sortsHundredThousandItemsWithinTheBudget, PreviewProviderRegistryTests, ThumbnailServiceTests, ArchiveReaderTests) can exceed their limits while other test runs load the machine; re-run such a test alone once ([docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)).
- *Final verification 2026-10-25:* `make test` ran 7,870 tests: 7,843 passed, 7 expected failures (known issues: the D-79 budgets and the Spotlight diacritic difference), 19 skipped (opt-in Launch Services and review-rendering tests, a test that needs Increase contrast) and 1 failed: AppTests/RenameDeleteE2ETests.f2RenamesTheFocusedItem ("the inline editor opens" not within 5 s under load), which passed when its suite was re-run alone. Criterion 1 stays open; 83 suite names are still allow-listed as missing (scripts/verified-by-allowlist.txt), so criterion 3 stays open too.

### G-03 · Static checks
- [x] `make lint` passes (localization completeness, forbidden patterns, package layering).
- [x] `swift scripts/traceability.swift` passes (research ↔ specification ↔ checklist).
- [x] Swift 6 strict concurrency: no data-race diagnostics; no `print`, `NSLog`, `try!` or `fatalError` in production code.

### G-04 · Install
- [ ] `make install` installs `MacExplorer.app` into `/Applications` (or `PREFIX`), quits a running instance first, registers it with LaunchServices, and the installed app launches.
- [ ] `make uninstall` removes the app, resets the default folder handler, `NSFileViewer`, the login item and the global shortcut; `PURGE=1` also removes settings and data.
- *Final verification 2026-10-25:* `make install PREFIX=<temporary folder>` installed and registered the app, and the installed copy rendered a snapshot window; quitting a running instance, the /Applications install and `make uninstall` are the manual G-04 procedure of [docs/RELEASING.md](docs/RELEASING.md).

### G-05 · DMG
- [x] `make dmg` produces `build/MacExplorer-<version>.dmg`; `hdiutil verify` passes.
- [ ] Opening the DMG shows the app icon, an `Applications` link, the background with the install hint and the volume icon; dragging the app to Applications installs a working copy.
- [ ] The app launched from the DMG-installed copy passes the smoke test (open window, navigate, copy/paste a file, open a tab, show the preview pane).
- *Final verification 2026-10-25:* the image was built with `DMG_LAYOUT=0 SKIP_BUILD=1 scripts/make-dmg.sh` (no Finder window layout); `hdiutil verify` passed and the read-only mount contained the signed universal app 1.0.0, the `Applications` link, `.background/background.tiff` and the volume icon (custom-icon flag set). The Finder window and the drag install are the manual MAC-G085/G-05 procedures.

### G-06 · Localization
- [ ] With the system language German, every window, menu, dialog, context menu, tooltip, accessibility label and error message is German; with English, English; with an unsupported language (e.g. French), English.
- [ ] German terminology follows decision D-12/D-39/D-40 (Einsetzen, Teilen, Aktivieren, Eigenschaften, Objekte, Vorschaubereich, du-form).
- [ ] Numbers, dates and sizes follow the current locale (German `1.234 KB`, `25.09.2026 14:03`).

### G-07 · Priority scenarios (the user's explicit priorities)
- [ ] **Cut, copy and paste**: ⌘X/⌘C/⌘V move and copy files and folders within and across volumes, between tabs and windows, with Windows naming (`Name - Kopie (2).txt`), conflict dialogs, undo, and interoperability with Finder's pasteboard (OPS-001…OPS-012 and their references).
- [ ] **Address bar**: always visible, shows the current location as breadcrumbs in every location type (folders, Home, This Mac, Network, Trash, search, archives), editable with ⌘L, autocomplete, history (NAV-001… and references).
- [ ] **Tabs**: new/close/reopen/duplicate/reorder/drag out/merge, per-tab history and view state, session restore (TAB-001… and references).
- [ ] **Preview**: the preview pane and Quick Look render images, PDF, text and source code, Markdown, Office documents, audio, video, fonts, archives (listing) and folders (summary) (PANE-069… and references).

### G-08 · Performance
- [ ] The budgets of VIEWS-G222 (decision D-63) are met on the development machine and verified by the performance tests in `AppTests`.
- *Known limitation in 1.0 (D-79):* several VIEWS-G222, VIEWS-G286, TABS-G14, TABS-G16, SRCH-020 and A11Y-G005 budgets are missed at 100,000 items and 20 restored windows; the measured numbers are in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations).

### G-09 · Robustness and data safety
- [x] The file operation test matrix (copy/move/merge/conflict/cancel/error/undo, same volume and cross-volume) completes without data loss.
- [ ] A 30-minute exploratory session (all layouts, panes, dialogs, large folders, network volume if available) produces no crash, hang or leaked window.

### G-10 · Accessibility
- [ ] VoiceOver pass: every control and item is announced with name, role and state; operations announce progress and results.
- [ ] Keyboard-only pass: every command and pane is reachable without a pointing device.

### G-11 · Privacy and security
- [ ] No network traffic except user-initiated actions (server connections, Bonjour discovery, opening URLs); no telemetry, no update check.
- [ ] System defaults (default folder handler, `NSFileViewer`, login item, Dock) are changed only after an explicit user action and can be reverted in the app.

### G-12 · Documentation
- [ ] `README.md`, `docs/USER_GUIDE.md`, `docs/KEYBOARD_SHORTCUTS.md`, `docs/FEATURES.md`, `docs/TROUBLESHOOTING.md`, `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT.md`, `docs/LOCALIZATION.md`, `CHANGELOG.md` exist, are accurate for the release and are English.
- [ ] *Help ▸ MacExplorer Help* opens the bundled help; every documented shortcut matches Appendix A.


## 1. Navigation, address bar and history

### NAV-001 · Unified location model (P0)
- [x] Every `Location` case (folder, home, thisMac, network, networkHost, trash, libraries, library, gallery, search, archive, tag) round-trips through `Codable` unchanged, and two `.folder` values for `/tmp/x` and `/private/tmp/x` compare equal.
- [x] After a folder that is in a tab's history is renamed externally, Back reaches it at its new path (bookmark resolution).
- [x] Each of these entry points ends in `TabModel.navigate(to:options:)`: address bar, Back/Forward/Up, navigation pane click, Home tile, Go menu, external `macexplorer://open` request. A spy in the tests records one call per action.
- [x] `go.recents` (⇧⌘F) opens Home with the Recent section focused; no separate Recents location exists.
- [x] Verified by: ExplorerCoreTests/SessionStateCodingTests.everyLocationRoundTrips, ExplorerCoreTests/LocationHierarchyTests.tmpAndPrivateTmpAreTheSameLocation, ExplorerModelTests/TabModelTests, AppTests/NavigationE2ETests

### NAV-002 · Namespace hierarchy and parent rules (P0)
- [x] Parent chain of `/Users/me/Documents` is `/Users/me` → `/Users` → `/` → This Mac → none, and the breadcrumb reads `This Mac › <boot volume name> › Users › me › Documents`.
- [x] Parent of `/Volumes/USB` is This Mac; `/Volumes` is not a segment of `/Volumes/USB/x`.
- [x] With `navigation.addressBar.serversUnderNetwork` on, a mounted share root's parent is `Network › <server>` and that host's parent is Network. With the setting off, the share root's parent is This Mac.
- [x] The Up button is disabled on Home, Gallery, This Mac, Network, Trash, Libraries and tag views. Up from search results goes to the scope folder.
- [x] Verified by: ExplorerCoreTests/LocationHierarchyTests (table test with a fake `VolumeSnapshot`), ExplorerCoreTests/BreadcrumbModelTests, AppTests/NavigationE2ETests

### NAV-003 · Display names vs. parsing names (P0)
- [x] With `-AppleLanguages (de)`, the breadcrumb for `/Applications` shows „Programme“ and edit mode shows `/Applications`. With `(en)` the breadcrumb shows "Applications".
- [x] A volume root segment shows the volume name, not the mount path.
- [x] With `view.showFileNameExtensions` on, a file whose Finder "hide extension" flag is set still shows its extension in titles and segments.
- [x] Verified by: ExplorerFileSystemTests/FileItemFactoryTests, AppTests/LocalizationE2ETests

### NAV-004 · True-case canonicalisation of typed paths (P1)
- [x] Typing `/users/<ME>/documents` on APFS (case-insensitive) navigates, and the breadcrumb, title and edit text show `/Users/<me>/Documents`.
- [x] On a case-sensitive test image holding `a` and `A`, typing `a` opens `a`. On an image holding only `Foo` and `FOO`, typing `foo` shows the can't-find sheet.
- [x] Below a `d--x------` ancestor, `KNOWN/FILE.TXT` resolves to the on-disk `known/file.txt` without listing the ancestor.
- [x] Verified by: ExplorerFileSystemTests/PathInfoTests (APFS fixture, case-sensitive `hdiutil` image)

### NAV-005 · Symlinks, aliases and shortcuts during navigation (P1)
- [x] Opening a Finder alias to folder `T` navigates to `T`, and the address bar shows `T`'s path.
- [x] Opening a symlink `Link` → `/tmp/target` keeps `…/Link` in the breadcrumb, and Up returns to the folder that contains `Link`.
- [x] A symlink loop (`a` → `b` → `a`) shows the can't-find sheet within 1 s; the app does not hang.
- [x] `file.openFileLocation` on an alias is titled "Show Original" / „Original zeigen“ and selects the target in its folder.
- [x] Verified by: ExplorerFileSystemTests/LinkResolverTests, AppTests/NavigationE2ETests

### NAV-006 · Packages and bundles (P1)
- [x] Double-click and ↩ on a test `.app` or `.rtfd` launch or open it; the tab does not navigate.
- [x] Show Package Contents navigates inside, and the breadcrumb shows the package segment with its icon.
- [x] Typing `…/Test.app/` or `…/Test.app/Contents` navigates inside; typing `…/Test.app` opens the package.
- [x] Chevron menus of the package's parent folder do not list the package.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerCoreTests/AddressResolverTests, AppTests/NavigationE2ETests

### NAV-007 · Archive paths inside the address bar (P2)
- [x] Typing `<tmp>/a.zip/inner` (fixture zip) shows the entries of `inner` read-only, with an archive segment in the breadcrumb.
- [x] Up from the archive root goes to the folder that contains `a.zip`, and Back/Forward work across archive levels.
- [x] With `files.archives.open` = archiveUtility, typing `<tmp>/a.zip` hands the file to Archive Utility (spied `ApplicationService`).
- [x] Verified by: ExplorerCoreTests/AddressResolverTests, AppTests/NavigationE2ETests

### NAV-008 · Firmlinks and system path normalisation (P0)
- [x] A reveal request for `/System/Volumes/Data/Users/<me>` shows `/Users/<me>` in the breadcrumb and edit text.
- [x] A typed `/tmp` stays `/tmp` in edit text and counts as the same location as `/private/tmp` (no new history entry, tab reuse works).
- [x] Explicitly opening `/System/Volumes/Data` shows that path.
- [x] Verified by: ExplorerFileSystemTests/PathInfoTests

### NAV-009 · Cloud and File Provider roots in the path (P1)
- [x] With a fake cloud root injected, a child folder shows the breadcrumb `iCloud Drive › Projects`, and edit mode shows the physical POSIX path.
- [x] Up from the iCloud Drive root goes to This Mac, and a File Provider domain root is labelled with its display name.
- [x] `go.iCloudDrive` is disabled when the iCloud Drive folder does not exist.
- [ ] Verified by: ExplorerCoreTests/BreadcrumbModelTests, ExplorerCoreTests/LocationHierarchyTests, ExplorerCommandsTests/GoCommandsTests, ExplorerSystemTests/CloudStatusServiceTests, manual: open iCloud Drive on a signed-in Mac and check breadcrumb and edit text

### NAV-G001 · One display/POSIX name rule (`FileNameCodec`) (P0)
- [x] Property test (1,000 random names containing `:` and `/`): `posix(display(x)) == x` and `display(posix(y)) == y`.
- [x] `display("AC:DC.txt") == "AC/DC.txt"`, and display output never contains `:`.
- [x] Renaming through the UI to `AC/DC Live.txt` creates `AC:DC Live.txt` on disk, and no nested folder `AC` appears.
- [x] The source lint test finds no `appending(component:)` or `appendingPathComponent` call with a non-codec argument.
- [x] Verified by: ExplorerCoreTests/FileNameCodecTests, ExplorerFileSystemTests/ColonNameFixtureTests

### NAV-G002 · Name surfaces use the display form (`/`) (P0)
- [x] For fixture `AC:DC.txt`, these all show `AC/DC.txt`: Name column, breadcrumb, tab title, window title, Undo menu title after a rename, Properties title, Quick Look title, AutoSuggest label and accessibility label.
- [x] The item named `:` shows `/` as its name and its POSIX path as tooltip.
- [x] Sorting by name orders `AC-DC`, `AC:DC`, `ACDC` by display string, matching `localizedStandardCompare`.
- [x] Verified by: AppTests/ColonNamesE2ETests, ExplorerCoreTests/FileNameCodecTests

### NAV-G003 · Path surfaces use the POSIX form (`:`) (P0)
- [x] Copy as Path on `Q1:Q2 Folder/in:side.md` puts exactly `"/…/Q1:Q2 Folder/in:side.md"` on the pasteboard, and `string(forType: .string)` is non-nil.
- [x] Edit mode, the full-path title and the tab tooltip path line show `…/Q1:Q2 Folder`.
- [x] Copy Address writes both `public.file-url` and `.string` (checked on a private `NSPasteboard(name:)`).
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests, AppTests/ColonNamesE2ETests

### NAV-G004 · Typed paths and AutoSuggest with colon names (P0)
- [x] Typing `<fixture>/Q1:Q2 Folder` navigates to it, and `AC:DC` and `12:30 Notes` are resolved as relative names, not as schemes.
- [x] Typing `<fixture>/Q1/Q2 Folder` shows the can't-find sheet with a "Go to “Q1/Q2 Folder”" button, which navigates when clicked.
- [x] AutoSuggest after `<fixture>/Q1` shows the label `Q1/Q2 Folder`; accepting inserts `Q1:Q2 Folder/`.
- [x] With drive letters off, `C:` resolves as a relative name.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests, AppTests/AddressBarE2ETests

### NAV-G005 · Rename and new-name rules for `/` and `:` (P0)
- [x] APFS: typing `:` in the rename field is rejected with the popover "A file name can’t contain a colon (:)." / „Ein Dateiname darf keinen Doppelpunkt (:) enthalten.“, and `/` is accepted and stored as `:`.
- [x] exFAT test image: each of `\ / : * ? " < > |` is rejected, and the popover lists only those characters.
- [x] With `files.windowsNameRulesEverywhere` on, `/` is rejected on APFS too.
- [x] A batch-rename rule that produces `12:30` is refused with the "The name “%@” can’t be used." alert, and no file changes.
- [x] Verified by: ExplorerCoreTests/NameValidatorTests, AppTests/ColonNamesE2ETests (APFS fixture and exFAT image)

### NAV-G006 · Search, type-ahead and hit highlighting with colon names (P1)
- [x] Searching `AC/DC` and searching `AC:DC` both return `AC/DC.txt`, on the Spotlight and on the crawler backend.
- [x] The highlight range on the displayed name `AC/DC.txt` is 0..<5.
- [x] Type-ahead `AC:` and `AC/` both select `AC/DC.txt`.
- [x] The generated Spotlight predicate for the term `AC/DC` contains `AC:DC` for `kMDItemFSName`.
- [x] Verified by: ExplorerSearchTests/SearchEngineTests, ExplorerCoreTests/TypeSelectMatcherTests

### NAV-G007 · Colon-name fixture suite and cross-surface tests (P0)
- [ ] The fixture builder creates every listed item (including NFC and NFD `Café:Menü.txt`) in a temporary directory and deletes it afterwards.
- [ ] The exFAT image is created and attached with `hdiutil` without admin rights in CI, and detached at teardown.
- [ ] Every row of the NAV-G007 assertion table has a passing test.
- [ ] Verified by: ExplorerFileSystemTests/ColonNameFixtureTests, AppTests/ColonNamesE2ETests

### NAV-010 · Breadcrumb segments (P0)
- [x] For `/Users/<me>/Documents` the bar shows the segments This Mac, <boot volume>, Users, <me>, Documents, separated by `chevron.right`, with the location icon only before the first segment.
- [x] Clicking the `Users` segment navigates there and adds exactly one history entry; clicking the current segment adds none and reloads the folder.
- [x] Renaming the current folder externally updates the last segment within 1 s.
- [x] The address bar never gets narrower than 200 pt, and dragging the address/search splitter persists `ui.searchField.width` within 140–600 pt.
- [x] Verified by: ExplorerChromeUITests/AddressBarAcceptanceTests, ExplorerChromeUITests/AddressBarTests, ExplorerModelTests/TabModelTests, ExplorerChromeUITests/NavigationButtonsTests, ExplorerCoreTests/BreadcrumbModelTests, AppTests/AddressBarE2ETests

### NAV-011 · Location icon at the left edge of the address bar (P1)
- [x] A click on the location icon enters edit mode with all text selected.
- [x] ⌘-click opens a menu listing the current folder and each ancestor up to the root; choosing one navigates.
- [x] Dragging the icon to another folder creates an alias (with ⌥, a copy), the source folder is never moved, and the drag's operation mask excludes `.move`.
- [x] Dropping the icon into a text field inserts the POSIX path.
- [ ] Verified by: ExplorerChromeUITests/AddressBarTests, manual: drag the location icon into Finder, TextEdit and another folder

### NAV-012 · Chevron subfolder dropdown per segment (P0)
- [x] The chevron after `Users` lists only folders (no files, no packages), in natural order (`Folder 2` before `Folder 10`), with the in-path child in bold.
- [x] Hidden folders appear only while `view.showHiddenItems` is on.
- [x] A fixture folder with 1,200 subfolders lists 1,000 plus "Show All in “%@”" / „Alle in „%@“ anzeigen“.
- [x] A write-only segment's menu shows only the disabled "Contents not visible" / „Inhalt nicht sichtbar“.
- [x] ⌘-choosing an item opens a new tab, and the keyboard (arrows, ↩, ⎋, type-select) works inside the menu.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests (chevronMenusListSubfoldersInNaturalOrder, hiddenFoldersOnlyWithShowHiddenItems, largeFoldersListAThousandEntriesAndShowAll, writeOnlyFoldersShowContentsNotVisible), ExplorerChromeUITests/AddressBarAcceptanceTests.choosingAChevronItemPushesAndCommandChoosingOpensATab, AppTests/AddressBarE2ETests

### NAV-013 · Root chevron / namespace root dropdown (P1)
- [x] The root chevron lists Home, Gallery, cloud roots, This Mac, home folder, Desktop, Documents, Downloads, Applications, the mounted volumes, Network and Trash, in that order.
- [x] Libraries appears only while `navigation.pane.showLibraries` is on, and turning off `navigation.pane.showNetwork` removes Network.
- [x] With an overflowing path, the collapsed ancestors appear above a separator, root first.
- [x] Verified by: ExplorerCoreTests/BreadcrumbModelTests, ExplorerChromeUITests/AddressBarTests

### NAV-014 · Overflow collapse for long paths (P0)
- [x] With a 12-level fixture path in a 700 pt wide window, the leftmost segments collapse into an `…` button and the current folder stays visible.
- [x] The `…` menu lists the collapsed ancestors root first, followed by the root items.
- [x] A 200-character current folder name is truncated in the middle, and resizing the window re-expands segments.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests.longPathsCollapseIntoTheOverflowButton (layout at fixed widths), ExplorerCoreTests/BreadcrumbModelTests (overflowCollapsesAncestorsFromTheLeft, overflowAndRootMenus), make snapshots (en/de)

### NAV-015 · Click empty area to edit (P0)
- [x] A click on the empty area right of the last segment enters edit mode with the full path selected, and a click on a segment navigates instead.
- [x] The cursor over the empty area is the I-beam.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests, AppTests/AddressBarE2ETests

### NAV-016 · Middle-click / ⌘-click on a segment opens a new tab (P1)
- [x] Middle-click and ⌘-click on a segment each open that folder in a new tab, and ⌥⌘-click opens a new window.
- [x] With `general.tabs.openInBackground` off (default) the new tab becomes active, with it on the current tab stays active, and holding ⇧ inverts either case.
- [x] The segment tooltip shows the POSIX path and "⌘-click opens in a new tab" / „⌘-Klick öffnet in einem neuen Tab“.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests, AppTests/AddressBarE2ETests

### NAV-017 · Address bar and segment context menu (P1)
- [x] A secondary click on a segment shows exactly the Appendix A §5.20 items in order, and "Open Folder Location" is absent on the current segment.
- [x] Copy Address from the `Users` segment copies `/Users`, not the current folder.
- [x] The edit-mode menu ends with "Paste and Go"; German titles match Appendix A („Adresse kopieren“, „Adressleistenverlauf löschen“).
- [x] Verified by: ExplorerChromeUITests/AddressBarTests, ExplorerCoreTests/CommandCatalogTests

### NAV-018 · Copy Address / Copy Address as Text / Copy as Path (P0)
- [x] Copy Address on `/Users/<me>/Documents` writes a file URL and the string `/Users/<me>/Documents`, and pasting in another MacExplorer folder copies the folder (the original stays).
- [x] Copy Address as Text writes only the string; on the Trash it writes "Trash" / „Papierkorb“.
- [x] ⇧⌘C with two selected items writes both quoted paths separated by `\n`. With no selection it writes the current folder's path. The formats plain, shellEscaped and fileURL produce `/a b`, `/a\ b` and `file:///a%20b`.
- [x] In the Finder preset, ⌥⌘C is Copy as Path and ⇧⌘C is Go ▸ This Mac.
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests (private pasteboard), AppTests/AddressBarE2ETests

### NAV-019 · Drag and drop onto breadcrumb segments (P0)
- [x] Dropping a file from the current folder onto an ancestor segment on the same volume moves it; from another volume it copies. ⌥ forces copy, ⌘ forces move, ⌥⌘ creates an alias, and ⌘Z undoes the move.
- [x] The drop description reads "Move to “Users”" / „Nach „Users“ verschieben“ during the hover.
- [x] Dropping a folder onto its own segment, or onto This Mac, Network or Home, is refused without a highlight; the Trash segment moves the item to the (fake) Trash.
- [x] With `files.drag.springLoadedFolders` off (default), hovering a segment for 2 s does not navigate; with it on, it navigates after the system delay.
- [x] Dropping a file onto the parent segment moves it into the parent folder; the hovered segment is highlighted.
- [x] Segments of Home, This Mac, Network and search locations refuse the drop.
- [ ] Verified by: ExplorerChromeUITests/AddressBarAcceptanceTests, ExplorerDesignTests/ContextMenuSystemContentTests, ExplorerModelTests/SpringSessionCoordinatorTests, ExplorerChromeUITests/AddressBarTests, manual: drag from Finder onto a segment on another volume

### NAV-020 · Dragging the location icon or a segment out (P2)
- [x] Dragging the `Users` segment onto the navigation pane's Quick access section pins `/Users`.
- [x] A mouse-down with less than 3 pt of movement followed by mouse-up navigates and starts no drag.
- [ ] Verified by: ExplorerChromeUITests/AddressBarTests, manual: drag a segment into Terminal and check the inserted path

### NAV-021 · Cloud status indicator in the address bar (P2)
- [x] For a fake cloud location whose status is "uploading", the trailing indicator shows `icloud.and.arrow.up`; for local folders there is no indicator.
- [x] Clicking it opens a popover with the state text; for iCloud Drive it includes "Manage iCloud Storage…", which opens System Settings.
- [x] The indicator's VoiceOver label reads "Sync status: <state>" / „Synchronisierungsstatus: <state>“.
- [ ] Verified by: ExplorerChromeUITests/AddressBarTests, manual: iCloud Drive folder on a signed-in Mac

### NAV-022 · Loading indicator and stop (P1)
- [x] A fake lister that delays 1 s shows the progress line and the Stop button after 300 ms. A lister that finishes in 100 ms shows neither.
- [x] ⌘. or ⎋ in the list, or the Stop button, cancels the enumeration: the already delivered items stay and no more arrive.
- [x] Navigating elsewhere while loading cancels the first enumeration; its late batches are not shown.
- [x] Verified by: ExplorerModelTests/TabModelTests, AppTests/NavigationE2ETests

### NAV-030 · Entering edit mode (P0)
- [x] ⌘L, the Go ▸ Edit Address item, a click on the empty area and F4 each enter edit mode with the whole text selected, and the segments are hidden.
- [x] ⇧⌘G opens the Go to Folder sheet: typing `~/Documents` and ↩ navigates, ⎋ closes the sheet without navigating, and the committed text appears in the typed-path history.
- [x] While the field edits, ⌘C copies text and does not copy files.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests, ExplorerDialogsUITests/GoToFolderSheetTests, AppTests/AddressBarE2ETests

### NAV-031 · Edit-mode text content (P0)
- [x] The edit text is `/Users/<me>/Documents` for that folder, "This Mac" / „Dieser Mac“ for This Mac, and "Trash" / „Papierkorb“ for Trash.
- [x] A mounted SMB share shows `smb://server/share/sub` by default and `\\server\share\sub` with `navigation.addressBar.networkPathStyle` = unc.
- [x] With `navigation.abbreviateHome` on, the home folder's edit text is `~/Documents`; off (default), it is the full path.
- [x] Search results show a `macexplorer://search?` URI.
- [x] Verified by: ExplorerCoreTests/BreadcrumbModelTests

### NAV-032 · Commit, cancel and alternate commits (P0)
- [x] ↩ on a valid folder path navigates, ⌘↩ opens it in a new tab and ⌥⌘↩ in a new window.
- [x] ⌥↩ on a file path selects the file in its folder and does not open it.
- [x] With the suggestion list open, the first ⎋ closes the list and the second restores the breadcrumb and the original path; clicking into the item list also reverts.
- [x] After a can't-find error the field is still in edit mode with the typed text selected.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests, AppTests/AddressBarE2ETests

### NAV-033 · Input normalisation (P0)
- [x] Table test: `  /tmp/x\n` → `/tmp/x`; `"/tmp/x"`, `'/tmp/x'`, `“/tmp/x”` and `„/tmp/x“` → `/tmp/x`; `file:///tmp/a%20b` → `/tmp/a b`; `/tmp//x` → `/tmp/x`; `/tmp/x/` → `/tmp/x` (trailing slash flag set); `/tmp/a/../b` → `/tmp/b`.
- [x] `/tmp/a\ b` resolves to `/tmp/a b` only when `/tmp/a\ b` does not exist; a file literally named `a\ b` wins.
- [x] `smb://server//share` keeps the `//` after the scheme.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-034 · Text editing keys in the address field (P1)
- [x] With the caret at the end of `/Users/me/Documents`, ⌥⌫ leaves `/Users/me/`, and a second ⌥⌫ leaves `/Users/`.
- [x] ⌘←, ⌘→, ⌥←, ⌥→, ⌘A and ⌘Z behave as in any macOS text field.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests

### NAV-035 · Paste and Go (P2)
- [x] With `/tmp` on the pasteboard, "Paste and Go" / „Einsetzen und öffnen“ navigates to `/tmp` and records it in the typed-path history.
- [x] With an image on the pasteboard, the item is disabled.
- [x] The command has no default key binding.
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests, ExplorerCoreTests/CommandCatalogTests

### NAV-036 · Optional "always show text path" mode (P2)
- [x] With `navigation.addressBar.style` = text, the bar shows the editable path permanently with no segments, and navigating updates the text.
- [x] ⎋ restores the current location's text; dropping an item onto the field is refused.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests

### NAV-040 · Absolute paths (P0)
- [x] `/`, `~`, `~/Documents` and `~<otheruser>` (existing test user or fake resolver) navigate to the right folders.
- [x] An absolute path to a file opens it (NAV-046), and a missing path shows the can't-find sheet.
- [x] `\\?\C:\x` shows the can't-find sheet.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-041 · Relative paths (P0)
- [x] In `<tmp>/a`, typing `b/c` opens `<tmp>/a/b/c`; `..` opens `<tmp>`; `../..` goes up two levels; `.` reloads without a history entry.
- [x] From This Mac, `Documents` resolves to `~/Documents`.
- [x] In `/` with a German UI, `Programme` resolves to `/Applications`.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-042 · Environment variables (P1)
- [x] `%APPDATA%` → `~/Library/Application Support`, `%TEMP%` → `NSTemporaryDirectory()`, `%PROGRAMFILES%` → `/Applications`, `%USERPROFILE%\Desktop` → `~/Desktop` (backslash accepted after a Windows variable).
- [x] `$HOME/x` and `${HOME}/x` expand from the environment, and `%appdata%` (lower case) expands too.
- [x] `%UNKNOWN%` stays literal and produces the can't-find sheet.
- [x] AutoSuggest shows the expansion line "→ …" for `%APPDATA%`.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests (injected environment)

### NAV-043 · `shell:` commands (P1)
- [x] Every row of the NAV-043 table resolves to its target (table test with a fake file system), and `shell:downloads` works case-insensitively.
- [x] `shell:Downloads/sub` opens `~/Downloads/sub`, and `shell:My Music` opens `~/Music`.
- [x] `shell:Cookies` shows the can't-find sheet with the hint "This Windows folder has no equivalent on the Mac." / „Dieser Windows-Ordner hat auf dem Mac keine Entsprechung.“
- [x] Typing `shell:` lists the names in AutoSuggest.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests, AppTests/AddressBarE2ETests

### NAV-044 · CLSID / `::{GUID}` locations (P2)
- [x] `::{20D04FE0-3AEA-1069-A2D8-08002B30309D}` opens This Mac, `shell:::{645FF040-5081-101B-9F08-00AA002F954E}` opens Trash, and the Home and Gallery GUIDs open Home and Gallery.
- [x] Lower-case GUIDs work, and the God Mode GUID shows the can't-find sheet.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-045 · Namespace display names as input (P1)
- [x] With an English UI, `this pc`, `Recycle Bin` and `trash` open This Mac, Trash and Trash. With a German UI, `Papierkorb`, `Dieser Mac` and `Schreibtisch` open Trash, This Mac and `~/Desktop`.
- [x] `Recents` opens Home with the Recent section focused.
- [x] If the current folder contains a child named `Network`, typing `Network` opens the child.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests, AppTests/LocalizationE2ETests

### NAV-046 · Typing a file path opens the file (P1)
- [x] Typing a `.txt` path and ↩ opens it in the default app (spied `ApplicationService`), the tab location is unchanged and the breadcrumb returns.
- [x] The path is added to the typed-path history.
- [x] A file type without a default app shows the Choose Application sheet.
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests, AppTests/AddressBarE2ETests

### NAV-047 · Typing a program name launches it in the current folder (P1)
- [x] `cmd`, `wt` and `terminal` open the `integrations.terminalApp` app with the current folder (spied `TerminalLauncher`).
- [x] `notepad` launches TextEdit and `calc` launches Calculator, and `regedit` shows the can't-find sheet with the hint.
- [x] `ls -la` writes a `.command` file (mode 0700) containing `cd -- '<folder>' && ls -la` and opens it with the terminal app.
- [x] The first AutoSuggest row for `ls` reads "Run “ls” in Terminal" / „„ls“ im Terminal ausführen“.
- [ ] Verified by: ExplorerCommandsTests/AddressCommandsTests, ExplorerSystemTests/TerminalLauncherTests, manual: type `zsh` in the address bar and confirm Terminal opens at the current folder

### NAV-048 · Typing URLs (P1)
- [x] `https://example.com` and `www.example.com` are opened by the default browser (spy), and the tab does not navigate.
- [x] `smb://server/share/sub` goes through `NetworkMounter` (fake) and then navigates to `<mount>/sub`.
- [x] `ftp://host` is handed to the default handler with the FTP note, and a scheme without a handler shows the can't-find sheet.
- [x] `mailto:a@b.c` opens the mail handler (spy).
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests, ExplorerCoreTests/AddressResolverTests

### NAV-049 · UNC paths and network addresses (P1)
- [x] `\\server\share\sub\dir` resolves to `.mount(smb://server/share, innerPath: "sub/dir")`, and an already mounted share (fake snapshot) navigates without mounting.
- [x] While mounting, the sheet "Connecting to “server”…" / „Verbindung zu „server“ wird hergestellt …“ is shown, and Cancel aborts the mount.
- [x] `\\server` opens `Network › server`, whose shares are parsed from a recorded `smbutil view` output fixture.
- [x] An unreachable server shows "MacExplorer can’t find “\\server”."
- [ ] Verified by: ExplorerCoreTests/AddressResolverTests, ExplorerSystemTests/NetworkMounterTests, manual: connect to a real SMB server by UNC path

### NAV-050 · `search-ms:` and app-specific URIs (P2)
- [x] `macexplorer://search?query=report&scope=%2Ftmp` opens search results for "report" scoped to `/tmp`.
- [x] `search-ms:query=report&crumb=location:C:\Users` with drive letters on (C: = `/`) scopes to `/Users`.
- [x] Edit mode on those results shows the `macexplorer://search?…` URI, and entering that URI reproduces the search.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-051 · Input resolution order (P0)
- [x] A table test with at least 60 inputs asserts the exact `Resolution` case for each pipeline step, including precedence: a child named `Trash` beats the Trash location, `shell:x` beats a child named `shell:x` unless `./` is used, an existing absolute path beats a program name.
- [x] `Resolution` values are produced without touching the real file system (injected fake).
- [x] The first AutoSuggest row names the action ("Open Folder", "Open with TextEdit", "Run in Terminal", "Open in Safari") and matches what ↩ then does.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests, AppTests/AddressBarE2ETests

### NAV-052 · "Can't find" error (P0)
- [x] An unknown input shows a sheet (not an app-modal alert) with "MacExplorer can’t find “xyz”." / „MacExplorer kann „xyz“ nicht finden.“ and "Check the spelling and try again." / „Überprüfe die Schreibweise und versuche es erneut.“
- [x] Typing `Documnts` in the home folder offers "Go to “Documents”", which navigates.
- [x] ↩ and ⎋ dismiss the sheet, and the field keeps the text selected.
- [x] Verified by: ExplorerDialogsUITests/ConfirmationDialogsTests.cantFindOffersTheCloseMatch, AppTests/AddressBarE2ETests, AppTests/LocalizationE2ETests

### NAV-053 · Windows-style drive-letter paths (optional) (P2)
- [x] With `advanced.interpretDriveLetters` off (default), `C:\Users` does not resolve as a drive path.
- [x] With it on, `C:\Users` opens `/Users`, `C:` opens `/`, an assigned `E:` opens that volume's root, and an unassigned letter without volumes shows the can't-find sheet.
- [x] Verified by: ExplorerCoreTests/AddressResolverTests

### NAV-060 · AutoSuggest dropdown while typing (P0)
- [x] Typing `<tmp>/fo` in a fixture with `folder`, `food.txt` and `bar` lists `folder` before `food.txt` and not `bar`, with at most 12 rows.
- [x] ↓ puts the row's text into the field, ↩ goes, ⌘↩ opens it in a new tab and ⎋ closes the list; after choosing a row the list is closed.
- [x] Hidden children appear only with `view.showHiddenItems` on or when the partial component starts with `.`.
- [x] Typing into a TCC-protected or no-access folder shows no prompt and no error.
- [x] VoiceOver receives the announcement "%lld suggestions".
- [x] Verified by: ExplorerChromeUITests/AddressBarAcceptanceTests, ExplorerChromeUITests/AddressBarTests, AppTests/AddressBarE2ETests

### NAV-061 · Inline AutoComplete (P2)
- [x] With `navigation.addressBar.inlineCompletion` on, typing `<tmp>/fol` shows `der` appended and selected; → accepts, and continuing to type replaces it.
- [x] After ⌫ nothing is appended; with the setting off (default) nothing is ever appended.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests

### NAV-062 · Typed-path history (P1)
- [x] After 26 distinct committed inputs the store holds 25, newest first; re-entering an existing one moves it to the top without duplicating it.
- [x] Navigation by clicking, buttons or the navigation pane adds nothing, and a failed input adds nothing.
- [x] A commit in window A appears in window B's history list without relaunch, and the history survives relaunch.
- [x] With `privacy.saveAddressHistory` off, commits are not recorded.
- [x] Verified by: ExplorerStoresTests/AddressHistoryStoreTests, AppTests/AddressBarE2ETests

### NAV-063 · History dropdown button and F4 (P1)
- [x] F4, ⌥↓ in the field and the trailing ▾ button each open the list with the history (newest first) and a "Recent Folders" / „Benutzte Ordner“ section.
- [x] F4 pressed again closes the list; choosing an entry navigates.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests.historyAndRecentFoldersFeedTheDropdown, ExplorerChromeUITests/AddressBarAcceptanceTests.theHistoryDropdownHasRecentFoldersAndChoosingNavigates, AppTests/AddressBarE2ETests

### NAV-064 · Deleting address-bar history and clearing MacExplorer history (P1)
- [x] "Delete Address Bar History" empties the typed-path history immediately, and F4 then shows no history rows.
- [x] ⌦ on a highlighted history row removes only that entry.
- [x] "Clear MacExplorer History…" / „MacExplorer-Verlauf löschen …“ shows a confirmation sheet that names what is cleared and what is kept (Appendix B §B.1.4); Cancel changes nothing, and ⌥-click skips the sheet.
- [x] Confirming empties typed paths, Recent Folders, frequent folders and their "Remove from List" exclusions, and search history, but keeps pins, favorites, tags, saved searches and open tabs' Back/Forward lists.
- [x] Confirming sets the recents baseline to the (injected) clock's current time: a file whose fake `kMDItemLastUsedDate` is older disappears from Home ▸ Recent and stays hidden after relaunch, and opening it again brings it back.
- [x] Confirming calls `NSDocumentController.shared.clearRecentDocuments(nil)` exactly once (spy), and the Dock menu (`applicationDockMenu(_:)`) then lists no recent folders.
- [x] Confirming empties the reopen-closed-tab stack: with two closed tabs on it beforehand, Reopen Closed Tab (⇧⌘T) is disabled afterwards and pressing ⇧⌘T reopens nothing.
- [x] "Clear Menu" in Go ▸ Recent Folders empties that menu.
- [x] Verified by: ExplorerCommandsTests/AddressCommandsTests, ExplorerStoresTests/RecentItemsStoreTests, ExplorerModelTests/ClosedItemStackTests, AppTests/HistoryE2ETests

### NAV-065 · AutoSuggest on/off setting (P2)
- [x] With `navigation.addressBar.suggestions` off, typing shows no list, while F4 still shows the stored history.
- [x] Switching the setting takes effect in open windows without relaunch.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests.turningSuggestionsOffStillShowsTheHistory

### NAV-066 · Tab completion in the address field (optional) (P2)
- [x] With `navigation.addressBar.tabCompletion` on and children `project-a` and `project-b`, typing `pro` + ⇥ gives `project-`, and a second ⇥ gives `project-a`.
- [x] With the setting off (default), ⇥ moves focus out of the field.
- [x] Verified by: ExplorerChromeUITests/AddressBarTests

### NAV-070 · Back (P0)
- [x] After A → B, ⌘[ returns to A with A's selection restored; the Back button and the Go ▸ Back item are disabled when the back stack is empty.
- [x] ⌘← in the item list goes back, but in the address or rename field it moves the caret.
- [x] With a German keyboard layout, the Go menu shows the chord as ⌘Ö and pressing ⌘Ö goes back.
- [x] In the Finder preset, ⌘[ and ⌘←[L] go back and ⌫ does nothing.
- [x] Verified by: ExplorerCommandsTests/GoCommandsTests, AppTests/HistoryE2ETests, ExplorerModelTests/TabModelTests, AppTests/NavigationE2ETests, ExplorerCoreTests/CommandCatalogTests, ExplorerModelTests/KeyBindingRegistryTests, ExplorerChromeUITests/NavigationButtonsTests

### NAV-071 · Forward (P0)
- [x] After A → B, Back, ⌘] returns to B; the button is disabled when the forward stack is empty.
- [x] ⌘→ in the item list goes forward.
- [x] Verified by: ExplorerCommandsTests/GoCommandsTests, AppTests/HistoryE2ETests

### NAV-072 · Up (P0)
- [x] ⌘↑ from `<tmp>/a/b` opens `<tmp>/a` with `b` selected and scrolled into view, and adds one history entry.
- [x] Up is disabled on This Mac, Home and Trash.
- [x] ⌃⌘↑ opens the parent in a new tab with the child selected; the current tab is unchanged.
- [x] Verified by: ExplorerCommandsTests/GoCommandsTests, AppTests/NavigationE2ETests

### NAV-073 · Refresh (P0)
- [x] ⌘R and F5 re-enumerate: a file created behind the watcher's back (fake watcher disabled) appears. The selection and scroll offset are kept, and no history entry is added.
- [x] While a load takes longer than 300 ms, the Refresh button shows Stop (`xmark`).
- [x] In the Finder preset, ⌥⌘R refreshes and ⌘R is Open File Location.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests.refreshReloadsAndStopNeedsALoad, ExplorerModelTests/NavigationAcceptanceTests.refreshShowsFilesCreatedBehindTheWatchersBackAndKeepsTheView, ExplorerChromeUITests/NavigationButtonsTests.refreshTurnsIntoStopWhileALocationLoads, AppTests/NavigationE2ETests

### NAV-074 · Recent locations list (history menu) (P1)
- [x] After A → B → C → D, pressing and holding Back for 0.5 s lists C, B, A; right-click on Back shows the same list.
- [x] Choosing B from that list opens B, and Forward then lists C and D (neither stack is truncated).
- [x] Go ▸ History shows the forward entries above, the current entry with a check mark and the back entries below, at most 15 per direction.
- [x] ⌘-choosing an entry opens it in a new tab.
- [x] Verified by: ExplorerChromeUITests/NavigationButtonsTests, AppTests/HistoryE2ETests

### NAV-075 · Button states and tooltips (P1)
- [x] After Downloads → Documents, the Back tooltip reads "Back to “Downloads” (⌘[)"; with a German UI and German layout it reads „Zurück zu „Downloads“ (⌘Ö)“.
- [x] The Up tooltip names the parent, and the Refresh tooltip reads "Refresh “Documents” (⌘R)" / „„Dokumente“ aktualisieren (⌘R)“.
- [x] Each button exposes `accessibilityLabel` = title and `accessibilityHelp` = destination.
- [x] Verified by: ExplorerChromeUITests/NavigationButtonsTests, AppTests/LocalizationE2ETests

### NAV-076 · Go menu (P0)
- [x] Every item listed in the NAV-076 table is in the Go menu in Appendix A §4 order, with the Windows-preset keys shown (⌥⇧⌘H Home, ⇧⌘H Home Folder, ⇧⌘D, ⇧⌘O, ⌥⌘L, ⇧⌘A, ⇧⌘U, ⇧⌘L, ⇧⌘I, ⇧⌘K, ⇧⌘B, ⇧⌘F, ⇧⌘R, ⇧⌘G, ⌘L, ⌘K).
- [x] Each destination command navigates the active tab to its target, verified against fake home and volume roots.
- [x] Go ▸ iCloud Drive is disabled when the iCloud Drive folder is absent.
- [x] German menu title „Gehe zu“ with the Appendix A German item titles.
- [x] Verified by: ExplorerCommandsTests/GoCommandsTests, ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/MenuLayoutTests, AppTests/NavigationE2ETests

- [ ] NAV-077 → see DEV-128

### NAV-080 · Per-tab navigation history semantics (P0)
- [x] Pure tests: push clears the forward stack; back and forward move the cursor; `jump(to:)` keeps both stacks; pushing the location already shown adds nothing.
- [x] With 150 pushes, the back stack holds 100 entries (the oldest are dropped).
- [x] `replaceCurrent` changes the current entry without touching either stack.
- [x] Two tabs in one window have independent histories.
- [x] Verified by: ExplorerCoreTests/NavigationHistoryTests, AppTests/HistoryE2ETests

### NAV-081 · View-state restoration on Back/Forward/Up (P0)
- [x] In a folder of 5,000 items, selecting item 4,000, scrolling to it, opening a subfolder and pressing ⌘[ restores the selection of item 4,000 and the same first visible row.
- [x] If the selected item was deleted meanwhile, its neighbour in sort order is selected.
- [x] A column filter set in folder A is active again after A → B → Back.
- [x] After Up, the folder the user came from is selected, focused and centred.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerBrowserUITests/BrowserViewControllerTests, AppTests/HistoryE2ETests

### NAV-082 · History entries for search results and virtual locations (P1)
- [x] Searching "rep" and then refining to "report" leaves exactly one search entry, and Back goes to the scope folder.
- [x] Forward after that Back re-runs "report".
- [x] Home → This Mac → Trash → Back → Back visits This Mac and then Home.
- [x] Verified by: ExplorerModelTests/TabModelTests, AppTests/HistoryE2ETests

### NAV-083 · History on duplicate tab, move tab and restart (P1)
- [x] Duplicate Tab gives a tab whose Back and Forward lists equal the original's.
- [x] A tab dragged to a new window keeps its Back list.
- [x] After quit and relaunch with `general.restoreTabHistory` on, each tab has its Back list (at most 20 entries); with it off, only the current location.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerStoresTests/SessionStoreTests, AppTests/HistoryE2ETests

### NAV-084 · History entries whose location has disappeared (P1)
- [x] Deleting folder A and then pressing Back from B shows the banner "“A” no longer exists." / „„A“ ist nicht mehr vorhanden.“ and lands on the entry before A; no modal alert appears.
- [x] If A was renamed to A2, Back opens A2 and the entry shows A2.
- [x] An entry on an unmounted volume is kept and shows the Location-not-available sheet with Reconnect.
- [x] Verified by: ExplorerModelTests/TabModelTests, AppTests/HistoryE2ETests

### NAV-G010 · Spring session: revert on cancel, stay on drop (P0)
- [x] With spring-loading on, dragging a file from A, springing into B/C and pressing ⎋ returns the tab to A with the dragged file still selected.
- [x] The same drag released outside the window, or over a read-only folder, also returns to A.
- [x] Dropping in B/C keeps the tab in B/C; a drop whose conflict dialog is then cancelled also stays in B/C.
- [x] A drag from another app (synthesised drag session) that ends outside the window reverts within 200 ms.
- [x] Verified by: ExplorerModelTests/SpringSessionCoordinatorTests, ExplorerModelTests/SpringAcceptanceTests

### NAV-G011 · History for spring navigation (one entry or none) (P0)
- [x] Revert: `back` and `forward` are identical before and after.
- [x] Commit A → B → B/C: exactly one new back entry (A); Up from B/C goes to B.
- [x] Commit whose final location equals the origin: no entry. A chain of only spring-Back hops commits as `goBack(n)` and keeps the forward stack.
- [x] Recent Folders and frequent folders record only B/C, once.
- [x] Verified by: ExplorerCoreTests/NavigationHistoryTests, ExplorerStoresTests/RecentItemsStoreTests

### NAV-G012 · Leaving the window, other tabs, other windows, navigation pane expansion (P1)
- [x] Leaving the window for less than the spring delay and re-entering continues the session (no revert); staying out longer reverts.
- [x] Hover-switching from tab 1 to tab 2 and cancelling reselects tab 1; dropping in tab 2 keeps tab 2 selected and reverts every other touched tab.
- [x] Navigation pane nodes expanded by hover are collapsed after the drag ends, with or without a drop.
- [x] No spring action ever creates a tab or a window.
- [x] Verified by: ExplorerModelTests/SpringSessionCoordinatorTests, ExplorerChromeUITests/NavigationPaneTests

### NAV-G013 · Spring-loaded Back, Forward and Up buttons (P2)
- [x] With spring-loading on, hovering the Back button during a drag performs a provisional Back; cancelling reverts it.
- [x] Back does not spring when the back entry is the Trash or a search, or when the button is disabled.
- [ ] Verified by: ExplorerChromeUITests/NavigationButtonsTests, manual: drag a file over Back and Up with spring-loading on

### NAV-G014 · Spring targets, triggers and defaults (reconciliation) (P1)
- [x] With defaults (`files.drag.springLoadedFolders` off), hovering a folder item or segment does not navigate, but hovering a tab switches to it and hovering a navigation pane node expands it.
- [x] With `accessibility.springLoading` = off, nothing springs on hover; with spaceBarOnly, only Space (during an own drag) springs.
- [x] The Trash, Home, search results, packages, unmounted network items and write-only folders never spring. A write-only folder still accepts the drop with the warning.
- [x] Moving between two rows of the Details view restarts the delay (`resetSpringLoading` observed).
- [x] Verified by: ExplorerModelTests/SpringSessionCoordinatorTests, ExplorerBrowserUITests/SpringRestartTests, ExplorerModelTests/SpringAcceptanceTests

### NAV-090 · Keyboard shortcut map (navigation) (P0)
- [x] The catalog integrity test confirms each chord of the NAV-090 table for its Command ID in the Windows preset, and the Finder-preset differences (⌫ unbound, ⌘R/⌥⌘R swap, ⇧⌘C/⌥⌘C swap).
- [x] No navigation binding uses ⌥ + an arrow or ⌥ + a letter; no chord is on the reserved list.
- [x] Help ▸ Keyboard Shortcuts lists every row with its Windows equivalent, in English and German.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/ReservedChordsTests, AppTests/KeyboardShortcutsWindowE2ETests

### NAV-091 · Backspace = Back (P0)
- [x] In the item list, ⌫ goes back; in the rename, address and search fields it deletes a character.
- [x] With `keyboard.deleteKeyAction` = nothing (Finder preset default), ⌫ in the list does nothing.
- [x] ⌫ never moves an item to the Trash in any preset or setting.
- [x] Verified by: ExplorerBrowserUITests/BrowserViewControllerTests, ExplorerCoreTests/EffectiveShortcutResolverTests, ExplorerCoreTests/KeyBindingPresetTests, ExplorerBrowserUITests/KeyInputRoutingTests, AppTests/NavigationE2ETests

### NAV-092 · F6 / Tab focus cycling (P1)
- [x] With all panes visible, pressing F6 eight times moves focus through tab strip, address bar, search field, command bar, navigation pane, content, details/preview pane and status bar, and back to the tab strip; ⇧F6 reverses the order.
- [x] Hidden areas (for example the navigation pane) are skipped.
- [x] Window ▸ Move Focus to Next Pane / „Fokus in nächsten Bereich bewegen“ does the same as F6.
- [x] With macOS Keyboard navigation on, ⇥ reaches every control in the navigation bar.
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, ExplorerChromeUITests/WindowPanesTests, ExplorerCommandsTests/WindowCommandsTests, AppTests/MainMenuE2ETests

### NAV-093 · Type-ahead find in the item list (P0)
- [x] Typing `rep` within 1 s selects the first item starting with "rep" (case-insensitive) in display order; after 1.2 s typing `a` starts a new search.
- [x] Pressing `r` three times cycles through the items starting with "r".
- [x] German layout: typing ⌥L selects an item starting with "@"; `é` and `e` match each other.
- [x] With `view.typingInList` = typeIntoSearchBox, typing `r` puts "r" into the focused search field.
- [x] Space with an empty buffer opens Quick Look; during typing it is appended.
- [x] Verified by: ExplorerCoreTests/TypeSelectMatcherTests, ExplorerBrowserUITests/TypeSelectControllerTests

- [x] NAV-094 → see VIEW-184

### NAV-095 · Keyboard access to the breadcrumb bar (P1)
- [x] With Full Keyboard Access on, focus on the breadcrumb, → moves to the next segment, ↩ navigates to it and ↓ opens its subfolder menu.
- [x] With Full Keyboard Access off, F6 into the address bar enters edit mode.
- [ ] Verified by: ExplorerChromeUITests/AddressBarAcceptanceTests.withFullKeyboardAccessArrowsMoveReturnNavigatesAndDownOpensTheMenu, ExplorerChromeUITests/ExplorerWindowControllerTests.f6VisitsTheStripTheAddressBarTheSearchFieldAndTheContent, manual: VoiceOver + Full Keyboard Access pass over the address bar

### NAV-100 · Mouse Back/Forward buttons (P0)
- [x] A synthesised `otherMouseUp` with `buttonNumber` 3 over the content goes back, and 4 goes forward.
- [x] Over an attached sheet the event does nothing.
- [ ] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, manual: 5-button mouse

### NAV-101 · Trackpad and Magic Mouse swipe navigation (P1)
- [x] With "Swipe between pages" on, a two-finger swipe right in the content goes back, and a swipe left goes forward.
- [x] With an empty back stack the swipe does not navigate; with Reduce Motion on, no slide animation plays.
- [ ] Verified by: ExplorerBrowserUITests/BrowserViewControllerTests (swipe decision logic), manual: trackpad and Magic Mouse

### NAV-102 · Opening folders: same window, new tab, new window (P1)
- [x] With the default `general.browseFolders` = sameWindow, double-click and ↩ on a folder navigate the current tab; ⌘-double-click opens a new tab, and ⌥⌘-double-click a new window.
- [x] With newWindow, double-click opens a window and ⌥⌘-double-click opens in the same tab.
- [x] With `general.clickItems` = singleClick, one click opens a folder.
- [x] Opening 16 selected items asks for confirmation first.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, AppTests/NavigationE2ETests

### NAV-110 · Window and tab title; full path in the title bar (P1)
- [x] In `~/Downloads` the tab label and `NSWindow.title` are "Downloads"; on This Mac they are "This Mac" / „Dieser Mac“.
- [x] With `view.fullPathInTitle` on, both are `/Users/<me>/Downloads` (colon form for colon names), and the tab label truncates at the head.
- [x] Two windows on folders named `src` get distinguishable window titles (TABS-G18).
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, AppTests/ColonNamesE2ETests

- [ ] NAV-111 → see TAB-021

### NAV-112 · Window title with tab count (P2)
- [x] A window with 3 tabs has `NSWindow.title` equal to the active tab's title, with no count, in the Window menu and Mission Control.
- [x] Switching the active tab changes `NSWindow.title` to the new tab's title, and Window ▸ Go to Tab lists all 3 tabs.
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests

### NAV-113 · Title-bar proxy icon and path menu (P1)
- [x] `NSWindow.representedURL` equals the current folder, and is nil on Home, This Mac and Trash.
- [x] ⌘-click on the address bar's location icon shows the path menu, and choosing an ancestor navigates.
- [x] Dragging the location icon offers only copy and link operations.
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, ExplorerChromeUITests/AddressBarTests

### NAV-120 · "Open MacExplorer to" start location (P0)
- [x] With the default `general.startLocation` = home, ⌘T opens Home. Each other value (thisMac, homeFolder, desktop, documents, downloads, iCloudDrive, custom) opens its location.
- [x] A custom folder that was deleted falls back to Home.
- [x] The Settings row reads "Open MacExplorer to:" / „MacExplorer öffnen für:“ with the values of Appendix B.
- [x] Verified by: ExplorerModelTests/AppModelTests, ExplorerModelTests/NavigationAcceptanceTests, ExplorerModelTests/StartLocationResolverTests, ExplorerCommandsTests/TabCommandsTests

### NAV-121 · New window / new tab start locations (P0)
- [x] ⌘N while in `<tmp>/a` opens a new window at `<tmp>/a` (default `general.newWindowOpens` = currentFolder); with startLocation it opens the start location.
- [x] ⌘T and the `+` button open the start location (default); with `general.newTabOpens` = currentFolder they open the current folder.
- [x] With all windows closed, clicking the Dock icon opens a window at the start location.
- [x] The new window and tab have empty Back lists.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerCommandsTests/FileCommandsTests, ExplorerModelTests/WindowModelTests, ExplorerModelTests/OpenRequestRouterTests

- [ ] NAV-122 → see TAB-031
- [x] NAV-123 → see DEV-191
- [x] NAV-124 → see TAB-070

### NAV-125 · Open file location / reveal and select (P1)
- [x] ⌥⌘R on a search result `<tmp>/a/x.txt` opens `<tmp>/a` with `x.txt` selected, and adds one history entry.
- [x] The title adapts: "Open File Location" for files, "Open Folder Location" for folders and segments, "Show Original" for aliases (German „Dateipfad öffnen“, „Ordnerpfad öffnen“, „Original zeigen“).
- [x] Two results from different folders open two tabs, each with its item selected.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, AppTests/NavigationE2ETests

- [x] NAV-130 → see PANE-021
- [x] NAV-131 → see PANE-020
- [ ] NAV-140 → see TAB-051

### NAV-141 · Recent folders (P1)
- [x] After user navigation to 12 distinct folders, Go ▸ Recent Folders lists the last 10, newest first, followed by "Clear Menu" / „Einträge löschen“.
- [x] Session restore, spring hops, virtual locations and search results add nothing.
- [x] A listed folder that was deleted is gone the next time the menu opens.
- [x] With `privacy.showFrequentFolders` off, nothing is recorded.
- [x] Each recorded folder is passed to `NSDocumentController.noteNewRecentDocumentURL` (spy).
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests, AppTests/HistoryE2ETests

### NAV-142 · Frequent-folder tracking (P1)
- [x] With an injected clock, a folder visited 5 times 20 days ago ranks below one visited 3 times today (score visits × exp(−age/14 d)).
- [x] Volume roots, temporary directories, package contents and the start location are never recorded; "Remove from List" excludes a folder until Clear MacExplorer History.
- [x] Programmatic navigations and spring hops do not change counts.
- [x] With `privacy.showFrequentFolders` off, Home, Go ▸ Frequent Folders and the Dock menu show no frequent folders.
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests

### NAV-150 · "Location is not available" (P0)
- [x] Typing the path of a detached test disk image shows the sheet titled "Location is not available" / „Speicherort nicht verfügbar“ with the full Windows-derived text in the UI language.
- [x] The buttons are OK, Try Again and, for a known network volume, Reconnect; Reconnect remounts (fake `NetworkMounter`) and navigates.
- [x] After OK, a fresh navigation leaves the tab at its previous location with no new history entry; a Back target keeps its entry and the cursor does not move.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerDialogsUITests/ConfirmationDialogsTests.locationUnavailableOffersTryAgainAndReconnect, ExplorerModelTests/NavigationAcceptanceTests.reconnectRemountsTheShareAndThenNavigates

### NAV-151 · Access denied and privacy (TCC) (P0)
- [x] An `EPERM` from the fake file system on explicit navigation shows the placeholder "MacExplorer needs permission to show this folder." with [Open Privacy Settings], which opens the Privacy & Security URL (spy); no modal alert appears.
- [x] A typed path below an ancestor with mode `d---------` shows the sheet "You don’t have permission to access “<ancestor>”." naming that ancestor.
- [x] Chevron menus, AutoSuggest and frequent-folder refresh never access a path the fake file system marks as TCC-protected (no calls recorded).
- [x] Info.plist contains the five usage descriptions, each localised in English and German.
- [ ] Verified by: ExplorerModelTests/TabModelTests, ExplorerSystemTests/PermissionsServiceTests, ExplorerStoresTests/RecentItemsStoreTests, ExplorerCoreTests/PrivacyProtectedLocationsTests, ExplorerChromeUITests/AddressBarAcceptanceTests, AppTests/InfoPlistTests, manual: fresh user account, open Desktop and deny the prompt

### NAV-152 · Current folder deleted, renamed or moved externally (P0)
- [x] Renaming the current folder with `mv` in the test updates the breadcrumb, tab title and current history entry within 1 s, and keeps the selection.
- [x] Deleting the current folder (`rm -r`) moves the tab to the nearest existing ancestor within 1 s, shows the banner "“X” was deleted." / „„X“ wurde gelöscht.“, and keeps the tab open.
- [x] Moving the current folder into a Trash folder counts as a deletion.
- [x] The descriptor used for watching does not block `hdiutil detach` of the folder's volume.
- [x] Verified by: ExplorerFileSystemTests/DirectoryWatcherTests, ExplorerFileSystemTests/DirectoryWatchHubTests, ExplorerModelTests/TabModelTests

### NAV-153 · Volume ejected or unmounted while open (P0)
- [x] Detaching a test disk image shown in two tabs moves both tabs to This Mac, and Back in each offers the Location-not-available sheet.
- [x] Ejecting the image while one of its folders is open succeeds (MacExplorer holds no busy descriptors).
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerModelTests/AppModelTests, ExplorerModelTests/TabModelTests, ExplorerFileSystemTests/DirectoryWatchHubTests

### NAV-154 · Slow or unreachable locations (async navigation) (P1)
- [x] With a fake network volume whose `stat` blocks for 20 s, the address bar updates at once and the UI stays responsive (main-thread watchdog: no block > 50 ms).
- [x] After 10 s the Location-not-available sheet appears with Try Again, and the tab returns to its previous location.
- [x] ⌘. during the wait cancels the navigation.
- [x] Verified by: ExplorerModelTests/TabModelTests, AppTests/NavigationE2ETests (performance-tagged)

### NAV-155 · Broken alias or symlink target (P1)
- [x] Opening an alias whose target was deleted shows "The alias “X” can’t be opened because the original item can’t be found." / „Der Alias „X“ kann nicht geöffnet werden, da das Original nicht gefunden wurde.“ with OK, Fix Alias… and Delete Alias.
- [x] Fix Alias… with a new target rewrites the alias so that opening it reaches the new target.
- [x] Delete Alias moves the alias to the (fake) Trash, and ⌘Z restores it.
- [x] A broken symlink shows the "points to … which can’t be found" message.
- [x] Verified by: ExplorerDialogsUITests/ConfirmationDialogsTests.brokenAliasesOfferFixAndDelete, ExplorerModelTests/NavigationAcceptanceTests.brokenAliasesAndSymlinksUseTheNAV155Messages, AppTests/NavigationE2ETests

### NAV-G020 · Folder access classification (r/w/x matrix) (P0)
- [x] Fixture folders with modes `drwx------`, `d-wx------`, `d--x------`, `d---------` and `dr--------` classify as normal, write-only, traverse-only, no access and list-only.
- [x] An ACL-only denial (`chmod +a "user:<me> deny list"`) classifies as write-only or traverse-only accordingly.
- [x] An `EPERM` (simulated TCC) is not classified as no access.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests

### NAV-G021 · Drop-box and no-access icon badges (P1)
- [x] The icon of a write-only folder has the `arrow.down.circle.fill` badge at 16, 32, 64 and 256 pt; traverse-only and no-access folders have the red `minus.circle.fill` badge; read-only folders have none.
- [x] Two folders of the same type but different access classes get different cached icons.
- [x] VoiceOver describes a write-only folder with "Drop box" / „Briefkasten“.
- [x] Verified by: ExplorerPreviewTests/IconServiceTests, make snapshots

### NAV-G022 · Warning before putting items into a drop box (P1)
- [x] Pasting (⌘V) into a write-only folder `Inbox` shows one warning sheet, even for 5 items, reading "You can put items into “Inbox”, but you won’t be able to see them. Do you want to continue?" / „Du kannst Objekte in „Inbox“ ablegen, aber du wirst sie nicht sehen können. Möchtest du fortfahren?“ with OK and Cancel; Cancel copies nothing.
- [x] Dropping onto a write-only segment shows the warning, and Cancel makes the drop fail (the drag image slides back).
- [x] With `files.warnBeforeDropBox` off, no warning appears; the folder's owner never sees it.
- [ ] Verified by: ExplorerModelTests/DestinationPreflightTests, ExplorerChromeUITests/AddressBarAcceptanceTests, ExplorerDialogsUITests/ConfirmationDialogsTests, manual: drop a file onto another user's ~/Public/Drop Box

### NAV-G023 · Permission empty state instead of an error loop (P0)
- [x] Opening a `d-wx------` folder named `Inbox` adds a history entry and shows the write-only placeholder with no alert: title "You can put items into “Inbox”, but you can’t see them." / „Du kannst Objekte in „Inbox“ ablegen, aber du kannst sie nicht sehen.“, body "Drop or paste items here to put them into this folder." / „Lege Objekte hier ab oder setze sie ein, um sie in diesen Ordner zu legen.“, buttons "Properties…" / „Eigenschaften …“ and "Go Back" / „Zurück“. Pressing Back, then Forward, then ⌘R three times still shows no alert.
- [x] A `d--x------` folder `T` shows the title "You don’t have permission to see the contents of “T”." / „Du hast keine Berechtigung, den Inhalt von „T“ zu sehen.“ and the body "You can still open items inside it if you know their names. Type the path in the address bar." / „Du kannst Objekte darin trotzdem öffnen, wenn du ihre Namen kennst. Gib den Pfad in die Adressleiste ein.“
- [x] A `d---------` folder `N` shows the same title with `N` and the body "Ask the owner of this folder or an administrator for access." / „Bitte den Eigentümer dieses Ordners oder einen Administrator um Zugriff.“ In all three placeholders, Properties… opens the Properties window at Security.
- [x] The status bar shows "Drop box – contents hidden" / „Briefkasten – Inhalt ausgeblendet“ or "No access" / „Kein Zugriff“ instead of "0 items". Select All, Cut and Copy are disabled, and Paste is enabled in the write-only folder.
- [x] Changing the mode to `drwx------` while the placeholder is shown lists the contents within 6 s.
- [x] Verified by: ExplorerBrowserUITests/EmptyStateTests (aDeniedFolderShowsTheClassSpecificPlaceholderWithoutAnAlert, aFolderThatBecomesReadableIsListedAfterTheRecheck), ExplorerChromeUITests/StatusBarAcceptanceTests.dropBoxesAndFoldersWithoutAccessSayWhyTheyLookEmpty, ExplorerCommandsTests/ClipboardCommandHandlerTests.aWriteOnlyFolderOffersPasteButNotSelectAllCutOrCopy

### NAV-G024 · Typed paths through traverse-only folders (P1)
- [x] With `<tmp>/t` at mode `d--x------` containing `known/file.txt`, typing `<tmp>/t/known` navigates, and the breadcrumb shows the segment `t`, whose chevron reads "Contents not visible".
- [x] Up from `known` shows the traverse-only placeholder of `t`.
- [x] AutoSuggest after `<tmp>/t/kno` shows no rows; after `<tmp>/t/known` it shows the single row `known`.
- [x] Verified by: ExplorerFileSystemTests/PathInfoTests, ExplorerChromeUITests/AddressBarAcceptanceTests, ExplorerChromeUITests/ChromeControlsAcceptanceTests

### NAV-G025 · File operations into write-only folders (P1)
- [x] Copying `a.txt` into a write-only folder that already has `a.txt` detects the conflict via `lstat`, and Keep both creates `a (2).txt`; no directory listing of the destination is attempted (spy).
- [x] After completion the summary reads "Put 1 item into “Drop Box”." / „1 Objekt in „Briefkasten“ abgelegt.“, and nothing is selected or revealed.
- [x] An undo that fails with `EACCES` reports "Can’t undo because the items are in a drop box."
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests

### NAV-G026 · List-only folders (read without search) (P2)
- [x] A `dr--------` fixture folder shows its item names with generic icons and "—" in every other column; the status bar shows "Limited access" / „Eingeschränkter Zugriff“.
- [x] Open, Quick Look and Preview are disabled for these items.
- [x] Verified by: ExplorerFileSystemTests/DirectoryListerTests, ExplorerPreviewTests/LimitedAccessPreviewTests, ExplorerChromeUITests/PanesRoundTwoTests, ExplorerCommandsTests/OpenCommandsTests

### NAV-G030 · "Start Navigation" click sound (optional parity) (P2)
- [x] With `general.sounds.navigationClick` off (default), no sound plays (player spy). With it on, opening a folder, Back and an address commit each play once.
- [x] Refresh, spring hops, session restore and following a renamed folder play nothing, and holding ⌘[ plays at most once per 100 ms.
- [x] The sound is played through `AudioServicesPlaySystemSound` with `kAudioServicesPropertyIsUISound` = 1.
- [x] With UI sound effects off, the Settings row shows the note and the System Settings button.
- [ ] Verified by: ExplorerSystemTests/UISoundPlayerTests, ExplorerModelTests/TabModelTests, manual: toggle "Play user interface sound effects" and navigate

### NAV-160 · Accessibility of navigation controls (P1)
- [x] The Accessibility Inspector shows the breadcrumb as a group labelled "Address" / „Adresse“, segments as buttons with the help "Path component n of m", and chevrons as menu buttons "Subfolders of <name>".
- [x] After opening a folder with 42 items while VoiceOver runs, the announcement "<name>, 42 items" / „<Name>, 42 Objekte“ is posted.
- [x] With Reduce Motion on, swipe navigation plays no slide; with Increase Contrast on, the segment separators render in the high-contrast colour (snapshot).
- [x] Every navigation control has an accessibility identifier used by AppTests.
- [ ] Verified by: ExplorerChromeUITests/AddressBarTests, ExplorerChromeUITests/NavigationButtonsTests, manual: VoiceOver pass over the navigation bar

### NAV-161 · Localisation of navigation strings and localised input (P1)
- [x] `make l10n-check` passes for every key used by the navigation components (English and German present, placeholders match).
- [x] With `-AppleLanguages (de)`, the virtual names read „Start“, „Katalog“, „Dieser Mac“, „Netzwerk“, „Papierkorb“, „Bibliotheken“, and system folders show their system names („Schreibtisch“, „Dokumente“).
- [x] German strings use „…“ quotation marks and a space before "…"; English strings use “…”.
- [x] German snapshots of the navigation bar, tooltips and banners show no clipped text at the default window width.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationE2ETests, make snapshots

### NAV-170 · Control Panel and other Windows-only virtual folders (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "System Settings (Control Panel, `control`, `shell:ControlPanelFolder`), Printers & Scanners (Printers), Applications folder (Programs and Features)".
- [x] Typing `Control Panel` or `control` opens System Settings (spy), and `shell:PrintersFolder` opens Printers & Scanners.
- [ ] Verified by: ExplorerCoreTests/AddressResolverTests, manual: check docs/FEATURES.md

### NAV-171 · "Mobile device" start location (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Import from iPhone or iPad / camera import (`image.importFromDevice`, DEV-028); device sync stays in Finder".
- [x] `general.startLocation` offers no mobile-device value.
- [ ] Verified by: ExplorerCoreTests/AppSettingsTests, manual: check docs/FEATURES.md

### NAV-172 · Explorer address bar inside common file dialogs (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "⇧⌘G Go to Folder in the system Open/Save panels; MacExplorer's own Move To/Copy To picker and Go to Folder sheet use the MacExplorer address bar".
- [x] The Move To/Copy To picker shows a breadcrumb and accepts typed paths with AutoSuggest.
- [ ] Verified by: ExplorerDialogsUITests/GoToFolderSheetTests, manual: check docs/FEATURES.md

### NAV-173 · Libraries in the path (P2)
- [x] A library location shows the breadcrumb `Libraries › <Name>`, and Up goes to Libraries.
- [x] Opening a member folder from the library shows that folder's real breadcrumb.
- [x] With `navigation.pane.showLibraries` off, Go ▸ Libraries and typing "Libraries" / „Bibliotheken“ still open Libraries.
- [x] Verified by: ExplorerCoreTests/LocationHierarchyTests, ExplorerCoreTests/BreadcrumbModelTests, AppTests/NavigationE2ETests

- [ ] NAV-174 → see DEV-193


## 2. Tabs, windows and session

### TAB-001 · Tab strip in the title bar (P0)
- [x] A new window with one tab shows the tab strip in the title-bar row, starting 12 pt right of the zoom button, above the navigation bar and the command bar.
- [x] With the system setting "Prefer tabs when opening documents: Always", no AppKit tab bar appears, the menus contain no AppKit-added "Show Tab Bar" or "Show All Tabs" items, and exactly one "Merge All Windows" item (MacExplorer's own `tab.mergeAllWindows`).
- [x] Dragging empty strip space moves the window; dragging a tab does not move the window.
- [x] With `general.tabs.alwaysShowTabBar` off, a window with one tab hides the strip and shows the navigation bar in the title-bar row; opening a second tab shows the strip again. View ▸ Always Show Tab Bar toggles the setting and shows its check mark.
- [x] With Reduce Transparency on, the chrome background is opaque.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests, ExplorerChromeUITests/ExplorerWindowControllerTests, AppTests/TabsE2ETests; manual: set "Prefer tabs: Always" in System Settings, open three windows and inspect the menus.

### TAB-019 · Tab title (P0)
- [x] A tab on `~/Documents` reads "Documents" with English and „Dokumente“ with German system language (`-AppleLanguages (de)`); Home, This Mac, Network, Trash, Gallery and Libraries read Start, Dieser Mac, Netzwerk, Papierkorb, Katalog and Bibliotheken in German.
- [x] A volume root shows the volume's localized name; a search tab shows "<query> – Search Results in <folder>" / „<query> – Suchergebnisse in <folder>“.
- [x] A 200-character folder name truncates at the tail; with `view.fullPathInTitle` on, the path truncates at the head and the folder name stays visible.
- [x] The title updates within one run-loop pass after navigating, and after switching the language on relaunch.
- [x] Verified by: ExplorerModelTests/TabTitleProviderTests, AppTests/LocalizationE2ETests.

### TAB-020 · Tab icon (P1)
- [x] A tab on Downloads shows the system Downloads folder icon at 16 pt; a folder with a custom icon shows that icon.
- [x] Home, Gallery, This Mac, Network, Trash (empty and full), Libraries, a tag and a search tab show `house`, `photo.on.rectangle`, `desktopcomputer`, `network`, `trash`/`trash.fill`, `books.vertical`, `tag` and `magnifyingglass`.
- [x] A location that takes longer than 300 ms to load shows a progress indicator in the icon slot until it has loaded; a "not connected" restored tab shows its cached icon with a badge.
- [x] Icon loading never runs on the main actor (checked with a main-thread I/O assertion in debug builds).
- [x] Verified by: ExplorerPreviewTests/IconServiceTests, ExplorerChromeUITests/TabStripViewTests.

### TAB-021 · Tab tooltip (P1)
- [x] Hovering a folder tab shows its display name and, on a second line, its full POSIX path; with `navigation.abbreviateHome` on the path starts with `~`.
- [x] Hovering a virtual-location tab shows only its name; the tooltip never shows the TABS-G17 suffix.
- [x] No tooltip appears during a tab reorder, a tear-out or a file drag.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests; manual: hover tabs, then drag a tab and confirm no tooltip appears.

### TAB-022 · Live update of tab title and icon (P1)
- [x] Renaming the shown folder from Terminal (`mv`) updates the tab title, tooltip and window title within 1 s, without adding a history entry.
- [x] Deleting the shown folder from Terminal moves the tab to the nearest existing ancestor and shows the NAV-152 banner, with no modal alert.
- [x] Ejecting a disk image shown by three tabs moves all three tabs to This Mac, and the eject is not blocked by MacExplorer.
- [x] A background tab of the visible window also updates its title after an external rename.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerFileSystemTests/DirectoryWatchHubTests, AppTests/TabsE2ETests (temporary folders and a test disk image).

### TABS-G17 · Parent-folder suffix for tabs with the same name (P2)
- [x] Two tabs on `…/ProjectA/src` and `…/ProjectB/src` read "src — ProjectA" and "src — ProjectB"; closing one removes the suffix from the other.
- [x] Collisions at the grandparent level show "<grandparent> › <parent>"; deeper collisions show "<ancestor> › … › <parent>"; two tabs on the same folder (also `/tmp/src` and `/private/tmp/src`) show no suffix.
- [x] "Src" vs "src" and NFC vs NFD spellings collide; two volumes named "Untitled" are told apart by mount-point name; Home, This Mac, Network, Trash and Gallery never get a suffix.
- [x] With `general.tabs.showParentFolderForSameNames` off, or with `view.fullPathInTitle` on, no suffix appears.
- [x] VoiceOver reads "src, ProjectA"; below 90 pt of text width the suffix is hidden visually but still read; the German format string yields the same form.
- [x] Verified by: ExplorerCoreTests/TabTitleDisambiguatorTests (table-driven: no collision, parent, grandparent, deeper, same folder, three-way, case, NFC/NFD, volumes, search tabs, setting off, full-path mode, German, RTL), AppTests/TabsE2ETests.

### TAB-024 · Tab overflow and scrolling (P0)
- [x] With 30 tabs in an 800 pt wide window, both chevrons appear; each click scrolls by 50 pt; the back chevron is disabled at the start and the forward chevron at the end.
- [x] A vertical mouse-wheel movement over the strip scrolls it horizontally; a trackpad swipe scrolls with momentum.
- [x] Selecting a hidden tab (⌘9, ⌃⇥, the Window menu) scrolls it fully into view; after a window resize the active tab is still fully visible; the `+` button stays visible.
- [x] Chevron tooltips read "Scroll tab list backward" / „Tab-Liste zurückblättern“ and "Scroll tab list forward" / „Tab-Liste vorblättern“.
- [x] Verified by: ExplorerChromeUITests/TabStripViewTests, AppTests/TabsE2ETests.

### TAB-025 · Tab width rules (P1)
- [x] For available widths and counts in a table (including 1, 2, 7, 50 tabs) the computed width equals `min(max(available / n, 100), 240)` pt.
- [x] Tabs are 32 pt high; `+` and chevrons are 32 × 24 pt.
- [x] During a drag over the strip the layout reserves exactly one extra tab width for the gap.
- [x] Verified by: ExplorerCoreTests/TabStripMetricsTests, ExplorerChromeUITests/TabStripViewTests.

### TAB-007 · Tab width freezes while closing with the mouse (P1)
- [x] Closing four tabs in a row by clicking the close button at the same pointer position closes four consecutive tabs, because widths stay unchanged while the pointer is in the strip.
- [x] Moving the pointer out of the strip recomputes the widths (animated; instant with Reduce Motion).
- [x] Closing with `⌘W`, a menu item or the last tab recomputes widths immediately.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests (synthetic mouse events); manual: open 10 tabs and close them with repeated clicks at one spot.

### TAB-026 · Empty tab-strip mouse behaviour (P1)
- [x] With "Double-click a window's title bar to: Zoom", double-clicking empty strip space zooms the window; with "Minimize" it minimizes; with "Do Nothing" nothing happens; it never creates a tab.
- [x] Middle-clicking empty strip space creates a new tab.
- [x] Secondary-clicking empty strip space shows New Tab, Reopen Closed Tab, Merge All Windows and Always Show Tab Bar, in that order with separators, in English and German.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests (injected `AppleActionOnDoubleClick` values), AppTests/TabsE2ETests; manual: change the Desktop & Dock setting and double-click.

### TAB-076 · Accessibility of tabs (P1)
- [x] Accessibility Inspector shows the strip as a tab group and each tab as a radio button with subrole tab button, the title as label, the path as help and value 1 only on the active tab.
- [x] Each tab exposes the custom actions Close Tab, Duplicate Tab, Close Other Tabs, Move Tab to New Window, Move Tab Left and Move Tab Right, and "Show menu" opens the tab context menu.
- [x] VoiceOver announces the A11Y-G028 texts: "New tab, Home" / „Neuer Tab, Start“, "Tab closed. Documents tab selected" / „Tab geschlossen. Tab „Dokumente“ ausgewählt“, "Tab moved to position 2 of 5" / „Tab an Position 2 von 5 bewegt“ and "Tab moved to new window" / „Tab in neues Fenster bewegt“.
- [x] The close button, `+` and the chevrons have labels in both languages; with Increase Contrast tabs have visible borders.
- [ ] Verified by: ExplorerChromeUITests/ChromeAccessibilityTests, ExplorerChromeUITests/TabStripViewTests, AppTests/VoiceOverWalkthroughE2ETests; manual: VoiceOver pass over the strip in English and German.

### TAB-077 · Right-to-left layout of the tab strip (P2)
- [x] Launched with `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`, the strip starts left of the traffic lights on the right edge, the tab order is mirrored and ← moves focus visually left.
- [x] The context menu reads "Close Tabs to the Left" and closes the tabs logically after the clicked tab.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests (RTL layout), ExplorerCoreTests/ContextMenuLayoutTests; manual: snapshot in RTL mode.

### TAB-002 · New tab (P0)
- [x] `⌘T`, the `+` button, middle-click on empty strip space, the tab menu, the empty-strip menu and the Dock menu each add exactly one tab showing Home (default), which becomes active with keyboard focus in its item list.
- [x] With `general.newTabOpens = currentFolder` the new tab shows the active tab's folder; with `general.startLocation = downloads` it shows Downloads.
- [x] The `+` tooltip reads "New Tab (⌘T)" / „Neuer Tab (⌘T)“ and shows a user-changed shortcut after rebinding.
- [x] Dock menu ▸ New Tab with no window open creates a window.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerModelTests/WindowModelTests, AppTests/TabsE2ETests.

### TAB-003 · Placement and focus of new tabs (P0)
- [x] With the default `general.tabs.newTabPosition = end`, a tab opened from the second of five tabs is inserted at position 6; with `afterCurrent` three tabs opened in a row from tab 2 land at positions 3, 4, 5 in opening order.
- [x] Duplicate Tab inserts right after its source regardless of the setting; Reopen Closed Tab uses the original index.
- [x] New tabs become active by default; with `general.tabs.openInBackground` on, a middle-clicked folder opens without activation, and ⇧-middle-click activates it; `⌘T` always activates.
- [x] Verified by: ExplorerModelTests/WindowModelTests, ExplorerModelTests/OpenIntentResolverTests.

### TAB-035 · Start location for new windows and tabs (P0)
- [x] Each `general.startLocation` value (Home, This Mac, home folder, Desktop, Documents, Downloads, iCloud Drive, Other…) is used by `⌘T`, the global shortcut, the Dock-icon reopen and the Dock menu.
- [x] Choosing Other… stores a bookmark; after the folder is renamed, new tabs still open it; after it is deleted, new tabs open Home and the Settings row shows the fallback.
- [x] Without iCloud Drive set up, the iCloud Drive choice falls back to Home.
- [x] Labels read "Open MacExplorer to:" / „MacExplorer öffnen für:“ with the German values of Appendix B.
- [x] Verified by: ExplorerModelTests/StartLocationResolverTests, AppTests/TabsE2ETests.

### TAB-004 · Close tab (P0)
- [x] The close button, `⌘W`, middle-click on a tab and the tab menu each close exactly one tab without a confirmation.
- [x] Middle-button press on tab A and release on tab B closes nothing.
- [x] The close button is visible on the active and the hovered tab, and on all tabs while tabs are wider than 120 pt; its tooltip reads "Close Tab (⌘W)" / „Tab schließen (⌘W)“.
- [x] ⌥-click on a close button closes all other tabs; `⌃F4` is not bound to any MacExplorer command.
- [x] Closing a tab during an inline rename commits the typed name.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerChromeUITests/TabStripViewTests, AppTests/TabsE2ETests.

### TAB-005 · Closing the last tab closes the window (P0)
- [x] `⌘W` on a window's only tab closes the window; the app keeps running with its Dock icon.
- [x] With `general.keepRunningWithoutWindows` off, closing the last window quits the app after saving the session.
- [x] `⇧⌘T` afterwards reopens the closed window with its tab.
- [x] Verified by: ExplorerModelTests/WindowModelTests, AppTests/WindowsE2ETests.

### TAB-006 · Selection after closing the active tab (P0)
- [x] Closing the active tab at index 2 of 5 activates the tab now at index 2 (the former right neighbour); closing the active last tab activates the new last tab.
- [x] Closing an inactive tab left of the active one keeps the same tab active.
- [x] The function returns nil when the only tab is closed.
- [x] Verified by: ExplorerCoreTests/TabSelectionRulesTests (all index and count edges).

### TAB-008 · Tab context menu (P0)
- [x] Secondary click on a tab shows, in order: Duplicate Tab · — · Close Tab · Close Other Tabs · Close Tabs to the Right · — · Move Tab to New Window · Move Tab Left · Move Tab Right · — · Copy Address · Pin to Quick Access · — · New Tab · Reopen Closed Tab, with the German titles of Appendix A.
- [x] The commands act on the clicked tab even when another tab is active.
- [x] Disabled states: Close Other Tabs and Move Tab to New Window with one tab; Close Tabs to the Right on the last tab; Move Tab Left on the first; Move Tab Right on the last; Copy Address and Pin on Home; Reopen Closed Tab with an empty stack.
- [x] `⇧⌘M` and `⇧F10` on a keyboard-focused tab open the same menu at the tab.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerCommandsTests/TabCommandsTests, ExplorerChromeUITests/TabStripViewTests.

### TAB-009 · Duplicate tab (P1)
- [x] Duplicating an inactive tab with three Back entries creates a tab right after it, active, with the same location, the same three Back entries, the same selection and scroll position.
- [x] Back in the copy does not change the source tab's history.
- [x] Duplicate Tab is in the tab menu and the Window menu and has no default shortcut; `⌘D` and `⌥⌘D` do not duplicate tabs.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerCoreTests/CommandCatalogTests, AppTests/TabsE2ETests.

### TAB-010 · Close other tabs (P0)
- [x] With six tabs, Close Other Tabs on tab 3 leaves only tab 3, which is active, without a confirmation.
- [x] One `⇧⌘T` afterwards restores all five closed tabs at their positions.
- [x] The item is disabled with one tab; `⌥⌘W` does not trigger it.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerModelTests/ClosedItemStackTests.

### TAB-011 · Close tabs to the right (P0)
- [x] With six tabs and tab 5 active, Close Tabs to the Right on tab 2 leaves tabs 1–2 with tab 2 active; with tab 1 active, tab 1 stays active.
- [x] The item is disabled on the last tab; one `⇧⌘T` restores the whole batch.
- [x] German title „Tabs rechts schließen“.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerModelTests/ClosedItemStackTests.

### TAB-012 · Switch tab by click (P0)
- [x] Mouse-down on an inactive tab activates it before mouse-up; clicking the active tab changes nothing.
- [x] ⌘-click and ⇧-click activate a single tab and never select several tabs; double-clicking a tab neither zooms the window nor opens a tab.
- [x] After switching back, the tab shows the same folder, selection and scroll position it had.
- [x] In light (Aqua) and dark (Dark Aqua) appearance the active tab draws the fill token `Theme.tabSelectedFill` (tint of the selected glass material, opaque with Reduce Transparency) and its title in `labelColor`; inactive tabs draw no fill and their titles in `secondaryLabelColor`, and a hovered inactive tab keeps `secondaryLabelColor` and draws only `Theme.tabHoverFill`.
- [x] With the tokens resolved under `.aqua` and `.darkAqua` and composited over the opaque strip background (A11Y-G091), `Theme.tabSelectedFill` reaches a contrast ratio of at least 1.15:1 against the inactive-tab background and a higher ratio than `Theme.tabHoverFill`, and the active title reaches at least 4.5:1 against `Theme.tabSelectedFill`, in both appearances.
- [ ] Verified by: ExplorerDesignTests/ContrastTokenTests, ExplorerChromeUITests/TabStripViewTests (tokens used by active, inactive and hovered tab views), AppTests/TabsE2ETests; manual: `make snapshots` light/dark review.

### TAB-013 · Next / previous tab (P0)
- [x] `⌃⇥` on the last of four tabs activates the first; `⌃⇧⇥` on the first activates the last.
- [x] `⇧⌘]` and `⇧⌘[` do the same; on a German keyboard `⇧⌘Ä` / `⇧⌘Ö` fire them and the Window menu shows those keys.
- [x] Both work while the address field edits; an active rename is committed before the switch; with one tab both menu items are disabled.
- [x] Menu titles "Show Next Tab" / „Nächsten Tab anzeigen“ and "Show Previous Tab" / „Vorherigen Tab anzeigen“.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, AppTests/TabsE2ETests (key events through `NSApp.sendEvent`), ExplorerCoreTests/CommandCatalogTests.

### TAB-014 · Jump to tab by number (P0)
- [x] With twelve tabs, `⌘1` activates tab 1 and `⌘9` activates tab 9; with `keyboard.commandNineSelectsLastTab` on, `⌘9` activates tab 12 and the item reads "Last Tab" / „Letzter Tab“.
- [x] With three tabs, `⌘5` does nothing and Window ▸ Go to Tab ▸ Tab 5 is disabled.
- [x] Keypad digits with `⌘` do not select tabs.
- [x] In the Finder preset `⌘1`–`⌘4` switch view layouts and no tab is selected by `⌘1`–`⌘9`.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, ExplorerCoreTests/CommandCatalogTests (per-preset bindings), AppTests/TabsE2ETests.

### TAB-015 · Keyboard focus in the tab strip (P1)
- [x] `F6` from the item list cycles to the strip and focuses the active tab with a visible focus ring; with Full Keyboard Access on, `⇥` also reaches it.
- [x] ←/→ move the focus ring across tabs, chevrons and `+` without changing the active tab; Space or ↩ activates the focused tab.
- [x] `⇧F10` opens the focused tab's context menu; `⌃⇧PgDn` moves the active tab right; typing "do" focuses the first tab whose title starts with "Do".
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests; manual: keyboard-only pass with Full Keyboard Access on and off.

### TAB-023 · Independent per-tab state (P0)
- [x] Two tabs navigated to different folders keep separate Back/Forward histories, selections, scroll positions and search queries after switching between them 10 times.
- [x] Changing the layout of folder X in tab 1 also shows the new layout when tab 2 opens folder X (per-folder view store, not per tab).
- [x] Switching to a warm tab takes under 16 ms (signpost); with 20 tabs only the active tab of each window plus 7 background tabs keep view controllers.
- [x] Two tabs on the same folder share one directory model.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerModelTests/WindowModelTests, AppTests/TabPerformanceE2ETests.

### TAB-080 · Reopen closed tab or window (P2)
- [x] Closing tab 3 of 5 and pressing `⇧⌘T` restores it at index 3 with its history, selection and scroll position, active.
- [x] Closing a tab and then its window: `⇧⌘T` first restores the window (with its placement), then the tab into that window.
- [x] After 30 closes only the last 25 can be reopened; the stack survives a relaunch; Clear MacExplorer History empties it and disables the item.
- [x] In the Finder preset `⇧⌘T` toggles Always Show Tab Bar and Reopen Closed Tab is unbound.
- [x] Verified by: ExplorerModelTests/ClosedItemStackTests, ExplorerStoresTests/SessionStoreTests, AppTests/TabsE2ETests.

### TAB-016 · Reorder tabs by drag (P0)
- [x] Dragging tab 1 over tabs 2 and 3 and releasing places it at position 3; a 2 pt movement does not start a drag.
- [x] Dragging to the edge of an overflowing strip auto-scrolls it; `⎋` during the drag restores the original order.
- [x] `⌃⇧PgUp` / `⌃⇧PgDn` and Window ▸ Move Tab Left / Right move the active tab by one position and are disabled at the ends.
- [x] The new order survives a relaunch.
- [x] Verified by: ExplorerChromeUITests/TabDragControllerTests, ExplorerCommandsTests/TabCommandsTests, AppTests/TabsE2ETests, ExplorerChromeUITests/TabStripViewTests, ExplorerStoresTests/SessionStoreTests.

### TAB-017 · Tear a tab out into a new window (P0)
- [x] Dragging a tab 60 pt below the strip creates a window of the source window's size under the pointer during the drag; after release it is key and the tab has its history and selection.
- [x] Tearing out the only tab of a window moves that window and creates no second window.
- [x] `⎋` during the tear-out returns the tab to its original index and removes the floating window.
- [x] A tab torn out of a full-screen window becomes a normal window; the dropped window satisfies the TABS-G2 invariant.
- [ ] Verified by: ExplorerChromeUITests/TabDragControllerTests (scripted event sequences), ExplorerChromeUITests/TabStripAcceptanceTests; manual: tear out on a two-display setup.

### TAB-018 · Drag tabs between windows (merge) (P1)
- [x] Dragging a torn-out tab over another window's strip hides the floating window and opens a gap; releasing inserts the tab at the gap, active, and the target window becomes key.
- [x] Dragging a single-tab window by its tab into another strip merges it and closes the empty window without adding a reopen-stack entry.
- [x] Moving back out of the target strip shows the floating window again; windows on another Space and the spare window are never merge targets.
- [x] Verified by: ExplorerChromeUITests/TabDragControllerTests, ExplorerChromeUITests/TabStripAcceptanceTests.

### TAB-081 · Move Tab to New Window / Merge All Windows (P2)
- [x] Move Tab to New Window on tab 2 of 3 creates a key window, cascaded 20 pt, containing that tab with its state; it is disabled with one tab.
- [x] With three windows of 2, 3 and 1 tabs, Merge All Windows leaves one window with 6 tabs (key window's tabs first, then the others in front-to-back order) and closes the other two; it is disabled with one window.
- [x] Titles "Move Tab to New Window" / „Tab in neues Fenster bewegen“ and "Merge All Windows" / „Alle Fenster zusammenführen“.
- [x] Verified by: ExplorerCommandsTests/TabCommandsTests, AppTests/WindowsE2ETests.

### TAB-082 · Drag a tab to other apps (P2)
- [x] Pressing a folder tab's icon for 0.5 s and dropping on Terminal inserts the folder's path.
- [x] The drag offers only copy and link: dropping on the Dock's Trash neither moves nor deletes the folder.
- [x] Dropping the tab drag on a MacExplorer folder or tab performs no file operation; tabs on virtual locations start no folder-reference drag.
- [ ] Verified by: ExplorerChromeUITests/TabDragControllerTests (pasteboard types and operation mask); manual: drag to Terminal and to the Dock Trash.

### TAB-083 · Two folders side by side in one tab (P1)
- [x] Two Folders shows both folders with a header and a status line each; the tab is titled "A | B".
- [x] Clicking a side or moving the focus into it activates it; navigation and the window title follow the active side.
- [x] Swap Sides keeps the active folder; dragging the divider keeps at least 140 pt for each side.
- [x] Switching off keeps the active side; closing, reopening, duplicating and moving the tab take both sides; the session restores them.
- [x] Verified by: ExplorerModelTests/TabSplitTests, ExplorerCoreTests/TabSplitStateTests, ExplorerChromeUITests/SplitContentTests, ExplorerCommandsTests/TwoFoldersCommandsTests, AppTests/WorkspacesE2ETests.

### TAB-084 · Copy and move to the other side (P1)
- [x] Copy and Move to Other Side act on the selection of the active side, go to the folder of the other side and clear the selection.
- [x] Without a selection a hint is shown and nothing is copied; with the same folder on both sides they are disabled with the reason.
- [x] Verified by: ExplorerCommandsTests/TwoFoldersCommandsTests, AppTests/WorkspacesE2ETests.

### TAB-085 · Workspaces: saved sets of tabs (P1)
- [x] Saving keeps the order of the tabs, the second folder of a split tab, the active tab and the view of each folder; opening restores them.
- [x] Opening replaces every tab of the window; tabs that were not saved come back with `⇧⌘T`; an unchanged workspace leaves nothing to reopen.
- [x] The section shows each workspace with symbol and shortcut (its place: PANE-169); a click opens, the arrow keys do not; the open workspace is marked.
- [x] The saved state changes only with Update with Current Tabs; the workspaces and the marked one survive a relaunch.
- [x] Verified by: ExplorerModelTests/WorkspaceTests, ExplorerStoresTests/WorkspaceStoreTests, ExplorerChromeUITests/NavigationPaneWorkspacesTests, ExplorerCommandsTests/WorkspaceCommandsTests, AppTests/WorkspacesE2ETests.

### TAB-086 · Manage workspaces (P1)
- [x] Save Current Tabs starts the rename in the new row, or names the workspace in a message when the pane is hidden.
- [x] Rename, Symbol, Move Up, Move Down and Update act on the clicked row, from the menu bar on the workspace of the window.
- [x] Delete asks first and leaves the open tabs alone.
- [x] Verified by: ExplorerCommandsTests/WorkspaceCommandsTests, ExplorerStoresTests/WorkspaceStoreTests, ExplorerChromeUITests/NavigationPaneWorkspacesTests.

### TAB-029 · Drag files onto a tab (P0)
- [x] Hovering a file drag over an inactive tab highlights it and activates it after the system spring-loading delay; Space during a MacExplorer drag activates it at once.
- [x] Dropping directly on a tab moves the files into that tab's folder on the same volume and copies them to another volume; `⌥` copies, `⌥⌘` creates aliases; `⌘Z` undoes the drop.
- [x] A drop on a Trash tab moves the files to the Trash; tabs on Home, This Mac, Network, Gallery and search results show no highlight and accept nothing.
- [x] Tabs still spring with `files.drag.springLoadedFolders` off; with `accessibility.springLoading = off` they do not spring on hover.
- [x] Verified by: ExplorerChromeUITests/TabStripViewTests (drag destination with fake dragging info), ExplorerModelTests/DropTargetsTests.

### TAB-027 · "Open in New Tab" command (P0)
- [x] The context menus of a folder, a volume, a network host, an archive, a navigation-pane node and Home/This Mac tiles contain "Open in New Tab" directly after "Open"; the File menu contains it too.
- [x] `⌘↩` on a selected folder opens it in a new tab; in the address field `⌘↩` goes to the typed path in a new tab.
- [x] With three folders selected the item reads "Open 3 Folders in New Tabs" / „3 Ordner in neuen Tabs öffnen“ and opens three tabs in selection order, the last one active; with a file in the selection the item is absent from the multiple-item menu.
- [x] With 16 folders the confirmation "Are you sure you want to open 16 items?" / „Möchtest du wirklich 16 Objekte öffnen?“ appears; Cancel opens nothing.
- [x] Verified by: ExplorerCommandsTests/OpenCommandsTests, ExplorerCoreTests/ContextMenuLayoutTests, AppTests/TabsE2ETests.

### TAB-028 · Middle-click and ⌘-click open a folder in a new tab (P0)
- [x] Middle-clicking a folder in Details, in an icon layout, in the navigation pane, on a breadcrumb segment and on a Home tile each opens one new, active tab.
- [x] ⌘-click on a navigation-pane node, a breadcrumb segment and a Home tile, and ⌘-double-click on a folder in the item list, do the same.
- [x] With `general.tabs.openInBackground` on, these tabs open inactive; ⇧ held inverts.
- [x] Middle-clicking a file changes nothing; middle-clicking a tab closes it.
- [x] Verified by: ExplorerModelTests/OpenIntentResolverTests, AppTests/TabsE2ETests (synthetic `otherMouseUp` events).

### TAB-030 · New window (P0)
- [x] `⌘N` in a window showing `~/Projects` opens a new key window with one tab on `~/Projects` and an empty Back history.
- [x] With `general.newWindowOpens = startLocation`, or with no window open, `⌘N` opens the start location; from a search tab it opens the search's scope folder.
- [x] The new window is placed per TAB-053 and File ▸ New Window is the first File menu item ("New Window" / „Neues Fenster“).
- [x] Verified by: ExplorerCommandsTests/WindowCommandsTests, AppTests/WindowsE2ETests.

### TAB-032 · Open in new window (P0)
- [x] `⌥⌘↩` and `⌥⌘`-double-click on a folder open it in a new key window; the source window is unchanged.
- [x] With `general.browseFolders = newWindow`, `⌥⌘`-double-click opens the folder in the same window.
- [x] Two selected folders open two windows cascaded by 20 pt.
- [x] Titles "Open in New Window" / „In neuem Fenster öffnen“; `⌘↩` does not open a window.
- [x] Verified by: ExplorerCommandsTests/OpenCommandsTests, AppTests/WindowsE2ETests.

### TAB-033 · Browse folders: same window, own window or own tab (P1)
- [x] Default: double-clicking a folder navigates the current tab.
- [x] "Open each folder in its own window": double-click and ↩ on a folder open a new window at it; clicking a navigation-pane node or a breadcrumb segment still navigates the current tab.
- [x] "Open each folder in its own tab": double-click opens a new tab per TAB-003.
- [x] The three labels appear in English and German as in Appendix B.
- [x] Verified by: ExplorerModelTests/OpenIntentResolverTests, AppTests/WindowsE2ETests.

### TAB-034 · External folder links open in a new tab (P0)
- [x] With a window open, `open ~/Downloads` in Terminal (MacExplorer as default folder handler, or `open -a`) adds a Downloads tab to the frontmost window on the active Space, activates it and brings the window forward.
- [x] If a tab already shows `~/Downloads`, that tab and its window are activated instead (also from a minimized window); with `general.reuseTabShowingFolder` off a new tab opens.
- [x] With `general.openExternalFoldersInNewTab` off, or with no window on the active Space, a new window opens on the active Space.
- [x] One request with three folders opens three tabs in one window; `macexplorer://open?path=…` and the Services item route the same way.
- [x] A reveal request for a file opens its folder and selects the file.
- [x] Verified by: ExplorerModelTests/OpenRequestRouterTests, AppTests/AppleEventRevealE2ETests (openDocumentsWithFoldersOpensTabsInTheFrontWindow, openDocumentsOpensANewWindowWhenExternalFoldersDoNotUseTabs, filesAreRevealedAndShareOneTabPerFolder), AppTests/URLSchemeE2ETests.openRoutesAFolder, AppTests/ServicesE2ETests.newTabHereAddsTabsToTheFrontWindow.

### TAB-031 · Global "open file manager" shortcut (Win+E) (P1)
- [x] With another app frontmost, `⌥⌘E` (the default, D-05) activates MacExplorer and opens a new window at the start location, also when MacExplorer is hidden or has no windows.
- [x] With `general.globalShortcut.opens = newTabInFrontWindow` it adds a tab to the frontmost window on the active Space; with `frontWindow` it brings that window forward; without windows both open a new window.
- [x] The recorder rejects chords without `⌘` or `⌃`, reserved system chords and in-app bindings; a chord registered by another app shows "This shortcut is already used by another app." / „Dieser Kurzbefehl wird bereits von einer anderen App verwendet.“ and the old shortcut stays active.
- [x] Clearing the recorder unregisters the hot key; no Accessibility or Input Monitoring permission is requested at any time.
- [ ] Verified by: AppTests/GlobalShortcutE2ETests (hot-key registration through an injectable registrar), ExplorerCoreTests/CommandCatalogTests; manual: press the shortcut from Safari with MacExplorer hidden.

- [ ] TAB-075 → see DEV-192

### TAB-045 · Close window (P0)
- [x] `⇧⌘W` and the red button close a window with four tabs without a confirmation; `⇧⌘T` restores all four.
- [x] With `general.tabs.confirmClosingMultipleTabs` on, the sheet "Close this window with 4 tabs?" / „Dieses Fenster mit 4 Tabs schließen?“ appears; Cancel keeps the window; a window with one tab closes without the sheet.
- [x] A copy started from the window continues in the File Operations window after the window closes.
- [x] Verified by: ExplorerCommandsTests/WindowCommandsTests, AppTests/WindowsE2ETests.

### TAB-046 · Close all windows (P2)
- [x] Holding ⌥ in the File menu replaces "Close Tab" with "Close All Windows" / „Alle Fenster schließen“ (`⌥⌘W`).
- [x] `⌥⌘W` with three windows closes all three; the app keeps running; three `⇧⌘T` presses restore them, the frontmost first.
- [x] Verified by: ExplorerCommandsTests/WindowCommandsTests, AppTests/MenuBarE2ETests.

### TAB-047 · Multiple independent windows (P0)
- [x] Three windows keep their own tabs, sizes and pane widths; `` ⌘` `` cycles through them.
- [x] The Window menu lists all three browser windows by title in the order of Appendix A §4 and never lists the prewarmed spare window.
- [x] Bring All to Front / „Alle nach vorne bringen“ brings all windows forward.
- [x] Verified by: AppTests/WindowsE2ETests, AppTests/MenuBarE2ETests.

### TAB-048 · Window title (P0)
- [x] The Window menu, the Dock's window list and Mission Control show the active tab's name ("Downloads"), without " - MacExplorer".
- [x] Switching tabs or navigating updates `window.title` immediately; `representedURL` is the folder URL for folders and nil for Home.
- [x] The accessibility title of the window equals its title.
- [x] Verified by: ExplorerModelTests/WindowTitleProviderTests, AppTests/WindowsE2ETests.

### TABS-G18 · Disambiguated window titles (P2)
- [x] Two windows whose active tabs show `…/A/src` and `…/B/src` are listed in the Window menu as "src — A" and "src — B".
- [x] Switching one window to another tab removes the suffix from the other window's title; with `general.tabs.showParentFolderForSameNames` off both read "src".
- [x] Verified by: ExplorerModelTests/WindowTitleProviderTests.

### TAB-049 · Display the full path in the title bar and tabs (P2)
- [x] With `view.fullPathInTitle` on, tabs and window titles of folders show the POSIX path (for example `/Users/alex/Documents`); Home and This Mac keep their names.
- [x] With `navigation.abbreviateHome` on as well, the titles and tooltips show `~/Documents`.
- [x] Every open window updates immediately; the label reads "Display the full path in the title bar and tabs" / „Vollständigen Pfad in der Titelleiste und in Tabs anzeigen“.
- [x] Verified by: ExplorerModelTests/TabTitleProviderTests, AppTests/TabsE2ETests.

### TAB-050 · Taskbar, thumbnails, Alt+Tab → Dock and Mission Control (P2)
- [ ] Mission Control and App Exposé show every browser window with its title; the Dock's window list shows the same titles.
- [ ] No custom window-switching UI exists; `docs/FEATURES.md` maps taskbar thumbnails and Win+1…9 to the Dock, Mission Control and `` ⌘` ``.
- [ ] Verified by: manual: open three windows, invoke Mission Control and the Dock menu; review of docs/FEATURES.md.

### TAB-051 · Jump list → Dock menu (P2)
- [x] Right-clicking the Dock icon shows Pinned Folders ▸, Frequent Folders ▸, a separator, New Window, New Tab, followed by the system items.
- [x] Pinned Folders lists the Quick access pins (at most 12) and Frequent Folders at most 10; with `privacy.showFrequentFolders` off, Frequent Folders is absent.
- [x] Choosing a pinned folder routes like an external open (TAB-034); New Tab without a window opens a window.
- [x] Titles are localized in German („Angeheftete Ordner“, „Häufig verwendete Ordner“, „Neues Fenster“, „Neuer Tab“).
- [ ] Verified by: AppTests/DockMenuE2ETests (calls `applicationDockMenu(_:)`), manual: right-click the Dock icon.

### TAB-054 · Minimize, maximize, snap (P2)
- [x] `⌘M` minimizes and `⌥⌘M` minimizes all MacExplorer windows; Window ▸ Zoom fills the screen's visible frame and a second Zoom restores the previous frame.
- [x] The Window menu contains the system-added Fill, Center, Move & Resize and Full Screen Tile items, and the green button shows the tiling menu on hover.
- [x] `docs/FEATURES.md` documents snap layouts and shake as Windows-only with macOS tiling as the alternative.
- [ ] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests (standard frame), AppTests/MenuBarE2ETests; manual: hover the green button.

### TAB-055 · Full screen (P1)
- [x] `⌃⌘F` enters full screen and the menu item reads "Exit Full Screen" / „Vollbildmodus beenden“; F11 is not bound by MacExplorer.
- [x] In full screen the tab strip, navigation bar and command bar stay visible by default and the strip starts at the leading edge.
- [x] With `general.windows.alwaysShowToolbarInFullScreen` off, rows 1–3 hide and reappear when the pointer reaches the top edge.
- [x] New tabs, tab switching and tear-out work in full screen; a torn-out tab becomes a normal window.
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests.fullScreenKeepsTheChromeByDefaultAndCanAutoHideIt, ExplorerChromeUITests/ChromeLogicTests.fullScreenLosesTheTrafficLightInsetAndCanHideTheChrome, ExplorerCommandsTests/WindowCommandsTests, ExplorerCoreTests/ReservedChordsTests.

- [x] TAB-056 → see VIEW-012

### TAB-057 · Launch folder windows in a separate process (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "single process; previews, thumbnails and archive tools run out of process, and the main actor never blocks on I/O".
- [x] Neither Settings nor any menu offers a separate-process option or "Open new window in new process".
- [x] Verified by: review of docs/FEATURES.md and Appendix B §B.6; ExplorerCoreTests/CommandCatalogTests (no such command).

### TAB-058 · Windows 10 ribbon File menu (window items) (P2)
- [x] The File menu contains New Window `⌘N`, New Tab `⌘T`, Open in New Tab `⌘↩`, Open in New Window `⌥⌘↩`, Close Tab `⌘W` (⌥: Close All Windows `⌥⌘W`) and Close Window `⇧⌘W`, in the order of Appendix A §4.
- [x] Go ▸ Frequent Folders and Go ▸ Recent Folders exist; MacExplorer ▸ Settings… opens with `⌘,`.
- [x] Verified by: AppTests/MenuBarE2ETests, ExplorerCoreTests/CommandCatalogTests.

### TAB-059 · Behaviour with no windows open (P0)
- [x] After closing all windows the app keeps running; clicking the Dock icon opens a window at the start location.
- [x] With all windows minimized, clicking the Dock icon un-minimizes the most recently used window and opens no new one.
- [x] A window placed on a display that has since been removed is moved onto a visible screen before the Dock click activates it.
- [x] `⌘Q` quits and writes the session first.
- [x] Verified by: AppTests/WindowsE2ETests (calls `applicationShouldHandleReopen(_:hasVisibleWindows:)`), AppTests/SessionRestoreE2ETests.

### TAB-053 · Window size and position memory (P1)
- [x] Resizing a window to 900 × 600 at a position and closing it makes the next new window open at that frame on that display.
- [x] A new window whose frame would coincide with an open window is cascaded 20 pt down and right.
- [x] Without any stored record, the first window is about 1100 × 700 pt and centered on the key window's (or pointer's) screen.
- [x] Every new window satisfies the TABS-G2 invariant.
- [x] Verified by: ExplorerCoreTests/WindowPlacerTests, AppTests/WindowPlacementE2ETests (injected screens).

### TABS-G1 · Display-independent storage of window frames (P0)
- [x] A record saved on a display and applied after the primary display changed (fixture: clamshell mode) yields the same top-left offset on that display.
- [x] Records store the display UUID and name, never a `CGDirectDisplayID`.
- [x] Records with NaN, ∞, negative, 0 × 0 or ≥ 100 000 pt sizes are rejected on decode and default placement is used.
- [x] Verified by: ExplorerCoreTests/PlacementRecordTests, ExplorerStoresTests/SessionStoreTests (corrupt fixtures).

### TABS-G2 · Off-screen rescue and clamping (reachable-window invariant) (P0)
- [x] Every fixture (right-hand external display gone, left display with negative x gone, display above gone, clamshell, 2560 × 1440 → 1280 × 800, scaling change, Dock left or hidden, notched display with auto-hidden menu bar, mirrored displays, Sidecar gone, `minSize` larger than the screen, corrupt values) produces a frame that satisfies all three invariant rules.
- [x] A property-based test with 10 000 seeded records against random layouts of 1–4 screens (800 × 600 to 6016 × 3384 pt, negative coordinates included) finds no violation.
- [x] A record matching the current arrangement that satisfies the invariant is applied unchanged, even when half off-screen.
- [x] Launching with `-MXTestScreens` and a session full of off-screen and corrupt frames shows every window visible (`isVisible`, occlusion state visible), with no flash on another display.
- [x] Verified by: ExplorerCoreTests/WindowPlacerTests, AppTests/WindowPlacementE2ETests.

### TABS-G3 · Per-display-configuration frame memory (P1)
- [x] Fixture: window at the left half of the laptop display; docked to a 5K display and moved there; undocked → it returns to the left half of the laptop display; re-docked → it returns to its 5K frame.
- [x] New windows on the external display use the size last used there, on the laptop the laptop size.
- [x] Moves made by MacExplorer or during the 2 s after a reconfiguration are not recorded; the caps of 16 and 32 signatures evict least recently used entries.
- [x] With `general.windows.rememberPositionsPerDisplayArrangement` off, only one frame per window is kept.
- [x] Verified by: ExplorerCoreTests/ConfigSignatureTests, ExplorerStoresTests/SessionStoreTests, AppTests/WindowPlacementE2ETests.

### TABS-G4 · Live display reconfiguration (P1)
- [x] Simulated removal of the display holding two windows leaves both windows visible on the remaining display within 1 s of the last event.
- [x] A burst of 10 reconfiguration events within 1.5 s triggers exactly one placement pass.
- [x] Only windows that violate the invariant are moved after the window server's own migration; zoomed windows are re-zoomed to the new visible frame.
- [x] A tear-out in progress when the display disappears ends at the last valid position.
- [ ] Verified by: ExplorerSystemTests/DisplayMonitorTests (injected callbacks), AppTests/WindowPlacementE2ETests; manual: undock and re-dock a MacBook with three windows.

### TABS-G5 · Move windows back when a display is reconnected (P2)
- [x] A window displaced by a display removal and left untouched returns to its former frame when the display reappears.
- [x] A displaced window the user moved meanwhile stays where it is.
- [x] With `general.windows.moveBackOnReconnect` off, no window is moved back.
- [x] Verified by: AppTests/WindowPlacementE2ETests (injected screens).

### TABS-G6 · Minimize windows when a display is disconnected (P2)
- [x] Default off: a removed display's windows move to the remaining display and stay visible.
- [x] With `general.windows.minimizeOnDisconnect` on they are minimized; de-minimizing one shows it fully on the remaining display; reconnecting (with TABS-G5 on) de-minimizes and moves them back.
- [x] The German label reads „Fenster im Dock ablegen, wenn ein Display getrennt wird“.
- [x] Verified by: AppTests/WindowPlacementE2ETests.

### TABS-G7 · Zoomed, full-screen and minimized windows across display changes (P1)
- [x] A window zoomed on a 5K display and restored on a laptop display fills the laptop's visible frame, and un-zooming yields a frame that satisfies TABS-G2.
- [x] A full-screen window is restored in full screen on its saved display, or on the primary screen when that display is gone; leaving full screen lands on a valid frame.
- [x] A window minimized on a display that is later removed de-minimizes onto a visible screen.
- [ ] Verified by: AppTests/WindowPlacementE2ETests, AppTests/SessionRestoreE2ETests; manual: full screen on an external display, then disconnect it.

### TABS-G8 · Spaces and Stage Manager (P2)
- [ ] Browser windows have `.primary` and `.fullScreenPrimary` in their collection behaviour.
- [ ] With windows on Spaces 1 and 2, an external open on Space 2 adds a tab to the window on Space 2 and does not switch Spaces; with no window on the active Space a new window opens there.
- [ ] After log-out and log-in with "Reopen windows when logging back in", windows return to their Spaces where macOS restores them; with `general.reopenWindows = never` no window is restored and no empty window flashes.
- [ ] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, ExplorerModelTests/OpenRequestRouterTests, AppTests/WindowArrangementE2ETests, manual: two Spaces with Stage Manager on and off, log out and back in (record the macOS 26 behaviour in the release record, docs/RELEASING.md).

### TABS-G9 · Window rescue commands (P2)
- [x] Window ▸ Move Window to Main Display / „Fenster auf Hauptbildschirm bewegen“ moves the key window onto the display with the menu bar, fully visible, cascaded when it would coincide with another window.
- [x] The command has no default shortcut and can be bound in Settings ▸ Keyboard.
- [x] With every window on a removed display, a Dock-icon click makes them visible on the remaining screen.
- [x] Verified by: ExplorerCommandsTests/WindowCommandsTests, AppTests/WindowPlacementE2ETests.

### TAB-070 · Restore previous windows and tabs (P1)
- [x] With the default "Whenever MacExplorer opens", quitting with two windows (3 and 2 tabs, one zoomed) and relaunching restores both windows at their frames with the same tabs, active tabs, selections, scroll positions and Back/Forward histories, in the same z-order.
- [x] With `general.restoreTabHistory` off only the current location of each tab is restored; with "Never" one window at the start location opens; holding ⇧ at launch skips the restore once.
- [x] A tab whose folder was deleted reopens at the nearest existing ancestor; an unresolvable tab is dropped; a tab on an unmounted SMB share shows "Not connected" / „Nicht verbunden“ with [Connect] and no mount is attempted until the tab is activated.
- [x] `session.json` is written within 1.5 s of a tab change, atomically; a corrupt file is moved to `Backups/` and the app starts normally; a file with an unknown version is ignored.
- [x] The labels read "Reopen windows and tabs:" / „Fenster und Tabs wieder öffnen:“ with the three values of Appendix B.
- [x] Verified by: ExplorerStoresTests/SessionStoreTests, ExplorerCoreTests/SessionStateCodingTests, AppTests/SessionRestoreE2ETests.

### TAB-071 · Login launch and the macOS restore settings (P1)
- [x] Turning on "Open MacExplorer at login" registers the login item (visible in System Settings ▸ General ▸ Login Items); turning it off unregisters it; the default is off and nothing is registered without the user's action.
- [x] When approval is required, the row shows [Open Login Items Settings…] / [Anmeldeobjekte-Einstellungen öffnen …].
- [x] A simulated login launch in mode "When logging in" restores the session; a normal launch in that mode opens one window at the start location; a login launch in mode "Never" opens no window.
- [ ] Verified by: AppTests/SessionRestoreE2ETests (injected launch context), manual: enable the login item, log out and log in.

### TAB-072 · Crash and restart recovery (P2)
- [x] Killing the app (`kill -9`) in mode "Never" and relaunching shows the banner "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?" / „MacExplorer wurde unerwartet beendet. Möchtest du die Fenster vom letzten Mal wieder öffnen?“; [Reopen Windows] restores the killed session, [Ignore] dismisses it.
- [x] After a normal quit no banner appears; with `general.offerReopenAfterCrash` off no banner appears.
- [x] After two consecutive unclean exits in mode "Whenever MacExplorer opens" the automatic restore is skipped and the banner is offered.
- [x] Verified by: AppTests/SessionRestoreE2ETests.

### TABS-G14 · Lazy session restore (P1)
- [ ] Restoring 20 windows × 20 tabs shows the first frame in under 1 s with every tab's cached title and icon, and CPU is idle within 5 s.
- [ ] Only the active tab of each visible window enumerates at launch (counted with an instrumented file-system layer); background tabs enumerate on activation.
- [ ] Background tabs on a network share or an unmounted volume cause no file-system call at launch; no `stat` or `open` on a network path runs on the main actor.
- [ ] Verified by: AppTests/SessionRestoreE2ETests, AppTests/TabPerformanceE2ETests.
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* 20 restored windows of 20 tabs showed their first frames after 1,626 ms in Release (budget 1,000 ms; first window 1,518 ms, longest main-thread block 1,511 ms; the reference Mac (Apple silicon) at load 5.1). The chrome costs about 75 ms per window before its first frame, and all 20 windows are assembled in one main-queue turn.

### TABS-G10 · Tab activity tiers and visibility detection (P0)
- [x] The active tab of a visible window is foreground; the active tab of a minimized or fully covered window becomes warm 2 s after it became invisible and foreground again immediately when visible.
- [x] Background tabs beyond the view cache (active tab per window + 7 background tabs app-wide) are cold and hold only their model.
- [x] Hiding the app, sleeping the displays and fast user switching demote foreground tabs; unhiding promotes them.
- [x] A Mission Control round trip shorter than 2 s causes no tier change.
- [x] Verified by: ExplorerModelTests/TabActivityControllerTests (injected clock and signals).

### TABS-G11 · Watcher and file-descriptor budget (P0)
- [x] At launch the soft `RLIMIT_NOFILE` is `min(10240, rlim_max)`.
- [x] 500 tabs on 500 distinct folders keep the open-descriptor count within baseline + 1 024 + slack, with no `EMFILE`.
- [x] 50 tabs on one folder use exactly one watcher.
- [x] A folder shown only by a cold tab is renamed externally; activating the tab shows the new name.
- [x] Unmounting a disk image with 20 tabs open on it succeeds without a dissenter.
- [x] Verified by: ExplorerFileSystemTests/DirectoryWatchHubTests, AppTests/LaunchTests.

### TABS-G12 · Background suspension of work (P1)
- [x] Warm tabs issue no thumbnail requests and cancel in-flight ones; their paused folder-size jobs resume on activation with the previous progress.
- [x] A Spotlight search in a warm tab has updates disabled; after 10 minutes cold it is stopped and re-runs on activation.
- [x] Git status and File Provider queries run only for foreground tabs; network polling runs only for foreground tabs of the key window.
- [x] A copy started before all windows are minimized finishes at full speed.
- [x] With every window occluded, no MacExplorer timer fires within 60 s.
- [x] Verified by: ExplorerModelTests/TabActivityControllerTests (fake services), ExplorerBrowserUITests/ThumbnailTierTests, ExplorerModelTests/FolderSizeAcceptanceTests, ExplorerModelTests/BackgroundWorkAcceptanceTests, ExplorerModelTests/GitColumnsAcceptanceTests.

### TABS-G13 · Catch-up refresh when a tab becomes visible (P0)
- [x] Files created, deleted and renamed while a tab was warm, cold or in a minimized window are shown correctly after activation: the list equals a fresh enumeration within 250 ms for 10 000 items and within 2 s for 100 000 items.
- [x] 3 000 new files while warm (cap overflow) take the full re-enumeration path, after which the list equals a fresh enumeration.
- [x] Selection, focused item and scroll anchor survive the catch-up; removed items leave the selection; no insert or remove animation and no VoiceOver announcement occurs.
- [x] A cold local tab shows "Working on it…" only if enumeration takes longer than 300 ms.
- [x] Verified by: ExplorerModelTests/CatchUpBudgetTests, ExplorerModelTests/FolderLocationProviderTests.warmTabsAccumulateAndCatchUpOnPromotion, ExplorerFileSystemTests/DirectoryWatcherTests.capOverflowOf3000NewFilesRequiresTheFullPath, ExplorerModelTests/FolderContentsTests.workingOnItAppearsOnlyAfterThreeHundredMilliseconds.

### TABS-G15 · Memory pressure, thermal state and Low Power Mode (P1)
- [x] Calling the warning handler leaves at most 2 warm tabs; the critical handler leaves only foreground snapshots; both revert when the level returns to normal.
- [x] Thermal state serious pauses folder-size jobs and thumbnail prefetch while visible thumbnails still load one at a time.
- [x] With Low Power Mode on, network folders are polled every 15 s and prefetch is off; turning it off restores 5 s.
- [x] Each transition writes one log entry in the `resources` category.
- [ ] Verified by: ExplorerModelTests/ResourcePolicyTests; manual: `memory_pressure -S -l warn` and `-l critical` on a debug build.

### TABS-G16 · Performance and energy budgets for many tabs (P1)
- [ ] With 200 tabs in one window a warm tab switch takes under 16 ms and a cold local tab paints its first frame in under 150 ms (signposts).
- [ ] A cold tab's model uses less than 50 KB (memory metric over 1 000 cold tabs).
- [ ] Idle with 100 tabs (2 on SMB) and all windows occluded, no timer fires within 60 s (injected clock).
- [ ] The TABS-G11 descriptor budget holds throughout.
- [ ] Verified by: AppTests/TabPerformanceE2ETests (tagged performance tests); manual: Activity Monitor Energy Impact and Instruments Energy Log with 100 idle tabs.
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* the warm switch with 200 tabs measured 37 ms in Release (budget 16 ms) and 62.4 ms in Debug (budget 48 ms) in round 5. The Model share (median 0.85 ms in Debug) and the chrome share (TabSwitchChromeBudgetTests) pass; the rest is the content swap, layout and display.


## 3. Views, layouts, columns, sorting, grouping, filtering, selection and visual states

### VIEW-001 · Layout model (eight layouts, per folder) (P0)
- [x] The View menu, the command bar View ▾ and the background context menu View ▸ list exactly the eight layouts in the order Extra Large Icons, Large Icons, Medium Icons, Small Icons, List, Details, Tiles, Content, with exactly one checked; in German they read Extra große Symbole, Große Symbole, Mittelgroße Symbole, Kleine Symbole, Liste, Details, Kacheln, Inhalt.
- [x] Switching layout in a folder with 3 selected items keeps the same 3 items selected, keeps sort, grouping and filters, and scrolls the first selected item into view; no directory enumeration call is made (FileSystemAccess counter unchanged).
- [x] The chosen layout is restored when the folder is reopened in a new tab; another folder keeps its own layout.
- [x] No Columns (Miller) layout exists (`ViewLayout` has exactly 8 cases; no menu item).
- [x] Verified by: ExplorerCoreTests/ViewSettingsTests, ExplorerBrowserUITests/BrowserViewControllerTests, AppTests/ViewLayoutE2ETests

### VIEW-002 · Extra large icons (P0)
- [x] `⌃⇧1` switches to a grid of 256 pt icons with labels centred below; in the Finder preset `⌘4` does the same.
- [x] A JPEG, a PDF and a folder containing images show thumbnail / first page / contents preview instead of generic icons.
- [x] The selected item shows a rounded rectangle behind the icon and a pill behind the label.
- [ ] Verified by: ExplorerBrowserUITests/IconGridLayoutTests, AppTests/ViewLayoutE2ETests; manual: `make snapshots`, compare Extra large icons light/dark

### VIEW-003 · Large icons (P0)
- [x] `⌃⇧2` (Finder preset also `⌘1`) shows 96 pt icons; `~/Pictures` and `~/Movies` open in Large icons when they have no stored view.
- [x] The View menu checks Large Icons for any icon size between 80 and 176 pt.
- [x] Verified by: ExplorerBrowserUITests/IconGridLayoutTests, ExplorerCoreTests/FolderTemplatesTests

### VIEW-004 · Medium icons (P0)
- [x] `⌃⇧3` shows 48 pt icons; image files show thumbnails at 48 pt.
- [x] The View menu checks Medium Icons for icon sizes 32–72 pt.
- [x] Verified by: ExplorerBrowserUITests/IconGridLayoutTests

### VIEW-005 · Small icons (P1)
- [x] `⌃⇧4` shows 16 pt type icons with single-line labels to the right, flowing left to right then wrapping; image files show type icons, never thumbnails.
- [x] A name longer than the cell is truncated and shows the full name as a tooltip on hover.
- [x] Verified by: ExplorerBrowserUITests/SmallIconsLayoutTests

### VIEW-006 · List (P1)
- [x] `⌃⇧5` (Finder preset also `⌘3`) lays out items top to bottom in columns with only a horizontal scroller; a vertical wheel or trackpad scroll moves the view horizontally.
- [x] `↓` on the last item of a column does not jump columns; `→` moves to the same row of the next column.
- [x] No column is wider than 360 pt; longer names are truncated.
- [x] With Group By Type, each group starts a new column headed by its group header.
- [x] Verified by: ExplorerBrowserUITests/ListLayoutTests

### VIEW-007 · Details (P0)
- [x] `⌃⇧6` (Finder preset also `⌘2`) shows a table whose first column is Name; clicking the empty part of a row selects the whole row.
- [x] General items, Documents, Music, Downloads, Trash and search results open in Details when no view is stored.
- [x] Alternating row colours appear only when `view.details.alternatingRows` is on (default off).
- [x] The sort indicator is drawn at the trailing edge of the sorted column's header.
- [x] VoiceOver reads the view as a table/outline with column headers.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests, AppTests/ViewLayoutE2ETests

### VIEW-008 · Tiles (P1)
- [x] `⌃⇧7` shows tiles with a 48 pt icon and up to two lines: a .txt file shows its type and size ("Text Document", "12.0 KB" / „Textdokument“, „12,0 KB“), a PNG its dimensions and size, an MP3 its artist and album.
- [x] A file without artist metadata shows no empty line (the next line moves up).
- [x] This Mac opens in Tiles; a volume tile shows a capacity bar and "X GB free of Y GB" / „X GB frei von Y GB“.
- [x] Verified by: ExplorerBrowserUITests/TilesLayoutTests, ExplorerCoreTests/PropertyCatalogTests

### VIEW-009 · Content (P1)
- [x] `⌃⇧8` shows one tall row per item separated by lines, with labelled values on the right ("Date modified: …", "Size: …"; German „Änderungsdatum: …“, „Größe: …“).
- [x] Narrowing the window below 480 pt row width moves the right-hand block under the name.
- [x] Search results in Content show a match snippet line.
- [x] Verified by: ExplorerBrowserUITests/ContentLayoutTests

### VIEW-010 · Layout keyboard shortcuts (P0)
- [x] In the Windows preset `⌃⇧1`…`⌃⇧8` select the eight layouts in order and `⌘1`…`⌘9` select tabs; no layout command is bound to `⇧⌘digit` or `⌃⌘digit`.
- [x] Switching to the Finder preset binds `⌘1` Large Icons, `⌘2` Details, `⌘3` List, `⌘4` Extra Large Icons, keeps `⌃⇧1`…`⌃⇧8`, and unbinds tab selection.
- [x] On an AZERTY layout `⌃⇧1` still selects Extra Large Icons (positional fallback).
- [x] The View menu shows the effective chords.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/KeyBindingPresetTests, AppTests/ViewLayoutE2ETests

### VIEW-011 · Continuous icon zoom (⌘-scroll, pinch, ⌘+/⌘−) (P1)
- [x] From Medium icons (48 pt), `⌘+` five times yields 56, 64, 72, 80, 96 pt; the View menu check moves from Medium Icons to Large Icons at 80 pt.
- [x] From Small icons (16 pt), `⌘−` switches to List, then Details, Tiles, Content; in Content `view.zoomOut` is disabled; at 256 pt `view.zoomIn` is disabled.
- [x] `⌘`+scroll wheel and trackpad pinch change the size by table steps; the item under the pointer stays under the pointer (± 1 cell).
- [x] `⌘0` resets to the checked icon layout's preset size (e.g. 64 → 48) and is disabled in List, Details, Tiles and Content.
- [x] The zoomed size is restored when the folder is reopened.
- [x] Verified by: ExplorerBrowserUITests/ZoomControllerTests, AppTests/ViewLayoutE2ETests

### VIEW-012 · Compact view (P1)
- [x] View ▸ Compact View / „Kompaktansicht“ toggles a check mark; with default text size Details rows are 24 pt off and 20 pt on.
- [x] Toggling in one window changes the row height in all open windows immediately.
- [x] The Settings row "Decrease space between items (compact view)" reflects the same state.
- [x] Verified by: ExplorerDesignTests/ThemeMetricsTests, AppTests/ViewLayoutE2ETests

- [x] VIEW-013 → see PANE-103

### VIEW-014 · Icon label layout and truncation (P1)
- [x] In Large icons, "A very long document name for testing truncation.pdf" wraps to two lines and the second line ends in "….pdf" (middle truncation) while `view.truncateInMiddle` is on, and ends in "…" (tail) when it is off.
- [x] When that item is the only selected item, its full name is drawn above the neighbouring items.
- [x] In Details and List the name is a single line truncated by the same rule.
- [x] Verified by: ExplorerBrowserUITests/IconGridItemViewTests

### VIEW-015 · Auto arrange / Align icons to grid (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "the Finder desktop's View ▸ Clean Up / Sort By" (folder views are always auto-arranged).

- [x] VIEW-016 → see PANE-057
- [x] VIEW-017 → see DEV-002

### VIEWS-G230 · Disclosure triangles in Details (P1)
- [x] With the default setting, folder rows in Details show a chevron; packages (.app), aliases and symbolic links show none.
- [x] Expanding a folder shows its children indented by 16 pt; clicking the chevron does not change the selection.
- [x] Turning off "Show disclosure triangles in Details view" / „Aufklapppfeile in der Detailansicht anzeigen“ removes all chevrons and child rows immediately.
- [x] Search results, This Mac and Network show no chevrons.
- [x] VoiceOver reports row level and expanded/collapsed state.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests

### VIEWS-G231 · Expand / collapse with keyboard and mouse (P1)
- [x] With two folders selected, `→` expands both and `←` collapses both; `←` on a child row of a collapsed item selects its parent.
- [x] `⌥→` expands recursively, `⌥←` collapses recursively, and `⌥`-click on a chevron does the same.
- [x] `⌘←`/`⌘→` navigate Back/Forward and never expand; `↩` on a folder row navigates into it.
- [x] While the rename field is editing, `→`/`←` move the text cursor (the menu items do not steal the keys).
- [x] View menu items Expand Folder / Collapse Folder / Expand All Subfolders / Collapse All Folders (German Ordner erweitern / Ordner reduzieren / Alle Unterordner erweitern / Alle Ordner reduzieren) act on the selection.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCoreTests/KeyBindingPresetTests

### VIEWS-G232 · Recursive expansion with limits (P2)
- [x] `⌥→` on a fixture tree with 20,000 descendants stops after 10,000 new rows and the status bar shows "Expanded 10,000 items. Press ⌥→ again to continue." (German „10.000 Objekte erweitert. Drücke ⌥→ erneut, um fortzufahren.“); pressing `⌥→` again continues.
- [x] A 20-level fixture expands at most 16 levels; packages, symbolic links and a mounted disk image inside the tree are not expanded.
- [x] `⎋` during the expansion stops it within 100 ms.
- [x] Verified by: ExplorerModelTests/DirectoryTreeTests

### VIEWS-G233 · Lazy child enumeration, placeholders, live updates (P1)
- [x] Expanding a folder behind a 1 s latency shim shows the "Loading…" / „Wird geladen …“ row after 150 ms and replaces it with the children.
- [x] Expanding an unreadable folder shows one row "You don’t have permission to see its contents." / „Du hast keine Berechtigung, den Inhalt anzuzeigen.“.
- [x] Creating a file in an expanded child folder adds its row within 300 ms; changes in collapsed subtrees cause no view update.
- [x] A local 1,000-item child folder shows its first rows within 50 ms of expanding.
- [x] On a network shim, the 65th expanded folder causes the oldest collapsed folder's watcher to close (at most 64 open).
- [x] Verified by: ExplorerModelTests/DirectoryTreeTests, ExplorerFileSystemTests/DirectoryWatcherTests

### VIEWS-G234 · Sorting, grouping, filtering and type-ahead per level (P1)
- [x] Sorting by Size descending re-sorts every expanded level with folders kept on top at each level.
- [x] With Group By Type, only root items are grouped; children stay under their parent row.
- [x] A Type filter "PDF" keeps a non-matching parent folder visible (secondary colour) when it contains a visible PDF child.
- [x] The status bar "N items" equals the root folder's item count, independent of expansion.
- [x] Verified by: ExplorerModelTests/DirectoryTreeTests, ExplorerModelTests/InlineExpansionTests

### VIEWS-G235 · Selection across levels and operation normalization (P1)
- [x] Selecting folder A and its child file A/x.txt and pressing `⌘C`, `⌘V` in another folder copies A once and creates no second copy of x.txt; the copy dialog shows 1 item.
- [x] `⌘V` with a child folder selected pastes into the tab's root folder; the folder row's context menu "Paste Into Folder" pastes into that folder.
- [x] `⇧⌘N` creates the new folder in the root folder even when a child row is selected.
- [x] After `⌘X` on an expanded folder, the folder and its visible children are ghosted.
- [x] Verified by: ExplorerModelTests/SelectionModelTests.normalizationDropsItemsInsideSelectedFolders, ExplorerCommandsTests/ClipboardCommandHandlerTests (pasteWithAChildRowSelectedGoesIntoTheRootFolder, pasteIntoAFolderTargetsThatFolder), ExplorerCommandsTests/FileCommandHandlerTests.newFolderIsCreatedInTheCurrentFolderAndRenamed, ExplorerCoreTests/CommandCatalogTests, ExplorerModelTests/InlineExpansionTests

### VIEWS-G236 · Drag and drop onto expanded rows (P1)
- [x] Dropping a file on a child folder row moves it into that child folder.
- [x] Dropping on a child file row moves the item into that file's parent and highlights the parent row and its children during the drag.
- [x] Hovering a collapsed folder row during a drag expands it after the system spring-loading delay and collapses it again when the drag leaves.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests

### VIEWS-G237 · Expansion state memory (P2)
- [x] Expand two folders, navigate into another folder and press Back: both folders are expanded again, selection and scroll position restored.
- [x] Reopening the folder in a new tab restores the expansion while "Remember expanded folders" is on and not when it is off.
- [x] A remembered folder that was deleted is skipped without error; on a network volume only level-1 folders are re-expanded.
- [x] Apply to Folders and Reset Folders leave the stored expansion untouched.
- [x] Verified by: ExplorerStoresTests/ViewSettingsStoreTests, ExplorerModelTests/InlineExpansionTests

### VIEW-020 · Default columns per folder type (P0)
- [x] A new General items folder shows Name 250, Date modified 130, Type 140, Size 90 pt in Details, sorted by Name ascending, not grouped.
- [x] A folder detected as Music shows Name, #, Title, Contributing artists, Album; `~/Downloads` shows the General columns sorted by Date modified descending and grouped by Date modified.
- [x] An iCloud Drive folder inserts the Status column after Name.
- [x] After changing columns, Reset Columns to Default („Spalten zurücksetzen“) restores the template columns and widths.
- [x] A catalog test asserts every template column list equals Appendix C §C.2.1/§C.2.2.
- [x] Verified by: ExplorerCoreTests/FolderTemplatesTests, ExplorerCoreTests/PropertyCatalogTests, ExplorerBrowserUITests/ColumnHeaderMenuTests

### VIEW-021 · Column header context menu (P0)
- [x] Secondary click on a header shows, in order: Size Column to Fit, Size All Columns to Fit, separator, checkable columns, separator, More…, Reset Columns to Default, separator, Move Column Left, Move Column Right, Filter "…" ▸.
- [x] The column list starts with the current columns followed by Date modified, Type, Size, Date created, Authors, Categories, Tags, Title; Name is checked and disabled.
- [x] Checking "Date created" adds that column at the end immediately; reopening the folder keeps it.
- [x] `⇧⌘M` on a header with keyboard focus opens the same menu; German titles match Appendix A (Spaltenbreite anpassen, Größe aller Spalten anpassen, Weitere …).
- [x] Verified by: ExplorerBrowserUITests/ColumnHeaderMenuTests, ExplorerCoreTests/MenuLayoutTests

### VIEW-022 · Choose Details sheet (P0)
- [x] More… opens a sheet titled "Choose Details" / „Details auswählen“ with checked columns first in column order, the rest alphabetical by localized title, and Name checked and disabled.
- [x] Typing "camera" in the search field (English UI) shows only Camera maker, Camera model and Camera serial number; typing „kamera“ in the German UI shows Kamerahersteller, Kameramodell and Seriennummer der Kamera.
- [x] Move Up / Move Down reorder a checked row; entering 5 in the width field stores 20, entering 3000 stores 2000.
- [x] Cancel leaves the columns unchanged; OK applies them to the current folder only.
- [x] Every control is reachable with `⇥`; `Space` toggles the focused row; `↩` = OK, `⎋` = Cancel.
- [x] Verified by: ExplorerDialogsUITests/ChooseDetailsSheetTests, ExplorerBrowserUITests/ColumnHeaderMenuTests, ExplorerDialogsUITests/DialogKeyHandlingTests

### VIEW-023 · Property/column catalog and Mac data sources (P1)
- [x] Every property of Appendix C §C.1 has a descriptor with English and German titles, type, width/alignment, S·G·F flags, bucket kind and tier (catalog test).
- [x] Adding the Dimensions column to a folder of 200 images reads image metadata only for visible rows (counter ≤ visible rows + prefetch before scrolling).
- [x] Sorting that folder by Dimensions shows "Reading details for 200 items…" / „Details für 200 Objekte werden gelesen …“ until all values are loaded, then sorts.
- [x] The properties of §C.1.24 do not appear in Choose Details and are listed in docs/FEATURES.md with their Mac alternatives.
- [x] Verified by: ExplorerCoreTests/PropertyCatalogTests, ExplorerModelTests/MetadataSchedulerTests

### VIEW-024 · Reorder columns by dragging (P0)
- [x] Dragging the Size header before Date modified moves the column; the new order is restored after reopening the folder.
- [x] Name cannot be dragged and no column can be dropped before Name.
- [x] Move Column Left / Right on the focused header moves it one position; VoiceOver announces the new position.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests

### VIEW-025 · Resize columns (P0)
- [x] Dragging a divider resizes the column between 20 and 2,000 pt; the width is restored after reopening the folder.
- [x] With columns wider than the window a horizontal scroller appears and resizing the window keeps the widths.
- [x] With "Fit columns to the window width" on, no horizontal scroller appears at any window width ≥ the sum of minimum widths.
- [x] By default Name fills the space right of the last column and follows the window width; every other column and all stored widths stay the same, and in a window narrower than the columns each has its own width.
- [x] With `view.details.fillWeights` = name 3, type 1, Name gets three quarters and Type one quarter of the empty space; a folder without any weighted column gives it to Name.
- [x] With "Fill empty space with columns" / „Leeren Platz mit Spalten füllen“ off, the columns have their stored widths at every window width.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerBrowserUITests/ColumnFillTests, ExplorerBrowserUITests/DetailsColumnFillTests, ExplorerDialogsUITests/SettingsWindowTests

### VIEW-026 · Size Column to Fit / Size All Columns to Fit (P1)
- [x] Double-clicking the Name divider widens the column so the longest name (fixture: 80 characters) is not truncated.
- [x] `⌃+` (US also `⌃=`, keypad `⌃ Num+`) sizes all columns to their widest value or header, each within 20–2,000 pt.
- [x] `⌘+` never resizes columns (it zooms).
- [x] Verified by: ExplorerBrowserUITests/ColumnHeaderMenuTests, ExplorerCoreTests/KeyBindingPresetTests, ExplorerCommandsTests/ViewExtrasCommandsTests, ExplorerCoreTests/CommandCatalogTests

### VIEW-027 · Column value formatting (P0)
- [x] Size column defaults: 0 → "0 bytes", 1,340 → "1.30 KB", 19,465 → "19.0 KB", 1,573,376 → "1.50 MB" (German "1,30 KB", "19,0 KB", "1,50 MB").
- [x] With `view.sizeColumnFormat = alwaysKB`: 15 → "1 KB", 0 → "0 KB", 19,465 → "20 KB", 1,048,575 → "1,024 KB" (de „1.024 KB“); with `view.sizeUnits = decimal` values match `ByteCountFormatStyle(.file)`.
- [x] Date modified shows "9/25/2026 2:03 PM" in en_US and "25.09.2026 14:03" in de_DE for the same instant.
- [x] Folders show "Folder" / „Ordner“ in Type and a blank Size; an unknown extension .xyz shows "XYZ File" / „XYZ-Datei“; a file without extension "File" / „Datei“; a 205 s audio file shows Length "00:03:25".
- [x] Changing the system region re-renders dates and numbers without relaunch.
- [x] Verified by: ExplorerCoreTests/SizeFormatterTests, ExplorerCoreTests/DateFormatterStyleTests, ExplorerCoreTests/ValueFormatterTests, AppTests/LocalizationE2ETests

### VIEW-028 · Name column specifics (P0)
- [x] Name is always column 1 and cannot be unchecked in the header menu or Choose Details.
- [x] A file named "a:b" on disk is displayed as "a/b".
- [x] With check boxes and triangles on, the cell order is chevron, check box, icon, name, tag dots.
- [x] Tagged files show their coloured dots after the name also without a Tags column.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerDialogsUITests/ChooseDetailsSheetTests, ExplorerCoreTests/DisplayNameFormatterTests, ExplorerFileSystemTests/ColonNameFixtureTests, ExplorerBrowserUITests/SelectionControllerTests

### VIEW-029 · Folder and package sizes in the Size column (P2)
- [x] By default folders show an empty Size cell; an .app bundle shows "Calculating…" / „Wird berechnet …“ and then its recursive size.
- [x] With "Calculate folder sizes" on, a fixture folder of 3 × 1 MiB files shows "3.00 MB"; adding a file updates it.
- [x] Sorting by Size ascending while sizes are pending places the pending folders after items with sizes.
- [x] Inside a dataless cloud folder the cell shows "—" and no enumeration of its contents happens.
- [x] Verified by: ExplorerFileSystemTests/FolderSizeCalculatorTests, ExplorerCoreTests/ItemSorterTests

### VIEW-030 · Ribbon "Current view" group (Windows 10) (P2)
- [x] View ▸ Sort By, View ▸ Group By, View ▸ Columns ▸ (with Choose Details…) and View ▸ Size All Columns to Fit exist and are enabled in a folder in Details.
- [x] The Windows 10 ribbon entry is listed in docs/FEATURES.md as "via the View menu".
- [x] Verified by: ExplorerCoreTests/MenuLayoutTests

### VIEW-040 · Header-click sorting with sort indicator (P0)
- [x] First click on Name sorts ascending, first click on Date modified and on Size sorts descending; a second click reverses; the indicator shows the direction.
- [x] `⌃⌥⌘1`…`⌃⌥⌘7` choose Name, Date Modified, Type, Size, Date Created, Tags, Date Added; with "Avoid VoiceOver keys" on they become `⌥⌘1`…`⌥⌘7`.
- [x] Sorting keeps the selection and keeps the focused item visible.
- [x] Sorting 100,000 names completes off the main actor in ≤ 250 ms and the main thread is never blocked > 50 ms.
- [x] Verified by: ExplorerBrowserUITests/DetailsHeaderViewTests, ExplorerCoreTests/ItemSorterTests, ExplorerCoreTests/KeyBindingPresetTests

### VIEW-041 · Sort By menu (P0)
- [x] View ▸ Sort By, the command bar Sort ▾ and the background context menu show the same items: Name, Date Modified, Type, Size, Date Created, Tags, Date Added, Date Accessed, further visible columns, Ascending/Descending, More…; German „Sortieren nach“, „Aufsteigend“, „Absteigend“, „Weitere …“.
- [x] The active key and direction have check marks; after choosing Size the direction is Descending.
- [x] Adding the Title column adds "Title" to the dynamic part of the menu.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCoreTests/MenuLayoutTests

### VIEW-042 · Multi-level sort (⇧-click header) (P2)
- [x] Click Type, then `⇧`-click Date modified: items are ordered by Type, within equal types by Date modified descending; the Date modified header shows a level "2" indicator.
- [x] A fourth `⇧`-clicked header replaces the third key; a plain click resets to one key.
- [x] With `view.keepFoldersOnTop` off, `⇧`-clicking Name does not change folder placement.
- [x] Verified by: ExplorerBrowserUITests/DetailsHeaderViewTests, ExplorerCoreTests/ItemSorterTests

### VIEW-043 · Natural (logical) sort order (P0)
- [x] The fixture sorts as 2string, 3string, 20string, st2ring, st3ring, st20ring, string2, string3, string20.
- [x] "file10" sorts after "file2"; "New folder (10)" after "New folder (2)"; in de_DE "Äpfel" sorts next to "Apfel".
- [x] Two different names never compare equal (deterministic order across runs).
- [x] Verified by: ExplorerCoreTests/ItemSorterTests

### VIEW-044 · Folders-first rule (P0)
- [x] Default: sorting by Name descending keeps all folders above all files, each block in descending order.
- [x] With "Keep folders on top, also when sorting in descending order" off: ascending = folders first, descending = folders last.
- [x] An .app package sorts with files; a symbolic link to a folder with folders; an alias with files.
- [x] Within groups the rule applies inside each group only.
- [x] Verified by: ExplorerCoreTests/ItemSorterTests

### VIEW-045 · Sort in non-Details layouts (P0)
- [x] Sorting by Size in Details, then switching to Large icons shows the same order in reading order; List shows it column-major.
- [x] Changing the sort from Sort By in Tiles is visible after switching back to Details (header indicator on Size).
- [x] Verified by: ExplorerModelTests/FolderContentsTests

### VIEW-046 · Tie-breaking, missing values, collation (P1)
- [x] Items with equal Type are ordered by natural Name ascending; repeated sorts give identical order (stable).
- [x] Sorting by Date taken ascending puts images without a date after dated ones; descending puts them first.
- [x] Dimensions sort by pixel area; versions "9.8" < "10.2"; Unrated sorts as missing.
- [x] Verified by: ExplorerCoreTests/ItemSorterTests

### VIEW-047 · Option: turn off numerical sorting (P2)
- [x] With "Sort numbers in names by value (1, 2, 10)" off, the order is file1, file10, file2.
- [x] A configuration profile forcing `view.naturalSort = false` disables the check box with the managed footnote.
- [x] Verified by: ExplorerCoreTests/ItemSorterTests, ExplorerStoresTests/SettingsStoreTests

### VIEW-050 · Group By menu (P0)
- [x] View ▸ Group By and the background menu show (None) / „(Ohne)“, Name, Date Modified, Type, Size, Date Created, Tags, Date Added, Date Accessed, further columns, Ascending, Descending, More…, and the collapse items.
- [x] `⌃⌘0` removes grouping; `⌃⌘2` groups by Date Modified with Today on top (descending).
- [x] Group order (Ascending/Descending) is independent of the item sort.
- [x] The grouping is restored when the folder is reopened.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCommandsTests/SortGroupColumnCommandsTests, ExplorerCoreTests/KeyBindingPresetTests, AppTests/ViewsE2ETests

### VIEW-051 · Group headers (P0)
- [x] Each header shows a chevron, the label, the count ("Today (3)" / „Heute (3)“) and a line to the trailing edge; empty groups are absent; Unspecified is last.
- [x] Clicking the header label selects exactly the group's items.
- [x] `↑` from the first item of a group focuses its header; `Space` selects the group's items; `←`/`→` collapse/expand.
- [x] VoiceOver announces the header as a heading with its count and expanded state.
- [x] Verified by: ExplorerBrowserUITests/GroupHeaderAccessibilityTests, ExplorerBrowserUITests/KeyboardSelectionTests.upFromTheFirstItemOfAGroupFocusesItsHeaderAndSpaceSelectsTheGroup, ExplorerCoreTests/ItemGrouperTests, ExplorerBrowserUITests/GridInteractionTests

### VIEW-052 · Collapse / expand groups (P1)
- [x] Clicking a chevron collapses that group; `⌥`-click collapses all; `⌃⌘←` collapses all, `⌃⌘→` expands all.
- [x] Arrow keys and type-ahead skip items of collapsed groups; Select All selects them and the item count includes them.
- [x] Collapsed groups are restored when the folder is reopened; Apply to Folders does not copy them.
- [x] With Reduce Motion on, the chevron changes without animation.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerCommandsTests/SortGroupColumnCommandsTests, ExplorerModelTests/SelectionModelTests, ExplorerBrowserUITests/GroupHeaderAccessibilityTests, ExplorerStoresTests/ViewSettingsStoreTests

### VIEW-053 · Name group ranges (P1)
- [x] Names "2024 report", "apple", "Äpfel", "Jupiter", "zebra", "Москва", "Αθήνα", "😀 fun" group into 0 - 9, A - H (2 items), I - P, Q - Z, Greek, Cyrillic, Other, in that order (script buckets follow the table order of Appendix C §C.3.3).
- [x] In German the script groups read „Kyrillisch“, „Griechisch“ and Other reads „Andere“.
- [x] "ßtest" falls into Q - Z (ß → S).
- [x] Verified by: ExplorerCoreTests/ItemGrouperTests

### VIEW-054 · Date group buckets (P0)
- [x] With now = Wed 2026-09-23 10:00 in de_DE, items dated 23.09, 22.09, 21.09, 16.09, 05.09, 15.08, 10.03.2026, 2025 fall into Today, Yesterday, Earlier this week, Last week, Earlier this month, Last month, Earlier this year, A long time ago; with en_US (Sunday week start) 20.09 is Earlier this week.
- [x] Every worked example of Appendix C §C.3.1 (including Thu 2026-01-01) passes as a test fixture; future dates fall into Tomorrow … In the future.
- [x] Crossing midnight (simulated `NSCalendarDayChanged`) moves "Today" items to "Yesterday" without reopening the folder.
- [x] German labels: Heute, Gestern, Anfang dieser Woche, Letzte Woche, Anfang dieses Monats, Letzter Monat, Anfang dieses Jahres, Vor langer Zeit.
- [x] Verified by: ExplorerCoreTests/ItemGrouperTests

### VIEW-055 · Size group buckets (P1)
- [x] Files of 0, 1, 16,382, 16,383, 1,048,576, 1,048,577, 134,217,728, 134,217,729, 1,073,741,824, 1,073,741,825, 4,294,967,296 and 4,294,967,297 bytes fall into Empty, Tiny, Tiny, Small, Small, Medium, Medium, Large, Large, Huge, Huge, Gigantic.
- [x] Folders are Unspecified unless folder sizes are calculated; with `view.sizeUnits = decimal` the boundaries are unchanged.
- [x] German labels: Leer (0 KB), Sehr klein (0 - 16 KB), Klein (16 KB - 1 MB), Mittel (1 - 128 MB), Groß (128 MB - 1 GB), Sehr groß (1 - 4 GB), Riesig (> 4 GB).
- [x] Verified by: ExplorerCoreTests/ItemGrouperTests

### VIEW-056 · Type and other value groups (P1)
- [x] Group By Type yields one group per type string in natural order.
- [x] A file tagged Red and Blue appears in both tag groups; selecting it in one group highlights it in the other.
- [x] Rating groups are 5 Stars … 1 Star, then Unrated last; items without a value go to Unspecified / „Nicht angegeben“, last.
- [x] Verified by: ExplorerCoreTests/ItemGrouperTests, ExplorerModelTests/SelectionModelTests

### VIEW-057 · Grouping in every layout (P1)
- [x] Group By Type shows the same headers in all eight layouts; in List each group begins a new column.
- [x] `↓` from the last item of a group in Large icons moves to the first row of the next group.
- [x] Verified by: ExplorerBrowserUITests/IconGridLayoutTests, ExplorerBrowserUITests/ListLayoutTests

### VIEW-058 · Downloads grouped by Date modified by default (P1)
- [x] `~/Downloads` (test-injected home) opens in Details sorted by Date modified descending and grouped by Date modified.
- [x] Group By ▸ (None) is remembered for Downloads after reopening.
- [x] Downloads is not offered in Properties ▸ Customize "Optimize this folder for".
- [x] Verified by: ExplorerCoreTests/FolderTemplatesTests, ExplorerStoresTests/ViewSettingsStoreTests

- [ ] VIEW-059 → see DEV-110

### VIEW-060 · Column-header filter drop-down (P1)
- [x] Hovering the Type header shows ▾; clicking it opens a popover listing only types present in the folder with counts ("Text Document (12)").
- [x] Checking "PDF" shows only PDFs; additionally checking "Text Document" shows both (OR); adding a Size filter "Tiny" shows only tiny PDFs or text documents (AND).
- [x] While values load, the popover shows "Computing filters…" / „Filter werden berechnet …“.
- [x] The popover is operable with `⇥` and `Space`; the header menu's Filter ▸ lists the same values.
- [x] Filters work in search results on Name, Type and Folder path.
- [x] Verified by: ExplorerBrowserUITests/HeaderFilterPopoverTests, ExplorerCoreTests/ColumnFilterTests, ExplorerBrowserUITests/ColumnHeaderMenuTests, ExplorerCommandsTests/ViewExtrasCommandsTests

### VIEW-061 · Name filter ranges (P1)
- [x] The Name filter of the VIEW-053 fixture lists exactly the ranges present in their fixed order with counts.
- [x] With the German UI the ranges read „0 - 9“, „A - H“, „I - P“, „Q - Z“, „Andere“; checking "A - H" shows only names whose folded first letter is A–H.
- [x] Verified by: ExplorerCoreTests/ColumnFilterTests

### VIEW-062 · Date filter (calendar + buckets) (P1)
- [x] The date popover shows "Select a date or date range:" / „Wähle ein Datum oder einen Datumsbereich aus:“, a calendar and the present buckets oldest first.
- [x] Selecting 01.09–05.09 in the calendar and checking Today shows items of that range or today (OR).
- [x] Verified by: ExplorerBrowserUITests/HeaderFilterPopoverTests, ExplorerCoreTests/ColumnFilterTests

### VIEW-063 · Size filter buckets (P1)
- [x] The Size filter lists the buckets present with the exact byte limits of VIEW-055; checking Gigantic keeps only files ≥ 4,294,967,297 bytes.
- [x] A folder is matched by "Unspecified" while folder sizes are not calculated; German labels match VIEW-055.
- [x] Verified by: ExplorerCoreTests/ColumnFilterTests

### VIEW-064 · Type and other value filters (P1)
- [x] Authors lists each distinct author once with counts; a document with two authors matches when either is checked.
- [x] Search-results fixture `<root>/A/report1.txt`, `<root>/A/report2.txt`, `<root>/B/report3.txt`, `<root>/B/Sub/report4.txt`: the Folder path filter lists exactly "`<root>/A` (2)", "`<root>/B` (1)", "`<root>/B/Sub` (1)" in that order; checking `<root>/B` shows only report3.txt (report4.txt in the subfolder stays hidden); additionally checking `<root>/A` shows report1.txt, report2.txt and report3.txt.
- [x] Verified by: ExplorerCoreTests/ColumnFilterTests

### VIEW-065 · Filter combination, indicator, clearing, lifetime (P1)
- [x] A filtered column shows the filter indicator and VoiceOver reads "filtered".
- [x] Navigating to another folder shows it unfiltered; Back restores the filter; relaunch with session restore restores it.
- [x] Selected items hidden by a new filter leave the selection (⌘C then copies only visible items).
- [x] The count reads "12 items (filtered)" / „12 Objekte (gefiltert)“; View ▸ Filter ▸ Clear All Filters removes every filter and the command bar Filter button loses its highlight.
- [x] Verified by: ExplorerModelTests/TabModelTests, ExplorerBrowserUITests/HeaderFilterPopoverTests, ExplorerModelTests/SelectionModelTests, ExplorerModelTests/FolderContentsTests, ExplorerCommandsTests/ViewCommandHandlerTests, AppTests/ViewsE2ETests

### VIEW-070 · Per-folder view memory (P0)
- [x] Set a folder to Tiles, sorted by Size, grouped by Type, with an extra column; quit and relaunch: the folder shows exactly that view.
- [x] Renaming the folder and moving it to another folder on the same volume keeps its view.
- [x] With `advanced.viewSettingsLimit = 1000`, visiting 1,001 distinct folders evicts the least recently used unpinned entry; a pinned entry is never evicted.
- [x] With "Remember each folder's view settings" off, changed views are not restored after reopening and `view-settings.json` is not written.
- [x] No `.DS_Store` file or extended attribute is created in any visited test folder.
- [x] Verified by: ExplorerStoresTests/ViewSettingsStoreTests, AppTests/ViewsE2ETests

### VIEW-071 · Folder type templates (P1)
- [x] Properties ▸ Customize offers exactly General items, Documents, Pictures, Music, Videos (German Allgemeine Objekte, Dokumente, Bilder, Musik, Videos).
- [x] After Apply to Folders for Documents and then Reset Folders, a Documents folder shows the built-in Documents view again.
- [x] `FolderType` has the 14 raw values of Appendix B §B.4.2.
- [x] Verified by: ExplorerCoreTests/FolderTemplatesTests, ExplorerStoresTests/ViewSettingsStoreTests

### VIEW-072 · Automatic folder type detection (P1)
- [x] A folder with 6 JPEGs and 4 PDFs is detected as Pictures; 5 JPEGs and 5 PDFs gives General items (no majority > 50 %).
- [x] An empty folder shows General items and is re-detected on the next visit after 3 MP3s are added (→ Music).
- [x] A detected folder keeps its type after its contents change; a user-chosen type is never overwritten.
- [x] On a network volume shim no sniffing happens (General items); with "Choose the folder type automatically from its contents" off, unknown folders use General items.
- [x] Detection reads no file contents (FileSystemAccess read-bytes counter = 0) and does not delay the first rows.
- [x] Verified by: ExplorerCoreTests/FolderTypeDetectorTests

### VIEW-073 · "Optimize this folder for" and "Also apply this template to all subfolders" (P1)
- [x] View ▸ Folder View ▸ Optimize Folder For ▸ Music switches the folder immediately to the Music template.
- [x] With "Also apply this template to all subfolders", a newly created subfolder opens with the Music template; only one subtree rule is stored.
- [x] A pinned folder keeps its preset when its type changes.
- [x] Verified by: ExplorerCoreTests/ViewSettingsResolverTests, ExplorerStoresTests/ViewSettingsStoreTests

### VIEW-074 · Apply to Folders (P1)
- [x] Settings ▸ View ▸ Folder views names the frontmost tab's folder ("Current folder: Documents (Documents)" / „Aktueller Ordner: Dokumente (Dokumente)“) and updates when another tab becomes active.
- [x] Apply to Folders shows the alert text of the spec in the UI language with [Apply] [Cancel]; Cancel changes nothing.
- [x] After Apply, every unpinned Documents folder opens with the applied layout and columns; a pinned one keeps its view.
- [x] Edit ▸ Undo restores the previous records.
- [x] The button is disabled with no browser window and while Home, Gallery or a library is active.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerDialogsUITests/SettingsFolderViewsTests, ExplorerCoreTests/ViewSettingsResolverTests

### VIEW-075 · Reset Folders (P1)
- [x] Reset Folders shows a destructive alert whose default button is Cancel; confirming restores the built-in view for every unpinned folder of that type; Undo reverts it.
- [x] Reset This Folder clears only the current folder's view and pin.
- [x] Reset All Folders… clears entries, template defaults and subtree rules; pinned entries survive unless "Also reset folders set to “Always open in this view”" is checked; the action offers no Undo.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerStoresTests/ViewSettingsStoreTests

### VIEW-076 · Global vs per-folder state (P0)
- [x] Toggling Hidden Items, File Name Extensions, Item Check Boxes, Compact View or Status Bar in one window changes all open windows within one run-loop turn.
- [x] Changing the layout of folder A does not change folder B; two tabs showing folder A both show the new layout.
- [x] Column filters and selection differ per tab for the same folder.
- [x] Verified by: ExplorerModelTests/AppModelTests, ExplorerModelTests/TabModelTests

### VIEW-077 · Special location default views (P1)
- [x] This Mac opens in Tiles grouped into Folders, Devices and drives, Network locations (German Ordner, Geräte und Laufwerke, Netzwerkadressen).
- [x] The Trash opens in Details with Name, Original location, Date deleted, Size, Item type, Date modified.
- [x] Search results show the Folder column and relevance order without a header indicator until a header is clicked.
- [x] Changing the search results layout to Content applies to the next search too; Home and Gallery offer no layout commands.
- [x] Verified by: ExplorerCoreTests/FolderTemplatesTests, ExplorerStoresTests/ViewSettingsStoreTests, ExplorerCommandsTests/ViewCommandHandlerTests

### VIEWS-G240 · View Options panel (⌘J) (P1)
- [x] `⌘J` opens a floating panel titled with the active folder's name; View menu item reads "Show View Options" / „Darstellungsoptionen einblenden“ and "Hide View Options" while open.
- [x] Switching tabs or windows retitles the panel and shows the new folder's values; switching the layout changes the visible control set (icon controls vs Details controls).
- [x] Every control applies immediately to the folder (no OK button) and the change survives reopening the folder.
- [x] In Home, This Mac and Network unsupported buttons are disabled with a tooltip.
- [x] The panel reopens at launch if it was open at quit; all controls are reachable with Full Keyboard Access and labelled for VoiceOver.
- [x] Verified by: ExplorerDialogsUITests/ViewOptionsPanelTests, AppTests/ViewOptionsPanelE2ETests

### VIEWS-G241 · Text size per layout family and accessibility text size (P1)
- [x] The panel's Text size offers 10–16 pt; defaults are 12 pt in icon layouts and 13 pt in Details; setting Details to 16 pt affects every folder's Details view but not icon layouts.
- [x] At 13 pt and 100 % Details rows are 24 pt (20 pt compact); at 16 pt rows grow and no text is clipped.
- [x] Starting from Custom 100 %, View ▸ Text Size ▸ Bigger (`⌃⌘+`) steps the accessibility factor to 125 % and then 150 %; Default Size returns to "Follow system"; the factor also scales the status bar and details pane labels.
- [x] Settings ▸ Accessibility shows "Text size: Follow system · Custom (85 %–225 %)" / „Textgröße: Wie System · Eigene (85 %–225 %)“.
- [x] Verified by: ExplorerDesignTests/ThemeMetricsTests, ExplorerCommandsTests/ViewCommandHandlerTests

### VIEWS-G242 · Show item info (P2)
- [x] With Show item info on in Large icons, a folder with 12 visible items shows "12 items" / „12 Objekte“, a 1920 × 1080 PNG shows "1920 × 1080", a 3:12 MP3 shows "3:12", a volume shows "123 GB free" / „123 GB frei“; a .txt file shows no second line.
- [x] With hidden items off, the folder count excludes hidden entries.
- [x] On a network volume shim with default settings no folder count is computed (0 enumerations).
- [x] Verified by: ExplorerBrowserUITests/IconGridItemViewTests, ExplorerModelTests/MetadataSchedulerTests

### VIEWS-G243 · Show icon preview (per folder) vs global veto (P2)
- [x] Unchecking Show icon preview in one folder shows icons there while another folder keeps thumbnails.
- [x] With "Always show icons, never thumbnails" on, the panel check box is disabled with the note of the spec, and no folder shows thumbnails.
- [x] Verified by: ExplorerCoreTests/ViewSettingsResolverTests, ExplorerDialogsUITests/ViewOptionsPanelTests

### VIEWS-G244 · Label position (Bottom / Right) (P2)
- [x] Label position Right in Medium icons puts labels to the right (up to three lines, leading-aligned) and `→` still moves to the visually next item.
- [x] The setting is per folder and is copied by Apply to Folders.
- [x] Verified by: ExplorerBrowserUITests/IconGridLayoutTests

### VIEWS-G245 · Grid spacing (P2)
- [x] Grid spacing 2.0 doubles the inter-item spacing relative to 1.0; with Compact View on the base spacing is the compact one.
- [x] Values outside 0.5–2.0 in `view-settings.json` are clamped on load.
- [x] Verified by: ExplorerBrowserUITests/IconGridLayoutTests, ExplorerStoresTests/ViewSettingsStoreTests

### VIEWS-G246 · Icon-view background (P2)
- [x] Background Color shows that colour in icon layouts only; Picture shows the dropped image at actual size from the top-left; Details ignores it.
- [x] With Increase Contrast on, labels over the background get a translucent plate.
- [x] No file is written into the folder.
- [ ] Verified by: ExplorerBrowserUITests/IconGridLayoutTests; manual: set a dark picture background, check label legibility in light and dark mode

### VIEWS-G247 · Use relative dates (P2)
- [x] With "Use relative dates" checked, a file modified today at 14:03 shows "Today 2:03 PM" (en_US) / „Heute 14:03“ (de_DE); a file from last week shows the absolute date.
- [x] Sorting by Date modified is unchanged by the setting; default is unchecked (`view.dateFormat = short`).
- [x] At simulated midnight "Today" labels become "Yesterday" without reopening.
- [x] Verified by: ExplorerCoreTests/DateFormatterStyleTests

### VIEWS-G248 · Always open in this view (pinned folder view) (P2)
- [x] A pinned folder keeps its view after Apply to Folders, Use as Defaults, Apply to Sub-folders of its parent and Reset Folders.
- [x] Reset This Folder removes the pin.
- [x] A pinned folder is never evicted by the LRU limit.
- [x] Verified by: ExplorerStoresTests/ViewSettingsStoreTests

### VIEWS-G249 · Use as Defaults / Restore to Defaults / Apply to Sub-folders (P1)
- [x] The button reads "Use as Defaults for Documents Folders" in a Documents folder and "Use as Defaults for All Folders" while `⌥` is held; the latter changes the defaults of every type.
- [x] Apply to Sub-folders asks "Apply these view settings to all folders inside “X”?" and afterwards remembered and newly opened subfolders show the preset.
- [x] Each of the three actions is undone by one Edit ▸ Undo.
- [x] Only preset fields are copied (collapsed groups and expansion are not).
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, AppTests/ViewOptionsPanelE2ETests

### VIEWS-G250 · Show Library Folder (P2)
- [x] The check box appears only while the home folder (test-injected) is active.
- [x] Checking it clears the hidden flag of `~/Library` (verified with `URLResourceValues.isHidden == false`); unchecking sets it; Undo reverts.
- [ ] Verified by: ExplorerDialogsUITests/ViewOptionsPanelTests; manual: toggle and confirm Finder shows the same state

### VIEWS-G251 · Details icon size (small / large) (P2)
- [x] Icon size large shows 32 pt icons in Details with image thumbnails; small shows 16 pt; the choice is per folder.
- [x] At 32 pt the row height is at least 36 pt and no text is clipped; the setting is copied by Apply to Folders.
- [x] Verified by: ExplorerBrowserUITests/DetailsViewControllerTests

### VIEWS-G252 · Calculate all sizes (per folder) (P2)
- [x] Checking Calculate all sizes shows folder sizes in that folder only; another folder keeps blank folder sizes while the global setting is off.
- [x] On a network volume shim checking it first shows the confirmation of the spec; Cancel leaves it unchecked.
- [x] Verified by: ExplorerDialogsUITests/ViewOptionsPanelTests, ExplorerFileSystemTests/FolderSizeCalculatorTests

### VIEWS-G253 · Scope matrix and resolution order (P1)
- [x] A table-driven test covers the resolution order: pinned entry > folder entry > subtree rule > user template default > built-in template, then the global vetoes.
- [x] With `view.rememberFolderViews` off, a subtree rule and a user template default still apply.
- [x] The user guide contains the "what is remembered where" table.
- [ ] Verified by: ExplorerCoreTests/ViewSettingsResolverTests; manual: review docs/USER_GUIDE.md

- [x] VIEW-080 → see PANE-001
- [x] VIEW-081 → see PANE-069
- [x] VIEW-082 → see PANE-081

### VIEW-083 · Show ▸ Item check boxes (P1)
- [x] View ▸ Show ▸ Item Check Boxes / „Kontrollkästchen für Objekte“ turns check boxes on in all windows; default off; the Settings row "Use check boxes to select items" shows the same state.
- [x] With check boxes on, clicking a check box does not deselect other items; the setting survives relaunch.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerDialogsUITests/SettingsWindowTests, ExplorerBrowserUITests/SelectionControllerTests

### VIEW-084 · Show ▸ File name extensions (P0)
- [x] On a fresh settings store, "report.pdf" is displayed with its extension (D-08).
- [x] Unchecking View ▸ Show ▸ File Name Extensions / „Dateinamenerweiterungen“ displays "report" in every open window without a directory enumeration.
- [x] Renaming with extensions hidden edits only the base name.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCoreTests/DisplayNameFormatterTests, AppTests/ViewLayoutE2ETests

### VIEW-085 · Show ▸ Hidden items (P0)
- [x] `⇧⌘.` shows ".secret" and a file with `UF_HIDDEN` ghosted; pressing it again hides them; the default is hidden.
- [x] Toggling makes no directory enumeration call and updates all windows.
- [x] A selected hidden item leaves the selection when hidden items are hidden; the item count excludes hidden items.
- [x] German menu title „Ausgeblendete Objekte“.
- [x] Verified by: ExplorerModelTests/FolderContentsTests, AppTests/ViewLayoutE2ETests

### VIEW-086 · Hide selected items (P1)
- [x] View ▸ Hide Selected Items sets `UF_HIDDEN` on the selection; with all selected items hidden the item reads Unhide Selected Items and clears it (German Ausgewählte Objekte ausblenden / einblenden).
- [x] For a folder, the folder-only vs recursive choice is offered and the recursive choice sets the flag on all descendants.
- [x] A dot-named item stays hidden after Unhide and is reported.
- [x] Edit ▸ Undo restores the previous flags.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerFileSystemTests/ItemAttributesTests

- [x] VIEW-087 → see PANE-102
- [x] VIEW-090 → see NAV-120
- [x] VIEW-091 → see TAB-033

### VIEW-092 · Click items as follows (single / double click) (P1)
- [x] Default: a single click selects, a double-click opens.
- [x] Single-click mode: resting on an item for 400 ms selects it; `⌘`-hover adds, `⇧`-hover extends; a click without movement opens it; a double-click opens it once (one open event).
- [x] In single-click mode dragging an item still starts a drag and a drag on empty space still draws a rubber band; the cursor is the pointing hand over names.
- [x] Underline "only when I point at them" underlines only the hovered name; "always" underlines all names.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests, ExplorerBrowserUITests/HoverTrackerTests

- [x] VIEW-093 → see PANE-050
- [x] VIEW-094 → see PANE-050
- [x] VIEW-095 → see PANE-050
- [x] VIEW-096 → see PANE-051

### VIEW-097 · Folder Options shell = Settings window (P0)
- [x] `⌘,` opens the Settings window on the last selected tab; Tools ▸ Folder Options… and the command bar "…" ▸ Options open the General tab.
- [x] The tabs are General, View, Search, Privacy, Navigation, Files, Keyboard, Accessibility, Integrations, Advanced (German Allgemein, Ansicht, Suchen, Datenschutz, Navigation, Dateien, Tastatur, Bedienungshilfen, Integrationen, Erweitert).
- [x] Changing a check box applies at once to every window and there are no OK/Cancel/Apply buttons; Edit ▸ Undo reverts the last change.
- [x] Restore Defaults on the View tab is disabled when nothing differs; otherwise it asks "Restore the default settings on the “View” tab?" with "N settings will change." and resets only `view.*` keys; it is undoable.
- [x] A managed key is shown disabled with "This setting is managed by your organization." / „Diese Einstellung wird von deiner Organisation verwaltet.“; every control is reachable with Full Keyboard Access.
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests, ExplorerStoresTests/SettingsStoreTests

### VIEW-100 · Always show icons, never thumbnails (P1)
- [x] Default off; turning it on shows type icons for images, videos and PDFs in every layout and removes folder content previews.
- [x] While on, scrolling a 500-image folder issues 0 thumbnail requests (ThumbnailService counter).
- [x] German label „Immer Symbole statt Miniaturansichten anzeigen“.
- [x] Verified by: ExplorerPreviewTests/ThumbnailServiceTests, ExplorerCoreTests/ViewSettingsResolverTests

### VIEW-101 · Always show menus (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "the always-visible menu bar (Help ▸ search finds every command)"; no such setting exists.

### VIEW-102 · Decrease space between items (compact view) (P1)
- [x] Checking the Settings row switches View ▸ Compact View on and vice versa; German label „Abstand zwischen Objekten verringern (Kompaktansicht)“.
- [x] Restore Defaults on the View tab turns it off again.
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests

### VIEW-103 · Display file icon on thumbnails (P2)
- [x] Default on: a JPEG thumbnail in Large icons shows the default app's icon at the bottom-right (25 % of the edge); a plain type icon never gets one.
- [x] Turning it off removes the small icon; a cloud-badged thumbnail never shows it.
- [x] Verified by: ExplorerDesignTests/ItemIconViewTests

### VIEW-104 · Display file size information in folder tips (P2)
- [x] With the default (on) a folder tip shows "Size: …"; off, no size line appears and no folder walk is started.
- [x] On a network volume shim the folder tip never shows a size, whatever the setting (0 folder walks).
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests

- [x] VIEW-105 → see NAV-110

### VIEW-106 · Hidden files and folders (radio) (P0)
- [x] The radio group shows "Don't show hidden files, folders, or drives" selected by default; selecting "Show hidden files, folders, and drives" checks View ▸ Show ▸ Hidden Items.
- [x] German values „Ausgeblendete Dateien, Ordner und Laufwerke nicht anzeigen“ / „… anzeigen“.
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests

- [x] VIEW-107 → see DEV-005

### VIEW-108 · Hide extensions for known file types (P0)
- [x] The check box is unchecked by default and "report.pdf" shows its extension.
- [x] Checked: "report.pdf" shows "report"; "data.xyz123" (no registered type) shows its extension; "Safari.app" shows "Safari"; "invoice.pdf.app" shows its full name.
- [x] Checked: a file with Finder's "Hide extension" flag hides it; unchecked the flag is ignored.
- [x] Type-ahead "rep" selects "report.pdf" whether or not the extension is displayed.
- [x] Verified by: ExplorerCoreTests/DisplayNameFormatterTests

- [x] VIEW-109 → see OPS-062

### VIEW-110 · Hide protected operating system files (Recommended) (P1)
- [x] With hidden items shown and the option on (default), `.DS_Store`, `.fseventsd`, `._x` and items with `SF_RESTRICTED` stay invisible; turning it off shows them ghosted.
- [x] Unchecking shows the warning of the spec (en/de) with Cancel as default; Cancel keeps the option on.
- [x] View ▸ Show ▸ Protected Operating System Files reflects the inverted state.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests, ExplorerDialogsUITests/SettingsWindowTests

- [x] VIEW-111 → see TAB-057
- [x] VIEW-112 → see TAB-070

### VIEW-113 · Show drive letters (P2)
- [x] Default off; turning on "Show device identifiers of volumes (disk3s1)" shows "Macintosh HD (disk3s1)" in This Mac and the navigation pane, and "Share (server)" for a network volume.
- [x] Drawing the names makes no volume I/O (capacity/volume call counter unchanged).
- [x] docs/FEATURES.md explains that macOS has no drive letters.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests

### VIEW-114 · Show compressed or encrypted files in color (P2)
- [x] Default off; on: a file with `UF_COMPRESSED` has a blue name and an encrypted PDF a green name, in light and dark mode.
- [x] With Differentiate Without Color on, the encrypted PDF also shows the lock badge.
- [x] Verified by: ExplorerDesignTests/ItemStyleTests

### VIEW-115 · Show pop-up description for items (P1)
- [x] Default on: hovering a file shows an info tip; off: no info tip appears, but a truncated name still shows its full-name tooltip.
- [x] With the German UI the Settings row reads „Popupbeschreibungen für Objekte anzeigen“.
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests

- [x] VIEW-116 → see PANE-096
- [x] VIEW-117 → see PANE-100

### VIEW-118 · Show sync provider notifications (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "provider status and errors in the Status column and details pane (DEV-062)"; no such setting exists.

### VIEW-119 · Use check boxes to select items (P1)
- [x] The Settings row (default off, German „Kontrollkästchen zur Auswahl von Objekten verwenden“) and View ▸ Show ▸ Item Check Boxes always show the same state.
- [x] Toggling the Settings row adds or removes check boxes in all open windows immediately.
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests

### VIEW-120 · Use Sharing Wizard (Recommended) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "System Settings ▸ General ▸ Sharing and Properties ▸ Security"; no such setting exists.

- [ ] VIEW-121 → see VIEW-187, SRCH-006
- [ ] VIEW-122 → see PANE-016
- [x] VIEW-123 → see PANE-020
- [x] VIEW-124 → see PANE-013
- [x] VIEW-125 → see PANE-011
- [x] VIEW-126 → see PANE-017
- [x] VIEW-127 → see PANE-017

### VIEW-128 · Keep all legacy Advanced settings (P1)
- [x] Settings ▸ View ▸ Advanced settings lists exactly the 18 rows of the spec in that order (test compares the rendered order with Appendix B §B.2.2).
- [x] "Always show menus", "Launch folder windows in a separate process", "Show sync provider notifications" and "Use Sharing Wizard" are absent from Settings and present in docs/FEATURES.md and the user guide.
- [ ] Verified by: ExplorerDialogsUITests/SettingsWindowTests, ExplorerCoreTests/SettingsCatalogTests; manual: review docs/FEATURES.md

- [x] VIEW-135 → see SRCH-070
- [x] VIEW-136 → see SRCH-067
- [x] VIEW-137 → see SRCH-068
- [x] VIEW-138 → see SRCH-066

### VIEW-140 · Hidden items drawn semi-transparent (P0)
- [x] With hidden items shown, a hidden file's icon renders at 50 % opacity and its label in secondary colour in all eight layouts.
- [x] With Increase Contrast on, the icon is at 60 % and shows the `eye.slash` badge.
- [x] VoiceOver describes the item as hidden („ausgeblendet“ in German).
- [ ] Verified by: ExplorerDesignTests/ItemStyleTests; manual: `make snapshots` hidden-items states

### VIEW-141 · Cut items drawn semi-transparent (P0)
- [x] After `⌘X` on two files they are ghosted in the current tab and in a second window showing the same folder.
- [x] Ghosting ends after `⌘V` completes the move, after copying text in another app (pasteboard change), and after `⎋` in the item list (the files are then pasted as a copy).
- [x] VoiceOver describes the items as cut („ausgeschnitten“).
- [x] Verified by: ExplorerModelTests/FileClipboardTests, ExplorerBrowserUITests/ViewStateAccessibilityTests, ExplorerBrowserUITests/GridContentsTests, ExplorerBrowserUITests/KeyInputRoutingTests, ExplorerCoreTests/ItemSpeechFormatterTests

### VIEW-142 · Selection highlight (active / inactive) (P0)
- [x] A selected row uses the accent colour while the list is first responder in the key window and the unemphasized gray when another app or the address field is focused.
- [x] In icon layouts selection shows a rounded rectangle behind the icon and a pill behind the label; changing the system accent colour updates it live.
- [ ] Verified by: ExplorerDesignTests/ItemStyleTests; manual: `make snapshots` active/inactive selection, light/dark

### VIEW-143 · Hover highlight (P1)
- [x] Default on: moving the pointer over a row shows a subtle fill only in the key window and not while scrolling or dragging.
- [x] Turning off "Highlight items under the pointer" removes it.
- [x] Verified by: ExplorerBrowserUITests/HoverTrackerTests

### VIEW-144 · Keyboard focus ring (P1)
- [x] After `⌥↓` the focus ring sits on an unselected item while the selection is unchanged.
- [x] After a mouse click no focus ring is drawn until a key is pressed.
- [x] VoiceOver cursor follows the focused item.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests

### VIEW-145 · Drop-target highlight (P1)
- [x] Dragging a file over a folder item highlights that folder; over a file or empty space the whole view is highlighted.
- [x] The drop description reads "Move to “Documents”" or "Copy to …" per the operation (German „Nach „Dokumente“ verschieben“).
- [x] With the default settings a folder in the content area does not open while hovering during a drag; with "Open folders while dragging over them" on it opens after the spring-loading delay.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests

### VIEW-146 · Dark mode, accent color, accessibility display options (P0)
- [x] Switching Appearance, accent colour, Increase Contrast, Reduce Transparency or Differentiate Without Color updates open windows without relaunch.
- [x] The UI lint finds no hard-coded colours in item views except the tag palette.
- [x] With Reduce Motion on, no crossfade or insert animation runs (animation duration 0).
- [ ] Verified by: ExplorerDesignTests/ItemStyleTests; manual: `make snapshots` light/dark, Increase Contrast on

### VIEW-150 · File type icons (P0)
- [x] A .pdf, a .txt, an .app and a folder with a custom icon show their system icons at 16, 48, 96 and 256 pt.
- [x] Listing 1,000 files of one type calls the per-type icon API once (cache hit counter).
- [x] On a network volume shim a folder's custom icon is not read by default.
- [x] Verified by: ExplorerPreviewTests/IconServiceTests

### VIEW-151 · Image thumbnails (P0)
- [x] JPEG, PNG, HEIC, WebP and a RAW fixture show thumbnails in Medium icons; an EXIF orientation 6 fixture is shown upright; aspect ratio is preserved.
- [x] Image thumbnails have no page border.
- [x] Verified by: ExplorerPreviewTests/ThumbnailGeneratorTests

### VIEW-152 · Video thumbnails (P0)
- [x] An .mov fixture shows a video frame; an undecodable .mkv shows the type icon.
- [x] With "Show the duration on video thumbnails" on, Large icons show "0:05" on a 5 s video.
- [x] Verified by: ExplorerPreviewTests/ThumbnailGeneratorTests, ExplorerPreviewTests/ThumbnailServiceTests (duration format)

### VIEW-153 · PDF and document thumbnails (P0)
- [x] A PDF shows its first page with a page border; an RTF and a DOCX fixture show Quick Look thumbnails; an encrypted PDF shows the type icon.
- [x] A Keynote or Pages fixture shows its embedded Quick Look preview; a plain .txt file shows a text-page thumbnail in Large icons.
- [x] Verified by: ExplorerPreviewTests/ThumbnailGeneratorTests

### VIEW-154 · Other thumbnail formats (P1)
- [x] A font, a USDZ file and an MP3 with artwork show thumbnails; a .exe shows its type icon.
- [x] A format covered by an installed third-party Quick Look thumbnail extension shows its thumbnail without any app change.
- [ ] Verified by: ExplorerPreviewTests/ThumbnailGeneratorTests; manual: install a third-party Quick Look thumbnail extension (for example for Markdown) and check a matching file in Large icons

### VIEW-155 · Folder thumbnails with contents preview (P1)
- [x] A folder containing two JPEGs shows both previews inside a macOS folder icon in Large icons; a folder with only hidden images shows a plain folder.
- [x] A folder with a custom icon shows that icon and no preview; a folder picture chosen in Properties replaces the preview.
- [x] Adding an image to an empty folder updates its icon within 1 s; on a network shim no child enumeration happens by default.
- [x] Verified by: ExplorerPreviewTests/FolderThumbnailComposerTests

- [x] VIEW-156 → see PANE-139

### VIEW-157 · Thumbnail pipeline, cache and placeholders (P0)
- [x] While a thumbnail is pending the type icon is shown; the main thread is never blocked > 50 ms while scrolling 5,000 images.
- [x] Scrolling past 1,000 items quickly cancels the requests of rows that left the window (cancellation counter > 0, completed ≤ visible + prefetch).
- [x] Modifying an image file produces a new thumbnail on the next display.
- [x] Advanced ▸ Maintenance shows the cache use; [Clear Thumbnail Cache] sets it to 0.
- [x] Verified by: ExplorerPreviewTests/ThumbnailServiceTests, AppTests/ScrollPerformanceE2ETests

### VIEW-158 · Thumbnails on network, removable and cloud locations (P1)
- [x] On a network shim at most 2 thumbnail jobs run concurrently and none starts during live scrolling until 150 ms after it stops.
- [x] Turning off "Show thumbnails" in Network and slow volumes shows icons there while local folders keep thumbnails.
- [x] A dataless iCloud file shows an icon with cloud badge and is not downloaded (materialization counter 0).
- [x] Verified by: ExplorerPreviewTests/ThumbnailServiceTests, ExplorerFileSystemTests/DatalessPolicyTests

### VIEW-159 · 3D model thumbnails (STL, 3MF) (P1)
- [x] A binary STL, an ASCII STL and a 3MF fixture without a picture show the drawn model, bare and on a transparent background; STL and 3MF of the same box give the same picture.
- [x] A 3MF fixture with a stored picture shows it (by its package relationship or at the slicers' usual place); a blank, broken or tiny picture is ignored and the model drawn.
- [x] Units, components, transforms, mirrored and several objects and model parts in other files (Production Extension) give the right size, triangle and object count.
- [x] Cut-off, contradictory and oversized files, component cycles and multiplications, archives with impossible offsets, a deflate bomb and a document type declaration are refused without a crash; the file keeps its type icon.
- [x] Cloud-only models are not read; cancelling stops the reader.
- [x] Verified by: ExplorerPreviewTests/ModelFileTests, ExplorerPreviewTests/ModelThumbnailTests

### VIEW-160 · Alias and symbolic link arrow overlay (P0)
- [x] An alias and a symbolic link show the arrow badge at the bottom-left in Details and in Large icons; a regular file does not.
- [x] VoiceOver describes them as alias / symbolic link.
- [x] Alias, symlink, `.lnk` and `.url` fixtures show the arrow badge in Details, icon views and the navigation pane; VoiceOver includes "alias".
- [x] The badge is drawn at the bottom-left corner at every icon size from 16 to 256 pt (snapshot test).
- [x] Verified by: ExplorerDesignTests/ItemIconViewTests, ExplorerPreviewTests/IconServiceTests

- [ ] VIEW-161 → see DEV-062
- [x] VIEW-162 → see DEV-070

### VIEW-163 · Lock / encrypted / compressed overlays (P2)
- [x] A locked file (`chflags uchg`) shows the lock badge at the top-right; an unlocked one does not.
- [x] A compressed file shows no badge.
- [x] Verified by: ExplorerDesignTests/ItemIconViewTests

### VIEW-164 · Mac-specific badges (quarantine, broken link, tags) (P2)
- [x] By default an alias whose target was deleted shows the broken-link badge; a quarantined file shows no badge until "Mark files downloaded from the internet" is on.
- [x] On a network shim neither badge is computed by default (0 xattr/alias reads).
- [x] Verified by: ExplorerDesignTests/ItemIconViewTests, ExplorerModelTests/VolumePolicyTests

### VIEW-165 · Overlay positions and priority (P1)
- [x] A locked, quarantined alias to a cloud file in Large icons shows arrow bottom-left, cloud status bottom-right, lock top-right with quarantine to its left, all at the same time.
- [x] With check boxes on, the check box occupies the top-left; the file icon of VIEW-103 is not drawn when a cloud badge is present.
- [x] Verified by: ExplorerDesignTests/ItemIconViewTests

### VIEW-170 · File info tips (P1)
- [x] Hovering a text file shows "Type: …", "Size: …", "Date modified: …" (German „Typ:“, „Größe:“, „Änderungsdatum:“); a PNG shows Item type, Dimensions, Size; an MP3 Contributing artists, Album, Length.
- [x] A value that loads after the tip opened appears in the open tip; empty values are omitted.
- [x] The tip closes on scroll, key press, click, pointer exit and `⎋`.
- [x] With keyboard focus on an item the tip appears after the delay; VoiceOver help contains the same text.
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests

### VIEW-171 · Folder info tips (P1)
- [x] A folder with subfolders A–G and files shows "Folders: A, B, C, D, E, …" and "Files: …" with at most five names each; an empty folder shows "Empty folder" / „Leerer Ordner“.
- [x] A folder whose size walk exceeds 1.5 s shows "Size: more than …" / „Größe: mehr als …“.
- [x] On a network shim the tip shows names only and no size.
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests

### VIEW-172 · Volume info tips (P2)
- [x] Hovering a volume shows "Space free: …" and "Total size: …" (German „Freier Speicher:“, „Gesamtgröße:“) without a capacity query (counter unchanged); a cache entry older than 5 minutes adds "Updated N minutes ago".
- [x] With `view.sizeUnits = decimal` the values use decimal units.
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests, ExplorerSystemTests/VolumeCapacityCacheTests

### VIEW-173 · Truncated-name tooltip (P1)
- [x] A truncated name in Details shows the full name in place on hover; in Small icons and Large icons a tooltip shows it.
- [x] Non-truncated names show no such tooltip; with an info tip shown, its first line is the full name.
- [x] Verified by: ExplorerBrowserUITests/InfoTipControllerTests

### VIEW-180 · Click / click on empty space (P0)
- [x] Clicking an item selects only it; clicking empty space clears the selection while the focus ring position stays.
- [x] In Details, clicking the empty area of a row right of the name selects that row.
- [x] A slow second click on the name of the only selected item starts rename; with "Rename by clicking a selected name" off it does not.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests, ExplorerBrowserUITests/IconGridLayoutTests

### VIEW-181 · ⌘-click toggle (P0)
- [x] `⌘`-click adds an unselected item and removes a selected one without changing the rest; `⌃`-click opens the context menu instead.
- [x] After `⌘`-click on item 4, `⇧`-click on item 6 selects the range 4–6 (anchor moved to item 4).
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests

### VIEW-182 · ⇧-click range, ⌘⇧-click additive range (P0)
- [x] Click item 3, `⇧`-click item 7 selects 3–7; then `⌘`-click 10 and `⌘⇧`-click 12 results in 3–7 plus 10–12.
- [x] In Large icons a `⇧`-click range follows reading order across rows.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests

### VIEW-183 · Rubber-band (marquee) selection (P0)
- [x] Dragging from empty space in Large icons selects exactly the items the rectangle intersects, updating live.
- [x] In Details a drag starting on the empty part of a row draws a marquee; a drag starting on a name starts a file drag.
- [x] `⌘`-drag toggles intersected items relative to the prior selection; `⇧`-drag adds them.
- [x] Dragging to the bottom edge autoscrolls and keeps extending the selection.
- [x] Verified by: ExplorerBrowserUITests/RubberBandControllerTests, ExplorerBrowserUITests/IconGridLayoutTests, ExplorerBrowserUITests/GridGeometryTests

### VIEW-184 · Keyboard navigation per layout (P0)
- [x] In a Large icons grid with 5 columns, `→` from the last item of row 1 selects the first item of row 2 and `↓` from item 2 selects item 7.
- [x] `Home`/`End` (`fn←`/`fn→`) select the first/last item and scroll to it; `PgDn` moves the selection by one visible page.
- [x] `↑` from the first item of a group focuses the group header.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests, ExplorerBrowserUITests/ListLayoutTests

### VIEW-185 · ⇧+arrow range extension and anchor (P0)
- [x] From item 5, `⇧↓` three times selects 5–8; `⇧↑` once then selects 5–7; `⇧End` selects 5 through the last item.
- [x] In Large icons `⇧→` from the last item of a row extends to the first item of the next row.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests

### VIEW-186 · Focus-only move (⌥+arrows) and ⌥Space (P1)
- [x] With item 1 selected, `⌥↓` `⌥↓` moves the focus ring to item 3 without changing the selection; `⌥Space` adds item 3; pressing it again removes it.
- [x] Plain `Space` opens Quick Look and never toggles selection; in the Finder preset `⇧Space` toggles.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests, ExplorerCoreTests/KeyBindingPresetTests

### VIEW-187 · Type-ahead selection (P0)
- [x] Typing "re" within 1 s (the type-ahead delay) selects the first item starting with "re" (case-insensitive, "Résumé" matches "re"); typing "r" repeatedly cycles through items starting with r.
- [x] After a pause longer than the type-ahead delay (default 1.0 s) typing starts a new prefix.
- [x] A new prefix search starts at the first item in display order, not at the focused item (Appendix A §3.1): in a folder with Recipe.txt, Record.txt and Report.txt sorted by Name ascending and Record.txt focused, typing "re" selects Recipe.txt; sorted by Name descending it selects Report.txt. Only repeating one letter continues after the focused item and wraps (NAV-093).
- [x] Items in collapsed groups are skipped; a hidden extension is not part of the matched text.
- [x] On a German keyboard `⌥L` types "@" into the prefix instead of triggering a command.
- [x] Verified by: ExplorerBrowserUITests/TypeSelectControllerTests

### VIEW-188 · Select All (P0)
- [x] `⌘A` selects all visible items, including items of collapsed groups, but not items removed by a filter or hidden items while hidden items are off.
- [x] `⌘A` in the rename or address field selects the text only.
- [x] `⌘A` while the navigation pane has focus (after a click on a row such as Desktop) selects the open folder's items and moves the focus to the item list, as the Finder does (Explorer ignores Ctrl+A there; the tree has single selection).
- [x] Verified by: ExplorerModelTests/SelectionModelTests, ExplorerCommandsTests/SelectionCommandsTests, ExplorerBrowserUITests/KeyInputRoutingTests, ExplorerChromeUITests/NavigationPaneSelectAllTests

### VIEW-189 · Select None (P0)
- [x] `⌥⌘A` clears the selection and leaves the focus ring where it was; German menu title „Nichts auswählen“.
- [x] With nothing selected the command is disabled; it is also in the command bar "…" menu.
- [x] Verified by: ExplorerModelTests/SelectionModelTests

### VIEW-190 · Invert Selection (P1)
- [x] With 3 of 10 visible items selected, `⌥⇧⌘A` selects the other 7.
- [x] German menu title „Auswahl umkehren“; the command is also in the command bar "…" menu.
- [x] Verified by: ExplorerModelTests/SelectionModelTests, ExplorerCoreTests/MenuLayoutTests

### VIEW-191 · Check-box selection and header "select all" box (P1)
- [x] With check boxes on, clicking the check boxes of items 2 and 5 selects both (like `⌘`-click).
- [x] The Name header check box selects all visible items, deselects all on the next click, and shows the mixed state for a partial selection.
- [x] Check boxes appear on hover, on selected items and on all items while the selection is not empty.
- [x] VoiceOver labels read "Select item" / „Objekt auswählen“ and "Select all" / „Alle auswählen“.
- [x] Verified by: ExplorerBrowserUITests/SelectionControllerTests, ExplorerBrowserUITests/DetailsHeaderViewTests, ExplorerBrowserUITests/HoverTrackerTests, ExplorerBrowserUITests/IconGridLayoutTests

### VIEW-192 · Secondary-click selection semantics (P0)
- [x] With items 1–3 selected, right-clicking unselected item 5 selects only item 5 and shows its menu; right-clicking item 2 keeps 1–3 selected and the menu uses the count title ("Open 3 Items").
- [x] Right-clicking empty space clears the selection and shows the background menu.
- [x] `⇧⌘M` opens the focused item's context menu at its position.
- [x] Verified by: ExplorerBrowserUITests/ContextMenuControllerTests, ExplorerBrowserUITests/GridInteractionTests

### VIEW-193 · Selection persistence (P0)
- [x] With 3 items selected, refresh, re-sort, switching layout and an external `touch` of another file keep the same 3 selected.
- [x] New Folder (`⇧⌘N`) leaves only the new folder selected and in rename mode; after `⌘V` the pasted items are selected.
- [x] After moving items 4–5 to the Trash, item 6 is focused and selected.
- [x] Entering a subfolder and pressing Back selects that subfolder and scrolls it into view.
- [x] Verified by: ExplorerModelTests/SelectionModelTests, ExplorerModelTests/TabModelTests

### VIEW-194 · Selection feedback (count, size, announcements) (P0)
- [x] Selecting 3 files of 1 MiB each yields the summary "3 items selected" and "3.00 MB" (German „3 Objekte ausgewählt“, „3,00 MB“); selecting one yields "1 item selected" / „1 Objekt ausgewählt“.
- [x] A selection containing a folder sums only files unless folder sizes are calculated.
- [x] VoiceOver announces the count after a selection change (once, debounced 0.3 s); with "Announce selection changes" off it does not.
- [ ] Verified by: ExplorerModelTests/SelectionModelTests; manual: VoiceOver on, `⇧↓` three times, hear the count

### VIEW-195 · Open the selection (double-click / Return) (P0)
- [x] `↩` on a folder navigates the current tab into it; on a file it opens in the default app; with two folders selected the tab navigates into the first.
- [x] Opening 16 items asks "Are you sure you want to open 16 items?" / „Möchtest du wirklich 16 Objekte öffnen?“; 15 items open without asking.
- [x] With "Return key renames" on, `↩` starts rename and `⌘↓`/`⌘O` still open.
- [x] Double-clicking an item in the Trash shows Properties.
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, ExplorerCommandsTests/OpenCommandsTests, ExplorerBrowserUITests/KeyInputRoutingTests, ExplorerBrowserUITests/InlineRenameControllerTests, ExplorerBrowserUITests/SelectionControllerTests

### VIEW-200 · "This folder is empty." (P0)
- [x] An empty folder shows "This folder is empty." / „Dieser Ordner ist leer.“ near the top centre (below the headers in Details).
- [x] A folder containing only hidden files shows it while hidden items are off and lists the files while they are on.
- [x] The text never appears while the first batch is still loading.
- [x] Verified by: ExplorerBrowserUITests/EmptyStateTests, AppTests/LocalizationE2ETests

### VIEW-201 · "No items match your search." (P1)
- [x] A filter that matches nothing shows "No items match your search." / „Es wurden keine Suchergebnisse gefunden.“ with [Clear All Filters] / [Alle Filter löschen]; clicking it restores all items.
- [x] A search without results shows the text without the button when no filter is active.
- [x] Verified by: ExplorerBrowserUITests/EmptyStateTests

### VIEW-202 · "Working on it…" loading state (P1)
- [x] With a 2 s latency shim, "Working on it…" / „Wird bearbeitet …“ with a spinner appears after 300 ms and disappears with the first batch; with a 100 ms shim it never appears.
- [x] Items appear in batches (first ≤ 500); `⎋` stops loading and keeps the received items.
- [x] Verified by: ExplorerModelTests/FolderContentsTests

### VIEW-203 · Refresh (P0)
- [x] `⌘R` and `F5` (Finder preset `⌥⌘R`) re-enumerate the folder, keep the selection and scroll position, and show a file that was created behind the watcher's back (watcher disabled in the test).
- [x] Refresh drops cached thumbnails and properties for that folder (next display regenerates them) and refreshes the volume capacity.
- [x] In search results Refresh re-runs the search.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests, AppTests/ViewLayoutE2ETests

### VIEW-204 · Automatic refresh on file system changes (P0)
- [ ] Creating, renaming and deleting files in a visible local folder from outside the app updates the view within 300 ms, keeping the selection.
- [ ] On an SMB volume (manual) an external change appears without pressing Refresh; on a no-notification shim polling happens every 5 s only while the folder is visible in the key window.
- [ ] Creating 500 files at once updates without insert animations.
- [ ] Verified by: ExplorerFileSystemTests/DirectoryWatcherTests, AppTests/ViewLayoutE2ETests; manual: SMB share, change a file from another Mac
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* 1,000 external changes in a 100,000-item folder were applied 7.4 s (Release) and 9.2 s (Debug) after the last change in round 5 (AppTests LargeFolderPerformanceE2ETests); not re-measured after the O(changes) apply of the final round.

### VIEW-205 · Large-folder performance and virtualization (P0)
- [x] A generated 10,000-item local folder shows first rows ≤ 150 ms and its final order ≤ 300 ms; a 100,000-item folder is complete ≤ 1 s (reference machine, tolerance factor).
- [x] During the 100,000-item open the main thread is never blocked > 50 ms (hang detector).
- [x] Scrolling 10,000 rows in Details has no hitches above the budget of VIEWS-G286.
- [x] Verified by: ExplorerFileSystemTests/DirectoryListerPerformanceTests, AppTests/ScrollPerformanceE2ETests

### VIEW-206 · Inaccessible / unavailable folder states (P0)
- [x] Opening a folder with mode 000 shows "You don't have permission to see the contents of this folder." / „Du hast keine Berechtigung, den Inhalt dieses Ordners anzuzeigen.“ with [Properties]; no alert appears.
- [x] A privacy-protected location without consent additionally shows [Open Privacy & Security Settings…], which opens the Full Disk Access pane.
- [x] An unmounted volume location shows "This location is not available." with [Try Again]; after remounting, Try Again shows the contents.
- [x] Verified by: ExplorerBrowserUITests/EmptyStateTests, ExplorerModelTests/TabModelTests

### VIEW-210 · Finder tags in views (P2)
- [x] A file tagged Red and Green shows two colour dots after its name in Details and in Large icons; a file with four tags shows three dots.
- [x] The Tags column reads "● ● Red; Green"; `⌃⌥⌘6` sorts and `⌃⌘6` groups by tags (multi-valued).
- [x] Turning off "Show tag colors next to names" removes the dots but not the column; VoiceOver reads the tag names.
- [x] Verified by: ExplorerDesignTests/TagDotsViewTests, ExplorerCoreTests/ItemGrouperTests

### VIEW-211 · Optional Finder-style extras (P2)
- [x] Date added and Date last opened are listed in Choose Details; checking them adds the two columns to Details.
- [x] With View ▸ Show Zoom Slider in Status Bar / „Zoomregler in der Statusleiste anzeigen“ on, the status bar shows a size slider in icon layouts and hides it in Details; dragging it from Medium icons (48 pt) to its right end sets 256 pt and the View menu checks Extra Large Icons.
- [x] By default folders show an empty Size cell; with "Calculate folder sizes" / „Ordnergrößen berechnen“ on, a folder shows "Calculating…" / „Wird berechnet …“ and then its recursive size (fixture of 3 × 1 MiB files: "3.00 MB").
- [x] No Columns layout, command or shortcut exists (`ViewLayout` has 8 cases; catalog has no columns-layout command); docs/FEATURES.md names Finder's column view as the alternative.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/PropertyCatalogTests, ExplorerChromeUITests/StatusBarViewTests, ExplorerFileSystemTests/FolderSizeCalculatorTests

### VIEW-212 · Use Finder's hidden-files / extensions preferences (P2)
- [x] Default off. With it on and Finder's `AppleShowAllFiles = true` (test suite domain), hidden items are shown and MacExplorer's Hidden Items control is disabled with a footnote.
- [x] Changing Finder's value and reactivating MacExplorer updates the state; MacExplorer never writes to `com.apple.finder`.
- [x] Verified by: ExplorerStoresTests/SettingsStoreTests

### VIEWS-G220 · Setting "Enable window preloading for faster launch times" (P1)
- [x] The check box is checked by default and sits after "Display the full path in the title bar and tabs"; German label „Vorabladen von Fenstern für schnellere Startzeiten aktivieren“.
- [x] With "Keep running when all windows are closed" off, it is disabled with the note of the spec.
- [x] Unchecking it releases the spare window within 1 s (footprint drops by ≥ 80 % of the spare's measured cost) and the app keeps running.
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests, AppTests/SpareWindowE2ETests

### VIEWS-G221 · Prewarmed hidden window and warm caches (P1)
- [x] With preloading on, `⌘N`, a Dock click without windows and the global shortcut each show a window whose start page is already drawn; a new spare exists 2 s later.
- [x] The spare never appears in the Window menu, the Dock menu, AppleScript `windows`, `session.json` or the "last window closed" logic.
- [x] A file created in the start location while the spare is hidden is visible when the spare is shown.
- [x] A simulated memory-pressure warning destroys the spare; it is not recreated until pressure returns to normal.
- [x] Verified by: AppTests/SpareWindowE2ETests

### VIEWS-G222 · Launch and window-open time budgets (P0)
- [ ] Signpost measurements on the reference machine: cold launch ≤ 1,000 ms, warm ≤ 400 ms; new window ≤ 150 ms with spare, ≤ 300 ms without; new tab ≤ 100 ms; 10k folder first rows ≤ 150 ms, final ≤ 300 ms; 100k ≤ 1,000 ms; spare footprint ≤ 40 MB.
- [ ] No main-thread stall > 100 ms occurs in these scenarios.
- [ ] A debug build logs a fault when a budget is exceeded (forced by an injected delay).
- [ ] Verified by: AppTests/LaunchPerformanceE2ETests, ExplorerCoreTests/PerformanceSignpostsTests
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* Release, one run: a 100,000-item folder completes after 1,001.4 ms (budget 1,000 ms) with a 59.5 ms main-thread block, and opening 10,000 items blocks the main thread for 72.0 ms (budget 50 ms). Debug passes with its ×3 budgets.

### VIEWS-G260 · No-wake-up I/O policy (P0)
- [x] Launch and 15 idle minutes (accelerated clock) with This Mac visible make 0 calls to a volume flagged sleeping after the initial load and 0 `statfs` calls on network paths from timers.
- [x] After a simulated wake no network call happens for 10 s.
- [x] Relaunch with background tabs on a sleeping volume makes 0 calls to it until a tab is activated.
- [x] Verified by: ExplorerFileSystemTests/IOAuditTests, ExplorerSystemTests/VolumeServiceTests, ExplorerSystemTests/VolumeCapacityCacheTests, ExplorerSystemTests/NetworkReconnectorTests, ExplorerModelTests/FolderLocationProviderTests

### VIEWS-G261 · Volume capacity cache and refresh triggers (P1)
- [x] At launch This Mac shows capacity bars from the persisted cache with 0 capacity queries before the first frame.
- [x] Important-usage capacity is queried at most once per 60 s per local volume while visible, never on the main thread, and never for network volumes.
- [x] Copying a file to a volume, mounting it and `⌘R` each trigger one refresh; a value older than 5 minutes shows "Updated N minutes ago" in its tooltip.
- [x] A network capacity query that takes longer than 3 s is abandoned and its late result ignored.
- [x] Space freed or used outside the app reaches the volume records that the capacity bars, This Mac tiles, the status bar, the details pane and Properties read: within 60 s while a browser window is visible, at once when the app becomes active, and when a volume's Properties open; no relaunch needed.
- [x] Verified by: ExplorerSystemTests/VolumeCapacityCacheTests, ExplorerModelTests/FolderFactsTests

### VIEWS-G262 · Lazy expansion on sleeping, slow or network volumes (P1)
- [x] Showing the tree and Details triangles for folders on a rotational or network shim makes 0 enumeration calls until a folder is expanded.
- [x] On a local SSD the "has subfolders" probe runs only for visible rows (count ≤ visible rows).
- [x] Verified by: ExplorerSystemTests/VolumeClassifierTests, ExplorerModelTests/DirectoryTreeTests

### VIEWS-G263 · "Waking disk…" / slow-volume state (P1)
- [x] With a rotational shim whose first call takes 3 s, "Waking disk “Name”…" / „Volume „Name“ wird aktiviert …“ appears after 500 ms; the address bar and other tabs stay responsive (main thread never blocked > 50 ms).
- [x] A network shim shows "Connecting to “server”…"; `⎋` cancels the request.
- [x] Verified by: ExplorerModelTests/FolderContentsTests, ExplorerFileSystemTests/FileSystemAccessTests

### VIEWS-G264 · Automount and unreachable-server safety (P0)
- [x] Browsing This Mac and the navigation pane makes 0 calls under `/net` and `/Network/Servers`; autofs and `MNT_DONTBROWSE` mounts are not listed.
- [x] A shim mount whose server does not respond is listed without blocking and marked "not responding" after one failed probe; probes back off from 30 s up to 5 min.
- [x] A debug build traps when a network-path call is made on the main thread.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerFileSystemTests/FileSystemAccessTests

### VIEWS-G265 · I/O audit test ("zero wake-ups") (P1)
- [x] The audit test runs in `make test` and fails when any idle-phase call reaches the sleeping or unreachable shim volume.
- [x] The report lists call counts per volume, call class and thread, and a deliberately injected idle poll makes the test fail.
- [ ] Verified by: ExplorerFileSystemTests/IOAuditTests; manual (optional nightly): `sudo fs_usage -w -f filesys <pid>` for 10 idle minutes with an external HDD shows no access

### VIEWS-G270 · Volume performance classes (P1)
- [x] Shim volumes of type apfs (SSD), apfs (rotational), msdos, exfat, smbfs, nfs and a CloudStorage path classify as localFast, localRotational, localSlow, localSlow, network, network, cloud.
- [x] A local shim with 30 ms median metadata latency is treated as network after the sampling window.
- [x] Verified by: ExplorerSystemTests/VolumeClassifierTests

### VIEWS-G271 · Metadata tiers and loading policy (P0)
- [x] Listing a folder performs no per-item xattr, readlink, alias or `.localized` reads (per-item T2 counter 0 before the first paint).
- [x] On a network shim, display names equal file names and icons come from UTTypes (0 custom-icon reads).
- [x] The model holds no `URL` objects with cached resource values after listing (debug inspection).
- [x] Verified by: ExplorerFileSystemTests/DirectoryListerTests, ExplorerFileSystemTests/FileSystemAccessTests

### VIEWS-G272 · Visible-rows-only loading, prefetch and cancellation (P0)
- [x] Details with 40 visible rows and the Tags column makes ≤ 40 T2 calls, ≤ 80 after scrolling one page; a fast fling through 5,000 rows stays below 2 × visible rows.
- [x] Sorting a 4,812-item network folder by Dimensions asks the confirmation of the spec (en/de); Cancel keeps the previous sort.
- [x] Values fade in without changing row heights.
- [x] Verified by: ExplorerModelTests/MetadataSchedulerTests, ExplorerFileSystemTests/FileSystemAccessTests

### VIEWS-G273 · Defaults on network and slow volumes (P1)
- [x] On a network shim with default settings: no folder previews, no custom icons, no folder counts, no automatic folder type detection, no quarantine or broken-alias badges, blank Date last opened.
- [x] Settings ▸ View ▸ Network and slow volumes shows the six rows with their defaults and the footnote (en/de); toggling "Count items in folders" enables counts there.
- [x] Verified by: ExplorerModelTests/VolumePolicyTests, ExplorerDialogsUITests/SettingsWindowTests

### VIEWS-G274 · Dataless (cloud) files are never materialized by view code (P0)
- [x] Browsing a shim folder of dataless files in every layout, with all columns and info tips, performs 0 content reads of `SF_DATALESS` items.
- [x] Folder counts and sizes inside a dataless folder show "—" and enumerate nothing.
- [x] Worker threads report the materialize-off policy (`getiopolicy_np` in the test); the copy engine thread reports it on.
- [ ] Verified by: ExplorerFileSystemTests/DatalessPolicyTests; manual: iCloud Drive with "Optimize Mac Storage", browse an evicted folder, confirm no downloads start

### VIEWS-G275 · `FileSystemAccess` layer and latency-injected tests (P1)
- [x] Opening a 5,000-item folder at 200 ms RTT makes ≤ ⌈5000 / batch⌉ + 2 directory calls and 0 per-item T2/T3 calls before the first paint; first rows within 3 × RTT + 100 ms.
- [x] Thumbnails on a network shim run ≤ 2 concurrent jobs per volume and scrolled-away jobs are cancelled (count asserted).
- [x] A lint/test finds no direct `FileManager`/`URL` resource-value I/O in ExplorerModel or the UI packages outside the `FileSystemAccess` implementation.
- [x] Verified by: ExplorerFileSystemTests/FileSystemAccessTests

### VIEWS-G280 · Item model memory layout and per-item budget (P0)
- [x] A 100,000-item fixture model uses ≤ 256 bytes per item on average including names (memory metric).
- [x] The T2/T3 side table never exceeds 5,000 entries per folder model.
- [x] Verified by: ExplorerCoreTests/FileItemTests, ExplorerFileSystemTests/DirectoryListerPerformanceTests

### VIEWS-G281 · Model budget across tabs, shared directory models (P0)
- [x] Two tabs on the same folder share one directory model (registry count 1).
- [x] 20 tabs × 100,000 items keep live model memory ≤ budget + 10 %; activating a discarded tab restores selection and scroll position.
- [x] A running search tab is not discarded; under simulated pressure its results are cleared with "Search results were cleared to free memory." and [Search Again].
- [x] Verified by: ExplorerModelTests/DirectoryModelRegistryTests, AppTests/MemoryBudgetE2ETests

### VIEWS-G282 · Thumbnail and icon caches with byte limits (P0)
- [x] After scrolling 5,000 images in Extra large icons, the thumbnail cache cost is ≤ its byte limit and footprint growth ≤ limit + 15 %.
- [x] Zooming from 96 to 256 pt drops the 96 pt entries after 2 s; the icon cache stays ≤ 32 MB.
- [x] Verified by: ExplorerPreviewTests/ThumbnailCacheBudgetTests, AppTests/MemoryBudgetE2ETests

### VIEWS-G283 · Release of off-screen tab views (P1)
- [x] With 12 tabs visited in one window, at most 8 tab view hierarchies are alive (1 active + 7).
- [x] Reactivating a released tab rebuilds it within 100 ms with selection and scroll position restored.
- [x] Verified by: ExplorerBrowserUITests/BrowserViewCacheTests, AppTests/MemoryBudgetE2ETests

### VIEWS-G284 · Memory-pressure handling (P1)
- [x] Calling the handler with `.warning` destroys the spare, halves the thumbnail cache, keeps ≤ 2 background tab views and discards background models until 50 % of the budget.
- [x] `.critical` keeps only visible thumbnails and models, pauses searches without losing results and flushes the view settings store; tab state survives.
- [ ] Verified by: ExplorerModelTests/AppModelTests, ExplorerModelTests/ModelBudgetTests, ExplorerBrowserUITests/BrowserViewCacheTests, ExplorerPreviewTests/ThumbnailServiceTests, ExplorerPreviewTests/IconServiceTests, AppTests/LifecycleObserverE2ETests; manual: `memory_pressure -S -l critical` while 10 tabs are open, app keeps running with all tabs

### VIEWS-G285 · Signpost instrumentation and performance HUD (P1)
- [x] An Instruments recording of launch, navigation and scrolling shows all intervals and events listed in the spec under subsystem `de.macexplorer`, category Performance.
- [x] The debug menu's Performance HUD toggles the overlay; it has no keyboard shortcut and is absent from Release menus.
- [ ] Verified by: ExplorerCoreTests/PerformanceSignpostsTests; manual: record with Instruments' Points of Interest

### VIEWS-G286 · Performance baselines and CI budget checks (P0)
- [ ] The Performance test plan runs every model and UI test listed in the spec and fails when an absolute budget is exceeded (tolerance from `MACEXPLORER_PERF_TOLERANCE`).
- [ ] Baselines for the CI machine are committed in `AppTests/TestPlans/PerformanceBaselines.json` (keyed by `hw.model` and the build configuration of the tests) and compared only in the Performance test plan or with `MACEXPLORER_PERF_BASELINES=1`; the default test plan checks the absolute budgets only; the leak check (10 × open/close 20 tabs) returns within 10 % of the idle footprint.
- [ ] Verified by: AppTests/PerformanceBaselinesTests, AppTests/LaunchPerformanceE2ETests, AppTests/MemoryBudgetE2ETests, AppTests/ScrollPerformanceE2ETests, ExplorerFileSystemTests/DirectoryListerPerformanceTests
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* Release, one run: a re-sort of 100,000 items took 265.4 ms (budget 250 ms) with a 141.6 ms main-thread block (50 ms), grouping by Date modified blocked 53.6 ms, and expanding 49 folders of 1,000 items blocked 952 ms (100 ms; Debug 1,460 ms against 300 ms). The Core sorter alone takes 9–34 ms per re-sort in Release. The committed Release baselines in PerformanceBaselines.json predate the final round (re-recording did not produce a file), so the regression guard is loose.


## 4. File operations, clipboard, drag and drop, rename, delete, new items, undo

Acceptance criteria for PLAN.md §6.4. Unless a criterion says otherwise, tests run on temporary folders (and `hdiutil` images for volume-specific cases), use a private `NSPasteboard(name:)` and a fake Trash root, and check English and German with `-AppleLanguages (en)` / `(de)`. Cross-referenced IDs are listed at the end.

### OPS-001 · Copy items to the clipboard (P0)
- [x] ⌘C with 3 files selected writes exactly 3 `public.file-url` items plus one `de.macexplorer.MacExplorer.preferred-drop-effect` item with value `copy`; the files on disk are unchanged.
- [x] Items copied from search results, the Trash view and the navigation tree yield their real file URLs; with nothing (or only virtual items) selected, Edit ▸ Copy is disabled.
- [ ] Finder pastes the copied items (manual) and a `NSPasteboard.readObjects(forClasses: [NSURL.self])` consumer reads them.
- [x] Menu titles read "Copy “a.txt”" / "Copy 3 Items" in English and „„a.txt“ kopieren“ / „3 Objekte kopieren“ in German; the status bar and VoiceOver announce "3 items copied" / „3 Objekte kopiert“.
- [x] With the rename field focused, ⌘C copies the selected text, not files.
- [ ] Verified by: ExplorerModelTests/FileClipboardTests, ExplorerCommandsTests/ClipboardCommandHandlerTests, AppTests/CutCopyPasteE2ETests; manual: copy in MacExplorer, paste in Finder.

### OPS-002 · Cut items (mark for move) (P0)
- [x] ⌘X writes the file URLs plus the marker value `move`; no file moves until Paste.
- [x] Cut items render at alpha 0.5 in every layout, in other tabs and windows showing the folder, and in the navigation pane; their accessibility label contains "cut" / „ausgeschnitten“.
- [x] Cut is disabled for items on a read-only volume image.
- [x] Titles "Cut “a.txt”" / „„a.txt“ ausschneiden“ and the announcement "3 items cut" / „3 Objekte ausgeschnitten“ appear in the respective language.
- [x] Verified by: ExplorerModelTests/FileClipboardTests, ExplorerDesignTests/ItemIconViewTests, AppTests/CutCopyPasteE2ETests.

### OPS-003 · Cut-state lifecycle (P0)
- [x] After a successful cut-paste the pasteboard is empty and Paste is disabled.
- [x] Writing anything to the pasteboard from another process ends the ghosting within 1 s (timer) and immediately on app activation; a following ⌘V copies.
- [x] ⎋ in the item list with a pending cut (no rename, drag, infotip or search active) removes the ghosting and a following ⌘V copies; the pasteboard `changeCount` is unchanged by ⎋.
- [x] Deleting one cut item from outside removes only that item from the cut set; the polling timer is not running while no cut is pending.
- [x] After quitting and relaunching MacExplorer with a pending cut, ⌘V copies instead of moving.
- [x] Verified by: ExplorerModelTests/FileClipboardTests (injected clock and pasteboard), AppTests/CutCopyPasteE2ETests.

### OPS-004 · Paste (P0)
- [x] ⌘X on two files in A, then ⌘V in B moves them (same volume: inode unchanged); ⌘C then ⌘V copies them and a second ⌘V in C copies again.
- [x] ⌘V with a subfolder selected pastes into the open folder; "Paste Into Folder" on a folder item pastes into that folder; ⌘V with the tree focused pastes into the selected node.
- [x] ⌥⌘V after copying in Finder (simulated pasteboard without marker) moves the items; ⌘V of the same content copies.
- [x] Pasting a cut into its own folder changes nothing and shows no dialog; Paste is disabled in Home, This Mac, Network, Trash and search results and when the pasteboard holds only text.
- [x] Titles "Paste 2 Items" / „2 Objekte einsetzen“ and "Move Item Here" / „Objekt hierher bewegen“ (⌥ alternate) appear in the Edit menu.
- [x] Verified by: ExplorerCommandsTests/ClipboardCommandHandlerTests, AppTests/CutCopyPasteE2ETests.

### OPS-005 · Paste a copy into the same folder (P0)
- [x] Copy + Paste of `Report.docx` into its folder three times yields `Report - Copy.docx`, `Report - Copy (2).docx`, `Report - Copy (3).docx` without any conflict dialog.
- [x] In German the names are `Report - Kopie.docx`, `Report - Kopie (2).docx`; with `files.copyNaming = finder` they are `Report copy.docx`, `Report copy 2.docx` (German `Report Kopie.docx`).
- [x] On APFS the copy is a clone (allocated size of the volume does not grow by the file size).
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, AppTests/CutCopyPasteE2ETests.

### OPS-006 · Copy-name generation algorithm (P0)
- [x] `archive.tar.gz` → `archive.tar - Copy.gz`; `README` → `README - Copy`; `.gitignore` → `.gitignore - Copy`; folder `v1.2` → `v1.2 - Copy`; copy of `Report - Copy.docx` → `Report - Copy - Copy.docx`.
- [x] With `(2)` taken and `(3)` free, the next copy is ` - Copy (3)`; numbering always uses the lowest free n ≥ 2; keep-both and new-item names use ` (n)`; alias names append ` - Alias` after the full name, extension included: `Report.pdf` → `Report.pdf - Alias`, and with that name taken `Report.pdf - Alias (2)`.
- [x] A 250-byte base name produces a result of at most 255 UTF-8 bytes, cut on a grapheme boundary (tested with emoji and combining marks), suffix and extension intact.
- [x] On a case-insensitive volume an existing `report - copy.docx` makes the generator skip to ` - Copy (2)`; a concurrent creator of the same name causes a retry, never an overwrite.
- [x] Verified by: ExplorerCoreTests/NameGeneratorTests (en/de, both styles), ExplorerOperationsTests/FileOperationEngineTests.

### OPS-007 · Paste or drop file promises (P1)
- [x] A drop of `NSFilePromiseProvider` items (test source) produces real files in the target folder with the promised names; receiving begins inside the drag callback (no `NSInternalInconsistencyException`).
- [x] Paste with only file promises on the pasteboard receives nothing and reports "Nothing to paste" / „Nichts zum Einsetzen“; no staging folder is created and no job is submitted.
- [x] A promised name that already exists goes to the "Replace or Skip Files" dialog.
- [x] No staging folder remains after the job, also after a cancelled job.
- [ ] Verified by: ExplorerModelTests/DragPasteboardTests, ExplorerModelTests/FilePromiseTests, AppTests/DragDropE2ETests; manual: drag a Mail attachment and a Photos image into a folder.

### OPS-008 · Paste as New File (P2)
- [x] With a PNG image on the pasteboard, Edit ▸ Paste as New File creates `Pasted Image.png` (German `Eingefügtes Bild.png`), selects it and starts rename; a second use creates `Pasted Image (2).png`.
- [x] With plain text it creates `Pasted Text.txt` with the exact text; with a web URL it creates an internet shortcut (OPS-103).
- [x] The item is hidden when the pasteboard holds file URLs or nothing suitable; ⌘V never creates such files.
- [x] Verified by: ExplorerCommandsTests/ClipboardCommandHandlerTests.

### OPS-009 · Paste Alias (Windows "Paste shortcut") (P1)
- [x] ⌃⌘V after copying `Report.pdf` creates `Report.pdf - Alias` in the target that resolves to the original; with `files.copyNaming = finder` the name is `Report.pdf alias` (German `Report.pdf Alias`).
- [x] After a cut, ⌃⌘V creates the alias, the cut stays pending (items still ghosted) and a later ⌘V still moves.
- [x] With `files.aliasKind = symbolicLink` a symbolic link is created instead; ⌘Z removes the created alias to the Trash.
- [x] Verified by: ExplorerCommandsTests/ClipboardCommandHandlerTests, AppTests/CutCopyPasteE2ETests.

### OPS-010 · Clipboard interoperability with Finder and other apps (P0)
- [x] A pasteboard written by another writer that contains the MacExplorer marker type but a different `changeCount` is pasted as a copy.
- [ ] Manual: copy in MacExplorer → paste in Finder copies; copy in Finder → ⌘V in MacExplorer copies, ⌥⌘V moves; cut in MacExplorer → ⌘V in Finder copies.
- [x] The user guide contains the "Cut and paste with Finder" paragraph in English and German.
- [ ] Verified by: ExplorerModelTests/FileClipboardTests; manual: the three Finder round trips.

### OPS-011 · Selection after paste, drop and create (P1)
- [x] After pasting 3 items, exactly those 3 are selected in the originating tab and the first is scrolled into view; a second tab showing the same folder keeps its own selection.
- [x] After New Folder the new folder is selected and in rename mode.
- [x] After ⌘Z of Move to Trash, the restored items are selected in the tab that invoked undo.
- [x] A user click during a slow paste cancels the pending selection.
- [x] Verified by: ExplorerModelTests/SelectionModelTests, AppTests/CutCopyPasteE2ETests.

### OPS-012 · Pasteboard privacy compliance (P1)
- [x] With `EnablePasteboardPrivacyDeveloperPreview` enabled, opening menus, the command bar and context menus, and a pending cut for 10 s trigger no pasteboard access prompt.
- [x] Menu validation code paths call only `types`/`availableType(from:)`/`detect…` (asserted by a spy pasteboard in tests).
- [ ] Verified by: ExplorerModelTests/FileClipboardTests (spy), AppTests/CutCopyPasteE2ETests; manual: one session with the developer preview default on macOS 26.

### OPS-013 · Copy/cut from search results and virtual views (P1)
- [x] Copying `a.txt` from `X/` and `a.txt` from `Y/` (search results) into `Z/` shows one conflict dialog listing the source-vs-source collision.
- [x] A cut of 3 search results from 3 folders followed by ⌘V moves all 3 into the target and removes them from their folders.
- [x] On a case-insensitive destination `A.txt` and `a.txt` from a case-sensitive image collide with each other before any byte is written.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, AppTests/CutCopyPasteE2ETests.

### OPS-014 · Copy as Path (P0)
- [x] ⇧⌘C (Windows preset) and ⌥⌘C copy `"/tmp/x/My File.txt"` for one file and one quoted path per line (LF) in view order for several; no trailing slash for folders; symlinks are not resolved.
- [x] `files.copyAsPath.format` = plain / shellEscaped / fileURL produce `/tmp/x/My File.txt`, `'/tmp/x/My File.txt'` (with `it's` → `'it'\''s'`), `file:///tmp/x/My%20File.txt`; `files.copyAsPath.abbreviateHome` gives `~/…`.
- [x] The pasteboard holds only `.string` after the command; with the Finder preset only ⌥⌘C is bound.
- [x] German menu title „Als Pfad kopieren“; the announcement "Path copied" / „Pfad kopiert“ and "3 paths copied" / „3 Pfade kopiert“ appear.
- [x] Verified by: ExplorerModelTests/FileClipboardTests, ExplorerCommandsTests/ClipboardCommandHandlerTests, AppTests/CutCopyPasteE2ETests.

### OPS-016 · Copy name and other path variants (P2)
- [x] Copy Name, Copy Name without Extension, Copy Parent Folder Path and Copy Path Relative to Home write the expected strings for `/Users/u/Docs/a.b.txt` (`a.b.txt`, `a.b`, `/Users/u/Docs`, `~/Docs/a.b.txt`).
- [x] Outside the home folder Copy Path Relative to Home writes the absolute path; several items give one line each.
- [x] Verified by: ExplorerCommandsTests/ClipboardCommandHandlerTests.

### OPS-017 · Move To (P1)
- [x] Edit ▸ Move To lists recent destinations first, then Desktop, Documents, Downloads, Music, Pictures, Movies with localized names, then "Move to Folder…" / „In Ordner verschieben …“.
- [x] Choosing Documents moves the selection there with conflict handling and one undo step.
- [x] Move to Folder… opens a sheet with the message "Select the place where you want to move “a.txt”. Then click the Move button." (German du form) and a New Folder button; Cancel changes nothing.
- [x] No default shortcut is bound; the command can be assigned in Settings ▸ Keyboard and added to the command bar.
- [x] Verified by: ExplorerCommandsTests/MoveCopyToCommandsTests, ExplorerDialogsUITests/FolderPickerSheetTests.

### OPS-018 · Copy To (P1)
- [x] Edit ▸ Copy To copies the selection to the chosen destination; into the source folder it uses copy naming.
- [x] Copy to Folder… shows "Select the place where you want to copy “a.txt”. Then click the Copy button." / German du form and the prompt "Copy" / „Kopieren“.
- [x] A destination used by Copy To appears first in the Move To list (shared list).
- [x] Verified by: ExplorerCommandsTests/MoveCopyToCommandsTests, ExplorerDialogsUITests/FolderPickerSheetTests.

### OPS-019 · Recent destinations list (P2)
- [x] After 11 different destinations only the last 10 are listed, most recent first, without duplicates.
- [x] A destination folder renamed outside the app still appears (resolved by bookmark); a deleted one disappears from the menu.
- [x] Clear History… empties the list; the store round-trips through a temporary base directory and tolerates a corrupt file.
- [x] Verified by: ExplorerStoresTests/RecentDestinationsStoreTests.

### OPS-021 · Duplicate (P1)
- [x] ⌘D on `a.txt` creates `a - Copy.txt` in the same folder, selects it, and ⌘Z moves the copy to the Trash.
- [x] ⌘D on 3 items creates 3 copies with one undo step; Duplicate is disabled on a read-only volume image.
- [x] No binding maps ⌘D to delete in either preset.
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, ExplorerCoreTests/CommandCatalogTests.

### OPS-022 · Default drop effect (P0)
- [x] `DropPolicy` returns move for same-volume and copy for cross-volume drops (volumes compared by `volumeIdentifier`, including a firmlinked path pair on the boot volume).
- [x] Sources on a read-only image give copy; an app bundle dragged within its volume gives move; a Trash target gives Move to Trash.
- [x] A copy-only external source mask yields copy even on the same volume.
- [x] Verified by: ExplorerModelTests/DropPolicyTests, AppTests/DragDropE2ETests.

### OPS-023 · Modifier keys while dragging (P0)
- [x] ⌥ at drop time copies, ⌘ and ⇧ move, ⌥⌘ creates an alias — also cross-volume and also when the modifier was pressed only just before the drop.
- [x] For every modifier combination the caption computed in `draggingUpdated` equals the operation performed in `performDragOperation` (property test over all combinations).
- [x] The help page "Coming from Windows" explains ⌥ = copy in English and German.
- [x] Verified by: ExplorerModelTests/DropPolicyTests, AppTests/DragDropE2ETests.

### OPS-024 · Drop description label and cursor badges (P1)
- [x] Hovering a folder "Docs" on the same volume shows "Move to “Docs”" / „Nach „Docs“ verschieben“; holding ⌥ changes it to "Copy to “Docs”" / „Nach „Docs“ kopieren“ without moving the pointer.
- [x] Over an invalid target no label is shown; the label hides on exit, end and conclude.
- [x] `files.drag.showDropDescription = false` suppresses the label; `accessibility.dragLabelSize = large` enlarges it.
- [x] Verified by: ExplorerDesignTests/DropDescriptionPanelTests, AppTests/DragDropE2ETests.

### OPS-025 · Drop menu (secondary-button drag) (P1)
- [x] A secondary-button drag from the item list onto a folder shows Copy Here, Move Here, Create Alias Here, Cancel with the plain-drop default in bold; nothing happens before a choice.
- [x] Holding ⌃⌥ at the drop and the setting `keyboard.alwaysAskOnDrop` show the same menu; Extract Here appears only when an archive is dragged.
- [x] Cancel, ⎋ or a click outside leaves source and target unchanged.
- [x] German titles „Hierher kopieren“, „Hierher bewegen“, „Alias hier erstellen“, „Abbrechen“; the menu is reachable with arrow keys and VoiceOver.
- [x] Verified by: ExplorerDesignTests/DropMenuTests, AppTests/DragDropE2ETests.

### OPS-026 · Drop onto folders and items in the content area (P0)
- [x] In Details, dropping onto a folder row targets that folder, onto a file row or empty space targets the open folder; the same holds in every icon layout.
- [x] An alias to a folder and a symlink to a folder act as that folder; a package (not an app) acts as a file.
- [x] With `files.drag.springLoadedFolders` off (default) hovering a folder for 3 s does not navigate; with it on, the folder opens after the system delay and Space opens it immediately (own drags).
- [x] A drop onto a write-only folder shows the drop-box warning before copying.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests, AppTests/DragDropE2ETests.

- [ ] OPS-027 → see NAV-019
- [x] OPS-028 → see PANE-026
- [x] OPS-029 → see TAB-029

### OPS-030 · Drag onto another window / taskbar button (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Mission Control during a drag and drops onto the MacExplorer Dock icon (folders open in new tabs, files are revealed)".
- [ ] Verified by: manual: drop a folder and a file onto the Dock icon and check the new tabs.

### OPS-031 · Drop onto applications (P1)
- [x] Dropping a `.txt` onto TextEdit.app in the content area opens it in TextEdit; the caption reads "Open with TextEdit" / „Öffnen mit TextEdit“.
- [x] An app that cannot open the dragged type is not highlighted; with ⌥⌘ held the drop is accepted.
- [x] Dropping onto a shell script copies/moves into the open folder and never executes the script.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests, AppTests/DragDropE2ETests.

### OPS-032 · Drop onto archives (P2)
- [x] Dropping `b.txt` onto `a.zip` adds `b.txt` as a top-level entry (checked with `zipinfo`); an existing entry name raises the conflict dialog.
- [x] Dropping onto a `.7z` or `.tar` item is refused.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests, ExplorerModelTests/DropTargetsTests (droppingOntoAZipAddsTheFilesAsEntries, onlyZipArchivesAcceptDrops), ExplorerOperationsTests/ZipUpdateJobTests (addingKeepsTheStoredBytesOfUntouchedEntries, conflictsInsideTheArchiveAsk).

### OPS-033 · Drop onto Trash, volumes and special targets (P1)
- [x] Dropping onto the Trash node moves the items to the (fake) Trash and registers undo; with ⌥ held the permanent-delete confirmation appears.
- [x] Dropping onto a volume node of another image copies into its root.
- [x] A drag from MacExplorer that ends on the Dock Trash leaves the folder view consistent (items gone after refresh).
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneViewControllerTests, AppTests/DragDropE2ETests; manual: drag to the Dock Trash.

### OPS-034 · Drag from MacExplorer to other apps (P0)
- [x] The drag pasteboard contains one file URL per dragged item; the source mask outside the app includes copy, move, link, generic and delete.
- [ ] Manual: dragging a file into Mail attaches it, into Terminal inserts its escaped path, into Finder copies/moves it; MacExplorer never deletes the source itself.
- [ ] Verified by: ExplorerBrowserUITests/DropTargetControllerTests (dragSourcesOfferEveryOperationInsideAndTheSystemSetOutside, draggedItemsBecomeOneFileURLWriterEach); manual: the three target apps.

### OPS-035 · Drag into MacExplorer from other apps (P1)
- [x] A drop of file URLs from a test source copies across volumes and moves on the same volume.
- [x] A dropped web URL with `public.url-name` "Example" creates `Example.webloc` on APFS and `Example.url` on a FAT image.
- [x] Dropped plain text creates `Pasted Text.txt` / `Eingefügter Text.txt` with the exact text.
- [x] Verified by: ExplorerModelTests/DragPasteboardTests, AppTests/DragDropE2ETests.

### OPS-036 · Multi-item drag image with count badge (P1)
- [x] Dragging 5 items sets `draggingFormation = .pile` and provides one image component per item; a refused drop animates back.
- [x] Starting a drag never traps: every view above a dragged item answers `isFlipped` off the main thread (AppKit converts the dragging items' frames concurrently on worker threads); `make lint` (FLIPPED) keeps every `isFlipped` override nonisolated.
- [ ] Manual: the system count badge "5" appears; over a Details view inside MacExplorer the list formation is used.
- [ ] Verified by: ExplorerBrowserUITests/DropTargetControllerTests, ExplorerBrowserUITests/GridInteractionTests, ExplorerBrowserUITests/DragGeometryThreadingTests; manual: drag 5 items.

### OPS-037 · Autoscroll, drag threshold and cancel (P1)
- [x] A mouse-down plus 3 pt movement does not start a drag; 4 pt does.
- [x] Hovering 10 pt from the bottom edge of an icon layout during a drag scrolls it.
- [x] ⎋ during an own drag cancels it and returns a spring-loaded tab to its previous folder.
- [x] Verified by: ExplorerBrowserUITests/DropTargetControllerTests.theDragThresholdIsFourPoints, ExplorerBrowserUITests/GridInteractionTests.dragsAutoscrollNearTheEdges, AppTests/DragDropE2ETests.

### OPS-038 · Drags within the same folder (P1)
- [x] A plain drag onto the empty space of the items' own folder changes nothing and shows no badge.
- [x] ⌥-drag within the folder creates `a - Copy.txt`; ⌥⌘-drag creates `a.txt - Alias`.
- [x] Verified by: ExplorerModelTests/DropPolicyTests, AppTests/DragDropE2ETests.

### OPS-039 · Invalid drop targets (P0)
- [x] Dropping folder `A` onto `A` or `A/B` (also through a symlink to `A/B`) is refused with no highlight and no badge.
- [x] Drops onto a read-only image, This Mac root, Network, search results and Recents are refused.
- [x] A drop onto a folder without write permission is accepted and then leads to the Access Denied sheet with "Continue as Administrator".
- [x] Verified by: ExplorerModelTests/DropPolicyTests, AppTests/DragDropE2ETests.

### OPS-041 · File Operations window: compact view (P0)
- [x] A copy finishing in under 1 s never shows the window; a 2 GB file copied to an HFS+ image (no clone) shows it after 1 s with the header "Copying 1 item from “A” to “B”" / „1 Objekt wird von „A“ nach „B“ kopiert“ (plural variants for 3 items).
- [x] The row shows "Discovering items…" before totals, then "45% complete" / „45 % abgeschlossen“ (formatter output), a progress bar, Pause and Cancel; the source and destination names open new tabs.
- [x] Closing the window does not stop the job; Window ▸ File Operations shows it again; the window closes by itself when all rows have finished without summaries.
- [x] VoiceOver reads the row label and the progress value description; opening the window does not move keyboard focus out of the browser window.
- [x] Verified by: ExplorerDialogsUITests/FileOperationsWindowTests, ExplorerModelTests/FileOperationCenterTests, ExplorerDialogsUITests/FileOperationRowAcceptanceTests, ExplorerDialogsUITests/FileOperationsWindowAccessibilityTests.

### OPS-042 · File Operations window: More details (P1)
- [x] Expanding shows the speed graph with the x-axis in percent, "Speed: …/s", "Name: …", "Time remaining: About 2 minutes" style text and "Items remaining: 42 (3.20 GB)" (German „Verbleibende Objekte: 42 (3,20 GB)“).
- [x] "Calculating…" is shown for the first 2 s and during discovery.
- [x] The expanded state persists for new operations and after relaunch (`ui.fileOperations.showMoreDetails`).
- [x] Sizes follow `view.sizeUnits` (binary by default, decimal when switched).
- [x] Verified by: ExplorerDialogsUITests/FileOperationsWindowTests, ExplorerCoreTests/DurationPhraseTests.

### OPS-043 · Several concurrent operations (P0)
- [x] Two jobs started 0.5 s apart appear as two rows with independent Pause and Cancel.
- [x] A conflict sheet on job 1 does not pause job 2 (its bytes keep increasing).
- [x] With 20 rows the list scrolls and the window stays within 60 % of the screen height.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, ExplorerDialogsUITests/FileOperationsWindowTests.

### OPS-044 · Pause, resume and cancel (P0)
- [x] Pause stops byte progress within 0.5 s and shows "Paused – 45% complete" / „Angehalten – 45 % abgeschlossen“ with an orange bar; Resume continues and the final file equals the source (checksum).
- [x] Cancel after 3 of 5 files leaves exactly 3 complete files at the destination and no partial or temp file; for a move the 3 moved files stay moved.
- [x] ⎋ in the File Operations window cancels the focused copy without asking and asks before cancelling a move; Space toggles pause.
- [x] Undo after a cancelled copy removes only the 3 completed copies.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, ExplorerDialogsUITests/FileOperationsWindowTests.

### OPS-045 · Dock tile progress (P1)
- [x] While a job runs the Dock tile view shows a bar with the overall fraction (±1 %); paused → orange, waiting for a decision → red with badge "1".
- [x] The tile redraws at most twice per second (counted in the test).
- [x] With MacExplorer inactive, a new conflict calls `requestUserAttention(.informationalRequest)` once.
- [x] Verified by: ExplorerDialogsUITests/DockProgressViewTests.

### OPS-046 · Discovery and pre-flight checks (P0)
- [x] Copying 3 GB to a 1 GB image fails before any byte is written with the not-enough-space sheet; a same-volume APFS copy skips the check.
- [x] A 5 GB sparse file to a FAT32 image is reported as "File Too Large" in pre-flight.
- [x] Item and byte totals appear on the row while discovery is still running.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests (hdiutil images).

### OPS-047 · Parallelism and queueing (P2)
- [x] With `files.parallelJobsPerVolume = 2`, a third job to the same volume shows "Waiting…" / „Warten …“ until one finishes; jobs to another volume start at once.
- [x] [Start Now] admits the waiting job immediately.
- [x] Items of one job are processed in view order, depth-first (order recorded in the journal).
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests.

### OPS-048 · Network interruption handling (P1)
- [x] An injected `ENOTCONN` on an smbfs-typed test volume puts the row into "Waiting for network…" / „Warten auf Netzwerk …“ instead of an error.
- [x] Re-mounting the same share URL resumes the job; committed files are not copied twice.
- [x] After 60 s without reconnect the row offers Try Again and Cancel.
- [ ] Verified by: ExplorerOperationsTests/FileOperationEngineTests (fault-injecting file source); manual: unplug the network during a copy to an SMB share.

### OPS-049 · Sleep prevention and quit protection (P0)
- [x] While a job runs, `ProcessInfo` holds an activity with `.idleSystemSleepDisabled`; it is released when the last job ends.
- [x] ⌘Q with 2 running jobs shows "2 file operations are still in progress. If you quit now, they will be stopped." / German du form, Cancel as default; Cancel keeps the app running.
- [x] Quit Anyway ends the jobs with journal status `cancelled`; the next launch shows no recovery sheet.
- [x] Closing all browser windows keeps the jobs running.
- [x] Verified by: AppTests/QuitProtectionE2ETests.

### OPS-050 · Completion notifications and sounds (P2)
- [x] A job longer than 10 s finishing while the app is inactive posts one notification "Copied 3 items to “B”" / „3 Objekte nach „B“ kopiert“; its Show action opens B.
- [x] No notification is posted when the app is active, for jobs under 10 s, or with `general.notifications.operationsFinished` off.
- [x] Notification authorization is requested only when the first notification would be posted.
- [x] Verified by: ExplorerModelTests/FileOperationCenterTests (fake notification presenter).

### OPS-051 · Progress visible to other apps (P2)
- [x] During a copy a `Progress` subscriber for the destination URL receives a published progress with `fileOperationKind == .copying`; it is unpublished at the end.
- [x] Cancelling that `Progress` cancels the MacExplorer job.
- [ ] Verified by: ExplorerOperationsTests/FileOperationEngineTests; manual: Finder shows the progress bar on the arriving item.

### OPS-052 · Dialog theming (P1)
- [x] Snapshots of the File Operations window, conflict, error and delete sheets exist in light and dark, en and de, with no hard-coded colours (lint).
- [x] With Increase contrast and Reduce transparency on, all texts meet 4.5:1 contrast (snapshot audit).
- [x] Verified by: make snapshots (visual review), ExplorerDialogsUITests/FileOperationsWindowTests.

### OPS-053 · Move and copy mechanics (P0)
- [x] A same-volume move keeps the inode and never overwrites an existing name (EEXIST → conflict).
- [x] A cross-volume move of a folder where one file is skipped keeps the source folder with that file; all other sources are deleted only after their batch was flushed.
- [x] Copies on APFS are clones; on HFS+ and FAT images the data matches the source (checksum) and directory mtimes equal the source's.
- [x] The copy-engine matrix (APFS, case-sensitive APFS, HFS+, exFAT, FAT32) passes for copy, move, replace and merge.
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-054 · Metadata preservation (P0)
- [x] A non-clone copy keeps the source's creation and modification dates; with `files.copiesGetNewCreationDate` the creation date is the copy time.
- [x] Tags, Finder comment, quarantine, POSIX mode and ACL are copied; a locked source yields a locked copy.
- [x] With `files.avoidAppleDoubleFiles` on, copying a tagged file to a FAT image first asks "Are you sure you want to copy this file without its properties?" and creates no `._` file after confirming.
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-055 · Encryption loss warning (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative "FileVault / encrypted APFS volumes and encrypted disk images".
- [ ] Verified by: manual: review the docs/FEATURES.md entry (en/de user guide mention).

### OPS-056 · Links, packages, hard links, sparse and special files (P1)
- [x] A symlink is copied as a symlink with the same target string; an alias file is copied byte-identical.
- [x] A 1 GB sparse file keeps an allocated size below 10 MB after copying to APFS.
- [x] A FIFO in the source is skipped with "“fifo” is a special file and can't be copied." / German text, listed in the summary.
- [x] Two hard links to one file become two independent files.
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-057 · Long path and long name handling (P1)
- [x] A tree with a total path of 3 000 bytes is copied, moved and permanently deleted without error.
- [x] A 255-byte UTF-8 name copies to APFS; a name of 200 UTF-16 units but 300 UTF-8 bytes from HFS+ to APFS raises "Destination Path Too Long".
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-058 · Cloud placeholder (dataless) files (P1)
- [x] Copying a dataless test item (fake cloud source) shows the "Downloading from iCloud Drive…" phase before copying and the copy is complete.
- [x] A move within the same provider root is a rename (inode unchanged).
- [x] Moving an item out of iCloud Drive shows the MAC-G041 warning before any file is touched.
- [ ] Verified by: ExplorerOperationsTests/CloudOperationTests; manual: copy an online-only iCloud Drive file to Desktop.

### OPS-G005 · Temp-then-rename publishing (P0)
- [x] Killing the process (SIGKILL) at 50 % of a large file copy leaves no file under the final name, only a journaled temp.
- [x] During the copy `ls` of the destination shows only the hidden temp; MacExplorer views show a dimmed synthetic row with the final name and a progress ring.
- [x] Cancel removes the temp; no file with the final name exists afterwards.
- [x] A copy into a File Provider test domain writes its temp outside the synced folder (item replacement directory).
- [x] Verified by: ExplorerOperationsTests/CrashSafetyTests (subprocess kill), ExplorerModelTests/FolderContentsTests.

### OPS-G006 · Rename capabilities per volume (FAT32 swap trap) (P0)
- [x] The capability cache reports swap+exclusive on APFS, exclusive only on HFS+, neither on exFAT and FAT32 images.
- [x] Publishing on exFAT and FAT32 uses the placeholder method and never overwrites a file created concurrently under the final name.
- [x] A regression test fails if `RENAME_SWAP` is attempted on an msdos volume.
- [x] Verified by: ExplorerOperationsTests/VolumeCapabilitiesTests, ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-G007 · Replace without data loss on every file system (P0)
- [x] After "Replace", the destination holds the new content and the old file is in the (fake) Trash; ⌘Z restores the old file.
- [x] Killing the process at each step of the APFS swap method and of the backup method (FAT32) always leaves either the original or the complete new file reachable, and recovery restores a consistent state: only the original or the complete new file exists under the final name, no temp or backup file (OPS-G011 names) remains, and the operation's journal is removed.
- [x] Verified by: ExplorerOperationsTests/CrashSafetyTests, ExplorerOperationsTests/UndoExecutorTests.

### OPS-G008 · Durability barriers (P0)
- [x] For a cross-volume move of 1 000 files the source of an item is deleted only after a `batchDurable` record that covers it (journal order check).
- [x] A copy to a removable image issues `F_FULLFSYNC` before the row reports done ("Finishing…" shown meanwhile); a copy to internal APFS does not.
- [x] A move of 10 000 small files into one folder creates at most 45 batch barriers (counted through the injectable flush primitive).
- [x] Verified by: ExplorerOperationsTests/DurabilityTests.

### OPS-G009 · Operation journal (P0)
- [x] Every job kind writes a header and the item records defined in §6.4 in JSON Lines; a cleanly finished job leaves no journal file.
- [x] A journal of an interrupted job survives relaunch and is deleted after recovery resolves it; journals older than 30 days are offered for deletion.
- [x] On a FAT image the journal identifies items by relative path, size and mtime.
- [x] Verified by: ExplorerOperationsTests/OperationJournalTests.

### OPS-G010 · Recovery at relaunch (P0)
- [x] After a kill during a cross-volume move, the next launch shows one "Interrupted Operations" / „Unterbrochene Vorgänge“ sheet with the counts "80 moved, 40 still in “Downloads”".
- [x] Finish Move deletes only sources whose size and mtime still match; Undo Move deletes only matching copies; Decide Later keeps the journal.
- [x] Journaled temps and 0-byte placeholders are removed silently; files that match the temp pattern but are not in any journal are never deleted.
- [x] A journal whose volume is not mounted is processed when the volume mounts.
- [x] Verified by: ExplorerOperationsTests/OperationRecoveryTests, ExplorerDialogsUITests/RecoverySheetTests, AppTests/RecoveryE2ETests.

### OPS-G011 · Temp and backup naming and hygiene (P1)
- [x] Temp names match `^\.mx-[A-Z2-7]{8}-[A-Z2-7]{6}\.(tmp|bak)$`, are 23 bytes, carry `UF_HIDDEN` and are valid on FAT, exFAT and SMB.
- [x] With hidden items shown, active temps are not listed; a foreign matching file is shown dimmed with the tooltip "Temporary file of a MacExplorer operation" / German text.
- [x] A temp alive for more than 60 s has the Time Machine exclusion xattr.
- [x] Verified by: ExplorerOperationsTests/OperationJournalTests, ExplorerModelTests/FolderContentsTests.

### OPS-G012 · Resume interrupted copies (P2)
- [ ] The [Resume Copy] button of the recovery sheet (OPS-G010) after a kill copies only the items not committed and restarts the incomplete file; the result equals the source tree (checksums). A File-menu Resume Copy command is verified only once `file.resumeCopy` exists in Appendix A.
- [ ] The partial destination folder carries the `de.macexplorer.MacExplorer.partial-copy` xattr and the badge "Partial copy" / „Unvollständige Kopie“ until the resume finishes.
- [ ] A cancelled copy row offers Resume while it is shown.
- [ ] Verified by: ExplorerOperationsTests/OperationRecoveryTests; manual: Finder partial copy shows "Partial copy (Finder)".

### OPS-G013 · Finder busy and in-progress markers (P2)
- [x] Fixture files with type `'bzy '`, the magic creation date, or the extended busy flag are reported busy by `ItemAttributes`; a normal file is not.
- [x] While MacExplorer fills a destination folder, that folder has `kExtendedFlagObjectIsBusy` set; it is cleared at the end and by recovery.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests, ExplorerOperationsTests/FileOperationEngineTests.

### OPS-G014 · Detect a source that changed while being copied (P1)
- [x] A source appended to during the copy (test writer thread) is detected as changed; so is a source replaced by an atomic save (inode change).
- [x] In a cross-volume move a changed source is never deleted.
- [x] A clone copy performs no change check.
- [x] Verified by: ExplorerOperationsTests/SourceChangeTests.

### OPS-G015 · "File Changed While Copying" dialog and policy (P1)
- [x] The first detection retries silently; the second shows "File Changed While Copying" / „Datei während des Kopierens geändert“ with Try Again (default), Skip and Keep Copy.
- [x] Keep Copy publishes the copy and the summary marks it "may be incomplete"; for a move the source remains.
- [x] ⎋ and ⌘. cancel the job; "Do this for all current items" / „Für alle aktuellen Objekte wiederholen“ applies the choice to later detections.
- [x] Verified by: ExplorerDialogsUITests/ErrorDialogsTests, ExplorerOperationsTests/SourceChangeTests.

### OPS-G016 · Busy items: downloads and files being written (P1)
- [x] Selecting a `.crdownload`, a `.download` package, a `.part` with its 0-byte sibling, or a file with a published `NSProgress` shows the sheet "1 item is still being downloaded or written." / German text before copying.
- [x] Wait and Copy starts only after the progress is unpublished and size/mtime are stable for 2 s; Skip These copies the rest.
- [x] The sheet lists at most 5 names plus "and N more".
- [x] Verified by: ExplorerOperationsTests/BusyItemDetectorTests.

### OPS-G017 · Consistency warnings for open databases and libraries (P2)
- [x] Copying `x.sqlite` alone while a non-empty `x.sqlite-wal` exists shows the WAL warning; Include Them adds the siblings.
- [x] Copying a package opened by a test process shows the "is open in" warning naming that process.
- [x] Verified by: ExplorerOperationsTests/BusyItemDetectorTests.

### OPS-G018 · Raise the soft descriptor limit at launch (P0)
- [x] Launched through LaunchServices, the app logs an initial soft limit of 256 and a final limit of min(10240, hard, kern.maxfilesperproc).
- [x] With `-MXTestForceNOFILE 256` the soft limit stays 256 and the app works (see OPS-G022).
- [x] `make lint` fails on `select(`, `FD_SET` and `open(` without `O_CLOEXEC` in production code; child processes inherit no MacExplorer descriptors (checked with `lsof` of a spawned `sleep`).
- [x] Verified by: AppTests/DescriptorLimitE2ETests, make lint.

### OPS-G019 · Central descriptor budget (P0)
- [x] At L = 256 the pools are sized 16 (watchers), 64 (copy), 8 (previews), 8 (archives); at L = 10240 they are 1024, 4096, 512, 512; the reserve of 64 + 10 % of L is never handed out.
- [x] 1 000 `acquire` calls on a pool of 16 never hold more than 16 tokens and complete in FIFO order; a token released in `deinit` frees its slot.
- [x] A request on an exhausted pool fails after 2 s with EMFILE semantics.
- [x] No FSEvents stream with WatchRoot is created per open location (only per volume).
- [x] Verified by: ExplorerCoreTests/DescriptorBudgetTests, ExplorerFileSystemTests/DirectoryWatcherTests, ExplorerSearchTests/FileEventStreamTests.

### OPS-G020 · Bounded descriptors in the copy engine (P1)
- [x] Copying a 400-level-deep tree never holds more than 35 descriptors in the job (sampled with `proc_pidinfo`).
- [x] Renaming a directory of the tree from outside during the copy is detected by the identity check and reported as Item Not Found.
- [x] With the copy pool exhausted, a new job shows "Waiting…" and starts when descriptors free up.
- [x] Verified by: ExplorerOperationsTests/DescriptorUsageTests.

### OPS-G021 · EMFILE and ENFILE handling (P0)
- [x] An injected `EMFILE` that clears within 800 ms is retried without any dialog; a persistent one shows "MacExplorer has too many files open." / „MacExplorer hat zu viele Dateien geöffnet.“ with Try Again, Skip, Cancel.
- [x] More details shows "Error 24 (EMFILE): Too many open files"; `ENFILE` shows the "Your Mac has too many files open." text in both languages.
- [x] Each EMFILE writes one error-level log entry with pool usage.
- [x] Verified by: ExplorerOperationsTests/DescriptorUsageTests, ExplorerDialogsUITests/ErrorDialogsTests.

### OPS-G022 · Descriptor stress test (P0)
- [ ] The scenario of §6.4 OPS-G022 passes at the forced 256 limit and at the raised limit: no EMFILE/ENFILE, 12 000 items verified by checksum (the 10 000 small files go to the APFS image and the 400-level tree to the FAT32 image, decision D-80), descriptor count ≤ limit − 10 % at every 100 ms sample.
- [ ] Background tabs show the 5 external renames within 2 s of activation; both images eject afterwards.
- [ ] Verified by: AppTests/DescriptorStressE2ETests.

### OPS-059 · "Replace or Skip Files" dialog (P0)
- [x] Copying 3 files of which 2 collide shows one sheet titled "Replace or Skip Files" / „Dateien ersetzen oder überspringen“ with "The destination has 2 files with the same names" and the plural choice texts; with one collision the singular texts and "Compare info for both files" appear.
- [x] ⌘R replaces both, ⌘S skips both (the non-colliding file is copied in both cases), ⌘L opens the detailed dialog; ↩ does nothing; ⎋ stops the job and keeps the items already copied.
- [x] While the sheet is open, a second job keeps running and the first job's non-conflicting items continue.
- [x] VoiceOver reads the title and the instruction when the sheet appears; each choice is a button whose help names the file, size and date.
- [x] Verified by: ExplorerDialogsUITests/ConflictDialogsTests, ExplorerOperationsTests/ConflictResolverTests, ExplorerOperationsTests/FileOperationEngineTests, AppTests/CutCopyPasteE2ETests.

### OPS-060 · "File Conflicts" detailed dialog (P0)
- [x] With 3 conflicts: checking only the source box replaces, only the destination box keeps the existing file, both boxes give `name (2).ext`, neither skips (verified on disk after Continue).
- [x] The newer date and the larger size are bold, and the check-box accessibility labels contain "newer"/"larger" / „neuer“/„größer“; the header check boxes show the mixed state when partially checked.
- [x] "Skip 2 files with the same date and size" skips pairs whose size is equal and whose mtimes differ by ≤ 1 s (≤ 2 s on FAT).
- [x] With 10 000 conflicts the sheet opens in under 1 s and scrolling requests thumbnails only for visible rows.
- [x] Double-clicking a thumbnail opens the file; Space toggles the focused check box; ↩ = Continue, ⎋ = Cancel.
- [x] Verified by: ExplorerDialogsUITests/ConflictDialogsTests, ExplorerDialogsUITests/FileConflictsDialogTests.

### OPS-061 · Keep both naming (P0)
- [x] Keep both for `photo.jpg` when `photo (2).jpg` exists yields `photo (3).jpg`; the existing file is byte-identical afterwards.
- [x] With `files.copyNaming = finder` the incoming file becomes `photo 2.jpg`.
- [x] A moved item arrives under the keep-both name and is gone from the source.
- [x] Verified by: ExplorerCoreTests/NameGeneratorTests, ExplorerOperationsTests/ConflictResolverTests.

### OPS-062 · Folder merge and "Confirm Folder Replace" (P0)
- [x] Copying folder `P` (a.txt, b.txt) onto an existing `P` (b.txt, c.txt) yields `P` with a.txt, b.txt (per conflict choice) and c.txt; c.txt is never deleted.
- [x] With `view.hideFolderMergeConflicts` on no folder prompt appears; off shows "Confirm Folder Replace" / „Ersetzen des Ordners bestätigen“ with Yes, Skip, Cancel and "Do this for all current items".
- [x] A package onto a package of the same name is handled as a file conflict (never merged).
- [x] Verified by: ExplorerOperationsTests/ConflictResolverTests, ExplorerDialogsUITests/ConflictDialogsTests.

### OPS-063 · File/folder type collision (P1)
- [x] Copying file `X` onto folder `X` offers only Skip, Keep Both and Cancel; Keep Both creates `X (2)`.
- [x] Choosing Replace in the detailed dialog moves the replaced folder to the Trash.
- [x] Renaming a folder to the name of a sibling file shows "There is already a file with the same name as the folder name you specified. Specify a different name." / German text.
- [x] Verified by: ExplorerOperationsTests/ConflictResolverTests.

### OPS-064 · Same source and destination; destination inside source (P0)
- [x] Copying `A` into `A/B` shows "The destination folder is a subfolder of the source folder." / „Der Zielordner ist ein Unterordner des Quellordners.“ with Skip and Cancel; nothing is written.
- [x] Moving an item into its current folder changes nothing and shows nothing.
- [x] Copying a file onto itself through a symlinked folder shows "The source and destination file names are the same."
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests.

### OPS-065 · Error dialog framework (P0)
- [x] An injected error on item 2 of 5 pauses only that job and shows a sheet with the item's icon, name, type, size and date, Try Again (default, ⌘T), Skip (⌘S), Cancel (⎋).
- [x] With "Do this for all current items" checked, Skip is applied to later errors of the same class without another sheet.
- [x] More details shows domain, code, POSIX name and full path; skipped items appear in the end summary.
- [x] Every error message names the item; German texts use the du form.
- [x] Verified by: ExplorerDialogsUITests/ErrorDialogsTests, ExplorerOperationsTests/ErrorClassifierTests.

### OPS-066 · Access denied and administrator elevation (P1)
- [x] Copying into a folder with mode 0555 owned by another user shows "Destination Folder Access Denied" / „Zugriff auf den Zielordner verweigert“ with Continue as Administrator / „Mit Administratorrechten fortfahren“, Skip, Cancel.
- [x] A path under `/System` shows the "protected by macOS" message without a Continue button.
- [x] Continue as Administrator never runs without an explicit click and system authentication; the elevated item is not registered for undo.
- [ ] Manual: as an administrator, the copy into a root-owned folder succeeds after Continue as Administrator and the system authentication prompt; declining the prompt skips the item (D-55, no helper).
- [ ] Verified by: ExplorerOperationsTests/PrivilegedExecutorTests (fake executor), ExplorerDialogsUITests/ErrorDialogsTests; manual: administrator copy into a root-owned folder.

### OPS-067 · File in use (P2)
- [x] An injected `EBUSY` for a file held open by a test process shows "File In Use" / „Datei wird verwendet“ naming that process.
- [x] The permanent-delete confirmation for a file held open by a test process adds "“a.txt” is open in <process>."
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests.

### OPS-068 · Path or name too long (P1)
- [x] Copying a 300-UTF-8-byte name from HFS+ to APFS shows "Destination Path Too Long" / „Zielpfad zu lang“ with Rename…, Try Again, Skip, Cancel.
- [x] Rename… accepts a shorter name (live byte counter) and the job continues with it.
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests, ExplorerDialogsUITests/ErrorDialogsTests.

### OPS-069 · Destination full; file too large for the file system (P0)
- [x] Copying to a full image mid-copy (`ENOSPC`) shows "There is not enough space on “IMG”. … is needed to copy these items." with the size in the current size units; Try Again after freeing space continues.
- [x] A 5 GB file to FAT32 shows "File Too Large" / „Datei zu groß“ with Skip and Cancel.
- [ ] The Open Storage Settings button opens System Settings ▸ General ▸ Storage (manual on macOS 26).
- [ ] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests; manual: the Storage button.

### OPS-070 · Source item missing (P0)
- [x] Cutting a file, deleting it from outside and pasting shows "Item Not Found" / „Objekt nicht gefunden“ naming the former folder; Skip continues with the other items.
- [x] The German text uses „Objekt“ and the du form.
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests, AppTests/CutCopyPasteE2ETests.

### OPS-071 · Read-only or write-protected destination (P1)
- [x] An `EROFS` destination shows "The volume “IMG” is read-only." / „Das Volume „IMG“ ist schreibgeschützt.“
- [x] For a volume of type ntfs the informative text "macOS can read NTFS volumes but can't write to them." is added.
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests.

### OPS-072 · Privacy (TCC) denials (P0)
- [x] An injected `EPERM` under a protected root maps to "MacExplorer doesn't have permission to access “Documents”." / „MacExplorer hat keine Berechtigung, auf „Dokumente“ zuzugreifen.“ with Open Privacy Settings, Skip, Cancel.
- [ ] The button opens the Privacy & Security pane (manual on macOS 26); the app performs no access attempt that bypasses TCC.
- [ ] Verified by: ExplorerOperationsTests/ErrorClassifierTests; manual: deny Documents access and copy into it.

### OPS-073 · Names invalid on the destination file system (P1)
- [x] Copying `a?b.txt`, `CON.txt` and `name.` to an exFAT image with `files.windowsInvalidCharacters = ask` shows one sheet listing all three; Rename Automatically writes `a_b.txt`, `CON_.txt` and `name`.
- [x] `replace` renames without asking; `keep` copies unchanged; APFS destinations are not checked unless `files.windowsNameRulesEverywhere` is on.
- [x] Verified by: ExplorerCoreTests/NameValidatorTests, ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-074 · Unexpected errors (P0)
- [x] An injected unmapped error (`ENOTSUP` on write) shows "An unexpected error is keeping you from copying the file. …" and "Error 45 (ENOTSUP): Operation not supported" in English, and the German du-form text.
- [x] Media, network, descriptor and cloud errors never produce this dialog (classifier table test).
- [x] Verified by: ExplorerDialogsUITests/ErrorDialogsTests, ExplorerOperationsTests/ErrorClassifierTests.

### OPS-G029 · Classification of read, write and device errors (P0)
- [x] Every row of the classification table maps errno + phase + volume state to the specified class (table-driven unit test).
- [x] `EINTR` is retried without a dialog; `EBADF` with the volume gone maps to deviceGone, otherwise to internal.
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests.

### OPS-G030 · "Can't read from the source file or disk" (P0)
- [x] An injected `EIO` on data read, after the automatic retry, shows "“a.bin” can't be read from “IMG”." / „„a.bin“ kann nicht von „IMG“ gelesen werden.“ and the First Aid hint with Disk Utility's localized name („Festplattendienstprogramm“ in German).
- [x] More details shows "Error 5 (EIO): Input/output error", the byte offset and the attempts; Open Disk Utility leaves the job paused.
- [x] Verified by: ExplorerDialogsUITests/ErrorDialogsTests, ExplorerOperationsTests/MediaErrorTests.

### OPS-G031 · "The file or directory is corrupted and unreadable" (P1)
- [x] An injected `EIO` on `readdir` shows "The file or directory is corrupted and unreadable." / „Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.“
- [x] Skipping a corrupt folder skips its subtree and the summary lists "<folder> – contents not copied".
- [x] Verified by: ExplorerOperationsTests/MediaErrorTests.

### OPS-G032 · Device removed or not ready during an operation (P0)
- [x] Detaching the destination image during a copy shows "“IMG” was disconnected." / „„IMG“ wurde getrennt.“ with Keep Resumable Copy and Stop; the row reads "Waiting for “IMG”…".
- [x] Re-attaching the same image resumes the job; committed files are not copied again and the result matches the source.
- [x] Stop keeps the partial copy and ends the journal with status `stopped`.
- [x] Verified by: ExplorerOperationsTests/MediaErrorTests (hdiutil detach/attach), AppTests/RecoveryE2ETests.

### OPS-G033 · Smaller-block retries, rescue copy, escalation (P1)
- [x] After an injected read failure the first automatic retry uses a 64 KiB block size and Try Again uses 4 KiB (asserted on the copyfile state).
- [x] Copy Readable Parts produces "a (damaged).bin" with zero-filled bad ranges and the `damaged-ranges` xattr.
- [x] Three consecutive unreadable items on one device show "Several items on “IMG” can't be read. The disk might be failing." with Skip All Unreadable Items, Stop, Open Disk Utility.
- [x] Verified by: ExplorerOperationsTests/MediaErrorTests.

### OPS-G034 · End-of-operation summary of skipped and failed items (P1)
- [x] A job with 2 skipped items keeps its row with "2 items couldn't be copied" / „2 Objekte konnten nicht kopiert werden“ and a table Name · Folder · Reason.
- [x] Copy List puts the rows as text on the pasteboard; Save Report… writes a CSV with paths, reasons, errno and the operation id.
- [x] After a crash the summary is rebuilt from the journal.
- [x] Verified by: ExplorerDialogsUITests/FileOperationsWindowTests, ExplorerOperationsTests/OperationJournalTests.

### OPS-G023 · Cloud provider detection for operations (P1)
- [x] URLs under `~/Library/Mobile Documents/com~apple~CloudDocs` resolve to "iCloud Drive" and under `~/Library/CloudStorage/OneDrive-Personal` to "OneDrive" (fixture paths with injected resource values).
- [x] Provider messages name the provider in English and German.
- [x] Verified by: ExplorerSystemTests/CloudStatusServiceTests.

### OPS-G024 · Offline writes are "waiting to upload", not errors (P1)
- [x] A copy into a fake cloud domain that reports "not uploaded" finishes successfully and the row reads "Copied – waiting to upload to iCloud Drive" / „Kopiert – wartet auf Upload zu iCloud Drive“ in a neutral style.
- [x] With sync paused the row reads "Copied – sync is paused for iCloud Drive".
- [x] No red error appears when the network is unreachable during such a copy.
- [x] Verified by: ExplorerModelTests/FileOperationCenterTests.

### OPS-G025 · Post-copy upload monitoring and deferred errors (P1)
- [x] The monitor polls every 5 s backing off to 60 s and stops after upload, after 30 minutes or at quit (fake clock).
- [x] An injected quota upload error turns the row orange with "1 item couldn't be uploaded" and posts a notification with Manage Storage… while the app is inactive.
- [x] Verified by: ExplorerSystemTests/CloudUploadMonitorTests.

### OPS-G026 · Provider error catalogue (P1)
- [x] Each row of the provider table maps its error code to the specified message and buttons in English and German (table-driven test).
- [x] A bare `EIO` on a ubiquitous item is reclassified from `ubiquitousItemDownloadingErrorKey`/`…UploadingErrorKey` when present.
- [x] Server-unreachable on write never produces a dialog.
- [x] Verified by: ExplorerOperationsTests/ErrorClassifierTests.

### OPS-G027 · Names, sizes and items that providers reject or exclude (P2)
- [x] Copying `a:b.txt`, `desktop.ini` and `~$x.docx` into a OneDrive fixture domain lists all three with reasons in "OneDrive can't sync some of these items".
- [x] Items flagged excluded from sync produce no error and the summary line "1 item won't be synced by OneDrive".
- [x] Verified by: ExplorerCoreTests/NameValidatorTests, ExplorerOperationsTests/CloudOperationTests.

### OPS-G028 · Provider-side renames and conflict copies (P2)
- [x] A rename of a just-copied item by the (fake) provider within 60 s updates the selection, the undo record and the summary text "iCloud Drive renamed “Report.pdf” to “Report 2.pdf” …".
- [x] A rename after 60 s is not tracked.
- [x] Verified by: ExplorerModelTests/FileOperationCenterTests.

### OPS-075 · Move to Trash (P0)
- [ ] ⌘⌫ and ⌦ move the selection to the (fake) Trash without a dialog (`files.confirmTrash` off); the ledger records original and resulting URLs; ⌘Z restores them.
- [ ] After deleting items 3–4 of 6, item 5 (the former next item) is selected; deleting the last item selects the previous one.
- [ ] Menu titles "Move 2 Items to Trash" / „2 Objekte in den Papierkorb legen“; ⌫ alone navigates back and never deletes; ⌘D never deletes.
- [ ] On a volume with `files.trash.removeImmediately = true` the permanent-delete confirmation appears instead.
- [ ] Inside the Trash, ⌘⌫ opens the permanent-delete confirmation (Windows preset).
- [ ] Verified by: ExplorerOperationsTests/TrashOperationTests, AppTests/RenameDeleteE2ETests.commandDeleteMovesToTheTrashAndUndoRestores.

### OPS-076 · Delete Permanently (P0)
- [x] ⌥⌘⌫ and ⇧⌦ always show "Are you sure you want to permanently delete “a.txt”?" / „Möchtest du „a.txt“ wirklich endgültig löschen?“ with "You can't undo this action.", Delete (destructive) and Cancel (default), regardless of `files.confirmTrash`.
- [x] For 3 items the plural text appears; ↩ cancels; Delete removes a 3 000-byte-deep tree completely.
- [x] The undo stack is unchanged afterwards (the previous undo title is still offered).
- [x] Verified by: ExplorerOperationsTests/TrashOperationTests, AppTests/RenameDeleteE2ETests.deletePermanentlyAsksAndRemovesTheItem.

### OPS-077 · "Display delete confirmation dialog" setting (P1)
- [x] With `files.confirmTrash` on, ⌘⌫ asks "Are you sure you want to move “a.txt” to the Trash?" / „Möchtest du „a.txt“ wirklich in den Papierkorb legen?“; Cancel keeps the item.
- [x] File ▸ Show Delete Confirmation toggles the same key (checkmark state follows the setting) and the Settings row reflects it.
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests.

### OPS-078 · Items that can't be moved to the Trash (P0)
- [x] When the (fake) trash reports unsupported, the sheet "“a.txt” can't be moved to the Trash. Do you want to delete it immediately?" appears with Delete, Skip, Cancel (default) and "Do this for all current items".
- [x] Delete removes the item permanently and registers no undo; Cancel leaves everything in place.
- [x] Verified by: ExplorerOperationsTests/TrashOperationTests.

### OPS-080 · Delete progress and discovery (P1)
- [x] Trashing 5 000 items shows a row only if it runs longer than 1 s; permanent deletion of a large tree shows "Discovering items…" then "Deleting N items".
- [x] Cancelling a permanent delete leaves the remaining items intact; cancelling a trash job keeps trashed items undoable.
- [x] Verified by: ExplorerOperationsTests/TrashOperationTests.

### OPS-081 · Deleting locked, protected or hidden items (P1)
- [x] Trashing a locked file asks "“a.txt” is locked. Do you want to move it to the Trash anyway?" / „„a.txt“ ist geschützt. …“; Continue trashes it, Stop keeps it locked in place.
- [x] Deleting a folder with dot files removes the dot files too.
- [x] A `schg` item cannot be unlocked and leads to the administrator path or the "protected by macOS" message.
- [x] Verified by: ExplorerOperationsTests/TrashOperationTests.

### OPS-082 · Delete feedback sound (P2)
- [x] Trashing 3 items plays the move-to-trash sound once when `general.sounds.trash` and the system UI sound setting are on; no sound when either is off (injected sound player).
- [x] A missing sound file produces silence and no error.
- [x] Verified by: ExplorerModelTests/FileOperationCenterTests.

### OPS-083 · Start rename (P0)
- [x] F2 opens the inline editor on the focused item in Details, every icon layout, Tiles, Content, List and the navigation tree; File ▸ Rename, the context menu and the command bar do the same.
- [x] A second click on the name of an already selected item after the double-click interval starts rename; a drag does not; `accessibility.renameByClickingName` off disables it.
- [x] With `keyboard.returnKeyRenames` off ↩ opens, with it on ↩ renames; F2 while editing does nothing.
- [x] Rename is disabled in search-results rows of read-only volumes and in Network/This Mac roots; the menu shows "fn F2" while the fn state is off.
- [x] Verified by: ExplorerBrowserUITests/InlineRenameControllerTests, AppTests/RenameDeleteE2ETests.f2RenamesTheFocusedItem.

### OPS-084 · Initial text selection (P0)
- [x] `Report.final.docx` selects "Report.final"; with extensions hidden the whole visible name is selected; folder `v1.2` selects all; `.env` selects all.
- [x] A name with emoji before the extension selects exactly the base (UTF-16 range check).
- [x] Verified by: ExplorerBrowserUITests/InlineRenameControllerTests.

### OPS-085 · Commit, cancel, Tab to next item (P0)
- [x] ↩ and clicking elsewhere commit; ⎋ and ⌘. restore the old name; an empty or whitespace-only name reverts silently.
- [x] ⇥ commits and opens the editor on the next item in view order, ⇧⇥ on the previous; at the last item ⇥ only commits.
- [x] ⌥↩ and ⌃⇥ insert nothing; ⌘Z inside the editor undoes typing without touching the file undo history.
- [x] Verified by: ExplorerBrowserUITests/InlineRenameControllerTests, AppTests/RenameDeleteE2ETests.escapeCancelsTheRename.

### OPS-086 · Invalid characters (P0)
- [x] On APFS typing `:` is rejected with a beep and the popover "A file name can't contain a colon (:)." / „Ein Dateiname darf keinen Doppelpunkt (:) enthalten.“; typing `/` is accepted and stored on disk as `:`.
- [x] On an exFAT image typing `?` is rejected and the popover lists `\ / : * ? " < > |`; with `files.windowsNameRulesEverywhere` the same happens on APFS.
- [x] Pasting `a:b?c` into the editor on APFS inserts `ab?c` and shows the popover; Japanese IME composition is not filtered before commit.
- [x] A name above 255 UTF-8 bytes is refused with "The name is too long." / „Der Name ist zu lang.“; the popover closes after 5 s.
- [x] Verified by: ExplorerDesignTests/FileNameTextFieldTests, ExplorerCoreTests/NameValidatorTests, ExplorerDesignTests/FileNameFieldEditorTests.

### OPS-087 · Name normalisation rules (P1)
- [x] `"  a.txt \n"` becomes `a.txt`; `name.` keeps its dot on APFS and loses it on FAT; `NUL.txt` is refused on FAT with "The specified device name is invalid." / German text.
- [x] An NFD-only change of `é` counts as unchanged (no rename job).
- [x] Verified by: ExplorerCoreTests/NameValidatorTests.

### OPS-088 · Extension change warning (P0)
- [x] Renaming `a.txt` to `a.md` shows the warning with Use “.md” and Keep “.txt”; Keep gives `a.txt` with the new base, ⎋ returns to the editor.
- [x] Changing only the case of the extension, renaming folders, and `files.warnOnExtensionChange = false` show no warning; adding an extension to `README` does.
- [x] The German text uses the du form and „Dateinamenerweiterung“.
- [x] Verified by: ExplorerModelTests/RenameCoordinatorTests, ExplorerCoreTests/NameValidatorTests, ExplorerDialogsUITests/ConfirmationDialogsTests.

### OPS-089 · Name conflict on rename (P1)
- [x] Renaming `a.txt` to an existing `b.txt` asks "Do you want to rename “a.txt” to “b (2).txt”?" with Rename to “b (2).txt” and Cancel; Cancel returns to the editor with the text selected.
- [x] Renaming folder `X` to an existing folder `Y` offers Merge; Merge combines the contents with the conflict dialog for colliding files.
- [x] Two packages with the same name are never merged.
- [x] Verified by: ExplorerModelTests/RenameCoordinatorTests, AppTests/RenameDeleteE2ETests.aNameConflictAsksAndCancelKeepsBothFiles.

### OPS-090 · Case-only rename (P1)
- [x] Renaming `report.txt` to `Report.txt` on case-insensitive APFS succeeds without a conflict and the directory listing shows `Report.txt`.
- [x] The same works on HFS+ and exFAT images.
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-091 · Rename several items at once (P1)
- [x] With `c.jpg`, `a.jpg`, `b.png` selected and sorted by name, typing "Page" gives `Page (1).jpg`, `Page (2).png`, `Page (3).jpg` in view order, each keeping its extension.
- [x] An existing unselected `Page (2).jpg` makes the numbering skip 2.
- [x] One ⌘Z restores all original names; a crash between the two phases is repaired by recovery (no hidden temp names remain).
- [x] Verified by: ExplorerModelTests/RenameCoordinatorTests, ExplorerOperationsTests/OperationRecoveryTests.

### OPS-092 · Rename with hidden extensions (P1)
- [x] With the extension of `a.txt` hidden, typing `b` gives `b.txt`; typing `b.txt` gives `b.txt` with `files.avoidDoubleExtension` on and `b.txt.txt` with it off.
- [x] The editor shows the name without the hidden extension and the initial selection covers the whole visible name; a per-file hidden extension (`hasHiddenExtension`) behaves like the global setting.
- [x] Verified by: ExplorerModelTests/RenameCoordinatorTests.

### OPS-093 · Names beginning with a dot (P1)
- [x] Renaming to `.hidden` asks the dot-name question with Use “.” and Cancel (default); Cancel returns to the editor.
- [x] After Use “.” the item disappears from the view while hidden items are not shown.
- [x] German texts „Möchtest du wirklich einen Namen verwenden …“ and „Das Objekt wird ausgeblendet …“ appear under `(de)`.
- [x] Verified by: ExplorerModelTests/RenameCoordinatorTests.

### OPS-094 · Batch Rename dialog (P2)
- [x] Replace Text "IMG" → "Photo", Add Text before/after, and Format "Name 001" with start number 5 and padding 3 produce the expected preview and names on disk.
- [x] A rule producing a duplicate or an invalid name marks the row and disables Rename.
- [x] One ⌘Z restores all names; the last rules are prefilled when the sheet opens again.
- [x] Verified by: ExplorerCoreTests/RenamePlanTests, ExplorerDialogsUITests/BatchRenameSheetTests.

### OPS-G001 · Name and path fields never change what the user types (P0)
- [x] Every covered field uses `FileNameFieldEditor` with all flags of §6.4 off (asserted per field type).
- [x] With all macOS substitution settings forced on, typing `a--b 'c' "d" omw` into rename, address, search, New Folder and Connect to Server fields yields exactly that string.
- [x] No red spelling underline appears in any covered field.
- [x] The help's rename page (`App/Help/en/files.html`, `#no-autocorrect`) and the user guide's Rename section (docs/guide/05-files-and-folders.md) contain "MacExplorer never auto-corrects file names, paths or search text."; the German sentence of the specification is used when a German help is added (the help is English only, D-61).
- [x] Verified by: ExplorerDesignTests/FileNameFieldEditorTests, ExplorerChromeUITests/ChromeLogicTests, ExplorerDialogsUITests/DialogFoundationTests, AppTests/HelpContentE2ETests (theRenamePageSaysNameFieldsNeverAutocorrect).

### OPS-G002 · Paste, drop and dictation into name fields (P1)
- [x] Pasting `line1\nline2\tx` into the rename field inserts `line1`; pasting rich text inserts plain text without added spaces.
- [x] Dropping a file onto the rename field inserts nothing; ⌥⇧⌘V behaves like ⌘V there.
- [x] Verified by: ExplorerDesignTests/FileNameFieldEditorTests.

### OPS-G003 · Text-service menus and the Tab key in name fields (P1)
- [x] With the rename field focused, every item of Edit ▸ Substitutions and Spelling and Grammar is disabled; Transformations ▸ Make Upper Case works.
- [x] ⇥ in the rename field always moves to the next item (no completion accepted), with inline predictions enabled system-wide.
- [x] Verified by: ExplorerDesignTests/FileNameFieldEditorTests, ExplorerDesignTests/FileNameTextFieldTests.

### OPS-G004 · Verbatim-input tests (P0)
- [ ] `ExplorerDesignTests/FileNameFieldEditorTests` runs with the forcing launch arguments and reports skipped (not passed) when the canary shows no substitution.
- [ ] `AppTests/VerbatimInputE2ETests` covers every field type listed in OPS-G001, the paste test and the menu test, and asserts on-disk names byte for byte.
- [ ] Verified by: ExplorerDesignTests/FileNameFieldEditorTests, AppTests/VerbatimInputE2ETests.

### OPS-095 · New Folder (P0)
- [x] ⇧⌘N creates "New folder" / „Neuer Ordner“ (German run), selects it and opens the editor with the whole name selected; ⎋ keeps the name.
- [x] With "New folder" and "New folder (2)" present, the next is "New folder (3)".
- [x] ⌘Z moves the new folder to the Trash; New Folder is disabled in Home and search results; the command bar New primary click does the same as ⇧⌘N.
- [x] In a folder that already has items, a mouse click on the command bar's New creates the folder and its editor stays open with the keyboard focus after the row's insert animation and the folder's later updates (Details, List, Tiles, Content, icons).
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, AppTests/RenameDeleteE2ETests.newFolderCreatesAndStartsRenaming, AppTests/RenameDeleteE2ETests.clickingNewKeepsTheNewFoldersNameOpen.

### OPS-096 · New item submenu (templates) (P1)
- [x] File ▸ New ▸ lists Folder, Alias…, Symbolic Link…, then the templates alphabetically; Word/Excel/PowerPoint and Pages/Numbers/Keynote entries appear only when the app is installed (injected app lookup).
- [x] Text Document creates an empty `.txt`; Bitmap Image a BMP that `CGImageSourceCreateWithURL` decodes as 1 × 1; Compressed (zipped) Folder a 22-byte ZIP that `zipinfo` accepts; Rich Text Document an RTF that `NSAttributedString` reads.
- [x] The created file is selected and in rename mode with the base name selected.
- [ ] Verified by: ExplorerOperationsTests/TemplateStoreTests, AppTests/MenuBarE2ETests, ExplorerCoreTests/MenuLayoutTests, manual: File ▸ New on a Mac with Pages, Numbers and Keynote installed (docs/RELEASING.md).

### OPS-097 · Template default names (P1)
- [x] English names "New Text Document.txt", "New Bitmap Image.bmp" … and German names „Neues Textdokument.txt“, „Neues Bitmapbild.bmp“ … match the list in §6.4; a second creation adds " (2)".
- [x] Every template name has a translated German catalog entry with a recorded verification status (OPS-G041).
- [x] Verified by: ExplorerOperationsTests/TemplateStoreTests.

### OPS-098 · User-defined templates (P2)
- [x] A file `Invoice.docx` added to the Templates folder appears as "Invoice" in New ▸ without relaunch and creates `Invoice.docx`, then `Invoice (2).docx`.
- [x] A folder template is copied recursively; Open Templates Folder opens the folder in a new tab (created if missing).
- [x] Verified by: ExplorerOperationsTests/TemplateStoreTests.

### OPS-099 · New in the navigation pane and background menus (P1)
- [x] New Folder from a collapsed tree node's context menu creates the folder inside that node, expands it and starts rename in the tree; the content area does not navigate.
- [x] The folder background menu offers New ▸ and New Folder for the open folder.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneViewControllerTests.

### OPS-100 · New Folder with Selection (P2)
- [x] ⌃⌘N with 3 items selected creates "New Folder With Items" / „Neuer Ordner mit Objekten“ containing them, selects it and starts rename.
- [x] One ⌘Z moves the items back and removes the empty folder.
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests.

### OPS-101 · Create Alias (P1)
- [x] ⌃⌘A on `Report.pdf` creates `Report.pdf - Alias` (German `Report.pdf - Alias`, Finder style `Report.pdf alias` / `Report.pdf Alias`) whose `isAliasFileKey` is true and that resolves to the original after the original was moved.
- [x] A second alias is named `Report.pdf - Alias (2)`; 3 selected items give "Create 3 Aliases" / „3 Aliasse erstellen“.
- [x] In a read-only folder the Desktop offer appears; Yes creates the alias on the (test) Desktop.
- [x] ⌘Z moves the aliases to the Trash; `files.aliasKind = symbolicLink` creates symlinks instead.
- [x] Verified by: ExplorerOperationsTests/AliasCreationTests, AppTests/DragDropE2ETests.

### OPS-102 · New Alias wizard (P1)
- [x] File ▸ New ▸ Alias… shows step 1 with the location field and Browse…; an invalid path shows "MacExplorer can't find “…”." and stays on step 1.
- [x] Step 2 prefills the target name; Finish creates an alias for a path and an internet shortcut for `https://example.com`.
- [x] All texts appear in English and German (du form); ⎋ cancels at both steps.
- [x] Verified by: ExplorerDialogsUITests/NewAliasWizardTests.

### OPS-103 · Internet shortcuts (P2)
- [x] With `files.internetShortcutFormat = automatic`, a URL shortcut on APFS is a `.webloc` plist with key `URL`; on a FAT image a `.url` file with `[InternetShortcut]` and `URL=` lines in CRLF.
- [x] `webloc` and `url` force the format on every volume; names from page titles are sanitized (no `:`).
- [x] Verified by: ExplorerOperationsTests/AliasCreationTests.

### OPS-104 · Symbolic and hard links (P2)
- [x] New ▸ Symbolic Link… for a target in a subfolder creates a relative link; for a target elsewhere an absolute link; both resolve.
- [x] ⌘Z moves the link to the Trash; no hard-link command exists in 1.0.
- [x] Verified by: ExplorerOperationsTests/AliasCreationTests.

### OPS-105 · Alias name edge cases (P2)
- [x] `a.txt` → `a.txt - Alias`, `a.txt - Alias (2)`; Finder style `a.txt alias`, `a.txt alias 2`; a 254-byte name is truncated so the alias name has at most 255 bytes.
- [x] Under `(de)` the suffixes are ` - Alias` (Windows style) and ` Alias` (Finder style); the created alias file has no extension of its own.
- [x] Verified by: ExplorerCoreTests/NameGeneratorTests.

### OPS-106 · Undo (P0)
- [x] After a rename in window 1, Edit ▸ Undo in window 2 reads "Undo Rename “<new name>”" / „„Umbenennen“ von „<new name>“ widerrufen“ (D-77) and restores the name (shared history).
- [x] Undo of a copy with 3 items runs as a job with progress and selects nothing new; undo of a move selects the restored items.
- [x] While the address field edits, ⌘Z undoes text only.
- [x] The folder background menu and the command bar "…" menu show the same Undo title.
- [x] Verified by: ExplorerModelTests/UndoCoordinatorTests, AppTests/CutCopyPasteE2ETests, AppTests/RenameDeleteE2ETests, ExplorerCommandsTests/ClipboardCommandHandlerTests.

### OPS-107 · Redo (P0)
- [x] ⇧⌘Z redoes the last undone rename; ⌘Y does the same in the Windows preset and opens Quick Look in the Finder preset.
- [x] A new operation after an undo disables Redo.
- [x] Verified by: ExplorerModelTests/UndoCoordinatorTests, AppTests/CutCopyPasteE2ETests, ExplorerCoreTests/CommandCatalogTests.

### OPS-108 · Undo action names (P1)
- [x] Each operation kind produces the specified action name; the Edit menu titles equal "Undo %@" / „„%@“ widerrufen“ and "Redo %@" / „„%@“ wiederholen“ exactly in both languages (e.g. „„In den Papierkorb legen“ widerrufen“).
- [x] A cut-paste registers "Move", a copy-paste "Copy".
- [x] Verified by: ExplorerModelTests/UndoCoordinatorTests.

### OPS-109 · Undo semantics per operation (P0)
- [x] Undo of a copy moves the copies to the (fake) Trash, never deletes them permanently; a copy modified after the operation triggers the confirmation first.
- [x] Undo of Move to Trash puts items back to their original folders; if the Trash was emptied, "Can't undo because the item is no longer in the Trash." appears.
- [x] Undo of a Replace restores the original file from the Trash; undo of a batch rename restores all names in one step.
- [x] A permanent delete leaves the previous undo entry in place.
- [x] Verified by: ExplorerOperationsTests/UndoExecutorTests, ExplorerOperationsTests/CreationJobTests, AppTests/RenameDeleteE2ETests.

### OPS-110 · Undo validation and confirmations (P1)
- [x] If 1 of 3 moved items was renamed externally, Undo shows "Can't undo “Move” because some items were moved, renamed or deleted." with Undo Remaining and Cancel; Undo Remaining moves back the other 2.
- [x] With the items' image detached, Undo shows the disconnected-volume alert and Skip This Step discards only that entry.
- [x] Undo of a trash or move needs no confirmation.
- [x] Verified by: ExplorerOperationsTests/UndoExecutorTests, ExplorerModelTests/UndoCoordinatorTests.

### OPS-111 · Undo history scope and depth (P1)
- [x] With `files.undoLevels = 10`, 11 renames keep only the last 10 undoable.
- [x] After relaunch Edit ▸ Undo is disabled.
- [x] Typing in the rename, address and search fields never adds entries to the file undo history (checked by `undoActionName` before and after).
- [x] An elevated operation registers no undo and its summary shows the "can't be undone" text in both languages.
- [x] Verified by: ExplorerModelTests/UndoCoordinatorTests, ExplorerDesignTests/FileNameFieldEditorTests.

### OPS-117 · Hidden and system files in operations (P1)
- [x] Copying a folder with `.DS_Store`, `.env` and a `UF_HIDDEN` file copies all three while hidden items are not shown; the item count includes them.
- [x] Moving and permanently deleting the same folder also include the hidden items (the source folder is empty afterwards and is removed).
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests.

### OPS-118 · POSIX read-only vs Locked (P1)
- [x] Renaming a locked file asks "…is locked. Do you want to rename it anyway?"; Continue renames it and the file is locked again afterwards.
- [x] A mode-0444 file is renamed and moved without a prompt; replacing it via the conflict dialog succeeds without writing into it (inode of the new file differs).
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests.

### OPS-119 · Packages and bundles as single items (P0)
- [x] Copying an `.app` with 500 internal files counts as 1 item in the row header and progress uses its recursive size.
- [x] A package conflict offers Replace/Skip/Keep Both and never merges; renaming `A.rtfd` selects "A" initially.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, ExplorerBrowserUITests/InlineRenameControllerTests.

### OPS-120 · Quarantine survives copies (P1)
- [x] A file with `com.apple.quarantine` keeps an identical xattr value after copy and after cross-volume move.
- [x] No code path of the engine removes the quarantine xattr (only the explicit Properties ▸ Security command does; asserted by a copy with `files.avoidAppleDoubleFiles` off and on to APFS).
- [x] Verified by: ExplorerOperationsTests/CopyEngineMatrixTests.

### OPS-121 · Operations on removable, network, device and archive locations (P2)
- [ ] Copying to and from an SMB share (manual) uses the same File Operations window, conflict and error dialogs as local copies.
- [x] A fake virtual `FileSource` (stream-based) feeds a job that writes real files with conflict handling.
- [x] docs/FEATURES.md documents FTP write and MTP as not supported with their alternatives.
- [ ] Verified by: ExplorerOperationsTests/FileSourceTests; manual: SMB share round trip.

### OPS-G035 · String Catalog architecture (P0)
- [x] Every package has exactly one catalog named after the package and all its `loc(...)` keys resolve in en and de.
- [x] Launching with `(fr)` shows English, with `(de-CH)` German; *Settings ▸ General ▸ Language* shows the current language and opens System Settings.
- [x] No source file builds a user-visible sentence by concatenating localized fragments (lint rule over `+` / interpolation of `loc(` results).
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationE2ETests.

### OPS-G036 · Terminology glossary (P0)
- [x] `Localization/Glossary.json` contains every concept of the §6.4 glossary with EN, DE, forbidden variants and status.
- [x] No German catalog value uses a forbidden variant (e.g. „Element“, „Verknüpfung“, „Galerie“ for the location, „Wiederholen“ outside Redo).
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests.

### OPS-G037 · German and English style rules (P0)
- [x] The style lint finds no „Sie“ form, no "...", no ASCII quotes around placeholders and no German menu title with "…" lacking the preceding no-break space.
- [x] English contractions use ’ and menu keys are title case (heuristic check passes).
- [x] Every string with more than one placeholder uses positional specifiers; every count string has plural variations.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests.

### OPS-G038 · Message catalogue for the OPS area (P0)
- [ ] Every string quoted in §6.4 exists under its `ops.` key with English and German values that match the specification text.
- [ ] Each key's verification status is recorded in the glossary; none is left without a status.
- [ ] Verified by: ExplorerCoreTests/LocalizationAuditTests, make l10n-check.

### OPS-G039 · Inconsistencies across the research files (P1)
- [x] Each resolution listed in §6.4 OPS-G039 exists as a forbidden-variant rule in `Glossary.json` and the lint passes.
- [x] Seeding one forbidden variant (e.g. „Wiederholen“ as the retry button) makes the lint fail with the concept name in the message.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests.

### OPS-G040 · String-coverage and localization tests (P0)
- [x] `make l10n-check` fails when a German value is missing, a plural variant is missing, placeholders differ, a key is unused or a used key is missing (one seeded failure per rule in the test suite).
- [x] The fallback tests for `(fr)`, `(de)`, `(de-AT)`, `(de-CH)` and `(en-GB)` pass.
- [x] Pseudo-localized runs (double length, RTL) of the E2E suite report no truncated key control without a tooltip.
- [x] Every TCC usage description key exists in `InfoPlist.xcstrings` in en and de.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationE2ETests, AppTests/LocalizationGateTests.

### OPS-G041 · Verification procedure for unverified strings (P1)
- [x] `docs/LOCALIZATION.md` describes the Windows resource extraction and the Finder term extraction; `scripts/extract-system-terms.py` runs on macOS 26 and produces a diffable JSON.
- [x] A release build fails while any `windows-verbatim` string has status "unverified" (`swift scripts/l10n-check.swift --release`, run by `scripts/build.sh` for Release).
- [ ] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationGateTests; manual: run the extraction script and review the diff.

### Cross-referenced IDs (specified in other areas)
- [x] OPS-015 → see NAV-018
- [x] OPS-020 → see DEV-142
- [x] OPS-040 → see DEV-140
- [x] OPS-079 → see DEV-101
- [x] OPS-112 → see VIEW-188
- [x] OPS-113 → see VIEW-189
- [x] OPS-114 → see VIEW-190
- [x] OPS-115 → see VIEW-191
- [x] OPS-116 → see VIEW-186
- [x] OPS-122 → see CMD-001
- [x] OPS-123 → see CMD-190
- [x] OPS-124 → see CMD-502


## 5. Navigation pane, Home, Gallery, details pane, preview pane, status bar, Properties

Acceptance criteria for PLAN.md §6.5. Test suites follow `<Package>Tests/<Component>Tests` and `AppTests/<Scenario>E2ETests`; hosted end-to-end tests run on temporary folders with injected roots (fake Trash, fake stores), in English and with `-AppleLanguages (de)`.

**5.1 Navigation pane: structure and root nodes**

### PANE-001 · Navigation pane container (P0)
- [x] `⌃⌘S` and View ▸ Navigation Pane hide and show the pane in every open window at once; the state survives a relaunch (`ui.navigationPane.visible`).
- [x] Dragging the splitter clamps the width to 150–480 pt; a new window opens with the last width set; an already open second window keeps its own width.
- [x] Two tabs of one window keep independent tree expansion and scroll position; a tab opened from a tab starts with that tab's expansion.
- [x] Hiding the pane while the tree has focus moves keyboard focus to the content view.
- [x] Menu title reads "Navigation Pane" (en) and „Navigationsbereich“ (de).
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests, ExplorerChromeUITests/NavigationPaneAcceptanceTests, ExplorerChromeUITests/WindowPanesTests, ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCoreTests/CommandCatalogTests

### PANE-002 · Root node order, grouping and separators (P0)
- [x] With default settings the root rows appear in the order Home, Gallery, cloud roots, separator, pins, separator, This Mac, removable drives, connected devices, Network, separator, Tags, Trash (Libraries and `/` absent), then the sections of PANE-169.
- [x] Hiding every root between two separators never produces two adjacent separators or a separator at the top or bottom.
- [x] Frequent folders never appear as tree rows (only pinned folders do).
- [x] With a fake iCloud Drive root and fake `OneDrive-Personal` and `Dropbox` folders in an injected CloudStorage root, the cloud roots read iCloud Drive, Dropbox, "OneDrive – Personal" (iCloud Drive first, then by display name; label with an en dash per DEV-061).
- [x] With `navigation.pane.sectionStyle = headings` the separators are replaced by the headings "Cloud", "Quick access", "Locations", "Tags" (de „Cloud“, „Schnellzugriff“, „Orte“, „Tags“).
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests

### PANE-003 · Home node (P0)
- [x] Clicking Home shows the Home page in the current tab and the address bar shows "Home" / „Start“ with the house symbol.
- [x] `⌥⇧⌘H` opens Home; `⇧⌘H` opens the user's home folder.
- [x] The Home row has no disclosure triangle; Rename, Cut and Move to Trash are disabled for it.
- [x] Turning off `navigation.pane.showHome` removes the row in all windows without closing tabs that show Home.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerCommandsTests/NavigationCommandsTests, ExplorerCoreTests/BreadcrumbModelTests

### PANE-004 · Gallery node (P1)
- [x] The Gallery row is the second root, has no children and opens the Gallery page.
- [x] `navigation.pane.showGallery = false` removes the row; `go.gallery` still opens the Gallery.
- [x] Row label reads "Gallery" (en) and „Katalog“ (de).
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, AppTests/NavigationE2ETests

- [ ] PANE-005 → see DEV-061 (tree order: PANE-002; status glyphs on nodes: PANE-016; node context menu: PANE-035)

### PANE-006 · Pinned Quick access folders (P0)
- [x] A fresh store contains the pins home folder, Desktop, Downloads, Documents, Pictures, Music, Movies in this order, with system-localized names in German.
- [x] Renaming and moving a pinned folder on the same volume keeps the pin pointing to it (bookmark resolution).
- [x] Deleting a pinned folder leaves a dimmed row with a warning badge; opening it shows the NAV-150 sheet "Location is not available" / „Speicherort nicht verfügbar“ with the path in its text.
- [x] Pinning a file is refused; pinning a volume, the Trash and This Mac succeeds.
- [x] "Restore Default Pinned Folders" re-adds missing defaults and keeps user pins; pin changes appear in a second window without refresh.
- [x] Verified by: ExplorerStoresTests/QuickAccessStoreTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerModelTests/TabModelTests, ExplorerModelTests/LocalizationTests

### PANE-007 · This Mac node with volumes (P0)
- [x] Expanding This Mac lists the standard folders, then the startup volume first, then other volumes by name.
- [x] Mounting a test disk image (created with `hdiutil` in the test) adds a volume row within 1 s; ejecting removes it; renaming the volume updates the row.
- [x] `navigation.pane.thisMacLabel = computerName` shows the computer name instead of "This Mac" / „Dieser Mac“.
- [x] With `view.showDeviceIdentifiers` on, each volume row shows its BSD name (e.g. "disk5s1").
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerSystemTests/VolumeMonitorTests, ExplorerSystemTests/VolumeNamingTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerModelTests/ThisMacLocationProviderTests

### PANE-008 · Removable drives as root nodes (P0)
- [x] A mounted disk image appears both under This Mac and as a root directly below This Mac, with a ⏏ button.
- [x] Clicking ⏏ or pressing `⌘E` with the row selected ejects it; the row disappears in all windows.
- [x] An eject that fails because a file is open shows the message naming the volume (en and de).
- [x] With `navigation.pane.removableDrivesAtTopLevel` off the volume appears only under This Mac.
- [x] An external drive stands between This Mac and Network, at launch and when connected later, also while macOS does not describe its disk yet.
- [ ] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneViewControllerTests, ExplorerSystemTests/VolumeEjectorTests; manual: USB stick insert/remove

### PANE-009 · Network node (P1)
- [x] With fake Bonjour results injected into `NetworkBrowser`, expanding Network lists the hosts, and expanding a host lists its shares.
- [x] `⇧⌘K` opens the Network location; `⌘K` opens Connect to Server.
- [x] With Local Network permission denied (fake `PermissionsService`), the node has no children and the Network page shows the permission banner.
- [x] `navigation.pane.showNetwork = false` removes the root.
- [ ] Verified by: ExplorerSystemTests/NetworkBrowserTests, ExplorerModelTests/NavigationTreeModelTests; manual: NAS on the local network

### PANE-010 · Linux node (WSL) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Show the system root folder (/)" (`navigation.pane.showSystemRoot`).
- [x] With `navigation.pane.showSystemRoot` on, a root row for `/` appears below the connected devices and expands to `/Applications`, `/Library`, `/System`, `/Users` …; off by default.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests

### PANE-011 · Libraries node (P2)
- [x] The Libraries root is absent by default and appears with `nav.showLibraries`.
- [x] Default libraries are Documents, Music, Pictures, Movies; expanding a library shows its included folders.
- [x] A library with "Show in navigation pane" off is not listed.
- [x] Verified by: ExplorerStoresTests/LibraryStoreTests, ExplorerModelTests/NavigationTreeModelTests

### PANE-012 · Trash node (P1)
- [x] The Trash row is the last root and visible by default; its icon switches between empty and full when the fake Trash root gains or loses its last item.
- [x] Dropping a file on the Trash row moves it to the (fake) Trash; with `⌥` held it asks for permanent deletion first.
- [x] `⇧⌘⌫` asks for confirmation before emptying; there is no shortcut that empties without confirmation.
- [x] Label reads "Trash" / „Papierkorb“.
- [x] Verified by: ExplorerFileSystemTests/TrashInventoryTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneViewControllerTests, ExplorerCommandsTests/TrashCommandsTests, ExplorerCoreTests/KeyBindingPresetTests

### PANE-013 · "Show all folders" mode (P2)
- [x] With `nav.showAllFolders` on, Home, Gallery and pins stay on top and Desktop becomes a root whose children begin with the home folder, iCloud Drive, This Mac, Libraries, Network, System Settings, Trash, followed by the desktop's folders.
- [x] Clicking the System Settings leaf launches System Settings and does not change the tab's location.
- [x] Hidden desktop folders appear only while hidden items are shown.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests

### PANE-014 · Connected devices node (phones, cameras) (P2)
- [x] A fake `ICDeviceBrowser` device appears as a root below the removable drives and disappears when it is removed.
- [x] The device's items offer Import and Quick Look; Rename is disabled (read-only).
- [x] `navigation.pane.showDevices = false` hides the root.
- [ ] Verified by: ExplorerSystemTests/DeviceBrowserTests; manual: connect an iPhone, import one photo

### PANE-015 · Windows 10 layout (Quick access node) (P2)
- [x] With `navigation.pane.layout = windows10` the first root is "Quick access" (star icon); Home and Gallery rows are absent.
- [x] Expanding it lists the pins (with pin glyph) followed by at most `navigation.home.frequentFolderLimit` frequent folders (without glyph).
- [x] Clicking the node opens Home.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests

### PANE-016 · Node icons, overlays and availability status (P1)
- [x] With `navigation.pane.iconStyle = symbols` known locations use the catalog's SF Symbols tinted with the accent colour; with `fullColor` they use file-system icons.
- [x] An encrypted test disk image shows a lock overlay; a missing pin shows a warning badge.
- [x] With `navigation.pane.alwaysShowAvailabilityStatus` on, a cloud-only and a downloaded fake cloud folder show their DEV-062 status glyphs on their tree rows; with it off, the downloaded folder's glyph appears only on hover (DEV-063).
- [x] Changing the system sidebar icon size changes the row height of the tree.
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneTests; manual: System Settings ▸ Appearance ▸ Sidebar icon size

### PANE-017 · Showing and hiding root nodes (P1)
- [x] Each of the twelve `navigation.pane.*` visibility keys hides exactly its root in every window; turning it back on restores the row in its fixed position.
- [x] Hiding Quick access and showing it again keeps all pins.
- [x] The pane background menu shows check marks matching the current keys; "Navigation Pane Settings…" opens Settings on the Navigation tab.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerCommandsTests/NavigationCommandsTests

**5.2 Navigation pane: behaviour, keyboard, drag and drop, context menus**

### PANE-018 · Lazy tree expansion, folders only (P0)
- [x] Expanding a folder with 3 subfolders and 10 files shows exactly 3 child rows in natural order ("2" before "10").
- [x] A folder without subfolders shows no disclosure triangle; `.app` bundles and `.photoslibrary` packages do not expand.
- [x] A `.zip` archive appears as an expandable node while `navigation.pane.archivesAsFolders` is on, and not at all when it is off.
- [x] Dot folders appear only while `view.showHiddenItems` is on.
- [x] Expanding a folder with 5,000 subfolders keeps the main thread free of blocks longer than 50 ms.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerFileSystemTests/DirectoryListerTests

### PANE-019 · Hover-fading disclosure triangles (P2)
- [x] With the default `always` the triangles are visible without pointer or focus.
- [x] With `onHover` the triangles are hidden until the pointer enters the pane or the tree gets keyboard focus.
- [x] With Reduce Motion the change is immediate (no fade).
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests

### PANE-020 · Expand to open folder (P1)
- [x] Off (default): navigating to a deep folder by the address bar leaves the tree's expansion unchanged.
- [x] On: the same navigation expands every ancestor, selects the folder's row and scrolls it into view.
- [x] When the current folder is pinned, the pin row is selected instead of the This Mac path.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneAccessibilityTests

### PANE-021 · Expand to current folder (one-shot) (P1)
- [x] `⇧⌘E` reveals and selects the current folder in the tree, expands it one level and gives the tree focus.
- [x] On Home, `⇧⌘E` selects the Home row.
- [x] Menu title "Expand to Current Folder" / „Bis zum aktuellen Ordner erweitern“.
- [x] Verified by: ExplorerCommandsTests/NavigationCommandsTests, ExplorerCommandsTests/ChromeRoutingTests, ExplorerCoreTests/CommandCatalogTests

### PANE-022 · Keyboard navigation in the tree (P0)
- [x] Pressing `↓` five times quickly navigates the content only once, to the last selected node, after 150 ms without further keys.
- [x] `→` expands a collapsed node, a second `→` moves to its first child; `←` collapses, a second `←` moves to the parent.
- [x] Typing the first letters of a visible folder selects it; `↩` opens it (Windows preset) and renames it with *Return key renames*.
- [x] `F2` renames, `⌦` and `⌘⌫` move the folder to the (fake) Trash, `⌫` goes back, `Space` opens Quick Look, `⌥↩` opens Properties.
- [x] `⇧F10` and `⇧⌘M` open the focused node's context menu at the row.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests, ExplorerCoreTests/KeyBindingPresetTests

### PANE-023 · Keypad and recursive expand/collapse (P2)
- [x] Keypad `*` (key code 0x43) on a node expands all descendants; main-row `*` performs type-ahead instead.
- [x] `⌥→` and `⌥←` expand and collapse recursively.
- [x] On a generated tree of 12,000 folders expansion stops at 10,000 nodes and asks "Continue expanding?" / „Weiter erweitern?“; `⎋` cancels a running expansion.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests

### PANE-024 · Open in new tab / new window from the tree (P0)
- [x] `⌘`-click and middle-click on a folder node open a new tab showing that folder; `⌥⌘`-click opens a new window.
- [x] With `general.tabs.openInBackground` off the new tab becomes active; on, the current tab stays active; `⇧` inverts either case.
- [x] Middle-click on Home opens Home in a new tab.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests

### PANE-025 · Rename, delete, new folder and clipboard on nodes (P0)
- [x] Renaming a tree node renames the folder on disk; an invalid name shows the same tooltip as inline rename and keeps the old name.
- [x] `⌘C` on node A and Paste on node B copies folder A **into** B; `⌘X`/`⌘V` moves it.
- [x] `⇧⌘N` with a node selected creates "New Folder" / „Neuer Ordner“ inside it and starts renaming it in the tree.
- [x] Rename, Cut and Move to Trash are disabled for Home, Gallery, This Mac, Network, the Libraries root and Trash.
- [x] `⌘Z` undoes each of these operations.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, ExplorerChromeUITests/NavigationPaneAcceptanceTests, ExplorerCommandsTests/ClipboardCommandHandlerTests, ExplorerModelTests/NavigationTreeModelTests

### PANE-026 · Drag and drop onto tree nodes (P0)
- [x] Dropping a file from the same volume onto a folder node moves it; from another volume (test disk image) copies it.
- [x] `⌥` forces copy, `⌘` forces move, `⌥⌘` creates an alias; the caption is the OPS-024 drop description, for a node "Docs": "Move to “Docs”" / „Nach „Docs“ verschieben“, with `⌥` "Copy to “Docs”" / „Nach „Docs“ kopieren“, with `⌥⌘` "Create Alias in “Docs”" / „Alias in „Docs“ erstellen“.
- [x] Secondary-button drag, or a drop with `keyboard.alwaysAskOnDrop` on, shows the menu Move Here, Copy Here, Create Alias Here, Cancel with the default in bold.
- [x] Drops on Home, Gallery, This Mac and Network are refused; drops on the Trash node move to the Trash.
- [x] Hovering a collapsed node during a drag expands it after the system spring-loading delay; after the drop it collapses again.
- [x] Dropping a folder between two Quick access pins pins it at that position; dropping a file there is refused.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests, ExplorerChromeUITests/NavigationPaneViewControllerTests

### PANE-027 · Spring-loaded expansion while dragging (P1)
- [x] Hovering a drag over a collapsed node for the system spring-loading delay expands it; `Space` expands it immediately.
- [x] After the drop (or cancelling the drag) nodes expanded only by the drag are collapsed again.
- [x] With `accessibility.springLoading = off` hovering never expands; with `spaceBarOnly` only `Space` does.
- [x] The end of a drag that crossed the pane neither ends MacExplorer nor blocks later drags: on macOS 27, where AppKit has no `draggingEnded:` of its own, the pane does not call it.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerModelTests/SpringSessionCoordinatorTests, ExplorerChromeUITests/NavigationPaneDragEndTests

### PANE-028 · Pin by drag and reorder pins (P1)
- [x] Dropping a folder between two pins inserts a pin at that position; dropping a file there is refused.
- [x] Dragging a pin to another position reorders it in the tree and in the Home tiles of every window.
- [x] "Move Up" / "Move Down" reorder a pin by one and are disabled on the first/last pin.
- [x] Dropping a file **onto** a pin moves or copies it into that folder.
- [x] Verified by: ExplorerStoresTests/QuickAccessStoreTests, ExplorerChromeUITests/NavigationPaneTests, ExplorerCommandsTests/ReorderCommandsTests

### PANE-029 · Context menu: folder node (P0)
- [x] The folder node menu contains the groups and items of Appendix A §5.19 "Folder (tree child)" in that order, with Properties last.
- [x] Each item acts on the clicked node, not on the item-list selection (e.g. Copy as Path copies the node's path).
- [x] The menu has no "Show more options" item and no Pin to Start.
- [x] German titles match the catalog (e.g. „Als Pfad kopieren“, „Eigenschaften …“).
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerCommandsTests/FileCommandsTests

### PANE-030 · Context menu: pinned folder node (P1)
- [x] A pin's menu shows "Unpin from Quick Access" / „Von Schnellzugriff lösen“, Move Up and Move Down, and no Cut.
- [x] A pin whose target is missing shows only Unpin and Properties.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### PANE-031 · Context menu: volume node (P1)
- [x] Removable volume nodes show Eject; the startup volume does not.
- [x] `F2` on a volume node starts editing the volume label; committing renames the (test) volume.
- [x] Format… and Encrypt… appear in the bottom group of the menu.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerChromeUITests/NavigationPaneRoundTwoTests, ExplorerCommandsTests/DriveCommandsTests

### PANE-032 · Context menu: This Mac node (P1)
- [x] The This Mac menu contains Connect to Server…, Map Network Drive…, Disconnect Network Drive…, Add Network Location…, Eject All, Disk Utility, About This Mac, Show This Mac.
- [x] "About This Mac" opens the window of PANE-162.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### PANE-033 · Context menu: Network node and hosts (P2)
- [x] The Network node menu contains Connect to Server…, Map Network Drive…, Disconnect Network Drive…, Network Settings…, Show Network.
- [x] A host node menu contains Connect As… and Map Network Drive…; no "Always available offline".
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### PANE-034 · Context menu: Trash node (P1)
- [x] The Trash menu contains Pin to Quick Access, Empty Trash…, Trash Settings…, Show Trash.
- [x] Empty Trash… asks for confirmation with the item count; after confirming, the fake Trash root is empty, including a locked item.
- [x] Trash Settings… opens Settings ▸ Files ▸ Delete and Trash.
- [x] Verified by: ExplorerCommandsTests/TrashCommandsTests, ExplorerCoreTests/ContextMenuLayoutTests, ExplorerOperationsTests/EmptyTrashJobTests

### PANE-035 · Context menu: Home, Gallery and cloud nodes (P2)
- [x] Home's menu contains Open in New Tab, Open in New Window, Customize Home…, Show Home; Gallery's menu contains Manage Collection… instead of Customize Home….
- [x] A cloud root's menu contains the cloud group with D-13 wording and "Open %@" naming the provider; iCloud Settings… appears only on iCloud Drive.
- [x] Commands not applicable to a virtual node are absent (not greyed).
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### PANE-036 · Context menu: empty pane area (P1)
- [x] Secondary click below the last row shows exactly the "Pane background" items of Appendix A §5.19.
- [x] Toggling "Show Libraries" there changes `navigation.pane.showLibraries` and the tree at once.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests

### PANE-037 · Live updates of the tree (P0)
- [x] Creating, renaming and deleting a subfolder of an expanded node (outside the app, with `mkdir`/`mv`/`rm`) updates the tree within 300 ms.
- [x] Renaming the selected folder keeps it selected; expansion and scroll position stay unchanged.
- [x] A pin added in window 1 appears in window 2 without refresh.
- [x] `⌘R` re-lists the expanded nodes of the tree.
- [x] Verified by: ExplorerModelTests/NavigationTreeModelTests, ExplorerFileSystemTests/DirectoryWatcherTests, ExplorerChromeUITests/NavigationPaneAcceptanceTests, ExplorerCommandsTests/ChromeRoutingTests

### PANE-038 · Focus, accessibility and tooltips of the tree (P1)
- [x] `F6` moves focus from the command bar to the tree and from the tree to the content view; `⇧F6` reverses.
- [x] VoiceOver reads a folder row as its name, level and expanded/collapsed state; the ⏏ button is a separate element labelled "Eject %@" / „%@ auswerfen“.
- [x] A truncated row shows its full name as tooltip; a volume row shows "Space free: %@, Total size: %@" (en/de).
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneTests; manual: VoiceOver walkthrough of the tree

### PANE-039 · Tree nodes as drag sources (P1)
- [x] Dragging a folder node into another folder of the item list moves it (same volume).
- [x] Dragging Home, Gallery, This Mac or Network does not start a drag.
- [x] Dragging a pin out of the pane and dropping it on empty space leaves the pin in place.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTests

**5.3 Home page and Quick access**

### PANE-040 · Home page layout and collapsible sections (P0)
- [x] With default settings and seeded stores, Home shows Quick access, Favorites and Recent in this order; Recommended and Shared are absent; Tags appears only when a tagged item exists.
- [x] Collapsing Recent, relaunching and reopening Home shows Recent still collapsed (`ui.home.expandedSections`).
- [x] With no favorites the Favorites section shows the empty hint text (en/de) instead of disappearing.
- [x] On a focused section header `←`/`→` collapse/expand it; the command bar shows New disabled.
- [x] "Customize Home…" can hide Favorites and move Recent above Quick access; the change persists in `navigation.home.sections`.
- [x] Verified by: ExplorerBrowserUITests/HomeViewControllerTests, ExplorerModelTests/HomeModelTests, ExplorerDialogsUITests/SettingsHomeSectionsTests, ExplorerCommandsTests/ViewExtrasCommandsTests

### PANE-041 · Quick access section (folder tiles) (P0)
- [x] Tiles list the pins first in pin order with a pin glyph, then frequent folders with a clock badge; each tile shows name and `~`-abbreviated parent path.
- [x] Double-click opens the folder in the tab; `⌘`-click opens it in a new tab; `⌥↩` opens Properties.
- [x] Dropping a file on a tile moves or copies it into that folder; dropping a folder on empty section space pins it.
- [x] Dragging a pinned tile to another position changes the pin order in the tree too; frequent tiles cannot be reordered.
- [x] Verified by: ExplorerBrowserUITests/HomeViewControllerTests, ExplorerModelTests/HomeModelTests, ExplorerBrowserUITests/DropTargetControllerTests

### PANE-042 · Frequent folders (P0)
- [x] A folder shown for ≥ 2 s is recorded; one shown for 1 s is not.
- [x] Scoring test: a folder visited 5 times 20 days ago ranks below a folder visited 3 times today (7-day half-life).
- [x] Only unpinned, non-removed, existing folders appear, at most `navigation.home.frequentFolderLimit` (default 10; 0 shows none).
- [x] With `privacy.showFrequentFolders` off no frequent tiles appear and no visits are recorded.
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests, ExplorerModelTests/HomeModelTests

### PANE-043 · Pin to / Unpin from Quick Access everywhere (P0)
- [x] `⌃⌘T` pins the selected folder from the item list; the command is available in the item list, tree, Home tiles, breadcrumb, tab and command bar "…" menus.
- [x] Selecting two unpinned folders and pinning appends both in selection order; with all selected folders pinned the title reads "Unpin from Quick Access" / „Von Schnellzugriff lösen“.
- [x] The command is disabled for a selection of files only.
- [x] `⌘Z` undoes a pin.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, ExplorerStoresTests/QuickAccessStoreTests, ExplorerCoreTests/ContextMenuLayoutTests

### PANE-044 · Remove from Quick Access (frequent folders) (P1)
- [x] "Remove from Quick Access" on a frequent tile removes it; revisiting the folder does not bring it back.
- [x] Clearing the history (NAV-064) makes it eligible again; `⌘Z` restores it immediately.
- [x] The item is not offered on pinned tiles.
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests, ExplorerCommandsTests/FileCommandsTests, ExplorerCoreTests/ContextMenuLayoutTests

### PANE-045 · Favorites section (P1)
- [x] "Add to Favorites" on a file adds it to the Favorites list with the columns Name, Date accessed, Location; the menu title then reads "Remove from Favorites".
- [x] Renaming the favorite file keeps the entry; deleting it shows the entry dimmed as not available.
- [x] The command is disabled for folders.
- [x] With `navigation.home.tagFavoriteFiles` on, adding a favorite applies the tag "Favorite" / „Favorit“.
- [x] Verified by: ExplorerStoresTests/FavoritesStoreTests, ExplorerCommandsTests/FileCommandsTests

### PANE-046 · Recent section (P0)
- [x] The list shows the columns Name, Date accessed, Location (D-28), newest first, at most `navigation.home.recentFileLimit` rows (default 20).
- [x] A file opened from MacExplorer on a non-indexed test disk image appears in Recent.
- [x] Folders and applications never appear in Recent.
- [x] With `privacy.showRecentFiles` off the section is hidden and newly opened files are not recorded.
- [x] `⌦` on a Recent row moves the file to the (fake) Trash after the normal delete rules; the context menu offers Remove from Recent separately.
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests, ExplorerSearchTests/MetadataProviderTests, ExplorerModelTests/HomeModelTests, ExplorerBrowserUITests/HomeViewControllerTests, ExplorerCoreTests/ContextMenuLayoutTests

### PANE-047 · Remove from Recent (P1)
- [x] Removing two selected entries hides both without touching the files; `⌘Z` restores them.
- [x] Opening a removed file again makes it reappear at the top.
- [x] The German title reads „Aus „Zuletzt verwendet“ entfernen“.
- [x] Verified by: ExplorerStoresTests/RecentItemsStoreTests

### PANE-048 · Recommended section (P2)
- [x] With `privacy.showRecommended` off (default) no Recommended section exists.
- [x] With it on and fixture metadata, a file with use count 3 in the last 14 days shows the reason "You opened this often" and a file downloaded 2 days ago "Recently downloaded" (en/de).
- [x] At most 8 cards are shown; the section sits above Quick access.
- [x] Verified by: ExplorerModelTests/HomeModelTests

### PANE-049 · Shared section and activity (iCloud) (P2)
- [x] With fake cloud metadata for two shared items, the Shared section lists them with Shared by, Date modified, Location.
- [x] With no shared items, or with `privacy.includeICloudFiles` off, the section is absent.
- [ ] Verified by: ExplorerModelTests/HomeModelTests; manual: iCloud shared folder

### PANE-050 · Privacy settings for Home (P1)
- [x] Settings ▸ Privacy ▸ Home shows the five switches with the defaults on, on, on, on, off, followed by [Clear MacExplorer History…].
- [x] Turning off "Show recently used files" hides Recent in all windows immediately.
- [x] Turning "Show frequently used folders" off and on again restores folders removed with Remove from Quick Access.
- [x] Verified by: ExplorerModelTests/HomeModelTests, ExplorerStoresTests/SettingsStoreTests

- [x] PANE-051 → see NAV-064
- [ ] PANE-052 → see SRCH-014

### PANE-053 · Home item actions (P0)
- [x] "Open File Location" (`⌥⌘R`) on a Recent item navigates the tab to the parent folder and selects the file.
- [x] Each Home item kind's context menu matches Appendix A §5.17 (pinned tile, frequent tile, favorite, recent item, recommended card, section headers, background).
- [x] Dragging a Recent item into a folder on another volume copies it.
- [x] `Space` on a Favorite opens Quick Look; `⌘I` opens Properties.
- [x] Verified by: ExplorerBrowserUITests/HomeViewControllerTests, ExplorerCoreTests/ContextMenuLayoutTests

### PANE-054 · Home view options and sorting (P2)
- [x] The eight layout commands and the status-bar view buttons are disabled on Home.
- [x] Clicking the Name header of Recent sorts by name; reopening Home restores the default order.
- [x] Filter ▸ Images limits all Home lists to images.
- [x] Verified by: ExplorerCommandsTests/ViewCommandHandlerTests.layoutsAreDisabledOnHome, ExplorerChromeUITests/StatusBarViewTests.layoutButtonsAreDisabledOnHome, ExplorerBrowserUITests/HomeViewControllerTests (aHeaderClickSortsAListUntilTheDefaultOrderReturns, theKindFilterAppliesToEveryList)

- [x] PANE-055 → see DEV-130
- [x] PANE-056 → see NAV-120

**5.4 Gallery**

### PANE-057 · Gallery view (photo timeline) (P1)
- [x] With a fixture collection of 50 images across 3 months, the grid shows 3 month headers newest first and no file names.
- [x] Every row's thumbnails fill the width exactly and keep their aspect ratios (tolerance 1 pt); a rotated EXIF image appears upright.
- [x] Hovering shows "name · date · dimensions"; `⌘A` selects all; `Home`/`End` select newest/oldest.
- [x] Leaving the Gallery and coming back in the same tab restores the scroll position.
- [x] Verified by: ExplorerBrowserUITests/GalleryLayoutTests, AppTests/GalleryE2ETests

### PANE-058 · Gallery collection and Collection filter (P1)
- [x] The default collection is Pictures, Desktop and Downloads.
- [x] "Collection ▾" lists "All Collections" / „Alle Sammlungen“, one entry per folder and "Manage Collection…"; choosing a folder shows only its items and the choice persists per tab.
- [x] Images inside a `.photoslibrary` package are not shown.
- [x] A non-indexed test disk image in the collection is scanned by the crawler fallback.
- [x] Verified by: ExplorerModelTests/GalleryModelTests, AppTests/GalleryE2ETests

### PANE-059 · Manage Collection sheet (P1)
- [x] The sheet lists the collection folders; [+] adds folders chosen in the open panel, [−] removes the selected folder and is disabled for the last one.
- [x] OK updates the grid; Cancel leaves `navigation.gallery.collection` unchanged.
- [x] Title and explanation appear in English and German.
- [x] Verified by: ExplorerDialogsUITests/ManageCollectionSheetTests, AppTests/GalleryE2ETests

### PANE-060 · Timeline scrubber (P1)
- [x] With content taller than the view, the scrubber shows year and month marks; dragging to a month scrolls its header to the top.
- [x] VoiceOver reports the scrubber as adjustable with the month as value; increment moves one month.
- [x] In a right-to-left test environment the scrubber sits at the leading edge.
- [x] With legacy and overlay scrollers, every window size settles in one state: the scrubber or the vertical scroller (never both), the grid as wide as the clip view, no re-entrant layout (2026-12-01: the scrubber decision taken at the clip width flipped with legacy scrollers and recursed until the stack overflowed).
- [ ] Verified by: ExplorerBrowserUITests/GalleryViewControllerTests (incl. theScrubberAndScrollerSettleAtEveryWindowSize, both scroller styles); manual: VoiceOver on the scrubber

### PANE-061 · Thumbnail size in Gallery (P1)
- [x] `⌘+`, `⌘−`, pinch and `⌘`-scroll change the row height within 80–400 pt; the value persists across relaunch (`ui.gallery.thumbnailSize`, default 180).
- [x] With `view.statusBar.iconSizeSlider` on, the status bar slider changes the row height.
- [x] Verified by: ExplorerBrowserUITests/GalleryViewControllerTests

### PANE-062 · Gallery ordering by date taken (P1)
- [x] An image with EXIF DateTimeOriginal 2020 but modification date 2026 is placed in 2020.
- [x] An image without EXIF date is placed by its creation date.
- [x] The Sort menu offers the four orders; "Date Taken (Oldest First)" reverses sections and items; the choice persists (`ui.gallery.sort`).
- [x] Verified by: ExplorerModelTests/GalleryModelTests

### PANE-063 · Videos in Gallery (P2)
- [x] Video items show a play badge; with `view.icons.videoDurationBadge` on a duration capsule "m:ss" appears.
- [x] With `navigation.gallery.playVideosOnHover` on, hovering plays muted; with Reduce Motion it does not.
- [x] Verified by: ExplorerBrowserUITests/GalleryViewControllerTests

### PANE-064 · Add Phone Photos (P2)
- [x] "Add Phone Photos…" / „Telefonfotos hinzufügen …“ opens the sheet with the three choices.
- [x] Choosing "Show the Photos Library" turns on `navigation.gallery.includePhotosLibrary`.
- [ ] Verified by: AppTests/PhonePhotosE2ETests.theSheetOffersThreeChoicesInBothLanguages, AppTests/CommandPanelsE2ETests.addPhonePhotosChoicesCarryOut; manual: import from a connected iPhone into ~/Pictures/Imported

### PANE-065 · Gallery commands and context menu (P1)
- [x] The Gallery item context menu matches Appendix A §5.27 in order.
- [x] Rotate Right on a JPEG changes only the orientation tag (pixel data byte-identical) and the thumbnail updates.
- [x] Selecting only images shows Set as Desktop Picture, Rotate Left, Rotate Right in the command bar; adding a video to the selection removes the group.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerSystemTests/ImageRotationTests.jpegRotationChangesOnlyTheOrientation, ExplorerCommandsTests/ImageCommandsTests.rotateIsOfferedForImagesAndRotatesInOneJob, AppTests/GalleryE2ETests

### PANE-066 · Gallery live updates, cloud files, performance (P1)
- [ ] Copying an image into a collection folder makes it appear in the Gallery without refresh; deleting it removes it.
- [ ] A dataless (cloud-only) fixture item is never hydrated (its downloading status stays not-downloaded) and shows a cloud badge.
- [ ] Performance test with 100,000 generated items: scrolling keeps the main thread free of blocks > 50 ms and the thumbnail cache stays ≤ 256 MB.
- [ ] Verified by: ExplorerModelTests/GalleryModelTests, ExplorerPreviewTests/ThumbnailServiceTests, AppTests/GalleryE2ETests (performance tag)

### PANE-067 · Opening Gallery items (P1)
- [x] Double-click and `↩` open the item in its default app.
- [x] `Space` opens Quick Look; `→` in the panel shows the next item in timeline order and moves the grid selection with it.
- [x] Verified by: AppTests/GalleryE2ETests, AppTests/QuickLookE2ETests

### PANE-068 · Gallery in system file dialogs (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Photos (Media) section of the system open and save panels; Gallery inside MacExplorer".

**5.5 Details pane**

### PANE-069 · Details pane toggle, placement, exclusivity (P0)
- [x] `⌥⌘I`, View ▸ Details Pane and the command bar "Details" button toggle the pane; the button shows a pressed state while the pane is visible.
- [x] Turning on the details pane while the preview pane is shown hides the preview pane (and vice versa); with `view.preview.showWithDetailsPane` on both are shown stacked.
- [x] The state applies to all windows and survives a relaunch (`ui.rightPane`); the width is clamped to 220–600 pt and new windows use the last width.
- [x] Menu titles "Details Pane" / „Detailbereich“; tooltip "Details pane (⌥⌘I)".
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, AppTests/DetailsPaneE2ETests

### PANE-070 · Details pane header and actions (P0)
- [x] Selecting a PNG shows its thumbnail, the name with extension, the subtitle "type · size" and the buttons Open, Share, Quick Look, Properties….
- [x] Share opens the system share picker anchored to the button; Properties… opens the Properties window of the item.
- [x] Double-clicking the name starts a rename of the item.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests, AppTests/DetailsPaneE2ETests

### PANE-071 · Details pane properties (P0)
- [x] For each family of Appendix C §C.2.4 (image, audio, PDF, office document, folder, application, alias) a fixture file shows exactly the listed properties in the listed section order; empty non-editable values are omitted.
- [x] Sizes and dates are formatted per D-02 and D-22 in both languages (e.g. "1.50 MB" / „1,50 MB“, `25.09.2026 14:03`).
- [x] Clicking the Location value navigates the tab to that folder; the row menu copies "Label: value".
- [x] Changing the selection 20 times per second never shows values of a previous item after the final selection settles.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests, ExplorerChromeUITests/DetailsPaneAcceptanceTests, ExplorerSearchTests/MetadataProviderTests, AppTests/DetailsPaneE2ETests

### PANE-072 · Details pane Activity section (P2)
- [x] A fixture file with Where from and Date downloaded shows "Downloaded from %@ on %@" in the Activity section (en/de).
- [x] A file with no activity data shows no Activity section.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests

### PANE-073 · Details pane Related section (P2)
- [x] With `IMG_1234.HEIC` and `IMG_1234.MOV` in one folder, selecting one lists the other under Related; clicking it selects it.
- [x] A file whose Where from contains a `message:` URL shows "Open Original Email".
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests.relatedFilesShareTheBaseName, ExplorerChromeUITests/DetailsPaneAcceptanceTests.aMailAttachmentOffersItsOriginalEmail

### PANE-074 · Details pane share status and Share button (P1)
- [x] A local unshared file shows "Not shared" / „Nicht geteilt“.
- [x] A folder shared over SMB (fake `sharing -l` output) shows "Shared on the network as “%@”".
- [x] A fake iCloud shared item with read-write permission shows "Shared by <name> · You can make changes" / „Geteilt von <name> · Du kannst Änderungen vornehmen“, a read-only one "… · View only" / „… · Nur anzeigen“ (DEV-070's strings, D-75).
- [ ] Verified by: ExplorerChromeUITests/DetailsPaneAcceptanceTests (aFolderSharedOverSMBNamesItsShare, sharedCloudItemsShowTheOwnerAndThePermission); manual: iCloud shared file

### PANE-075 · Details pane editable properties (P1)
- [x] Empty editable fields show the placeholders "Add a tag", "Add an author", "Add comments" (de „Tag hinzufügen“, „Autor hinzufügen“, „Kommentare hinzufügen“).
- [x] Editing a value shows Save and Cancel; `↩` saves, `⎋` reverts; `⌘Z` after saving restores the previous value in the file.
- [x] Round trips on fixtures: JPEG title and rating (pixel data unchanged), PDF title/authors/keywords, M4A album and year, Finder tags, Finder comment; the creation date and other xattrs of each file are unchanged.
- [x] A locked file or a file on a read-only volume shows all fields read-only; a failed save names the file and the reason.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests, AppTests/DetailsPaneE2ETests

### PANE-076 · Details pane multiple selection and batch edit (P1)
- [x] Selecting 3 files shows "3 items selected" / „3 Objekte ausgewählt“, the total size and the Date modified range.
- [x] Differing titles show "Multiple values" / „Mehrere Werte“; setting a tag writes it to all 3 files as one undo step.
- [x] A mixed selection (image + PDF) offers only the editable keys both support.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests (multipleItemsShowCountSizeRangeAndCommonValues, editsOfSeveralFilesAreOneJob, imagesAndPDFsOfferDocumentMetadataButNotOtherFiles), ExplorerOperationsTests/PropertyWriterTests

### PANE-077 · Details pane: folder or nothing selected (P1)
- [x] Selecting a local folder shows "Calculating…" and then its size and item count; changing the selection cancels the calculation.
- [x] On a network or network-simulated volume the size row shows a "Calculate" link instead of computing automatically.
- [x] With nothing selected the pane shows the current folder, "%lld items" and "%@ available".
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests, ExplorerFileSystemTests/FolderSizeCalculatorTests

### PANE-078 · Details pane: volume selected (P1)
- [x] Selecting a test disk image volume shows Type "Disk Image", its file system, a capacity bar with "%@ free of %@" and the buttons Eject and Properties….
- [x] A volume more than 90 % full shows a red capacity bar.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests, ExplorerSystemTests/VolumeServiceTests

### PANE-079 · Details pane: Trash items, network hosts (P2)
- [x] A Trash item trashed by MacExplorer shows its Original Location and Date Deleted and a Restore button that puts it back.
- [x] A fake network host shows category, services, IP address and a Connect button.
- [x] Verified by: ExplorerChromeUITests/DetailsPaneTests, ExplorerChromeUITests/DetailsPaneAcceptanceTests

### PANE-080 · Details pane thumbnails of cloud-only files (P1)
- [x] For a dataless fixture file the pane requests only a Quick Look thumbnail; no content read happens (file stays dataless).
- [x] Without a provider thumbnail the file icon with a cloud badge is shown.
- [ ] Verified by: ExplorerPreviewTests/ThumbnailServiceTests; manual: OneDrive online-only photo

**5.6 Preview pane**

### PANE-081 · Preview pane toggle, placement, state (P0)
- [x] `⇧⌘P` and View ▸ Preview Pane toggle the pane; turning it on hides the details pane; the state persists across relaunch.
- [x] Width is clamped to 220–900 pt; new windows use the last width.
- [x] Changing the selection cancels the running render (a slow fake provider observes cancellation) before the next one starts.
- [x] Menu title "Preview Pane" / „Vorschaubereich“.
- [x] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests (toggle, exclusivity, `ui.rightPane`, width), ExplorerPreviewTests/PreviewPaneViewControllerTests (renderer choice, cancellation), ExplorerChromeUITests/WindowPanesTests, AppTests/PreviewE2ETests, ExplorerCommandsTests/ViewCommandHandlerTests

### PANE-082 · Image preview (P0)
- [x] Fixture images in JPEG, PNG, GIF, TIFF (3 pages), HEIC, WebP, AVIF, PSD and DNG each render; an EXIF-rotated JPEG appears upright.
- [x] A 100 × 100 image is not upscaled beyond 100 %; a transparent PNG shows the checkerboard.
- [x] The multi-page TIFF shows "Page 1 of 3" and the stepper reaches page 3.
- [x] Animated GIF plays; double-click opens the image in its default app.
- [x] Verified by: ExplorerPreviewTests/ImagePreviewTests, ExplorerPreviewTests/ImagePreviewGeometryTests

### PANE-083 · Text and source code preview (P0)
- [x] Encoding fixtures are compared character by character with the text view's string (no U+FFFD, no leading U+FEFF); the header of each names plain text as the language.
- [x] `utf8.txt` (UTF-8 without BOM, LF; bytes `47 72 C3 BC C3 9F 65 20 E2 82 AC 0A E6 97 A5 E6 9C AC E8 AA 9E 20 F0 9F 98 80 0A`) shows exactly the two lines „Grüße €“ and „日本語 😀“; the header shows the encoding UTF-8, line endings LF and a line count of 2.
- [x] `utf16le-bom.txt` and `utf16be-bom.txt` (UTF-16 with the BOM `FF FE` / `FE FF`, CRLF, the same two lines) each show exactly „Grüße €“ and „日本語 😀“; the header shows the encoding UTF-16, line endings CRLF and a line count of 2.
- [x] `windows-1252.txt` (no BOM, CR; bytes `47 72 FC DF 65 20 80 0D`) shows exactly the one line „Grüße €“ (0x80 decoded as € U+20AC, not as the ISO-8859-1 control character U+0080); the header shows the encoding Windows-1252, line endings CR and a line count of 1.
- [x] A 45 MB log shows only the first 2 MB and the truncation message with both sizes (en/de).
- [x] A binary file with NUL bytes shows the hex view.
- [x] JSON "Format" pretty-prints; Swift and Python fixtures are syntax-highlighted in light and dark appearance.
- [x] With the pane focused `⌘A` then `⌘C` copies the text, not the file.
- [x] Verified by: ExplorerPreviewTests/TextPreviewTests

### PANE-084 · PDF preview (P0)
- [x] A 12-page PDF shows "Page 1 of 12"; scrolling reaches page 12; text can be selected and copied.
- [x] `⌘F` with the pane focused finds a word in the PDF.
- [x] A password-protected PDF shows the password field and unlocks with the right password; the file's modification date is unchanged afterwards.
- [x] Verified by: ExplorerPreviewTests/PDFPreviewTests

### PANE-085 · Office and iWork preview (P0)
- [x] `.docx`, `.xlsx` (with 2 sheets), `.pptx`, `.pages`, `.numbers`, `.key` and `.rtf` fixtures render in the pane on a machine without Microsoft Office.
- [x] The Excel preview shows sheet tabs and the PowerPoint preview allows moving to slide 2.
- [x] Switching the selection away and back 50 times leaks no `QLPreviewView` instances.
- [x] Verified by: ExplorerPreviewTests/QuickLookPreviewProviderTests, ExplorerPreviewTests/QuickLookPreviewViewTests

### PANE-086 · HTML, MHT and web archive preview (P1)
- [x] An HTML fixture with a script and a remote image renders without running the script and without any network request (checked with a local test server that records hits).
- [x] The banner "Remote content and scripts are blocked in the preview." appears; [Load Remote Content] loads the image.
- [x] A link click does not navigate; `⌘`-click opens the default browser.
- [x] `.webarchive` and `.mht` fixtures render.
- [x] Verified by: ExplorerPreviewTests/WebPreviewTests

### PANE-087 · Video and audio preview (P0)
- [x] MP4, MOV, M4A, MP3, WAV and FLAC fixtures show inline controls and do not start playing by themselves.
- [x] `Space` with the pane focused toggles play/pause; changing the selection stops playback and releases the player.
- [x] An MKV fixture shows "No preview available." with the hint to open it in another app (en/de).
- [x] An MP3 with artwork shows the artwork and title/artist.
- [x] Verified by: ExplorerPreviewTests/MediaPreviewTests, ExplorerPreviewTests/MediaPreviewProviderTests

### PANE-088 · Font preview (P1)
- [x] A `.ttf` fixture shows name, version, copyright, the alphabet and the sample sentence at 12–72 pt; the German UI uses the German sample sentence.
- [x] A `.ttc` offers a face pop-up.
- [x] [Install Font] registers the font for the user; afterwards the button reads "Installed".
- [x] Verified by: ExplorerPreviewTests/FontPreviewTests

### PANE-089 · Email preview (.eml, .emlx, .msg) (P2)
- [x] An `.eml` fixture shows From, To, Cc, Subject, Date, the body and the attachments list; opening an attachment extracts it to a temporary folder.
- [x] The HTML body loads no remote images.
- [x] A `.msg` fixture shows subject, sender and body read-only.
- [x] Verified by: ExplorerPreviewTests/MailPreviewTests

### PANE-090 · Alias, symlink and internet shortcut preview (P1)
- [x] An alias to a PNG previews the PNG with the banner "Alias of %@"; [Show Original] selects the original in its folder.
- [x] A broken symlink shows "The original item can't be found.".
- [x] A `.webloc` shows a link card with the URL and makes no network request.
- [x] A `.lnk` fixture shows "Shortcut to %@" with its target path.
- [x] Verified by: ExplorerPreviewTests/LinkPreviewTests

### PANE-091 · Markdown, SVG, JSON, XML, CSV preview (P1)
- [x] A Markdown fixture with a table and a remote image renders the table and blocks the image.
- [x] "Rendered | Source" switches Markdown, SVG, JSON and XML to the text preview.
- [x] A semicolon-separated CSV is split into the right columns; a 20,000-row CSV shows 10,000 rows and the limit message.
- [x] A binary plist fixture `sample.plist` (`bplist00`, written with `PropertyListSerialization` format `.binary`) whose root dictionary holds `Name` = "Quarterly Report" (string), `Count` = 42 (integer), `Ratio` = 0.5 (real), `Enabled` = true (boolean), `Tags` = ["Red", "Blue"] (array) and `Window` = {`Width` = 800, `Height` = 600} (dictionary) shows an outline with exactly these six top-level keys, each with its type and value (`Ratio` reads "0.5" / „0,5“); expanding `Tags` shows "Red" and "Blue" in this order, expanding `Window` shows `Width` 800 and `Height` 600.
- [x] The same content saved as an XML plist (`plutil -convert xml1`) shows the identical outline; a JSON file shows a collapsible tree.
- [x] Verified by: ExplorerPreviewTests/StructuredPreviewTests

### PANE-092 · 3D model preview (P2)
- [x] `.usdz`, `.stl` and `.3mf` fixtures render and can be rotated by dragging; right-drag and ⇧-drag move, pinch and scroll zoom; [Reset View] restores the initial camera.
- [x] The bar shows "20 × 20 × 10 mm" and "12 triangles · 1 object" for a box fixture (German: „12 Dreiecke · 1 Objekt“, decimal comma).
- [x] With the focus in the preview the arrow keys rotate, ⇧ and the arrow keys move, + and − zoom and 0 resets; F6 leaves the pane. VoiceOver reads the name and the facts and offers the steps as actions.
- [x] A damaged, an empty and a too large model each say so below "No preview available."; a sliced 3MF without a model shows its picture.
- [x] A model format the system cannot load shows "No preview available.".
- [x] Verified by: ExplorerPreviewTests/ModelPreviewTests, ExplorerPreviewTests/ModelPreviewViewTests, ExplorerPreviewTests/PreviewKeyboardTrapTests

### PANE-093 · Archive contents preview (P2)
- [x] A zip fixture with 3 files in 2 folders shows the tree and the totals line.
- [x] [Extract All…] opens the extract dialog for that archive.
- [x] Verified by: ExplorerPreviewTests/ArchivePreviewTests

### PANE-094 · Preview states and messages (P0)
- [x] With nothing selected the pane shows "Select a file to preview." / „Wähle die Datei aus, die in der Vorschau angezeigt werden soll.“.
- [x] An unknown binary type (with rich previews but no renderer) shows "No preview available." / „Keine Vorschau verfügbar.“.
- [x] A throwing fake provider shows the error message naming the previewer and a [Try Again] button.
- [x] A dataless file shows the "stored in %@" message with [Download Now]; a TCC-denied file shows the permission message with [Open Privacy Settings].
- [x] A spinner appears only when loading takes longer than 300 ms.
- [x] Verified by: ExplorerPreviewTests/PreviewStateTests

### PANE-095 · Preview security for downloaded files (P0)
- [x] A quarantined HTML fixture (xattr `com.apple.quarantine` set) shows the warning with [Preview Anyway] and [Open]; Preview Anyway renders it for the session.
- [x] A quarantined PDF and a quarantined JPEG preview without warning.
- [x] With `view.preview.blockDownloadedWebFiles` off the HTML previews without warning.
- [x] After Unblock in Properties the HTML previews immediately.
- [x] Verified by: ExplorerPreviewTests/PreviewProviderRegistryTests, ExplorerPreviewTests/PreviewPaneViewControllerTests

### PANE-096 · "Show preview handlers" option (P2)
- [x] With `view.showRichPreviews` off, a PDF and a text file show only their thumbnail/icon, while a PNG still previews.
- [x] The Settings label reads "Show rich previews in the preview pane" / „Ausführliche Vorschauen im Vorschaubereich anzeigen“; turning it back on restores the PDF and text renderers without relaunch.
- [x] Verified by: ExplorerPreviewTests/PreviewProviderRegistryTests

### PANE-097 · Preview of folders and multiple items (P2)
- [x] A selected folder shows "No preview available." by default and the item count plus a 9-image mosaic with `view.preview.folderContents` on.
- [x] Two selected files show "2 items selected" by default and the focused file with `view.preview.multipleSelection = focusedItem`.
- [x] Verified by: ExplorerPreviewTests/PreviewPaneViewControllerTests

### PANE-098 · Interaction inside the preview (P1)
- [x] Clicking into a text preview gives it a focus ring; `⌘C` then copies text; clicking the item list and pressing `⌘C` copies the file.
- [x] `⎋` in the preview returns focus to the item list.
- [x] Dragging an image out of the preview into a folder creates the image file there.
- [x] Verified by: ExplorerPreviewTests/PreviewPaneViewControllerTests, ExplorerPreviewTests/TextPreviewViewTests, ExplorerPreviewTests/AnimatedImagePreviewTests

### PANE-099 · Preview performance, cancellation, no locking (P0)
- [x] While a text file is shown in the preview, renaming, moving and deleting it succeed immediately.
- [x] After the render finishes, the app holds no open file descriptor on the previewed file (checked with `lsof` in the test).
- [x] On a simulated slow network volume the render shows "Preview is taking too long." after 10 s; a 60 MB file there shows [Load Preview] instead of loading.
- [x] Rapid selection changes over 1,000 files never block the main thread for more than 50 ms.
- [x] Verified by: ExplorerPreviewTests/PreviewProviderRegistryTests, ExplorerPreviewTests/TextPreviewTests, ExplorerPreviewTests/PreviewPaneViewControllerTests

**5.7 Status bar**

### PANE-100 · Status bar visibility (P0)
- [x] `⌘/` hides and shows the status bar in all windows; the state persists (`view.showStatusBar`).
- [x] The View menu item reads "Hide Status Bar" while the bar is shown.
- [x] The status bar's context menu contains exactly the items of Appendix A §5.28.
- [x] Verified by: ExplorerChromeUITests/StatusBarViewTests, ExplorerChromeUITests/WindowPanesTests, ExplorerCommandsTests/ViewCommandHandlerTests, ExplorerCoreTests/ContextMenuLayoutTests

### PANE-101 · Item count (P0)
- [x] A folder with 1 visible item shows "1 item" / „1 Objekt“; with 5 items "5 items" / „5 Objekte“; with 1,234 items "1,234 items" / „1.234 Objekte“.
- [x] Hidden files are not counted until hidden items are shown; an active filter reduces the count.
- [x] In a folder of 20 items, a column filter that leaves 12 shows "12 items (filtered)" / „12 Objekte (gefiltert)“ followed by a clear (×) button; a filter that leaves one item shows "1 item (filtered)" / „1 Objekt (gefiltert)“; the command bar kind filter alone produces the same text.
- [x] Clicking the × button invokes `view.clearFilters` and removes every column filter and the kind filter (same result as View ▸ Filter ▸ Clear All Filters); the segment returns to "20 items" / „20 Objekte“ and the button disappears. Without any filter the button is never shown.
- [x] The × button has the tooltip and VoiceOver label "Clear All Filters" / „Alle Filter löschen“ and can be pressed with the keyboard.
- [x] While a 10,000-item folder loads, the count increases with the batches and ends at 10,000.
- [x] Verified by: ExplorerChromeUITests/StatusBarViewTests, ExplorerChromeUITests/StatusBarAcceptanceTests

### PANE-102 · Selection count and size (P0)
- [x] Selecting files of 1,048,576 + 3,366,912 bytes shows "2 items selected" and "4.21 MB" (en) / „2 Objekte ausgewählt“ and „4,21 MB“ (de).
- [x] Selecting only folders shows the count without a size; a file + folder selection shows only the file's size.
- [x] With `view.sizeUnits = decimal` the same selection shows the decimal formatter's value.
- [x] A selected `.app` shows "Calculating…" and then its recursive size.
- [x] In a folder of 12 `.txt` and 8 `.png` files of 1,024 bytes each, selecting two `.txt` files and one `.png` file and then filtering the Type column to "Text Document" shows "2 items selected" and "2.00 KB" / „2 Objekte ausgewählt“ and „2,00 KB“; the "12 items (filtered)" / „12 Objekte (gefiltert)“ text and its × button appear only in the item-count segment (PANE-101), never in the selection segment. After the × button clears the filters the `.png` stays deselected and the selection segment still reads "2 items selected".
- [x] Verified by: ExplorerCoreTests/SizeFormatterTests, ExplorerChromeUITests/StatusBarViewTests, ExplorerChromeUITests/StatusBarAcceptanceTests

### PANE-103 · View buttons in the status bar (P1)
- [x] The Details button switches to Details (`⌃⇧6` equivalent) and the Large icons button to Large Icons (`⌃⇧2`); the button of the current layout is pressed, in List layout neither is.
- [x] Tooltips show the Windows text plus the effective shortcut, in English and German.
- [x] Both buttons are disabled on Home and in Gallery.
- [x] Verified by: ExplorerChromeUITests/StatusBarViewTests

### PANE-104 · Status bar extras (free space, activity, slider) (P2)
- [x] With `view.statusBar.freeSpace` on (default), the bar shows "%@ available" for the current volume; off hides it.
- [x] A running copy job shows a progress item; clicking it opens the File Operations window.
- [x] With `view.statusBar.iconSizeSlider` on, a slider appears in icon layouts and Gallery and changes the icon size.
- [x] Verified by: ExplorerChromeUITests/StatusBarViewTests, ExplorerBrowserUITests/GalleryViewControllerTests

- [x] PANE-105 → see VIEW-170

**5.8 Properties: framework and file General tab**

### PANE-106 · Opening Properties (P0)
- [x] `⌘I`, `⌥↩` and `⌥`-double-click (Windows preset) open Properties for the selection; the Finder preset's `⌥`-double-click opens and closes the window instead.
- [x] With nothing selected, `⌘I` opens Properties of the current folder.
- [x] Properties is the last item of the file, folder, volume and Trash item context menus (`files.contextMenu.propertiesAtBottom`).
- [x] The File menu item reads "Properties…" / „Eigenschaften …“ (no "Get Info" / „Informationen“).
- [x] Properties on This Mac opens the About This Mac window; on the Trash node it opens Settings ▸ Files ▸ Delete and Trash.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, ExplorerCommandsTests/FileCommandHandlerTests, ExplorerCoreTests/KeyBindingPresetTests, ExplorerCoreTests/ContextMenuLayoutTests, ExplorerDialogsUITests/PropertiesWindowTests

### PANE-107 · Properties window framework (P0)
- [x] A file's window is titled "%@ Properties" / „Eigenschaften von %@“ and has the tabs General, Security, Details, Previous Versions; a folder's adds Sharing and Customize; a volume's has General, Tools, Hardware, Sharing, Security, Previous Versions, Customize.
- [x] Apply is disabled until a change; OK applies and closes; Cancel discards; `↩` = OK, `⎋` = Cancel; `⌘W` with pending changes asks "Discard changes?".
- [x] `⌃⇥`, `⇧⌘]` and `⌘2` switch tabs.
- [x] Opening Properties twice for the same item focuses the existing window; renaming the item in the item list updates the title; deleting it shows "The item no longer exists." and disables Apply/OK.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests

### PANE-108 · Renaming from the General tab (P0)
- [x] Changing the name field and pressing OK renames the file; `⌘Z` in the browser window undoes it.
- [x] Changing the extension shows the OPS-088 alert with the same String Catalog key and text as inline rename (the German text contains „ist die Datei möglicherweise nicht mehr verwendbar“); [Keep “.txt”] applies the new base name with the old extension; `⎋` returns to the name field.
- [x] An invalid or conflicting name is rejected with the same messages as inline rename.
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests

### PANE-109 · Type of file and icon (P0)
- [x] A `.txt` file shows "Type of file: Plain Text Document (.txt)" (de „Dateityp: Reines Textdokument (.txt)“ or the system's German type name plus "(.txt)").
- [x] An extensionless file shows "File" / „Datei“; a folder shows "Type: Folder" / „Typ: Ordner“.
- [x] The rows appear in the order Type of file, Opens with, Location, Size, Size on disk, Created, Modified, Accessed, Attributes.
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests

### PANE-110 · Opens with and Change… (P0)
- [x] The row shows the default app for the file; Change… lists the capable apps plus "Other…".
- [x] Choosing an app without "Only for this file" changes the default for the whole type (`NSWorkspace.urlForApplication(toOpen:)` on a second file of the type returns the new app).
- [x] With "Only for this file" only that file's default changes.
- [ ] Verified by: ExplorerSystemTests/ApplicationServiceTests; manual: change .txt default app and restore it

### PANE-111 · Location (P0)
- [x] The Location row shows the full POSIX path of the parent folder, selectable and copyable.
- [x] An item opened from Home ▸ Recent shows its real folder.
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests

### PANE-112 · Size and Size on disk (P0)
- [x] A 1,573,376-byte file shows "1.50 MB (1,573,376 bytes)" / „1,50 MB (1.573.376 Bytes)“.
- [x] Size on disk equals `totalFileAllocatedSize`; for a file compressed with `ditto --hfsCompression` it is smaller than Size.
- [x] A 1-byte file shows "1 byte" (singular) and a 0-byte file "0 bytes".
- [x] Verified by: ExplorerCoreTests/SizeFormatterTests, ExplorerDialogsUITests/PropertiesModelTests

### PANE-113 · Created, Modified, Accessed (P0)
- [x] Dates use the long format with weekday and seconds in the current locale (en_US and de_DE fixtures).
- [x] "More dates" reveals Date added, Date last opened and Date attributes changed.
- [x] Verified by: ExplorerCoreTests/DateFormatterStyleTests, ExplorerDialogsUITests/PropertiesModelTests

### PANE-114 · Attributes Read-only and Hidden (P0)
- [x] Checking Read-only and OK sets the Locked flag (`isUserImmutable == true`); the file then cannot be renamed from the item list.
- [x] Checking Hidden sets `UF_HIDDEN`; for `.env` the Hidden box is checked, disabled and explains the leading period.
- [x] For a folder, the Read-only box is tri-state and applying a change asks Confirm Attribute Changes.
- [x] Labels read "Read-only" / „Schreibgeschützt“ and "Hidden" / „Versteckt“ with the Locked help text.
- [x] Verified by: ExplorerOperationsTests/AttributeJobTests, ExplorerDialogsUITests/PropertiesModelTests

### PANE-115 · Advanced Attributes: archive and index (P2)
- [x] Unchecking "Include in Time Machine backups" sets `isExcludedFromBackup` on OK.
- [x] On an external test volume, unchecking "Allow Spotlight to index this folder" creates `.metadata_never_index` in the folder; on the startup volume the Spotlight Settings link is shown instead.
- [x] Verified by: ExplorerOperationsTests/AttributeJobTests

### PANE-116 · Advanced Attributes: compress contents (P2)
- [x] Checking "Compress contents" on a 10 MB text file on APFS sets `UF_COMPRESSED`, keeps the content byte-identical and reduces Size on disk.
- [x] Unchecking decompresses; on an exFAT test volume the box is disabled.
- [x] Verified by: ExplorerOperationsTests/CompressionJobTests

### PANE-117 · Advanced Attributes: encrypt contents (EFS) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "FileVault / encrypted APFS volumes and Create Encrypted Disk Image…".
- [x] The Encrypt box is disabled and states the volume's encryption status; [Create Encrypted Disk Image…] creates an AES-256 image after a password prompt.
- [ ] Verified by: ExplorerDialogsUITests/AdvancedAttributesSheetTests; manual: create an encrypted image and mount it

### PANE-118 · Security: Unblock (quarantine) (P1)
- [x] A quarantined fixture shows the Security text and the Unblock / „Zulassen“ check box plus the Where from row; unquarantined files show neither.
- [x] Applying Unblock removes `com.apple.quarantine` at once.
- [x] For a quarantined `.app` a warning is shown before the change is applied.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests, ExplorerDialogsUITests/PropertiesModelTests, ExplorerOperationsTests/PropertyWriterTests

### PANE-119 · Mac General extras (Get Info parity) (P1)
- [x] The Tags field adds and removes Finder tags on OK (checked with `tagNames`).
- [x] "Hide extension" toggles `hasHiddenExtension`; "Stationery pad" sets the Finder flag.
- [x] For an app bundle, More Info shows Version, Copyright and Architecture ("Universal" for a universal fixture).
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests, ExplorerOperationsTests/PropertyWriterTests

**5.9 Properties: Security tab**

### PANE-120 · Security tab (basic view) (P1)
- [x] For a file with mode 0640 and an ACL allow entry for a test user, the default table lists owner (Read & Write), group (Read only), everyone (No Access) and the ACL user.
- [x] The Windows-style view shows the same principals and maps rwx/ACL rights to Full control, Modify, Read & execute, Read, Write, Special per the mapping table (unit-tested for every POSIX mode 000–777).
- [x] List folder contents appears only for folders.
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests.accessSummariesFollowWindows, ExplorerFileSystemTests/ItemAttributesTests, ExplorerDialogsUITests/SecurityTabTests

### PANE-121 · Edit permissions (P1)
- [x] Adding a user via the picker and giving Read only writes an ACL entry that `ls -le` shows after OK.
- [x] Removing a principal removes its entry; the owner cannot be removed.
- [x] "Apply to Enclosed Items…" on a folder with 100 files applies the change to all of them with progress.
- [x] Changes on a file not owned by the user ask for administrator authentication.
- [ ] Verified by: ExplorerOperationsTests/PermissionsJobTests; manual: edit permissions of a root-owned test folder

### PANE-122 · Advanced Security: owner (P2)
- [x] Changing the owner asks for administrator authentication and then sets the new owner (`stat` check).
- [x] With "Replace owner on subcontainers and objects" every descendant gets the new owner; symlinks themselves are changed, not their targets.
- [x] Changing the group to one of the user's own groups works without authentication.
- [ ] Verified by: ExplorerOperationsTests/PrivilegedExecutorTests; manual: take ownership of a test folder

### PANE-123 · Advanced Security: entries and inheritance (P2)
- [x] An inherited entry shows "Inherited from" with the parent path; each of the seven "Applies to" values round-trips through the entry editor to the matching ACL flags.
- [x] "Disable inheritance" offers Convert and Remove; Convert turns inherited entries into explicit ones.
- [x] The entry editor lists the 14 rights with the German Windows labels in German (e.g. „Vollzugriff“, „Besitz übernehmen“).
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests, ExplorerDialogsUITests/SecurityTabTests (advancedSecurityShowsPOSIXAndACLEntries, entryEditorMapsTheFourteenRightsAndAppliesTo)

### PANE-124 · Advanced Security: Effective Access (P2)
- [x] For a test user denied write by an ACL entry, Effective Access shows Write ✗ with "Limited by: ACL".
- [x] A locked file shows Delete ✗ "Limited by: Locked"; `/System/Library` shows write ✗ "System Integrity Protection".
- [x] The TCC footnote is shown.
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests.effectiveAccessRulesForOtherUsers, ExplorerDialogsUITests/SecurityTabTests.effectiveAccessNamesTheLimits, ExplorerDialogsUITests/EffectiveAccessAcceptanceTests

### PANE-125 · Advanced Security: Auditing (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "none in the file manager (per-object auditing does not exist on macOS)".

- [ ] PANE-126 → see DEV-162

**5.10 Properties: Details, Previous Versions and other file tabs**

### PANE-127 · Details tab property list (P1)
- [x] A JPEG fixture shows the headings Description, Origin, Image, Camera, GPS, File, macOS in this order with the values of Appendix C (e.g. "1/250 sec.", "50 mm", "48; 8; 12.35 N").
- [x] "More (Spotlight)" lists additional `kMDItem*` attributes on an indexed volume.
- [x] `⌘C` on two selected rows copies "Property: Value" lines.
- [x] The "Remove Properties and Personal Information" link opens PANE-129's sheet.
- [x] Verified by: ExplorerDialogsUITests/DetailsTabTests, ExplorerSearchTests/MetadataProviderTests

### PANE-128 · Editing in the Details tab (P1)
- [x] Editing the title of a PDF and pressing OK writes it (PDFKit read-back); Cancel writes nothing.
- [x] Year "20x6" and # "3/x" are rejected with an inline message.
- [x] Values of an unsupported format are read-only.
- [x] Verified by: ExplorerDialogsUITests/DetailsTabTests, ExplorerOperationsTests/PropertyWriterTests

### PANE-129 · Remove Properties and Personal Information (P2)
- [x] "Create a copy with all possible properties removed" on `photo.jpg` creates `photo - Copy.jpg` (de „photo - Kopie.jpg“) without EXIF/GPS/XMP and leaves the original unchanged.
- [x] Removing only GPS and Where from from a JPEG leaves other EXIF values intact.
- [x] A multi-file removal is one undo step.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests

### PANE-130 · Previous Versions tab (P2)
- [x] A document with two `NSFileVersion` versions lists both with dates; Restore asks the confirmation and replaces the file; Restore To… copies the version to a chosen folder.
- [x] A file without versions shows "There are no previous versions available." / „Es sind keine Vorgängerversionen verfügbar.“.
- [x] Open opens a read-only copy; the original is unchanged.
- [ ] Verified by: ExplorerSystemTests/FileVersionServiceTests, ExplorerDialogsUITests/PreviousVersionsTabTests; manual: Time Machine backup disk with an older version

### PANE-131 · Restore Previous Versions command (P2)
- [x] The command opens Properties with the Previous Versions tab selected.
- [x] For a file whose probe found no versions the item is disabled.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests

### PANE-132 · Digital Signatures (Signature tab) (P2)
- [x] The Signature tab appears for `/System/Applications/Calculator.app` and not for a text file.
- [x] A Developer ID-signed fixture app shows signer, team ID, timestamp and "This signature is valid."; an ad hoc-signed binary shows the ad hoc flag.
- [x] [Show Certificate…] opens the certificate sheet.
- [x] Verified by: ExplorerDialogsUITests/SignatureTabTests

### PANE-133 · Compatibility tab (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "architectures and Rosetta hint in General ▸ More Info".

### PANE-134 · Custom tab (Office custom properties) (P2)
- [x] A `.docx` fixture with two custom properties shows them under "Custom" / „Benutzerdefiniert“ in the Details tab, read-only.
- [x] The custom values cannot be edited (no text field on double-click) and files without `docProps/custom.xml` show no "Custom" heading.
- [x] Verified by: ExplorerSearchTests/MetadataProviderTests

**5.11 Properties: folders and multiple items**

### PANE-135 · Folder General tab (Contains, live) (P0)
- [x] For a generated tree of 1,000 files in 50 folders the tab ends with "Contains: 1,000 Files, 50 Folders" / „Enthält: 1.000 Dateien, 50 Ordner“ and the exact byte sum.
- [x] While counting, the values increase and a spinner is visible; closing the window stops the calculation (no further CPU use by the calculator).
- [x] A hard-linked file is counted once; a symlink to a large folder adds nothing; an `.app` counts as one file but adds its inner size.
- [x] An unreadable subfolder produces "Some items couldn't be read." without aborting.
- [x] Verified by: ExplorerFileSystemTests/FolderSizeCalculatorTests, ExplorerDialogsUITests/PropertiesModelTests

### PANE-136 · Confirm Attribute Changes (P1)
- [x] Hiding a folder asks the question with the two options (en/de); "this folder only" hides only the folder.
- [x] "this folder, subfolders and files" hides every descendant with a progress display.
- [x] A locked child produces the error with Ignore, Ignore All, Try Again, Cancel; Ignore All finishes the rest.
- [x] Locking processes children before parents and unlocking parents before children (order asserted in the test).
- [x] Verified by: ExplorerOperationsTests/AttributeJobTests

### PANE-137 · Sharing tab (network sharing) (P2)
- [x] With fake `sharing -l` output the tab shows "Shared" and the `smb://<LocalHostName>.local/<share>` path with a copy button; otherwise "Not Shared".
- [x] With File Sharing off the tab shows the notice and a button that opens the Sharing settings.
- [x] Advanced Sharing… with "Share this folder" invokes the privileged `sharing -a` command with the chosen share name.
- [ ] Verified by: ExplorerDialogsUITests/SharingTabTests; manual: share a test folder and connect from another Mac

### PANE-138 · Customize: Optimize this folder for (P1)
- [x] Choosing Pictures and OK switches the folder to the Pictures template's layout and columns; the choice survives relaunch and wins over automatic detection.
- [x] With "Also apply this template to all subfolders", a subfolder opened afterwards uses the Pictures template.
- [x] The pop-up values read General items · Documents · Pictures · Music · Videos / Allgemeine Objekte · Dokumente · Bilder · Musik · Videos.
- [x] Verified by: ExplorerStoresTests/ViewSettingsStoreTests, ExplorerDialogsUITests/CustomizeTabTests

### PANE-139 · Customize: folder picture (P2)
- [x] Choosing an image and OK shows it on the folder's thumbnail in Large icons and on its Home tile; Restore Default removes it.
- [x] The chosen picture is stored per folder (`folderPicture` in `ViewSettingsStore`) and survives a relaunch; Cancel leaves the folder unchanged.
- [x] Verified by: ExplorerDialogsUITests/CustomizeTabTests, ExplorerPreviewTests/ThumbnailServiceTests

### PANE-140 · Customize: folder icon (P1)
- [x] Choosing an image as icon and OK makes `NSWorkspace.icon(forFile:)` of the folder return the custom icon (visible in Finder too); Restore Default removes the `Icon\r` file.
- [x] The Symbols source composites the chosen symbol and tint onto the folder template.
- [x] Without write access the button is disabled with an explanation.
- [ ] Verified by: ExplorerDialogsUITests/CustomizeTabTests; manual: check the icon in Finder

### PANE-141 · Location tab of known folders (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "read-only iCloud Desktop & Documents status row with a link to iCloud settings".
- [x] Properties of `~/Documents` show the iCloud Desktop & Documents row with the correct On/Off state and no Location tab.
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests

### PANE-142 · Multiple-item Properties (General) (P0)
- [x] Selecting 2 files and 1 folder and pressing `⌘I` opens one window titled with the item names, showing "2 Files, 1 Folder" / „2 Dateien, 1 Ordner“ (plural-correct) and the summed live size.
- [x] Three `.txt` files show "Type: All of type Plain Text Document"; mixed types show "Multiple types"; files from two folders show "Various folders".
- [x] With one hidden and one visible file the Hidden box is in the mixed state; checking it hides both on OK.
- [x] Verified by: ExplorerDialogsUITests/PropertiesModelTests, ExplorerDialogsUITests/PropertiesWindowTests

### PANE-143 · Multiple-item Details tab (P1)
- [x] Two JPEGs with different titles show "Multiple values"; setting the title writes it to both as one undo step.
- [x] A per-file failure (one file locked) is listed by name and the other file is still written.
- [x] Verified by: ExplorerDialogsUITests/DetailsTabTests, ExplorerOperationsTests/PropertyWriterTests

**5.12 Properties: volumes**

### PANE-144 · Volume General tab (P0)
- [x] For a test disk image the tab shows Type "Disk Image", its file system, Used/Free/Capacity with exact bytes and adaptive values that add up (used + free = capacity).
- [x] The donut segments match the numbers; VoiceOver reads "Used %@ of %@".
- [x] Editing the label and OK renames the volume (mount point name changes).
- [x] The purgeable row appears only when purgeable space is non-zero; the Mount point row shows `/Volumes/<name>`.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerDialogsUITests/VolumePropertiesTests

### PANE-145 · Volume cleanup and storage details (P2)
- [x] [Details…] opens System Settings ▸ General ▸ Storage.
- [x] [Clean Up…] opens the DEV-021 Clean Up sheet for this volume (its Trash, MacExplorer caches, user caches, large files and old Downloads, each with its size); nothing is deleted without an explicit action.
- [x] Verified by: ExplorerDialogsUITests/VolumePropertiesTests

### PANE-146 · Volume compression and indexing (P2)
- [x] The indexing row shows the state reported by `mdutil -s` for the volume.
- [x] Turning indexing off on an external test volume without admin writes `.metadata_never_index` at its root and shows the next-mount note.
- [x] No compression check box is present.
- [x] Verified by: ExplorerDialogsUITests/VolumePropertiesTests

- [x] PANE-147 → see DEV-019 (S.M.A.R.T. status: DEV-022)

### PANE-148 · Tools: optimize and defragment (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "informational row: macOS optimizes drives automatically, media type and TRIM support".
- [x] The Tools tab shows the media type (SSD/HDD) and TRIM support of the volume's disk.
- [x] Verified by: ExplorerDialogsUITests/VolumePropertiesTests

- [x] PANE-149 → see DEV-022

### PANE-150 · Quota tab (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "read-only APFS volume quota/reserve row in General".
- [x] An APFS test volume created with a quota shows the quota row; volumes without quota show none.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests

### PANE-151 · ReadyBoost tab (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "none (memory management is automatic)".

### PANE-152 · Volume Sharing, Security, Previous Versions, Customize (P2)
- [x] A volume's Properties contain Sharing, Security, Previous Versions and Customize tabs using the folder components on the mount point.
- [x] An exFAT test volume has no Security tab.
- [x] Setting a custom icon on an APFS test volume writes `.VolumeIcon.icns`.
- [x] Verified by: ExplorerDialogsUITests/VolumePropertiesTests

### PANE-153 · Network volume properties (P2)
- [x] A mounted SMB share shows Type "Network Volume", the server URL, "Connected as", the protocol line and [Disconnect].
- [x] [Disconnect] unmounts the share and closes the window.
- [ ] Verified by: ExplorerSystemTests/VolumeServiceTests; manual: connect to an SMB share on a NAS

**5.13 Properties: aliases, links and special locations**

### PANE-154 · Alias tab (shortcut properties) (P1)
- [x] An alias's Alias tab shows "Kind: Alias" and the original's path; [Select New Original…] retargets it (resolving now yields the new item).
- [x] A symlink's editable Target is re-created on OK; a relative target stays relative (`readlink` check).
- [x] A `.lnk` fixture shows the read-only Windows Shortcut tab with target and arguments.
- [x] Verified by: ExplorerDialogsUITests/AliasTabTests, ExplorerFileSystemTests/LinkResolverTests

- [x] PANE-155 → see NAV-125 (titles, navigation and selection; aliases: DEV-177; broken aliases: DEV-178)
- [ ] PANE-155 alias remount rule: `⌥⌘R` on an alias whose original lies on an unmounted SMB share first remounts the share (system authentication UI), then navigates to the original's folder and selects it; if the mount is cancelled or fails, the tab does not navigate. Verified by: ExplorerCommandsTests/FileCommandsTests (fake mounter); manual: alias to a file on a NAS share after ejecting the share

### PANE-156 · Change icon of an alias (P2)
- [x] Changing the icon of an alias changes only the alias file's icon; the original keeps its icon; Restore Default removes the custom icon.
- [x] The Alias tab's [Change Icon…] opens the same icon sheet as PANE-140 (Images, Symbols, Emoji, Apps, Paste).
- [x] Verified by: ExplorerDialogsUITests/AliasTabTests

### PANE-157 · Run as administrator (shortcut) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "none; administrator rights are requested per operation".

### PANE-158 · Internet shortcut Link tab (P2)
- [x] Editing the URL of a binary `.webloc` and OK keeps the binary plist format and the new URL reads back.
- [x] An invalid URL disables Apply with "Enter a valid URL." / „Gib eine gültige URL ein.“.
- [x] No network request happens until [Load Icon] is clicked.
- [x] Verified by: ExplorerDialogsUITests/LinkTabTests

- [x] PANE-159 → see DEV-178
- [x] PANE-160 → see DEV-101

### PANE-161 · Trash item Properties (P1)
- [x] Properties of an item trashed by MacExplorer shows Origin (original folder) and Deleted date; the name is read-only.
- [x] [Restore] moves the item back to the origin and closes the window; if the origin folder was deleted, the app asks and re-creates it.
- [x] An item with unknown origin shows "Origin: Unknown" and offers Restore To… instead.
- [x] Double-click on a Trash item opens this window (default `files.trash.doubleClick`).
- [x] Verified by: ExplorerFileSystemTests/TrashInventoryTests, ExplorerDialogsUITests/TrashItemPropertiesTests, ExplorerCommandsTests/OpenCommandsTests, ExplorerOperationsTests/RestoreJobTests

### PANE-162 · This Mac Properties (P2)
- [x] The window shows computer name, model, chip, memory, startup disk, uptime and macOS version; the serial number is hidden until clicked.
- [x] [Copy] puts all shown values (including the serial only if revealed) on the pasteboard as text.
- [x] Group titles appear in English and German.
- [x] Verified by: ExplorerDialogsUITests/AboutThisMacWindowTests

### PANE-163 · Network Properties (P2)
- [x] Properties on the Network node and `network.settings` open System Settings ▸ Network and change nothing in MacExplorer.
- [x] No MacExplorer Properties window opens for the Network node; the Network node context menu item reads "Network Settings…" / „Netzwerkeinstellungen …“.
- [x] Verified by: ExplorerCommandsTests/NetworkCommandsTests (fake `SystemLinks` records the URL)

### PANE-164 · Library Properties (P2)
- [x] Adding a folder to a library, marking it as save location and OK updates the library's contents and its save location.
- [x] "Size of files in library" equals the sum of the locations' sizes.
- [x] Unchecking "Shown in navigation pane" removes the library from the tree.
- [x] Verified by: ExplorerStoresTests/LibraryStoreTests, ExplorerDialogsUITests/LibraryPropertiesWindowTests

**5.14 Cross-cutting concerns for the panes**

### PANE-165 · Localization of pane strings and formats (P0)
- [x] `make l10n-check` passes for all pane strings: every key has an English and a German value, placeholders match, no unused keys.
- [x] Running AppTests with `-AppleLanguages (de)` shows no English string in the navigation pane, Home, Gallery, details pane, preview pane, status bar and every Properties tab (snapshot review).
- [x] Plural variants are correct for 0, 1, 2 and 1,234 in both languages ("0 items" / „0 Objekte“, "1 item" / „1 Objekt“).
- [x] With pseudo-localization (double length) no pane label overlaps or is clipped without a tooltip; with forced right-to-left the Gallery scrubber and the pane order mirror.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationE2ETests, `make snapshots`

- [ ] PANE-166 → see DEV-200

### PANE-167 · Accessibility of panes and dialogs (P1)
- [x] `performAccessibilityAudit()` reports no issues for the navigation pane, Home, Gallery, details pane, preview pane, status bar and each Properties tab.
- [x] Every Properties tab can be operated with the keyboard alone (Full Keyboard Access on): reach every control, change it, press OK.
- [x] VoiceOver reads the rating control as adjustable with "3 stars" / „3 Sterne“ and the capacity donut with "Used %@ of %@".
- [x] With Increase Contrast, Reduce Transparency and Reduce Motion on, panes use opaque backgrounds, stronger separators and no animations.
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneAccessibilityTests, ExplorerBrowserUITests/HomeViewControllerTests, ExplorerBrowserUITests/GalleryViewControllerTests, ExplorerPreviewTests/PreviewPaneAccessibilityTests, ExplorerDialogsUITests/PropertiesAccessibilityTests, ExplorerDialogsUITests/DetailsTabTests, ExplorerDialogsUITests/VolumePropertiesTests, ExplorerCoreTests/ValueFormatterTests, ExplorerDesignTests/AccessibilityEnvironmentTests; manual: VoiceOver walkthrough of Home and Properties

### PANE-168 · Terminology (Windows vs Mac wording) (P1)
- [x] Settings contains no terminology switch.
- [x] The glossary test finds none of the banned variants („Element“, „Informationen“ for Properties, "Get Info") in the pane and Properties catalogs.
- [x] The ⌘I menu item reads "Properties…" / „Eigenschaften …“ with U+00A0 before the ellipsis in German.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests

### PANE-169 · Order and folding of the sections (P1)
- [ ] With default settings Workspaces and Servers are the last rows of the pane, below the Trash, and folded, with lines, with headings, with Show All Folders and in the Windows 10 layout.
- [ ] Dragging a heading shows the insertion line only between sections and moves the section with its rows; a drop at its own place changes nothing. With *Lines* only Workspaces and Servers can be dragged.
- [ ] A dragged heading never pins, moves or copies anything; a dragged pin, server or file never moves a section.
- [ ] Move Up and Move Down are disabled at the ends and skip hidden and empty sections, which keep their place. VoiceOver has them as actions and announces the new position.
- [ ] The order is the same in all windows at once, survives a relaunch, is exported with the settings and is reset by Restore Default Section Order.
- [ ] A name of a newer version stays in the setting; a missing section appears at its default place.
- [ ] Folding is the same in every tab and window and survives a relaunch; unfolding by a dragged item or by Expand to Current Folder is not saved.
- [ ] Saving a workspace and adding a server or group unfold their section; the + button works while Servers is folded.
- [ ] Folders dropped between pins are pinned at the right place for every order of the sections.
- [ ] Verified by: ExplorerCoreTests/NavigationSectionOrderTests, ExplorerModelTests/NavigationSectionsTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneSectionsTests, ExplorerCommandsTests/ReorderCommandsTests, ExplorerDialogsUITests/SettingsNavigationSectionsTests


## 6. Search and filtering

Acceptance criteria for PLAN.md §6.6. Test suites follow `<Package>Tests/<Component>Tests` and `AppTests/<Scenario>E2ETests`; Spotlight integration tests create fixtures in an indexed temporary folder under the home directory, run `mdimport` on them and skip (reported as skipped, not passed) when `mdutil -s /` reports indexing disabled. No test touches the user's real Trash, history or settings.

### SRCH-001 · Search box in the navigation bar (P0)
- [x] Every browser window shows exactly one search field per tab at the trailing end of the navigation bar, right of the address bar, with a draggable splitter; dragging changes the width within 140–600 pt and a new window opens with the last width (`ui.searchField.width`).
- [x] With default settings the placeholder in ~/Documents reads "Search Documents" (en) and „Dokumente durchsuchen“ (de); with `search.defaultScope = thisMac` it reads "Search This Mac" / „Diesen Mac durchsuchen“; in the Trash "Search Trash" / „Papierkorb durchsuchen“; the field's accessibility label equals the placeholder.
- [x] The × button appears only while the field contains text; the system recents menu never appears.
- [x] Below 140 pt available width the field collapses to a magnifier button; clicking it or pressing ⌘F expands it and focuses it.
- [x] In the Network page the field filters the listed hosts by name without recursion.
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests, AppTests/SearchE2ETests (placeholder per location in en and de with `-AppleLanguages (de)`).

### SRCH-002 · Focus the search box (P0)
- [x] ⌘F (and F3 with standard function keys) focuses the active tab's search field and selects its entire text; pressing ⌘F again while it is focused re-selects the text.
- [x] Edit ▸ Find ▸ Find… / Bearbeiten ▸ Suchen ▸ Suchen … exists with ⌘F shown; ⌘E performs Eject, not search.
- [x] Typing after ⌘F replaces the previous query.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, AppTests/SearchE2ETests (key events through `NSApp.sendEvent`).

### SRCH-003 · Typing behaviour: live results and Enter (P0)
- [x] With `search.resultsWhileTyping = true` the search starts 250 ms (±50 ms) after the last keystroke, and a keystroke within that interval cancels the pending run (only one query executes for "report" typed quickly).
- [x] With the setting off, typing shows only the suggestion drop-down and the item list is unchanged until ↩ is pressed.
- [x] While typing in the This Mac scope, a 1-character query does not run; ↩ runs it anyway.
- [x] Deleting all text ends the search and restores the searched folder.
- [x] Settings ▸ Search ▸ While typing shows "Show results as I type" / „Ergebnisse während der Eingabe anzeigen“.
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests (injected clock), AppTests/SearchE2ETests.

### SRCH-004 · Clear button and Esc sequence (P0)
- [x] With the drop-down open, the first ⎋ closes only the drop-down; the next ⎋ clears the text and restores the pre-search folder with its previous selection and scroll position; a further ⎋ moves focus to the item list.
- [x] Clicking × clears the text and closes the search identically.
- [x] After closing, Back does not return to the closed search's pre-search folder twice (no extra history entry).
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests, AppTests/SearchE2ETests.

### SRCH-005 · Keyboard navigation between box, drop-down and list (P1)
- [x] ↓ in the empty field opens recent searches and highlights the first row; ↑ on the first row returns the caret to the text.
- [x] ↩ on a history row runs that query; ↩ on a file row opens the file; ⇥ from the field focuses the item list and ⇧⇥ returns.
- [x] The drop-down is at least 320 pt wide and never narrower than the field.
- [x] VoiceOver reads the drop-down as a list named "Suggestions" / „Vorschläge“ and speaks each highlighted row.
- [ ] Verified by: ExplorerChromeUITests/WindowAcceptanceTests, ExplorerChromeUITests/SearchFieldControllerTests, manual: VoiceOver on, type "re", press ↓ twice and listen.

### SRCH-007 · Per-tab search and history entry (P0)
- [x] Two tabs with different queries keep their own query, results, selection and scroll position when switching between them.
- [x] Committing a search adds exactly one history entry; editing the query and committing again replaces that entry (Back goes to the searched folder, not to the earlier query).
- [x] Back returns to the folder with its selection; Forward shows the results immediately from the snapshot.
- [x] The breadcrumb ends with "Search Results in Documents" / „Suchergebnisse in Dokumente“ with a magnifier icon; the tab and window title read "report – Search Results in Documents" / „report – Suchergebnisse in Dokumente“.
- [x] Quitting and relaunching with session restore restores a search tab with its query and scope.
- [x] Verified by: ExplorerModelTests/SearchSessionTests, ExplorerCoreTests/NavigationHistoryTests, AppTests/SearchE2ETests.

### SRCH-008 · Coloured recognised keywords (P2)
- [x] In "kind:document report", `kind:` is drawn with `NSColor.linkColor` and "report" in the normal text colour; in "foo:bar" the prefix `foo:` is drawn with `secondaryLabelColor`.
- [x] With German UI, `größe:` and `UND` are coloured; with `search.colorFilters = false` nothing is coloured.
- [x] Copying the field text yields plain text without attributes.
- [x] Verified by: ExplorerChromeUITests/ChromeLogicTests.

### SRCH-009 · Text editing in the search box (P0)
- [x] With files selected and the search field focused, ⌘C copies the field's selected text, not the files; ⌘V pastes text into the field; no file operation starts.
- [x] Pasting "a\nb\tc" results in the field text "a b c".
- [x] ⌥⌫ deletes the previous word; ⌘Z undoes the last edit.
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests, AppTests/SearchE2ETests (private pasteboard).

### SRCH-010 · Default scope: current folder and subfolders (P0)
- [x] On a fresh install, searching "report" in a fixture folder finds matches in the folder and in nested subfolders three levels deep, including a folder named "report".
- [x] A `.app` package in the fixture is returned as one item; files inside it are not returned while *System Files* is off.
- [x] The scope bar preselects the "“<Folder>”" segment.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests, ExplorerSearchTests/CrawlerBackendTests, AppTests/SearchE2ETests.

### SRCH-011 · Current folder only (P1)
- [x] Choosing "“Fixture” only" / „Nur „Fixture““ re-runs the query and returns only direct children.
- [x] A `content:` query with this scope in an indexed folder returns only direct children that contain the term.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests, ExplorerSearchTests/SpotlightBackendTests, ExplorerSearchTests/SpotlightIntegrationTests.

### SRCH-012 · This Mac (This PC) (P0)
- [x] ⌥⌘F runs the current query over This Mac; matches outside the current folder appear.
- [x] A file on the boot volume appears once, not twice via `/System/Volumes/Data`.
- [x] With a test disk image whose indexing is off (`mdutil -i off`), its matching file appears while `search.thisMacIncludesNonIndexedDrives = true` and does not appear when it is false.
- [x] Network volumes are not searched in This Mac scope.
- [ ] Verified by: ExplorerSearchTests/SearchPlannerTests, ExplorerSearchTests/SpotlightIntegrationTests, manual: mount a non-indexed test image and search This Mac.

### SRCH-013 · Search Again In (P1)
- [x] The menu lists, in order: This Mac, Home, iCloud Drive (if present), each mounted volume, Libraries (only when shown), separator, File Contents, Internet, separator, Custom….
- [x] Custom… accepts several folders and the results contain matches from each chosen folder only.
- [x] Internet opens the default browser with `search.webSearchURL` where `%@` is the percent-encoded query; the URL never contains a local path.
- [x] Choosing an item creates a new history entry; Back returns to the previous scope's results.
- [x] Verified by: ExplorerChromeUITests/SearchScopeBarTests, ExplorerCommandsTests/SearchCommandHandlerTests (URL built without opening a browser).

### SRCH-014 · Home search (P1)
- [x] Searching from Home never starts the crawler (backend log shows Spotlight only).
- [x] Results show the Location column and group Favorites and Recent items before other results.
- [ ] A not-downloaded iCloud Drive item matching the query appears (manual: iCloud Drive with an evicted file).
- [x] Placeholder "Search Home" / „Start durchsuchen“.
- [ ] Verified by: ExplorerSearchTests/SearchPlannerTests.homeIsIndexOnly, ExplorerModelTests/SearchSessionTests.homeSearchesListFavoritesAndRecentFilesFirst, ExplorerModelTests/SearchAcceptanceTests.homeResultsShowTheLocationColumnInsteadOfFolder, ExplorerCoreTests/SearchScopeResolverTests, manual: evicted iCloud file found from Home.

### SRCH-015 · Library search (P2)
- [x] A library with two roots returns matches from both roots and none from outside.
- [x] A non-indexed root of the library is crawled while the indexed root uses Spotlight (sub-plan inspection).
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests.

### SRCH-016 · Network locations (P1)
- [x] On an SMB share without server search, a name search finds a file two levels deep and shows the non-indexed notice.
- [x] The status shows "Searching network location…" / „Netzwerkort wird durchsucht …“ and Stop ends the crawl within 1 s.
- [x] The crawler never runs more than 2 concurrent directory reads on a network volume (instrumented test).
- [ ] Verified by: ExplorerSearchTests/CrawlerBackendTests (latency-injected fake file system), manual: search on an SMB share from a Mac and a NAS.

### SRCH-017 · Search inside archives (P1)
- [x] With *Zipped (Compressed) Folders* on, a fixture zip containing `sub/invoice.pdf` yields a result "invoice.pdf" with Folder "archive.zip/sub"; with the option off it does not.
- [x] Opening the result opens the archive's folder view with the entry selected.
- [x] An archive with 100,001 entries and an encrypted-names archive are skipped, and "Some archives couldn't be searched." / „Einige Archive konnten nicht durchsucht werden.“ appears.
- [x] tar.gz and 7z fixtures are searched the same way.
- [x] Verified by: ExplorerSearchTests/ArchiveSearchProviderTests, AppTests/SearchE2ETests.

### SRCH-018 · Search in Trash, Recent and Gallery (P2)
- [x] In a fake Trash root, searching an item's original name finds it; trashed items never appear in a This Mac search.
- [x] In Home ▸ Recent the search filters only recent items; in Gallery only images and videos of the collection folders.
- [x] Without Full Disk Access the Trash search shows the Full Disk Access hint instead of an error.
- [x] Verified by: ExplorerModelTests/SearchAcceptanceTests.

### SRCH-019 · Search in system file dialogs (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Services ▸ Search in MacExplorer, the App Intent and macexplorer://search URLs".
- [ ] Verified by: manual: review docs/FEATURES.md and the user guide's limitations section.

### SEARCH-G001 · "When performing a search" setting (default search scope) (P1)
- [x] Settings ▸ Search ▸ Search scope shows the pop-up with the three items in the order Search This Mac, Search the Current Folder, Use the Previous Search Scope (de: Diesen Mac durchsuchen, Aktuellen Ordner durchsuchen, Letzten Suchbereich verwenden); a fresh install shows Search the Current Folder and the footnote "“Search the Current Folder” includes all subfolders, like Windows File Explorer." / „„Aktuellen Ordner durchsuchen“ schließt alle Unterordner ein – wie im Windows-Explorer.“
- [x] Fresh install: typing "report" in ~/Documents searches recursively and preselects "“Documents”"; after switching the setting to Search This Mac, the same action preselects This Mac and finds matches outside ~/Documents.
- [x] The value survives relaunch; Search ▸ Restore Defaults returns it to Search the Current Folder.
- [x] Back/Forward, session restore and ⌘R keep a search's original scope after the setting changes.
- [x] Verified by: ExplorerCoreTests/SearchScopeResolverTests (3 settings × every location kind), ExplorerDialogsUITests/SettingsSearchTabTests, AppTests/SearchE2ETests.

### SEARCH-G002 · "Use the Previous Search Scope" semantics (P1)
- [x] With the setting *previous*: choose This Mac once, open a new tab in ~/Downloads, type → This Mac is preselected.
- [x] Choose "“Downloads”", switch to ~/Pictures, type → "“Pictures”" is preselected; a stored "only" scope stays non-recursive.
- [x] A search inside the Trash, a tag view or Search Again In ▸ Custom… does not change the remembered scope.
- [x] The remembered scope survives relaunch; with nothing stored the folder scope is used.
- [x] Verified by: ExplorerModelTests/SearchSessionTests.scopeMemoryAppliesOnlyWithThePreviousSetting, ExplorerModelTests/SearchAcceptanceTests.trashTagCustomRestoredAndLinkedScopesLeaveTheRememberedScope, AppTests/SearchE2ETests.

### SEARCH-G003 · Effective initial scope per location kind (P1)
- [x] A table-driven test covers each row of the SEARCH-G003 table × each of the 3 settings and asserts scope, placeholder (en and de) and segment list.
- [x] With Search This Mac: navigate to Trash → placeholder "Search Trash"; navigate to ~/Documents → placeholder "Search This Mac".
- [x] On a network volume with Search the Current Folder the share is searched; with Search This Mac the share is not part of the results.
- [x] Verified by: ExplorerCoreTests/SearchScopeResolverTests, AppTests/SearchE2ETests.

### SEARCH-G004 · Find menu items that reflect the default scope (P2)
- [x] Edit ▸ Find lists Find… ⌘F, Find in This Mac ⌥⌘F, Find in “<folder>” (no shortcut) in this order; the third title changes when switching to a tab in another folder.
- [x] Find in “…” is disabled on the This Mac page, Home and Recent.
- [x] With the setting This Mac, Find in “Pictures” in ~/Pictures searches ~/Pictures; ⌥⌘F with a typed query re-runs it in This Mac.
- [x] The field tooltip reads "Search the current folder and its subfolders (⌘F)" or "Search This Mac (⌘F)" according to the resolved scope, in en and de.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, AppTests/SearchE2ETests.

### SEARCH-G005 · "Shared" scope (connected server volumes) (P2)
- [x] The Shared / Geteilt segment is absent with no network volume mounted and appears within 1 s after mounting one; it disappears after unmounting.
- [x] Choosing Shared searches every mounted network volume and no local volume.
- [x] The segment tooltip reads "Search in connected server volumes" / „Verbundene Servervolumes durchsuchen“.
- [ ] Verified by: ExplorerSearchTests/SearchPlannerTests (fake volume table), manual: mount an SMB share and search Shared.

### SEARCH-G006 · Finder's preference, onboarding choice and managed configuration (P2)
- [x] With `defaults write com.apple.finder FXDefaultSearchScope -string SCcf` (test account only) the onboarding page shows Finder's setting as Search the Current Folder; MacExplorer's own value stays `currentFolder` until the user chooses.
- [x] "Use Finder’s Setting" copies Finder's value and is disabled while both match; MacExplorer never writes the `com.apple.finder` domain (defaults read before/after identical).
- [x] A configuration profile forcing `search.defaultScope` disables the pop-up and shows "This setting is managed by your organization." / „Diese Einstellung wird von deiner Organisation verwaltet.“
- [ ] Verified by: ExplorerStoresTests/FinderPreferencesReaderTests (injected preference domain), ExplorerDialogsUITests/OnboardingTests, manual: install a test configuration profile.

### SRCH-099 · Indexed vs crawled dispatch and result merging (P0)
- [x] For a scope with one Spotlight-enabled and one non-indexed root, the planner produces one Spotlight and one crawler sub-plan; with `search.bypassIndex = true` both roots use the crawler.
- [x] A file matched by both backends appears once.
- [x] The details pane of a content hit shows "Matched in: Contents" / „Übereinstimmung in: Inhalt“; the status bar names the backend(s) used.
- [x] `wordcount:>1000` in an indexed folder returns only items whose word count exceeds 1000 (evaluator post-filter).
- [x] A folder search whose Spotlight query stays silent for 300 ms is crawled beside it; `*.pdf` finishes with the crawl, while a plain term lists its name matches at once and waits for the content matches.
- [x] A folder search is crawled at once when Spotlight returns only results from outside the folder (no access: it ignores the scope); single stale paths of the index are dropped.
- [x] A folder is not crawled when Spotlight answers in time.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests, ExplorerSearchTests/SearchEngineTests.

### SRCH-020 · Incremental results and progress (P0)
- [ ] During a search over 100,000 generated files the first rows appear before the search finishes, the list scrolls, and the main thread never blocks longer than 50 ms.
- [ ] The address bar shows the progress bar and the status bar "Searching…" / „Suche läuft …“ with a growing count; Refresh shows as Stop.
- [ ] Stop (⌘. with the list focused) ends the search within 500 ms and keeps the results found so far.
- [ ] The empty state is not shown before the search has finished.
- [ ] Verified by: ExplorerSearchTests/SearchEngineTests, ExplorerSearchTests/SpotlightBackendTests (aLargeDeliveryIsCheckedAndDeliveredInChunks), performance: ExplorerSearchTests/CrawlerPerformanceTests, AppTests/SearchE2ETests.
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* streaming 100,000 hits while scrolling blocks the main thread for at most 114.0 ms in Release (budget 50 ms); Debug passes its 150 ms budget.

### SRCH-021 · Empty result state (P0)
- [x] A finished search with zero hits shows "No items match your search." (en) / „Es wurden keine Suchergebnisse gefunden.“ (de) centred with the magnifier symbol.
- [x] Searching "invoice" with zero hits in a crawled fixture folder "Fixture" (`search.bypassIndex = true`, File Contents off, System Files off) shows the buttons Search Again in This Mac, Search File Contents, Include System Files and Search the Web in this order (de: Erneut auf diesem Mac suchen, Dateiinhalte durchsuchen, Systemdateien einbeziehen, Im Web suchen).
- [x] Starting each time from that empty state: Search Again in This Mac leaves the query "invoice" and changes the scope to This Mac (This Mac segment selected); Search File Contents keeps "invoice" and “Fixture” and returns `Fixture/notes.txt`, which contains "invoice" only in its text; Include System Files keeps "invoice" and “Fixture” and returns `Fixture/Tool.app/Contents/Resources/invoice.txt`; Search the Web keeps query, scope and empty state and hands `https://www.google.com/search?q=invoice` (default `search.webSearchURL`) to the fake workspace opener.
- [x] Search Again in This Mac is absent in a This Mac search, Search File Contents is absent in an indexed scope and with File Contents on, Include System Files is absent with System Files on; Search the Web is always shown.
- [x] With an active column filter the Clear Filters button appears.
- [x] Verified by: ExplorerBrowserUITests/SearchResultsViewTests, AppTests/SearchE2ETests (en and de).

### SRCH-022 · Non-indexed location notice (P1)
- [x] Searching a folder on a disk image with indexing off shows the banner "Searches might be slow in locations Spotlight doesn't index: <path>." / „Suchvorgänge an Orten, die Spotlight nicht indiziert, können langsam sein: <Pfad>.“ with the searched folder's path in place of <path>; no modal alert appears.
- [x] "Don't Show Again" sets `search.nonIndexedNotice = false` and the banner no longer appears; the Settings checkbox re-enables it.
- [x] "Spotlight Settings…" opens System Settings ▸ Spotlight; "Turn On Indexing for This Volume…" asks for administrator authentication before running.
- [x] With `search.bypassIndex = true` the banner is not shown.
- [ ] Verified by: ExplorerSearchTests/IndexStatusServiceTests (parsed `mdutil` fixtures), ExplorerBrowserUITests/PageBarsTests, ExplorerCommandsTests/SearchCommandHandlerTests, manual: search a non-indexed disk image.

### SRCH-023 · Result columns and the Folder column (P0)
- [x] A new search shows Details with Name, Date modified, Type, Size, Folder at the widths of Appendix C §C.2.2; the header menu offers Path, Folder path and Search ranking.
- [x] A hit in ~/Documents/Invoices shows Folder "Invoices (~/Documents)" with the full POSIX path as tooltip.
- [x] Changing the results' layout or columns does not change the searched folder's view, and the next search uses the changed template.
- [x] German column titles: Ordner, Pfad, Ordnerpfad, Speicherort, Suchrang.
- [x] Verified by: ExplorerBrowserUITests/SearchResultsViewTests, ExplorerStoresTests/ViewSettingsStoreTests.

### SRCH-024 · Hit highlighting (P1)
- [x] Searching "port" highlights "port" in "Report.docx" in Details, Icons and Content layouts; with `search.highlightMatches = false` nothing is highlighted.
- [x] A file stored as `AC:DC.txt` displays "AC/DC.txt" and a search for "AC/DC" highlights "AC/DC".
- [x] In Content layout a text-file content hit shows one snippet line with the term highlighted; snippets are requested only for visible rows.
- [x] Highlight colours meet 4.5:1 contrast in light and dark mode (snapshot check).
- [x] Verified by: ExplorerBrowserUITests/SearchPresentationTests, ExplorerModelTests/SearchAdditionsTests, ExplorerCoreTests/AQSEvaluatorTests.colonNames, snapshot tests (light/dark).

### SRCH-025 · Relevance order and Search ranking (P1)
- [x] For query "report", "report" (exact name) ranks above "report-2024.pdf" (prefix), which ranks above "annual report.pdf" (word prefix), above "myreport.txt" (substring), above a file matching only in contents.
- [x] In relevance order no column header shows a sort indicator; clicking Name sorts by name and shows the indicator.
- [x] The Search ranking column shows 1000 for an exact full-name match.
- [x] Verified by: ExplorerSearchTests/RelevanceScorerTests, ExplorerBrowserUITests/SearchResultsViewTests.

### SRCH-026 · Open File Location (P0)
- [x] With one result selected, ⌥⌘R (Windows preset) navigates the tab to its parent folder with the item selected and visible; Back returns to the results.
- [x] The context menu of a file result shows "Open File Location" / „Dateipfad öffnen“ directly after the Open group; a folder result shows "Open Folder Location" / „Ordnerpfad öffnen“.
- [x] ⌘-clicking the menu item opens the folder in a new tab; Finder is never activated.
- [x] The command is disabled with no result selected and enabled for any number of selected results (NAV-125): two results from `<tmp>/a` open `<tmp>/a` in the current tab with both selected; results `<tmp>/a/x.txt` and `<tmp>/b/y.txt` show `<tmp>/a` and `<tmp>/b` in the current tab and one new tab, each with its result selected, and Back in the current tab returns to the results.
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, AppTests/SearchE2ETests.

### SRCH-027 · File operations on results (P0)
- [x] In search results, Paste, Paste Alias, Paste as New File, New Folder and the command bar's New are disabled; Cut, Copy, Rename, Move to Trash, Properties and Quick Look work on selected results.
- [x] Dropping a file on the results background is rejected (no operation); dropping it on a folder result moves or copies it into that folder.
- [x] Renaming a result with F2 updates the row in place; moving a result to the Trash removes its row.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests (validation matrix), AppTests/SearchE2ETests.

### SRCH-028 · Refresh and live updating (P1)
- [x] With `search.liveResults = true`, creating a new matching file in an indexed scope adds its row within 3 s, in a crawled scope within 2 s; deleting a matching file removes its row; the selection stays on the selected item.
- [x] With the setting off, a new file appears only after ⌘R.
- [x] ⌘R and F5 re-run the search.
- [x] Verified by: ExplorerModelTests/SearchSessionTests, ExplorerSearchTests/SpotlightBackendTests, ExplorerSearchTests/SpotlightIntegrationTests, AppTests/SearchE2ETests.

### SRCH-029 · Status bar count (P1)
- [x] The status bar shows "1 item" / „1 Objekt“ and "42 items" / „42 Objekte“ using plural variations and grows while results arrive.
- [x] Selecting 3 results shows "3 items selected" with their total size; no free-space segment appears.
- [x] With VoiceOver the result count is announced once when gathering finishes (A11Y-G023 wording) and not while typing.
- [ ] Verified by: ExplorerChromeUITests/StatusBarViewTests, manual: VoiceOver search.

### SRCH-030 · Close Search (P0)
- [x] The command bar ×, the scope bar ×, Edit ▸ Find ▸ Close Search, the second ⎋ and the field's × all return to the searched folder with its selection and scroll position.
- [x] After Close Search, Forward returns to the results (no new history entry was pushed).
- [x] Running queries stop when the search closes (no further backend batches arrive).
- [x] Verified by: ExplorerModelTests/SearchSessionTests, AppTests/SearchE2ETests.

### SRCH-031 · Hidden and system items in results (P0)
- [x] With hidden items off, `.hidden-report.txt` and a `UF_HIDDEN` file are not returned in Spotlight and crawled scopes; after ⇧⌘. they appear without re-typing the query.
- [x] The compiled Spotlight query contains `kMDItemFSInvisible == 0` exactly when hidden items are off.
- [x] Verified by: ExplorerSearchTests/ResultFilterTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-032 · Inaccessible folders and permission errors (P0)
- [x] A crawled scope containing a folder with mode 000 completes without an alert, and the footnote "Some folders couldn't be searched." / „Einige Ordner konnten nicht durchsucht werden.“ lists that folder.
- [x] The Full Disk Access button appears only when a skipped folder failed with `EPERM`; it opens the Privacy ▸ Full Disk Access pane.
- [ ] Verified by: ExplorerSearchTests/CrawlerBackendTests, manual: search ~/Library/Mail without Full Disk Access.

### SRCH-033 · Traversal rules, cancellation and performance (P0)
- [x] A symlink loop and an alias to the parent in the fixture do not cause repeated or endless results; the crawl finishes.
- [x] A search of `/` does not descend into `/Volumes`, `/dev`, `.Spotlight-V100`, `.fseventsd` or `.DocumentRevisions-V100`.
- [x] Editing the query, closing the tab or navigating away cancels the running crawl within 500 ms (no further batches).
- [x] Crawling 100,000 generated files completes within the budget recorded in the performance baseline and the first indexed-scope batch arrives within 100 ms.
- [x] Verified by: ExplorerSearchTests/CrawlerBackendTests, ExplorerSearchTests/CrawlerPerformanceTests.

### SRCH-107 · Refining a search (search within results) (P1)
- [x] After "report" finished, appending " 2024" narrows the visible rows before any backend batch arrives (in-memory filter), then reconciles with the re-run.
- [x] Changing the scope re-runs instead of filtering.
- [x] The refinement replaces the current history entry instead of adding one.
- [x] Verified by: ExplorerModelTests/SearchSessionTests, ExplorerCoreTests/AQSParserTests (`isConjunctiveExtension`).

### SRCH-108 · Results in every layout and pane (P0)
- [x] Each of the eight layouts shows the same result set; grouping by Type and column filters work in results.
- [x] Space opens Quick Look for the selected result; the preview and details panes show the selected result.
- [x] Verified by: ExplorerBrowserUITests/SearchResultsViewTests, AppTests/SearchE2ETests.

### SRCH-109 · Search in a new tab (P2)
- [x] ⌘↩ in the search field opens a new tab next to the current one running the typed query with the same scope; the current tab keeps its location and its field reverts to the previous query.
- [x] Duplicate Tab on a search tab creates a tab with the same query and scope; Reopen Closed Tab restores a closed search tab.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, AppTests/SearchE2ETests.

### SRCH-034 · Plain-term matching (name, properties, contents) (P0)
- [x] With `search.nameMatching = anywhere`, "rep" finds "report.docx", "Monthly report.docx" and "myreport.docx"; with `wordStart`, "rep" does not find "myreport.docx", and "april" finds "MeetingNotesApril.txt" in both modes.
- [x] "resume" finds "Résumé.pdf" stored in NFD form; with `search.distinguishDiacritics = true` it does not (crawler path).
- [x] In an indexed scope a file whose name does not contain the term but whose Finder tag or contents does is returned; in a crawled scope with *File Contents* off it is not.
- [x] The compiled Spotlight string for a bare term equals the golden string (all eight attributes, `cd`/`cdw` modifiers, escaped `"` and `\`).
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightQueryCompilerTests, ExplorerSearchTests/SpotlightIntegrationTests.

### SRCH-035 · Multiple terms (implicit AND) (P0)
- [x] "budget 2024" returns only items matching both terms, where the terms may match different properties (name and title).
- [x] Swapping the term order returns the same set.
- [x] Verified by: ExplorerCoreTests/AQSParserTests, ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-036 · Wildcards `*` and `?` (P0)
- [x] `*.pdf` returns exactly the PDFs; `report??.docx` matches "report01.docx" but not "report1.docx" or "myreport01.docx"; `a*` matches only names starting with "a".
- [x] The same fixture tree returns identical sets for the Spotlight path and the crawler path (post-filter).
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightBackendTests, ExplorerSearchTests/SpotlightIntegrationTests (compares both paths).

### SRCH-037 · Quoted phrases (P0)
- [x] `"annual report"` matches "2024 annual report.pdf" and not "report annual.pdf"; `"kind:document"` is searched as text.
- [x] `"The ""blue"" team"` parses to the phrase `The "blue" team`.
- [x] With `search.verifyExactPhrases = true` a text file containing "results quarterly" is not returned for `contents:"quarterly results"`, one containing "quarterly results" is.
- [x] Verified by: ExplorerCoreTests/AQSLexerTests, ExplorerSearchTests/ContentMatcherTests.

### SRCH-038 · Fuzzy name matching (P2)
- [x] With `search.fuzzyNames = true`, "reprot" finds "report.docx"; "repo" (4 characters) does not use fuzzy matching; with the setting off "reprot" finds nothing.
- [x] Fuzzy hits rank below every exact hit.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/RelevanceScorerTests.

### SRCH-039 · Windows 7 search options (partial matches, natural language, subfolders) (P2)
- [ ] docs/USER_GUIDE.md "Coming from Windows" maps each of the four Windows 7 search options to its MacExplorer setting.
- [ ] The Search tab has no separate Windows 7 check boxes.
- [ ] Verified by: manual: review the user guide section and the Settings tab.

### SRCH-040 · AQS grammar, Boolean operators and precedence (P0)
- [x] "apple AND pear OR plum" parses to OR(AND(apple, pear), plum); "apple OR pear AND plum" to AND(OR(apple, pear), plum); lower-case "and" is a word.
- [x] Unbalanced input "(report" and "kind:" never throw; they are searched as text.
- [x] Input containing U+200E marks (pasted from Windows) parses like the same text without them.
- [x] The golden suite has at least 300 cases, each asserting AST, Spotlight string and evaluator result.
- [x] Verified by: ExplorerCoreTests/AQSParserTests, ExplorerCoreTests/AQSLexerTests, ExplorerSearchTests/SpotlightQueryCompilerTests, ExplorerSearchTests/AQSGoldenSuiteTests.

### SRCH-041 · Property restrictions `prop:value` and value groups (P0)
- [x] `author:jo` matches authors "John" and "Joanne Smith" (word prefix); `size:0` uses equality.
- [x] On fixtures authored "John Smith" (A), "Joanne Miller" (B), "Mary Smith" (C) and "Mary Smith" + "Joanne Lee" (D, two authors), `author:(john OR joanne)` returns exactly A, B and D.
- [x] On fixtures tagged Red + Blue (E), Red (F), Blue (G) and Green (H), `tags:(red blue)` returns exactly E (the group is an AND; each term may match a different value of the multi-valued property).
- [x] `foo:bar` is searched as the text "foo:bar".
- [x] Verified by: ExplorerCoreTests/AQSParserTests, ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-042 · Comparison and range operators (P0)
- [x] `size:>500`, `size:5kb..10kb` (inclusive, 5,120…10,240 bytes) and `year:>1980 <1990` return exactly the fixture items expected.
- [x] `datemodified:1/1/2024..1/31/2024` includes a file modified on 31 Jan 2024 at 23:59.
- [x] `kind:<>picture`, `kind:≠picture` and `kind:-picture` are equivalent; `kind:- -picture` does not cancel out.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightQueryCompilerTests (`InRange` golden strings).

### SRCH-043 · String operators (P2)
- [x] `name:~<"Inv"`, `name:~>"2024.pdf"`, `subject:~=round` ("ground rules"), `name:~!draft`, `name:~"Mic?osoft W*d"`, `author:$="Sanjay Jacobs"` each return exactly the expected fixture items.
- [x] Each operator compiles to the golden Spotlight string.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-044 · Empty value `[]` (P2)
- [x] `tags:[]` returns exactly the untagged items without keywords; `datetaken:-[]` returns exactly the images with a date taken.
- [x] `tags:[]` compiles to `!(kMDItemUserTags == "*")`-style negation (golden string).
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-045 · Negation `NOT` and `-term` (P1)
- [x] "report NOT draft" and "report -draft" exclude "report draft.docx"; "-kind:folder" excludes folders.
- [x] "e-mail" and "2024-05" are single literal terms.
- [x] Verified by: ExplorerCoreTests/AQSLexerTests.

### SRCH-046 · Canonical and raw property names (P2)
- [x] `System.Size:>1kb`, `System.FileExtension:=".txt"` and `System.ItemDate:System.StructuredQueryType.DateTime#Today` work with English and German UI.
- [x] `kMDItemPixelWidth:>4000` returns only images wider than 4000 px in an indexed scope.
- [x] A Windows-only canonical property (for example `System.Volume.BitLockerProtection:true`) matches nothing and raises no error.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests.canonicalAndRawNames, ExplorerCoreTests/AQSKeywordTableTests.canonicalNamesResolveInEveryLanguage, ExplorerSearchTests/SpotlightIntegrationTests.

### SRCH-047 · Localised keywords (P1)
- [x] With German UI, `größe:groß`, `groesse:gross`, `art:=bild` and `änderungsdatum:heute` work; the same queries also work with their English keywords.
- [x] With English UI, German keywords are searched as text.
- [x] With German UI, "rot UND blau" equals "rot AND blau"; with English UI "UND" is a word.
- [x] Verified by: ExplorerCoreTests/AQSKeywordTableTests (explicitGermanAliasesNeedGermanUI, booleanOperators), ExplorerCoreTests/AQSParserTests (locale injected).

### SRCH-048 · `store:` keyword (P2)
- [x] `store:files` and `store:desktop` exclude `.emlx` fixtures; `store:mail`, `store:outlook` and `store:mapi` return only them.
- [x] `store:csc` and `store:oe` return nothing without an error; `System.Search.Store:file` equals `store:files`.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-049 · `name:` / `filename:` / `file:` (P0)
- [x] With extensions hidden, `name:report.pdf` does not match via the extension part but `filename:report.pdf` does; with extensions shown both match.
- [x] `name:"annual report"` restricts the phrase to names.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/PropertyRegistryTests.

### SRCH-050 · `ext:` / `fileext:` and `type:` (P0)
- [x] `ext:pdf`, `ext:.PDF` and `fileext:pdf` return the same set; `ext:(pdf OR docx)` returns both kinds.
- [x] `type:"PDF document"` (en) / `typ:"PDF-Dokument"` (de) and `type:com.adobe.pdf` return the PDFs.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/PropertyRegistryTests.

### SRCH-051 · `kind:` and all kind values (P0)
- [x] Each of the 23 kind values and every alias maps as in the KindMap table (unit test per row); `kind:video` and `kind:movie` both match an .mp4.
- [x] `kind:game`, `kind:note`, `kind:task`, `kind:webhistory` return nothing without an error.
- [x] `kind:everything` returns all items of the scope.
- [x] Verified by: ExplorerCoreTests/KindMapTests, ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-052 · `size:` buckets, units and comparisons (P0)
- [x] Boundary fixtures 0, 1, 16,382, 16,383, 1,048,576, 1,048,577, 134,217,728, 134,217,729, 1,073,741,824, 1,073,741,825, 4,294,967,296, 4,294,967,297 bytes fall into the buckets of Appendix C §C.3.2 for `size:<bucket>` (sparse files via `truncate`).
- [x] `size:>10MB` equals `size:>10485760`; `size:1.5MB` works in both languages and `size:1,5MB` in German.
- [x] German bucket values `sehrklein`, `groß`, `gross`, `riesig` work with German UI.
- [x] Folders never match `size:` (with folder sizes off).
- [x] Verified by: ExplorerCoreTests/AQSKeywordTableTests (sizeBucketValues, sizeBucketLabels), ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-053 · Date properties (P0)
- [x] `datemodified:`, `datecreated:`, `dateadded:`, `datetaken:` and `date:` each filter on the property of Appendix C (fixture timestamps set via `setattrlist`/EXIF).
- [x] `dateaccessed:today` uses `kMDItemLastUsedDate` in Spotlight scopes and the access time in crawled scopes (D-23), verified with a file opened today via LaunchServices.
- [x] `due:today` and `birthday:today` return nothing without an error.
- [x] Verified by: ExplorerSearchTests/PropertyRegistryTests, ExplorerSearchTests/SpotlightIntegrationTests.

### SRCH-054 · Relative date keywords (P0)
- [x] With a fixed clock Wed 2026-09-23 10:00, `this week` is [21.09, 28.09) in de_DE and [20.09, 27.09) in en_US; `last month` is August 2026; `yesterday` is 22.09.
- [x] A DST transition day (de_DE 2026-10-25) is 25 hours long in `today` and no item is counted twice across `yesterday`/`today`.
- [x] `datemodified:this week` (no quotes) and German `änderungsdatum:diese woche` parse to the same interval; `datemodified:"earlier this week"` uses the Appendix C bucket interval.
- [x] The Spotlight string contains absolute `$time.iso(…)` bounds, never `$time.this_week`.
- [x] Verified by: ExplorerCoreTests/DatePeriodResolverTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-055 · Absolute dates, ranges and ISO 8601 (P0)
- [x] `datemodified:26.01.2010` (de_DE) and `datemodified:1/26/2010` (en_US) match the whole day; `10/15/2002 19:00` matches only that minute.
- [x] `2010-01-26T10:00:00Z`, `2023` and `2023-05` parse to the correct intervals; `1/1/24` resolves to 2024.
- [x] Verified by: ExplorerCoreTests/AQSDateParserTests.

### SRCH-056 · `author:` / `authors:` / `by:` (P1)
- [x] `author:"Stephen King"` finds a PDF with that author in both Spotlight and crawled scopes; `autor:` works with German UI.
- [x] `by:beatles` finds an M4A whose artist is "The Beatles" and a document authored by "Beatles Fan Club".
- [x] Verified by: ExplorerSearchTests/PropertyRegistryTests, ExplorerSearchTests/MetadataProviderTests (fixture files).

### SRCH-057 · `tags:` / `tag:` / `keywords:` (P1)
- [x] `tags:work` matches Finder tags "Work" and "Workshop" and an embedded IPTC keyword "Workflow"; `tags:=Work` matches only "Work".
- [x] `tags:[]` returns items with neither tags nor keywords.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SpotlightIntegrationTests.

### SRCH-058 · `rating:` (P2)
- [x] `rating:>=4 stars`, `rating:4`, `bewertung:4 sterne` (German UI) and `rating:75` (Windows scale → 4) return the same fixture images.
- [x] `rating:unrated` returns images without rating.
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/MetadataProviderTests.

### SRCH-059 · `content:` / `contents:` (P1)
- [x] In a crawled scope with *File Contents* off, `contents:invoice` finds a text file containing "invoice" whose name does not.
- [x] In an indexed scope `inhalt:rechnung` (German UI) uses `kMDItemTextContent`.
- [x] Verified by: ExplorerSearchTests/ContentMatcherTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-060 · Document and general properties (P2)
- [x] `title:`, `subject:`, `comment:`, `company:`, `pages:>10`, `slidecount:>20` and `owner:<current user>` return the expected fixtures (PDF, DOCX, PPTX).
- [x] `wordcount:>1000` works on a DOCX fixture in an indexed scope through the evaluator post-filter.
- [x] `status:final` returns nothing without an error.
- [x] Verified by: ExplorerSearchTests/PropertyRegistryTests, ExplorerSearchTests/MetadataProviderTests.

### SRCH-061 · Media properties (music, pictures, video) (P2)
- [x] `album:`, `genre:`, `year:>2000`, `length:short`, `length:>3:00` return the expected audio fixtures.
- [x] `dimensions:1920x1080`, `width:>4000`, `orientation:portrait` (de `ausrichtung:hochformat`), `cameramake:canon` and `iso:>800` return the expected image fixtures in the crawler path.
- [x] `framerate:>50` returns the 60 fps video fixture.
- [x] Verified by: ExplorerSearchTests/MetadataProviderTests, ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-062 · Mail, contact and Boolean properties (P2)
- [x] On `.eml` fixtures, `from:alice`, `to:bob`, `subject:invoice` and `hasattachments:true` return the expected messages in the crawler path.
- [x] `isread:true` and `firstname:anna` return nothing without an error.
- [x] Verified by: ExplorerSearchTests/MetadataProviderTests, ExplorerCoreTests/AQSEvaluatorTests.

### SRCH-063 · `folder:` / `under:` / `path:` / `in:` / `foldername:` (P1)
- [x] `folder:downloads` returns items anywhere below a folder named "Downloads" and nothing else; `foldername:invoices` only direct children of "Invoices".
- [x] `path:/Users/test/Fixture/sub` restricts the scope to that folder (planner shows a scope, not a filter).
- [x] Verified by: ExplorerCoreTests/AQSEvaluatorTests, ExplorerSearchTests/SearchPlannerTests.

### SRCH-064 · Filter suggestions while typing (P2)
- [x] In a Documents-type folder the "Add a Search Filter" section lists Kind, Date modified, Type, Size, Name, Tags, Authors; a filter already in the query is not listed.
- [x] Typing `datemodified:` opens the calendar popover; choosing a range inserts a locale-formatted range with four-digit years (de_DE `01.09.2026..15.09.2026`, en_US `9/1/2026..9/15/2026`).
- [x] Typing `tags:` lists the tags of the scope with counts.
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests (filterKeywordsFollowTheFolderTypeAndSkipUsedOnes, choosingAFilterInsertsTheKeyword), ExplorerChromeUITests/SearchValueCompletionTests (aDateKeywordOpensTheCalendarAndAPickedRangeIsInserted, datesUseTheShortDateWithAFourDigitYear, tagsListTheTagsOfTheScopeWithCounts).

### SRCH-065 · Natural language search (P2)
- [x] On a Mac without Apple Intelligence the setting and the sparkle toggle are absent.
- [x] With the setting on, "pdfs from last week" is replaced by an AQS query containing `ext:pdf` and a last-week date restriction before results appear, and the query remains editable.
- [x] A translation failure runs the literal text as AQS.
- [ ] Verified by: ExplorerSearchTests/NaturalLanguageQueryTranslatorTests (fake model session), manual: Apple Intelligence Mac.

### SRCH-066 · File Contents option (P1)
- [x] Toggling File Contents in the Search Options menu changes `search.alwaysSearchContents` and the Settings checkbox, and vice versa; the Contents chip shows the same state.
- [x] With the option on, a crawled search finds a text file by a word in its contents; a 150 MB file (limit 100 MB) is matched by name only.
- [x] Toggling the option during a search re-runs it.
- [x] Verified by: ExplorerSearchTests/ContentMatcherTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-067 · System Files option (P1)
- [x] With System Files on (default), a crawled search of a fixture volume descends into its `Library` folder and package contents; with it off neither is searched.
- [x] In a Spotlight scope with the option off, the compiled query excludes `/System/*`, `/Library/*` and the other listed roots.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests, ExplorerSearchTests/SpotlightQueryCompilerTests.

### SRCH-068 · Zipped (Compressed) Folders option (P1)
- [x] The menu item "Zipped (Compressed) Folders" / „ZIP-komprimierte Ordner“ and the Settings checkbox "Include compressed files (ZIP, TAR, 7z…)" toggle the same key `search.includeCompressedFiles` (default off).
- [x] In an indexed scope with the option on, an entry inside a zip found by the follow-up pass is returned.
- [x] Verified by: ExplorerSearchTests/ArchiveSearchProviderTests.

### SRCH-069 · Change Indexed Locations (P1)
- [x] The command opens Settings on the Search tab scrolled to Index; the Index section's "Spotlight Settings…" opens System Settings ▸ Spotlight.
- [x] en/de titles "Change Indexed Locations…" / „Indizierte Orte ändern …“.
- [ ] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, manual: click through to System Settings.

### SRCH-070 · Don't use the index when searching folders (P1)
- [x] With `search.bypassIndex = true`, a folder search on an indexed volume uses only the crawler (sub-plan inspection) and still returns name matches.
- [x] Home and tag views still use Spotlight in this mode; the non-indexed notice is not shown.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests.

### SRCH-071 · Settings ▸ Search (Folder Options ▸ Search) and Restore Defaults (P1)
- [x] The Search tab shows the six sections in the order How to search, When searching non-indexed locations, Search scope, While typing, Matching, Index, with the labels of Appendix B in en and de.
- [x] Restore Defaults asks "Restore the default settings on the “Search” tab?" with the number of changes, resets every `search.*` key except `search.nameIndex.locations`, keeps search history and saved searches, and is undoable once.
- [x] Changing a toggle in the Search Options menu updates the open Settings window immediately.
- [x] Verified by: ExplorerDialogsUITests/SettingsSearchTabTests, ExplorerStoresTests/SettingsStoreTests.

### SRCH-072 · Content search engine for non-indexed locations (IFilter equivalent) (P1)
- [x] With File Contents on, a crawled search finds a term in each fixture format: TXT (UTF-8, UTF-16 with BOM, Latin-1), CSV, JSON, HTML (not in tags), Markdown, PDF, RTF, DOCX, ODT, XLSX, PPTX.
- [x] A term spanning the 1 MB chunk boundary of a large text file is found.
- [x] A file whose extraction exceeds 10 s is treated as not matched and the search continues; image text is searched only with `search.textInImages = true`.
- [x] Unchecking PDF in "Search the contents of:" excludes PDFs from content matching.
- [x] Verified by: ExplorerSearchTests/TextExtractorTests, ExplorerSearchTests/ContentMatcherTests.

### SRCH-073 · Search scope bar (Windows 10 Search Tools tab) (P1)
- [x] The scope bar appears when a search or tag view is shown and disappears on Close Search; with *Reduce motion* it appears without animation.
- [x] It contains, in order: "Search:" label, location segments, Search Again In, Contents chip, Date Modified, Kind, Size, Other Properties, Recent Searches, Search Options, Save Search…, Open File Location, ×; items that do not fit move into a trailing "…" pop-up in bar order.
- [x] Every scope-bar item has an Edit ▸ Find equivalent.
- [x] F6 reaches the scope bar after the command bar; ←/→ move between items; VoiceOver announces a toolbar "Search options" / „Suchoptionen“.
- [ ] Verified by: ExplorerChromeUITests/SearchScopeBarTests, manual: keyboard-only pass with VoiceOver.

### SRCH-074 · Location group (P1)
- [x] In ~/Documents the segments read This Mac · “Documents” · “Documents” only (de: Diesen Mac · „Dokumente“ · Nur „Dokumente“), plus Shared while a server volume is mounted.
- [x] Clicking a segment re-runs the query immediately in that scope and updates the remembered scope (SEARCH-G002).
- [x] Edit ▸ Find ▸ Search In shows the matching radio item checked.
- [x] Verified by: ExplorerChromeUITests/SearchScopeBarTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-075 · Refine ▸ Date Modified (P1)
- [x] The menu lists, in this order, Today, Yesterday, This Week, Last Week, This Month, Last Month, This Year, Last Year, a separator and Custom Range…; in German Heute, Gestern, Diese Woche, Letzte Woche, Dieser Monat, Letzter Monat, Dieses Jahr, Letztes Jahr, a separator and „Eigener Zeitraum …“.
- [x] Choosing This Week on "report size:large" yields "report size:large datemodified:this week" (English UI); in German UI Diese Woche appends `änderungsdatum:diese woche`; choosing Last Week afterwards replaces the date term instead of adding a second one.
- [x] The active choice is checked; the search re-runs.
- [x] Verified by: ExplorerCoreTests/QueryEditorTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-076 · Refine ▸ Kind (P1)
- [x] The Kind menu lists 23 values in the SRCH-051 order with a symbol each, with German labels in de.
- [x] Choosing Picture inserts `kind:=picture` (en) / `art:=bild` (de) and re-runs; choosing Document afterwards replaces it.
- [x] Verified by: ExplorerCoreTests/QueryEditorTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-077 · Refine ▸ Size (P1)
- [x] The Size menu shows the seven labels of Appendix C §C.3.2 in en and de exactly (hyphen with spaces).
- [x] Choosing Large inserts `size:large` (en) / `größe:groß` (de) and returns only fixtures in 134,217,729…1,073,741,824 bytes.
- [x] With `view.sizeUnits = decimal` the labels show "kB" while the numbers stay.
- [x] Verified by: ExplorerCoreTests/QueryEditorTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-078 · Refine ▸ Other Properties (P2)
- [x] In a Music-type folder the menu lists Album, Artists, Genre, Length; in a Pictures-type folder Date taken, Tags, Type, Name, Folder path.
- [x] Choosing Album inserts `album:` with the caret after the colon and opens the value popover.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, ExplorerChromeUITests/SearchFieldControllerTests.

### SRCH-079 · Recent Searches menu (P1)
- [x] After 12 committed searches the menu shows the 10 most recent, newest first, then a separator and Clear Search History.
- [x] Choosing an entry runs it in the current location.
- [x] With `privacy.saveSearchHistory = false` the menu shows the disabled item "No Recent Searches" / „Keine letzten Suchvorgänge“.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, ExplorerStoresTests/SearchHistoryStoreTests.

### SRCH-080 · Advanced Options menu (P1)
- [x] The menu shows File Contents (unchecked), System Files (checked), Zipped (Compressed) Folders (unchecked) on a fresh install, then a separator and Change Indexed Locations…
- [x] Each check item toggles its Appendix B key.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-081 · Save Search and Open File Location buttons (P1)
- [x] ⌘S opens the Save Search panel while a search or tag view is shown and does nothing (item disabled) in a folder view.
- [x] The scope bar's Open File Location is disabled with no result selected and enabled with one or more (the SRCH-026 rule).
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, AppTests/SearchE2ETests.

### SRCH-082 · Search Options menu (Windows 11) (P1)
- [x] The command bar shows Search Options ▾ only while a search or tag view is shown; it cannot be added to the base bar in Customize Command Bar.
- [x] Its menu contains, in this order, Date Modified ▸, Kind ▸, Size ▸, Other Properties ▸ and Advanced Options ▸ (`search.dateModified`, `search.kind`, `search.size`, `search.otherProperties`, `search.advancedMenu`); the check states equal those in Edit ▸ Find.
- [x] Verified by: ExplorerCoreTests/CommandBarLayoutTests, ExplorerChromeUITests/CommandBarViewTests.

### SRCH-083 · Command bar while searching (Close Search and See more) (P1)
- [x] During a search the command bar shows Search Options ▾, Save Search and Close Search with labels after the base items; New is disabled.
- [x] Narrowing the window moves the contextual buttons into See more (…) in bar order before any base item.
- [x] Verified by: ExplorerChromeUITests/CommandBarViewTests.

### SRCH-084 · Recent searches drop-down (P1)
- [x] Clicking into the empty field shows "Recent searches" / „Letzte Suchvorgänge“ with at most 10 entries; the store keeps at most 50.
- [x] Typing "report" live without pressing ↩ and leaving after 1 s records nothing; staying ≥ 2 s or pressing ↩ records one entry; "Report" afterwards moves the existing entry to the top instead of adding one.
- [x] History is shared across windows and survives relaunch (`search-history.json` in an injected directory in tests).
- [x] A corrupt history file is replaced by an empty history without a crash.
- [x] Verified by: ExplorerStoresTests/SearchHistoryStoreTests, ExplorerModelTests/SearchSessionTests.

### SRCH-085 · Remove one history entry (P2)
- [x] Hovering a history row shows ×; clicking it removes only that entry.
- [x] ⌦ and ⌫ on a highlighted row remove it and highlight the next row.
- [x] The VoiceOver actions menu of a row offers "Remove from History" / „Aus dem Verlauf entfernen“.
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests.

### SRCH-086 · Clear Search History (P1)
- [x] Clear Search History empties the history immediately without a dialog; saved searches remain.
- [x] Settings ▸ Privacy ▸ Clear MacExplorer History… (after its confirmation) also empties the search history.
- [x] After clearing, no window's drop-down shows an old entry.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, ExplorerStoresTests/SearchHistoryStoreTests.

### SRCH-087 · Turn off search history (P2)
- [x] With "Save search history" off, committed searches are not recorded and the drop-down shows no Recent searches section; existing entries remain in the file.
- [x] A forced `privacy.saveSearchHistory` (managed preference in the test argument domain) disables the checkbox and shows the managed footnote.
- [x] Verified by: ExplorerStoresTests/SearchHistoryStoreTests, ExplorerStoresTests/SettingsStoreTests.

### SRCH-088 · File suggestions while typing (P1)
- [x] Typing "rep" in an indexed scope lists at most 8 files and folders whose name has a word starting with "rep", ordered by last-used date, each with icon and parent path, within 100 ms after the debounce.
- [x] ↩ on a file suggestion opens it in its default app; on a folder suggestion navigates the tab; ↩ without a highlighted row runs the full search.
- [x] The suggestion's context menu has Open File Location.
- [x] With `search.fileSuggestions = false` no file section appears.
- [x] Verified by: ExplorerSearchTests/SuggestionProviderTests, ExplorerChromeUITests/SearchFieldEditingTests, ExplorerChromeUITests/SearchFieldControllerTests.

### SRCH-089 · Save Search (P1)
- [x] Save Search… opens a save panel in `~/Library/Saved Searches` with the query as the suggested name (in tests: an injected directory).
- [x] The written `.savedSearch` contains `RawQuery`, `RawQueryDict` with `SearchScopes`, and the MacExplorer keys; tags entered in the panel are set on the file.
- [x] Reopening the file in MacExplorer restores query, scope, options, layout, columns and sort exactly (round-trip test).
- [ ] Manual: the saved file opens in Finder as a Smart Folder showing the Spotlight part of the results.
- [ ] Verified by: ExplorerStoresTests/SavedSearchStoreTests, AppTests/SavedSearchE2ETests, manual: open in Finder.

### SRCH-090 · Opening and pinning saved searches (P1)
- [x] Double-clicking a `.savedSearch` in MacExplorer navigates the tab to a search that re-runs and shows current results (a file created after saving appears).
- [x] A pinned saved search in Quick access opens the search from the navigation pane.
- [x] Opening a `.savedSearch` from another app with MacExplorer as its viewer opens it in MacExplorer.
- [x] Verified by: ExplorerModelTests/SavedSearchProviderTests, AppTests/SavedSearchE2ETests.

### SRCH-091 · .search-ms import and Finder Smart Folder interoperability (P2)
- [x] A fixture `.search-ms` with knownFolder Documents, a kind list, an `andCondition` of two leaf conditions and a sort list imports to scope ~/Documents, the equivalent AQS and the corresponding sort.
- [x] A drive path `C:\Projects` opens the folder picker with the prompt "Choose the folder to search for “C:\Projects”" / „Wähle den Ordner, der für „C:\Projects“ durchsucht werden soll“.
- [x] A Finder-created `.savedSearch` runs its `RawQuery` and shows the raw query read-only.
- [x] Verified by: ExplorerStoresTests/SearchMSImporterTests, ExplorerStoresTests/SavedSearchStoreTests.

### SRCH-092 · Search URLs and search-ms: URIs (P2)
- [x] `macexplorer://search?q=report%20kind%3Adocument&scope=%2FUsers%2Ftest%2FDocuments` opens a search with that query and scope; without `scope` it uses the default scope; `recursive=0` gives the "only" scope.
- [x] During a search, address-bar edit mode shows the search URL; Copy Address copies it; opening the copied URL reproduces the search (round trip for 50 generated requests including Unicode queries).
- [x] A Windows `search-ms:query=report&crumb=location:C%3A%5CUsers%5Canna%5CDocuments` opens a search for "report" in the current folder (unmappable path).
- [x] `stackedby=System.Author` maps to Group By Authors.
- [x] Verified by: ExplorerCoreTests/SearchURLCodecTests, ExplorerCoreTests/BreadcrumbModelTests, ExplorerCoreTests/AddressResolverTests, ExplorerCommandsTests/SearchRefineCommandsTests.

### SRCH-093 · External entry points (Services, Shortcuts, global hotkey) (P2)
- [x] Services ▸ Search in MacExplorer on selected text in TextEdit opens a new MacExplorer tab searching that text.
- [x] The Shortcuts action "Search Files in MacExplorer" with a query and a folder opens that search.
- [x] `app.globalSearch` has no binding on a fresh install; after assigning ⌃⇧⌘F in Settings ▸ General ▸ Global shortcuts, pressing it from another app focuses MacExplorer's search field.
- [ ] Verified by: manual: Services menu, Shortcuts action and global hotkey on a test account; ExplorerCoreTests/CommandCatalogTests (no default binding).

### SRCH-094 · Search connectors and federated search (OpenSearch) (P2)
- [x] Opening a fixture `.osdx` adds a connector that appears under Search Again In with its short name.
- [x] Running it requests the template URL with `{searchTerms}` replaced by the percent-encoded query and lists the RSS items as link items (served by a local test HTTP server).
- [x] No network request happens until the user runs the connector; ⌥ in the menu reveals Remove “<name>”.
- [x] Verified by: ExplorerSearchTests/OpenSearchProviderTests.

### SRCH-098 · Stack by (Windows Vista/7) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Group By (VIEW-050) and Arrange By in libraries (VIEW-059); imported `stackedby=` maps to Group By".
- [ ] Verified by: manual: review docs/FEATURES.md; ExplorerCoreTests/SearchURLCodecTests (`stackedby=` mapping).

### SRCH-100 · Index status display (P2)
- [x] Settings ▸ Search ▸ Index lists every mounted volume with a status derived from `mdutil -s` (fixture outputs for enabled, disabled and server search map to the four en/de labels).
- [x] Mounting or unmounting a disk image updates the table within 2 s.
- [x] The "may still be indexing" hint appears when the probe file is not found within 30 s (fake query in tests).
- [x] Verified by: ExplorerSearchTests/IndexStatusServiceTests, ExplorerDialogsUITests/SettingsSearchTabTests.

### SRCH-101 · Classic vs Enhanced indexing ("Find my files") (P2)
- [x] With `search.thisMacPersonalFoldersOnly = true`, a This Mac search plans only the home folder and external volumes (no `/Applications`, `/Library`).
- [x] The Index section explains the Spotlight model in en and de.
- [x] Verified by: ExplorerSearchTests/SearchPlannerTests.

### SRCH-102 · Excluded folders / Add to index (P2)
- [x] "Turn On Indexing for This Volume…" is offered only for a local volume with indexing off and runs `mdutil -i on` only after administrator authentication (PrivilegedExecutor fake records the command).
- [x] No command renames folders to `.noindex`.
- [ ] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, manual: enable indexing on a test disk image.

### SRCH-103 · Advanced indexing options (rebuild, diacritics) (P2)
- [x] "Rebuild Spotlight Index for Volume…" shows the confirmation "Rebuilding the index can take a long time. Searches might be incomplete until it finishes." / „Das Neuerstellen des Index kann lange dauern. Bis dahin sind Suchergebnisse möglicherweise unvollständig.“ with Rebuild and Cancel; Cancel runs nothing; Rebuild runs `mdutil -E <volume>` via PrivilegedExecutor.
- [x] With `search.distinguishDiacritics = true` the compiled Spotlight queries contain no `d` modifier and "resume" no longer matches "Résumé".
- [x] Verified by: ExplorerSearchTests/SpotlightQueryCompilerTests, ExplorerCommandsTests/SearchCommandHandlerTests.

### SRCH-104 · Automatically add relevant locations (2026) (P2)
- [x] With the name index and auto-add on, a folder on a non-indexed test volume opened on 5 different days within 30 days (injected clock and recents) is added and marked "Added automatically" / „Automatisch hinzugefügt“; opened on 4 days it is not.
- [x] Removing an auto-added location with − removes it and it is never re-added automatically.
- [x] Verified by: ExplorerSearchTests/NameIndexTests.

### SRCH-105 · Background indexing resource behaviour (P2)
- [x] With Low Power Mode on, on battery below 20 %, or thermal state serious, the name-index build pauses (injected power/thermal provider) and resumes when the condition clears.
- [x] Spotlight queries are not affected.
- [x] Verified by: ExplorerSearchTests/BackgroundWorkSchedulerTests.

### SRCH-106 · MacExplorer name index for locations Spotlight doesn't index (P2)
- [x] With the index enabled for a non-indexed test volume, a name search there returns results from the index in under 1 s for 100,000 files.
- [x] Creating, renaming and deleting files updates the index within 2 s; after quitting, changing files and relaunching, the index catches up.
- [x] Disabling the index removes its database folder.
- [x] Verified by: ExplorerSearchTests/NameIndexTests, ExplorerSearchTests/CrawlerPerformanceTests.

### SEARCH-G007 · Tag view: live tag query across This Mac (P1)
- [x] Integration fixtures in an indexed temporary folder: a file tagged "Rot", one tagged "rot", one with legacy label 6 only, one tagged "Projekt X", one hidden file tagged "Rot" → the "Rot" view (German registry) returns exactly the first three while hidden items are off.
- [x] Adding the tag to another fixture file makes it appear within 3 s; a tagged file moved to the Trash disappears; a tagged file inside a package appears only with System Files on.
- [x] With `search.tagViewsIncludeServers = false` no network volume is in the query scopes (query inspection).
- [x] A navigation-pane click opens the view in the same tab, ⌘-click and middle-click in a new tab, ⌥⌘-click in a new window; with `general.tabs.openInBackground` off (default) the new tab becomes active, with it on the current tab stays active, and holding ⇧ inverts either case.
- [x] The compiled predicate equals the golden form (format predicate for the name, metadata-string predicate for label and hygiene).
- [x] Verified by: ExplorerSearchTests/SpotlightIntegrationTests, ExplorerSearchTests/SpotlightBackendTests, ExplorerSearchTests/SearchPlannerTests, ExplorerChromeUITests/NavigationPaneTagsTests, ExplorerChromeUITests/NavigationPaneTests.

### SEARCH-G008 · Tag view result presentation (P1)
- [x] A tag view opens in Details with Name, Date modified, Type, Size, Folder, Tags, sorted by Date modified newest first, not grouped.
- [x] Changing the layout in the "Rot" view applies to the "Blau" view but not to a folder or to plain search results.
- [x] While gathering, the status bar shows „Suche läuft …“ (de) with a count; afterwards "12 items" / „12 Objekte“; no free-space segment.
- [x] Verified by: ExplorerBrowserUITests/SearchResultsViewTests, ExplorerCoreTests/FolderTemplatesTests, ExplorerStoresTests/ViewSettingsStoreTests, ExplorerModelTests/TagLocationProviderTests, ExplorerChromeUITests/StatusBarViewTests.

### SEARCH-G009 · Commands, drag and drop, and tag edits inside a tag view (P1)
- [x] Paste, New Folder and the command bar's New are disabled in a tag view; Open File Location navigates to the parent and Back returns to the tag view.
- [x] Dragging a file from a folder window onto the tag view background adds the tag without moving or copying the file; the status bar shows "Add Tag “Red”" / „Tag „Rot“ hinzufügen“ while hovering; ⌘Z removes the tag again.
- [x] Removing the tag from a row removes the row within 100 ms, selects the next row, and ⌘Z brings tag and row back.
- [x] Cut and Paste of a tagged file into another indexed folder keeps the row and updates its Folder cell.
- [x] Verified by: ExplorerCommandsTests/SearchCommandHandlerTests, ExplorerBrowserUITests/FolderReferenceDropTests, ExplorerModelTests/SearchAcceptanceTests, ExplorerModelTests/TagLocationProviderTests.

### SEARCH-G010 · Refining a tag view (searching within a tag) (P1)
- [x] The placeholder reads "Search “Red”" (en) / „„Rot“ durchsuchen“ (de).
- [x] In "Rot", typing "rechnung" shows only tagged items whose name contains "rechnung", filtered before the re-query arrives.
- [x] Choosing the This Mac segment shows untagged matches too and changes the breadcrumb to a This Mac search.
- [x] `tags:=Work` inside "Red" returns only items with both tags; ⎋ restores the full tag list with its selection.
- [x] Verified by: ExplorerModelTests/SearchSessionTests, ExplorerModelTests/SearchAcceptanceTests, ExplorerSearchTests/TagSearchTests.

### SEARCH-G011 · History entry, breadcrumb, address bar and session restore for tag views (P1)
- [x] Documents → Rot → Back returns to Documents with its selection; Forward returns to Rot; opening Rot again while shown adds no entry.
- [x] The breadcrumb reads "Tags › ● Rot"; clicking "Tags" opens the All Tags view; the Back menu lists "● Rot".
- [x] Typing `tag:rot` or `tag:"Projekt X"` in the address bar opens that tag view; edit mode shows `macexplorer://search?tag=Rot`.
- [x] Quitting and relaunching restores a tag tab; Reopen Closed Tab and Duplicate Tab restore/copy it; tag views never appear in Home ▸ Recent.
- [x] `TagRef` values named "rot" and "Rot" compare and hash equal, and so do the NFC and NFD spellings of "Grün".
- [x] Verified by: ExplorerCoreTests/BreadcrumbModelTests, ExplorerCoreTests/AddressResolverTests, ExplorerCoreTests/LocationHierarchyTests, ExplorerCoreTests/TagMatcherTests, ExplorerCoreTests/SessionStateCodingTests, ExplorerModelTests/TagLocationProviderTests.

### SEARCH-G012 · Tab title, window title, icon and accessibility of a tag view (P1)
- [x] On an en-US test account the red default tag's view is titled "Red"; on a de-DE account "Rot"; a label-only view is titled "Red" in English UI and "Rot" in German UI.
- [x] The tab icon is a filled dot in the tag colour (SF Symbol `tag` for colourless tags); the Window menu shows the same title and icon; the window has no proxy icon.
- [x] The tooltip reads "Items tagged “Red” on This Mac" / „Objekte mit dem Tag „Rot“ auf diesem Mac“; VoiceOver reads "Red, tag" / „Rot, Tag“.
- [x] Renaming the tag retitles open tabs immediately; long names truncate in the middle.
- [ ] Verified by: ExplorerChromeUITests/TabStripViewTests (snapshots: coloured and colourless, en/de), manual: VoiceOver on a tag tab.

### SEARCH-G013 · Tag name matching, legacy colour labels and tags in other languages (P1)
- [x] Fixtures: "Rot", "rot", "ROT" all appear in the "Rot" view; "Grün" in NFC and NFD both appear in "Grün"; "Grun" does not.
- [x] A label-6-only file appears in "Rot" and "Red" but not in a red tag named "Urgent".
- [x] On a German registry, a file tagged "Red" with colour 6 appears in "Red" and not in "Rot".
- [x] A tag named `A*B` does not match "AxB"; a tag named `Say "hi"` matches only itself.
- [x] The saved-search query string for a name with `"` or `\` is escaped (golden); a name with `*` is saved with `MacExplorerTag` only.
- [x] Verified by: ExplorerCoreTests/TagMatcherTests, ExplorerSearchTests/SpotlightBackendTests, ExplorerSearchTests/SpotlightIntegrationTests.

### SEARCH-G014 · Live updates, tag rename or delete, and performance (P1)
- [x] Tagging a file in Finder while the tag view is open makes it appear within 3 s; untagging removes it within 3 s; with `search.liveResults = false` tag views still update.
- [x] Renaming a tag with Rename Tag… retitles open tabs, updates their history entries and restarts the query; the progress row appears in the file operations UI.
- [x] Deleting the tag in Finder (last tagged item untagged) shows "The tag “Red” is no longer used on this Mac." / „Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet.“ with Show All Tags.
- [x] With 10,000 tagged fixture files the first batch arrives within 300 ms and gathering completes within 2 s; no update batch costs more than 8 ms on the main thread.
- [ ] Verified by: ExplorerModelTests/TagLocationProviderTests, ExplorerModelTests/SearchBudgetTests.tenThousandTaggedItemsArriveInBatchesWithoutBlockingTheMainThread, manual: tag and untag in Finder.

### SEARCH-G015 · Empty state, Spotlight coverage gaps and non-indexed volumes (P1)
- [x] A tag view without items shows "There are no items with the tag “Red”." / „Es gibt keine Objekte mit dem Tag „Rot“.“ with Show All Tags and Search Again in This Mac (which runs `tags:Red`).
- [x] With an external test volume set to `mdutil -i off`, the banner lists that volume; "Scan These Drives (slower)" finds a tagged file on it (P2 part).
- [x] With indexing disabled on the boot volume (test machine only) the full-view message with Spotlight Settings… and Scan Home Folder appears.
- [x] Network shares are never scanned by `TagCrawler`.
- [ ] Verified by: ExplorerBrowserUITests/PageBarsTests (aTagViewListsTheDrivesSpotlightDoesNotIndex, anUnindexedStartupVolumeReplacesTheViewWithAMessage), ExplorerBrowserUITests/SpecialPagesTests.specialPagesHaveTheirOwnEmptyStates, ExplorerModelTests/TagLocationProviderTests.tagViewsReportDrivesSpotlightDoesNotIndexAndScanThem, ExplorerSearchTests/CrawlerBackendTests.tagScansKeepTagMembersOnly, manual: non-indexed external volume.

### SEARCH-G016 · Saving, linking and reusing a tag view (P2)
- [x] ⌘S in the "Rot" view suggests "Rot.savedSearch"; the file contains `RawQuery` with the membership and hygiene clauses, `SearchScopes = ["kMDQueryScopeComputer"]` and `MacExplorerTag`.
- [x] Reopening the file in MacExplorer shows a tag view titled "Rot" with the colour dot.
- [x] In the "Rot" view, Copy Address (`address.copyAddress`) copies `macexplorer://search?tag=Rot` as text and opening that URL opens the "Rot" tag view (SRCH-092); Pin to Quick Access (`file.pinToQuickAccess`) creates a Quick access tag item.
- [ ] Manual: the saved file opens in Finder as a Smart Folder showing the same items.
- [ ] Verified by: ExplorerStoresTests/SavedSearchStoreTests, ExplorerCommandsTests/FileCommandsTests, manual: open in Finder.

### SEARCH-G017 · Tag suggestions in the search box (P2)
- [x] Typing "ro" on a German registry lists "Rot"; typing "red" in German UI also lists every colour-6 tag; at most 5 tags with counts are shown between Recent searches and Files.
- [x] ↩ on a tag row adds `tags:="Rot"` to the current folder search; ⌘↩ opens the "Rot" tag view in a new tab; the last row "Alle Objekte mit dem Tag „Rot“ anzeigen" opens it in the current tab.
- [x] Tag dots use the system tag colours in light and dark mode (snapshot).
- [x] Verified by: ExplorerChromeUITests/SearchFieldControllerTests.tagRowsAddTheConditionOrOpenTheTagView, ExplorerSearchTests/SuggestionProviderTests.

### SRCH-110 · Localisation of all search UI and messages (P0)
- [x] Every key of the SRCH-110 table exists in the String Catalogs with English and German values marked translated, and the placeholders match (`make l10n-check`).
- [x] With `-AppleLanguages (de)` the scope bar, Search Options menus, placeholders, status texts, banners and empty states show the German strings of §6.6 (snapshot in de); with an unsupported language (fr) the English strings appear.
- [x] German texts use „Objekte“ (never „Elemente“), the informal „du“, typographic „…“ quotes and a space before „…“ (lint over the German catalog values of the search keys).
- [x] German AQS keywords of Appendix C resolve only with German UI; English keywords resolve in both.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, ExplorerCoreTests/AQSKeywordTableTests (explicitGermanAliasesNeedGermanUI, explicitEnglishAliasesResolveInBothLanguages), AppTests/LocalizationE2ETests.

### Cross-referenced IDs
- [ ] SRCH-006 → see VIEW-121, VIEW-187
- [x] SRCH-095 → see VIEW-060
- [x] SRCH-096 → see VIEW-062
- [x] SRCH-097 → see VIEW-065


## 7. Command surfaces: command bar, ribbon mapping, context menus, Send To, Open With, keyboard

Acceptance criteria for §6.7. Test suites follow the naming of plan §9 (`<Package>Tests/<Component>Tests`, hosted `AppTests/<Scenario>E2ETests`); "manual" items are executed on a clean user account with the release build. Every German string is checked with the app language set to German (`-AppleLanguages (de)`).

### CMD-001 · Command bar container (P0)
- [x] A new window shows the command bar in row 3 with New ▾ | Cut, Copy, Paste, Rename, Share, Delete | Sort ▾ | View ▾ | Filter ▾ | … | Details in this order, in every location including plain folders (Filter ▾ present everywhere, D-14); ⌥⌘T hides and shows it in all open windows.
- [x] New ▾: clicking the main part creates a new folder, the ▾ part opens New ▸; New is disabled in Home, This Mac, Network, Trash and search results. ⌥-click on Delete asks for permanent deletion; in the Trash the Delete button deletes permanently after confirmation.
- [x] Contextual groups appear exactly per Appendix A §6.2: selecting two JPEGs shows Set as Desktop Picture, Rotate Left, Rotate Right; opening the Trash shows Empty Trash and Restore All Items, which becomes "Restore Selected Items" with a selection; a plain folder shows no contextual group and no extra separator.
- [x] Narrowing the window collapses labels and overflows items in the §6.4 order; New, the clipboard group, "…" and Details never move into the overflow; the Icons Only / Always Show Labels modes apply in all windows.
- [x] Keyboard: F6 reaches the bar; ←/→ move between buttons, Space/↩ activate, ↓ opens a ▾ menu. VoiceOver reads each button's localized title (en/de) and its shortcut as help; the bar is exposed with the toolbar role.
- [x] Hovering an enabled button shows a visible rounded fill (`Theme.buttonHoverFill`, 8 % black light / 11 % white dark, 16 % with Increase Contrast); pressing it or opening its ▾ menu shows a stronger one (`Theme.buttonPressedFill`); disabled buttons never highlight. The navigation bar and status bar buttons share it.
- [x] The split New ▾ button draws its divider between the label and the ▾ with an empty gap of at least 4 pt on both sides (left-to-right and right-to-left); the ▾ part is the hit area for the menu.
- [x] Verified by: ExplorerChromeUITests/CommandBarViewTests, ExplorerCoreTests/CommandBarLayoutTests, ExplorerCommandsTests/FileCommandHandlerTests, ExplorerCommandsTests/TrashCommandsTests, ExplorerChromeUITests/ChromeControlsAcceptanceTests, ExplorerDesignTests/BarButtonHighlightTests, ExplorerChromeUITests/CommandBarSplitDividerTests

### CMD-012 · See more (…) menu (P1)
- [x] In a folder with nothing selected the menu lists Undo ⟨action⟩, Pin to Quick Access (current folder), Select All, Select None, Invert Selection, Properties…, Options, Customize Command Bar… in this order; Undo is disabled when nothing can be undone.
- [x] In This Mac and Network it adds Map Network Drive…, Disconnect Network Drive…, Add a Network Location…; with a selection it adds Copy as Path, Compress to ZIP File, Open in Terminal; overflowed bar items appear in bar order (▾ items as submenus).
- [x] "Options" opens Settings on the General tab; German titles read „Mehr anzeigen“ (tooltip) and „Optionen“.
- [x] Verified by: ExplorerChromeUITests/CommandBarViewTests, ExplorerCoreTests/CommandBarLayoutTests, ExplorerCommandsTests/AppCommandsTests

### CMD-019 · Command bar button states and tooltips (P1)
- [x] With no selection Cut, Copy, Rename, Share and Delete are dimmed but present; with a folder selected Share is enabled; with two items selected Rename is enabled; Paste is enabled only when the pasteboard holds files and the location is writable.
- [x] Hovering Cut shows "Cut (⌘X)" in English and „Ausschneiden (⌘X)“ in German; Rename shows "Rename (fn F2)" while standard function keys are off; Back's chord follows the keyboard layout (⌘Ö on German).
- [x] Enabled states of the bar and of the Edit/File menu items are identical for the same context (test matrix of five contexts).
- [x] Verified by: ExplorerChromeUITests/CommandBarViewTests, ExplorerCommandsTests/FileCommandHandlerTests

### CMD-048 · Quick Access Toolbar (QAT) → Customize Command Bar (P1)
- [x] View ▸ Customize Command Bar… opens a sheet listing every action, toggle and submenu command by category, with search; adding Undo and Properties, removing Share and reordering Sort before New changes the bar of every open window immediately.
- [x] The layout persists across relaunch; "…" (See more) cannot be removed; contextual groups are not listed as customizable.
- [x] Restore Defaults / „Standard wiederherstellen“ asks for confirmation and then restores the Appendix A §6.1 layout.
- [x] A stored layout with an unknown Command ID loads without that item (log entry); a corrupt layout file yields the default layout.
- [x] Verified by: ExplorerDialogsUITests/CustomizeCommandBarSheetTests, ExplorerStoresTests/CommandBarLayoutStoreTests

### CMD-510 · Default toolbar and command bar layout (Windows 11 order) (P0)
- [x] `CommandBarLayout.default` equals the Appendix A §6.1 list and `ui.commandBar.items` defaults to it.
- [x] A first-launch window shows the rows tab strip → navigation bar → command bar in this order (snapshot en/de, light/dark).
- [ ] Verified by: ExplorerCoreTests/CommandBarLayoutTests, manual: `make snapshots` main window review

### CMD-175 · Optional "Ribbon panel" UI and the ribbon-to-menu mapping (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative command bar, menu bar and Help ▸ Search; no ribbon or ribbon-panel command exists in the catalog.
- [x] Mapping test: every research ID CMD-040…CMD-174 is listed in the feature IDs of a Command ID that appears in the menu bar, or in the documented not-applicable list.
- [x] *Help ▸ Coming from Windows* contains the ribbon mapping table (ribbon tab ▸ group ▸ command → Mac menu path and chord) in English and German.
- [ ] Verified by: ExplorerCoreTests/CommandCatalogTests, manual: check docs/FEATURES.md and the Coming from Windows page

### CMD-047 · Ribbon minimise/expand, "Show the ribbon", Ctrl+F1 (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative View ▸ Hide Command Bar (⌥⌘T).
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-049 · KeyTips (Alt navigation of the ribbon) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative Help ▸ Search, menu type-select and Keyboard navigation.
- [x] Typing "Extract" into the Help menu search field lists File ▸ Extract All… and choosing it runs the command (every command is in the menu bar).
- [x] *Help ▸ Coming from Windows* contains the sentence "Use Help ▸ Search to run any command" / „Nutze Hilfe ▸ Suchen, um einen beliebigen Befehl auszuführen“.
- [ ] Verified by: AppTests/MainMenuE2ETests, manual: Help menu search

### CMD-105 · Share › Send › Fax (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative Send To ▸ Mail Recipient or Print….
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-190 · Windows 11 modern context menu (structure) (P0)
- [x] Right-click, ⌃-click, two-finger click, ⇧F10, ⌃↩ and ⇧⌘M each open the context menu of the target; keyboard invocation positions it at the focused item's rectangle.
- [x] Right-clicking an unselected item selects it before the menu opens; right-clicking empty space clears the selection and opens the background menu.
- [x] The first item of the Open group is bold; items with no meaning for the target are absent, unavailable ones disabled; no menu starts or ends with a separator or contains two adjacent separators.
- [x] With five files selected the titles read "Open 5 Items" / „5 Objekte öffnen“ and "Move 5 Items to Trash" / „5 Objekte in den Papierkorb legen“.
- [x] Opening a context menu on a folder of 10,000 items performs no synchronous directory enumeration; Open With, Send To, Quick Actions, Services and Share are filled only when their submenu opens.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-191 · "Show more options" (classic Windows 10 context menu) (P0)
- [x] With `files.contextMenu.style` = full, the More Options items appear inline at the submenu's position between separators and no More Options submenu exists.
- [x] With the compact style, ⌥-right-click and ⇧-right-click open the full style once; the next plain right-click opens the compact style again.
- [x] No menu replaces itself while open (there is no "Show more options" item that reopens a second menu).
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-256 · "Show more options" item (itself) (P0)
- [x] The compact file menu contains "More Options ▸" / „Weitere Optionen“ directly before Move to Trash / Properties with Print…, Send To ▸, Create Alias, Copy Path As ▸, Give Access To ▸, Restore Previous Versions…, Check Security…, Show in Finder in this order.
- [x] When every child is hidden (for example all hidden through `files.contextMenu.hiddenCommands`), the submenu itself is absent; `file.moreOptionsMenu` does not appear in the menu bar.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerDesignTests/ContextMenuBuilderTests

### CMD-192 · Extended verbs (Shift held while opening the menu) (P1)
- [x] Holding ⌥ with the file context menu open swaps Open → Open and Close Window, Open With ▸ → Always Open With ▸, Copy as Path → Copy as Pathname (Unquoted), Move to Trash → Delete Permanently…; releasing ⌥ swaps back; German titles as in the catalog.
- [x] Opening Send To ▸ with ⌥ held lists Desktop, Documents, Downloads, Movies, Music, Pictures and Public after the regular entries.
- [x] No menu offers Open PowerShell/command window here, Open Linux shell here, Run as different user, Open in new process, Open as Portable Device or Pin to Start.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-246 · Icon row commands (Cut / Copy / Paste / Rename / Share / Delete) (P0)
- [x] Default setting: Cut, Copy, Rename, Share and Move to Trash are text items; no icon row exists.
- [x] With "A row of icons": the row appears at the top of the menu (at the bottom when the menu opens upwards near the screen's bottom edge); the text items are gone; Paste appears only for folders and the background; each button has a tooltip "Title (chord)" and an accessibility label in en/de.
- [x] In the icon row ←/→ move between buttons, ↩ or Space activates, ↑/↓ leave the row.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-205 · "Manage file ▸" flyout (P2)
- [x] With `files.contextMenu.groupManageFile` on, an image's menu has "Manage File ▸" / „Datei verwalten“ right after the Open group containing Compress To ▸, Copy as Path, Rotate Right, Rotate Left, Set as Desktop Picture, and these items are no longer at their previous positions.
- [x] With the setting off (default) no Manage File submenu exists.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests

### CMD-194 · Context menu customisation (P2)
- [x] Settings ▸ Files ▸ Context menus shows the seven controls with the Appendix B labels in English and German; each change is visible in the next opened context menu without relaunch.
- [x] Unchecking Send To in "Hide commands" removes Send To ▸ from every context menu but not from the File menu; turning "Show Properties at the bottom" off moves Properties… into the first group.
- [x] The preview next to the controls reflects the current settings; the tab's Restore Defaults asks for confirmation and restores the Appendix B defaults.
- [x] Verified by: ExplorerDialogsUITests/SettingsFilesTabTests, ExplorerDesignTests/ContextMenuBuilderTests

### CMD-193 · Access keys in context menus and menus (P2)
- [x] No menu title contains an ampersand mnemonic or underline.
- [x] In an open file context menu typing "pro" selects Properties… and ↩ invokes it.
- [x] Verified by: AppTests/ContextMenuE2ETests

### CMD-196 · Multi-selection limit for Open/Print/Edit (MultipleInvokePromptMinimum) (P2)
- [x] With 16 files selected, Open, Print… and Edit are visible in the context menu; ↩ shows "Are you sure you want to open 16 items?" / „Möchtest du wirklich 16 Objekte öffnen?“; [Cancel] opens nothing, [Open] (↩) opens all 16.
- [x] With exactly 15 files no question is asked; with `files.confirmOpeningMoreThan` = 5, six files ask.
- [x] Print… on more than the limit asks with the print wording and [Print] / [Drucken].
- [x] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, ExplorerCommandsTests/OpenCommandsTests, ExplorerSystemTests/ApplicationServiceTests, ExplorerDialogsUITests/ConfirmationDialogsTests, ExplorerModelTests/OpenIntentResolverTests

### CMD-336 · Context menu (Shift+F10) (P1)
- [x] ⇧⌘M (and ⇧F10, ⌃↩) opens the context menu of the focused element: selected item in the list, focused tree node, focused tab, focused breadcrumb segment, focused column header; with the list focused and nothing selected, the background menu.
- [x] Window ▸ Show Context Menu / „Kontextmenü anzeigen“ shows ⇧⌘M; with ⌥ held the full style opens.
- [x] VoiceOver's "Show menu" (VO-⇧-M) opens the same menu (`accessibilityPerformShowMenu`).
- [x] Verified by: ExplorerChromeUITests/ChromeControlsAcceptanceTests, AppTests/MenuChordsE2ETests, AppTests/ContextMenuE2ETests

### CMD-366 · Menu (Application) key (P2)
- [x] A PC keyboard's Menu key (key code 0x6E) in the item list opens the focused item's context menu at its rectangle.
- [x] While the rename, address or search field edits, the Menu key opens no file context menu; on a keyboard without the key, ⇧⌘M and ⌃↩ open the same menu.
- [x] Verified by: ExplorerBrowserUITests/KeyInputRoutingTests (synthesized key code 0x6E)

### CMD-418 · Touch: long-press / press-and-hold = right-click (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative two-finger click/tap, ⌃-click and ⇧⌘M.
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-511 · Context menu default layout (Mac compact style) (P0)
- [x] Every item menu of Appendix A §5.2–§5.10 follows the group order Open | Clipboard | Organize and share | type-specific | cloud | AI Actions | Tags | Extensions | More Options | Move to Trash | Properties (groups may be empty and then vanish).
- [x] `ContextMenuLayout` lists equal the Appendix A §5 lists item by item for file, folder, multiple items, background, application, alias, image, archive and disk image.
- [x] The AI submenu is titled "AI Actions" / „KI-Aktionen“.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### CMD-270 · Single file (P0)
- [x] The context menu of a `.txt` file lists, in order: Open (bold), Open With ▸, Edit with TextEdit, Quick Look | Cut, Copy, Rename, Duplicate | Share ▸, Compress To ▸, Copy as Path, Add to Favorites | Tags row, Tags… | Quick Actions ▸, Services ▸ | More Options ▸ | Move to Trash | Properties….
- [x] A font file shows Install Font and Install Font for All Users…; a `.sh` file shows Run in Terminal and Run in Terminal as Administrator; an `.m4a` file shows Play, Play All, Add to Music Playlist…; a `.txt` file shows none of these.
- [x] An iCloud Drive file shows the cloud provider submenu; a local file does not.
- [x] German titles match the catalog (for example „Öffnen mit“, „Übersicht“, „Duplizieren“, „Eigenschaften …“).
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-271 · Multiple files (P0)
- [x] Selecting a `.txt` and a `.png` shows Open With ▸ only if both share an app, and never Open in New Tab; selecting three folders shows "Open 3 Folders in New Tabs".
- [x] Rename is present (numbered rename), Batch Rename… and New Folder with Selection (%lld Items) are present; Compress %lld Items To ▸ names the archive after the right-clicked item.
- [x] Pin to Quick Access appears only when all targets are folders, Add to Favorites only when all are files; Properties… opens one combined window.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-272 · Folder (P0)
- [x] A folder's menu lists Open (bold), Open in New Tab, Open in New Window | Cut, Copy, Rename, Duplicate (+ Paste Into Folder when the pasteboard holds files) | Pin to Quick Access, Share ▸, Compress To ▸, Copy as Path | Open in Terminal | Tags | Quick Actions ▸, Services ▸ | More Options ▸ (Send To ▸, Create Alias, Include in Library ▸, Copy Path As ▸, Give Access To ▸, Restore Previous Versions…, Customize This Folder…, New Disk Image from “%@”…, Folder Actions Setup…, Show in Finder) | Move to Trash | Properties….
- [x] Paste Into Folder pastes the pasteboard's files into that folder, not into the current folder.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, AppTests/ContextMenuE2ETests

### CMD-273 · Folder background (empty area of a folder view) (P0)
- [ ] Right-clicking empty space clears the selection and shows View ▸, Sort By ▸, Group By ▸, Refresh | Paste, Paste Alias | Undo ⟨action⟩, Redo ⟨action⟩ | New ▸, New Folder | Open in Terminal | Import from iPhone or iPad ▸ | More Options ▸ | Customize This Folder…, Show View Options | Properties….
- [ ] Paste Alias and Paste are disabled without files on the pasteboard; Paste as New File appears when the pasteboard holds text or an image; Undo shows the action name ("Undo Rename" / „„Umbenennen“ widerrufen“; after a one-item rename followed by the item's name, D-77).
- [ ] In the Details layout a right-click on the empty part of a row beyond the name opens the background menu (VIEW-183 rule); Properties… shows the current folder.
- [ ] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-277 · Shortcut (`.lnk`, Finder alias, symlink) (P1)
- [x] An alias to a folder shows Open, Show Original, Quick Look | Cut, Copy, Rename, Duplicate | Copy as Path, Pin to Quick Access | … | Properties… (opens on the Alias tab); an alias to a file shows Share ▸ and Add to Favorites instead of Pin.
- [x] A broken alias additionally shows Fix Alias…; Show Original is disabled.
- [x] Open opens the resolved target (a folder alias navigates into the target folder).
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-278 · Executable / Mac application bundle / script (P1)
- [x] An app in /Applications shows Open, Show Package Contents, Add to Dock, Check Security… and Uninstall “%@”… instead of Move to Trash; the same app on the Desktop shows Move to Trash.
- [x] Open Using Rosetta appears only for universal apps on Apple Silicon.
- [x] No menu offers Run as administrator for a GUI app, Troubleshoot compatibility or Run as different user.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-253 · Install verbs (fonts, certificates, packages, drivers) (P2)
- [x] Install Font on a valid `.ttf` copies it to `~/Library/Fonts` (test home), selects nothing else, and ⌘Z removes it again; an invalid font file shows "“%@” is not a valid font file." / „„%@“ ist keine gültige Schriftdatei.“ and copies nothing.
- [x] Install Font for All Users… asks for administrator authorization before writing to `/Library/Fonts`; cancelling writes nothing.
- [x] Open on a `.pkg`, a `.cer` and a `.mobileconfig` hands the file to Installer, Keychain Access and System Settings; no install verb is shown for `.msi`/`.inf`/`.msix`.
- [ ] Verified by: ExplorerCommandsTests/ToolsCommandHandlerTests (temporary Fonts folder), manual: install a font for all users

### CMD-279 · Image file (P1)
- [x] A `.jpg` menu shows Open, Open With ▸, Edit with Preview, Quick Look | Rotate Left, Rotate Right, Set as Desktop Picture | … | Convert Image…, Create PDF | … | Properties….
- [x] AI Actions ▸ (Remove Background, Blur Background, Visual Look Up) appears only when Apple Intelligence is available and `integrations.ai.enabled` is on.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-280 · Zip archive (and `.7z/.rar/.tar*`) (P1)
- [x] A `.zip` menu shows Open (bold, browses inside), Open in New Tab, Extract All…, Extract To ▸, Open With ▸, Quick Look; Extract Here and Extract to “%@” appear only with `files.archives.extraExtractCommands` on.
- [x] The same list appears for `.7z`, `.rar`, `.tar`, `.tar.gz`.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-282 · Disk image (P1)
- [x] A `.dmg` menu shows Mount (bold, German „Aktivieren“), Open With ▸, Verify, Quick Look | …; Burn Disc Image… appears only when a burner is present.
- [x] A `.vhdx` menu shows Mount disabled with the tooltip "macOS cannot mount VHD images" / „macOS kann keine VHD-Images aktivieren“.
- [x] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests

### CMD-209 · Send to ▸ (mechanics) (P1)
- [x] File ▸ Send To ▸ / „Senden an“ lists, in order: Compressed (zipped) Folder, Desktop (Create Alias), Documents, Mail Recipient, AirDrop, the mounted removable/ejectable/network volumes, the Send To folder entries (sorted by name), a separator and Customize Send To…; with ⌥ held the seven home subfolders follow the Send To folder entries.
- [x] An alias to a test folder placed in the Send To folder appears with its icon; choosing it **copies** the selection into that folder (the source remains; same-volume target included), with the conflict dialog on name clashes and ⌘Z removing the copies; an alias whose original is missing is not listed.
- [x] An alias to an app in the Send To folder opens the selected files with that app.
- [x] Customize Send To… creates `~/Library/Application Support/MacExplorer/SendTo/` if missing (injected base directory in tests) and opens it in a new tab.
- [x] Send To is disabled for Trash items and archive entries; it appears inside More Options ▸ of file, folder, multiple-item, app and alias menus and inline in the full style.
- [x] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests, ExplorerCommandsTests/ShareCommandsTests, ExplorerCoreTests/MenuLayoutTests

### CMD-210 · Send to › Compressed (zipped) folder (P1)
- [x] Sending one file `a.txt` creates `a.zip` next to it; sending `a.txt` and `b.txt` (right-clicked `b.txt`) creates `b.zip`; a second run creates `b (2).zip`; the new archive is selected and in rename mode.
- [x] The entry is titled "Compressed (zipped) Folder" / „ZIP-komprimierter Ordner“; with the default metadata option the archive contains no `.DS_Store` and no `__MACOSX` entries.
- [x] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests, ExplorerOperationsTests/ArchiveWriterTests

### CMD-211 · Send to › Desktop (create shortcut) (P1)
- [x] Sending `Report.pdf` creates the alias `Report.pdf - Alias` on the (test) Desktop with Windows naming, `Report.pdf - Alias (2)` on a second run; with `files.copyNaming` = finder the name is `Report.pdf alias` (German `Report.pdf Alias`); with `files.aliasKind` = symbolic links a symbolic link is created.
- [x] The alias resolves to the original; ⌘Z removes it; no rename mode starts.
- [x] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests, ExplorerOperationsTests/FileOperationEngineTests

### CMD-213 · Send to › Documents (P1)
- [x] Sending a file copies it into the (test) Documents folder; the source remains; a name clash shows the conflict dialog; ⌘Z removes the copy.
- [x] The entry is titled "Documents" / „Dokumente“ and Send To is disabled for items in the Trash.
- [x] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests

### CMD-216 · Send to › Mail recipient (P2)
- [x] Mail Recipient / „E-Mail-Empfänger“ opens a new message in the default mail app with the selected files attached; for images the picture-size choice of DEV-141 appears first.
- [x] The entry is disabled when the mail service reports it cannot take the selection.
- [ ] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests (fake sharing service), manual: send two files to Mail

### CMD-217 · Send to › Fax recipient (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative Send To ▸ Mail Recipient; Send To contains no fax entry.
- [ ] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests, manual: check docs/FEATURES.md

### CMD-218 · Send to › Bluetooth device (P2)
- [x] Send To ▸ AirDrop opens the AirDrop picker for the selected files and folders.
- [x] The ⌥ alternate Bluetooth Device / „Bluetooth-Gerät“ exists only when Bluetooth File Exchange is installed (test with a fixture app path) and is absent otherwise.
- [ ] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests, manual: AirDrop a folder to another Mac

### CMD-220 · Send to › Removable / optical / network drives (P1)
- [x] Mounting a test disk image (removable, ejectable) adds an entry with its volume name and icon while the submenu is reopened; choosing it copies the selection to the volume root; unmounting removes the entry.
- [x] A read-only volume is listed disabled; the internal startup volume and optical discs are not listed.
- [x] Verified by: ExplorerCommandsTests/ShareCommandHandlerTests

### CMD-201 · Open with ▸ (P0)
- [ ] For a `.txt` file the submenu shows the default app first as "TextEdit (default)" / „TextEdit (Standard)“, then the other capable apps sorted by name with icons, then App Store… and Choose Another App…; folders have no Open With.
- [ ] Choosing an app with three files selected opens all three in that app with one request; the file's default app is unchanged afterwards (`urlForApplication(toOpen:)` returns the old app).
- [ ] For a `.txt` and a `.png` without a common app, Open With is hidden; with a common app only the intersection is listed.
- [ ] With ⌥ held the item reads "Always Open With" / „Immer öffnen mit“; choosing an app makes it the default for that file only (another `.txt` keeps its default) and a check mark marks it next time.
- [ ] The submenu is built when it opens and the context menu itself opens without waiting for Launch Services.
- [ ] Verified by: ExplorerCommandsTests/FileCommandHandlerTests, ExplorerSystemTests/ApplicationServiceTests, AppTests/OpenWithE2ETests

### CMD-202 · "Choose another app" dialog (P1)
- [ ] Choose Another App… opens a sheet titled "Select an app to open this .txt file" / „Wähle eine App zum Öffnen dieser .txt-Datei aus“ with Current default, Suggested apps, "Show all apps", a search field, Browse… and Find in the App Store.
- [ ] [Just Once] (↩) opens the file with the chosen app and changes no default; [Always] makes the app the default for all `.txt` files and opens the file; ⎋ cancels without opening.
- [ ] Typing "Text" in the search field filters the lists to matching app names; "Show all apps" lists apps from /Applications, /System/Applications and ~/Applications (test fixture folder).
- [ ] For a file with an unknown extension, [Always] falls back to the per-file default and shows the fallback message in English and German.
- [ ] The sheet has exactly two buttons, [Just Once] („Nur einmal“, default button, ↩) and [Always] („Immer“); no per-file button exists, the per-file default comes from Always Open With ▸ (CMD-201).
- [ ] For a `.txt` fixture, [Always] records one `setDefaultApplication(at:toOpen:)` call for `public.plain-text` and no per-file call (fake workspace) and opens the file; [Just Once] opens the file and records no `setDefaultApplication` call; ⎋ cancels without opening.
- [ ] [Always] is disabled for a multiple selection of different types.
- [ ] Verified by: ExplorerDialogsUITests/ChooseApplicationSheetTests, AppTests/OpenWithE2ETests, manual: choose [Always] for a `.txt` file and confirm Finder's Get Info ▸ Open with shows the chosen app

### CMD-203 · "Always use this app" / change default app (P1)
- [ ] Read-back setup (hosted): files `a.mxfixture` and `b.mxfixture` of a test-only document type that the fixture apps Old (the current default) and New both claim, registered from the test's temporary folder, so no default of the user's real types changes; the test restores Old and unregisters both apps afterwards. After each entry point, `NSWorkspace.shared.urlForApplication(toOpen:)` is read for `a` and `b` (URL overload) and for the type (`UTType` overload).
- [ ] [Always] in Choose Another App… for `a` (type-wide): New for `a`, `b` and the type. For a file with an unknown extension the CMD-202 fallback applies instead: New for that file only.
- [ ] Always Open With ▸ New on `a` (this file only): New for `a`; Old for `b` and for the type.
- [ ] Properties ▸ General ▸ "Opens with:" New + [Change All…] on `a`, confirmed (type-wide): New for `a`, `b` and the type. Cancelling the confirmation leaves `b` and the type at Old.
- [ ] After each entry point, Finder's Get Info ▸ Open with shows the same app for `a` and `b` as the read-back.
- [ ] No code path changes a default app without one of these explicit user actions (code review + test that opening a file never calls `setDefaultApplication`).
- [ ] A refused change shows an alert naming the app and the type; nothing is changed silently.
- [ ] Verified by: ExplorerSystemTests/ApplicationServiceTests (injected Launch Services fake), AppTests/OpenWithE2ETests (real Launch Services, fixture type; runs only with `TEST_RUNNER_MACEXPLORER_LAUNCH_SERVICES_TESTS=1`, because macOS 27 asks the user to confirm each change of a type's default app (CoreServicesUIAgent), so a person answers the prompts during the run, docs/RELEASING.md), manual: Finder Get Info ▸ Open with after each entry point

### CMD-195 · Third-party context menu extensions → Quick Actions and custom actions (P2)
- [x] Quick Actions ▸ / „Schnellaktionen“ lists the Shortcuts enabled in Settings ▸ Integrations ▸ Quick Actions, then matching Automator workflows from the (test) Services folder, then matching custom actions; it is a submenu by default and moves into the main menu with `files.contextMenu.quickActions` = mainMenu.
- [x] A custom action with the template `printf '%s\n' %F > "$HOME/out.txt"` run on two files whose names contain spaces writes both paths correctly (each placeholder value shell-quoted); a failing command (exit 3) shows an alert with the action name and exit status 3.
- [x] An action whose filter is `public.image` is hidden for a `.txt` file; custom actions persist across relaunch in `CustomActionsStore`.
- [x] Shortcuts and Automator are invoked through `Process` argument arrays (no shell interpolation of file names).
- [ ] Verified by: ExplorerCommandsTests/ToolsCommandHandlerTests, ExplorerStoresTests/CustomActionsStoreTests, ExplorerSystemTests/QuickActionServiceTests, manual: run a Shortcuts Quick Action on a file

### CMD-257 · Mac-native context menu additions (Quick Look, Tags, Services …) (P1)
- [x] The file menu contains Quick Look “%@”, Duplicate, the Tags colour row with Tags…, Services ▸ and (in More Options ▸) Show in Finder; the background menu contains Import from iPhone or iPad ▸.
- [x] Clicking a colour in the Tags row adds that tag to all selected items, clicking it again removes it; the change is undoable.
- [x] With "Show Mac additions" off, Quick Look, Tags, Show in Finder and Services disappear from every context menu, while the File menu still contains them.
- [x] With Terminal's "New Terminal at Folder" service enabled, the folder menu's Services ▸ lists it and choosing it opens Terminal at that folder; Show in Finder reveals the item in Finder even when MacExplorer is the default file viewer.
- [ ] Verified by: ExplorerDesignTests/ContextMenuBuilderTests, AppTests/ContextMenuE2ETests, manual: Services and Show in Finder with MacExplorer as default file viewer

### CMD-500 · MacExplorer (application) menu (P0)
- [ ] The menu contains About MacExplorer | Settings… ⌘, | Make MacExplorer the Default File Browser… (title "Restore Finder as Default…" while MacExplorer is the default) | Empty Trash… ⇧⌘⌫, Trash Settings… | Services ▸ | Hide MacExplorer ⌘H, Hide Others ⌥⌘H, Show All | Quit MacExplorer ⌘Q, in this order, with the German titles of the catalog.
- [x] There is no ⌥ variant of Empty Trash without confirmation; Empty Trash… always shows the confirmation.
- [ ] Verified by: AppTests/MainMenuE2ETests

### CMD-501 · File menu (P0)
- [x] The File menu („Ablage“) contains every item of Appendix A §4 "File" in the listed order and groups; every item is a Command ID from the catalog (menu snapshot test in en and de).
- [x] With a `.txt` file selected, Mount, Eject, Extract All… and Restore are present but disabled; Image ▸ and Media ▸ are hidden; with a `.jpg` selected Image ▸ appears.
- [x] Holding ⌥ turns Open into Open and Close Window, Open With ▸ into Always Open With ▸, Close Tab into Close All Windows (⌥⌘W) and Move to Trash into Delete Permanently….
- [x] Verified by: AppTests/MainMenuE2ETests, ExplorerCoreTests/MenuLayoutTests

### CMD-502 · Edit menu (P0)
- [x] The Edit menu („Bearbeiten“) contains Undo/Redo with action names, Cut, Copy, Paste (⌥: Move Item Here), Paste Alias, Paste as New File, Paste and Match Style, Copy as Path (⌥: Copy as Pathname (Unquoted)), Copy Path As ▸, Copy To ▸, Move To ▸, Select All, Select None, Invert Selection, Toggle Selection of Focused Item, Find ▸, Show Clipboard and the system items, in this order.
- [x] After renaming a file, the first item reads "Undo Rename “<name>”" / „„Umbenennen“ von „<name>“ widerrufen“ (D-77: a one-item rename names the item).
- [x] Verified by: AppTests/MainMenuE2ETests, ExplorerCoreTests/MenuLayoutTests

### CMD-503 · Edit › Find submenu (Search Tools) (P1)
- [x] Edit ▸ Find ▸ / „Suchen“ contains Find… ⌘F, Find in This Mac ⌥⌘F, Find in “%@”, Search In ▸, Search Again In ▸, Search Options ▸, Advanced Options ▸, Recent Searches ▸, Save Search…, Search in New Tab, Close Search.
- [x] Save Search… (⌘S) is enabled only in search results and tag views; Search Options ▸ Size lists the Appendix C §C.3.2 bucket labels.
- [x] Verified by: AppTests/MainMenuE2ETests

### CMD-504 · View menu (P0)
- [x] The View menu („Darstellung“) contains the eight layouts with ⌃⇧1…⌃⇧8 as a radio group, Sort By ▸ and Group By ▸ with their chords, Navigation Pane ▸, Details Pane ⌥⌘I, Preview Pane ⇧⌘P, Show ▸, Refresh ⌘R, Command Bar ⌥⌘T, Customize Command Bar…, Command Bar Labels ▸, Status Bar ⌘/, Show View Options ⌘J and Enter Full Screen.
- [x] There is no Columns layout, no Gallery layout, no Show Ribbon Panel and no Customize Toolbar… item.
- [x] The current layout, sort key and grouping carry check marks that follow the active tab.
- [x] Verified by: AppTests/MainMenuE2ETests, ExplorerCoreTests/MenuLayoutTests

### CMD-505 · Go menu (P0)
- [x] The Go menu („Gehe zu“) contains Back ⌘[, Forward ⌘], Up ⌘↑, Enclosing Folder in New Tab ⌃⌘↑ | Home ⌥⇧⌘H, Gallery, This Mac, Network ⇧⌘K, Libraries, Tags ▸, Trash ⇧⌘B | the standard folders with the Finder chords | Pinned/Frequent/Recent Folders ▸, History ▸ | Go to Folder… ⇧⌘G, Edit Address ⌘L, Show Address History F4, Address Bar ▸ | Connect to Server… ⌘K.
- [x] Every Go item navigates the active tab to its location (spot test of five items in a hosted test).
- [x] Verified by: AppTests/MainMenuE2ETests

### CMD-506 · Tools menu (P1)
- [x] The Tools menu („Extras“) contains the network, drive, disk image, cloud, libraries, security/run, custom actions, System ▸, Import Finder Sidebar Favorites…, Clear History… and Folder Options… groups of Appendix A §4 in that order.
- [x] Folder Options… opens Settings on the General tab; Clear History… asks for confirmation (D-10).
- [x] Verified by: AppTests/MainMenuE2ETests

### CMD-507 · Window menu (P0)
- [x] The Window menu („Fenster“) contains Minimize ⌘M (⌥: Minimize All), Zoom, the system tiling items, Move Window to Main Display | Show Previous Tab ⌃⇧⇥, Show Next Tab ⌃⇥, Go to Tab ▸, Move Tab Left/Right | Duplicate Tab, Reopen Closed Tab ⇧⌘T, Close Other Tabs, Close Tabs to the Right, Move Tab to New Window, Merge All Windows | Move Focus to Next Pane F6, Move Focus to Previous Pane ⇧F6, Show Context Menu ⇧⌘M | File Operations | Bring All to Front | the window list.
- [x] macOS inserts its tiling items and the window list (the menu is `NSApp.windowsMenu`); there is no Show All Tabs item.
- [x] Verified by: AppTests/MainMenuE2ETests

### CMD-508 · Help menu (P1)
- [x] The Help menu („Hilfe“) starts with the system search field, followed by MacExplorer Help, Keyboard Shortcuts, Shortcut Diagnostics…, Coming from Windows | What's New in MacExplorer, Set Up MacExplorer…, Collect Diagnostics….
- [x] F1 and (on US) ⌘? open MacExplorer Help in the app's language; ⌥-click on the Help title shows the Debug menu, a normal click does not.
- [x] Coming from Windows exists in English and German and covers Space = Quick Look, ⌘D = Duplicate, ⌘E = Eject, the ⌃ layout keys, per-layout keys and the ribbon mapping.
- [ ] Verified by: AppTests/MainMenuE2ETests, manual: read Coming from Windows in both languages

### CMD-000 · Keymap policy and presets (P0)
- [x] Both presets are complete: for every Command ID in the catalog, `KeyBindingPreset.windows` and `.finder` either contain bindings or an explicit "unbound" entry; the differences between the presets equal the table of Appendix A §1.2 (↩, ⌫, ⌘1–⌘4, ⌘R, ⌘Y, ⇧⌘C, ⇧⌘T, ⌥Space/⇧Space, ⌥-double-click, ⌘⌫ in Trash, sort/group digit order).
- [x] `KeyBindings.json` round trip: an override `"tools.openInTerminal": ["ctrl+shift+cmd+t"]` makes ⌃⇧⌘T open Terminal; `[]` removes all bindings of a command; an unknown command, a malformed chord and a reserved chord (`cmd+space`) are ignored with a `stores` log entry and the file content on disk is unchanged afterwards.
- [x] Switching Settings ▸ Keyboard from Windows to Finder-compatible shows a confirmation listing the changed bindings; after confirming, ↩ renames, `keyboard.returnKeyRenames` = true and `keyboard.bindingOverrides` is empty; *Reset to Preset* clears overrides without changing the preset.
- [x] The key recorder refuses ⌘Space, ⌥L (German: types @) and an F-key-only binding for a command without a menu item, shows the conflicting command for a chord used in the same scope and reassigns only after "Replace" / „Ersetzen“; all its strings are present in English and German (informal du).
- [x] The same enablement is shown for `edit.paste` in the menu bar, the command bar, the folder context menu and the See more menu for (a) no files on the pasteboard, (b) files on the pasteboard in a writable folder, (c) files on the pasteboard in the Trash.
- [x] Verified by: ExplorerCoreTests/KeyBindingPresetTests, ExplorerStoresTests/KeyBindingsStoreTests, ExplorerModelTests/KeyBindingRegistryTests, ExplorerCommandsTests/ClipboardCommandHandlerTests, ExplorerCoreTests/EffectiveShortcutResolverTests, ExplorerDialogsUITests/KeyboardSettingsTests, ExplorerCoreTests/KeyBindingRulesTests

### CMD-520 · Complete binding table (Windows preset) (P0)
- [x] Catalog integrity (Appendix A §1.8) passes: unique Command IDs matching the category regex; every ID used in §4, §5 and §6 exists in §2; English and German title, resolvable SF Symbol on macOS 26, kind and feature IDs present for every command.
- [x] Per preset and scope no two commands share an effective chord on the US and on the German probe tables; no binding equals a reserved chord; no default plain ⌃+digit, no ⌥⌘⇥/⌥⇧⌘⇥, no ⇧⌘+digit, no ⌃⌥ chord except Sort By.
- [x] The superseded research chords are absent: `column.sizeAllToFit` has ⌃+ (not ⌃=), `app.globalNewWindow` has ⌥⌘E (D-05, formerly ⌃⇧⌘E), `drive.ejectAll` has ⌥⇧⌘E and no in-app binding uses ⌥⌘E, no command has ⌥⇧⌘⌫ or ⌃⇧9; `window.showContextMenu` has ⇧⌘M; inside the Trash ⌘⌫ and ⌦ trigger `file.deletePermanently` (Windows preset).
- [x] With default macOS settings on a US layout, sending each menu chord of the Windows preset through `NSApp.sendEvent` performs the catalogued command (spot list of at least one command per category).
- [x] *Help ▸ Keyboard Shortcuts* lists every bound command of the active preset with Mac chord, Windows chord and scope, filters by the search field, prints with ⌘P, and shows German titles when the app runs in German.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/KeyBindingPresetTests, AppTests/MainMenuE2ETests, AppTests/KeyboardShortcutsWindowE2ETests

### CMD-377 · Mac standard app shortcuts (P0)
- [x] ⌘, opens Settings, ⌘H hides, ⌥⌘H hides others, ⌘M minimizes, ⌥ turns Minimize into Minimize All (⌥⌘M), ⌘Q quits, ⌃⌘F enters full screen; titles are „Einstellungen …“, „MacExplorer ausblenden“, „Andere ausblenden“, „Alle einblenden“, „Im Dock ablegen“, „MacExplorer beenden“ in German.
- [x] Neither preset nor the key recorder can assign ⌘H, ⌥⌘H, ⌘M, ⌥⌘M, ⌘Q, ⌘, or ⌃⌘F to another command (recorder shows the refusal).
- [x] The Services submenu, the window list of the Window menu and the Help search field are populated by macOS; the Edit menu contains the system items AutoFill, Start Dictation… and Emoji & Symbols in English and German.
- [x] Verified by: AppTests/MainMenuE2ETests, ExplorerCoreTests/ReservedChordsTests, ExplorerCoreTests/KeyBindingRulesTests, ExplorerCoreTests/CommandCatalogTests, AppTests/MenuBarE2ETests

### MENUS-G2 · Canonical versus effective shortcut in the KeyBindingRegistry (P0)
- [x] With the German layout active, the command bar tooltip of Back reads "Back (⌘Ö)" / „Zurück (⌘Ö)“ and the Keyboard Shortcuts window shows ⌘Ö; Settings ▸ Keyboard shows "US: ⌘[" in the secondary column.
- [x] Switching the input source US → German while the app runs updates menus, tooltips, the Keyboard Shortcuts window and Settings ▸ Keyboard without relaunch (menu shows ⌘Ö, pressing ⌘Ö goes back).
- [x] After launch on German, `KeyBindings.json` and the registry contain `[` for `go.back` (never the localized `ö`).
- [x] An App Shortcut set in System Settings for "Refresh" is shown as the effective chord of `view.refresh` in tooltip and help.
- [ ] Verified by: ExplorerCoreTests/EffectiveShortcutResolverTests, AppTests/KeymapLayoutE2ETests, manual: switch US ↔ German input source with MacExplorer open and compare menu, tooltip and help

### MENUS-G3 · Shortcut reachability probe and "Shortcut Diagnostics" window (P1)
- [x] The probe classifies every `.character` binding as reachable, unreachable or ambiguous; on the German probe table `help.macExplorerHelp` ⌘? is reported unreachable and `go.back` reachable on the physical Ö key.
- [x] A full probe run (all key codes × 16 modifier combinations, Esc excluded) completes in ≤ 100 ms on the test machine and never synthesizes an Esc event.
- [x] *Help ▸ Shortcut Diagnostics…* lists every command with effective chord, physical keys and one of the five statuses; the "Press a key" field shows keyCode, characters, charactersIgnoringModifiers, modifiers and the matched command for a pressed chord; all labels exist in English and German.
- [x] An unreachable binding appears in Settings ▸ Keyboard with "Choose Another Shortcut…" / „Anderen Kurzbefehl wählen …“.
- [ ] Verified by: ExplorerModelTests/ShortcutReachabilityProbeTests, ExplorerDialogsUITests/ShortcutDiagnosticsWindowTests, manual: open Diagnostics on a German layout and press ⌘Ö

### MENUS-G15 · Runtime detection of system shortcuts (symbolic hotkeys) (P1)
- [ ] With "Switch to Desktop 1" enabled in System Settings, assigning ⌃1 to a command in the recorder shows the badge "macOS: Switch to Desktop 1 (on)"; with it disabled the badge reads "macOS shortcut, currently off"; an enabled entry without a known name shows "May be reserved by macOS".
- [ ] The classification refreshes on app activation: changing a system shortcut in System Settings and returning to MacExplorer updates the badge without relaunch.
- [ ] "Open Keyboard Shortcuts…" opens System Settings ▸ Keyboard on macOS 26; the app never writes `com.apple.symbolichotkeys` (file modification date unchanged after a session).
- [ ] Verified by: ExplorerSystemTests/SystemShortcutServiceTests (fixture dictionaries), ExplorerDialogsUITests/SettingsKeyboardTabTests, manual: toggle "Switch to Desktop 1" and observe the badge

### MENUS-G16 · Additions to the reserved-combination list (P0)
- [x] `ReservedChords` contains every chord listed in MENUS-G16 and Appendix A §1.3 (⌥⇧⌘⎋, ⌥⌘⎋, ⌘⎋, ⇧⌘6/7, ⌃⇧⌘6/7, ⇧⌘Space, ⌃⇧⌘Space, ⌃⌘D, ⌃⌘Space, ⌃⌘Q, ⌃⌥⌘P, ⌥⎋, ⌥⌘D, ⇧⌘/, ⌃⌥⌘8, ⌃⌥⌘., ⌃⌥⌘,), and no default binding of either preset is in the list.
- [x] The window-cycling and drawer chords are taken from symbolic hotkeys 27 and 51 at runtime (German test fixture: ⌘´ and ⌥⌘´ reserved; ⌘< reserved as the localized form of ⌘`).
- [x] The recorder rejects ⌥⌘⎋ and ⌃⌘Q with an explanation; ⌃↩ opens the context menu of the focused item (same meaning as the system shortcut).
- [x] Verified by: ExplorerCoreTests/ReservedChordsTests, ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/KeyBindingRulesTests, ExplorerBrowserUITests/ContextMenuControllerTests

### MENUS-G22 · Services shortcuts and user App Shortcuts (NSUserKeyEquivalents) (P2)
- [x] An App Shortcut defined in System Settings for the English title "Duplicate" fires `file.duplicate`, is shown in Settings ▸ Keyboard with "Set by macOS (App Shortcuts)" / „Von macOS festgelegt (App-Kurzbefehle)“ and cannot be edited there.
- [x] Inside MacExplorer ⇧⌘L performs Go ▸ Library (not Safari's service); MacExplorer never writes `NSUserKeyEquivalents`.
- [x] The help page on App Shortcuts states that overrides match localized titles, in English and German.
- [ ] Verified by: ExplorerCoreTests/EffectiveShortcutResolverTests, manual: define an App Shortcut for "Duplicate" and check menu, Settings and help

### MENUS-G23 · Corrected default bindings (delta to CMD-520 and the other areas) (P0)
- [x] The Windows preset contains exactly: `column.sizeAllToFit` ⌃+ (+ hidden ⌃=), `view.zoomIn` ⌘+ (+ hidden ⌘=), layouts ⌃⇧1…⌃⇧8, Group By ⌃⌘0…⌃⌘7, Sort By ⌃⌥⌘1…⌃⌥⌘7, `tab.previous` encoded as U+0019 + ⌃⇧, `app.globalNewWindow` ⌥⌘E, `drive.ejectAll` ⌥⇧⌘E (both presets, D-05), and no default chord for `app.globalSearch`, `tools.openInTerminal`, `edit.moveTo`, `edit.copyTo`, `file.newTextDocument`.
- [x] Opening the recorder for `tools.openInTerminal` pre-fills ⌃⇧⌘T (and ⌃⇧⌘F, ⌃⇧⌘M, ⌃⇧⌘C, ⌃⇧⌘N for the other commands); nothing is assigned until the user confirms.
- [x] ⌦, ⇧⌦, ⌘←, ⌘→, ⌫, ↩, Home, End, Space, ⌥Space and ⌥↩ are `.responder` bindings (not menu key equivalents).
- [x] Verified by: ExplorerCoreTests/KeyBindingPresetTests, ExplorerDialogsUITests/ShortcutSuggestionTests, ExplorerCoreTests/AppSettingsTests, AppTests/GlobalShortcutE2ETests, ExplorerCoreTests/CommandCatalogTests

### MENUS-G14 · Keyboard layout test matrix (P0)
- [ ] `KeymapLayoutE2ETests` pass on the CI layout: no unreachable binding except the documented list, no two commands on one physical chord, no binding equal to an enabled system hotkey, no ⌃⌥ binding except Sort By.
- [ ] Manual matrix: every row of the MENUS-G14 table is recorded as pass on U.S./ABC, German, Swiss German and French with the key shown in the menu equal to the key that fires; the German column matches the measured values on macOS 26.
- [ ] A live input-source switch during the manual run updates menus, tooltips and help without relaunch.
- [ ] The completed matrix is recorded in the release record (docs/RELEASING.md).
- [ ] Verified by: AppTests/KeymapLayoutE2ETests, manual: MENUS-G14 matrix on four input sources and the live switch (docs/RELEASING.md)

### MENUS-G1 · Automatic key-equivalent localization (measured on German) and policy (P0)
- [x] `applicationShouldAutomaticallyLocalizeKeyEquivalents(_:)` is not overridden and no menu item except the hidden US alternates of MENUS-G4 sets `allowsAutomaticKeyEquivalentLocalization = false`.
- [x] On a German layout the menus show and fire Back ⌘Ö, Forward ⌘Ä, Status Bar ⌘ß, Zoom In ⌘+, Hidden Items ⇧⌘.; letters, digits, arrows, Return, Tab, F-keys and ⌫ are unchanged.
- [x] `file.moveToTrash` is registered as `"\u{8}"` + ⌘ (⌘⌫ fires it, ⌘⌦ does not); no command uses `'`, `{` or `}` as its key character.
- [ ] Verified by: ExplorerCoreTests/CommandCatalogTests, AppTests/KeymapLayoutE2ETests, manual: German column of the MENUS-G14 matrix

### MENUS-G4 · Zoom and "Size all columns to fit" with `+`, `-`, `=` on all layouts (P1)
- [x] On US: ⌘= and ⇧⌘= zoom in, ⌘− zooms out, ⌘0 resets, ⌃= sizes all columns; the menus show "Zoom In ⌘+" and "Size All Columns to Fit ⌃+".
- [x] On German: ⌘+ and ⌘ Num+ zoom in, ⌃+ and ⌃ Num+ size all columns; ⌘* / ⌃* do nothing; the hidden "=" items never appear in the menus.
- [x] Each hidden alternate has `isHidden = true`, `allowsKeyEquivalentWhenHidden = true`, `allowsAutomaticKeyEquivalentLocalization = false` and the same mask as its primary item.
- [x] Verified by: AppTests/MainMenuE2ETests, AppTests/KeymapLayoutE2ETests

### MENUS-G5 · Bracket bindings: Back/Forward and Previous/Next Tab (P0)
- [x] On German, ⌘Ö/⌘Ä go back/forward and ⇧⌘Ö/⇧⌘Ä switch tabs; ⌃⇥ and ⌃⇧⇥ switch tabs on every layout.
- [x] The catalog stores ⇧-bracket chords as `"["`/`"]"` + ⇧⌘ and `tab.previous` as `"\u{19}"` + ⌃⇧; the catalog test fails when a command uses `"{"`/`"}"` or `"\t"` + ⌃⇧.
- [x] *Help ▸ Coming from Windows* lists the German keys for Back, Forward and tab switching in English and German.
- [x] Verified by: ExplorerCoreTests/KeyShortcutTests, AppTests/KeymapLayoutE2ETests

### MENUS-G6 · `.` `/` `?` `\` `` ` `` `<` bindings, the Help shortcut and the window-cycling key (P1)
- [x] ⇧⌘. toggles hidden items and ⌘/ (German ⌘ß) toggles the status bar in both presets.
- [x] F1 (fn F1) opens MacExplorer Help on every layout; ⌘? opens it on US/ABC; the system Help search key opens the Help search field; the Keyboard Shortcuts window shows the German hint "Hilfe: F1 oder ⇧⌘ß (deutsche Tastatur)" when the app runs in German on a German layout.
- [x] No command is bound to ⌘`, ⌘<, ⌘´ or ⌥⌘´, and there is no Show All Tabs item.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, AppTests/MainMenuE2ETests

### MENUS-G7 · Digit-row bindings on AZERTY (P0)
- [x] On French AZERTY, ⌘ + the `& 1` key (no Shift) selects tab 1 and ⌃⇧ + the `é 2` key selects Large Icons, either natively or through the fallback; the menu shows "⌘1".
- [x] The fallback is active only for bindings the probe reports unreachable, never fires while the first responder has marked text, and marks such bindings "Works by key position (AZERTY)" / „Funktioniert über die Tastenposition (AZERTY)“ in Settings ▸ Keyboard.
- [x] On US and German the fallback is inactive for all digit bindings.
- [ ] Verified by: ExplorerModelTests/ShortcutReachabilityProbeTests, AppTests/KeymapLayoutE2ETests, manual: French column of the MENUS-G14 matrix

### MENUS-G8 · Option-produced characters must stay typeable (P0)
- [x] No binding of either preset is a menu key equivalent that is unmodified, ⇧-only, ⌥-only or ⇧⌥-only on a printable key; the recorder refuses such chords.
- [x] On German, typing ⌥L, ⌥5, ⌥7, ⌥E in the rename field, address field and search field inserts @, [, |, €; ⌥Space in the rename field inserts U+00A0.
- [x] Type-ahead in the list on German: ⌥L selects an item starting with "@", ´ then e selects "é…", and a pending dead key selects nothing.
- [x] The recorder shows "⌥L types @ on your German keyboard; …" / „⌥L tippt auf deiner deutschen Tastatur @; …“ when ⌥L is assigned as a list key.
- [x] Verified by: ExplorerCoreTests/KeyBindingRulesTests, ExplorerBrowserUITests/TypeSelectControllerTests (printableKeysAreTypingAndSpaceExtendsOnlyAnOpenPrefix, markedTextBlocksListKeysUntilTheCompositionEnds, matchingIgnoresCaseAndDiacriticsAndTreatsAColonAsASlash), AppTests/TextFieldKeyRoutingE2ETests

### MENUS-G11 · Input methods, dead keys and marked text (P1)
- [x] No binding uses ⌃Space or ⌃⌥Space.
- [x] While a Japanese input method composes text in the rename field, ↩ confirms the composition and does not commit the rename; list keys do nothing while marked text exists.
- [x] Type-ahead ignores a pending dead key and accepts the composed character.
- [ ] Verified by: ExplorerBrowserUITests/KeyInputRoutingTests, manual: rename a file with the Japanese Romaji input source

### MENUS-G12 · F-key bindings on Mac keyboards (fn/Globe, standard function keys, Touch Bar) (P1)
- [x] Every command bound to an F-key also has a menu item or a non-F chord (catalog test).
- [x] With "Use F1, F2, etc. keys as standard function keys" off, tooltips and the Keyboard Shortcuts window show "fn F2"; after turning it on and reactivating the app they show "F2".
- [x] No binding uses F11, ⇧F11, ⌃F1…⌃F8, ⌘F5 or ⌥⌘F5; the app never writes `com.apple.keyboard.fnState`.
- [ ] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerDesignTests/KeyEquivalentFormatterTests, manual: toggle the function-key setting and compare a tooltip

### MENUS-G13 · Numpad-only Windows bindings on keyboards without a keypad (P2)
- [x] In the navigation tree, keypad * expands all below, keypad + expands, keypad − collapses; main-row *, + and - start type-ahead (an item named "-draft.txt" gets selected).
- [x] ⌥→ expands recursively, → expands, ← collapses on a keyboard without keypad; ⌃+ and ⌃ Num+ size all columns.
- [x] Keypad keys are recognised by key code (0x43, 0x45, 0x4E), not by the `.numericPad` flag (arrow keys do not trigger them).
- [x] Verified by: ExplorerChromeUITests/NavigationPaneViewControllerTests, AppTests/KeymapLayoutE2ETests

### MENUS-G9 · Function keys, arrows, Return and Forward Delete versus text fields (P0)
- [x] With the rename field, address field or search field editing, pressing ⌦, ⇧⌦, ⌘←, ⌘→, ⌘↑, ⌘↓, Home, End, ⌘⌫ and F2 changes only the text: no item is moved to the Trash or deleted, no navigation happens, no new rename starts.
- [x] F4 while the address field edits opens its history drop-down; ⌘X/⌘C/⌘V/⌘Z act on the text.
- [x] ⌥↩, ⌃↩, ⌥⇥ and ⌃⇥ insert nothing into the rename field (the committed name contains no newline or tab).
- [x] The File menu shows "Move to Trash ⌦" while it is open, yet with the menu closed ⌦ in a text field deletes forward.
- [ ] Verified by: AppTests/TextFieldKeyRoutingE2ETests, ExplorerBrowserUITests/KeyInputRoutingTests, manual: MENUS-G24 row "Editing rename / address / search field"

### MENUS-G10 · Cut/Copy/Paste/Undo must be nil-targeted standard actions (P0)
- [x] `edit.cut`, `edit.copy`, `edit.paste`, `edit.moveItemHere`, `select.all`, `edit.undo` and `edit.redo` menu items have `target == nil` and the standard selectors (`pasteAsMove:` for Move Item Here).
- [x] In one session: ⌘X/⌘V in the rename field cut and paste text; ⌘X on a file in the list followed by ⌘V in another folder moves the file; ⌘Z undoes the text edit while the field edits and the move while the list is focused.
- [x] Move Item Here is disabled while a text field edits.
- [x] Verified by: AppTests/MainMenuE2ETests, AppTests/CutCopyPasteE2ETests

### CMD-349 · Cancel (Esc) (P0)
- [x] In the item list with a pending cut, ⎋ ends the ghosting and a later ⌘V copies (the source stays); a second ⎋ with an infotip open dismisses it; ⎋ while a folder loads stops loading.
- [x] ⎋ cancels a rename (old name kept), reverts the address field, and in the search field closes suggestions, then clears and closes the search (the previous folder, selection and scroll position return), then focuses the list.
- [x] ⎋ cancels an alert or sheet, closes the Quick Look panel, exits the slide show and cancels a drag started in MacExplorer.
- [x] ⌘. stops loading in the item list; ⎋ with nothing to cancel changes nothing.
- [x] Verified by: ExplorerBrowserUITests/KeyInputRoutingTests

### MENUS-G17 · VoiceOver: keep default bindings out of the VO namespace (⌃⌥) (P1)
- [x] Apart from Sort By ⌃⌥⌘1…⌃⌥⌘7, no default binding contains both ⌃ and ⌥ (catalog test).
- [x] With `keyboard.avoidVoiceOverKeys` on, Sort By uses ⌥⌘1…⌥⌘7 and ⌃⌥⌘1…7 are unbound; ⌥⌘8 stays unbound.
- [x] While VoiceOver runs and the setting is off, Settings ▸ Keyboard shows the suggestion to turn it on and "VoiceOver" badges with the tooltip "While VoiceOver is on, press VO-Tab first" / „Wenn VoiceOver aktiv ist, drücke zuerst VO-Tab“.
- [ ] Verified by: ExplorerCoreTests/KeyBindingPresetTests, ExplorerCoreTests/EffectiveShortcutResolverTests, ExplorerDialogsUITests/KeyboardSettingsTests, ExplorerCoreTests/KeyBindingRulesTests, manual: MENUS-G24 row "VoiceOver on"

### MENUS-G19 · Mission Control, Spaces and window tiling versus view, group and navigation bindings (P0)
- [x] No default binding of either preset is ⌃+arrow, ⌃⇧+arrow, a fn/Globe tiling chord, ⌃+digit or ⌃⌥+digit.
- [x] With "Switch to Desktop 1…9" enabled, ⌃⇧1 switches to Extra Large Icons, ⌃⌘1 groups by Name and ⌘1 selects tab 1; no desktop switch happens.
- [x] Assigning ⌃1 in the recorder shows the latent-conflict badge.
- [ ] Verified by: ExplorerCoreTests/KeyBindingPresetTests, manual: MENUS-G24 row "⌃1–⌃9 desktops enabled"

### MENUS-G20 · Full Keyboard Access and "Keyboard navigation" (P1)
- [x] With Keyboard navigation on, F6 and ⇥ reach tab strip, navigation bar (address, search), command bar, navigation pane, content, details/preview pane and status bar in this order; ⇧F6/⇧⇥ reverse it; every stop shows a focus ring; no stop traps focus.
- [x] With Full Keyboard Access on, tabs switch with ⇧⌘] / ⇧⌘[ (German ⇧⌘Ä / ⇧⌘Ö) and Quick Look opens from File ▸ Quick Look; the observed behaviour of Space and ⌃⇥ is recorded.
- [x] No code path reads a private Full Keyboard Access state (code review).
- [ ] Verified by: ExplorerChromeUITests/WindowPanesTests, ExplorerChromeUITests/ChromeLogicTests, manual: MENUS-G24 row "Full Keyboard Access on"

### MENUS-G21 · Screenshot shortcuts versus Windows Ctrl+Shift+digit (P0)
- [x] No default binding uses ⇧⌘+digit or ⌃⇧⌘+digit; the recorder rejects ⇧⌘3…⇧⌘7 and ⌃⇧⌘3…⌃⇧⌘7 while they are enabled system hotkeys.
- [x] ⌃⇧1…⌃⇧8 switch the eight layouts; ⇧⌘3/4/5 still take screenshots while MacExplorer is active.
- [x] *Help ▸ Coming from Windows* contains the views/screenshots sentence in English and German.
- [x] Verified by: ExplorerCoreTests/ReservedChordsTests, AppTests/KeymapLayoutE2ETests

### MENUS-G24 · System and assistive-technology collision matrix (P0)
- [ ] Every row of the MENUS-G24 table is executed on macOS 26 and on the newest macOS available at release, with a real key window, and recorded as pass (or the binding is moved and the change recorded).
- [ ] The editing-field row confirms that no file is trashed, deleted, opened or navigated; the ⌃⌘S / ⇧⌘F row confirms both chords reach MacExplorer.
- [ ] The results are recorded in the release record (docs/RELEASING.md).
- [ ] Verified by: manual: MENUS-G24 matrix with the Shortcut Diagnostics window (docs/RELEASING.md)

### MENUS-G18 · Global "open MacExplorer" hotkey (Win+E) and other global hotkeys (P1)
- [x] On a fresh install ⌥⌘E (D-05) pressed in another app opens a new MacExplorer window at `general.startLocation` (Home by default) and activates MacExplorer; with `general.globalShortcut.opens` = new tab it opens a tab in the front window.
- [x] Only the built-in default is ⌥⌘E: nothing is written until the user records a chord, a stored chord (also the former default ⌃⇧⌘E, or Off) is kept, and [Use Suggestion] after Turn Off as well as Restore Defaults on the General tab bring back ⌥⌘E.
- [x] No menu item and no in-app binding of either preset uses ⌥⌘E (the system takes the hot key first); Eject All is ⌥⇧⌘E.
- [x] The global search shortcut is unassigned by default; its recorder suggests ⌃⇧⌘F.
- [x] The recorder refuses a global chord without ⌘ or ⌃, a ⌃⌥ chord, a system hotkey and any chord used by an in-app binding; a chord registered exclusively by another app shows "Taken by another app" / „Von einer anderen App belegt“ and is not stored.
- [x] The chord is stored as physical key code + modifiers: on German and French layouts the key labelled E triggers it; turning the switch off unregisters it (⌥⌘E no longer opens a window).
- [x] Settings labels "Open MacExplorer from anywhere:" / „MacExplorer von überall öffnen:“ and "Search in MacExplorer from anywhere:" / „Von überall in MacExplorer suchen:“ are shown in the respective language.
- [ ] Verified by: AppTests/GlobalShortcutE2ETests, ExplorerDialogsUITests/SettingsGeneralTabTests, ExplorerCoreTests/KeyBindingPresetTests, ExplorerCoreTests/AppSettingsTests, manual: press ⌥⌘E from Safari with a German layout

### CMD-350 · Menu bar focus (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative ⌃F2 (system menu-bar focus) and Help ▸ Search.
- [x] No command is bound to F10 or ⌃F2 (catalog test).
- [ ] Verified by: ExplorerCoreTests/CommandCatalogTests, manual: check docs/FEATURES.md

### CMD-354 · Screenshot (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative ⇧⌘3 / ⇧⌘4 / ⇧⌘5.
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-433 · Win+X Quick Link menu › File Explorer (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative Dock icon / Dock menu and the global shortcut ⌥⌘E.
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-436 · Win+. (emoji) in rename and address fields (P2)
- [x] ⌃⌘Space in the rename field, the address field and the search field opens the Character Viewer and the chosen emoji is inserted at the caret.
- [x] Edit ▸ Emoji & Symbols is present with the app in English and in German; no command is bound to ⌃⌘Space.
- [ ] Verified by: AppTests/MainMenuE2ETests, manual: insert an emoji into a file name with ⌃⌘Space

### CMD-437 · Win+V (clipboard history) (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative system clipboard history and Edit ▸ Show Clipboard.
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-440 · Win+Ctrl+F (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative Go ▸ Network (⇧⌘K) and Connect to Server… (⌘K).
- [ ] Verified by: manual: check docs/FEATURES.md

### CMD-442 · Win+PrtScn / Win+Shift+S (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative Screenshot app (⇧⌘5) and its save folder.
- [x] No command is bound to ⇧⌘3, ⇧⌘4 or ⇧⌘5 (catalog test).
- [ ] Verified by: ExplorerCoreTests/ReservedChordsTests, manual: check docs/FEATURES.md

### CMD-450 · F4 in dialogs (P2)
- [x] With Keyboard navigation on, a focused pop-up in the Settings window and in the Create Archive sheet opens with Space and with ↓; ↩ chooses, ⎋ keeps the old value.
- [x] Every pop-up choice control in MacExplorer's Settings and sheets is exposed with the pop-up-button accessibility role (Accessibility Inspector audit), so the native keys apply.
- [ ] Verified by: ExplorerDialogsUITests/DialogKeyHandlingTests, manual: open a pop-up in Settings with the keyboard only

### CMD-451 · Ctrl+Tab / Ctrl+Shift+Tab in tabbed dialogs (P1)
- [x] In the Properties window ⌃⇥ and ⇧⌘] select the next tab, ⌃⇧⇥ and ⇧⌘[ the previous one; from the last tab ⌃⇥ selects the first.
- [x] While the Properties window is key these chords do not switch browser tabs.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests

### CMD-452 · Ctrl+1…9 in tabbed dialogs (P2)
- [x] In the Properties window ⌘2 selects the second tab; ⌘9 with fewer tabs does nothing; the browser window's tabs are unchanged.
- [x] ⌘1 selects the first tab (General) and VoiceOver announces the newly selected tab's name.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests

### CMD-453 · Tab / Shift+Tab (P1)
- [x] In every MacExplorer sheet (conflict, delete confirmation, Properties, Settings tabs, Choose Application, Customize Command Bar) ⇥ visits all controls in visual order with Keyboard navigation on, text fields and lists only with it off; ⇧⇥ reverses the order.
- [x] No sheet traps focus: ⎋ leaves an embedded list or popover.
- [ ] Verified by: ExplorerDialogsUITests/DialogLayoutAuditTests, ExplorerDialogsUITests/ConflictDialogsTests, ExplorerDialogsUITests/PropertiesAccessibilityTests, ExplorerDialogsUITests/PropertiesTagsFieldTests, manual: keyboard-only pass through each sheet

### CMD-454 · Alt+underlined letter (P2)
- [ ] Documented as not applicable in docs/FEATURES.md with the Mac alternative ↩ default button, ⎋ / ⌘. Cancel and the dialogs' ⌘-letter keys.
- [ ] No MacExplorer dialog draws underlined mnemonics.
- [ ] Verified by: manual: check docs/FEATURES.md and the dialog snapshots

### CMD-455 · Spacebar on a check box (P2)
- [x] With Keyboard navigation on, Space toggles the focused check box in Settings, in the File Conflicts list and in the Remove Properties sheet.
- [x] Space on a focused check box in a sheet never activates the sheet's default button.
- [x] Verified by: ExplorerDialogsUITests/DialogKeyHandlingTests

### CMD-456 · Backspace in Open/Save dialogs (P2)
- [x] In the Move to Folder… / Copy to Folder… picker ⌘↑ shows the parent folder with the previous folder selected; ⌫ in the picker's path field deletes text.
- [x] System open/save panels keep their native ⌘↑.
- [x] Verified by: ExplorerDialogsUITests/FolderPickerSheetTests

### CMD-457 · Arrow keys in option groups (P2)
- [x] With Keyboard navigation on, arrows change the selected option of a radio group in Settings (for example Menu style) and in the Remove Properties sheet.
- [x] A choice made with the arrows takes effect like a click (for example Menu style Full is used by the next context menu).
- [x] Verified by: ExplorerDialogsUITests/DialogKeyHandlingTests

### CMD-458 · Enter / Esc in dialogs (P0)
- [x] In every MacExplorer alert and sheet ↩ activates the default button and ⎋ and ⌘. activate Cancel.
- [x] In "Replace or Skip Files" ↩ does nothing and ⎋ stops the operation.
- [x] Verified by: ExplorerDialogsUITests/DialogKeyHandlingTests, ExplorerDialogsUITests/ConflictDialogsTests

### Cross-referenced IDs

These research IDs are specified by other areas (or by another entry of this area); their acceptance criteria live with the owner.

- [ ] CMD-002 → see OPS-096, OPS-095
- [x] CMD-003 → see OPS-002, OPS-003
- [ ] CMD-004 → see OPS-001
- [x] CMD-005 → see OPS-004
- [x] CMD-006 → see OPS-083, OPS-091
- [ ] CMD-007 → see DEV-138
- [ ] CMD-008 → see OPS-075, OPS-076
- [x] CMD-009 → see VIEW-041
- [x] CMD-010 → see VIEW-001, VIEW-080
- [x] CMD-011 → see VIEW-064, VIEW-065
- [x] CMD-013 → see OPS-106, OPS-107
- [x] CMD-014 → see PANE-043
- [x] CMD-015 → see OPS-112, OPS-113, OPS-114
- [x] CMD-016 → see PANE-106
- [x] CMD-017 → see VIEW-097
- [x] CMD-018 → see PANE-069
- [x] CMD-020 → see DEV-144
- [x] CMD-021 → see DEV-145
- [x] CMD-022 → see DEV-083
- [x] CMD-023 → see DEV-100
- [x] CMD-024 → see DEV-099
- [x] CMD-025 → see DEV-101, OPS-079
- [x] CMD-026 → see DEV-033, DEV-035
- [ ] CMD-027 → see DEV-014
- [ ] CMD-028 → see DEV-128, NAV-077
- [x] CMD-029 → see SRCH-082, SRCH-083
- [x] CMD-030 → see DEV-130, DEV-137
- [ ] CMD-031 → see DEV-008, DEV-044
- [ ] CMD-032 → see PANE-058, PANE-064
- [x] CMD-033 → see OPS-040, DEV-140
- [x] CMD-040 → see TAB-030, TAB-057
- [ ] CMD-041 → see DEV-128
- [x] CMD-042 → see VIEW-097
- [ ] CMD-043 → see MAC-G084
- [x] CMD-044 → see NAV-064, PANE-051
- [x] CMD-045 → see TAB-004, TAB-045, TAB-046
- [x] CMD-046 → see NAV-142
- [x] CMD-060 → see PANE-043
- [ ] CMD-061 → see OPS-001
- [x] CMD-062 → see OPS-004
- [x] CMD-063 → see OPS-002
- [x] CMD-064 → see OPS-014
- [x] CMD-065 → see OPS-009
- [x] CMD-066 → see OPS-017, OPS-019
- [x] CMD-067 → see OPS-018, OPS-019
- [ ] CMD-068 → see OPS-075, OPS-076, OPS-077
- [x] CMD-069 → see OPS-083
- [x] CMD-070 → see OPS-095
- [ ] CMD-071 → see OPS-096
- [ ] CMD-072 → see PANE-043, DEV-044, DEV-058, DEV-109
- [x] CMD-073 → see PANE-106, PANE-129
- [ ] CMD-074 → see DEV-184, CMD-201, CMD-202
- [x] CMD-075 → see DEV-150
- [ ] CMD-076 → see DEV-154
- [x] CMD-077 → see OPS-112, OPS-113, OPS-114
- [ ] CMD-100 → see DEV-138
- [x] CMD-101 → see DEV-141
- [x] CMD-102 → see DEV-086
- [ ] CMD-103 → see DEV-038
- [ ] CMD-104 → see DEV-147
- [ ] CMD-106 → see DEV-056
- [x] CMD-107 → see DEV-159
- [x] CMD-120 → see VIEW-080, VIEW-123, VIEW-124, VIEW-125
- [x] CMD-121 → see PANE-081
- [x] CMD-122 → see PANE-069
- [x] CMD-123 → see VIEW-001, VIEW-010
- [x] CMD-124 → see VIEW-041
- [x] CMD-125 → see VIEW-050
- [x] CMD-126 → see VIEW-021, VIEW-022
- [x] CMD-127 → see VIEW-026
- [x] CMD-128 → see VIEW-083
- [x] CMD-129 → see VIEW-084
- [x] CMD-130 → see VIEW-085
- [x] CMD-131 → see VIEW-086
- [x] CMD-132 → see VIEW-097
- [x] CMD-133 → see VIEW-012
- [x] CMD-140 → see SRCH-074
- [x] CMD-141 → see SRCH-075, SRCH-076, SRCH-077, SRCH-078
- [x] CMD-142 → see SRCH-079, SRCH-080, SRCH-081
- [x] CMD-143 → see SRCH-030
- [x] CMD-144 → see DEV-145
- [ ] CMD-145 → see DEV-146
- [x] CMD-146 → see DEV-144
- [ ] CMD-147 → see DEV-148
- [x] CMD-148 → see DEV-149
- [x] CMD-149 → see DEV-149
- [ ] CMD-150 → see DEV-044, DEV-045
- [ ] CMD-151 → see DEV-048
- [x] CMD-152 → see DEV-049
- [x] CMD-153 → see DEV-057
- [x] CMD-154 → see DEV-016, DEV-018
- [ ] CMD-155 → see DEV-008, DEV-190
- [ ] CMD-156 → see DEV-041, DEV-057, DEVICES-G3
- [ ] CMD-157 → see DEV-024
- [x] CMD-158 → see DEV-020
- [x] CMD-159 → see DEV-021
- [x] CMD-160 → see DEV-017
- [ ] CMD-161 → see DEV-025
- [ ] CMD-162 → see DEV-014
- [ ] CMD-163 → see DEV-038
- [x] CMD-164 → see DEV-081, DEV-083
- [x] CMD-165 → see DEV-099, DEV-100, DEV-101
- [x] CMD-166 → see DEV-108
- [x] CMD-167 → see DEV-112
- [x] CMD-168 → see DEV-108, VIEW-071
- [x] CMD-169 → see DEV-111
- [x] CMD-170 → see DEV-177, DEV-178
- [x] CMD-171 → see DEV-151
- [x] CMD-172 → see DEV-190
- [ ] CMD-173 → see DEV-033, DEV-037
- [x] CMD-174 → see DEV-059
- [ ] CMD-357 → see CMD-047
- [ ] CMD-358 → see CMD-049
- [x] CMD-274 → see DEV-010, PANE-031
- [x] CMD-275 → see DEV-010, PANE-031
- [ ] CMD-276 → see PANE-033, DEVICES-G1
- [x] CMD-281 → see PANE-036
- [x] CMD-283 → see PANE-034
- [x] CMD-284 → see DEV-094, DEV-099
- [x] CMD-285 → see VIEW-021
- [x] CMD-286 → see VIEW-022
- [x] CMD-287 → see PANE-029, PANE-030, PANE-032, PANE-033, PANE-035
- [x] CMD-288 → see NAV-017
- [x] CMD-289 → see TAB-008
- [x] CMD-290 → see VIEW-051, VIEW-052
- [x] CMD-291 → see PANE-053
- [x] CMD-292 → see VIEW-060
- [x] CMD-293 → see SRCH-026
- [x] CMD-294 → see DEV-080, DEV-081, DEV-082
- [ ] CMD-295 → see TAB-026
- [x] CMD-204 → see TAB-027, TAB-032, NAV-102
- [x] CMD-206 → see NAV-125
- [x] CMD-207 → see DEV-150, DEV-205
- [x] CMD-208 → see DEV-086, DEV-087, DEV-088
- [x] CMD-212 → see OPS-014
- [x] CMD-214 → see DEV-109
- [x] CMD-215 → see DEV-152, PANE-131
- [x] CMD-219 → see PANE-045
- [x] CMD-221 → see OPS-101
- [ ] CMD-222 → see DEV-056
- [x] CMD-223 → see DEV-151
- [x] CMD-224 → see DEV-151
- [x] CMD-225 → see PANE-043, PANE-044
- [x] CMD-226 → see PANE-047
- [x] CMD-227 → see DEV-170
- [ ] CMD-228 → see DEV-138, DEV-139
- [x] CMD-229 → see DEV-143
- [ ] CMD-230 → see DEV-147
- [x] CMD-231 → see DEV-144
- [x] CMD-232 → see DEV-145
- [x] CMD-233 → see DEV-083
- [ ] CMD-234 → see DEV-033, DEV-037
- [x] CMD-235 → see DEV-190
- [ ] CMD-236 → see DEV-064, DEV-065, DEV-066, DEV-071
- [x] CMD-237 → see DEV-058
- [ ] CMD-238 → see DEV-044, DEV-048
- [ ] CMD-239 → see DEV-010, DEV-017, DEV-024, DEV-025
- [ ] CMD-240 → see PANE-138, PANE-139, PANE-140
- [x] CMD-241 → see VIEW-203, NAV-073
- [x] CMD-242 → see OPS-004, OPS-009, OPS-106, OPS-107
- [x] CMD-243 → see OPS-099
- [x] CMD-244 → see VIEW-041, VIEW-050
- [x] CMD-245 → see PANE-106
- [x] CMD-247 → see DEV-100, PANE-034
- [x] CMD-248 → see DEV-099
- [x] CMD-249 → see DEV-130
- [ ] CMD-250 → see DEV-128
- [x] CMD-251 → see DEV-150
- [ ] CMD-252 → see MAC-G008, MAC-G005
- [x] CMD-254 → see DEV-190
- [x] CMD-255 → see DEV-149
- [x] CMD-200 → see DEV-184, VIEW-195
- [ ] CMD-509 → see NAV-140, TAB-051
- [ ] CMD-430 → see NAV-122
- [ ] CMD-431 → see NAV-140, TAB-051
- [x] CMD-432 → see NAV-051
- [ ] CMD-434 → see SRCH-093
- [ ] CMD-435 → see TAB-054
- [ ] CMD-438 → see TAB-054
- [ ] CMD-439 → see TAB-050
- [x] CMD-441 → see PANE-162
- [ ] CMD-443 → see DEV-192, DEV-193
- [x] CMD-300 → see NAV-030
- [x] CMD-301 → see PANE-106
- [x] CMD-302 → see NAV-070, NAV-091
- [x] CMD-303 → see OPS-023
- [x] CMD-304 → see PANE-081
- [x] CMD-305 → see NAV-071
- [x] CMD-306 → see PANE-069
- [x] CMD-307 → see NAV-072
- [x] CMD-308 → see VIEW-186
- [ ] CMD-309 → see OPS-075
- [x] CMD-310 → see SRCH-002
- [x] CMD-311 → see NAV-030
- [x] CMD-312 → see OPS-023
- [x] CMD-313 → see VIEW-011
- [x] CMD-314 → see TAB-030
- [x] CMD-315 → see VIEW-010
- [x] CMD-316 → see PANE-021, NAV-130
- [x] CMD-317 → see TAB-014
- [x] CMD-318 → see VIEW-026
- [x] CMD-319 → see OPS-095
- [x] CMD-320 → see TAB-013
- [x] CMD-321 → see TAB-002
- [x] CMD-322 → see TAB-004
- [x] CMD-323 → see TAB-013
- [x] CMD-324 → see VIEW-184
- [x] CMD-325 → see OPS-083
- [x] CMD-326 → see SRCH-002
- [x] CMD-327 → see NAV-063
- [x] CMD-328 → see VIEW-203
- [x] CMD-329 → see NAV-092
- [x] CMD-330 → see TAB-055
- [x] CMD-331 → see VIEW-184
- [x] CMD-332 → see PANE-022
- [x] CMD-333 → see PANE-022
- [x] CMD-334 → see VIEW-185
- [x] CMD-335 → see OPS-076
- [x] CMD-337 → see OPS-023
- [x] CMD-338 → see CMD-191
- [ ] CMD-339 → see NAV-122
- [x] CMD-340 → see OPS-002
- [ ] CMD-341 → see OPS-001
- [x] CMD-342 → see OPS-004
- [x] CMD-343 → see OPS-106
- [x] CMD-344 → see OPS-112
- [x] CMD-345 → see VIEW-203
- [x] CMD-346 → see OPS-107
- [x] CMD-347 → see TAB-004
- [x] CMD-348 → see TAB-045, TAB-059
- [x] CMD-351 → see VIEW-195
- [ ] CMD-352 → see TAB-026
- [ ] CMD-353 → see TAB-047, TAB-050
- [x] CMD-355 → see OPS-014
- [ ] CMD-356 → see MAC-G084
- [x] CMD-359 → see PANE-023
- [x] CMD-360 → see PANE-022, PANE-023
- [x] CMD-361 → see VIEW-052
- [x] CMD-362 → see VIEW-184
- [ ] CMD-363 → see VIEW-187, NAV-093, SRCH-006
- [x] CMD-364 → see MAC-G005, VIEW-186
- [x] CMD-365 → see VIEW-185
- [x] CMD-367 → see OPS-085
- [ ] CMD-368 → see NAV-032, NAV-034, NAV-047
- [ ] CMD-369 → see SRCH-004, SRCH-005
- [x] CMD-370 → see TAB-027, TAB-032
- [ ] CMD-371 → see NAV-100, NAV-101
- [x] CMD-372 → see PANE-106
- [x] CMD-373 → see VIEW-181, VIEW-182
- [x] CMD-374 → see OPS-021
- [x] CMD-375 → see TAB-080
- [x] CMD-376 → see TAB-009
- [x] CMD-378 → see NAV-076, DEV-113, DEV-114
- [x] CMD-379 → see NAV-120
- [x] CMD-400 → see VIEW-195
- [x] CMD-401 → see OPS-025
- [x] CMD-402 → see OPS-023
- [x] CMD-403 → see OPS-031
- [x] CMD-404 → see OPS-032
- [ ] CMD-405 → see OPS-033
- [x] CMD-406 → see NAV-G014, PANE-027
- [ ] CMD-407 → see OPS-027, OPS-028, OPS-029
- [x] CMD-408 → see VIEW-183
- [x] CMD-409 → see OPS-083
- [x] CMD-410 → see PANE-105
- [x] CMD-411 → see TAB-028
- [x] CMD-412 → see OPS-037
- [x] CMD-413 → see OPS-024
- [ ] CMD-414 → see OPS-034, OPS-035
- [x] CMD-415 → see OPS-022
- [x] CMD-416 → see NAV-102
- [ ] CMD-417 → see NAV-101, VIEW-011, MAC-G008

### Open issues

1. **Three models for the Properties "Opens with" row.** CMD-203 (features/07-menus.md) treats the "Opens with:" pop-up plus [Change All…] as one type-wide entry point. Its confirmation reads "Are you sure you want to change all similar documents to open with the application “%@”?" / „Möchtest du wirklich alle ähnlichen Dokumente mit dem Programm „%@“ öffnen?“. DEV-187 (features/08-devices.md) adds that choosing an app in the pop-up alone sets the per-file default, and words the confirmation "Do you want to change all similar documents to open with “X”?" / „Möchtest du alle ähnlichen Dokumente mit „X“ öffnen?“. PANE-110 (features/05-panes.md, check/05-panes.md) uses a third model: [Change…] opens the Choose Application sheet, a choice there changes the type default, and an "Only for this file" check box limits it to the file. The CMD-203 checks follow CMD-203 and leave the pop-up choice alone to DEV-187. The three catalogs must settle on one model and one confirmation text.
2. **CMD-202 checks a type-wide change on `.txt`.** Its [Always] check makes the app the default for all `.txt` files and is verified by AppTests/OpenWithE2ETests. Against real Launch Services this changes the user's own plain-text default, which plan §9 rules out for tests. The hosted part should use the CMD-203 fixture type; `.txt` fits the fake-workspace and manual checks only.


## 8. Drives, devices, network, cloud, archives, Trash, libraries, special folders and integrations

Hardware-dependent items are verified with disk images created by the tests (`hdiutil create`, FAT32/ExFAT/APFS/HFS+), injected trash roots and fake service protocols; the manual procedures cover real hardware (USB stick, SD card, iPhone, optical drive), a real SMB server and iCloud. German checks run the hosted tests with `-AppleLanguages (de)`.

### DEV-001 · This Mac root view (P0)
- [x] This Mac shows the groups Folders, Devices and drives, Network locations in this order; English titles "Folders", "Devices and drives", "Network locations", German „Ordner“, „Geräte und Laufwerke“, „Netzwerkadressen“.
- [x] Folders lists Desktop, Documents, Downloads, Music, Pictures, Movies in that order; setting `navigation.thisMac.showFolders` to false removes the group immediately.
- [x] The startup volume is the first volume tile; the others are sorted by name ascending.
- [x] The default layout is Tiles; the page title is "This Mac" / „Dieser Mac“, or the computer name when `navigation.pane.thisMacLabel` = computer name.
- [x] VoiceOver reads each group header and each tile's name.
- [x] Verified by: ExplorerModelTests/ThisMacLocationProviderTests, ExplorerBrowserUITests/SpecialPagesTests (thisMacOpensInTilesWithItsGroupsInOrder, thisMacKeepsTheProviderOrderWhileSortedByName), ExplorerBrowserUITests/IconGridAccessibilityTests, ExplorerCoreTests/FolderTemplatesTests

### DEV-002 · Drive tiles with capacity bar and free-space text (P0)
- [x] A tile shows "N GB free of M GB" / „N GB frei von M GB“ with binary adaptive units per `view.sizeUnits` (D-02); switching to decimal updates the text.
- [x] The bar is accent-coloured at ≥ 10 % free and `systemRed` below 10 % free (tested with a fake capacity of 9.9 % and 10 %).
- [x] The tooltip shows the strictly available value and the purgeable amount.
- [x] Capacity is queried at most once per 60 s per visible volume and never on the main thread (instrumented fake).
- [x] The bar exposes an accessibility value ("73 percent used").
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerDesignTests/CapacityBarTests, ExplorerSystemTests/VolumeCapacityCacheTests

### DEV-003 · Drive naming, type labels and icons (P0)
- [x] No tile, node or breadcrumb shows a drive letter.
- [x] Six fake volumes with an empty name show their type fallback, checked in English and German: internal disk "Local Disk" / „Lokaler Datenträger“, USB disk "USB Drive" / „USB-Laufwerk“, Secure Digital card "Memory Card" / „Speicherkarte“, DVD "DVD Drive" / „DVD-Laufwerk“, CD "CD Drive" / „CD-Laufwerk“, disk image (protocol "Virtual Interface") "Disk Image" / „Festplattenimage“.
- [x] The secondary line shows type and format, e.g. "USB drive · ExFAT" for an ExFAT test image attached as removable.
- [x] Network volumes are named "share on server" with the URL path style and "share (\\server)" with the UNC path style.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerSystemTests/VolumeNamingTests

### DEV-004 · This Mac Details view columns (P1)
- [x] Details on This Mac shows Name, Type, Total Size, Free Space with widths 200/140/90/90.
- [x] The header menu offers File system, % Full, Mount point, Device, Protocol, Encryption status, Read-only, Volume UUID, Purgeable, each showing the value of the test image.
- [x] Sorting by Free Space and grouping by File system work.
- [x] Verified by: ExplorerCoreTests/PropertyCatalogTests, ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerCoreTests/FolderTemplatesTests, ExplorerCoreTests/DefaultViewTests, ExplorerSystemTests/VolumeCapacityCacheTests

### DEV-005 · Hide empty drives (P2)
- [x] With `view.hideEmptyDrives` = true (default) an attached image without a mounted file system (`hdiutil attach -nomount`) does not appear.
- [x] With false it appears as "Not mounted" / „Nicht aktiviert“ with Mount and Format… actions; Mount mounts it.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerSystemTests/DiskImageServiceTests, ExplorerModelTests/ThisMacLocationProviderTests, ExplorerCommandsTests/DriveCommandsTests, ExplorerSystemTests/DiskImageRawIntegrationTests

### DEV-006 · Filtering system, hidden and helper volumes (P0)
- [x] The APFS system/data pair appears once; no `/System/Volumes/*`, `nobrowse` or `/Volumes/.timemachine` mount appears.
- [x] `navigation.thisMac.showAllVolumes` = true lists the hidden volumes.
- [x] `VolumeFilter` passes a table test of 12 mount-point/flag combinations.
- [x] Verified by: ExplorerSystemTests/VolumeFilterTests, ExplorerSystemTests/VolumeServiceTests

### DEV-007 · Live tracking of mounts, renames and capacity (P0)
- [x] Attaching, renaming and detaching a test image updates This Mac and the navigation pane within 1 s without a refresh.
- [x] A tab showing the image's volume navigates to This Mac when the image is detached.
- [x] No notification is posted on insertion when AutoPlay is disabled.
- [x] Tile insertion animates only when Reduce motion is off.
- [x] Verified by: ExplorerSystemTests/VolumeMonitorTests, ExplorerBrowserUITests/SpecialPagesTests, ExplorerModelTests/AppModelTests, ExplorerSystemTests/AutoPlayServiceTests

### DEV-008 · This Mac command bar and context menu (P1)
- [x] On This Mac the command bar shows Connect to Server… and Disconnect Network Drive… as a contextual group; "…" contains Map Network Drive…, Disconnect Network Drive…, Add a Network Location….
- [x] The background menu lists exactly the items of Appendix A §5.18 in that order.
- [x] About This Mac opens System Settings ▸ About (or System Information); Disk Utility opens Disk Utility.
- [ ] Verified by: ExplorerCommandsTests/DriveCommandsTests, ExplorerChromeUITests/CommandBarViewTests, manual: open each launcher once on macOS 26

### DEV-009 · Drive nodes in the navigation pane with eject buttons (P0)
- [x] An attached removable test image appears under This Mac and as a top-level node; with `navigation.pane.removableDrivesAtTopLevel` = false only under This Mac.
- [x] An external disk whose media reports fixed and not ejectable (a USB SSD enclosure, "Removable Media: Fixed") is ejectable all the same, as in Finder: ⏏ button and top-level node.
- [x] Ejectable rows show ⏏ on hover and when selected; clicking it ejects the volume and shows a spinner meanwhile.
- [x] The internal startup volume has no ⏏ button.
- [x] The button's accessibility label is "Eject “NAME”" / „„NAME“ auswerfen“ and it is reachable with Full Keyboard Access.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneViewControllerTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneAccessibilityTests, ExplorerSystemTests/VolumeRecordBuilderTests, ExplorerSystemTests/VolumeCapabilitiesTests

### DEV-010 · Drive context menu (P0)
- [x] Internal, removable and network volume menus match Appendix A §5.11, §5.12, §5.13 item by item (order and separators).
- [x] The startup volume's menu contains no Format, Encrypt/Decrypt or Eject.
- [x] Holding ⌥ on a FAT test image's menu replaces Eject with "Eject for Windows"; on APFS it does not.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests, ExplorerCommandsTests/DriveCommandsTests

### DEV-011 · Unformatted or unreadable media (P1)
- [x] Opening an unmounted, unformatted test disk shows "This disk isn't readable by macOS" / „Dieses Volume kann von macOS nicht gelesen werden“ with Format…, Eject and Open Disk Utility.
- [x] A disk with the Microsoft basic data GUID shows "Windows partition (NTFS, ReFS or BitLocker)"; a Linux filesystem GUID shows "Linux file system".
- [x] MacExplorer shows no alert of its own when such a disk is attached.
- [ ] Verified by: ExplorerSystemTests/VolumeServiceTests (fake DA descriptions), manual: attach an ext4-formatted USB stick

### DEV-012 · Read-only file systems (P1)
- [x] On a read-only ISO test image, New, Paste, Rename, Move to Trash and drops are disabled and the command bar items are dimmed, not removed.
- [x] The status bar shows "Read-only volume" / „Schreibgeschütztes Volume“ and the tile has a lock badge.
- [x] Copying out of the read-only volume works.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, ExplorerBrowserUITests/ReadOnlyVolumeTests, ExplorerDesignTests/ItemIconViewTests, ExplorerCommandsTests/ClipboardCommandHandlerTests, ExplorerChromeUITests/StatusBarAcceptanceTests

### DEV-013 · File system constraints when copying to drives (P1)
- [x] Copying a 4 GiB sparse file to a FAT32 test image reports "The file “X” is too large for the destination file system." before any byte is written.
- [x] Names with `:`, `?`, trailing dot, trailing space and "CON" are reported for FAT/ExFAT targets in one list with Skip / Skip All / Cancel.
- [x] "a.txt" and "A.txt" copy side by side onto a case-sensitive APFS image and conflict on a case-insensitive one.
- [x] Verified by: ExplorerCoreTests/FileSystemConstraintsTests, ExplorerOperationsTests/FileOperationEngineTests

### DEV-014 · Eject (P0)
- [x] ⌘E on a selected test image ejects it; with a file held open by a helper process, the alert names the process and offers Force Eject…, Try Again, Cancel; Force Eject asks again before ejecting.
- [x] Ejecting one volume of a two-volume disk asks "Eject All" vs "Eject".
- [x] A MacExplorer tab, preview and Quick Look open on the volume do not block the eject.
- [x] With `general.notifications.driveCanBeRemoved` = true, the notification "“NAME” can now be safely removed." / „„NAME“ kann jetzt sicher entfernt werden.“ is posted; with false none.
- [ ] Verified by: ExplorerSystemTests/VolumeServiceTests, AppTests/DevicesE2ETests, ExplorerSystemTests/VolumeMonitorTests, ExplorerSystemTests/VolumeEjectorTests, ExplorerCommandsTests/DriveCommandsTests, manual: eject a real USB stick with a file open in Preview

### DEV-015 · Eject All (P2)
- [x] ⌥⇧⌘E (File ▸ Eject All, a normal item below Eject; ⌥⌘E is the global new-window shortcut, D-05) ejects every ejectable test image and leaves the startup volume mounted.
- [x] A failing volume is reported in one aggregated alert while the others are ejected.
- [x] Verified by: ExplorerCommandsTests/DriveCommandsTests, ExplorerCoreTests/MenuLayoutTests

### DEV-016 · Rename a volume (P1)
- [x] F2 on a FAT test image edits the name inline; "usbstick" commits as "USBSTICK"; a 12-character name is refused with "The name is too long for this volume." / „Der Name ist zu lang für dieses Volume.“.
- [x] An APFS image accepts a 255-byte UTF-8 name; ":" is refused on HFS+.
- [x] Rename Volume… is disabled on network and read-only volumes.
- [x] Undo restores the previous name.
- [x] Verified by: ExplorerCoreTests/VolumeNameValidatorTests, ExplorerSystemTests/VolumeServiceTests, ExplorerChromeUITests/NavigationPaneRoundTwoTests, ExplorerModelTests/ThisMacLocationProviderTests, ExplorerCommandsTests/DriveCommandsTests

### DEV-017 · Format drive (P1)
- [x] The sheet shows Capacity, File system, Allocation unit size (FAT/ExFAT only), Restore Device Defaults, Volume label, Scheme (whole disk), Quick Format in this order.
- [x] Default file system is MS-DOS (FAT32) for a 16 GB removable fake, ExFAT for a 64 GB removable fake, APFS for internal.
- [x] Formatting a test image as ExFAT with label "TEST" produces an ExFAT volume named "TEST"; the confirmation's Erase button is destructive and Cancel is the default.
- [x] Format is disabled for the startup volume.
- [x] No password appears in the process arguments of an APFS (Encrypted) format (argument capture).
- [x] Verified by: ExplorerDialogsUITests/FormatSheetTests, ExplorerSystemTests/VolumeServiceTests, ExplorerCommandsTests/DriveCommandsTests, AppTests/PanelSheetsE2ETests

### DEV-018 · Volume Properties: General (P1)
- [x] ⌘I on a test image opens Properties with General showing type, file system, used/free/capacity in bytes and adaptive units, mount point, device, connection, encrypted, journaled, case-sensitive, UUID, created.
- [x] Only tabs with content are shown; no Quota or ReadyBoost tab exists.
- [x] The donut chart has an accessibility description with used and free values.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests, ExplorerDialogsUITests/VolumePropertiesTests

### DEV-019 · Check for errors (First Aid) (P2)
- [x] Check for Errors… on a healthy test image reports "No errors were found." / „Es wurden keine Fehler gefunden.“.
- [x] On the startup volume Repair is not offered and the Recovery hint is shown.
- [x] Show Details reveals the raw diskutil output.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerCommandsTests/DriveCommandsTests, ExplorerDialogsUITests/VolumeTabsTests

### DEV-020 · Optimize and defragment drive (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "none needed; First Aid (Check for Errors…) for disk health".
- [x] No command, menu item or Properties button for optimizing exists (catalog integrity test).

### DEV-021 · Disk Cleanup (Clean Up…) (P2)
- [x] Clean Up… lists the volume's Trash, MacExplorer caches, user caches (unchecked), large files and old Downloads with sizes and a total.
- [x] Clean Up with only "Old Downloads" checked moves those items to the Trash and the action is undoable.
- [x] No path outside the user's home, the volume's trash and MacExplorer's caches is ever deleted (asserted with an injected file system).
- [x] Verified by: ExplorerDialogsUITests/CleanUpSheetTests

### DEV-022 · Hardware section (P2)
- [x] Properties ▸ Hardware of a test image lists vendor "Apple", model "Disk Image", connection "Disk Image", media size.
- [x] System Information… opens System Information.
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-023 · Other volume tabs (P2)
- [x] A volume's Properties show Sharing, Security (with "Ignore ownership on this volume" for external HFS+/APFS), Previous Versions and Customize tabs; Quota values appear read-only in General only when a quota is set.
- [x] The volume Properties window contains no Quota tab and no ReadyBoost tab, and tab titles are localized (Allgemein, Hardware, Freigabe, Sicherheit, Vorgängerversionen, Anpassen).
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests

### DEV-024 · BitLocker → FileVault and APFS encryption (P2)
- [ ] Encrypt “NAME”… on an unencrypted APFS test image encrypts it; the password is passed on stdin only (argument capture).
- [ ] Encrypt on an HFS+ image explains it must be erased as APFS (Encrypted) first and offers Format….
- [ ] A locked encrypted image shows a padlock badge and unlocks after entering the password.
- [ ] The startup volume shows the FileVault status and a FileVault Settings… button.
- [ ] Verified by: ExplorerSystemTests/VolumeServiceTests, AppTests/DrivesE2ETests, manual: attach a BitLocker-encrypted USB stick and check the label

### DEV-025 · AutoPlay (P2)
- [x] Attaching a removable test image with AutoPlay on and "Ask every time" posts a notification with Open folder / Take no action actions; a DCIM card also offers Import photos and videos.
- [x] "Open folder to view files" opens a new window at the volume; "Take no action" does nothing.
- [x] With `integrations.autoPlay.enabled` = false no notification is posted.
- [x] With notifications denied, an in-app HUD appears instead.
- [x] AutoPlay is off by default (D-133): with the default settings, connecting a drive, card or camera posts nothing and shows no chooser; turning on Settings ▸ Integrations ▸ AutoPlay brings the chooser back.
- [x] Several drives at once show one in-app chooser at a time (one waiting prompt per drive); removing a drive closes its open chooser without an action and drops its waiting prompt, and its notification is withdrawn, so nothing is left to click away; a late answer to a removed drive's notification does nothing.
- [ ] Verified by: ExplorerSystemTests/AutoPlayServiceTests, AppTests/DevicesE2ETests, manual: insert an SD card with DCIM

### DEV-026 · Change volume icon (P2)
- [x] Pasting an image onto the icon in Properties writes `.VolumeIcon.icns` on the test image and the tile shows it; Restore Default removes it.
- [x] A FAT image with `autorun.inf` `icon=` shows that icon when no custom icon exists.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests, ExplorerPreviewTests/AutorunIconTests, ExplorerDialogsUITests/PropertiesGeneralRowsTests

### DEV-027 · USB drives and memory cards (P0)
- [x] A USB stick appears under This Mac and as a top-level node with the external-drive symbol; an SD card uses the `sdcard` symbol.
- [x] A volume with a `DCIM` folder offers Import Pictures and Videos… in its context menu; one without does not.
- [x] Copy, rename, trash and search work on the stick like on a local folder.
- [ ] Verified by: ExplorerSystemTests/VolumeServiceTests, manual: insert a USB stick and an SD card on a Mac without Full Disk Access and confirm the Removable Volumes prompt text

### DEV-028 · Cameras and phones (PTP) as browsable devices (P2)
- [x] A connected PTP device appears under Devices and drives with a read-only badge; its DCIM tree is browsable with thumbnails.
- [x] Copying a photo out to a folder produces the original file; New Folder, Rename and Paste are disabled on the device.
- [x] Delete from Device… asks for confirmation and removes the file from the device.
- [x] With `navigation.pane.showDevices` = false the device node is hidden.
- [ ] Verified by: ExplorerSystemTests/DeviceBrowserTests (fake ICC), manual: connect an iPhone and a camera

### DEV-029 · iPhone and iPad (P2)
- [ ] After "Trust", the iPhone appears with its own name and the iPhone symbol; its camera roll is browsable.
- [ ] Its context menu offers Show in Finder for app documents.
- [ ] Verified by: manual: connect an iPhone, trust the Mac, browse DCIM

### DEV-030 · Android and other MTP devices (P2)
- [x] An Android phone in MTP mode shows the empty state "Switch your phone to “Transfer photos (PTP)”…" in English and German.
- [x] A fake Android phone in PTP mode appears under Devices and drives with the phone symbol and the read-only badge and shows no MTP empty state; its DCIM tree is browsable with thumbnails, copying a photo out produces the original file, and New Folder, Rename and Paste are disabled on it.
- [ ] Verified by: ExplorerSystemTests/DeviceBrowserTests (fake IOKit match, fake ICC), manual: connect an Android phone in both modes

### DEV-031 · Import pictures and videos (P2)
- [x] The import sheet defaults to `~/Pictures` and "Year-Month" subfolders; importing 3 fake photos dated 2026-05 creates `2026-05/` with 3 files.
- [x] A second import of the same items skips them; "Delete from device after importing" deletes them on the fake device.
- [x] The destination opens in a new tab when the job finishes.
- [x] Verified by: ExplorerOperationsTests/ImportJobTests, ExplorerDialogsUITests/ImportSheetTests

### DEV-032 · Phone Link wireless phone node (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "AirDrop and the PTP device node".

### DEV-033 · Mount ISO and IMG images (P1)
- [x] Double-clicking a test `.iso` mounts it read-only and navigates the current tab to its volume; `drive.mount` mounts without navigating.
- [x] With `files.diskImages.open` = defaultApp double-click opens the default app instead.
- [x] Opening an already attached image does not attach it again (one volume only).
- [x] The HUD shows "Mounting “NAME”…" / „„NAME“ wird aktiviert …“; a corrupt image shows "“NAME” couldn't be mounted." with the reason.
- [x] No Finder window opens during mounting.
- [x] Verified by: ExplorerSystemTests/DiskImageServiceTests, ExplorerCommandsTests/DriveCommandsTests

### DEV-034 · Mount VHD / VHDX (P2)
- [x] A dynamic VHD fixture and a VHDX fixture show Mount disabled with the tooltip "macOS cannot mount VHD images".
- [x] A fixed VHD fixture mounts (or reports the documented error when the raw attach is rejected on the test OS).
- [x] Verified by: ExplorerSystemTests/DiskImageServiceTests

### DEV-035 · Mac disk images (DMG, sparse, CDR) incl. encrypted (P1)
- [x] An AES-encrypted test DMG asks for the password; the correct password mounts it; the password never appears in process arguments.
- [x] "Remember password in my keychain" stores it; the next mount does not ask.
- [x] A DMG with a license agreement shows the text; Disagree cancels, Agree mounts.
- [x] Verified by: ExplorerSystemTests/DiskImageServiceTests, ExplorerCommandsTests/DriveCommandsTests, AppTests/PanelSheetsE2ETests, ExplorerDialogsUITests/DiskImagePasswordSheetTests, ExplorerSystemTests/DiskImageIntegrationTests

### DEV-036 · Eject a disk image and show its source (P1)
- [x] The mounted image's tile reads "Disk image" / „Festplattenimage“; Properties show its source path.
- [x] "Show Disk Image" (⌥⌘R) reveals and selects the `.dmg`; ⌘E detaches the image.
- [x] Verified by: ExplorerSystemTests/DiskImageServiceTests, ExplorerSystemTests/VolumeNamingTests, ExplorerCommandsTests/DriveCommandsTests, ExplorerDialogsUITests/VolumePropertiesTests

### DEV-037 · Burn disc image (P2)
- [x] Burn Disc Image… is hidden without a burner and shown with one.
- [x] Burn Disc Image… on a test ISO opens the sheet with the burner pop-up, Verify disc after burning and Eject when done, both checked by default.
- [ ] Verified by: ExplorerCommandsTests/DriveCommandsTests (fake DRDevice), manual: burn a test ISO to a CD-RW with Verify on

### DEV-038 · Burn files to disc, Finish burning, Erase disc (P2)
- [ ] With blank media, dropped files appear in "Files Ready to Be Written to the Disc" as aliases; Finish Burning writes a readable disc.
- [ ] Erase Disc… on RW media offers Quick and Full and erases.
- [ ] Verified by: manual: optical drive with CD-RW media

### DEV-039 · New disk image from a folder (P2)
- [x] New Disk Image from “Folder”… creates "Folder.dmg" (UDZO) next to the folder; an existing name yields "Folder (2).dmg".
- [x] Choosing AES-256 asks for a password and the image requires it to mount.
- [x] Verified by: ExplorerSystemTests/DiskImageServiceTests, ExplorerDialogsUITests/NewDiskImageSheetTests

### DEV-040 · Optical drives and audio CDs (P2)
- [ ] An audio CD shows its tracks as .aiff files that play and copy.
- [ ] ⌘E ejects the disc; an empty drive appears only with `view.hideEmptyDrives` = false.
- [ ] Verified by: manual: external optical drive with an audio CD

### DEV-041 · Network discovery (P1)
- [x] Fake Bonjour results for `_smb._tcp`, `_ipp._tcp`, `_airplay._tcp` group into Computer, Printers, Media Devices in the fixed order; German headers „Computer“, „Drucker“, „Mediengeräte“.
- [x] A host advertised via Bonjour and WS-Discovery with the same IP appears once.
- [x] Removing a fake service removes the host within 1 s.
- [x] Every service type browsed is listed in `NSBonjourServices` (Info.plist test).
- [ ] Verified by: ExplorerSystemTests/NetworkBrowserTests, AppTests/InfoPlistTests, manual: a network with a Mac, a Windows PC and a printer

### DEV-042 · Local network access banner (P1)
- [x] A fake policy-denied browser state shows the banner with the English and German text; clicking opens the Local Network privacy pane URL.
- [x] The banner disappears when the fake browser becomes ready.
- [x] Verified by: ExplorerBrowserUITests/PageBarsTests.deniedLocalNetworkAccessShowsADismissibleBanner, ExplorerBrowserUITests/LocalNetworkBannerTests, ExplorerSystemTests/NetworkBrowserTests

### DEV-043 · Browse a server: share list (P1)
- [x] Parsing a recorded `smbutil view` output yields the disk shares; `$` shares are hidden unless `navigation.network.showHiddenShares` = true.
- [x] Opening an unmounted share mounts it and navigates into it; a mounted share opens its mount path and carries the connected badge.
- [x] The address bar shows `smb://server` or `\\server` according to `navigation.addressBar.networkPathStyle`.
- [ ] Verified by: ExplorerSystemTests/NetworkBrowserTests, ExplorerModelTests/NetworkLocationProviderTests (aHostListsItsSharesAndMountedSharesOpenTheirMount, openingAnUnmountedShareMountsAndNavigates), ExplorerSystemTests/ShareListingTests, ExplorerCoreTests/BreadcrumbModelTests, manual: open a NAS in Network

### DEV-044 · Map network drive (P1)
- [x] Map Network Drive… and ⌘K open the same sheet with the fields in the specified order and Reconnect at login checked by default.
- [x] Mapping `\\server\share\sub` with label "Z:" mounts the share, navigates to `sub`, and lists "share (\\server) (Z:)" (UNC style) under Network locations.
- [x] The mapping record persists across relaunch (`NetworkLocationStore`, temporary base directory in tests).
- [x] The sheet's controls have accessibility labels; German labels are complete (localization audit).
- [ ] Verified by: ExplorerStoresTests/NetworkLocationStoreTests, ExplorerDialogsUITests/ConnectToServerSheetTests, manual: map a share on a real SMB server

### DEV-045 · Reconnect at login (P1)
- [x] At launch, a mapping with `reconnectAtLogin` = true is mounted without UI (fake NetFS records `kNAUIOptionNoUI`).
- [x] Two failing mappings produce exactly one notification "Couldn't reconnect all network drives." when `general.notifications.networkDrivesNotReconnected` = true, none when false.
- [x] A network-path change to satisfied and a wake event trigger another attempt.
- [x] Verified by: ExplorerSystemTests/NetworkMounterTests

### DEV-046 · Credentials and Keychain (P1)
- [x] Connect As… passes `kNAUIOptionForceUI` and `kNetFSForceNewSessionKey` to NetFS (fake).
- [x] Connect As… and mounts without a saved server password leave the password to NetFS; the only password the mounter takes is one saved for a server (SRV-011).
- [ ] Verified by: ExplorerSystemTests/NetworkMounterTests, manual: connect as a registered user with "Remember this password in my keychain" checked, disconnect, and reconnect without a password prompt

### DEV-047 · "Connect to a Web site…" link (P2)
- [x] The link closes the Map Network Drive sheet and opens Add a Network Location.
- [x] The link's text is localized in English and German and is reachable with Full Keyboard Access.
- [x] Verified by: ExplorerDialogsUITests/ConnectToServerSheetTests

### DEV-048 · Disconnect network drive (P1)
- [x] Disconnect on a mapped volume unmounts it and removes the mapping; ⌘E unmounts and keeps it.
- [x] Disconnect Network Drive… lists all mappings with check boxes and disconnects the checked ones.
- [x] With an open file on the share the confirmation appears with a destructive Disconnect button.
- [ ] Verified by: ExplorerCommandsTests/NetworkCommandsTests, manual: disconnect a share with a file open in TextEdit

### DEV-049 · Add a network location (P2)
- [x] The three-step sheet saves a WebDAV location without mounting; it appears under This Mac ▸ Network locations.
- [x] The FTP step appears only for `ftp://` addresses; "Log on anonymously" is checked by default.
- [x] Opening the saved location mounts it; Remove Network Location deletes the record.
- [x] Verified by: ExplorerDialogsUITests/AddNetworkLocationSheetTests, ExplorerStoresTests/NetworkLocationStoreTests

### DEV-050 · UNC and network path syntax (P1)
- [x] The parser converts each example of the spec (`\\host\share\p`, `\\host@SSL@443\DavWWWRoot\p`, `\\host@8080\DavWWWRoot\p`, `\\host\DavWWWRoot\p`, `file://host/share`, `cifs://host/share`) to the specified URL and sub-path.
- [x] `\\?\C:\x` and `\\.\PhysicalDrive0` are rejected with "Windows device paths aren't supported on macOS." / „Windows-Gerätepfade werden unter macOS nicht unterstützt.“.
- [x] While `/Volumes/share` is mounted from `smb://host/share`, the breadcrumb shows the network form per `navigation.addressBar.networkPathStyle`.
- [x] Verified by: ExplorerCoreTests/NetworkPathParserTests, ExplorerCoreTests/BreadcrumbModelTests

### DEV-051 · Protocol support matrix (P1)
- [x] With a fake file-system table lacking `afp.fs`, `afp://` addresses show "This kind of server isn't supported on this Mac."; `sftp://` always does.
- [x] `ftp://` mounts are read-only (DEV-012 rules apply).
- [x] Verified by: ExplorerSystemTests/NetworkMounterTests

### DEV-052 · Disconnected mapped drives and offline behaviour (P1)
- [x] An unmounted mapping is drawn dimmed with the red badge and the status "Disconnected" / „Getrennt“; opening it attempts a mount.
- [x] A fake network volume whose listing never returns shows "The server “host” isn't responding." after 15 s and the main thread is never blocked longer than 50 ms.
- [ ] Verified by: ExplorerModelTests/ThisMacLocationProviderTests, ExplorerFileSystemTests/DirectoryListerTests (hanging fake), manual: unplug the network while a share is open

### DEV-053 · Network error messages (P1)
- [x] Each mapped errno (`ENOENT`, `EHOSTUNREACH`, `ETIMEDOUT`, `ECONNREFUSED`, `EAUTH`, `EACCES`, `EINVAL`, `ENOTSUP`) produces the specified English and German message; −128 produces no alert; `EEXIST` reuses the mount.
- [x] The disclosure section shows the technical code.
- [x] Verified by: ExplorerCoreTests/ExplorerErrorTests, ExplorerSystemTests/NetworkMounterTests

### DEV-054 · Deleting on network locations (P0)
- [x] ⌘⌫ on a file on a volume without trash support shows the permanent-delete confirmation immediately (no trash attempt, verified by a fake that fails the test if `trashItem` is called).
- [x] Delete removes the file; no undo entry is registered.
- [x] "Apply to all current items" answers the prompt once for a multi-selection.
- [ ] Verified by: ExplorerOperationsTests/FileOperationEngineTests, ExplorerSystemTests/VolumeServiceTests, manual: delete a file on an SMB share

### DEV-055 · Characters Windows doesn't allow on SMB (P2)
- [x] Copying "a:b.txt" to a fake smbfs destination with `files.windowsInvalidCharacters` = ask shows the prompt; Replace with _ creates "a_b.txt"; Keep keeps the name.
- [x] With `replace` no prompt appears; written names are NFC.
- [x] Verified by: ExplorerCoreTests/NameValidatorTests, ExplorerOperationsTests/FileOperationEngineTests

### DEV-056 · Share a folder on the network (P2)
- [x] Properties ▸ Sharing shows "Share this folder on the network"; with File Sharing off it shows the hint and Open Sharing Settings….
- [x] Enabling sharing on a folder calls the helper with `sharing -a` and the folder then shows Sharing status "Shared".
- [ ] Verified by: ExplorerSystemTests/FileSharingServiceTests (fake helper), manual: share a folder and connect from another Mac

### DEV-057 · Media devices, routers and device webpage (P2)
- [x] A fake SSDP router with a presentationURL appears under Network Infrastructure; Open Device Webpage opens that URL.
- [x] Non-http(s) presentation URLs are not opened.
- [x] Verified by: ExplorerSystemTests/NetworkBrowserTests

### DEV-058 · Offline Files and Sync Center (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "cloud folders with Always Keep on This Device".

### DEV-059 · HomeGroup (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "File Sharing and AirDrop".

### DEV-060 · Performance and hygiene on network volumes (P0)
- [x] Listing a 10,000-item folder on a slowed fake network volume shows the first ≤ 500 items before the rest and "Loading…" / „Wird geladen …“ in the status bar.
- [x] No `.DS_Store` is created on the share after browsing, changing views and sorting (file system check).
- [x] With `view.network.thumbnails` = false no thumbnail requests are issued for the share.
- [x] A file added by another client appears within 10 s while the window is key.
- [ ] Verified by: ExplorerFileSystemTests/DirectoryListerTests, ExplorerModelTests/FolderContentsTests, manual: add a file from a Windows PC to an open share

### DEVICES-G1 · Computer header in the Network view (P1)
- [x] A host location shows the header with "Not Connected" / „Nicht verbunden“; after a fake guest mount "Connected as: Guest" / „Verbunden als: Gast“; after a registered mount "Connected as: alex" and the Disconnect button.
- [x] Share Screen… appears only when the host has `_rfb._tcp`; Remote Desktop… only when RDP-capable.
- [x] Disconnect unmounts all volumes of the host and keeps saved mappings.
- [x] The header is one accessibility group and each button's label contains the host name.
- [ ] Verified by: ExplorerBrowserUITests/PageBarsTests.aComputerShowsItsHeaderWithStatusAndButtons, ExplorerSystemTests/ShareListingTests (headerTexts, connectionStatusFromMountedVolumes), ExplorerCommandsTests/NetworkCommandsTests.disconnectOnAComputerUnmountsItsSharesAndKeepsMappings, ExplorerSystemTests/NetworkBrowserTests, manual: connect to a Mac as Guest and as a user

### DEVICES-G2 · Share Screen… (P1)
- [x] For a fake host resolved to `mini.local:5900` with SMB user "alex", Share Screen opens `vnc://alex@mini.local`; for port 5901 `vnc://alex@mini.local:5901`.
- [x] With `integrations.screenSharingApp` = screenSharing the URL is opened with `com.apple.ScreenSharing`.
- [x] Selecting 5 capable hosts asks "Open 5 screen sharing sessions?".
- [x] In the command bar the button is disabled with the tooltip "This computer doesn't offer screen sharing." for hosts without `_rfb._tcp`.
- [ ] Verified by: ExplorerSystemTests/RemoteAccessLauncherTests, manual: share the screen of another Mac

### DEVICES-G3 · Remote Desktop… (P2)
- [x] With a fake installed client, Remote Desktop writes an `.rdp` file with `full address:s:host` and `prompt for credentials on client:i:1` (CRLF) and opens it with the client.
- [x] Without a client the alert "To connect with Remote Desktop, install Windows App." appears with Open App Store.
- [x] Temporary `.rdp` files are deleted at the next launch.
- [ ] Verified by: ExplorerSystemTests/RemoteAccessLauncherTests, manual: connect to a Windows Pro PC with Windows App

### DEVICES-G4 · Remote-access capability detection and host merging (P2)
- [x] `_smb._tcp`, `_rfb._tcp` and `_ssh._tcp` with the same instance name merge into one computer with screenSharing and ssh capabilities.
- [x] The RDP probe runs only for Windows-classified or typed hosts, at most 4 in parallel, and its result is cached for 5 minutes (fake clock).
- [x] A denied Local Network permission leaves RDP "unknown" and the command enabled.
- [x] Verified by: ExplorerSystemTests/NetworkBrowserTests

### DEVICES-G5 · Remote-access addresses in Connect to Server and remote aliases (P2)
- [x] Typing `vnc://host` in Connect to Server opens the handler instead of mounting and adds it to Recent Servers.
- [x] Without a handler the message "There's no app on this Mac to open “vnc://…”." appears.
- [x] Create Alias on a screen-sharing-capable computer offers three kinds; the Screen Sharing alias is a `.vncloc` that opens Screen Sharing.
- [x] Verified by: ExplorerCoreTests/NetworkPathParserTests, ExplorerSystemTests/RemoteAccessLauncherTests

### DEV-061 · Cloud provider nodes (P0)
- [x] With fake `~/Library/CloudStorage/OneDrive-Personal` and `GoogleDrive-a@b.c` folders, the navigation pane shows iCloud Drive plus two provider nodes below Home and Gallery, named from the folder names.
- [x] Adding or removing a domain folder updates the section within 1 s; `navigation.pane.showCloudProviders` = false hides it.
- [x] ⇧⌘I opens iCloud Drive; New and Paste are disabled at a read-only domain root and enabled in its subfolders.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, ExplorerChromeUITests/NavigationPaneViewControllerTests, manual: OneDrive and iCloud Drive installed

### DEV-062 · Availability status icons and the Status column (P0)
- [x] Inside a cloud folder the Status column appears right after Name.
- [x] Each fake resource-value state maps to the specified state and symbol (pinned, available, cloudOnly, syncing with percent, paused, error, conflict, excluded, shared overlay).
- [x] Sorting by Status follows the declared enum order.
- [x] Each icon has an English and German accessibility text identical to the Availability status wording.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, ExplorerDesignTests/ItemIconViewTests, manual: iCloud Drive with a cloud-only and a downloading file

### DEV-063 · Availability status text column (P1)
- [x] The Availability status column shows the exact English and German texts of Appendix C §C.1.16 for each state.
- [x] With `navigation.pane.alwaysShowAvailabilityStatus` = false, available-state icons show only on hover.
- [x] Verified by: ExplorerCoreTests/PropertyCatalogTests, AppTests/LocalizationE2ETests

### DEV-064 · Always Keep on This Device (P1)
- [x] The command's title is "Always Keep on This Device" / „Immer auf diesem Gerät beibehalten“ and it shows a check mark when the item or an ancestor is pinned.
- [x] Turning it on sets `com.apple.fileprovider.pinned#PX` = "1" on the item and calls startDownloading (fake); turning it off removes the xattr; undo restores the previous state.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, manual: pin a folder in iCloud Drive and in OneDrive

### DEV-065 · Free Up Space (P1)
- [x] Free Up Space removes the pin xattr and calls evict (fake); the item becomes cloudOnly.
- [x] An item that fails with `NSFileWriteUnknownError` reports "“X” can't be made online-only because it hasn't finished uploading." while other items continue.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, manual: free up space on a downloaded iCloud file

### DEV-066 · Download on open, Download Now and progress (P1)
- [x] Download Now on a cloud-only fake item starts the download and shows progress in the Status column and a status-bar activity item.
- [x] Copying a cloud-only file out of the cloud shows the phase "Downloading 1 item from iCloud Drive…" before copying.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, ExplorerOperationsTests/FileOperationEngineTests, manual: copy a cloud-only file to the Desktop

### DEV-067 · Preventing accidental hydration (P0)
- [x] Every background worker entry point sets `IOPOL_MATERIALIZE_DATALESS_FILES_OFF` (a test asserts the thread policy inside folder size, search crawler, thumbnail, metadata, Git and archive workers).
- [x] Calculating the size of a folder containing a dataless file fixture does not materialize it (`SF_DATALESS` still set afterwards).
- [x] The preview pane shows "Download to preview" / „Zum Anzeigen der Vorschau laden“ and a Download button for a cloud-only file.
- [ ] Verified by: ExplorerFileSystemTests/FolderSizeCalculatorTests, ExplorerSearchTests/CrawlerBackendTests (crawlerWorkersRunWithMaterializationOff), ExplorerPreviewTests/ThumbnailGeneratorTests (thumbnailWorkersRunWithMaterializationOff), ExplorerPreviewTests/PreviewProviderRegistryTests, manual: browse a large cloud-only OneDrive folder and check that nothing downloads

### DEV-068 · Sync errors and conflicts (P1)
- [x] A fake item with an upload error shows the error badge and the error text in the tooltip; the status bar shows "1 sync issue" / „1 Synchronisierungsproblem“.
- [x] Resolve Conflicts… lists the current and conflicting versions; Keep This Version marks the conflict resolved; Keep Both creates a copy named with the duplicate style.
- [ ] Verified by: ExplorerSystemTests/CloudStatusServiceTests, ExplorerDialogsUITests/ResolveConflictsSheetTests, manual: create an iCloud conflict from two Macs

### DEV-069 · Pause and resume syncing (P2)
- [x] Pause Syncing appears only when the fake item reports supported sync controls; afterwards the item shows "Sync paused" and the command reads "Resume Syncing".
- [x] Resume Syncing on a fake item reporting a conflict offers Keep My Changes, Use the Version in the Cloud and Cancel.
- [x] Verified by: ExplorerSystemTests/CloudStatusServiceTests

### DEV-070 · Shared-item indicators (P2)
- [x] A fake shared item shows the people overlay, Sharing status "Shared" / „Geteilt“ and Shared by with the formatted owner name; for the owner "You".
- [x] The details pane of a fake shared item with read-write permission reads "Shared by <name> · You can make changes" / „Geteilt von <name> · Du kannst Änderungen vornehmen“.
- [x] Verified by: ExplorerSystemTests/CloudStatusServiceTests

### DEV-071 · Provider-specific actions (P2)
- [x] The provider submenu is titled with the provider's name and contains the specified items, including Show in Finder and Open <Provider>.
- [x] Selecting Open <Provider> launches the provider app registered for the domain (fake workspace records its bundle identifier).
- [x] Verified by: ExplorerCommandsTests/CloudCommandsTests

### DEV-072 · Cloud storage quota (P2)
- [x] Inside iCloud Drive, "…" offers iCloud Settings…; inside a File Provider domain it offers Open <Provider>; no quota figure is shown anywhere.
- [x] iCloud Settings… opens the Apple Account settings URL (fake workspace records the URL).
- [x] Verified by: ExplorerCommandsTests/CloudCommandsTests

### DEV-073 · Don't Sync This Item (P2)
- [x] Don't Sync This Item shows the warning and then sets `ubiquitousItemIsExcludedFromSyncKey` (fake); items ending in `.nosync` show "Excluded from sync".
- [x] Cancel in the warning leaves the item's exclusion state unchanged.
- [x] Verified by: ExplorerSystemTests/CloudStatusServiceTests

### DEV-074 · Legacy `.icloud` placeholder files (P2)
- [x] A fixture `.Report.pdf.icloud` is listed as "Report.pdf" with the cloudOnly state and its recorded size; the stub itself is not listed.
- [x] Opening it requests the download of `Report.pdf`.
- [x] Verified by: ExplorerFileSystemTests/FileItemFactoryTests

### DEV-075 · iCloud Desktop & Documents (P2)
- [x] When the fake Desktop reports `isUbiquitousItem`, Desktop shows the Status column; otherwise no banner is shown.
- [x] Desktop and Documents Properties contain the link "Sync Desktop and Documents with iCloud…" in English and German.
- [x] Verified by: ExplorerModelTests/FolderContentsTests

### DEV-076 · OneDrive Personal Vault (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "encrypted disk image or password-protected ZIP".

### DEV-077 · Storage Sense dehydration schedule (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Free Up Space and System Settings ▸ General ▸ Storage (Optimize Mac Storage)".

### DEV-078 · Browse a ZIP file as a folder (P0)
- [x] Double-clicking a fixture ZIP navigates into it; the breadcrumb shows `…/Archive.zip/sub`; Back returns to the containing folder.
- [x] Details shows Name, Type, Compressed size, Password protected, Size, Ratio, Date modified with the fixture's exact values (Ratio whole percent, stored entries 0 %).
- [x] Quick Look and the preview pane show an entry's content; the temp folder is removed at quit and at the next launch.
- [x] With `files.archives.open` = archiveUtility the ZIP opens in Archive Utility; with `navigation.pane.archivesAsFolders` = false it does not expand in the tree.
- [x] Verified by: ExplorerCoreTests/ZipFormatTests, ExplorerFileSystemTests/ArchiveReaderTests, AppTests/ArchiveE2ETests

### DEV-079 · Browse other archive formats (read-only) (P1)
- [x] Fixtures `.7z`, `.rar` (RAR5), `.tar.gz`, `.tar.bz2`, `.tar.xz`, `.cab`, `.gz` open as read-only folders with correct names, sizes and dates.
- [x] Dropping a file onto a `.7z` or `.tar.gz` item, or into a browsed `.7z`, is refused and the status bar shows "Items can only be added to ZIP archives." / „Objekte können nur zu ZIP-Archiven hinzugefügt werden.“; ZIP archives show no such message.
- [x] Without a `zstd` executable a `.tar.zst` fixture shows the "needs the “zstd” tool" message; with a fake `zstd` on the search path it browses.
- [x] Verified by: ExplorerFileSystemTests/ArchiveReaderTests, ExplorerBrowserUITests/DropTargetControllerTests (readOnlyArchivesRefuseDropsWithTheOnlyZipMessage), AppTests/ArchiveE2ETests

### DEV-080 · Opening a file inside an archive (P1)
- [x] Opening a `.txt` entry opens a read-only temp copy with the default app; the copy carries the archive's quarantine xattr when the archive has one.
- [x] Opening an `.app` entry shows the "Extract all files first?" prompt with Extract All, Run Anyway, Cancel.
- [x] Verified by: ExplorerFileSystemTests/ArchiveReaderTests, ExplorerCommandsTests/FileCommandsTests

### DEV-081 · Copy or drag items out of an archive (P0)
- [x] ⌘C on two entries and ⌘V in a folder extracts both with the progress text "Extracting 2 items from “Archive.zip” to “Desktop”" (German variant checked).
- [x] An existing target shows the Replace or Skip dialog; Skip leaves it unchanged.
- [x] Dragging an entry to Finder produces the file via file promise.
- [x] Extract To ▸ lists Desktop, Documents, Downloads, recent destinations and Choose Folder….
- [x] Deflated ZIP entries and `.xz` data larger than one inflater buffer (3 MB) arrive byte-identical when the reader of the entry stream lags behind the decoder (decoded chunks own their bytes).
- [x] Verified by: ExplorerModelTests/FileClipboardTests, ExplorerOperationsTests/ExtractJobTests, AppTests/ArchiveE2ETests, ExplorerFileSystemTests/ArchiveReaderTests.decodedChunksStayIntactWhenTheConsumerLagsBehind

### DEV-082 · Add, delete, rename and create folders inside a ZIP (P1)
- [x] Dropping a file into a ZIP adds it; the untouched entries' compressed bytes are byte-identical after the rewrite.
- [x] Delete from Archive… asks for confirmation and removes the entry; `/usr/bin/unzip -t` reports the archive as valid afterwards.
- [x] Rename and New Folder inside the ZIP work; the original archive is replaced atomically (no partial file after a forced cancel).
- [x] Verified by: ExplorerOperationsTests/ArchiveWriterTests

### DEV-083 · Extract All (P0)
- [x] The sheet proposes `<parent>/<name>` for `Name.zip` and `<parent>/Name` for `Name.tar.gz`; Choose… changes it.
- [x] Extracting a 1,000-entry fixture reproduces all files byte-identically (compared with `ditto -x -k`), with progress; Cancel removes partially written files.
- [x] With "Show extracted files when complete" checked the destination opens in a new tab; the check-box state is remembered after relaunch.
- [x] A corrupt archive reports "The compressed folder “X” is invalid." / „Der komprimierte Ordner „X“ ist ungültig.“.
- [x] Verified by: ExplorerOperationsTests/ExtractJobTests, ExplorerDialogsUITests/ExtractSheetTests, AppTests/ArchiveE2ETests (en + de)

### DEV-084 · Extract Here and Extract to "Name" (P2)
- [x] The commands appear only with `files.archives.extraExtractCommands` = true.
- [x] Extract Here on an archive with one top-level folder creates no extra wrapper; with several top-level items they land in the current folder.
- [x] Extract to “Name” uses "Name (2)" when "Name" exists.
- [x] Verified by: ExplorerOperationsTests/ExtractJobTests

### DEV-085 · Password-protected archives (P1)
- [x] ZipCrypto and AES-256 fixtures (created by `/usr/bin/zip -e` and `bsdtar --format zip --options zip:encryption=aes256`) extract after entering the password; a wrong password shows "The password is incorrect.".
- [x] No password appears in any process argument during these tests (argument capture).
- [x] An AES-256 ZIP written by MacExplorer is readable by `bsdtar` with the password.
- [x] An encrypted 7z fixture shows "This archive is encrypted with a method MacExplorer can't open.".
- [x] Extracting or updating an encrypted ZIP asks "Password needed" / „Kennwort erforderlich“ ("The file “X” is password protected. Enter the password below.", [ ] Remember for this session) instead of the error sheet; OK hands the password to the session's password store (`ArchivePasswordStore.offer`) and the job tries again; the next prompt of the same job shows "The password is incorrect." / „Das Kennwort ist falsch.“; Cancel cancels the job.
- [x] Opening an encrypted entry asks the same prompt until the password works; Cancel opens nothing. Quick Look prepares every visible item and never asks: it previews an encrypted entry with the password remembered for the session.
- [x] Verified by: ExplorerFileSystemTests/ArchiveReaderTests, ExplorerOperationsTests/ArchiveWriterTests, ExplorerOperationsTests/ExtractJobTests, ExplorerDialogsUITests/ArchivePasswordSheetTests, ExplorerModelTests/OpenIntentResolverTests (encryptedArchiveEntriesAskForThePassword), ExplorerModelTests/QuickLookItemResolverTests (encryptedEntriesNeverAskWhileThePanelPreparesThem)

### DEV-086 · Compress to ZIP (P0)
- [x] Compress to ZIP on "Report.pdf" creates "Report.zip" in the same folder, selected in rename mode; a second run creates "Report (2).zip".
- [x] The ZIP contains empty folders and hidden files, no `.DS_Store`, no `__MACOSX`, UTF-8 names with bit 11 set, NFC-normalized; `unzip -t` validates it.
- [x] A symlink is stored as a link while `files.archives.storeSymlinks` = true and as the target's content when false.
- [x] Undo moves the new ZIP to the Trash.
- [x] Verified by: ExplorerOperationsTests/ArchiveWriterTests, AppTests/ArchiveE2ETests

### DEV-087 · Compress to 7z and TAR (P1)
- [x] 7z File creates a `.7z` readable by `bsdtar -tf` with LZMA2; TAR File creates an uncompressed pax-restricted `.tar`.
- [x] Naming, rename mode and undo follow DEV-086.
- [x] Verified by: ExplorerOperationsTests/ArchiveWriterTests

### DEV-088 · Create Archive (Additional Options…) (P1)
- [x] Archive format lists 7zip, tar (GNU), tar (POSIX pax interchange), tar (Restricted POSIX pax interchange), tar (POSIX ustar), ZIP in this order.
- [x] Compression method enables only the chosen format's methods and disables all others: ZIP Store, Deflate; 7zip Store, Deflate, BZIP2, LZMA1, LZMA2 (preselected), PPMd; each tar format None, BZIP2, Gzip, xz, Zstandard. Without `zstd` on the search path (fake discovery) Zstandard is disabled with the tooltip "Zstandard needs the “zstd” tool.".
- [x] Each format/method combination listed above produces an archive that `bsdtar -tf` lists with the source's entries.
- [x] The last options (not the password) are restored on the next open; the default is ZIP, level 6.
- [x] The password option is available only for ZIP.
- [x] Verified by: ExplorerDialogsUITests/CreateArchiveSheetTests, ExplorerOperationsTests/ArchiveWriterTests

### DEV-089 · Unicode names and legacy code pages (P1)
- [x] A CP850 fixture without the UTF-8 flag shows "Übersicht.txt" correctly under German system language; a CP437 fixture under en-US.
- [x] The Filename encoding pop-up appears only for non-UTF-8 archives and re-decodes the names when changed.
- [x] Names written by MacExplorer are UTF-8, flagged and NFC (a decomposed "é" source name is stored precomposed).
- [x] Verified by: ExplorerCoreTests/ZipFormatTests, ExplorerFileSystemTests/ArchiveReaderTests

### DEV-090 · Archive security (P0)
- [x] Fixtures with `../evil`, `/etc/evil`, and a symlink `link → /tmp` followed by `link/evil` extract nothing outside the destination; each skipped entry is listed with the specified message.
- [x] A zip-bomb fixture (declared 1:5000 ratio) asks before extracting; declining extracts nothing.
- [x] Every item extracted from a quarantined archive carries the archive's `com.apple.quarantine` value.
- [x] Verified by: ExplorerCoreTests/ArchivePathSanitizerTests, ExplorerOperationsTests/ExtractJobTests

### DEV-091 · macOS metadata in archives (P1)
- [x] With `files.archives.hideMacMetadata` = true a Finder-made ZIP (`ditto -c -k --sequesterRsrc --keepParent`) shows no `__MACOSX` folder and no `._*` entries.
- [x] Extracting that ZIP restores the Finder tag and extended attributes of the source file and creates no `__MACOSX` folder.
- [x] With `files.archives.includeMacMetadata` = true a tagged file keeps its tag after a round trip through MacExplorer's ZIP; with false the ZIP has no AppleDouble entries.
- [x] Verified by: ExplorerOperationsTests/ArchiveWriterTests, ExplorerOperationsTests/ExtractJobTests

### DEV-092 · Archive engine (P0)
- [x] No third-party source or binary is part of the build (dependency check in `make lint`).
- [x] ExplorerOperations does not import ExplorerFileSystem; extraction uses the `ArchiveReading` protocol (dependency-rule check).
- [x] Cancelling a 1 GB extraction stops writing within 250 ms; progress callbacks arrive at most 10 times per second.
- [x] Verified by: ExplorerCoreTests/ZipFormatTests, ExplorerOperationsTests/ExtractJobTests, `make lint`

### DEV-093 · Archive progress, cancellation and errors (P0)
- [x] Compress and extract jobs appear in the File Operations window with pause, resume and cancel (⎋).
- [x] A truncated fixture, a fixture with an unsupported method (Deflate64), and a full destination (small disk image) each produce the specified message naming archive and entry, in English and German.
- [x] Verified by: ExplorerOperationsTests/ExtractJobTests, AppTests/ArchiveE2ETests

### DEV-094 · Trash as a special folder (P0)
- [x] With injected trash roots for the home volume and two test images, the Trash view lists items from all three; English title "Trash", German „Papierkorb“.
- [x] The command bar shows Empty Trash and Restore All Items without a selection, and "Restore Selected Items" with one.
- [x] New, Paste and Rename are disabled in the Trash; dropping a file on the Trash node moves it to the Trash.
- [x] A volume without a trash folder is treated as empty and no `.Trashes` folder is created by the scan.
- [x] Verified by: ExplorerFileSystemTests/TrashInventoryTests, ExplorerModelTests/TrashLocationProviderTests, ExplorerCommandsTests/TrashCommandsTests, ExplorerChromeUITests/NavigationPaneViewControllerTests, ExplorerCoreTests/CommandBarLayoutTests

### DEV-095 · Moving to the Trash: targets and ledger (P0)
- [x] Trashing a file on a test image puts it into that image's `.Trashes/<uid>`, not into `~/.Trash`.
- [x] Each trashed item gets a ledger record with volume-relative original path, volume UUIDs and date; the record is removed when the item is restored or the Trash is emptied.
- [x] Trashing 200 files in one operation produces 200 correct records (race-free) and the status bar shows "200 items moved to the Trash" / „200 Objekte in den Papierkorb gelegt“.
- [x] The trash sound plays only when `general.sounds.trash` and the system UI sound setting are on.
- [x] Verified by: ExplorerOperationsTests/TrashLedgerTests, ExplorerOperationsTests/FileOperationEngineTests, ExplorerOperationsTests/TrashOperationTests, ExplorerModelTests/LocalizationTests, ExplorerSystemTests/UISoundPlayerTests

- [x] DEV-096 → see OPS-077

- [x] DEV-097 → see OPS-076

### DEV-098 · Trash columns: Original Location and Date Deleted (P0)
- [x] The Trash view's columns are Name, Original Location, Date Deleted, Size, Item type, Date modified with widths 250/250/130/90/140/130, sorted by Name ascending.
- [x] Original Location comes from the ledger; for a fixture item without a record it comes from a fixture `.DS_Store` (`ptbL`/`ptbN`); otherwise "Unknown" / „Unbekannt“.
- [x] Date Deleted comes from the ledger, else from the added-to-directory date; on a FAT image without a record it shows Unknown.
- [x] Verified by: ExplorerFileSystemTests/DSStoreReaderTests, ExplorerFileSystemTests/TrashInventoryTests

### DEV-099 · Restore and Restore All Items (P0)
- [x] Restore returns an item to its original folder, recreating a deleted parent folder; a name collision shows the Replace or Skip dialog.
- [x] Restore All Items with 11 items asks for confirmation; with 10 it does not.
- [x] An item whose original volume is detached shows "The original location of “X” is on “Disk”, which isn't connected." with Restore To….
- [x] Restore To… and Cut + Paste elsewhere restore into the chosen folder; Undo moves the item back to the Trash.
- [x] Verified by: ExplorerOperationsTests/RestoreJobTests, ExplorerCommandsTests/TrashCommandsTests

### DEV-100 · Empty Trash (P0)
- [x] ⇧⌘⌫ asks "Are you sure you want to permanently delete these N items?" with a destructive Empty Trash button and Cancel as the default; confirming empties the injected trash roots of all connected volumes.
- [x] A locked item triggers one "Some items are locked. Delete them anyway?" prompt for the whole operation.
- [x] No shortcut empties the Trash without confirmation (catalog test for ⌥⇧⌘⌫).
- [x] The ledger contains no records for emptied items afterwards.
- [x] Verified by: ExplorerOperationsTests/EmptyTrashJobTests, ExplorerCoreTests/CommandCatalogTests, ExplorerCommandsTests/TrashCommandsTests, ExplorerCoreTests/KeyBindingPresetTests

### DEV-101 · Trash settings (Recycle Bin Properties) (P2)
- [x] Trash Settings… opens Settings ▸ Files at the Delete and Trash section, listing each connected volume with space available and its effective policy.
- [x] Enabling "Don't move items to the Trash…" for a test image makes Delete there show the permanent-delete confirmation.
- [x] With a 1 GB limit and 1.5 GB in the Trash, the notification offers Delete Oldest Items, which deletes the oldest items until the total is below 1 GB.
- [x] Verified by: ExplorerCoreTests/TrashPolicyTests, ExplorerDialogsUITests/SettingsWindowTests, ExplorerOperationsTests/TrashLedgerTests

### DEV-102 · Automatic removal after 30 days (P2)
- [x] The Delete and Trash section shows the read-only 30-day row reflecting `FXRemoveOldTrashItems` (fake preferences on/off) and Open Finder Settings.
- [x] MacExplorer never deletes Trash items by age (no timer exists; code review).
- [x] Verified by: ExplorerDialogsUITests/SettingsWindowTests

### DEV-103 · Empty and full Trash icon (P2)
- [x] The Trash node switches between empty and full within 1 s after trashing and emptying.
- [x] With items only on a detached image the icon shows empty; the tooltip lists per-volume counts.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneViewControllerTests

- [x] DEV-104 → see OPS-109

- [x] DEV-105 → see OPS-078

### DEV-106 · Full Disk Access dependency of the Trash (P0)
- [x] With a fake FDA probe returning EPERM, the Trash view shows the card "MacExplorer needs Full Disk Access to show the Trash." / „MacExplorer benötigt vollen Festplattenzugriff, um den Papierkorb anzuzeigen.“ with Open Privacy Settings and Empty Trash with Finder.
- [x] Moving an item to the Trash and undoing it work without FDA.
- [x] Granting access (fake probe flips) removes the card on the next app activation.
- [ ] Verified by: ExplorerModelTests/TrashLocationProviderTests, manual: revoke Full Disk Access and open the Trash

### DEVICES-G6 · Delete policy on removable drives (P1)
- [x] With `files.trash.removableDrives` = moveToTrash, ⌘⌫ on a removable test image moves to its `.Trashes/<uid>` and is undoable; the one-time tip appears once and never again after dismissal.
- [x] With deleteImmediately, every delete on the removable image shows the permanent-delete confirmation even with `files.confirmTrash` = false, and no undo is registered.
- [x] A mounted disk image (protocol "Virtual Interface", model "Disk Image") is not classified as removable; an SD card ("Secure Digital") is.
- [x] A per-volume override in `files.trash.removeImmediately` wins over the class default.
- [ ] Verified by: ExplorerCoreTests/TrashPolicyTests, ExplorerSystemTests/VolumeServiceTests, manual: delete a file on a USB stick in both modes

### DEVICES-G7 · Eject when the drive's Trash has items (P1)
- [x] Ejecting a removable fake volume with 3 trashed items shows "The Trash contains 3 items from “KINGSTON”." with the size line, Eject (default), Empty and Eject (destructive, no key equivalent), Cancel; German strings as specified.
- [x] "Don't ask again" sets `files.trash.ejectWithItems` = keep; the next eject happens without the sheet.
- [x] Empty and Eject empties the volume trash, drops its ledger records and ejects; a partial failure does not eject and offers Eject Anyway.
- [x] Disk images and network volumes never show the sheet; a counting error never blocks the eject.
- [x] Eject All with two such drives shows one aggregated sheet.
- [x] Verified by: ExplorerCommandsTests/DriveCommandsTests, ExplorerSystemTests/VolumeTrashInspectorTests

### DEVICES-G8 · Trash view when a volume leaves or returns (P1)
- [x] Detaching a test image removes its trash rows from the view and the selection within 1 s; counts and the icon update.
- [x] The footer "3 items on “KINGSTON” aren't shown…" appears with `files.trash.showDisconnectedDriveNote` = true and Show lists the ledger records read-only with Restore disabled.
- [x] Re-attaching the image restores the rows with their original locations, also when it mounts at "/Volumes/KINGSTON 1".
- [x] The Empty Trash confirmation adds "Items on drives that aren't connected aren't affected." while records of absent volumes exist.
- [x] Verified by: ExplorerModelTests/TrashLocationProviderTests, ExplorerFileSystemTests/TrashInventoryTests, ExplorerBrowserUITests/PageBarsTests, ExplorerCoreTests/UndoRecordTests, ExplorerOperationsTests/EmptyTrashJobTests

### DEVICES-G9 · Undo entries that depend on a disconnected volume (P1)
- [x] After trashing a file on a test image and detaching it, Edit ▸ Undo still reads "Undo Move to Trash" and is enabled; invoking it shows the specified sheet in English and German.
- [x] OK keeps the entry; after re-attaching the image, Undo restores the file.
- [x] Skip This Step discards the entry; the next ⌘Z undoes the previous action and Redo is not available for the skipped entry.
- [x] A mixed entry offers Undo Remaining and restores only the connected part.
- [x] Verified by: ExplorerModelTests/UndoCoordinatorTests, ExplorerModelTests/AppModelTests

### DEVICES-G10 · Eject while MacExplorer uses the volume (P1)
- [x] Ejecting a test image during a copy to it shows "“X” is being used by MacExplorer (Copying …)." with Stop and Eject; Stop cancels the job, removes partial files and ejects.
- [x] Open tabs, preview and Quick Look on the volume are released without a prompt and the eject succeeds.
- [x] Detaching the image during a copy puts the job into "Waiting for “X”…"; re-attaching the same image resumes it.
- [x] Cutting files on the image, detaching it and pasting shows "The items you cut are on “X”, which isn't connected."; after re-attaching, Paste moves them.
- [x] Verified by: ExplorerOperationsTests/FileOperationEngineTests, ExplorerCommandsTests/DriveCommandsTests, ExplorerModelTests/DevicesAcceptanceTests, ExplorerOperationsTests/OperationRecoveryTests, AppTests/DevicesE2ETests

### DEVICES-G11 · Trash items from other users, other Macs and Windows (P2)
- [x] With `files.trash.showOtherComputersItems` = true, a FAT fixture with `.Trashes/501` (current uid 502) and `$RECYCLE.BIN/S-1-5-21-…/$I…`/`$R…` pairs shows the group "Items deleted on other computers" with the Mac and Windows labels; with false the group is absent.
- [x] The `$I` v2 parser returns the fixture's original path, size and deletion date (FILETIME converted to UTC).
- [x] Restoring a Windows item moves it to `/Volumes/X/Photos/x.jpg` for `E:\Photos\x.jpg`, removes both files and asks once for confirmation.
- [x] Verified by: ExplorerFileSystemTests/RecycleBinInfoTests, ExplorerFileSystemTests/TrashInventoryTests

### DEVICES-G12 · Eject for Windows (P2)
- [x] Eject for Windows is offered only on FAT and ExFAT volumes (⌥ alternate of Eject).
- [x] On a FAT fixture after confirmation, `.Trashes` (when all uid folders are empty), `.fseventsd`, `.Spotlight-V100`, `.TemporaryItems`, `.DS_Store` and `._*` files are gone and the image is ejected.
- [x] The confirmation states that Finder tags and Mac-only information will be removed (English and German).
- [x] With `files.ejectRemovesMacHelperFiles` = true, a plain eject of a FAT image performs the cleanup.
- [x] Verified by: ExplorerOperationsTests/CleanVolumeJobTests, ExplorerCommandsTests/DriveCommandsTests

### DEV-107 · Libraries root and default libraries (P2)
- [x] With a temporary home containing Documents, Music, Pictures and Movies (no Camera Roll), Libraries lists Documents, Music, Pictures, Videos only; German names Dokumente, Musik, Bilder, Videos.
- [x] No folder is created by the library defaults.
- [x] The Libraries navigation section is hidden by default and appears with `navigation.pane.showLibraries` = true.
- [x] A library location survives renaming its folder (bookmark resolution).
- [x] Verified by: ExplorerStoresTests/LibraryStoreTests, ExplorerModelTests/LibraryLocationProviderTests

### DEV-108 · Library Properties (P2)
- [x] Adding and removing a location with +/− updates the library; Set Save Location marks exactly one location.
- [x] Optimize for Pictures switches the merged view to the Pictures template.
- [x] Restore Defaults asks for confirmation.
- [x] Verified by: ExplorerDialogsUITests/LibraryPropertiesWindowTests, ExplorerCommandsTests/LibraryCommandsTests.optimizeForSaveLocationAndNavigationPaneToggle

### DEV-109 · Include in Library (P2)
- [x] Include in Library ▸ Documents adds the folder; the submenu then shows Documents checked and disabled for that folder.
- [x] The submenu is absent while libraries are disabled.
- [x] Verified by: ExplorerCommandsTests/LibraryCommandsTests

### DEV-110 · Merged library view and Arrange By (P2)
- [ ] A library with two locations shows the union of both, grouped by library location; a file added to either appears within 1 s.
- [ ] Arrange By offers the per-type lists of the spec; Pictures ▸ Month groups by month.
- [ ] Verified by: ExplorerModelTests/LibraryLocationProviderTests

### DEV-111 · New library, show/hide, restore default libraries (P2)
- [x] New Library… creates "New Library" / „Neue Bibliothek“ in rename mode; a second one is "New Library (2)".
- [x] Delete Library… removes only the definition; the folders remain.
- [x] Verified by: ExplorerCommandsTests/LibraryCommandsTests, ExplorerStoresTests/LibraryStoreTests

### DEV-112 · Saving into a library (P2)
- [x] Pasting into a library root writes into its save location and the status bar shows "Saving to: …".
- [x] Without a save location, the specified message with Library Properties… appears and nothing is written.
- [x] Verified by: ExplorerModelTests/LibraryLocationProviderTests

### DEV-113 · Standard user folders (P0)
- [x] ⇧⌘D, ⇧⌘O, ⌥⌘L and ⇧⌘H open Desktop, Documents, Downloads and the home folder; Go ▸ Pictures, Music and Movies open theirs.
- [x] A fresh profile's Quick access pins are the home folder, Desktop, Downloads, Documents, Pictures, Music, Movies in that order with the specified symbols.
- [x] German names come from the system (Schreibtisch, Dokumente, Downloads, Bilder, Musik, Filme).
- [x] Verified by: ExplorerModelTests/SpecialFoldersTests, AppTests/NavigationE2ETests (de)

### DEV-114 · Mac-only special locations (P0)
- [x] Applications lists items from both `/Applications` and `/System/Applications` (e.g. Safari and Calculator); pasting into it writes to `/Applications`.
- [x] Utilities shows the union of both Utilities folders; ⇧⌘L opens `~/Library`; ⇧⌘F opens Recents; ⇧⌘R opens the AirDrop window.
- [x] Verified by: ExplorerModelTests/SpecialFoldersTests, AppTests/NavigationE2ETests

### DEV-115 · Localized folder names (P0)
- [x] With German system language the breadcrumb shows "Schreibtisch" for `~/Desktop`; typing `~/Schreibtisch` and `~/Desktop` both navigate there.
- [x] Copy as Path on the Desktop copies `/Users/<name>/Desktop`.
- [x] A `.localized` fixture folder shows its localized name.
- [x] Verified by: ExplorerFileSystemTests/FileItemFactoryTests, ExplorerCoreTests/AddressResolverTests, AppTests/LocalizationE2ETests

### DEV-116 · Screenshots, Camera Roll, Saved Pictures (P2)
- [x] The Screenshots location opens the folder from a fake `com.apple.screencapture location` preference and falls back to Desktop when unset.
- [x] The Photos library package opens in Photos on double-click and is not browsed as a folder.
- [x] Verified by: ExplorerModelTests/SpecialFoldersTests

- [x] DEV-117 → see PANE-057

- [x] DEV-118 → see NAV-043

### DEV-119 · Known-folder Location tab (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "iCloud Desktop & Documents Folders; Show in Finder/reveal for Find Target".
- [x] Properties of Desktop and Documents contain no Location tab (UI test).

### DEV-120 · Send To folder customization (P2)
- [x] An alias to a folder placed in the SendTo folder appears in Send To ▸ with its icon and copies the selection there; an alias to an app opens the selection with that app.
- [x] Customize Send To… opens the SendTo folder in a new tab.
- [x] Verified by: ExplorerCommandsTests/ShareCommandsTests

- [x] DEV-121 → see VIEW-110

- [x] DEV-122 → see PANE-010

### DEV-123 · Git: enabling repositories (P2)
- [x] With `integrations.git.detectRepositories` = false and no listed repositories, a temporary repository shows no Git column data; adding it to the list shows it.
- [x] With detection on, a worktree (`gitdir:` file) and a submodule are detected.
- [x] Verified by: ExplorerSystemTests/GitStatusServiceTests

### DEV-124 · Git: repository information in the details pane (P2)
- [x] For a temporary repository with one commit, one staged and two modified files, the details pane shows the branch, last commit message/author/date and "+1 ~0 −0 | +0 ~2 −0".
- [x] The porcelain v2 parser maps the fixture records to: `1 .M` → Modified, `1 M.` → Staged, `1 A.` → Added, `2 R.` with score `R100` → Staged (renamed) with the original path read after the NUL separator, `2 .R` → Renamed, `u UU` → Merge Conflict, `? <path>` → Untracked, `! <path>` → ignored (Git status column blank).
- [x] Verified by: ExplorerSystemTests/GitStatusServiceTests, ExplorerSystemTests/GitPorcelainTests, ExplorerChromeUITests/DetailsPaneTests, AppTests/ChromeServicesTests

### DEV-125 · Git: per-file status and last-commit columns (P2)
- [x] The Git status column shows Modified, Untracked, Added, Staged, Renamed and Merge Conflict for the fixture files in English and German.
- [x] A folder containing one modified and one untracked file shows the higher-priority status per D-29; a clean folder is blank.
- [x] Last-commit columns are computed only for visible rows (instrumented fake).
- [x] Verified by: ExplorerSystemTests/GitStatusServiceTests

### DEV-126 · Git: status-bar summary (P2)
- [x] Inside the fixture repository the status bar shows the branch symbol and the summary string; outside a repository nothing.
- [x] A status call exceeding 2 s shows "Git status unavailable (timeout)".
- [x] Verified by: ExplorerChromeUITests/StatusBarViewTests

### DEV-127 · Git: safety, performance and tooling (P2)
- [x] With no git binary (fake discovery), `/usr/bin/git` is never executed and the Settings hint appears.
- [x] A fixture repository whose config sets `core.fsmonitor` to a marker script and a hook never runs the script (marker file absent after status).
- [x] Status never creates `.git/index.lock` while a concurrent `git` command runs (environment captured: `GIT_OPTIONAL_LOCKS=0`).
- [x] Verified by: ExplorerSystemTests/GitStatusServiceTests

### DEV-128 · Open in Terminal (P1)
- [x] Open in Terminal on a folder opens the configured terminal at that folder (fake workspace records app and URL); on a file it uses the file's folder.
- [x] With `integrations.terminalApp` set to an uninstalled bundle ID, Terminal is used.
- [ ] Verified by: ExplorerSystemTests/TerminalLauncherTests, manual: Terminal and iTerm2

### DEV-129 · Command-line launching (P1)
- [x] `mxopen ~/Documents` opens Documents in MacExplorer; `mxopen -R ~/Documents/a.txt` opens Documents with a.txt selected; `mxopen --help` prints the usage listing `[path]`, `-R|--select`, `--new-window`, `--tab` and `--help` and exits with status 0.
- [x] With `general.openExternalFoldersInNewTab` = true and again with false, `mxopen --new-window ~/Documents` opens Documents in a new window (window count +1) and `mxopen --tab ~/Documents` opens it in a new tab of the frontmost window (window count unchanged, that window's tab count +1).
- [x] With a stub `open` that records its arguments, `mxopen "/Users/Shared/Q&A #1/Übersicht"` (precomposed Ü) passes exactly `macexplorer://open?path=%2FUsers%2FShared%2FQ%26A%20%231%2F%C3%9Cbersicht` (UTF-8 bytes outside `A–Z a–z 0–9 - . _ ~` percent-encoded with uppercase hex, space as `%20`); the app opening the URL encoded the same way for a temporary folder `<tmp>/Q&A #1/Übersicht` lands in that folder.
- [ ] Verified by: AppTests/URLSchemeE2ETests, AppTests/MxopenScriptTests, manual: run `make install-cli` and each option

### DEV-130 · AI Actions submenu and settings (P2)
- [x] With a fake available model, an image's context menu contains AI Actions ▸ Remove Background, Blur Background, Visual Look Up; a PDF's contains Summarize and Ask About This File….
- [x] Turning off `integrations.ai.enabled` removes the submenu; disabling one action removes only that item.
- [x] Verified by: ExplorerCommandsTests/ToolsCommandsTests

### DEV-131 · Visual Look Up (P2)
- [ ] Visual Look Up opens the image viewer with the analysis overlay; an image without results shows "No results found for this image.".
- [ ] The web-search fallback asks for consent before any upload.
- [ ] Verified by: manual: a photo of a landmark and a blank image

### DEV-132 · Blur Background (P2)
- [x] Save as Copy creates "Name - blurred.jpg" / „Name - weichgezeichnet.jpg“ next to the original; a second run creates "(2)".
- [x] Replace Original asks for confirmation and is undoable.
- [x] An image without a subject shows the specified message.
- [x] Verified by: ExplorerSystemTests/BackgroundActionsTests (blurBackgroundSavesACopyOrReplacesTheOriginal, noSubjectShowsTheMessage), ExplorerCommandsTests/ImageCommandsTests (blurBackgroundSavesACopyOrReplacesTheOriginalAfterAConfirmation, replaceOriginalWithoutTheSheetIsUndoable), ExplorerDialogsUITests/BlurBackgroundSheetTests

### DEV-133 · Erase Objects (P2)
- [x] The item hands the image to Photos after the explanation and is hidden when Clean Up is unavailable (fake availability).
- [x] The explanation text appears before Photos opens and is localized in English and German.
- [x] Verified by: ExplorerCommandsTests/ImageCommandsTests

### DEV-134 · Remove Background (P2)
- [x] Remove Background on a fixture photo creates "Name - no background.png" with an alpha channel, selected in rename mode; undo moves it to the Trash.
- [x] Running it on 3 selected images creates 3 files in one job with a single progress HUD.
- [x] Verified by: ExplorerSystemTests/BackgroundActionsTests (removeBackgroundCreatesATransparentPNGNextToTheOriginal, severalImagesRunAsOneJob), ExplorerCommandsTests/ImageCommandsTests (removeBackgroundCreatesCopiesAndFollowsTheAISettings, removeBackgroundIsUndoneByTrashingTheNewImages)

### DEV-135 · Summarize a document (P2)
- [x] With a fake language model, Summarize on PDF, DOCX, PPTX and Markdown fixtures streams a summary; the extracted text of each fixture matches the expected text.
- [x] A document longer than the context window is summarized with map-reduce (the fake records more than one request).
- [x] With German app language the instructions request German output.
- [x] Verified by: ExplorerSystemTests/AIActionsTests

### DEV-136 · Ask About This File (P2)
- [x] The panel keeps one session per file while open; asking a question sends the chunked document context to the fake session.
- [x] Asking about an image on macOS 26 without image support shows no image-question option (availability check).
- [x] Verified by: ExplorerSystemTests/AIActionsTests

### DEV-137 · AI availability, privacy and localization (P2)
- [x] With a fake `.unavailable(.appleIntelligenceNotEnabled)` the Apple-Intelligence actions are hidden and Settings shows the one-line explanation in English and German.
- [x] No network request is made by Summarize or Ask (network-free test environment).
- [x] Verified by: ExplorerSystemTests/AIActionsTests, ExplorerDialogsUITests/SettingsWindowTests

### DEV-138 · Share (P1)
- [x] The Share button opens the system share picker anchored to the button for the selection; the File ▸ Share submenu lists the system services.
- [x] Share is disabled in the Trash.
- [ ] Verified by: ExplorerCommandsTests/ShareCommandsTests, manual: share a file via Messages

### DEV-139 · AirDrop (Nearby sharing) (P1)
- [x] AirDrop performs `sendViaAirDrop` with the selected URLs (fake service); ⇧⌘R opens the AirDrop window.
- [x] The AirDrop item is present in Send To ▸ and in the context menu of files and folders.
- [ ] Verified by: ExplorerCommandsTests/ShareCommandsTests, manual: AirDrop a file to an iPhone

### DEV-140 · Drop tray (share while dragging) (P2)
- [x] With `files.drag.dropTray` = true, dragging within 40 pt of the command bar shows the tray with AirDrop, Mail, Messages; dropping on Mail invokes the compose service with the files; with false no tray appears.
- [x] The tray disappears when the drag leaves the 40 pt area or ends without a drop.
- [x] Verified by: ExplorerBrowserUITests/DropTrayViewTests

### DEV-141 · Mail Recipient with picture resizing (P2)
- [x] With pictures selected, the Attach Files sheet offers the five sizes with estimated totals; Medium produces attachments whose longer edge is 1024 px with EXIF orientation applied.
- [x] Non-picture selections skip the sheet.
- [x] Verified by: ExplorerCommandsTests/MailRecipientTests, AppTests/CommandPanelsE2ETests.attachFilesOffersEveryPictureSizeWithItsEstimate, ExplorerCommandsTests/ShareCommandsTests

### DEV-142 · Send To submenu (P1)
- [x] Send To ▸ contains the specified entries in order, plus one entry per mounted removable/network test volume; Documents copies the selection into Documents.
- [x] Bluetooth Device appears as ⌥ alternate only when Bluetooth File Exchange exists; there is no Fax entry.
- [x] Verified by: ExplorerCommandsTests/ShareCommandsTests

### DEV-143 · Send to My Phone (P2)
- [x] No "Send to My Phone" item exists; AirDrop is offered in its place (menu snapshot test).
- [x] The AirDrop item is enabled for a single photo selection.
- [x] Verified by: ExplorerCoreTests/ContextMenuLayoutTests

### DEV-144 · Set as Desktop Picture (P2)
- [x] Set as Desktop Picture calls `setDesktopImageURL` for every screen with the specified options (fake workspace).
- [x] With 3 images selected the sheet offers the display and rotation choices; rotation changes the picture every 30 minutes (fake clock) and stops at quit.
- [x] Verified by: ExplorerSystemTests/DesktopPictureTests, ExplorerCommandsTests/ImageCommandsTests (setDesktopPictureUsesOneImageOrAsksForSeveral, severalImagesOfferTheDisplayChoice, oneDisplayAsksNoDisplayQuestion; the display count is injected)

### DEV-145 · Rotate Left and Rotate Right (P1)
- [x] Rotate Right on a JPEG fixture changes only the orientation tag (pixel data bytes unchanged); on a PNG fixture the pixels are rotated losslessly.
- [x] Undo restores the original orientation; a 20-image batch shows progress.
- [x] Rotate is disabled for non-image files and unsupported formats.
- [x] Verified by: ExplorerSystemTests/ImageRotationTests, ExplorerCommandsTests/ImageCommandsTests (rotateIsOfferedForImagesAndRotatesInOneJob, rotationIsUndoneByTurningTheImagesBack), ExplorerOperationsTests/PropertyWriterTests

### DEV-146 · Slide Show (P2)
- [x] ⌥⌘Y with 5 images selected shows them full screen starting at the first selected; ←/→ navigate, Space pauses, ⎋ exits.
- [x] The speed menu offers 3/5/10 s with 5 s as default; Shuffle and Loop work.
- [ ] Verified by: ExplorerPreviewTests/SlideShowWindowControllerTests, manual: run a slide show on an external display

### DEV-147 · Print (P2)
- [x] ⌘P on a PDF opens the print panel with its pages; on an image the accessory offers the five layouts.
- [x] For a `.docx` the print event is sent to its default app (fake Apple Events client).
- [ ] Verified by: ExplorerCommandsTests/FileCommandsTests, manual: print a photo as contact sheet to PDF

### DEV-148 · Cast to Device (AirPlay) (P2)
- [x] The media preview shows an AirPlay route button for audio and video files.
- [x] The AirPlay button has an accessibility label and is reachable with Full Keyboard Access.
- [ ] Verified by: ExplorerPreviewTests/MediaPreviewProviderTests, manual: play a video on an Apple TV

### DEV-149 · Play, Play All, Add to Music Playlist (P2)
- [x] Play opens the built-in player; Play All plays all media files of the folder in name order.
- [x] Add to Music Playlist… sends the Music Apple Event (fake client) and shows the Automation guidance on −1743.
- [x] Verified by: ExplorerCommandsTests/MediaCommandsTests

### DEV-150 · Edit with … (P2)
- [x] For a `.txt` the Open group contains "Edit with TextEdit" / „Mit TextEdit bearbeiten“, for a `.png` "Edit with Preview"; setting `integrations.editors` for `public.image` to another app changes the title.
- [x] The item is hidden when the configured app is not installed.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests

### DEV-151 · Pin to Start (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Pin to Quick access and Add to Dock".
- [x] No "Pin to Start" title exists in any menu (catalog test).

### DEV-152 · Previous Versions (P2)
- [x] Previous Versions lists fake document versions, backup copies and snapshot copies with the Location texts "Document version", "Time Machine (Disk)", "Local snapshot" grouped by date buckets.
- [x] Restore replaces the current file after the confirmation and moves the replaced version to the Trash (undoable); Restore To… copies into a chosen folder.
- [x] An item without versions shows "No previous versions available." / „Keine Vorgängerversionen verfügbar.“.
- [x] Verified by: ExplorerSystemTests/FileVersionServiceTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-153 · Document versions (NSFileVersion) (P2)
- [x] A TextEdit-saved fixture with two autosaved versions lists both; Open shows the old content read-only; Restore brings back the old content.
- [x] Restoring a document version runs under NSFileCoordinator (coordinator call recorded by the test harness).
- [x] Verified by: ExplorerSystemTests/FileVersionServiceTests

### DEV-154 · Time Machine backups (P2)
- [x] With a fake `tmutil listbackups` output and a fake backup tree, versions that differ in date or size appear; identical ones do not.
- [x] Browse Time Machine Backups… opens the Time Machine app.
- [x] Before Time Machine opens, an alert explains that it shows the backups of the folder open in Finder ("Time Machine opens and shows the backups of the folder that is open in Finder. …" / „Time Machine wird geöffnet und zeigt die Backups des Ordners, der im Finder geöffnet ist. …“) with Continue, Cancel and "Don't show again"; Cancel opens nothing; a dismissed explanation (`ui.dismissedTips`) is not shown again.
- [ ] Verified by: ExplorerSystemTests/FileVersionServiceTests, ExplorerCommandsTests/ItemExtrasCommandsTests (browseTimeMachineOpensTheFolder, browseTimeMachineExplainsFirst), manual: restore a file from a real Time Machine disk

### DEV-155 · Local snapshots (P2)
- [x] Without a snapshot mounter (1.0 has no helper, D-55), Previous Versions of an item on a volume with local snapshots lists no snapshot versions and shows the note "“Macintosh HD” has local snapshots. To see versions from them, choose File ▸ Browse Time Machine Backups…" / „„Macintosh HD“ hat lokale Schnappschüsse. Wähle „Ablage“ ▸ „Time Machine-Backups durchsuchen …“, um Versionen daraus anzuzeigen.“ (without a volume name: "This volume has local snapshots. …" / „Dieses Volume hat lokale Schnappschüsse. …“); `FileVersionList.localSnapshotsInTimeMachine` is true, nothing is mounted and no administrator prompt appears.
- [x] No text of the versions area offers or mentions a helper to install.
- [x] With an injected snapshot mounter (fake), snapshot versions appear as "Local snapshot" / „Lokaler Schnappschuss“, a mounted snapshot is reused, and it is unmounted after 5 idle minutes (fake clock).
- [x] Verified by: ExplorerSystemTests/FileVersionServiceTests (snapshotsWithoutAMounterPointToTimeMachine, noVersionsTextMentionsAHelper, snapshotsOfAMounterAppearAndAreUnmountedAfterFiveIdleMinutes)

### DEV-156 · File History settings → Time Machine (P2)
- [x] The "Exclude from Time Machine backups" check box sets `isExcludedFromBackup` and the attribute letter E; undo clears it.
- [x] Previous Versions contains the Time Machine Settings… button, which opens the Time Machine settings URL.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-157 · Security tab: viewing permissions (P1)
- [x] For a fixture with mode 0640 and an ACL entry "user:nobody allow read", the Security tab lists owner, group, everyone and nobody with the correct simplified privileges (Read & Write, Read only, No Access, Read only).
- [x] The permissions column shows "rw-r-----+".
- [x] Privilege names are localized (Lesen & Schreiben, Nur lesen, Nur schreiben (Briefkasten), Keine Rechte).
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-158 · Editing permissions (P1)
- [x] Changing "everyone" to Read only on an owned fixture sets mode o+r and is undoable.
- [x] Adding a user via the picker creates an ACL entry; − removes it.
- [x] Apply to enclosed items… applies the folder's permissions to all 100 fixture children with progress.
- [x] Changing a root-owned item routes through the helper (fake PrivilegedExecutor records the request).
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-159 · Advanced security settings (P2)
- [x] The ACE table shows type, principal, access, inherited from and applies to for a fixture with inherited ACEs.
- [x] Disable Inheritance ▸ Convert turns inherited ACEs into explicit ones; Remove deletes them.
- [x] Effective Access for the current user matches `access(2)` results on read/write/execute fixtures.
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests, ExplorerDialogsUITests/SecurityTabTests.advancedSecurityShowsPOSIXAndACLEntries

### DEV-160 · Take Ownership (P2)
- [x] Take Ownership… requests authorization and sends a recursive chown request for the chosen principal to the helper (fake).
- [x] The command is absent from context menus by default and present in the Tools menu.
- [x] Verified by: ExplorerOperationsTests/PermissionsJobTests, ExplorerCoreTests/ContextMenuLayoutTests

### DEV-161 · Administrator permission prompts (P1)
- [x] Copying into a fake root-owned folder shows "You'll need to provide administrator permission to copy to this folder." with Continue…, Skip, Cancel and "Do this for all current items"; in German the sheet reads „Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu kopieren.“ with „Fortfahren …“, „Überspringen“, „Abbrechen“ and „Für alle aktuellen Objekte wiederholen“.
- [x] Continue… requests authorization and performs the copy through the helper (fake).
- [x] A path in `/System` shows the "protected by macOS" message without Continue.
- [x] A TCC denial (fake classification) shows the DEV-200 guidance instead of the administrator prompt.
- [ ] Verified by: ExplorerOperationsTests/FailurePresentationTests (destinationAccessDeniedOffersTheAdministrator, administratorPermissionTextsFollowTheOperation, protectedAndPrivacyTexts), ExplorerOperationsTests/PreflightTests.accessDeniedOffersTheAdministratorPathAndElevatedWorkIsNotUndoable, ExplorerOperationsTests/ErrorClassifierTests.failuresUnderSIPPathsOfferNoAdministrator, ExplorerDialogsUITests/ErrorDialogsTests, manual: copy into /Applications as a standard user

### DEV-162 · "You don't currently have permission to access this folder" (P1)
- [ ] Opening a fixture folder with mode 0700 owned by another user (fake EACCES) shows the empty state with both buttons, in English and German.
- [ ] Open as Administrator (Read-Only) lists the contents through the fake helper; Get Access Permanently… adds the ACL entry after the warning.
- [ ] Verified by: ExplorerBrowserUITests/AccessDeniedViewTests, manual: open another user's home folder

### DEV-163 · Read-only attribute ↔ Locked (P1)
- [x] Checking "Read-only (Locked)" sets `uchg` on the fixture and the lock badge appears; unchecking clears it; undo reverts.
- [x] For a folder the prompt offers This Folder Only and Apply to All; Apply to All locks all enclosed files.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests

### DEV-164 · Hidden attribute (P1)
- [x] Checking Hidden sets `UF_HIDDEN`; with Hidden Items shown the item is drawn at 50 % opacity; Hide Selected Items and Unhide Selected Items toggle it.
- [x] For ".profile" the check box is on and disabled with the specified tooltip.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests, ExplorerDialogsUITests/PropertiesWindowTests

### DEV-165 · System and Archive attributes (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "Hidden and Locked attributes; SIP protection messages".

### DEV-166 · Compressed attribute ↔ APFS/HFS+ compression (P2)
- [x] Compressing a 10 MB text fixture sets `UF_COMPRESSED`, keeps the content byte-identical and reduces the allocated size; decompressing clears the flag.
- [x] The check box is disabled on a FAT test image.
- [x] With `view.colorCompressedEncrypted` = true compressed names are drawn in blue.
- [x] Verified by: ExplorerOperationsTests/PropertyWriterTests

### DEV-167 · Encrypt attribute (EFS) (P2)
- [x] Documented as not applicable in docs/FEATURES.md with the Mac alternative "encrypted disk image, password-protected ZIP, FileVault/APFS volume encryption".

### DEV-168 · Content indexing ↔ Spotlight (P2)
- [x] The Advanced attributes dialog shows "Indexed by Spotlight: Yes" for a fixture in an indexed folder and "No" inside a `.noindex` folder, plus the Spotlight Privacy Settings… link.
- [x] The volume Properties show the Spotlight indexing status returned by a fake `mdutil -s`.
- [ ] Verified by: ExplorerDialogsUITests/PropertiesWindowTests, manual: check an item in a `.noindex` folder

### DEV-169 · Unblock ↔ quarantine (P1)
- [x] For a fixture with a quarantine xattr and where-from data, General shows "Downloaded from: <URL> by <agent> on <date>" in the D-22 date format and the Unblock check box.
- [x] Unblock removes the quarantine; for an app bundle the warning appears first; undo restores the original quarantine value.
- [x] The Where from and Date downloaded columns show the fixture values.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests, ExplorerOperationsTests/PropertyWriterTests

### DEV-170 · Scan with Microsoft Defender → Check Security (P2)
- [x] Check Security… on a signed, notarized fixture app shows the signer, "Notarized: Yes" and "Gatekeeper: Accepted"; on an unsigned binary "This item isn't signed.".
- [x] No malware-scan claim appears in the result sheet texts (localization review of the sheet strings).
- [x] Verified by: ExplorerSystemTests/SecurityAssessmentTests

### DEV-171 · Ignore ownership on this volume (P2)
- [x] The check box reflects `MNT_IGNORE_OWNERSHIP` of an HFS+ test image and is absent for the startup volume.
- [x] Changing it sends `diskutil enableOwnership|disableOwnership` to the helper (fake).
- [x] Verified by: ExplorerSystemTests/VolumeServiceTests

### DEV-172 · Attributes column (P2)
- [x] A locked, hidden, quarantined fixture with extended attributes shows "LH" + "QX" letters in the specified order; the header tooltip shows the legend in English and German.
- [x] The column is off by default and can be sorted and filtered.
- [x] Verified by: ExplorerCoreTests/PropertyCatalogTests, ExplorerFileSystemTests/ItemAttributesTests

- [x] DEV-173 → see OPS-101

- [x] DEV-174 → see OPS-025

- [x] DEV-175 → see OPS-102

### DEV-176 · Opening aliases, symbolic links and their targets (P0)
- [x] Opening an alias to a folder navigates to the target and the address bar shows the target path; opening a symlink to a folder keeps the link path.
- [x] Opening an alias to a file opens the target file with its default app.
- [x] An alias to an unmounted network target asks "Connect to “server” to open “X”?" and does not mount before the answer.
- [x] Resolution for display never shows system UI or mounts volumes (`.withoutUI`, `.withoutMounting` asserted).
- [x] Verified by: ExplorerFileSystemTests/LinkResolverTests, ExplorerModelTests/LinkOpeningTests

### DEV-177 · Alias properties and Show Original (P1)
- [x] ⌥⌘R on an alias reveals and selects its original (Finder preset: ⌘R).
- [x] Select New Original… rewrites the alias so it opens the new target; undo restores the old target.
- [x] Editing a symlink's target in Properties recreates the link with the new target under the same name.
- [x] The Alias tab shows no Start in, Shortcut key or Run fields.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests, ExplorerDialogsUITests/LinkTabTests, ExplorerDialogsUITests/AliasTabTests, ExplorerOperationsTests/LinkUpdateJobsTests

### DEV-178 · Broken aliases and links (P1)
- [x] Opening an alias whose target was deleted shows the Finder message with Delete Alias, Fix Alias…, OK in English and German.
- [x] Fix Alias… with a new target makes the alias work; Delete Alias moves it to the Trash.
- [x] Broken aliases and symlinks are dimmed with the warning badge while `view.icons.brokenAliasBadge` = true, and Link status shows "Broken" / „Unterbrochen“.
- [x] Verified by: ExplorerModelTests/LinkOpeningTests, ExplorerOperationsTests/LinkUpdateJobsTests, ExplorerDesignTests/ItemIconViewTests, ExplorerFileSystemTests/LinkResolverTests

### DEV-179 · Symbolic links and hard links (P1)
- [x] A symlink fixture shows the arrow badge and Type "Symbolic Link"; a file with 3 hard links shows "Links: 3" in Properties and 3 in the Hard links column.
- [x] The Symbolic Link type label is localized („Symbolischer Link“) and Link target shows the readlink value.
- [x] Verified by: ExplorerFileSystemTests/ItemAttributesTests

### DEV-180 · Internet shortcuts (.url, .webloc, .inetloc) (P2)
- [x] `.url`, `.webloc` and `.inetloc` fixtures open their URLs (fake workspace); Type shows "Internet Shortcut" / „Internetverknüpfung“.
- [x] A `.url` with `x-custom:foo` asks before opening; `https:` opens without asking.
- [x] Verified by: ExplorerFileSystemTests/InternetShortcutReaderTests, ExplorerCommandsTests/FileCommandsTests

### DEV-181 · Windows .lnk files (P2)
- [ ] The parser returns LocalBasePath, network path and relative path of three `.lnk` fixtures created on Windows.
- [ ] A `.lnk` with a relative target next to it opens the target; one with an unresolvable drive-letter target shows the can't-be-found alert with the raw path.
- [ ] Verified by: ExplorerCoreTests/ShellLinkParserTests, ExplorerFileSystemTests/LinkResolverTests

- [x] DEV-182 → see VIEW-160
- [x] DEV-183 → see OPS-025

### DEV-184 · Open with the default app (P0)
- [x] Opening 3 `.txt` and 2 `.png` fixtures makes exactly one open call per app (fake workspace).
- [x] Opening 16 items asks "Are you sure you want to open 16 items?"; 15 do not ask (default `files.confirmOpeningMoreThan`).
- [x] Folders, archives and disk images open inside MacExplorer; an `.app` launches.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests, ExplorerSystemTests/ApplicationServiceTests

### DEV-185 · Open With submenu (P0)
- [x] For a `.txt` fixture the submenu starts with the default app marked "(default)" / „(Standard)“, then the other apps alphabetically, then App Store… and Other….
- [x] For a multi-selection of `.txt` and `.png` only apps able to open both are listed.
- [x] Holding ⌥ turns the item into Always Open With.
- [x] Verified by: ExplorerSystemTests/ApplicationServiceTests, ExplorerCommandsTests/FileCommandsTests

- [ ] DEV-186 → see CMD-202

### DEV-187 · Properties "Opens with" (P1)
- [x] The Opens with pop-up shows the current default; Change All… asks for confirmation and sets the type default.
- [x] Choosing another app in the pop-up changes only that file's default, not the type default.
- [x] Verified by: ExplorerDialogsUITests/PropertiesWindowTests

### DEV-188 · Default apps management (P2)
- [x] The table lists common types with their default apps and is searchable; changing a row calls `setDefaultApplication` (fake).
- [x] The URL-scheme section lists http, https, mailto, ftp, vnc and ssh with their current handlers.
- [x] Verified by: ExplorerDialogsUITests/DefaultAppsSheetTests

### DEV-189 · No associated app (P1)
- [x] Opening a `.xyz123` fixture shows "There is no application set to open the document “X”." / „Es ist kein Programm zum Öffnen des Dokuments „X“ festgelegt.“ with Choose Application…, App Store…, Cancel.
- [x] Choose Application… opens the Choose Another App sheet for that file.
- [x] Verified by: ExplorerCommandsTests/FileCommandsTests

### DEV-190 · Executables, scripts, Uninstall (P2)
- [x] An `.exe` fixture shows "Windows apps can't run on macOS." with Open With….
- [x] For an app in a fake `/Applications`, the context menu shows Uninstall “App”… instead of Move to Trash, and confirming moves it to the Trash.
- [x] An executable `.command` fixture opens in Terminal.
- [x] Verified by: ExplorerCommandsTests/ToolsCommandsTests

### DEV-191 · Accept folder open requests (P0)
- [x] An odoc event with two folders opens two tabs in the frontmost window when `general.openExternalFoldersInNewTab` = true, and a new window when false.
- [x] An odoc event with a file opens it with its default app.
- [x] Info.plist declares `public.folder`, `public.directory`, `com.apple.mount-point`, `public.volume` with role Viewer and rank Alternate.
- [x] Verified by: AppTests/AppleEventRevealE2ETests, AppTests/InfoPlistTests

### DEV-192 · Make MacExplorer the default folder handler (P0)
- [x] Make Default calls `setDefaultApplication(at:toOpen: .folder)` and sets `NSFileViewer` (fake workspace and preferences); Restore Finder reverts both.
- [x] Settings ▸ Advanced shows the current state read back from the system, also after another app changed it (app activation).
- [x] Nothing is changed at install or launch without a click (test with a fresh profile).
- [ ] Verified by: ExplorerSystemTests/DefaultFileViewerServiceTests, manual: make default, run `open ~/Documents` in Terminal, restore Finder

### DEV-193 · `NSFileViewer` and reveal requests (P0)
- [x] With MacExplorer as default, a test app calling `NSWorkspace.activateFileViewerSelecting` for two files in one folder makes MacExplorer open that folder in a new tab with both selected.
- [x] Restoring Finder removes the `NSFileViewer` key.
- [ ] Verified by: AppTests/AppleEventRevealE2ETests (filesAreRevealedAndShareOneTabPerFolder, makeObjectsVisibleReveals), ExplorerSystemTests/DefaultFileViewerServiceTests.restoreFinderRevertsBoth, manual: "Show in Finder" from Safari's downloads and from Xcode

### DEV-194 · Services menu and Quick Actions (P1)
- [x] Info.plist declares the three services; invoking "Open in MacExplorer" with a folder pasteboard opens it; with a text path opens it; "Reveal in MacExplorer" selects a file.
- [x] Service titles are localized in English and German.
- [ ] Verified by: AppTests/ServicesE2ETests, manual: Finder ▸ Quick Actions ▸ Open in MacExplorer

### DEV-195 · URL scheme, App Intents and AppleScript (P2)
- [x] `macexplorer://open?path=`, `reveal?path=` and `search?scope=&q=` perform the specified actions; a missing path shows "The folder “X” can't be found.".
- [x] OpenFolderIntent, RevealFileIntent and NewWindowIntent are listed in Shortcuts.
- [ ] Verified by: AppTests/URLSchemeE2ETests, manual: run each intent from the Shortcuts app

### DEV-196 · Launch at login, keep running, Dock reopen (P1)
- [x] Enabling "Open MacExplorer at login" registers `SMAppService.mainApp` and the status is shown; disabling unregisters; the default is off.
- [x] Closing the last window keeps the app running while `general.keepRunningWithoutWindows` = true and quits it when false.
- [x] Clicking the Dock icon with no windows opens a window at the start location.
- [ ] Verified by: AppTests/LifecycleE2ETests, manual: log out and in with the setting on

- [ ] DEV-197 → see NAV-122

### DEV-198 · Coexisting with Finder (P1)
- [ ] docs/USER_GUIDE.md contains the page "Using MacExplorer instead of Finder" with the what-moves / what-stays table.
- [ ] No code writes Finder preferences or terminates Finder (code search in CI).
- [ ] Verified by: `make lint` (forbidden-API check), manual: documentation review

### DEV-199 · Full Disk Access onboarding (P0)
- [x] The onboarding FDA step shows the explanation, Open Privacy Settings (FDA pane URL) and a check mark that turns on when the fake probe succeeds.
- [x] Skipping the step leaves the app usable; the Trash view banner appears while FDA is missing.
- [x] The step is not shown again after completion (`ui.onboarding.completedSteps`).
- [ ] Verified by: ExplorerDialogsUITests/OnboardingTests, ExplorerSystemTests/PermissionsServiceTests, manual: fresh install without FDA

### DEV-200 · TCC prompts and stable signing (P0)
- [x] Info.plist contains every usage description key of the spec with English and German values (InfoPlist.xcstrings audit).
- [x] `make install` signs with "MacExplorer Local Signing" when the identity exists (codesign -dv output check).
- [x] A denied Downloads access shows "MacExplorer doesn't have permission to access “Downloads”." with Open Privacy Settings.
- [ ] Verified by: AppTests/InfoPlistTests, manual: rebuild with the local identity and confirm Desktop access survives

### DEV-201 · Local Network privacy (P1)
- [x] A fake NetFS mount error to a `.local` host with policy denial shows the Local Network banner; the same error for a public host does not.
- [x] The same banner appears for a policy-denied RDP probe (fake NWConnection state).
- [x] Verified by: ExplorerSystemTests/NetworkMounterTests

### DEV-202 · Automation (Apple Events) permission (P2)
- [x] No Apple Event is sent at launch (event log in the hosted test is empty).
- [x] A fake −1743 result shows the Automation guidance with Open Privacy Settings in English and German.
- [x] Verified by: ExplorerSystemTests/AppleEventsClientTests, AppTests/LifecycleE2ETests

### DEV-203 · Show in Finder (P1)
- [x] With MacExplorer as default viewer, Show in Finder opens the folder with Finder's bundle (fake workspace records `com.apple.finder`), never with `activateFileViewerSelecting`.
- [x] With Automation granted, the reveal event selects the item in Finder.
- [ ] Verified by: ExplorerSystemTests/FinderBridgeTests, manual: Show in Finder on a file while MacExplorer is default

### DEV-204 · Privileged operations (P1)
- [x] There is no privileged helper (D-55): the app bundle contains no LaunchDaemon plist, helper tool or `SMAppService` registration, and no setting offers to install or uninstall a helper.
- [x] An operation that needs administrator rights runs only after the user chooses *Continue as Administrator*; the system authentication prompt (Touch ID or password) then names the reason, and declining it skips the item without changing anything.
- [x] Only the vetted operations of `PrivilegedCommand` run, each with an absolute system tool path; invalid or dangerous targets are rejected before anything runs, and names with quotes, `$`, backticks, backslashes or line breaks stay single arguments (no generic command execution).
- [ ] Verified by: ExplorerOperationsTests/PrivilegedExecutorTests, manual: as an administrator, copy a file into a root-owned test folder and approve the system authentication prompt

### DEV-205 · Preferred external apps (P2)
- [x] Settings ▸ Integrations ▸ Apps shows Terminal app, Edit with, Compare files with and Share Screen opens with the current values; changing Terminal app is used by Open in Terminal.
- [x] A configured app that is not installed falls back to the system default with the inline note.
- [x] Verified by: ExplorerStoresTests/SettingsStoreTests, ExplorerDialogsUITests/SettingsWindowTests

### DEV-206 · Disk space analysis (P2)
- [x] Analyze Disk Space in the File menu, in the context menu of a folder, a drive and a folder's background, and in the command bar while one drive is selected opens the page in the current tab and starts the analysis.
- [x] Nothing is analysed before the user asks: a page restored with the session shows [Analyze] and reads nothing.
- [x] The chart and the list show the same folders in the same colours, largest first; clicking a segment or double-clicking a row goes deeper, the centre, Up and Back lead out.
- [x] The analysis shows live progress and stops with [Cancel], and when no tab shows it any more.
- [x] The size is the allocated size; hard links count once, other volumes are not entered, cloud-only files are not downloaded, and unreadable folders are listed in the note bar.
- [x] In a narrow window or half of a split tab the chart sits above the list.
- [x] Verified by: ExplorerFileSystemTests/StorageAnalyzerTests, ExplorerModelTests/StorageCenterTests, ExplorerCommandsTests/StorageCommandsTests, ExplorerBrowserUITests/StoragePageTests, AppTests/DiskSpaceE2ETests

### DEV-207 · Largest files (P2)
- [x] Largest Files lists the largest files of the shown folder and its subfolders with their folder, without another scan.
- [x] Verified by: ExplorerFileSystemTests/StorageAnalyzerTests, ExplorerModelTests/StorageCenterTests

### DEV-208 · Find duplicates (P2)
- [x] The search starts only when the Duplicates list is opened from the page; it shows progress and can be cancelled.
- [x] Only files with identical contents form a group; files of the same size with other contents and hard links to one file do not.
- [x] Cloud-only files are not opened, and packages, hidden folders and the user's Library are not searched.
- [x] Verified by: ExplorerFileSystemTests/DuplicateFinderTests, ExplorerModelTests/StorageCenterTests

### DEV-209 · Remove duplicates safely (P2)
- [x] Every group keeps at least one file: the suggestion leaves one unmarked, and the last unmarked file of a group cannot be marked.
- [x] Move to Trash moves the marked files to the Trash, never deletes them, and Undo brings them back.
- [x] A file that changed after it was compared is not moved.
- [x] Verified by: ExplorerModelTests/StorageCenterTests, ExplorerBrowserUITests/StoragePageTests, AppTests/DiskSpaceE2ETests

### DEV-210 · Free up space after uploading (P1)
- [ ] Settings ▸ Files ▸ Cloud lists each cloud with its own choice; the default is Never, and nothing is recorded then.
- [ ] A file copied into the cloud with MacExplorer is freed after its upload, or 1 or 7 days after it was last opened; files others put there are not touched.
- [ ] What waits survives a restart, is bounded, and is looked at less and less often; nothing runs while MacExplorer copies.
- [ ] A cloud that refuses three times is asked no more; one notification says so, and Try Again resumes.
- [ ] (manual) With a real OneDrive and a real Google Drive account, one new test file is freed after its upload (docs/RELEASING.md, 7.5).
- [ ] Verified by: ExplorerCoreTests/CloudSpaceQueueTests, ExplorerStoresTests/CloudSpaceStoreTests, ExplorerModelTests/CloudSpaceCenterTests, ExplorerDialogsUITests/SettingsWindowTests.

### DEV-211 · Conditions for freeing a cloud file (P0)
- [ ] A file that is not uploaded, uploading, failed, in conflict, paused, downloading, excluded, pinned (also by a folder), open, or changed during the check stays, each for its own reason.
- [ ] A status macOS does not give means that the file stays.
- [ ] After freeing, a file that is still on this Mac counts as refused; nothing is ever deleted.
- [ ] Verified by: ExplorerSystemTests/CloudSpaceGuardTests, ExplorerSystemTests/CloudSpaceReclaimerTests.

### DEV-212 · Free Up Space in a whole cloud (P1)
- [ ] The sheet says how much is on this Mac, what can be freed, and what stays and why, before anything is freed.
- [ ] Counting downloads nothing and does not enter cloud-only folders.
- [ ] All files, or only files not opened for 30 or 90 days; Cancel stops; the summary names what stayed and a refusal.
- [ ] The command is in the context menu of a cloud root, in Tools ▸ Cloud Files, and nowhere outside clouds.
- [ ] Verified by: ExplorerDialogsUITests/FreeUpCloudSheetTests, ExplorerSystemTests/CloudSpaceReclaimerTests, ExplorerCommandsTests/CloudCommandsTests.

### DEV-213 · Cloud-only items explained, known providers (P2)
- [ ] The details pane says where a cloud-only item is and what opening it does; items on this Mac have no such line.
- [ ] Nextcloud, Proton Drive, Synology Drive and Egnyte show their name; unknown clouds show the name of their folder.
- [ ] Verified by: ExplorerChromeUITests/DetailsPaneAcceptanceTests, ExplorerSystemTests/CloudStatusServiceTests.

### Open issues

1. **DEV-186 catalog entry still uses three buttons.** The DEV-186 checks follow the CMD-202 model: [Just Once] as the default button, [Always] for the type, and the per-file default through Always Open With ▸. The DEV-186 entry in features/08-devices.md still specifies [Always for This File] and [Always for All “.ext” Files] as the default button, plus the undocumented `com.apple.LaunchServices.OpenWith` xattr. It must be aligned with CMD-202 and CMD-203, as features/07-menus.md open issue 2 requires, or become a cross-reference to CMD-202.
2. **DEV-046 Forget Password… check deferred.** The check "Forget Password… deletes the matching internet-password Keychain item after confirmation." is removed because Appendix A has no `network.forgetPassword` command (features/08-devices.md open issue 3). Restore it, together with the manual step "then Forget Password", once the command exists.
3. **DEV-161 conflicts with OPS-066.** Both specify the prompt shown when copying into a folder the user can't write, and both are verified by ExplorerDialogsUITests/ErrorDialogsTests. DEV-161 specifies "You'll need to provide administrator permission to copy to this folder." with [Continue…], [Skip] and [Cancel]. OPS-066 (check/04-ops.md) specifies "Destination Folder Access Denied" with [Continue as Administrator], [Skip] and [Cancel]. The SIP texts differ too: DEV-161 has "“X” is protected by macOS and can't be changed.", OPS-066 has "“%@” can't be modified because it's protected by macOS.". The catalogs must settle on one wording.
4. **Check-level details the catalog doesn't state.** The following details were set here to make the checks objective, and the catalog should adopt them:
   - DEV-129: `mxopen` percent-encodes every byte outside `A–Z a–z 0–9 - . _ ~`, including `/` and `&`.
   - DEV-129: `--new-window` and `--tab` override `general.openExternalFoldersInNewTab`.
   - DEV-124: a porcelain `!` (ignored) record leaves the Git status column blank, because DEV-125 defines no "Ignored" value.


## 9. Mac-specific must-haves of a Finder replacement

### MAC-G001 · Quick Look panel host and responder-chain control (P0)
- [x] With one file selected in a folder view, `file.quickLook` opens the system Quick Look panel showing that file; invoking it again closes the panel.
- [x] With two tabs showing different folders and the panel open, switching tabs makes the panel show the new tab's selection (or close when it is empty); the previous tab's selection changes no longer affect the panel.
- [x] Moving focus from the item list to the navigation pane with the panel open makes the panel show the focused navigation row's folder.
- [x] Editing the current file on disk while it is shown refreshes the panel content within 1 s; the page/zoom of a PDF is restored when returning to it in the same session.
- [x] The File menu title reads "Quick Look “report.pdf”" in English and „Übersicht von „report.pdf““ in German; with 3 items "Quick Look 3 Items" / „Übersicht von 3 Objekten“.
- [ ] Verified by: ExplorerPreviewTests/QuickLookPanelControllerTests, AppTests/QuickLookE2ETests, manual: open the panel, switch tabs and windows, deactivate and reactivate the app (panel hides and returns).

### MAC-G002 · Quick Look data source (selection, folder, collection) (P0)
- [x] Default `view.quickLook.scope = selection`: selecting 3 of 12 files opens a panel with exactly those 3 items in view order, starting at the focused item; a single selection yields exactly 1 item.
- [x] With `view.quickLook.scope = folder` and one selected file, the panel contains every visible item of the view in view order (none from collapsed groups or filtered out) and starts at the selected item.
- [x] An alias and a symbolic link preview their target; a broken alias previews the alias file itself; `previewItemTitle` equals the name displayed in the view (hidden extension stays hidden, Trash items show their original name).
- [x] Selecting only virtual items (This Mac node, a network host) and pressing Space beeps and opens nothing.
- [x] A directory refresh that inserts items while the panel is open does not change the current panel item.
- [x] Verified by: ExplorerPreviewTests/QuickLookDataSourceTests, ExplorerModelTests/QuickLookItemResolverTests, AppTests/QuickLookE2ETests.

### MAC-G003 · Keyboard and selection coupling between panel and file view (P0)
- [x] With one item previewed and the panel key, pressing ↓ in Details view selects the next row and the panel shows that file; ↑ goes back.
- [x] With 3 items previewed, → moves the panel to the next of the 3 items and the view's focus ring (not its selection) moves to that item and scrolls it into view; ↓ collapses the selection to one item and the panel shows it alone.
- [x] With the panel key, ⌘⌫ moves the current item to the Trash, ⌘O opens it, ⌘C copies it to the clipboard, and typing letters selects by type-ahead.
- [x] Clicking another item in the window behind the panel updates the panel; holding ↓ for 2 s over 50 files triggers at most one reload per run-loop turn (counted by a test hook).
- [x] Verified by: ExplorerBrowserUITests/QuickLookKeyForwardingTests, AppTests/QuickLookE2ETests.

### MAC-G004 · Zoom transition from and to the item (P1)
- [x] For a visible item, `previewPanel(_:sourceFrameOnScreenFor:)` returns the icon's screen rectangle in Details, List, icon, Tiles and Content layouts (within 1 pt of the image view's frame).
- [x] It returns `.zero` when the item is scrolled out of view, is inside a collapsed group, belongs to another tab, or Reduce Motion is on.
- [x] `transitionImageFor` returns the cached thumbnail or icon and a content rect equal to the alpha bounding box (icons) or drawn image rect (thumbnails).
- [ ] Verified by: ExplorerBrowserUITests/QuickLookKeyForwardingTests (theZoomStartsAtTheIconInEveryLayout, itemsInCollapsedGroupsOrScrolledAwayFade, theTransitionRectIsTheIconsAlphaBoundingBox, transitionImagesComeWithTheirContentRect), ExplorerBrowserUITests/QuickLookSurfacesTests.anItemOfABackgroundTabZoomsFromNowhere, ExplorerPreviewTests/QuickLookPanelControllerTests.reduceMotionFadesInsteadOfZooming, manual: open and close Quick Look with and without Reduce Motion.

### MAC-G005 · Opening, closing and toggling keys (P0)
- [x] Windows preset: Space toggles Quick Look, ⌘Y performs Redo, ⌥Space toggles the focused item's selection, ⌥⌘Y starts the slide show; Finder preset: Space and ⌘Y toggle Quick Look, ⌥Space opens Quick Look in full screen, ⇧Space toggles the focused item.
- [x] `keyboard.commandYAction = quickLook` makes ⌘Y toggle Quick Look in the Windows preset; `redo` makes it Redo in the Finder preset.
- [x] With the panel key, ⎋, Space and ⌘W close the panel and the tab stays open.
- [x] Space in a rename, address or search field types a space and never opens Quick Look.
- [x] While the File menu is open, Quick Look shows "Space" as its key and holding ⌥ shows "Quick Look in Full Screen" / „Übersicht im Vollbildmodus“; ⌥⌘Y on a selection without images opens full-screen Quick Look.
- [x] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerCoreTests/KeyBindingPresetTests, AppTests/MainMenuE2ETests, ExplorerCommandsTests/ImageCommandsTests, ExplorerBrowserUITests/KeyInputRoutingTests, ExplorerCommandsTests/MediaCommandsTests, ExplorerPreviewTests/QuickLookPanelControllerTests (commandWClosesThePanelButNoOtherKeyChord, commandWInThePanelNeverReachesTheMenusCloseTab), AppTests/QuickLookE2ETests.

### MAC-G006 · Full screen, index sheet and slideshow (P1)
- [x] `file.quickLookFullScreen` with a closed panel opens the panel directly in full screen; with an open panel it switches to full screen; ⎋ leaves full screen and closes the panel.
- [x] With 2 or more items the panel shows the Index Sheet button and the previous/next control; MacExplorer adds no own controls to the panel.
- [x] The help page on Quick Look documents ⌘↩ (index sheet) in English and German.
- [ ] Verified by: ExplorerPreviewTests/QuickLookPanelControllerTests, manual: open 5 images in full screen, press ⌘↩ and Play.

### MAC-G007 · Panel lifecycle (P0)
- [x] Selection model: deselecting all items (click on empty space) closes the panel; in the folder model the panel stays open.
- [x] Switching to a tab with an empty selection closes the panel; closing the controlling tab closes the panel.
- [x] Renaming the current item keeps the panel on it with the new title; deleting the only previewed item closes the panel.
- [x] Ejecting the volume of the current item closes the panel before the unmount completes (the eject is not blocked by Quick Look).
- [x] Navigating the controlling tab to another folder closes the panel; none of these cases shows an alert.
- [x] Verified by: ExplorerPreviewTests/QuickLookPanelControllerTests, AppTests/QuickLookE2ETests (disk image created by the test for the eject case).

### MAC-G008 · Quick Look from every surface (P0)
- [x] Space opens Quick Look for a selected item in each of: all eight layouts, search results, Home (Quick access, Favorites, Recent), Gallery, This Mac (volume), a mounted network share, the Trash, an archive entry and a navigation-pane folder row.
- [x] A Trash item's panel title is its original name; an archive entry is extracted under `…/MacExplorer/QuickLook/<session-uuid>/<archive-hash>/` with mode 0444 and the archive's quarantine attribute, and the folder is gone after the panel closes.
- [x] Space on virtual navigation nodes (Home, Gallery, This Mac, Network, Tags, Trash root) and on an unmounted network host beeps.
- [x] With `view.quickLook.downloadCloudFiles` off, Quick Look on a dataless iCloud file shows its thumbnail and the file stays not downloaded (`ubiquitousItemDownloadingStatus` unchanged).
- [x] Temporary preview folders older than 24 hours are removed at launch.
- [ ] Verified by: ExplorerModelTests/QuickLookItemResolverTests, AppTests/QuickLookE2ETests, manual: Quick Look a dataless iCloud Drive file with the setting on and off.

### MAC-G009 · Panel tools available to third-party hosts (P1)
- [x] The context menu and the command bar of an image offer Rotate Left and Rotate Right, which rotate the file (the panel itself has no rotate button).
- [x] Quick Actions ▸ lists Markup for a PDF or image when the system Markup extension is available; otherwise Open With ▸ Preview is present.
- [x] Open With ▸ QuickTime Player is offered for audio and video files; Remove Background is offered for images when available.
- [x] The Quick Look help page states in English and German that Markup, Rotate and Trim inside Quick Look are Finder-only.
- [ ] Verified by: ExplorerCommandsTests/ImageCommandsTests, manual: compare the panel's buttons and the context menu of a PNG.

### MAC-G010 · Quick Look and downloaded (quarantined) web files (P1)
- [x] With `view.preview.blockDownloadedWebFiles` on, Quick Look on a quarantined `.html` file shows the placeholder with "Preview blocked for a downloaded web file" (German „Vorschau für eine geladene Webdatei blockiert“) and the real file name as title.
- [x] The same applies to quarantined `.webarchive`, `.svg`, `.mht` and `.mhtml` files; a quarantined PDF or JPEG previews normally; a non-quarantined HTML file previews normally.
- [x] After "Preview Anyway" in the preview pane, the panel shows the real content for that file until the app quits.
- [x] With the setting off, no placeholder is used.
- [x] Verified by: ExplorerModelTests/QuickLookItemResolverTests, AppTests/QuickLookE2ETests (fixture files with a `com.apple.quarantine` attribute).

### MAC-G011 · Coexistence with the preview pane (P1)
- [x] The preview pane and the Quick Look panel can be open at the same time; moving the selection updates both.
- [x] Opening the panel on a video that plays in the preview pane pauses the pane's player; closing the panel does not resume it.
- [x] Double-clicking in the preview pane opens the file in its default app and does not open the panel.
- [x] Verified by: ExplorerPreviewTests/PreviewPaneViewControllerTests, AppTests/QuickLookE2ETests.

- [ ] MAC-G012 → see A11Y-G017

### MAC-G020 · Tags section in the navigation pane (P1)
- [x] The navigation pane shows a "Tags" / „Tags“ group after Network and Libraries and before Trash; turning `navigation.pane.showTags` off (or `nav.showTags`) hides it.
- [x] The group lists the tags with "Show in navigation pane" in registry order, then up to 5 recent tags applied through MacExplorer (only while `navigation.pane.showRecentTags` is on), then "All Tags…" / „Alle Tags …“.
- [x] Each row shows a filled circle in the tag's colour (outline for colourless tags); clicking opens the tag view in the same tab, ⌘-click in a new tab, ⌥-click in a new window.
- [x] "All Tags…" shows every tag with Name, Colour and Items columns; double-clicking a tag opens its view.
- [x] The tag row context menu contains exactly Open, Open in New Tab, Open in New Window, Rename Tag…, Tag Color ▸, Delete Tag…, Remove from Navigation Pane and Save Search…, localized in German.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTagsTests, ExplorerCoreTests/FolderTemplatesTests, ExplorerCoreTests/PropertyCatalogTests, ExplorerModelTests/TagLocationProviderTests.

### MAC-G021 · Dropping items on a tag (P1)
- [x] Dropping 3 files on the "Red" tag row adds "Red" to each file; the files stay in their folder; a file that already had "Red" keeps a single "Red".
- [x] During the drag the cursor shows the generic badge (no "+"); a file promise drag (from an archive) does not highlight the row.
- [x] Edit ▸ Undo restores each file's previous tag list in one step.
- [x] Dropping a file on a read-only volume shows one error listing that file after the job; the other files are tagged.
- [x] Dropping on a tag item in All Tags and on a Home tag chip behaves the same.
- [x] Verified by: ExplorerChromeUITests/NavigationPaneTagsTests, ExplorerOperationsTests/PropertyWriterTagTests, ExplorerBrowserUITests/TagItemDropTests, ExplorerBrowserUITests/HomeTagsSectionTests.

### MAC-G022 · Tag registry and seeding from Finder (P1)
- [x] On first launch with a fixture Finder preference `FavoriteTagNames = ["", "Rot", "Projekt X"]`, the registry's favourite slots 1 and 2 are "Rot" and "Projekt X".
- [x] A tag found on a fixture file as `"Projekt X\n4"` gets colour index 4 (blue); a tag without items gets the colour the system resolves for its name via `labelNumberKey`.
- [x] A relaunch merges new tags additively and never removes a registry entry the user created.
- [x] Tag names are never taken from `NSWorkspace.fileLabels` (a test with an English process and German tags keeps the German names).
- [x] `tags.json` carries a `version` field and is written to the injected base directory only.
- [x] Verified by: ExplorerStoresTests/TagRegistryStoreTests, ExplorerStoresTests/FinderPreferencesReaderTests.

### MAC-G023 · Tag management (Settings › Navigation › Tags) (P1)
- [x] Settings › Navigation › Tags lists every registry tag with colour pop-up, editable name, "Show in navigation pane" check box and item count; the Favorite Tags strip has 7 slots that accept drag, reorder and drag-out.
- [x] Renaming "Rot" to "Rot 2" rewrites every indexed tagged item, keeping colour and position; an item that already had "Rot 2" ends with one "Rot 2"; renaming "rot" to "Rot" (case only) works.
- [x] Changing a tag's colour updates the colour suffix on every tagged item and in the registry.
- [x] Deleting a tag asks "Delete the tag “Red”?" with "The tag will be removed from 12 items." (German „Tag „Rot“ löschen?“, „Das Tag wird von 12 Objekten entfernt.“), Delete Tag is destructive, and after confirming no indexed item carries the tag.
- [x] Rename, recolour and delete run with progress and Cancel; Undo reverts a rename in one step; items on a non-indexed volume are reported with the "Also Scan a Folder…" option.
- [x] Verified by: ExplorerDialogsUITests/TagSettingsViewModelTests, ExplorerOperationsTests/PropertyWriterTagTests, ExplorerCommandsTests/TagCommandsTests.

### MAC-G024 · Favorite tags from the menu (P1)
- [x] File ▸ Tags shows a colour row of the favourite tags titled with their names (empty slots hidden), followed by Tags… and Remove All Tags.
- [x] With 2 of 3 selected items tagged "Red", choosing Red adds it to the third; choosing Red again removes it from all three; each is one undo step.
- [x] Neither preset binds ⌃1…⌃7 or ⌃0 (catalog test); binding ⌃1 in Settings › Keyboard shows the "May be reserved by macOS" badge and, with Mission Control's Switch to Desktop 1 enabled in a fixture, the Mission Control note in English and German.
- [x] The tag commands are disabled while a rename field is being edited.
- [x] The circles of the Tags row have the colours of the favourite tags, in the menu bar and in every context menu.
- [x] Verified by: ExplorerCommandsTests/TagCommandsTests, ExplorerCoreTests/CommandCatalogTests.

### MAC-G025 · Tags in the Home view (P2)
- [x] With at least one tagged item on the Mac, Home shows a "Tags" section between Quick access and Favorites with a chip per favourite tag (dot, name, count); with no tagged item the section is absent.
- [x] Clicking a chip opens that tag's view; dropping a file on a chip tags it.
- [x] View ▸ Customize Home… can hide the section; Favorites and Recent show tag dots and offer a Tags column.
- [x] Verified by: ExplorerBrowserUITests/HomeTagsSectionTests.

### MAC-G026 · Tags in Properties for multiple items (P2)
- [x] Properties for 7 items where 3 carry "Work" shows "Work" as a dashed mixed token with the tooltip "On 3 of 7 items" (German „Bei 3 von 7 Objekten“).
- [x] Choosing "Add to All Items" on the mixed token and OK tags all 7 items; deleting a normal token and OK removes it from all.
- [x] Nothing is written before OK or Apply; Cancel leaves all items unchanged; the applied change is one undo step; a locked item is listed as failed.
- [x] Verified by: ExplorerDialogsUITests/PropertiesTagsFieldTests, ExplorerDialogsUITests/PropertiesMultiItemTagsTests, ExplorerDialogsUITests/PropertiesAccessibilityTests, ExplorerOperationsTests/PropertyWriterTagTests.

### MAC-G030 · Import of Finder sidebar Favorites into Quick access (P1)
- [x] Onboarding shows "Bring your Finder favorites?" / „Finder-Favoriten übernehmen?“ with Finder's Favorites in Finder order and Finder's localized names, all checked.
- [x] Import pins the checked folders; a folder already pinned is not duplicated; an item on an unmounted volume is pinned as unavailable; AirDrop, `x-finder:` and `com-apple-sfl:` entries are not pinned.
- [x] Running `nav.importFinderFavorites` a second time adds nothing new (merge without duplicates).
- [x] When the API symbols are unavailable (reader injected as failing) or time out after 2 s, the onboarding step is skipped without an error dialog and a log entry is written.
- [x] The app builds without deprecation warnings (symbols resolved at runtime).
- [ ] Verified by: ExplorerSystemTests/FinderSidebarReaderTests, AppTests/OnboardingE2ETests, manual: import on a Mac with a customised Finder sidebar.

### MAC-G031 · Import of Connect to Server favorites and recent servers (P2)
- [x] The import checklist shows "Server favorites (n)" and "Recent servers (n)" only when n > 0.
- [x] Imported `smb`, `nfs`, `ftp` and `https` entries appear in Connect to Server favourites/recents without duplicates; `afp` entries are skipped.
- [x] No password or Keychain item is created or read during the import.
- [ ] Verified by: ExplorerSystemTests/FinderSidebarReaderTests (fixture snapshots), manual: import after adding two servers to Finder's Connect to Server favourites.

### MAC-G032 · Pins and Finder's sidebar (no automatic mirroring) (P2)
- [x] With default settings, pinning a folder does not change Finder's sidebar (snapshot before and after is equal).
- [x] The first pin shows the one-time tip in English/German with [Show in Finder] and [OK]; after "Don't show again" it never reappears.
- [x] Turning on `integrations.finder.addPinsToFinderSidebar` runs the self-test; on a failing test (injected) the setting turns off and shows "Finder's sidebar can't be changed on this Mac."
- [ ] Verified by: ExplorerSystemTests/FinderSidebarWriterTests, manual: enable the experimental setting in a test user account and pin a folder.

### MAC-G040 · "Show warning before removing from iCloud Drive" setting (P1)
- [x] `files.iCloud.warnBeforeRemoving` defaults to true and appears in Settings › Files › Delete and Trash as "Show warning before removing from iCloud Drive" / „Warnung vor dem Entfernen aus iCloud Drive anzeigen“.
- [x] With a fixture `FXEnableRemoveFromICloudDriveWarning = false` at first launch, the setting starts false; Finder's preference is never written.
- [x] Confirming an iCloud move-out or trash alert with "Don't ask again" checked sets the setting to false; shared-item and permanent-delete alerts have no such check box.
- [x] Verified by: ExplorerStoresTests/SettingsStoreTests, ExplorerStoresTests/FinderPreferencesReaderTests, ExplorerDialogsUITests/ConfirmationDialogsTests, ExplorerDialogsUITests/QuestionDialogTests, ExplorerOperationsTests/CloudRemovalCheckTests.

### MAC-G041 · Warning when moving items out of iCloud Drive (P0)
- [x] Cutting a file in iCloud Drive and pasting it into a local folder shows the sheet `Move “a.txt” out of iCloud Drive?` with [Move] and [Cancel] before any file changes; with 3 files the title reads "Move 3 items out of iCloud Drive?" / „3 Objekte aus iCloud Drive bewegen?“.
- [x] Drag-move and Move to… show the same sheet; copying out of iCloud Drive and moving within iCloud Drive show none.
- [x] Cancel leaves every source in place; Move completes the move; undoing it moves the files back without a warning.
- [x] A source kept downloaded adds "It will no longer be kept downloaded." / „Es wird nicht mehr als Download behalten.“
- [x] With the setting off, no sheet appears; exactly one sheet appears per operation regardless of item count.
- [ ] Verified by: ExplorerOperationsTests/CloudRemovalCheckTests (fake ubiquity provider), ExplorerOperationsTests/CloudOperationTests, ExplorerOperationsTests/DeletePlannerTests, manual: move a file out of iCloud Drive on a signed-in Mac.

### MAC-G042 · Warning when deleting items in iCloud Drive (P0)
- [x] Moving an iCloud Drive file to the Trash with the setting on shows `Delete “a.txt” from iCloud Drive?` with the 30-days text and a destructive [Delete]; Cancel leaves the file in place.
- [x] Delete Permanently of an iCloud file asks with "It will be deleted immediately from iCloud Drive and all your devices. You can't undo this action." even with the setting off, and has no "Don't ask again".
- [x] With `files.confirmTrash` on, trashing an iCloud file shows only the iCloud alert (one dialog, not two).
- [x] German texts match the specification (`„a.txt“ aus iCloud Drive löschen?`).
- [x] Verified by: ExplorerOperationsTests/CloudRemovalCheckTests, ExplorerOperationsTests/DeletePlannerTests.

### MAC-G043 · Shared iCloud items: move and delete warnings (P1)
- [x] As owner, trashing a shared folder shows "Delete Shared Folder?" with the "lose access" text; as participant, the "join again with the invitation link" text.
- [x] Moving a shared item out of iCloud Drive shows "Move Shared Item?" with [Move Anyway] / [Trotzdem bewegen]; moving it into another shared folder names that folder.
- [x] Moving out a folder that contains a shared item adds "It contains shared items. They are affected too."
- [x] These alerts appear with `files.iCloud.warnBeforeRemoving` off, have no suppression check box, and list at most 5 names plus "and n more".
- [ ] Verified by: ExplorerOperationsTests/CloudRemovalCheckTests (fake share metadata), manual: share a folder from iCloud Drive and delete it as owner.

### MAC-G044 · Desktop & Documents in iCloud: same protection (P1)
- [x] With `~/Documents` reported as ubiquitous (fake), moving a file from Documents to an external volume shows the MAC-G041 sheet.
- [x] Trashing a folder named "Desktop - Studio Mac" at the iCloud Drive root adds the "Another Mac that stores its Desktop and Documents…" sentence (English and German).
- [x] With Desktop/Documents not synced, moving files out of Documents shows no sheet.
- [x] Verified by: ExplorerOperationsTests/CloudRemovalCheckTests.

### MAC-G045 · Declared warnings of other File Provider domains (P2)
- [x] A fixture rule "MoveOut → confirm" (Google Drive style) shows the provider's title, text and buttons for a move out of that domain; Cancel aborts the move.
- [x] A fixture rule without recovery options blocks the action with a single OK.
- [x] A rule that references `userInfo` is skipped (no alert, operation proceeds).
- [x] Items under `~/Library/CloudStorage/<Provider>-<account>/` map to the matching provider extension.
- [ ] Verified by: ExplorerSystemTests/FileProviderRuleEvaluatorTests, manual: move a Google Drive file out on a Mac with Google Drive installed.

### MAC-G050 · Subscribing to other apps' file progress in visible folders (P1)
- [x] A helper process that publishes a `Progress` for a file in the tab's folder is reported to the model within 1 s, including progress published before the folder was opened.
- [x] Progress published by MacExplorer's own copy job is not reported.
- [x] No more than 64 subscriptions exist at once; navigating away from a folder removes its subscription.
- [x] Cancelling from MacExplorer runs the publisher's cancellation handler.
- [x] Verified by: ExplorerFileSystemTests/ForeignProgressMonitorTests (helper publisher process).

### MAC-G051 · Presenting other apps' progress (P1)
- [x] In icon layouts a file with foreign progress shows a progress bar on the icon and, when cancellable, an (x) button that cancels the publisher.
- [x] In Details the Status column shows the percentage and the publisher's description, or an indeterminate bar; the name is dimmed.
- [x] The preview pane reads "Being downloaded by another app (45%)" / „Wird von einer anderen App geladen (45 %)“; Pause/Resume appears only for pausable progress.
- [x] Renaming the file removes the overlay; VoiceOver reads "<name>, downloading, 45 percent" (German equivalent).
- [ ] Verified by: ExplorerBrowserUITests/ForeignProgressOverlayTests, ExplorerPreviewTests/PreviewForeignProgressTests, manual: download a large file with Chrome into an open folder.

### MAC-G052 · Partial download files without published progress (P2)
- [ ] `.crdownload`, `.part`, `.partial` files and Safari `.download` bundles without live progress show the "Partial download" badge and Status "Incomplete download" / „Download unvollständig“.
- [ ] A Safari `.download` bundle with a fixture `Info.plist` shows the bytes-so-far and total in the Status text.
- [ ] Opening a Safari `.download` bundle hands it to Safari; Show Package Contents lists its contents.
- [ ] Verified by: ExplorerFileSystemTests/PartialDownloadDetectorTests.

- [x] MAC-G053 → see OPS-G016

### MAC-G060 · Finder-compatible AppleScript dictionary subset (P1)
- [x] `tell application id "de.macexplorer.MacExplorer" to get POSIX path of (target of front window as alias)` returns the front tab's folder path.
- [x] `get selection` returns the selected items as file references; `set selection to {POSIX file "/tmp/x"}` selects that item in the front window.
- [x] `insertion location` returns the front window's folder, or the Desktop with no window open; `reveal POSIX file "/tmp/x"` reveals the item; `set target of front window to POSIX file "/Users"` navigates; `make new Finder window to POSIX file "/Applications"` opens a window there.
- [x] `selection as alias list` returns a list (or the documented per-item fallback works); `current view of front window` returns the layout.
- [ ] Verified by: AppTests/AppleScriptE2ETests (in-process `NSAppleScript`), manual: run the same snippets with `osascript` from Terminal after granting Automation consent.

### MAC-G061 · Pointing launchers and automation tools at MacExplorer (P2)
- [x] ⌘C on 2 files puts two `public.file-url` items and an `NSFilenamesPboardType` list on the general pasteboard.
- [x] The App Intents "Get Selected Items" and "Get Current Folder" return the selection and the folder in the Shortcuts app.
- [x] `docs/integrations/` contains the Alfred workflow, the Raycast Script Command, the Keyboard Maestro macro and the Terminal example, and the help page lists them with copyable snippets.
- [ ] Verified by: ExplorerModelTests/FileClipboardTests, AppTests/AppIntentsE2ETests, manual: run the Raycast script against a running MacExplorer.

### MAC-G062 · Reveal requests and what stays with Finder (P1)
- [x] An `odoc` event with two files from the same folder opens one new tab on that folder with both files selected; files from two folders open two tabs.
- [x] An `odoc` event with a folder opens that folder; a mixed list opens folders and reveals files.
- [x] `rapp` with `aapd = false` opens a new window at the start location; `rapp` without it and with windows open only activates the app.
- [x] The help table "What opens in MacExplorer and what stays in Finder" lists every surface named in the specification, in English and German.
- [ ] Verified by: AppTests/AppleEventRevealE2ETests (events built with `NSAppleEventDescriptor` and dispatched to the handler), manual: with MacExplorer as the file viewer, use "Show in Finder" in Safari's Downloads.

### MAC-G070 · Update mechanism (self-updater) (P1)
- [x] No update request before consent: `advanced.checkForUpdates` is off by default, the launch question is asked once with a window and sets it, and the question itself contacts nothing.
- [x] Automatic checks run daily while allowed, stay silent when up to date or failing, honour Remind Me Later (+24 h) and Skip This Version; Check for Updates… also offers a skipped version and reports "up to date" and failures.
- [x] The offer shows the versions, how the update installs (disk image or Homebrew) and the release notes without the installation notes; ⎋ means Remind Me Later.
- [x] The disk image is only staged when its SHA-256 matches the `.sha256` asset and its app has the bundle identifier, the release's version and the running copy's designated requirement; otherwise nothing is staged and the disk image is ejected.
- [x] The helper replaces the app only after MacExplorer quit, restores the previous copy on failure and opens the app; a Homebrew installation runs `brew update` and `brew upgrade --cask macexplorer` instead.
- [x] A failed installation keeps the app running and offers the release page; a folder MacExplorer may not write to is reported.
- [x] Builds without a signing certificate hide Check for Updates… and never check; snapshots and hosted tests never get the updater.
- [ ] Manual: update a disk-image installation and a Homebrew installation of the previous release from the alert.
- [ ] Verified by: ExplorerSystemTests/UpdateServiceTests, ExplorerCommandsTests/UpdateCommandsTests, manual: update an installed release from the alert.

### MAC-G071 · Crash reporting (MetricKit and local crash logs) (P1)
- [x] After a forced crash of a test build, the next launch shows "MacExplorer quit unexpectedly last time." / „MacExplorer wurde beim letzten Mal unerwartet beendet.“ as a non-modal info bar with [Create Report…] and [Don't Show Again].
- [x] After a normal quit, no banner appears; after "Don't Show Again" it never appears again.
- [x] Delivered MetricKit payloads are stored as JSON in `~/Library/Logs/MacExplorer/Diagnostics/` (at most 20 files).
- [x] Info.plist contains `NSApplicationCrashOnExceptions = YES`; nothing is sent over the network.
- [ ] Verified by: AppTests/DiagnosticsE2ETests (injected marker and fake `.ips` file), manual: crash a debug build with `kill -SEGV` and relaunch.

### MAC-G072 · "Collect Diagnostics…" bundle and logging policy (P1)
- [x] Help ▸ Collect Diagnostics… opens the sheet with check boxes and a summary; [Create] writes "MacExplorer Diagnostics <date>.zip" (German „MacExplorer-Diagnosedaten <Datum>.zip“) to the Desktop and reveals it.
- [x] The ZIP contains version/build, macOS version, hardware model, redacted settings without any path or server name, at most 5 `.ips` files, MetricKit JSON and a log file.
- [x] With "Include file and folder names" off, a grep of the ZIP for the test user's home path finds nothing.
- [x] Log lines come from subsystem `de.macexplorer` with the §4.7 categories only; a non-admin run includes only the current-process log.
- [ ] Verified by: AppTests/DiagnosticsE2ETests, manual: create a bundle as a standard (non-admin) user.

### MAC-G073 · Settings schema versioning and migration (P0)
- [x] A fixture document per historical schema version migrates to the expected current document; running the migration twice gives the same result.
- [x] Before migrating, a backup `settings-v<n>-<timestamp>.json` exists in `Backups/`; only the last 3 are kept.
- [x] A document with a newer `schemaVersion` is read best-effort, never rewritten with a lower version, keeps unknown keys, and shows the notice "Some settings were saved by a newer version…" / „Einige Einstellungen wurden von einer neueren Version …“ without a modal alert.
- [x] A corrupt document is moved to `Backups/settings-corrupt-<date>.json` and the app starts with defaults.
- [x] An invalid value (out of range) falls back to its default for the session and stays stored.
- [x] Verified by: ExplorerStoresTests/SettingsMigrationTests, ExplorerStoresTests/SettingsStoreTests.

### MAC-G074 · Reset All Settings (P1)
- [x] Settings › Advanced › Maintenance [Reset All Settings…] shows the check-box sheet with the two top rows checked and the others unchecked; Cancel changes nothing.
- [x] Confirming with the defaults removes `settings.v1`, `KeyBindings.json`, the command bar layout and `view-settings.json`, keeps pins, tags and custom actions, writes a backup first and relaunches the app.
- [x] `--reset-settings` performs the default reset without UI.
- [x] Holding ⌥ at launch shows "Start with default settings?" with [Start Normally] and [Reset…] (German „Mit Standardeinstellungen starten?“).
- [x] Verified by: ExplorerStoresTests/SettingsStoreTests, AppTests/ResetSettingsE2ETests.

### MAC-G075 · Export and import of settings (P1)
- [x] Export writes a `.mexsettings` JSON file with `schemaVersion`, `appVersion`, `exportedAt` and only the checked sections; it contains no password, no `ui.*` key and no window frame.
- [x] Import shows a preview with section counts and Merge/Replace; Replace of the settings section yields exactly the exported values; an older-schema file is migrated first.
- [x] Imported pins resolve by bookmark, then path; an unresolvable pin is listed and imported as unavailable.
- [x] Imported custom actions are disabled until each command is approved in the review list.
- [x] Verified by: ExplorerStoresTests/SettingsTransferTests, AppTests/InfoPlistTests, ExplorerDialogsUITests/SettingsMaintenanceTests.

### MAC-G076 · Uninstall flow (P0)
- [x] `MacExplorer --reset-integration` (headless, no window) restores Finder as the `public.folder` handler, removes a global `NSFileViewer` that names MacExplorer, unregisters the login item and the helper, and unregisters the bundle from LaunchServices.
- [x] `make uninstall` runs the headless reset before deleting the bundle; `make uninstall PURGE=1` also removes every data location listed in the specification.
- [x] The in-app flow shows a confirmation listing each step; after confirming, the summary reports every step's result, a failing step does not stop the others, and the app ends in the Trash.
- [x] After uninstalling, `NSWorkspace.shared.urlForApplication(toOpen: .folder)` returns Finder and "Show in Finder" in another app reveals in Finder.
- [ ] Verified by: ExplorerSystemTests/IntegrationResetTests (injected preference domain and fake LaunchServices), manual: install, make default, uninstall in a test user account.

### MAC-G077 · Launch-time integration health check (P1)
- [x] Launched from a mounted DMG, the app shows the "Move to Applications" info bar and [Make Default] is disabled; no system default changes.
- [x] With a fixture handler path of another copy, the info bar asks "Another copy of MacExplorer at … is set as the default file manager. Use this copy?" (German text present); no modal alert appears at launch.
- [x] After `defaults delete -g NSFileViewer`, the next launch shows the default-file-manager setting as off without any prompt.
- [x] The first launch of a new build number calls `NSUpdateDynamicServices()` (observed through a test hook).
- [ ] Verified by: ExplorerSystemTests/DefaultFileViewerServiceTests, AppTests/IntegrationHealthE2ETests, manual: open the app from the DMG.

### MAC-G080 · `InfoPlist.xcstrings` (P0)
- [x] Launched with `-AppleLanguages (de)`, `Bundle.main.localizedInfoDictionary` contains German values for every usage key listed in the specification, each different from its English value.
- [x] `CFBundleDisplayName` is "MacExplorer" in both languages; `CFBundleAllowMixedLocalizations` is absent from Info.plist; `NSBonjourServices` is not localized.
- [x] The first Desktop access prompt shows the German usage text on a German system.
- [ ] Verified by: AppTests/LocalizationE2ETests, manual: reset TCC for the app and trigger the Desktop prompt in German.

### MAC-G081 · Services menu titles (P1)
- [x] The built bundle contains `en.lproj` and `de.lproj` `ServicesMenu.strings` with the three service titles.
- [x] On a German system, the Services menu for a selected folder in another app shows „In MacExplorer öffnen“, „Neuer MacExplorer-Tab hier“ and „In MacExplorer zeigen“; each works (opens, opens a tab, reveals).
- [ ] Verified by: AppTests/ServicesE2ETests, manual: after `pbs -update`, use the services from Finder's context menu in English and German.

### MAC-G082 · App Intents and App Shortcuts phrases (P1)
- [x] Every intent title, description and parameter title has an English and a German value (catalog check); every App Shortcut phrase contains the application name.
- [x] With MacExplorer set to German, the Shortcuts app lists the MacExplorer actions with German names.
- [ ] Verified by: ExplorerCoreTests/LocalizationAuditTests, manual: open the Shortcuts app in German and add a MacExplorer action; say a German phrase to Siri.

- [x] MAC-G083 → see A11Y-G019

### MAC-G084 · Help in both languages (P1)
- [x] ⌘? opens the help window in English on an English system and in German on a German system; a French system shows English.
- [x] Typing a help topic title in the Help menu search field lists the topic, and choosing it opens that page.
- [x] The "?" button on a Settings pane and on a Properties tab opens the matching help anchor.
- [ ] Verified by: AppTests/HelpE2ETests, manual: search "Quick Look" and „Übersicht“ in the Help menu.

### MAC-G085 · DMG window text (P1)
- [ ] The mounted DMG window shows the background with "Drag MacExplorer to Applications" and „MacExplorer in den Ordner „Programme“ ziehen“ and the arrow to the Applications alias.
- [ ] The DMG has no licence agreement and passes `hdiutil verify`.
- [ ] Verified by: manual: `make dmg`, mount the image and inspect the window in Finder at 1× and 2× resolution (docs/RELEASING.md).

### MAC-G086 · Language selection (P0)
- [x] `-AppleLanguages (fr-FR)` → English UI; `(fr-FR, de-DE)` → German UI; `(it-IT)` → English; `(de-DE)` with region US → German.
- [x] `defaults write de.macexplorer.MacExplorer AppleLanguages -array de` → German UI after relaunch.
- [x] Settings › General › Language shows the current language with "(follows macOS)" and the button opens Language & Region; there is no language picker in the app.
- [x] Verified by: AppTests/LocalizationE2ETests.

### MAC-G087 · Locale formats for dates, numbers and sizes (P0)
- [x] With fixed locales, 1,573,376 bytes format as "1.50 MB" (`en_US`), "1,50 MB" (`de_DE`) and "1,50 MB" (`en_DE`); dates follow D-22 ("9/25/2026 2:03 PM", "25.09.2026 14:03").
- [x] Changing the region in System Settings (simulated `currentLocaleDidChangeNotification`) re-renders visible dates and sizes without relaunch.
- [x] No source file in UI packages contains a hard-coded date pattern or decimal separator (lint).
- [x] Verified by: ExplorerCoreTests/SizeFormatterTests, ExplorerCoreTests/DateFormatterStyleTests, AppTests/LocalizationE2ETests.

### MAC-G088 · Localization test suite (P0)
- [ ] The test plan configurations "English", "German", "German double length", "Pseudo accented" and "Fallback French" exist and pass in `make test`.
- [ ] In German with `-NSShowNonLocalizedStrings YES`, the accessibility tree of every main window state contains no all-caps key.
- [ ] In German with `-NSDoubleLocalizedStrings YES`, no button or menu title is clipped (test hook) and the command bar overflows into "…".
- [ ] `make l10n-check` fails on a missing German value, mismatched format specifiers or a stale key in any catalog, including `InfoPlist`, `ServicesMenu` and `AppShortcuts`.
- [ ] Verified by: ExplorerCoreTests/LocalizationAuditTests, AppTests/LocalizationE2ETests.

### MAC-G090 · "Folder Actions Setup…" (P2)
- [x] The folder context menu's More Options ▸ and the File menu contain "Folder Actions Setup…" / „Ordneraktionen konfigurieren …“; choosing it opens Folder Actions Setup for that folder.
- [x] On the folder background it targets the current folder.
- [x] With the Setup app absent (injected path), the item is hidden.
- [ ] Verified by: ExplorerCommandsTests/ToolsCommandsTests, manual: attach a folder action to a test folder via the command.

### MAC-G091 · Terminal's "New Terminal (Tab) at Folder" services (P2)
- [x] Holding ⌥ in the File menu turns Open in Terminal into "Open in Terminal (New Tab)" / „Im Terminal öffnen (neuer Tab)“, which opens a new Terminal tab at the folder.
- [x] When the service call fails (injected), a new Terminal window opens at the folder instead.
- [x] With Terminal's services enabled in System Settings, they appear in the folder context menu's Services section; with them disabled, they do not.
- [ ] Verified by: ExplorerSystemTests/TerminalLauncherTests, manual: toggle the Terminal services in System Settings and open the context menu.

### MAC-G092 · AppKit Services section in context menus (P1)
- [x] File views and the navigation outline return themselves from `validRequestor(forSendType:returnType:)` for file URLs, `NSFilenamesPboardType` and strings with no return type, and `writeSelection(to:types:)` writes the selected URLs (background: the current folder).
- [x] With a test service installed, the item and background context menus list it, and invoking it receives the expected paths.
- [x] The services appear in the [EXTENSIONS] position (or, if AppKit prevents relocation, at the end of the menu as documented).
- [x] Hiding the Mac additions group in Settings › Files › Context menus removes the Services entries.
- [x] Verified by: ExplorerBrowserUITests/ContextMenuControllerTests.theViewsAreServicesRequestorsForTheSelectionOrTheFolder, ExplorerBrowserUITests/ContextMenuFactsTests.itemAndBackgroundMenusGetTheSystemServicesOnlyWithTheMacAdditions, ExplorerChromeUITests/NavigationPaneAcceptanceTests.folderRowsAreServicesRequestorsAndTheMacAdditionsSwitchGovernsAppKitsServices, ExplorerDesignTests/ContextMenuSystemContentTests.theSystemServicesFollowTheMacAdditions, AppTests/ServicesE2ETests.


## 10. Accessibility, keyboard-only use, performance and robustness

Unless stated otherwise, every criterion is checked in English and German (`-AppleLanguages (en)` / `-AppleLanguages (de) -AppleLocale de_DE`), in light and dark mode, and "VoiceOver hears X" means the phrase appears in VoiceOver's speech or in the `accessibility` announcement log (A11Y-G020).

### A11Y-G001 · Accessibility element model and shared item descriptor (P0)
- [x] The same file shows an identical `accessibilityLabel` in Details, Large icons, List, Tiles, Content, search results and Home Recent (string comparison in a test over all surfaces).
- [x] The accessibility tree order of a browser window is tab strip → navigation bar → command bar → navigation pane → content → details/preview pane → status bar, and no pure layout container is an accessibility element (no child of the window has role `AXGroup` with an empty label).
- [x] After a refresh, a re-sort and an external file change, the element object of an unchanged visible item is the same instance (identity check), and VoiceOver's cursor stays on it.
- [x] Every item, tab, breadcrumb segment, command-bar button, progress row and conflict choice has the `accessibilityIdentifier` of the documented scheme (not localized; identical in en and de).
- [x] Verified by: ExplorerDesignTests/AXItemDescriptorTests, ExplorerBrowserUITests/ElementIdentityTests, AppTests/AccessibilityTreeE2ETests.

### A11Y-G002 · Item announcement grammar (P0)
- [x] The label order is name → states (cut, hidden, locked, alias/symbolic link, original missing, package) → kind → properties → position, with only set states present; the reference examples produce exactly "Quarterly Report.pdf, cut, PDF document, 2.10 megabytes, modified yesterday at 14:03, tags: Red" and „Quarterly Report.pdf, ausgeschnitten, PDF-Dokument, 2,10 Megabyte, geändert gestern um 14:03, Tags: Rot“ (Full verbosity).
- [x] The spoken size repeats the digits of the visible size string for `view.sizeUnits` binary and decimal (e.g. 1,573,376 bytes → "1.50 megabytes" / „1,50 Megabyte“ in binary), with plural-correct units ("1 byte", "532 bytes").
- [x] With `view.showFileNameExtensions` off the label contains the extension when `accessibility.speakExtensions` is on and omits it when off.
- [x] "selected" never appears in any label; VoiceOver speaks it exactly once for a selected item; `accessibilityRoleDescription` is the system default.
- [x] The help reads "Press Return to open. Press Space for Quick Look." (de „Drücke den Zeilenschalter zum Öffnen. Drücke die Leertaste für die Übersicht.“) and switches to the rename hint with `keyboard.returnKeyRenames` on.
- [ ] Verified by: ExplorerCoreTests/ItemSpeechFormatterTests, ExplorerDesignTests/AXItemDescriptorTests, manual: A11Y-G132 script 3.

### A11Y-G003 · Item verbosity levels and "more content" (P1)
- [x] Brief = name + states, Standard (default) = + kind, Full = + size, date, tags, cloud status, for a fixture item in both languages.
- [x] In Details the Name cell contains the kind only when the Type column is hidden, regardless of the setting.
- [x] Properties not in the label are reachable as custom content (VO-⌘-/ "More content") or, if the fallback is active, in the help; a sync error has high importance.
- [x] Changing `accessibility.itemDescriptions` updates labels of visible items without reopening the folder.
- [ ] Verified by: ExplorerDesignTests/AXItemDescriptorTests, manual: VoiceOver on a Full-verbosity item, check custom content with VO-⌘-/.

### A11Y-G004 · Details view table semantics, column headers, sort direction (P0)
- [x] The Details view reports role `AXTable` (or `AXOutline` with inline expansion), correct row and column counts, and one header element per visible column.
- [x] The sorted column's header label ends with "sorted ascending"/"sorted descending" („aufsteigend sortiert“/„absteigend sortiert“) and its `accessibilitySortDirection` matches; other headers have `.unknown`.
- [x] AXPress on a header sorts by that column (second press reverses) and posts the announcement "Sorted by Size, descending" / „Nach Größe sortiert, absteigend“; AXShowMenu opens the header menu containing Size Column to Fit, Move Column Left/Right and the column list.
- [x] Size and date cells read spoken forms ("2.10 megabytes", full date), not "MB" or the short date.
- [ ] Verified by: ExplorerBrowserUITests/DetailsHeaderViewTests, ExplorerBrowserUITests/ColumnHeaderMenuTests, ExplorerBrowserUITests/GroupHeaderAccessibilityTests, ExplorerBrowserUITests/DetailsViewControllerTests, ExplorerModelTests/NavigationAnnouncementEventTests, manual: VoiceOver table navigation (VO-arrows) across Name/Date/Size.

### A11Y-G005 · Icon, List, Tiles, Content and Gallery list/grid semantics with position (P0)
- [ ] In every non-Details layout the container is `AXList`/`AXCollectionList` (grouped: one `AXSectionList` per group) with value "<folder>, <N> items, <M> selected" / „…, <N> Objekte, <M> ausgewählt“, and switching layouts leaves item labels unchanged.
- [ ] `accessibilityChildren` returns all items of a 1,000-item fixture while only visible ones are in `accessibilityVisibleChildren`; moving the VoiceOver cursor to the last item scrolls it fully into view.
- [ ] In Large/Medium/Small icons and Gallery, VO-↑/↓ moves by one row (row/column index ranges set), and position "12 of 340" is spoken for items.
- [ ] Gallery: an item reads "Photo, IMG_4211.HEIC, taken … , 4032 × 3024"; the scrubber is a slider whose value is the month and increments/decrements by one month.
- [ ] Performance: the first `accessibilityChildren` call on a 100,000-item folder takes ≤ 200 ms and later calls ≤ 5 ms.
- [ ] Verified by: ExplorerBrowserUITests/IconGridAccessibilityTests, ExplorerBrowserUITests/AccessibilityPerformanceTests, ExplorerBrowserUITests/GalleryViewControllerTests (itemsSpeakPhotoNameDateAndDimensions, theGridIsACollectionListOfMonthLists, theScrubberShowsMarksAndScrollsToAMonth).
- *Known limitation in 1.0 (D-79, [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#known-limitations)):* the first `accessibilityChildren()` of the icon grid takes 20.0 ms for 10,000 items in Debug (about 2 µs per element); the app measured about 870 ms for 100,000 items in round 5 (budget 200 ms, GATE-R1).

### A11Y-G006 · Group headers as headings with collapsed state (P1)
- [x] Each group header has role `AXHeading`, heading level 2, label = group name and value "12 items, collapsed"/"… expanded" („12 Objekte, reduziert“/„… erweitert“).
- [x] ←/→ on a focused header collapse/expand it, Space/Return selects the group's items, ⌃⌘←/⌃⌘→ collapse/expand all groups; each change posts row-collapsed/expanded or layout-changed.
- [x] Custom actions list Collapse Group (or Expand Group), Collapse All Groups, Expand All Groups with the Appendix A titles; no separate disclosure-triangle element exists.
- [ ] Verified by: ExplorerBrowserUITests/GroupHeaderAccessibilityTests, manual: A11Y-G132 script 8.

### A11Y-G007 · Navigation pane tree semantics (P0)
- [x] The navigation pane is an `AXOutline`; rows report disclosure level, expanded state and disclosed rows; section headers are level-1 headings.
- [x] Row values contain, in order, "current folder", "pinned", "ejectable", "offline" as applicable (de „aktueller Ordner“, „angeheftet“, „auswerfbar“, „offline“), and volumes with a capacity bar read "N gigabytes free of M gigabytes".
- [x] The eject button is a separate button labelled "Eject “<volume>”" / „„<Volume>“ auswerfen“; node custom actions include Open, Open in New Tab, Open in New Window, Pin/Unpin, Move Up/Down (pins only), Eject (volumes), Show Context Menu.
- [x] Disclosure triangles remain accessibility elements when `navigation.pane.disclosureTriangles = onHover` and the pointer is outside; lazily loaded children post a row-count change.
- [x] ⇧⌘E expands the tree to the current folder and VoiceOver reads the synced node with "current folder".
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneAccessibilityTests, manual: A11Y-G132 script 9.

### A11Y-G008 · Item custom actions (P0)
- [x] A file exposes, in order, Open, Quick Look, Rename, Copy, Cut, Copy as Path, Move to Trash, Properties, Show Context Menu; a folder additionally Open in New Tab and (only while the clipboard holds files) Paste Into Folder; search/Home/Recent items additionally Show in Enclosing Folder — titles equal to the Appendix A titles in en and de.
- [x] Each action performs its command on that item; on an item inside a 3-item selection the action names read "Cut 3 Items" / „3 Objekte ausschneiden“ and act on all three.
- [x] Rename is absent on a read-only volume; Pin changes to Unpin after pinning without reopening the folder.
- [x] AXPress opens the item and AXShowMenu opens its context menu at the item, selecting it first if it was not selected.
- [ ] Verified by: ExplorerDesignTests/AXItemActionsTests, ExplorerCommandsTests/ItemActionRoutingTests, manual: A11Y-G132 script 12.

### A11Y-G009 · VoiceOver custom rotors (P1)
- [x] The browser window exposes exactly four custom rotors: Headings, Selected Items, Cut Items, Tabs (de „Ausgewählte Objekte“, „Ausgeschnittene Objekte“, „Tabs“).
- [x] Headings lists Home sections, group headers and navigation-pane sections in reading order; Selected Items and Cut Items iterate exactly the selected / cut items, including off-screen ones (scrolled into view when chosen).
- [x] Choosing an entry in the Tabs rotor selects that tab.
- [ ] Verified by: ExplorerChromeUITests/WindowRotorTests, manual: VO-U in a grouped folder with 3 cut items.

### A11Y-G010 · Home page sections (P1)
- [x] Each Home section title is a level-1 heading with value "<N> items, expanded/collapsed"; ←/→ on the focused title collapses/expands and the state persists after relaunch.
- [x] Quick access cards are a collection list; Favorites and Recent are tables with the columns Name, Date accessed, Location (D-28).
- [x] Card hover actions are available as custom actions (Pin/Unpin, Open File Location, Remove from Recent, Show Context Menu) and visible on keyboard focus.
- [x] An empty section contains a static text (e.g. "No recent files") inside the section.
- [x] Verified by: ExplorerBrowserUITests/HomeViewControllerTests (sectionsAreGroupsWithHeadingsAndTheRotorListsThem, arrowsOnAFocusedHeaderCollapseAndExpand, collapsingASectionIsRememberedGlobally, favoritesAndRecentAreListsWithNameDateAccessedAndLocation, tilesOfferTheirHoverActionsAsCustomActions, anEmptyFavoritesSectionShowsItsHint), AppTests/AccessibilityAuditE2ETests (state 4).

### A11Y-G011 · Navigation bar, command bar, address bar, search and status bar semantics (P0)
- [x] The navigation bar and command bar report role toolbar; every button's label equals its visible title or tooltip title and its help is the effective shortcut; View/Sort/New/Filter menu buttons report the current choice as value ("View, Details" / „Anzeigen, Details“).
- [x] The address container's value is the spoken path without "›" ("Downloads, in alex, in Users, in Macintosh HD"); segments are buttons with help "Path component n of m"; chevrons read "Subfolders of <name>"; the overflow reads "Show hidden path components".
- [x] With the breadcrumb focused, ←/→ move between segments, Space/Return navigates, ↓ opens the chevron menu; in edit mode the suggestion list is announced as "Suggestions".
- [x] The search field is labelled "Search <folder>" / „<Ordner> durchsuchen“ and its value is the query.
- [x] The status bar is a group "Status bar" / „Statusleiste“ with the VIEW-194 texts and a radio group "Layout" with "Details" and "Large Icons" whose selected button matches the current layout.
- [x] Verified by: ExplorerChromeUITests/ChromeAccessibilityTests, AppTests/LabelInNameE2ETests.

### A11Y-G012 · Progress window rows (P0)
- [x] The File Operations window is titled "File Operations" / „Dateivorgänge“ and is listed in the Window menu; opening it for a new job does not move keyboard focus out of the file list.
- [x] Each job row is a group labelled with the operation sentence; its progress indicator's value description reads "<n> percent, about <t> remaining, <speed>"; a paused job reads "Paused, <n> percent".
- [x] Pause/Resume and Cancel buttons carry help naming the job; Esc in the window cancels the focused job (a move asks first) and Space pauses/resumes it.
- [x] Progress value-change notifications are posted at most once per second and only on 5-percent steps (notification counter in a test with a 60-second fake job).
- [x] An error in a row shows a warning glyph plus text and Skip / Try Again buttons, and posts a high-priority announcement.
- [x] Verified by: ExplorerDialogsUITests/FileOperationsWindowAccessibilityTests, AppTests/AccessibilityAuditE2ETests (state 14).

### A11Y-G013 · "Replace or Skip Files" dialog (P0)
- [x] On appearance VoiceOver reads the title and the explanatory text ("Replace or Skip Files, The destination already has a file named report.docx").
- [x] The three choices are buttons whose labels are the main texts (singular and plural variants) and whose help contains name, size, date and source.
- [x] ⌘R / ⌘S / ⌘L choose Replace / Skip / Let me decide; Return does nothing (no default button); Esc stops the operation.
- [x] With Keyboard navigation on, initial focus is on Skip and Tab visits Replace → Skip → Let me decide/Compare → "Do this for the next N conflicts" → Stop; Space activates the focused button; the check box label contains the current count in en and de.
- [x] After a choice, focus returns to the progress row or file list and the next conflict or the completion announcement follows.
- [ ] Verified by: ExplorerDialogsUITests/ConflictDialogsTests, manual: A11Y-G132 script 2.

### A11Y-G014 · "File Conflicts" and folder-merge dialogs (P1)
- [x] Each row check box has a self-contained label with action, name, source, size, date and the words "newer"/"larger" („neuer“/„größer“) where they apply.
- [x] Column header check boxes select/deselect the whole column and report mixed state when partially checked (VoiceOver speaks "mixed").
- [x] The summary text ("3 of 12 files will be replaced, 2 kept, 7 skipped") updates on every toggle and is Continue's help; Continue is enabled with unchecked rows, which are skipped.
- [x] Thumbnails are not accessibility elements; Space toggles the focused check box.
- [x] With DWC or Increase Contrast on, "(newer)"/"(larger)" also appear visibly next to the bold values.
- [x] Verified by: ExplorerDialogsUITests/FileConflictsDialogTests, AppTests/AccessibilityAuditE2ETests (state 13).

### A11Y-G015 · Properties window tabs and fields (P1)
- [x] The window title is "<name> Properties" / „Eigenschaften von <Name>“; two open Properties windows are distinguishable in the Window menu.
- [x] The tab group exposes General, Security, Details, Previous Versions, Customize (+ Alias, Volume where applicable) with German titles; ⌃⇥/⌃⇧⇥, ⇧⌘]/⇧⌘[ and ⌘1…⌘9 switch tabs.
- [x] Every value is paired with its label ("Size: 2.10 megabytes (2,210,441 bytes)"); read-only values are selectable; the usage chart image reads "Used … of …, n percent".
- [x] Attribute check boxes show mixed state for a mixed multi-selection; section titles are headings; after committing changes "Changes applied" / „Änderungen übernommen“ is announced.
- [ ] Verified by: ExplorerDialogsUITests/PropertiesAccessibilityTests, manual: A11Y-G132 script 10.

### A11Y-G016 · Preview pane and Details pane (P1)
- [x] The preview pane is a group labelled "Preview: <name>" / „Vorschau: <Name>“ that updates on selection change without taking focus or posting an announcement.
- [x] Text/code previews are readable with VoiceOver text navigation; PDF text is readable; images are image elements labelled with name, description (if any) and pixel dimensions; video/audio controls are labelled buttons.
- [x] "No preview available." / „Keine Vorschau verfügbar.“ and the too-large message are static texts in the pane.
- [x] In the Details pane values are label-paired, the rating is a slider ("Rating, 3 stars" / „Bewertung, 3 Sterne“) and each tag is its own element.
- [x] Office/iWork Quick Look previews: result of the QLPreviewView accessibility check is documented (readable, or the hidden text fallback is active).
- [ ] Verified by: ExplorerPreviewTests/PreviewPaneAccessibilityTests, ExplorerPreviewTests/QuickLookPreviewProviderTests (accessibleTextFallbackForWordDocuments), ExplorerChromeUITests/DetailsPaneAcceptanceTests (tagsAreOneElementEachAndTheRatingIsALabelledSlider), manual: A11Y-G132 script 11.

### A11Y-G017 · Quick Look panel integration (P1)
- [x] Space opens/closes Quick Look; the panel title is the display name, never a path or URL.
- [x] Arrow keys inside Quick Look change the list selection; after closing, the list is first responder and VoiceOver/Zoom focus is on the last previewed item.
- [x] With Reduce Motion (system or `accessibility.reduceMotion = always`) the panel opens without the zoom-from-icon animation.
- [ ] Verified by: ExplorerPreviewTests/QuickLookPanelControllerTests, manual: open/close Quick Look with VoiceOver and Zoom on.

### A11Y-G018 · Empty, loading, error and permission states (P1)
- [x] An empty folder's container has value "Empty folder" / „Leerer Ordner“ and a static-text child "This folder is empty." / „Dieser Ordner ist leer.“; navigation into it announces "<name>, empty folder".
- [x] During a slow enumeration (latency-injected, 3 s) the container has a busy-indicator child "Loading" / „Wird geladen“, "Loading <folder>" is announced once after 1 s and the item count on completion.
- [x] An access-denied folder shows static text and the button "Open Privacy & Security Settings" or "Try Again", which receives keyboard focus automatically, and a high-priority announcement is posted.
- [x] Verified by: ExplorerBrowserUITests/ViewStateAccessibilityTests, AppTests/AccessibilityAuditE2ETests (states 19, 20).

### A11Y-G019 · Localized and speakable accessibility strings (P0)
- [x] Every `accessibility.*` key in every String Catalog has an English and a German value marked translated with matching placeholders; plural variations exist for every count string.
- [x] No spoken string (label, value, help, announcement, action name, rotor name) contains "…", "›" or an emoji scalar (lint over all catalogs).
- [x] Localized system folder names carry the language attribute; file names do not.
- [x] Verified by: ExplorerCoreTests/LocalizationAuditTests, `make l10n-check`.

### A11Y-G020 · Announcement service (P0)
- [ ] Two announcements with the same category and key within the throttle window result in one post with the later text (fake clock).
- [ ] At most one post per 0.5 s; a low-priority item older than 3 s is dropped; a high-priority item is posted immediately and cancels pending low items.
- [ ] Events from a background tab or a non-key window are not posted; operation and clipboard events are posted from any window.
- [ ] Nothing is posted while VoiceOver is off and `accessibility.announceForOtherScreenReaders` is off; turning either on enables posting without relaunch; per-category switches suppress their category.
- [ ] Every post uses `.announcementRequested` on `NSApp` with a priority value (10/50/90) and appears in the `accessibility` log category.
- [ ] Verified by: ExplorerModelTests/AnnouncementCenterTests, ExplorerPreviewTests/PreviewFeedbackTests, AppTests/AnnouncementLogE2ETests.

### A11Y-G021 · File operation announcements (P0)
- [x] A copy of 12 items to Downloads that runs longer than 1 s posts "Copying 12 items to Downloads" (low) at 1 s and "Copied 12 items to Downloads" (medium) at the end; a job shorter than 1 s posts only the finish text.
- [x] Move, move to Trash, permanent delete, compress and extract produce exactly these finish texts (medium): move of 3 items to Documents "Moved 3 items to Documents" / „3 Objekte nach „Dokumente“ verschoben“; move of 1 item to the Trash "Moved 1 item to the Trash" / „1 Objekt in den Papierkorb gelegt“; permanent delete of 2 items "Deleted 2 items permanently" / „2 Objekte endgültig gelöscht“; compress of 5 items "Compressed 5 items into Archive.zip" / „5 Objekte in „Archive.zip“ komprimiert“; extract of Archive.zip "Extracted Archive.zip" / „„Archive.zip“ extrahiert“.
- [x] A job with skipped items posts the partial text with both counts; a failed job posts "<Verb> failed: <reason>" at high priority; a cancelled job posts "<Verb> cancelled".
- [x] Undo/Redo post the Edit menu title of the action; destinations use display names (e.g. „Schreibtisch“), never paths.
- [x] 25-percent milestones are posted only with `accessibility.announceProgress` on; `accessibility.announceOperations` off suppresses all of these.
- [x] Verified by: ExplorerModelTests/OperationAnnouncementEventTests, ExplorerModelTests/OperationAnnouncementTextTests, ExplorerModelTests/OperationsAcceptanceTests (undoAndRedoAnnounceTheirMenuTitles, operationAnnouncementsNameDestinationsByTheirDisplayName).

### A11Y-G022 · Folder content change announcements (P1)
- [x] Creating one file in the shown folder from outside the app posts "<name> added" / „„<Name>“ hinzugefügt“ (low) within 2.5 s; 3 creations + 1 deletion within 2 s post one "3 items added, 1 removed".
- [x] Changes caused by the app's own job in this tab post no folder-change announcement.
- [x] Removing the focused item moves focus to the next item (previous if last) and the text ends with "Focus moved to <name>".
- [x] Five consecutive busy windows post "Folder is changing frequently. Announcements paused." and nothing more for 30 s; `accessibility.announceFolderChanges` off suppresses all.
- [x] Verified by: ExplorerModelTests/NavigationAnnouncementEventTests (externalChangesInTheActiveTabAreCoalesced, busyFoldersPauseTheAnnouncements), ExplorerModelTests/NavigationAnnouncementTextTests.folderChangeTexts, ExplorerModelTests/OperationsAcceptanceTests (threeCreationsAndOneDeletionAreOneAnnouncement, theAppsOwnJobInTheTabIsNotAnnounced, removingTheFocusedItemMovesTheFocusAndSaysSo), ExplorerModelTests/AnnouncementCenterTests.

### A11Y-G023 · Search progress and result announcements (P1)
- [x] Typing a query posts nothing per keystroke; a search still running after 1 s posts "Searching <folder>" once.
- [x] Settling posts "23 results" / „23 Ergebnisse“ (singular "1 result"), or the VIEW-201 text when nothing matched; later live additions post one coalesced "<n> more results".
- [x] The search field value is the query and the result container value is "<n> results"; `accessibility.announceSearchResults` off suppresses the posts.
- [ ] Verified by: ExplorerBrowserUITests/AccessibilityConsistencyTests, ExplorerModelTests/SearchSessionTests, manual: A11Y-G132 script 6.

### A11Y-G024 · Selection count announcements (P1)
- [x] ⌘A in a 340-item folder posts "All 340 items selected" / „Alle 340 Objekte ausgewählt“ 0.75 s after the key; ⌥⌘A posts "Selection cleared" / „Auswahl aufgehoben“.
- [x] Holding ⇧↓ over 12 items posts one "12 items selected, <size>" after the last change, with the same numbers as the status bar.
- [x] A plain arrow move and an ⌥Space toggle post no selection announcement.
- [x] Selected-rows / selected-children notifications are posted for every selection change, including anchor-logic changes in collections.
- [x] Verified by: ExplorerModelTests/SelectionAnnouncementTests, ExplorerBrowserUITests/KeyboardSelectionTests.

### A11Y-G025 · Type-ahead feedback (P2)
- [x] Typing a matching prefix moves focus and selection to the item and posts focus/selection notifications but no announcement.
- [x] Typing a prefix with no match posts "No item starts with “xyz”" / „Kein Objekt beginnt mit „xyz““ (low) and shows the same text in the status bar for 2 s, without a beep by default.
- [x] Verified by: ExplorerBrowserUITests/TypeSelectControllerTests.

### A11Y-G026 · Rename commit and error announcements (P0)
- [x] Starting a rename makes the field editor first responder with only the base name selected.
- [x] Committing posts "Renamed to <new name>" / „Umbenannt in „<neuer Name>““ and focus stays on the renamed item at its new sort position.
- [x] Typing ":" shows the popover and posts its text at high priority; the popover stays open until the next valid key or Esc (still open after 10 s).
- [x] A too-long name posts "The name is too long." / „Der Name ist zu lang.“; Esc posts "Rename cancelled" / „Umbenennen abgebrochen“; popover, tooltip and announcement texts are identical.
- [ ] Verified by: ExplorerBrowserUITests/InlineRenameControllerTests, ExplorerDesignTests/FileNameFieldEditorTests, manual: A11Y-G132 script 4.

### A11Y-G027 · Clipboard state announcements (P0)
- [x] ⌘X on 3 items posts "3 items cut" / „3 Objekte ausgeschnitten“, on one item "<name> cut"; ⌘C posts "3 items copied"; ⇧⌘C posts "Path copied" or "3 paths copied".
- [x] ⌘V posts no clipboard text; the operation's finish announcement follows (A11Y-G021).
- [x] Esc on a pending cut posts "Cut cancelled"; an external pasteboard change while the app is active posts "Cut cancelled. The clipboard changed."; ⌘V with an empty clipboard posts "Nothing to paste".
- [x] Each of these texts is shown in the status bar for 2 s regardless of VoiceOver.
- [ ] Verified by: ExplorerModelTests/ClipboardAnnouncementTests (private `NSPasteboard(name:)`), manual: A11Y-G132 script 3.

### A11Y-G028 · Navigation, tab and view-change announcements (P1)
- [ ] Navigating to a folder with 42 items posts "<name>, 42 items"; an empty folder "<name>, empty folder"; with a filter "<name>, 42 items, 5 shown"; VoiceOver does not say the folder name twice (manual).
- [x] ⌘T posts "New tab, Home" / „Neuer Tab, Start“; ⌃⇥ posts "<name> tab selected"; ⌘W posts "Tab closed. <name> tab selected"; Move Tab Right posts "Tab moved to position n of m"; reopening posts "Reopened <name>".
- [x] ⌃⇧2 posts "Large Icons view" / „Darstellung: Große Symbole“; a sort change posts "Sorted by <column>, <direction>"; Group By posts "Grouped by <column>"; ⇧⌘. posts "Hidden items shown"/"… hidden".
- [x] Showing/hiding the preview, details and navigation panes posts the pane text in en and de.
- [ ] Verified by: ExplorerModelTests/NavigationAnnouncementEventTests, ExplorerModelTests/NavigationAnnouncementTextTests, manual: A11Y-G132 scripts 1 and 7.

### A11Y-G029 · Focus notifications, frames and hit testing for Zoom, Hover Text and FKA (P0)
- [x] Moving focus with arrows or ⌥-arrows in an icon layout, between breadcrumb segments, tabs and command-bar buttons posts `.focusedUIElementChanged` for the new element, and the container's `accessibilityFocusedUIElement` returns it.
- [x] For every visible item, tab and segment, `accessibilityFrame` equals the drawn frame in screen coordinates within 1 pt, after scrolling, icon-size zoom and window move.
- [x] `accessibilityHitTest` at the centre of any item returns that item's element.
- [ ] With Zoom at 8× and Follow keyboard focus, arrowing through 50 items keeps the focused item inside the zoomed view (manual).
- [ ] Verified by: ExplorerDesignTests/VirtualAccessibilityElementTests, ExplorerBrowserUITests/AccessibilityConsistencyTests, ExplorerBrowserUITests/KeyboardFocusSurfacesTests, manual: Zoom 8× procedure (A11Y-G135).

### A11Y-G040 · Keyboard alternative matrix for mouse-only interactions (P0)
- [x] Every Command ID named in rows K1–K34 exists in `CommandCatalog`, is reachable from the menu bar, and every key named in a row equals the effective binding in the Windows preset.
- [x] Rows K1–K34 each pass without a pointing device in Keyboard navigation off, on, and Full Keyboard Access on (result per row recorded).
- [x] Row K20 (pane width) records the VoiceOver/Switch Control path and the pending plain-keyboard command (Open issue 1) until Appendix A adds it.
- [x] The matrix is published in the help page "Using MacExplorer without a mouse" in the same order.
- [ ] Verified by: ExplorerCoreTests/KeyboardAlternativeMatrixTests, AppTests/KeyboardOnlyE2ETests, manual: A11Y-G133 procedure.

### A11Y-G041 · Keyboard selection instead of rubber band (P0)
- [x] ⇧-arrows, ⇧Home/⇧End and ⇧PgUp/⇧PgDn extend from the anchor in Details, every icon layout, List, Tiles and Content (grid: reading-order range).
- [x] ⌥-arrows move a visible focus ring without changing the selection; ⌥Space toggles the focused item (Finder preset ⇧Space); ⌘A, ⌥⌘A and ⌥⇧⌘A select all, none and invert.
- [x] Setting selection through accessibility (`setAccessibilitySelectedRows/Children`, `setAccessibilitySelected`) updates the model and the status bar for real and virtual elements.
- [ ] Verified by: ExplorerBrowserUITests/KeyboardSelectionTests, manual: select three non-adjacent items with VoiceOver only.

### A11Y-G042 · Keyboard move, copy and alias instead of drag and drop (P0)
- [x] Edit ▸ Move To ▸ and Copy To ▸ list, in order, the other open tabs' folders, pinned folders, the five most recent destinations and "Choose Location…" / „Ort auswählen …“; the same submenus exist in the item context menu.
- [x] Choosing an entry moves/copies the selection there; focus stays in the source view on the item after the moved ones; the finish announcement names the destination.
- [x] `edit.moveTo` and `edit.copyTo` have no default key equivalent in either preset; "Choose Location…" opens the folder picker sheet, which is operable by keyboard (outline + New Folder).
- [x] Verified by: ExplorerCommandsTests/MoveCopyToCommandsTests, AppTests/KeyboardOnlyE2ETests.

### A11Y-G043 · Move Left/Right commands for tabs, pinned items and columns (P1)
- [x] ⌃⇧PgUp/⌃⇧PgDn and Window ▸ Move Tab Left/Right move the active tab; the items are disabled at the ends; "Tab moved to position n of m" is announced.
- [x] Move Up/Move Down on a pinned folder reorders Quick access, persists after relaunch and announces "<name> moved to position n of m".
- [x] Move Column Left/Right in the header menu reorders the column the menu was opened on, persists in the folder's view settings and announces "<column> column moved to position n".
- [x] Tab, pin and column custom actions perform the same moves.
- [x] Verified by: ExplorerCommandsTests/ReorderCommandsTests, AppTests/KeyboardOnlyE2ETests.

### A11Y-G044 · Column width by keyboard (P1)
- [x] Choose Details shows "Width of selected column (in points):" / „Breite der ausgewählten Spalte (in Punkt):“ with a stepper that changes the value by 10 pt with ↑/↓.
- [x] Values below 20 or above 2000 are clamped on commit and the field shows the clamped value; OK applies the width to the selected column.
- [x] Size Column to Fit and Size All Columns to Fit (⌃+) work from the keyboard-opened header menu.
- [x] Verified by: ExplorerDialogsUITests/ChooseDetailsSheetTests (theSheetTogglesWithSpaceAndStepsTheWidth, widthsAreClampedTo20Through2000, textsAreLocalized), ExplorerBrowserUITests/ColumnHeaderMenuTests (sizeToFitWidensTheNameColumnForTheLongestName, sizeAllColumnsToFitClampsEveryColumn), ExplorerCommandsTests/SortGroupColumnCommandsTests.sizeAllColumnsToFitAsksTheView.

### A11Y-G045 · Context menu and drop-menu keyboard alternatives (P0)
- [x] ⇧⌘M, ⇧F10, the Menu key (key code 0x6E) and ⌃↩ open the context menu of the focused element for: selection, empty view background, navigation-pane node, breadcrumb segment, tab, command-bar button, column header, group header and Home card.
- [x] The menu appears at the focused element's rectangle (not at the pointer) with the first item highlighted; ⌥ held while opening shows the full style.
- [x] `accessibilityPerformShowMenu` on each of those elements opens the same menu.
- [x] Verified by: ExplorerDesignTests/ContextMenuPresenterTests, AppTests/KeyboardOnlyE2ETests.

### A11Y-G046 · Hover-only affordances on keyboard focus (P1)
- [x] With the pointer outside the window: the focused tab and the active tab show "×"; with Full Keyboard Access, Keyboard navigation or Switch Control on, all tabs show it.
- [x] Navigation-pane triangles are visible whenever the outline is first responder, also with `navigation.pane.disclosureTriangles = onHover`; Home card actions, the focused segment's chevron and the focused header's filter ▾ are visible on focus.
- [x] With `accessibility.infoTipsForKeyboardFocus` on, an infotip appears 1 s after focus rests on an item, disappears on Esc, focus change or typing, stays while hovered, never takes focus and is not an accessibility element.
- [x] Verified by: ExplorerDesignTests/HoverOrFocusStateTests, AppTests/KeyboardOnlyE2ETests (screenshots).

### A11Y-G047 · Full Keyboard Access and Tab order (P0)
- [x] With Keyboard navigation on, 30 × Tab from the item list visits tab strip → navigation bar buttons → address bar → search field → command bar → navigation pane → content → details/preview pane controls → status bar in this order and returns; ⇧Tab reverses exactly.
- [x] With Keyboard navigation off, Tab visits only address edit field, search field, navigation pane and content view.
- [x] F6/⇧F6 move between regions in all three modes; hiding a pane removes it from the loop without breaking it.
- [x] In every dialog, Tab follows the visual order, Return triggers the default button, Esc cancels, and no destructive button is default or initially focused.
- [ ] Verified by: ExplorerChromeUITests/ExplorerWindowControllerTests, ExplorerChromeUITests/WindowPanesTests, ExplorerChromeUITests/ChromeAccessibilityTests, ExplorerDialogsUITests/DialogFoundationTests, ExplorerDialogsUITests/ConfirmationDialogsTests, AppTests/KeyboardOnlyE2ETests, manual: Full Keyboard Access pass.

### A11Y-G048 · Visible focus rings on custom views (P0)
- [x] Each custom focusable element (collection item, breadcrumb segment, tab, command-bar button, Home card, capacity tile, Gallery scrubber, status-bar layout button, header cell) shows the system focus ring shaped like the item when focused by keyboard, and none after a mouse click.
- [x] The ⌥-arrow focus-without-selection state shows a ring without fill; a selected focused item shows fill and ring.
- [x] A focused item under the chrome or status bar is scrolled fully into view; with Increase Contrast a 2-pt `labelColor` outline is added.
- [x] Verified by: ExplorerDesignTests/FocusRingTests, AppTests/FocusRingSnapshotE2ETests.

### A11Y-G049 · No keyboard traps (P0)
- [x] With focus inside each preview type (HTML, PDF, text, image, video, Quick Look-based), F6 and ⇧F6 move focus out of the pane.
- [x] In the text preview, Tab/⇧Tab move to the next/previous key view and insert no tab character.
- [x] Esc closes filter popovers, infotips and the invalid-character popover and returns focus to the opener; in the address field the first Esc closes suggestions and the second reverts the edit.
- [x] Verified by: ExplorerPreviewTests/PreviewKeyboardTrapTests, ExplorerPreviewTests/TextPreviewTests, ExplorerBrowserUITests/PopoverEscapeTests, ExplorerChromeUITests/AddressBarTests, AppTests/KeyboardOnlyE2ETests.

### A11Y-G050 · Shortcut conflicts with assistive technologies (P1)
- [x] No default binding in either preset equals a chord of the Appendix A static reserved list, and no default binding contains both ⌃ and ⌥ except Sort By ⌃⌥⌘1…⌃⌥⌘7.
- [x] With `keyboard.avoidVoiceOverKeys` on, Sort By uses ⌥⌘1…⌥⌘7 and no ⌃⌥ binding remains; the option is offered when VoiceOver is running.
- [x] Space, ⌫ and type-ahead letters act only while the item list or tree is first responder; `keyboard.deleteKeyAction = nothing` disables ⌫.
- [x] Every F-key command has a menu item; with Full Keyboard Access on, ⇧⌘]/⇧⌘[ switch tabs.
- [ ] Verified by: ExplorerCoreTests/CommandCatalogTests, ExplorerStoresTests/KeyBindingsStoreTests, manual: tab switching with Full Keyboard Access on.

### A11Y-G060 · Label-in-name for every actionable element (P0)
- [ ] In every A11Y-G130 window state, every button, menu button, segment, tab, chevron and check box has a non-empty label that starts with its visible text or its tooltip title (automated walk, en and de).
- [ ] The icon-only controls carry exactly the listed labels (Back/Zurück, Forward/Vorwärts, Up/Nach oben, …, "Subfolders of <name>", "Show hidden path components").
- [ ] Input labels: tab close ["Close Tab", "Close"], Up ["Up", "Parent Folder"], "…" ["See More", "More"].
- [ ] Voice Control "Show names" shows the tooltip names for navigation-bar, command-bar, breadcrumb, tab and status-bar controls (manual).
- [ ] Verified by: AppTests/LabelInNameE2ETests, ExplorerDesignTests/LabelInNameTests, manual: A11Y-G134 step 1.

### A11Y-G061 · Item names for "Click <file name>" (P0)
- [x] An item's input labels contain its display name, its name without extension and with extension (deduplicated), plus a speakable variant for names with "_" or digits ("IMG 4211").
- [x] After a rename, the input labels reflect the new name without reloading the folder.
- [ ] The activation point is the icon centre; Voice Control "Click Quarterly Report" selects the item and "Right-click Quarterly Report" opens its context menu (manual).
- [ ] Verified by: ExplorerDesignTests/AXItemDescriptorTests, manual: A11Y-G134 steps 2 and 7.

### A11Y-G062 · Voice Control drag and drop (P2)
- [ ] "Drag <file> to <folder>" is tried onto a list folder, a navigation-pane node, a breadcrumb segment and a tab; the result of each is recorded in the release record with the macOS version (docs/RELEASING.md, Voice Control).
- [ ] Drop targets expose correct frames and input labels ("to Documents" resolves).
- [ ] If synthesized drags fail, the help documents cut and paste by voice as the supported path.
- [ ] Verified by: ExplorerBrowserUITests/DropTargetAccessibilityTests, manual: A11Y-G134 step 5 (docs/RELEASING.md).

### A11Y-G063 · Switch Control, Accessibility Keyboard and Dwell (P1)
- [ ] With a single-switch Switch Control setup, Cut → Paste into a folder, closing a tab and changing an attribute in Properties succeed without hover, drag or timed double actions (manual).
- [ ] With Dwell, resting over items, tabs and navigation-pane nodes (no drag active) performs nothing except the dwell click; no node expands on hover (manual).
- [x] While Switch Control runs, all tabs show "×" and slow-click rename is disabled.
- [x] Every double-click action has a menu item and a key.
- [ ] Verified by: ExplorerDesignTests/AccessibilityEnvironmentTests, manual: A11Y-G134 Switch Control and Dwell procedures.

### A11Y-G064 · Non-timed alternative to spring-loading (P1)
- [x] During a drag over a folder, tab, navigation-pane node or breadcrumb segment, Space opens it immediately.
- [x] With `accessibility.springLoading = spaceBarOnly`, resting the pointer for 5 s opens nothing; with `off`, neither hover nor Space opens; with `followSystem`, hover opens after the system delay (no hard-coded value).
- [x] Which targets spring follows `files.drag.springLoadedFolders` (tabs and navigation-pane nodes always); with Reduce Motion the pre-open highlight does not blink.
- [ ] Verified by: ExplorerDesignTests/SpringLoadingControllerTests, manual: drag a file and press Space over a folder.

### A11Y-G065 · Timed-interaction inventory (P1)
- [x] Each table row's alternative works: F2/File ▸ Rename instead of slow click; Return/⌘↓/⌘O instead of double-click; type-ahead delay adjustable 0.5–5.0 s; Space/spaceBarOnly for spring-loading; the invalid-character popover still open after 10 s; infotips persistent while hovered/focused and dismissible with Esc.
- [x] `accessibility.renameByClickingName` off: a slow second click on a selected name does not start renaming.
- [x] Transient status-bar messages are also announced and remain listed in the File Operations window's activity section; Undo stays available until the next undoable operation.
- [x] "Working on it…" has no timeout and ⌘./Esc stop loading.
- [ ] Verified by: ExplorerDialogsUITests/FileOperationsActivityTests, AppTests/SlowVolumeE2ETests, ExplorerBrowserUITests/SelectionControllerTests, ExplorerBrowserUITests/TypeSelectControllerTests, ExplorerBrowserUITests/InlineRenameControllerTests, ExplorerBrowserUITests/InfoTipControllerTests, manual: walk the inventory table.

### A11Y-G066 · Minimum target sizes (P1)
- [x] Every icon-only button (tab close, breadcrumb chevron, eject, Home card action, status-bar layout button, command-bar button) has a hit area and `accessibilityFrame` of at least 20 × 20 pt in every window state.
- [x] A click 2 pt outside the tab-close glyph but inside the 20-pt hit area closes the tab.
- [x] Details row height at 100 % text size (non-compact) is ≥ 20 pt.
- [x] Verified by: AppTests/TargetSizeE2ETests, AppTests/AccessibilityAuditE2ETests (`.hitRegion`).

### A11Y-G080 · System Text Size (per-app) (P1)
- [x] With `accessibility.textSize` nil, each System Settings ▸ Accessibility ▸ Display ▸ Text size position maps to the D-66 step nearest to its point size over the 13-pt body (D-78; values recorded on macOS 27.0.1 (26A434) from the System Settings slider table: XXXS/XXS/XS/S 9–12 pt → 85 %, DEFAULT and M/L 13–14 pt → 100 %, XL/XXL/XXXL 15–17 pt → 125 %, AX1 20 pt → 150 %, AX2 24 pt → 175 %, AX3/AX4/AX5 29/35/42 pt → 225 %); per-app `UseGlobal` and `Custom` fall back to `global`; a changed position applies when the app becomes active again.
- [x] A missing, malformed or unknown `FontSizeCategory` value yields 100 % without error or crash (injected preference values).
- [ ] Verified by: ExplorerSystemTests/AccessibilityPreferencesReaderTests (everySliderPositionMapsToTheStepNearestToItsPointSize, theRecordingMatchesTheSliderTableOfThisMacOS, which re-reads the table on the macOS it runs on); manual: run the suite once on macOS 26, and move the system slider to each position and compare `defaults read com.apple.universalaccess FontSizeCategory` with the recording (docs/RELEASING.md).

### A11Y-G081 · App-wide text size setting (P1)
- [ ] View ▸ Text Size ▸ Bigger (⌃⌘+), Smaller (⌃⌘−) and Default Size step through 85/100/125/150/175/200/225 %; Bigger is disabled at 225 %, Smaller at 85 %.
- [ ] A change relayouts all open windows immediately (row heights, item sizes, tab strip, navigation bar, command bar, status bar) without restart.
- [ ] `view.textSizePerLayout` values are multiplied by the scale; secondary text never renders below 10 pt.
- [ ] The Settings slider shows a live preview row; menus and system dialogs stay at system size (documented).
- [ ] Verified by: ExplorerDesignTests/TextScaleTests, ExplorerCommandsTests/ViewCommandHandlerTests.textSizeStepsAndPersistsTheFactor, ExplorerChromeUITests/WindowRoundTwoTests.aLiveTextSizeChangeRelayoutsTheTabStripAndTheNavigationBar, ExplorerPreviewTests/PreviewTextScaleTests, AppTests/DisplaySettingsSnapshotE2ETests.

### A11Y-G082 · Honour the system "Sidebar icon size" (P1)
- [x] With Sidebar icon size Small, Medium and Large the navigation-pane row height and icon size match Finder's for the same setting (screenshot comparison).
- [x] Changing the system setting while the app runs updates the pane without relaunch; custom row parts (capacity bars, eject buttons) resize with it.
- [x] At app text scale > 100 % rows use the larger of the two sizes.
- [ ] Verified by: ExplorerChromeUITests/NavigationPaneRowSizeTests, manual: switch Sidebar icon size in System Settings.

### A11Y-G083 · Scalable layout metrics without clipping (P1)
- [ ] For text scales 85–225 %, Details row height equals `ceil(lineHeight × 1.25) + 4` and the row icon is 16/20/32 pt at the specified thresholds.
- [ ] At 225 % in German, no label in the A11Y-G130 states is clipped (`.textClipped` audit clean); truncated names use the middle ellipsis and show a tooltip; the current breadcrumb segment keeps ≥ 8 characters.
- [ ] Dialogs (Properties, conflicts, Choose Details, Settings) grow vertically at 225 % with no overlapping or cut-off text.
- [ ] No layout code contains literal font sizes (lint over the UI packages).
- [ ] Verified by: ExplorerDesignTests/LayoutMetricsTests, AppTests/DisplaySettingsSnapshotE2ETests, ExplorerDialogsUITests/DialogTextScaleTests (propertiesGrowsWithTheTextSizeOnEveryTabAndComesBack, securityNamesKeepTheirMinimumBesideEitherScrollerStyle), ExplorerDialogsUITests/VolumeTabsTests (theHardwareListGrowsWithTheTextSizeAndComesBack, theNamesKeepTheirMinimumBesideEitherScrollerStyle: list columns keep their scaled minimum beside overlay and legacy scrollers), `make lint`.

### A11Y-G090 · Contrast themes mapped to Increase Contrast (P1)
- [x] With Increase Contrast on: separators use `labelColor` at 45 %, the selection fill has a 1-pt border, custom focus rings have the 2-pt outline, cut/hidden badges are visible, the capacity track has a border, breadcrumb separators are visible, chrome is solid (screenshots).
- [x] Toggling Increase Contrast while the app runs updates all windows without relaunch.
- [x] Custom colour tokens resolve distinct values for the high-contrast appearances.
- [ ] Verified by: ExplorerDesignTests/ThemeContrastTests, AppTests/DisplaySettingsSnapshotE2ETests, manual: toggle Increase Contrast.

### A11Y-G091 · Reduce Transparency, Liquid Glass, Show Borders, Reduce Highlighting Effects (P1)
- [x] With Reduce Transparency on, the chrome, tab strip, drop HUD, infotips and Gallery scrubber draw opaque fills (pixel sample behind them shows no content bleed-through).
- [x] With Show Borders on (macOS 26.1+), custom icon-only buttons draw a 1-pt border; with Reduce Highlighting Effects on (macOS 26.4+), drop-target glow and selection shine are absent; on older versions the checks are skipped without error.
- [x] All three react live to setting changes.
- [x] Verified by: ExplorerDesignTests/GlassSurfaceTests, AppTests/DisplaySettingsSnapshotE2ETests.

### A11Y-G092 · Differentiate Without Colour inventory (P1)
- [x] With DWC on, cut items show the `scissors` badge, hidden items `eye.slash`, compressed/encrypted names `archivebox`/`lock`, and tag dots use one shape per colour; badges are drawn in `labelColor`.
- [x] Regardless of settings: low disk space shows the warning glyph and "Low disk space" / „Wenig Speicherplatz“; progress-row errors show glyph + text; search hits are underlined and bold; invalid dialog fields show an error text.
- [x] Every row of the inventory has its non-colour signal in the VoiceOver label.
- [x] Verified by: ExplorerDesignTests/ItemBadgeTests, AppTests/DisplaySettingsSnapshotE2ETests.

### A11Y-G093 · Minimum contrast for secondary text and ghosted items (P1)
- [ ] Ghosted item names render at α 0.595 (≥ 4.5:1 on white and on #1E1E1E) while the icon renders at 50 %.
- [ ] With `accessibility.increaseTextContrast` = always (or automatic + Increase Contrast), secondary text reaches ≥ 4.5:1 (6.98:1 on white); the default light-mode 3.95:1 is recorded as a platform deviation in docs/FEATURES.md.
- [ ] VIEW-114 light-mode name colours reach ≥ 4.5:1 (#0040C0, #1A7F37); the light-mode capacity track border reaches 3:1 against the surroundings.
- [ ] Increase Contrast appearance values are measured on a machine with the setting on and recorded in the release record before release (docs/RELEASING.md).
- [ ] Verified by: ExplorerDesignTests/ContrastTokenTests, manual: measure with Increase Contrast on.

### A11Y-G094 · Invert Colours and colour filters for thumbnails and previews (P2)
- [x] Thumbnails and previews are never tinted or inverted by the app in Dark Mode.
- [x] The effect of `.accessibilityIgnoresInvertColors` on an `NSHostingView` thumbnail under Invert Colours on macOS 26/27 is recorded; the "Keep photos in original colours" option exists only if it works. Recorded on macOS 27.0.1 (26A434): the modifier has no effect (INSIGHTS.md A11Y-G094; ExplorerPreviewTests/ThumbnailViewsTests.invertColoursCannotBeIgnoredPerView fails when a macOS starts honouring it), so the option correctly does not exist; macOS 26 is recorded by running that test there (docs/RELEASING.md).
- [x] Documented as partially applicable in docs/FEATURES.md with the Mac alternative Dark Mode.
- [ ] Verified by: ExplorerDesignTests/ItemIconViewTests (thumbnailsLookTheSameInDarkMode), ExplorerPreviewTests/ThumbnailViewsTests (invertColoursCannotBeIgnoredPerView), manual: enable Invert Colours and a colour filter and inspect Gallery and the preview pane.

### A11Y-G100 · Animation inventory with Reduce Motion fallbacks (P1)
- [x] Every animation site in the inventory is registered with `Motion` and has a reduced variant (registry test fails for a site without one).
- [x] With Reduce Motion (system) or `accessibility.reduceMotion = always`: tab reorder repositions instantly, group collapse is instant, refresh inserts rows without animation, layout switch and icon zoom are instant, scroll-to-item has duration 0.
- [x] Direct-manipulation drags still track the pointer with Reduce Motion on.
- [ ] Verified by: ExplorerDesignTests/MotionRegistryTests, manual: walk the inventory table with Reduce Motion on.

### A11Y-G101 · Animated images, video autoplay and flashing lights (P2)
- [x] With Auto-play animated images off, a GIF/APNG preview and thumbnail show the first frame and a "Play" / „Wiedergeben“ button; on, they animate.
- [x] Selecting a video or audio file never starts playback; Space on the focused preview plays/pauses.
- [x] Gallery videos do not play on hover unless `navigation.gallery.playVideosOnHover` is on.
- [x] Verified by: ExplorerPreviewTests/AnimatedImagePreviewTests, ExplorerPreviewTests/MediaPreviewProviderTests.

### A11Y-G102 · Scroll bar preferences in custom scrolling surfaces (P1)
- [x] With Show scroll bars = Always, the tab strip shows permanent ◀ ▶ scroll buttons when overflowing and the Gallery scrubber is always visible; with Automatically they appear only on hover/overflow.
- [x] Changing the system setting while running re-tiles every scroll view and custom surface without relaunch; no code forces the overlay style.
- [x] Verified by: ExplorerDesignTests/ScrollerStyleTests, ExplorerChromeUITests/TabStripOverflowTests.

### A11Y-G103 · Overlay scrollers must not cover the last row or column (P1)
- [x] In every layout, after keyboard focus moves to the last item, its frame lies fully inside the visible rect not covered by scrollers, chrome, status bar or HUD, with Show scroll bars Always and Automatically.
- [x] Infotips for items near the bottom edge open above the item.
- [x] The bottom inset follows a live switch of the scroller style (legacy ↔ overlay), so the last row is not covered after *Show scroll bars* changes or a mouse is attached or removed.
- [x] Verified by: AppTests/LastItemVisibleE2ETests, ExplorerBrowserUITests/LastItemVisibleTests (both styles, each reached by a live switch from the other; 2026-12-01).

### A11Y-G110 · Pointer size scaling for drag labels, badges and cursors (P2)
- [x] With an injected pointer factor of 3.0, the drop label and count badge scale by 2.5 and the label's offset from the hotspot is 16 × 3 + 8 = 56 pt; with `accessibility.dragLabelSize = large` the factor is 2.5 even when the preference is unreadable.
- [x] A missing or malformed `mouseDriverCursorSize` yields factor 1.0 without error.
- [x] No custom cursor image exists in the app; the column divider uses `NSCursor.columnResize(directions:)`.
- [ ] At maximum system pointer size the drop label is fully visible next to the pointer (manual).
- [ ] Verified by: ExplorerDesignTests/DropDescriptionHUDTests, ExplorerSystemTests/AccessibilityPreferencesReaderTests, manual: A11Y-G135 pointer-size row.

### A11Y-G111 · Modifier-dependent drags at drop time and Sticky Keys (P1)
- [ ] For every modifier combination (none, ⌥, ⌘, ⇧, ⌥⌘) on same-volume and cross-volume drops, the label shown in `draggingUpdated` equals the operation performed in `performDragOperation`.
- [ ] Changing the modifier between the last update and the drop performs the operation of the modifiers at drop time.
- [ ] With `keyboard.alwaysAskOnDrop` on, every drop shows Move Here/Copy Here (default bold), Create Alias Here, Extract Here (archives only), Cancel; the menu is keyboard- and VoiceOver-operable.
- [ ] Sticky Keys latched and locked ⌥ during a drag are tested and the result is documented in the help (manual).
- [ ] Verified by: ExplorerModelTests/DropOperationResolverTests, manual: Sticky Keys drag procedure (docs/RELEASING.md).

### A11Y-G112 · Slow Keys, Mouse Keys and timing-sensitive input (P1)
- [x] The type-ahead timeout equals max(`accessibility.typeAheadDelay`, 3 × key repeat delay) and is ≥ 3 s with Slow Keys on (injected state).
- [x] Auto-repeated key events do not advance type-ahead.
- [x] Slow-click rename starts only for a second click on the name of the selected item between `doubleClickInterval` and `doubleClickInterval + 1.5 s`, never while Switch Control runs, never with `accessibility.renameByClickingName` off.
- [x] No code uses a hard-coded double-click interval (lint).
- [ ] Verified by: ExplorerBrowserUITests/TypeSelectControllerTests (theTimeoutFollowsTheSettingTheKeyRepeatDelayAndSlowKeys, autoRepeatedKeysDoNotAdvance), ExplorerBrowserUITests/SelectionControllerTests (aSlowSecondClickOnTheNameRenamesAndADoubleClickDoesNot, slowClickRenameRespectsTheSettingAndSwitchControl), the A11Y-G112 rule of scripts/lint.sh, manual: type-ahead with Slow Keys on.

### A11Y-G113 · Single-button and trackpad alternatives (P1)
- [x] ⌃-click opens the same context menu as a right-click on items, background, navigation-pane nodes, breadcrumb segments, tabs and headers.
- [x] ⌘-click on a navigation-pane node, breadcrumb segment, Home tile or tag and ⌘-double-click on a content folder open a new tab; no function requires the middle button.
- [x] Holding ⌃⌥ at the drop on a trackpad shows the drop menu.
- [x] The help page "Using a trackpad or one-button mouse" lists these alternatives in en.
- [x] Verified by: ExplorerBrowserUITests/SecondaryClickTests, AppTests/TabGesturesE2ETests.

### A11Y-G120 · Captions, subtitles and audio descriptions in previews (P1)
- [ ] A fixture movie with an embedded subtitle track shows captions in the preview pane when System Settings ▸ Accessibility ▸ Captions requests them, using the system caption style (manual).
- [x] The player shows the media-options button for assets with legible/audible alternatives; `appliesMediaSelectionCriteriaAutomatically` is true and `closedCaptionDisplayEnabled` is never set (code check).
- [x] On macOS 26.4+ the player context menu contains "Caption Settings…" / „Untertiteleinstellungen …“ and opens the system caption settings.
- [ ] Verified by: ExplorerPreviewTests/MediaPreviewProviderTests, manual: preview a captioned movie.

### A11Y-G121 · Visual equivalents for error beeps (P1)
- [x] Every code path that calls `NSSound.beep()` goes through `UserFeedback` with a non-empty message (lint: no direct `NSSound.beep()` elsewhere).
- [x] ⌘V with an empty clipboard shows "Nothing to paste" in the status bar for 2 s and posts the announcement; Back at the start of history does not beep.
- [ ] With "Flash the screen when an alert sound occurs" on, the invalid-character beep flashes the screen (manual).
- [ ] Verified by: ExplorerModelTests/UserFeedbackTests, ExplorerPreviewTests/PreviewFeedbackTests, manual: Flash Screen check (docs/RELEASING.md).

### A11Y-G122 · Image descriptions in previews (P2)
- [x] A fixture image with an embedded accessibility caption is labelled "Photo, <name>, “<caption>”" in the preview pane and Gallery; without a caption, the IPTC description, then the Finder comment is used.
- [x] Previews are `AXImage` elements (VoiceOver image description can act on them).
- [x] AI-generated descriptions (PANE-055) are labelled as generated.
- [x] Verified by: ExplorerPreviewTests/ImageDescriptionTests.

### A11Y-G130 · Automated accessibility audits per window state (P0)
- [ ] All 21 states run `performAccessibilityAudit(for: .all)` in en and de with zero issues other than logged `.dynamicType` issues.
- [ ] The fixture tree contains tagged, cut, hidden, locked, alias and long German-named items and is created in a temporary directory (no real user data touched).
- [ ] The suite runs in `make test` and CI fails on any unfiltered issue.
- [ ] Verified by: AppTests/AccessibilityAuditE2ETests.

### A11Y-G131 · Accessibility Inspector audit runs (P1)
- [ ] For each A11Y-G130 state, an Inspector audit result (0 issues or each justified) is attached to the release record for the release's macOS version (docs/RELEASING.md).
- [ ] The inspection pass confirms matching frames and no unlabelled groups for every element type of A11Y-G001 to A11Y-G018.
- [ ] Verified by: manual: Accessibility Inspector audit and inspection per state before release (docs/RELEASING.md).

### A11Y-G132 · Scripted VoiceOver walkthroughs (English and German) (P0)
- [ ] All twelve scripts pass in English with every expected phrase heard, nothing announced twice, no focus in an unlabelled element and "selected" spoken once per item.
- [ ] All twelve scripts pass with the system language German using the catalog's German phrases.
- [ ] Scripts with automatable steps compare the announcement log (and, where available, VoiceOver's last phrase) with the expected text.
- [ ] Verified by: AppTests/VoiceOverWalkthroughE2ETests, manual: run the twelve scripts with VoiceOver in en and de (docs/RELEASING.md).

### A11Y-G133 · Keyboard-only smoke test (P0)
- [ ] Rows K1–K34 pass in configurations (a) Keyboard navigation off, (b) on, (c) Full Keyboard Access on; the result table is recorded in the release record (docs/RELEASING.md, K1–K34 table).
- [ ] The automated tests use only key events: Tab/⇧Tab cycle, F6 cycle, copy/cut/paste/rename/delete/undo, tab/pin/column moves, Choose Details width, ⇧⌘M menus for list, tree, breadcrumb, tab, header and group header.
- [ ] Focus-ring screenshots per region match their references.
- [ ] Verified by: AppTests/KeyboardOnlyE2ETests, AppTests/FocusRingSnapshotE2ETests, manual: configuration (c) (docs/RELEASING.md).

### A11Y-G134 · Voice Control and Switch Control smoke tests (P1)
- [ ] All seven Voice Control steps pass in English (and in German where the German Voice Control language is available), results recorded in the release record with the macOS version.
- [ ] The Switch Control single-switch procedure (cut, paste, close tab, change a Properties attribute) passes without hover, drag or timed actions.
- [ ] The Accessibility Keyboard + Dwell procedure triggers no action by resting alone.
- [ ] Verified by: manual: A11Y-G134 procedures per release (docs/RELEASING.md).

### A11Y-G135 · Display-settings test matrix (P1)
- [ ] Screenshots exist for every automatable row (light/dark, app text size 225 % in German, app-level overrides) in `build/snapshots/a11y/`.
- [ ] Each system-setting row (Increase Contrast, Reduce Transparency, Show Borders, Reduce Highlighting Effects, DWC, Reduce Motion, largest system text size, Sidebar icon size Large, scroll bars Always, Invert Colours, colour filter, maximum pointer size, Zoom 8×) has pass/fail and a screenshot reference in the release record (docs/RELEASING.md, display settings).
- [ ] Verified by: AppTests/DisplaySettingsSnapshotE2ETests, manual: system-setting rows of the matrix (docs/RELEASING.md).

### A11Y-G136 · Accessibility unit and UI tests in CI (P0)
- [ ] Every suite listed in A11Y-G136 exists and runs in `make test`; removing any suite from the test plan fails the traceability check (§12.2).
- [ ] The gates are red when any of them fails: there is no CI service (decision D-81), so `make test` and `make lint` are the gates, run before every merge and on the release machine ([docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#quality-gates)).
- [ ] Verified by: `make test` and `make lint` (the release gates, D-81), ExplorerCoreTests/TraceabilityTests.

### A11Y-G140 · Settings ▸ Accessibility tab (P1)
- [x] Tab 8 "Accessibility" / „Bedienungshilfen“ shows the sections Text, VoiceOver, Keyboard and pointer, Motion with exactly the Appendix B §B.2.8 keys, labels (en/de) and defaults, and the "Open System Accessibility Settings…" button.
- [x] Every change applies immediately to all open windows; Restore Defaults asks for confirmation and resets every `accessibility.*` key only.
- [x] Every control's accessibility label equals its visible label, footnotes are the help, and Full Keyboard Access reaches every control.
- [x] The button opens System Settings at Accessibility.
- [x] Verified by: ExplorerDialogsUITests/AccessibilitySettingsPaneTests, ExplorerStoresTests/SettingsStoreTests.

### A11Y-G141 · Accessibility chapter in the help and documentation (P1)
- [ ] docs/USER_GUIDE.md contains the Accessibility chapter with the six pages and the accessibility statement of known limitations; Help ▸ MacExplorer Help and the Help menu search reach it.
- [ ] The keyboard page contains all K1–K34 rows and a shortcut reference generated from `CommandCatalog` (no hand-written shortcut differs from the catalog).
- [ ] The rendered help HTML has headings, alt text for every image and no information conveyed only by images.
- [ ] docs/FEATURES.md lists every A11Y-G ID with its status.
- [ ] Verified by: `make docs` (link and alt-text check), AppTests/HelpContentE2ETests (theShortcutReferenceListsEveryBoundCommand, everyAnnotatedShortcutIsTheCatalogChord, theKeyboardAlternativeRowsMatchTheCatalog, theAccessibilityChapterHasItsSixPagesAndTheStatement), manual: read the chapter with VoiceOver.

### Cross-area gates: performance and robustness (no own feature ID; §6.10.12)
- [ ] R1: No main-thread stall > 50 ms while opening a 100,000-item folder, scrolling it and querying its accessibility children (signpost measurement). Verified by: ExplorerBrowserUITests/AccessibilityPerformanceTests, AppTests/LargeFolderPerformanceE2ETests.
- [ ] R2: A 10,000-item local folder shows its first rows within 300 ms; sorting 100,000 items by name takes ≤ 250 ms off the main actor; an external change becomes visible within 300 ms with selection, focus and scroll position kept. Verified by: ExplorerFileSystemTests/DirectoryListerPerformanceTests, ExplorerCoreTests/ItemSorterTests.sortsHundredThousandItemsWithinTheBudget, AppTests/LargeFolderPerformanceE2ETests.
- [ ] R3: Sorting by a T2/T3 property shows "Reading details for N items…"; on a latency-injected network volume with > 1,000 items the app asks first; pending cells read "Calculating" to VoiceOver. Verified by: ExplorerModelTests/MetadataSchedulerTests (arrangementsReadEveryItemWithProgress, largeNetworkFoldersAskFirst, progressTexts), ExplorerBrowserUITests/ViewStateAccessibilityTests.aValueStillLoadingReadsCalculatingToVoiceOver.
- [ ] R4: With 2 s injected latency, navigation shows "Working on it…" after 300 ms, stays responsive, and ⌘./Esc cancel it; reading settings or the session never mounts a server. Verified by: AppTests/SlowVolumeE2ETests, ExplorerStoresTests/BookmarkResolverTests.pathsOnUnmountedVolumesAreReportedWithoutMounting.
- [ ] R5: 50 tabs open on distinct folders stay within the TABS-G11 watcher and file-descriptor budget (no EMFILE; tabs beyond the budget fall back as TABS-G11 specifies), and a simulated memory-pressure warning shrinks the thumbnail and icon caches below their byte limits (VIEWS-G282, VIEWS-G284). Verified by: ExplorerFileSystemTests/DirectoryWatchHubTests.manyFoldersStayWithinTheDescriptorBudget, ExplorerPreviewTests/ThumbnailServiceTests.memoryPressureTrimsTheCache, ExplorerPreviewTests/IconServiceTests.memoryPressureTrimsTheIconCache.
- [ ] R6: Injected I/O errors (EACCES, ENOSPC, ENOENT, EIO, timeout) during copy, move, rename, listing and search never crash; each shows a message naming the item and the reason with Try Again / Skip / Skip All / Cancel as applicable, and partial results are reported with exact counts. Verified by: ExplorerOperationsTests/ErrorRecoveryTests, AppTests/ErrorRobustnessE2ETests.
- [ ] R7: Every error of R6 is also announced at high priority and has a non-colour indicator. Verified by: ExplorerModelTests/OperationAnnouncementEventTests.partialAndFailedResults, AppTests/ErrorRobustnessE2ETests.

## 11. Comparing folders and files

### CMP-001 · Comparison tab for two folders or two files (P1)
- [x] Two folders or two files open in a comparison tab with title and breadcrumb; Up and Back keep the state of the folder comparison.
- [x] Swap Sides exchanges the sides; a comparison survives encoding for the session.
- [x] A missing item and a folder against a file show the reason.
- [x] Verified by: ExplorerModelTests/ComparisonModelTests, ExplorerCoreTests/ComparisonTreeTests, AppTests/ComparisonE2ETests.

### CMP-002 · Folder comparison: two trees side by side (P1)
- [x] Both trees are aligned by relative path, exact names first, then without case.
- [x] Differences are open at the start; links are not followed; hidden items follow the option.
- [x] Narrow sides drop the date, then the size.
- [x] Verified by: ExplorerFileSystemTests/FolderComparerTests, ExplorerCoreTests/ComparisonTreeTests, ExplorerBrowserUITests/ComparisonViewTests.

### CMP-003 · States of a pair (P1)
- [x] Same contents with another date count as the same; dates within 2 seconds count as equal.
- [x] A pair compared only by size and date is marked until its contents are known.
- [x] The state colours meet the contrast minimums.
- [x] Verified by: ExplorerCoreTests/ComparisonTreeTests, ExplorerDesignTests/ThemeContrastTests.

### CMP-004 · Filters with counts (P1)
- [x] Every chip shows its count; several filters combine; parents of matches stay visible.
- [x] A selection hidden by a filter is dropped.
- [x] Verified by: ExplorerModelTests/ComparisonModelTests, ExplorerCoreTests/ComparisonTreeTests, ExplorerBrowserUITests/ComparisonViewTests.

### CMP-005 · Content comparison with progress and cancel (P1)
- [x] Contents decide for files of the same size; unreadable files and folders are reported, never counted as the same.
- [x] Stopping ends the reading; a second run reuses the results of unchanged files.
- [x] Verified by: ExplorerFileSystemTests/FolderComparerTests, ExplorerModelTests/ComparisonModelTests.

### CMP-006 · Text comparison with aligned lines (P1)
- [x] Lines are aligned, changed parts highlighted, differences grouped and counted.
- [x] Large unrelated texts finish quickly.
- [x] Verified by: ExplorerCoreTests/TextComparisonTests, ExplorerBrowserUITests/ComparisonViewTests.

### CMP-007 · Comparison options (P1)
- [x] The text options apply without reading the files again; each option is a checked menu item and kept in the settings.
- [x] Verified by: ExplorerCoreTests/TextComparisonTests, ExplorerModelTests/ComparisonModelTests, ExplorerCommandsTests/CompareCommandsTests.

### CMP-008 · Copy to the other side with a preview (P1)
- [x] The preview names every change before several items are copied or anything is replaced; Cancel changes nothing.
- [x] Approved files are replaced without another question; a file that changed since is asked about.
- [x] Undo removes the new files and brings the replaced ones back.
- [x] Verified by: ExplorerDialogsUITests/ComparisonCopySheetTests, ExplorerCommandsTests/CompareCommandsTests, ExplorerOperationsTests/ApprovedReplacementTests, AppTests/ComparisonE2ETests.

### CMP-009 · Image comparison (P1)
- [x] Two images are shown as images, side by side or overlaid, with the result of the comparison.
- [x] Verified by: ExplorerModelTests/ComparisonModelTests, ExplorerBrowserUITests/ComparisonViewTests.

### CMP-010 · Byte comparison of other files (P1)
- [x] Other files show the result, the first differing place and the number of differing bytes; the rows are limited, the count is not.
- [x] Verified by: ExplorerFileSystemTests/FolderComparerTests, ExplorerModelTests/ComparisonModelTests, ExplorerBrowserUITests/ComparisonViewTests.

### CMP-011 · Ways to start a comparison (P1)
- [x] Two selected items, a remembered item and another tab start a comparison; a folder with a file is refused with the reason.
- [x] Verified by: ExplorerCommandsTests/CompareCommandsTests, AppTests/ComparisonE2ETests.

### CMP-012 · Differences and copying by keyboard (P1)
- [x] `⌥⌘↓`/`⌥⌘↑` go through the differences and open closed folders; arrow keys and `↩` work in the trees.
- [x] Verified by: ExplorerModelTests/ComparisonModelTests, ExplorerBrowserUITests/ComparisonViewTests, AppTests/ComparisonE2ETests.

### CMP-013 · Comparisons with VoiceOver (P1)
- [x] A pair and a text line are read as one sentence with their state.
- [x] Verified by: ExplorerBrowserUITests/ComparisonViewTests.

## 12. Automatic rules

### RULE-001 · Automatic Rules window with the list of rules (P1)
- [x] The command opens one window; without rules it shows the templates.
- [x] Rules are added, duplicated, deleted after a question and moved; a restart keeps them and their order.
- [x] A rule that cannot be read does not take the others along; unknown parts of a newer version are kept and keep the rule off.
- [x] Verified by: ExplorerDialogsUITests/RulesWindowTests, ExplorerStoresTests/RulesStoreTests, ExplorerCoreTests/RuleModelTests, ExplorerCommandsTests/RuleCommandsTests.

### RULE-002 · What starts a rule (P1)
- [x] A new item in the folder starts the rule; changes in subfolders only when they are included.
- [x] A schedule runs when its time has come, without a watcher, and catches up a missed time once.
- [x] Run Now works for a rule that is off.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerFileSystemTests/DirectoryWatcherTests, ExplorerCoreTests/RuleModelTests.

### RULE-003 · A rule as a sentence, with templates (P1)
- [x] Every template except the empty one is complete and uses the folder of Create Rule for This Folder….
- [x] A rule that is off is saved with each change; a rule that is on changes only with Apply Changes.
- [x] Every page lays out at the smallest window size in English and German.
- [x] Verified by: ExplorerDialogsUITests/RulesWindowTests, ExplorerCoreTests/RuleModelTests, ExplorerCommandsTests/RuleCommandsTests, AppTests/AutomaticRulesE2ETests.

### RULE-004 · Conditions (P1)
- [x] Kind, size, dates and ages, names without extension, several extensions and search text match like the search.
- [x] All, any and none combine; no condition means every item; an unfinished condition matches nothing.
- [x] Verified by: ExplorerCoreTests/RuleModelTests.

### RULE-005 · Actions (P1)
- [x] Actions run in order, each on the result of the one before; the rest does not run after a failure.
- [x] A script gets the path of the item as an argument; shortcuts and scripts have a time limit.
- [x] Placeholders never lead out of the target folder.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerCoreTests/RuleModelTests, ExplorerSystemTests/QuickActionServiceTests.

### RULE-006 · Taken names and no permanent deletion (P1)
- [x] Keep both, skip and replace do what they say without a question; a replaced item is in the Trash.
- [x] A failure is part of the outcome.
- [x] Verified by: ExplorerOperationsTests/UnattendedJobTests, ExplorerModelTests/RulesCenterTests.

### RULE-007 · Live preview, activity list and Undo (P1)
- [x] The preview lists the matching items and the name an item would get, and changes nothing.
- [x] Undo brings the item back, and the rule leaves it alone afterwards; the Undo of the app is not touched.
- [x] Clearing the activity keeps the rules.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerStoresTests/RulesStoreTests, AppTests/AutomaticRulesE2ETests.

### RULE-008 · New rules are off, existing items only on request (P1)
- [x] New, duplicated and imported rules are off.
- [x] Existing items stay unless the user includes them.
- [x] System folders, the Library and Trash folders are refused; cloud folders inside the Library are not.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerCoreTests/RuleModelTests, AppTests/AutomaticRulesE2ETests.

### RULE-009 · Protection against loops (P1)
- [x] Two rules that push an item back and forth stop after one round.
- [x] A rule that acts far too often pauses itself with a reason.
- [x] The memory of handled items has a limit.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerCoreTests/RuleModelTests.

### RULE-010 · Complete files, missing folders and running (P1)
- [x] Unfinished downloads are left out; a new item waits until it stops changing.
- [x] A missing folder pauses the rule, and it goes on when the folder is back.
- [ ] Nothing is watched before the start or without a rule that is on; tests and snapshots never start the rules.
- [ ] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerCoreTests/RuleModelTests, AppTests/AutomaticRulesE2ETests.

### RULE-011 · Export and import (P2)
- [x] Rules survive the way into a file and back and are off afterwards; a file without rules is explained.
- [x] Verified by: ExplorerModelTests/RulesCenterTests, ExplorerDialogsUITests/RulesWindowTests.

### RULE-012 · Rules by keyboard and with VoiceOver (P1)
- [ ] Every control has a label; new, duplicate, delete, move and apply have keys.
- [ ] Verified by: ExplorerDialogsUITests/RulesWindowTests, manual: go through the window with the keyboard and with VoiceOver.

### RULE-013 · Free up space in cloud folders (P1)
- [ ] The action works only in cloud folders; elsewhere the rule says so and cannot be turned on.
- [ ] After a move into the cloud the space is freed once the file is uploaded.
- [ ] The preview names the files that stay and why; files that stay write no activity line.
- [ ] A cloud that refuses is named in the list; Run Now tries again.
- [ ] Verified by: ExplorerCoreTests/RuleModelTests, ExplorerModelTests/CloudRulesTests.

### RULE-014 · Rules never download cloud-only files (P0)
- [ ] A cloud-only file is left alone by every rule until it is on this Mac, and the preview says so.
- [ ] Neither "contains" nor "does not contain" is true for a cloud-only file.
- [ ] Verified by: ExplorerCoreTests/RuleModelTests, ExplorerModelTests/CloudRulesTests.

## 13. Finding commands and folders

### PAL-001 · One field for commands, folders and settings (P1)
- [x] `⌥⌘P` and Go ▸ Find Command or Folder… open the panel over the active window; the same command closes it.
- [x] `⎋`, `⌘W`, a click outside and another app close it; the focus is where it was.
- [x] The groups are ordered by their best match and the line of keys fits the marked entry.
- [x] Verified by: ExplorerChromeUITests/CommandFinderPanelTests, ExplorerCommandsTests/CommandFinderCommandsTests, AppTests/CommandFinderE2ETests.

### PAL-002 · Entries and where they come from (P1)
- [x] Every action and toggle of the menu bar is listed once, with its menu, in both presets and languages.
- [x] Entries of filled menus run with their payload.
- [x] Folders, tabs, workspaces and settings are listed; the shown tab is not.
- [x] Verified by: ExplorerCoreTests/CommandFinderCatalogTests, ExplorerModelTests/CommandFinderModelTests, ExplorerCommandsTests/CommandFinderCommandsTests.

### PAL-003 · Tolerant matching in both languages (P1)
- [x] Word starts, initials, inner matches and single slips are found and rated in this order.
- [x] German and English names and Windows terms find a command in either language of the app.
- [x] The matched letters are marked, also after characters outside the BMP.
- [x] A key press over all entries stays within the budget.
- *Verification 2026-12-23:* the optimised code takes 0.4–2.8 ms per key press; the bound of the test only catches a wrong order of growth in Debug.
- [x] Verified by: ExplorerCoreTests/CommandFinderMatcherTests, ExplorerCoreTests/CommandFinderRankingTests, ExplorerCoreTests/CommandFinderCatalogTests.

### PAL-004 · Running a command from the panel (P1)
- [x] A command gets the selection and the folder of the moment before the panel opened.
- [x] Unavailable commands come last with their reason and cannot be run.
- [x] Verified by: ExplorerModelTests/CommandFinderModelTests, ExplorerCoreTests/CommandFinderRankingTests, ExplorerChromeUITests/CommandFinderPanelTests.

### PAL-005 · Folders, tabs, settings and typed paths (P1)
- [x] Folders open in the tab or in a new one, tabs in their window, favorites with their app.
- [x] Every setting of the window has an entry that leads to its row.
- [x] Typed paths complete like in the address bar and open through the address resolution.
- [x] The last entry hands the text to the search.
- [x] Verified by: ExplorerCommandsTests/CommandFinderCommandsTests, ExplorerModelTests/CommandFinderModelTests, ExplorerDialogsUITests/SettingsWindowTests, AppTests/CommandFinderE2ETests.

### PAL-006 · Recently and often used entries (P1)
- [x] Used entries are offered in the empty field and win against equally good matches only.
- [x] Nothing is recorded or offered while Save search history is off; the typed text is never stored.
- [x] Clear MacExplorer History removes the entries.
- [x] Verified by: ExplorerStoresTests/CommandUsageStoreTests, ExplorerStoresTests/SettingsTransferTests, ExplorerModelTests/CommandFinderModelTests.

### PAL-007 · Keyboard and VoiceOver in the panel (P1)
- [x] Arrow and Page keys move the mark, Return runs, the editing keys stay with the text.
- [x] `⌘⌫` and other shortcuts of the browser window do not pass through.
- [x] Each row reads as one sentence.
- [x] Verified by: ExplorerChromeUITests/CommandFinderPanelTests.

## 14. Servers

### SRV-001 · Servers in the navigation pane (P1)
- [ ] Groups, servers and ways in show in the user's order; without servers the section offers New Server….
- [ ] A click connects or opens the overview and the selection stays on the open folder; the arrow keys never connect.
- [ ] Folding a group is kept; the section can be hidden.
- [ ] Files drop only on a server or way in that is mounted; a drag never mounts anything.
- [ ] Verified by: ExplorerModelTests/ServerCenterTests, ExplorerModelTests/NavigationTreeModelTests, ExplorerChromeUITests/NavigationPaneServersTests.

### SRV-002 · Order, groups, names and removing (P1)
- [ ] Servers move within and between groups and groups among themselves, by dragging and by command.
- [ ] A new group is renamed in the pane; empty names change nothing.
- [ ] Removing asks, removes only the entry and leaves the overview of a removed group.
- [ ] Removing a group with servers offers to keep the servers without a group or to remove them too; ⌘Z brings back either.
- [ ] Verified by: ExplorerCoreTests/ServerListTests, ExplorerModelTests/ServerCenterTests, ExplorerCommandsTests/ServerCommandsTests, ExplorerChromeUITests/NavigationPaneServersTests.

### SRV-003 · Connecting (P1)
- [ ] Files mount and open in the tab; SMB without a share shows the shares of the computer.
- [ ] Terminal, Remote Desktop and Screen Sharing get address, user and port; an entry of `~/.ssh/config` is passed by its name.
- [ ] Host and user names that could be options or add lines never reach another app.
- [ ] Find Command or Folder… finds servers and connects.
- [ ] Verified by: ExplorerCommandsTests/ServerCommandsTests, ExplorerSystemTests/RemoteAccessLauncherTests, ExplorerModelTests/ServerCenterTests.

### SRV-004 · Overview of a group and of all servers (P1)
- [ ] The rows show name, address, status and a button per way in; all servers stand below their groups.
- [ ] Buttons, `↩`, double-click and the context menu connect over the right way in.
- [ ] Narrow windows keep every way in reachable and the status spoken.
- [ ] The file commands, sorting and Select All are off.
- [ ] Verified by: ExplorerBrowserUITests/ServersPageTests, ExplorerModelTests/ServerCenterTests, ExplorerCommandsTests/ServerCommandsTests.

### SRV-005 · Ways in (P1)
- [ ] Every kind has its usual port, address and app; the first one is the default.
- [ ] Kinds, systems and fields of a newer version survive reading, editing and writing.
- [ ] Verified by: ExplorerCoreTests/ServerListTests, ExplorerDialogsUITests/ServerEditorModelTests.

### SRV-006 · Editor for a server (P1)
- [ ] The system proposes the ways in until they are changed.
- [ ] Problems show below their field and keep the sheet open.
- [ ] Only the ways in that take a password have a field for it.
- [ ] Verified by: ExplorerDialogsUITests/ServerEditorModelTests, ExplorerDialogsUITests/ServerSheetsTests.

### SRV-007 · Addresses fill in the fields (P1)
- [ ] Links, UNC paths, `user@host`, ports and IPv6 are taken apart.
- [ ] A password in an address is never kept.
- [ ] Verified by: ExplorerCoreTests/ServerAddressParserTests, ExplorerDialogsUITests/ServerEditorModelTests.

### SRV-008 · Whether a server answers (P1)
- [ ] A check runs on opening, on showing an overview and on Check Again, never by itself.
- [ ] A closed port, no answer, an unknown name and denied Local Network access read differently.
- [ ] Entries of `~/.ssh/config` are never checked and show Unknown.
- [ ] Connecting does not wait; a failure names the likely reason.
- [ ] (manual) With Local Network access turned off the overview says so.
- [ ] Verified by: ExplorerCoreTests/ServerStatusTests, ExplorerSystemTests/ServerProberTests, ExplorerModelTests/ServerCenterTests, ExplorerBrowserUITests/ServersPageTests, ExplorerCommandsTests/ServerCommandsTests.

### SRV-009 · Taking over servers (P1)
- [ ] A computer and a mounted share open the editor with address, system and ways in.
- [ ] Connect to Server… keeps an address only when asked, and once.
- [ ] The import lists hosts, not patterns, follows includes without going in circles, and never changes the file.
- [ ] Verified by: ExplorerCommandsTests/ServerCommandsTests, ExplorerCoreTests/SSHConfigParserTests, ExplorerDialogsUITests/ServerSheetsTests.

### SRV-010 · Undo, saving and transfer (P1)
- [ ] Every change can be undone and redone without touching other entries.
- [ ] The list survives a restart; an unreadable entry does not take the others along.
- [ ] Export and import carry the list; merging keeps existing entries.
- [ ] Verified by: ExplorerStoresTests/ServerListStoreTests, ExplorerStoresTests/SettingsTransferTests, ExplorerModelTests/ServerCenterTests, ExplorerCoreTests/ServerListTests.

### SRV-011 · Saved passwords (P1)
- [ ] A typed password is in the keychain after Save and signs in without a dialog; Cancel saves nothing.
- [ ] A saved password is never shown, and is not used for another user, server, port or kind.
- [ ] A refused password leads to the dialog of macOS and a message; an unreachable server asks nothing.
- [ ] Reconnecting mapped drives uses a saved password, once per round.
- [ ] Terminal answers only the password question of the named login, once; no script, argument or environment variable holds the password.
- [ ] Removing a server or login deletes its password unless another server uses it; the list, the export and the log never hold one.
- [ ] (manual) SMB, WebDAV and SSH sign in to a real server with a saved password, and after a changed password ask again.
- [ ] Verified by: ExplorerCoreTests/ServerPasswordTests, ExplorerSystemTests/NetworkMounterTests, ExplorerSystemTests/NetworkReconnectorTests, ExplorerSystemTests/SSHPasswordSessionTests, ExplorerCommandsTests/ServerCommandsTests, ExplorerCommandsTests/NetworkCommandsTests, ExplorerDialogsUITests/ServerEditorModelTests, ExplorerDialogsUITests/ServerSheetsTests.
