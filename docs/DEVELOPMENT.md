# Development

How to build, run, test and release MacExplorer, and how to extend it without breaking its
rules. Read [ARCHITECTURE.md](ARCHITECTURE.md) first for the big picture, and
[INSIGHTS.md](../INSIGHTS.md) for pitfalls that cost time before.

## Contents

- [Requirements](#requirements)
- [First build](#first-build)
- [Make targets](#make-targets)
- [Scripts](#scripts)
- [The Xcode project](#the-xcode-project)
- [Testing](#testing)
- [Snapshot mode and screenshots](#snapshot-mode-and-screenshots)
- [Debugging](#debugging)
- [Parallel workspaces](#parallel-workspaces)
- [Cleaning up a development Mac](#cleaning-up-a-development-mac)
- [Adding a command](#adding-a-command)
- [Adding a setting](#adding-a-setting)
- [Adding a user-facing string](#adding-a-user-facing-string)
- [Other extension points](#other-extension-points)
- [Lint rules](#lint-rules)
- [Code style](#code-style)
- [Feature IDs and traceability](#feature-ids-and-traceability)
- [Documentation](#documentation)
- [Release process](#release-process)

## Requirements

| Tool | Notes |
|---|---|
| macOS 26 or later | The app's deployment target is macOS 26.0. |
| Xcode 26 or later | Swift 6.2 or later (the packages use `swift-tools-version:6.2`). Icon Composer, which ships with Xcode 26, is needed only for `make icon`. |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | Generates `MacExplorer.xcodeproj` from `project.yml`: `brew install xcodegen`. |

The app has no other dependencies: no package manager downloads, no third-party code. It uses only
Apple frameworks and tools that ship with macOS.

## First build

```sh
brew install xcodegen      # once
make debug                 # Debug build (arm64) → build/Products.noindex/MacExplorer.app
make run                   # Debug build, then open it
make test                  # every test suite
```

macOS remembers privacy permissions (Full Disk Access, Desktop, Documents, Downloads, Local
Network) per code signature. An ad hoc signed app gets a new signature with every build, so
macOS asks again after each rebuild. To avoid that, create a stable self-signed identity once:

```sh
make signing-identity      # creates "MacExplorer Local Signing" in your login keychain
```

`scripts/build.sh` and `scripts/make-dmg.sh` use this identity automatically when it exists and
fall back to ad hoc signing otherwise.

## Make targets

| Command | What it does |
|---|---|
| `make` | `make build test`. |
| `make help` | Lists the common targets. |
| `make project` | Runs `xcodegen generate` (the build and test scripts do this themselves). |
| `make build` | Runs the localization release gate, then a Release build, universal (arm64 + x86_64), hardened runtime → `build/Products.noindex/MacExplorer.app`. Full log: `build/xcodebuild.log`. |
| `make debug` | Debug build, arm64 only → `build/Products.noindex/MacExplorer.app`. |
| `make run` | `make debug`, then opens the app. |
| `make test` | First checks that every test suite named in a CHECK.md *Verified by* line exists (`swift scripts/traceability.swift --suites`, exceptions in `scripts/verified-by-allowlist.txt`), then runs all package test bundles and the hosted app tests in one `xcodebuild` run. Log: `build/test.log`. |
| `make test-<Package>` | The tests of one package, for example `make test-ExplorerCore`. |
| `make test-app` | Only the hosted app tests (`MacExplorerTests`). |
| `make perf` | The Performance test plan (VIEWS-G286) in the Release-based Performance configuration, configuration *Reference machine* only; the plan selects its tests by the `.performance` tag. Run it alone on an idle machine. DerivedData: `build/dd.noindex/Performance`. |
| `make lint` | Static checks: localization, forbidden patterns, traceability, layering ([Lint rules](#lint-rules)). |
| `make l10n-check` | The localization gate on its own ([LOCALIZATION.md](LOCALIZATION.md#quality-gates)). |
| `make install` | `make build`, then installs to `/Applications` (or `PREFIX=…`, for example `make install PREFIX=~/Applications`), quitting a running copy first and registering the app with Launch Services. Falls back to `~/Applications` when the folder is not writable. |
| `make install-cli` | Installs the `mxopen` command to `/usr/local/bin` (`CLI_PREFIX=…` to change). The app also bundles it as `Contents/Resources/mxopen`. |
| `make uninstall` | Resets the integration of every installed copy with the app's own `--reset-integration` (restores Finder as the default file manager, removes the login item), then removes it from `/Applications` (or `PREFIX`) and `~/Applications`, and removes `mxopen` from `CLI_PREFIX` when it is MacExplorer's script. `make uninstall PURGE=1` also removes settings, data, caches, logs and temporary files. |
| `make uninstall-cli` | Removes only `$CLI_PREFIX/mxopen`, and only when its header shows it is MacExplorer's script (another program of that name stays). Without write access it prints the `sudo rm` command. |
| `make dmg` | `make build`, then `build/MacExplorer-<version>.dmg` (drag-to-Applications layout, verified with `hdiutil verify`): a test image without a Developer ID signature or notarization ([RELEASING.md](RELEASING.md)). |
| `make bump VERSION=x.y.z` | The next version and build number in `project.yml` and the release-notes skeleton in `CHANGELOG.md` (`BUILD=…`, `DRY_RUN=1`). |
| `make snapshots` | `make debug`, then renders Documents, Downloads and Pictures in five layouts (Details, Large icons, List, Tiles, Content) plus the special pages, light and dark, English and German, into `build/snapshots/`. `LAYOUTS="extraLargeIcons mediumIcons smallIcons"` renders the other three layouts. |
| `make docs` | Regenerates the generated parts of `docs/KEYBOARD_SHORTCUTS.md` and `docs/FEATURES.md` and the area pages in `docs/features/`, renders the product documentation to HTML in `build/docs/` and fails on broken links and on images without alternative text (A11Y-G141). `SCREENSHOTS=1 make docs` re-renders `docs/images/` first. See [Documentation](#documentation). |
| `make icon` | Compiles `App/Resources/AppIcon.icon` with actool (fails on warnings), renders previews to `build/icon/` and refreshes `docs/images/app-icon.png`. |
| `make logs` | Streams the app's log (`subsystem == "de.macexplorer"`). |
| `make signing-identity` | Creates the optional local signing identity. |
| `make reset-dev` | Lists stale Launch Services records of build copies; `APPLY=1` removes them ([Cleaning up a development Mac](#cleaning-up-a-development-mac)). |
| `make clean` | Removes `build/` and the generated Xcode project. |

`make debug`, `make snapshots` and `make build` all write `build/Products.noindex/MacExplorer.app`; the last one
wins. Rebuild with `make build` before `make install` or `make dmg` (both do it for you).

Every folder below `build/` that holds a copy of the app ends in `.noindex` (`Products.noindex`,
`DerivedData.noindex`, `dd.noindex`, `dmg-staging.noindex`,
`workspaces.noindex`). Spotlight skips such folders, so Spotlight only finds the installed copy in
Applications (`make install`), however many builds there are. A `.metadata_never_index` file in a
folder does not do this on macOS 27.

## Scripts

| Script | Purpose |
|---|---|
| `scripts/build.sh` | Generates the project and builds the app (`CONFIG=Debug` for Debug). A Release build first runs `swift scripts/l10n-check.swift --release` and stops when it fails. Re-signs only the final app. |
| `scripts/test.sh` | Runs all tests, or one package per argument (`scripts/test.sh ExplorerCore ExplorerModel`). `ONLY=<target/suite>` passes `-only-testing` to the app scheme. |
| `scripts/install.sh`, `scripts/uninstall.sh` | Install and uninstall (used by `make install`, `make uninstall` and, with `--cli-only`, `make uninstall-cli`). |
| `scripts/make-dmg.sh` | Builds the DMG. `SKIP_BUILD=1` reuses the existing build; `DMG_LAYOUT=0` skips the Finder window layout step (no Apple Events needed). |
| `scripts/dmg-background.swift`, `scripts/export-app-icon.swift` | Render the DMG background and export the app icon (DMG volume icon, `docs/images/app-icon.png`). |
| `scripts/render-icon.sh` | `make icon`. |
| `scripts/snapshots.sh` | `make snapshots`; filter with `LOCATIONS`, `LAYOUTS`, `PAGES`, `APPEARANCES`, `LANGUAGES`. |
| `scripts/docs-screenshots.sh` | Renders the documentation screenshots into `docs/images/`; `ONLY="home-light …"` for some, `OUT=…` for another folder. |
| `scripts/lint.sh`, `scripts/l10n-check.swift`, `scripts/traceability.swift` | The quality gates. |
| `scripts/render-docs.sh`, `scripts/docs/DocsExport/` | `make docs` and its Swift tools (`docs-export` generates documents from ExplorerCore's catalogs, `docs-site` renders HTML and checks links). |
| `scripts/extract-system-terms.py` | Extracts Finder and other system terms for the terminology check ([LOCALIZATION.md](LOCALIZATION.md#finder-and-macos-strings)). |
| `scripts/xcfilter.sh` | Filters `xcodebuild` output to errors, warnings and test results. |
| `scripts/create-signing-identity.sh` | `make signing-identity`. |
| `scripts/bump-version.sh` | `make bump`; `--mark-released DATE` dates the version's changelog entries. `--root DIR` works on a copy. |
| `scripts/dev/workspace.sh` | Private working copies for parallel work ([Parallel workspaces](#parallel-workspaces)). |
| `scripts/dev/refresh-resource-bundles.sh` | Deletes stale package resource bundles in DerivedData (called by the build and test scripts). |
| `scripts/dev/merge-xcstrings.py` | Three-way merge of String Catalogs (used by `workspace.sh merge`). |
| `scripts/dev/reset-dev.sh` | `make reset-dev` ([Cleaning up a development Mac](#cleaning-up-a-development-mac)). |
| `scripts/dev/tick-checklist.py` | Ticks the CHECK.md feature criteria proven by the latest audit verdict (`build/audit/round*-*.md`) and a test result (`--xcresult`, a bundle or its xcresulttool JSON export); manual criteria stay open. Dry run without `--write`. |

The scripts call `/usr/bin/grep` explicitly, because interactive shells may alias `grep` to
another tool.

## The Xcode project

`project.yml` is the project definition. `MacExplorer.xcodeproj` is generated (and ignored);
never edit it by hand. Version numbers, Info.plist keys, the Services menu, document types,
usage descriptions and the test plans all live in `project.yml`.

The app target links the 14 packages under `Packages/`; each package has its own `Package.swift`
with a library product of the package's name and a test target `<Package>Tests`. You can open a
single package in Xcode, but build and test through the scripts (see below).

## Testing

### Running tests

| Goal | Command |
|---|---|
| Everything (package tests and hosted app tests) | `make test` |
| One package (own DerivedData in `build/dd.noindex/<Package>`, so several can run in parallel) | `make test-ExplorerCore` or `scripts/test.sh ExplorerCore` |
| One suite or test in the app scheme | `ONLY="ExplorerCoreTests/SorterTests" scripts/test.sh` |
| The hosted app tests only | `make test-app` |
| Localization matrix (English, German, German double length, pseudo accented, fallback French) | `xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer -destination 'platform=macOS,arch=arm64' -testPlan Localization test` |
| Performance budgets | `make perf` (the `MacExplorerPerformance` scheme with `-testPlan Performance`; `MACEXPLORER_PERF_TOLERANCE` scales the budgets on machines other than the reference machine; the committed baselines in `AppTests/TestPlans/PerformanceBaselines.json` are compared only in this plan) |
| Launch Services read-back (someone must answer the system's confirmation prompts) | `TEST_RUNNER_MACEXPLORER_LAUNCH_SERVICES_TESTS=1 ONLY=MacExplorerTests/AppE2E/OpenWithE2ETests scripts/test.sh` |
| The 100,000-item UI fixtures | `TEST_RUNNER_MACEXPLORER_LARGE_UI_FIXTURES=1 scripts/test.sh ExplorerBrowserUI` |

**Always test through `xcodebuild`** (the scripts do). `swift build` and `swift test` copy
String Catalogs into the resource bundle without compiling them, so every localized string
resolves to its key and localization tests fail.

The logs are in `build/test.log` and `build/test-<Package>.log`; the scripts print a filtered
summary.

### Quality gates

The gates are the make targets (decision D-81 in [PLAN.md](../PLAN.md)). The CI workflow
(`.github/workflows/ci.yml`) runs `make lint` and `make l10n-check` for every push to `main` and
every pull request, which takes about a minute. `make build` and `make test-ci` take 20 to 40 minutes
on a hosted runner, so they run only when you start the workflow by hand (**Actions ▸ CI ▸ Run
workflow**, both are ticked by default). `make test-ci` runs the CI test plan
(`AppTests/TestPlans/CI.xctestplan`): the tests of the service packages, Model, Commands and
TestSupport, without coverage, without the 100,000-item fixtures and with relaxed time budgets. The
UI packages and the hosted app tests need a foreground window session and an idle machine, which a
hosted runner does not offer, so `make test` stays a local gate: run it before you open a pull
request that touches the UI, and before every release.

| Gate | Fails on |
|---|---|
| `make lint` | missing or inconsistent localizations, forbidden patterns (`print`, `try!`, unlocalized UI text), layering violations, traceability gaps between research, specification and CHECK.md, and *Verified by* suites that do not exist |
| `make test` | any failing package or hosted test; it first runs `swift scripts/traceability.swift --suites`, which fails when a suite named in CHECK.md (including every A11Y-G136 accessibility suite) is missing or not in the default test plan |
| `make docs` (before a release) | out-of-date generated documents, broken links and images without alternative text |
| `swift scripts/l10n-check.swift --release` (before a release) | unverified Windows-verbatim glossary terms |
| `make perf` (before a release, idle reference machine) | performance budgets of the Performance plan (VIEWS-G286); the misses accepted for 1.0 are listed in [TROUBLESHOOTING.md](TROUBLESHOOTING.md#known-limitations) |

A failing gate blocks the merge or the release. A few wall-clock timing tests are sensitive to
machine load (see [Known limitations](TROUBLESHOOTING.md#known-limitations)): when one fails
while other builds or test runs are busy, run it alone once (`ONLY=…/<Suite>/<test>()`, with the
parentheses) before treating it as a regression.

### Rules for tests

- Tests use **Swift Testing** (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`).
- Use **`ExplorerTestSupport`**:

  | Helper | Use |
  |---|---|
  | `TemporaryDirectory` | A fresh folder per test with builders for files, folders, symbolic links, aliases, hidden and locked items, permissions and dates. Removed afterwards. |
  | `Fixtures` | Generated images, PDFs, ZIP and other archives, and a helper to run command-line tools. |
  | `eventually`, `eventuallyOnMain` | Poll an asynchronous condition with a timeout instead of sleeping. |
  | `TestPasteboard` | A private, uniquely named `NSPasteboard`. |
  | `TimeBudget`, `expectWithinBudget(_:budget:hardLimit:_:)` | Time budgets with a hard limit: on a busy machine (1-minute load above the performance cores) an overrun of the budget is an intermittent known issue, the hard limit always fails. |

- **Never touch the user's real data.** No test reads or writes the real home folders, Trash,
  settings, session, history or the general pasteboard. Every service takes injectable roots,
  stores take their directory, settings use private `UserDefaults` suites, and the Trash has a
  fake root in tests.
- **Never change system defaults** (default folder handler, `NSFileViewer`, login items, global
  shortcuts) from tests or scripts. Only the user triggers them in the app.
- **Do not depend on the machine's language.** The development machine may run in German. Force
  a language with `LocalizationOverride.withLanguage("en") { … }` (task-local, safe in parallel
  tests) and create long-lived fixtures inside that scope, or assert keys and structure.
- Blocking helpers use private serial dispatch queues, not `DispatchQueue.global()`: under the
  load of a full test run, global queues do not overcommit and work stalls.
- Model and UI tests use the test doubles of the packages' test-support targets:
  `ExplorerModelTestSupport` (fake services, `FakeLocationProvider`, `ModelTestHarness`,
  `RecordingDialogPresenter`), `ExplorerDialogsUITestSupport` (`RecordingDialogHost`) and
  `ExplorerDesignTestSupport` (`ViewSnapshot`). Only test targets depend on them; the hosted
  `MacExplorerTests` bundle compiles their sources itself (`project.yml`), because linking the
  products would put a second copy of every package next to the app's own. A package with a second
  library product is tested through its `<Package>-Package` scheme, which `scripts/test.sh` picks.
  Production code never uses a test double.
- Tests that run AppKit's own event loops (menu tracking) run exclusively behind their package's
  concurrency gate; a suite nested in a gated suite must not repeat `.limitedConcurrency` (each case
  would take two slots and can deadlock behind an exclusive waiter).

### Hosted app tests

`AppTests/` builds the `MacExplorerTests` bundle with the app as test host (`TEST_HOST`), so the
tests run inside the real app process with real windows. Each test builds its own
`AppEnvironment` from `AppConfiguration.testing(…)` on temporary roots: a temporary home folder,
store directory, settings suite and pasteboard. Key events are sent through `NSApp.sendEvent`, so
menu key equivalents and the key binding registry are exercised end to end; conflict and other
dialogs are answered by test presenters.

The suites cover the P0 flows (cut, copy and paste, the address bar, tabs, the preview pane),
navigation, search, rename and delete, session restore, menus and shortcuts, localization,
accessibility audits and the performance budgets. There is no XCUITest target (decision D-43).

## Snapshot mode and screenshots

The snapshot mode and the `-MXTest…` launch arguments exist only in builds without the
`DISTRIBUTION` compilation condition, which covers every build of the make targets (`make debug`,
`make build`, `make perf`, `make dmg`) unless you pass `DISTRIBUTION=1` (Release only, for builds you
publish: `DISTRIBUTION=1 make dmg`).

The app can render its main window into PNG files and quit. It then runs on a temporary fixture
home for a user named "alex" with neutral sample files, pictures, a tagged file, a favorite and
recent items, default settings, and no discovery, Spotlight or access to your own files,
settings, history or pasteboard.

| Argument | Meaning |
|---|---|
| `--snapshot <dir>` | Render into this folder and quit. |
| `--snapshot-location <name or path>` | A folder of the fixture home (`Documents`) or a virtual location: `home`, `thismac`, `network`, `trash`, `gallery`, `libraries`, `alltags`, `applications`, `utilities`. |
| `--snapshot-layout <layout>` | `extraLargeIcons`, `largeIcons`, `mediumIcons`, `smallIcons`, `list`, `details`, `tiles` or `content`. |
| `--snapshot-appearance light\|dark` | The appearance. |
| `--snapshot-name <name>` | The file name stem. |
| `--snapshot-width <pt>` | The content width (default 1180 pt). |
| `--snapshot-pane details\|preview` | Show the details or preview pane. |
| `--snapshot-select <name>` | Select an item, so the panes show it. |
| `--snapshot-state <state>` | Bring the window into a state first: `two-folders`, `workspaces`, `comparison`, `comparison-text`, `disk-space`, `largest-files`, `duplicates`, `address-edit`, `details-grouped`, `details-descending`, `home-collapsed` or `rename-invalid`. `SnapshotStateFixture.swift` holds the extra sample files of the first seven. |
| `--snapshot-dialog <dialog>` | Also render a dialog, such as `properties`, `settings` or `conflicts` (all values: `SnapshotDialog` in `LaunchArguments.swift`). |
| `--snapshot-tabs <n>` | Open this many tabs at the location. |
| `--snapshot-scale <n>` | Open the window on a display with this backing scale (2 for a Retina display) instead of the main display; without such a display nothing is rendered. |

Add `-MacExplorerLanguage de -AppleLanguages "(de)"` for German. Example:

```sh
build/Products.noindex/MacExplorer.app/Contents/MacOS/MacExplorer --snapshot build/review \
  --snapshot-location Documents --snapshot-layout tiles --snapshot-appearance dark
```

- `make snapshots` renders the review matrix into `build/snapshots/`: Documents, Downloads and
  Pictures in five layouts (Details, Large icons, List, Tiles, Content) plus the pages Home, This
  Mac, Gallery, Network, Trash, Libraries and All Tags, light and dark, English and German.
  `LAYOUTS="extraLargeIcons mediumIcons smallIcons"` renders the other three layouts.
- `scripts/docs-screenshots.sh` renders the documentation screenshots into `docs/images/` from
  the existing build. It needs a Retina display that is connected and awake (`--snapshot-scale 2`).
  `ONLY="home-light two-folders-dark"` renders some of them, `OUT=build/docs-images` renders into
  another folder for a review. Look at every image before you commit it: apps installed on your Mac
  can change the document icons, and the accent color of your Mac colors the folders. The website
  uses smaller copies ([site/README.md](../site/README.md)).

## Debugging

| Tool | How |
|---|---|
| Log stream | `make logs`, or Console.app filtered by the subsystem `de.macexplorer`. Categories: `app`, `ui`, `nav`, `fs`, `ops`, `search`, `preview`, `system`, `stores`. |
| Debug menu | Open the Help menu while holding ⌥ Option, or launch with `--debug-menu`: *Render Window Snapshot*, *Dump Model State*, *Performance HUD*, *Reset All Settings…*. |
| Force the UI language | Launch with `-MacExplorerLanguage de` (MacExplorer's own strings) and `-AppleLanguages "(de)"` (system strings). |
| Override a setting for one run | Launch with `-<settings key> <value>`, for example `-general.tabs.alwaysShowTabBar NO`. These arguments are never stored. |
| Reset settings | `--reset-settings` resets the default selection of *Reset All Settings* and relaunches. |
| Ignore saved window state | The Debug scheme passes `-ApplePersistenceIgnoreState YES`. |
| Diagnostics bundle | *Help ▸ Collect Diagnostics…* writes a ZIP with logs, crash reports and redacted settings to the Desktop. |

Run the app from Xcode by opening the generated project (`make project`) and choosing the
`MacExplorer` scheme.

## Parallel workspaces

Several people (or agents) working inside the same package at once should not share a `build/`
folder. `scripts/dev/workspace.sh` creates private copies:

```sh
scripts/dev/workspace.sh create my-change       # prints the path of the copy
scripts/dev/workspace.sh diff my-change         # A/M/D list against the baseline
scripts/dev/workspace.sh merge my-change Packages/ExplorerModel   # copy changes back
scripts/dev/workspace.sh remove my-change
```

Workspaces live in `build/workspaces.noindex/<name>` with a pristine baseline next to them. `merge` only
copies changes under the paths you name and merges String Catalogs key by key.

## Cleaning up a development Mac

Every build copy (`build/DerivedData.noindex`, `build/dd.noindex/<package>`,
`build/dmg-staging.noindex`, the workspaces) registers the bundle identifier `de.macexplorer.MacExplorer` with
Launch Services. Old registrations make the Dock, Finder and *Open With* show stale icons or open an
outdated build.

```sh
make reset-dev                  # lists the stale records (dry run)
make reset-dev APPLY=1          # unregisters them with lsregister -u
scripts/dev/reset-dev.sh --apply --all   # also build/Products.noindex/MacExplorer.app
```

`scripts/dev/reset-dev.sh` reads `lsregister -dump` and touches only `MacExplorer.app` records below
this repository's `build/` folder; installed copies stay registered. It never touches the default
folder handler, `NSFileViewer` or other system settings.

## Adding a command

Every user action is a command (see [ARCHITECTURE.md](ARCHITECTURE.md#command-system)). To add
one (here a made-up `edit.copyChecksum`):

1. **Specify it.** Add the row to [Appendix A](plan/appendix-a-commands.md) (ID, English and
   German title, SF Symbol, shortcuts of both presets, Windows shortcut, feature IDs) and, if it
   implements a new feature, the feature entry in `docs/plan/features/` (one file per area, for
   example [01-nav.md](plan/features/01-nav.md)) and
   [CHECK.md](../CHECK.md).
2. **Declare the ID** in `Packages/ExplorerCore/Sources/ExplorerCore/Commands/CommandID+Catalog.swift`.
3. **Describe it** with a `CommandDescriptor` in `CommandCatalog+Descriptors.swift`: kind, symbol
   name, feature IDs, `titleKeys` declared with `locKey("command.edit.copyChecksum.title")`, and
   the Windows shortcut if there is one.
4. **Add the title** to `ExplorerCore.xcstrings` in English and German (see
   [LOCALIZATION.md](LOCALIZATION.md)).
5. **Bind keys** in `KeyBindingPreset+Data.swift`. Both presets are complete: add an entry to the
   Windows table, `[]` if the command has no default shortcut, and a Finder-preset difference
   only when it differs. Never assign ⌃ Control + digit (Mission Control uses it), and avoid
   chords the system reserves (`ReservedChords.swift`).
6. **Place it** in `MenuLayout+MenuBar.swift` (every command must be reachable from the menu bar),
   and where it belongs in `ContextMenuLayout+Targets.swift` and `CommandBarLayout.swift`.
7. **Implement it** in the matching handler in
   `Packages/ExplorerCommands/Sources/ExplorerCommands/Handlers/`: add the ID to `commandIDs`,
   return its state from `state(for:in:)` (cheap, no file-system or pasteboard reads) and do the
   work in `perform(_:in:)` through the model, the services and the UI contracts. A new area gets
   its own handler type, listed in `ExplorerCommandHandlers.makeHandlers(environment:)`.
8. **Test it**: ExplorerCore's catalog tests check IDs, titles, symbols, presets and layouts;
   add handler tests in `ExplorerCommandsTests` (state in representative contexts, side effects
   on temporary folders) and an end-to-end test in `AppTests` for P0 flows.

## Adding a setting

1. **Specify it** in [Appendix B](plan/appendix-b-settings.md) (key, type, default, Windows
   equivalent, labels, Settings tab).
2. **Declare the key** in `Packages/ExplorerCore/Sources/ExplorerCore/State/Settings/AppSettings+Keys.swift`:
   `SettingKey<Type>("area.name", default: …)`. Keys are storage identifiers; renaming one later
   needs a migration step in `SettingsMigration.swift`.
3. **Describe it** in `SettingsCatalog.swift` (value type, range, feature IDs), and add a typed
   accessor to the matching section in `AppSettings+Accessors.swift`. Enumerations go to
   `AppSettings+Types.swift`.
4. **Show it** in the Settings window: a `SettingsRow` in
   `Packages/ExplorerDialogsUI/Sources/ExplorerDialogsUI/Settings/SettingsLayout.swift` and its
   label (and value titles for pop-up menus) in `SettingsStrings.swift`, with English and German
   values in `ExplorerDialogsUI.xcstrings`.
5. **Read it** where it applies, through `app.settings` (ExplorerModel). The model re-reads
   settings through Observation, so changes apply without relaunch.
6. **Test it**: ExplorerCore's settings tests check the catalog and coding; add behavior tests
   where the setting is used.

## Adding a user-facing string

1. Call the package's own helper with a semantic key: `loc("ops.conflict.title")`, or
   `loc("status.items \(count)")` for a count (the key in the catalog is `status.items %lld`).
2. Add the key to the package's catalog `Sources/<Package>/Resources/<Package>.xcstrings` with
   an English **and** a German value in the same change. Counts need plural variations.
3. Follow the terminology and style rules in [LOCALIZATION.md](LOCALIZATION.md).
4. Run `make l10n-check`.

Keys stored in tables are declared with `locKey("…")` and resolved with `locDynamic(_:)`.

## Other extension points

| To add | Where |
|---|---|
| A column or property | `PropertyKey` and `PropertyCatalog` in ExplorerCore (title key, value type, width, alignment, sort, group and filter behavior, Spotlight attribute), the value source (ExplorerFileSystem `FileItemFactory` or ExplorerSearch `MetadataProvider`), and [Appendix C](plan/appendix-c-properties.md). |
| A preview renderer | A type conforming to `PreviewProvider` in ExplorerPreview (`canPreview(_:)` must be cheap; `prepare(_:context:)` loads off the main actor and returns a `PreviewContent`), inserted at the right priority in `PreviewProviderRegistry.standard(_:)`. |
| A location type | A `Location` case in ExplorerCore and a `LocationProvider` in ExplorerModel that streams `LocationEvent`s through a `LocationSession`, registered with `appModel.locationProviders.register(_:priority:)`. Sorting, grouping, filters, selection, history and tabs then work unchanged. |
| A language | See [LOCALIZATION.md](LOCALIZATION.md#adding-a-language). |

## Lint rules

`make lint` (`scripts/lint.sh`) runs every check and fails if any of them has findings. The
header of `scripts/lint.sh` documents each rule in detail.

| Check | Rule |
|---|---|
| Localization | `scripts/l10n-check.swift` ([LOCALIZATION.md](LOCALIZATION.md#quality-gates)). |
| Forbidden patterns | In `Packages/*/Sources` and `App/Sources`: no `print(` or `NSLog(` (use `Log`), no `try!`, no `fatalError(`, and no user-facing string literal that bypasses `loc` (`NSMenuItem(title: "…"`, `.title = "…"`, `messageText`, `informativeText`, `toolTip`, `placeholderString`, `setAccessibilityLabel("…")`, SwiftUI `Text`, `Button`, `Label`, `Toggle`, `Section`, `Picker`, `Menu`, `LabeledContent` with a literal, `.help("…")`, `.navigationTitle("…")`). |
| Feature rules | Checks tied to feature IDs, for example: no `select()`/`fd_set` and `O_CLOEXEC` on every `open()` (OPS-G018); no sentence assembled from localized fragments (OPS-G035); no hard-coded date patterns or decimal separators in UI code (MAC-G087); no hard-coded double-click interval (A11Y-G112); never write Finder's preferences or quit Finder (DEV-198); no hard-coded colors outside ExplorerDesign's theme (OPS-052, VIEW-146); no bare system beeps outside `UserFeedback` (A11Y-G121); no literal font sizes in UI code (A11Y-G083). |
| Traceability | `scripts/traceability.swift`: every research feature ID is specified, every specified feature has a CHECK.md entry, and every test suite named in a CHECK.md "Verified by:" line exists and runs in the default test plan. |
| Layering | Each package imports only the packages listed in `scripts/packages.txt`, and its `Package.swift` declares them. |

Rules match the code part of a line only; comments never count. A line that is a genuine
exception carries `// lint:allow <reason>`. Known defects that wait for their owner's fix are
listed in `scripts/lint-baseline.txt`; the owners shrink that file to zero, and an entry that no
longer matches anything is reported so it can be removed.

## Code style

- **English only** in code, identifiers, comments, commit messages, logs and documentation.
  User-facing text is localized.
- **Swift 6 strict concurrency.** UI, Model and Commands packages are main-actor isolated by
  default; service packages are nonisolated. Mark helpers `nonisolated` where they must run
  anywhere; build closures for system callbacks in `nonisolated` contexts with explicit
  `@Sendable`. Blocking calls never run on the cooperative pool.
- **`any` for existentials** (`ExistentialAny` is enabled): `any CommandHandler`.
- **Errors** crossing a package boundary are `ExplorerError`, mapped in one place from POSIX and
  Cocoa errors. User-facing failures name the item and offer recovery choices.
- **Logging** through `Log.<category>`; paths and names as private values.
- **Documentation comments** (`///`) on public API. Reference the feature ID a piece of code
  implements (`(OPS-012)`), so a reviewer can find the specification and the CHECK.md entry.
- **No third-party code**, no new dependencies between packages beyond `scripts/packages.txt`.
- **Names** come from the project. Never derive names, identifiers or sample data from a user
  account, an email address or a machine name; examples use the neutral user "alex". The bundle
  identifier is `de.macexplorer.MacExplorer` (D-83); the log subsystem, the settings UTI, private
  pasteboard types, extended attributes, caches and Keychain services use the `de.macexplorer`
  prefix too.
- **Stale data of the former identifier (optional cleanup).** Builds made before D-83 used
  another identifier prefix (the former identifier `local.macexplorer.MacExplorer`); version 1.0 is
  unreleased, so nothing is migrated. On a development Mac you can remove what such builds left
  behind with
  `defaults delete local.macexplorer.MacExplorer; rm -rf ~/Library/Caches/local.macexplorer.MacExplorer ~/"Library/Saved Application State/local.macexplorer.MacExplorer.savedState"`.
  `make lint` rejects the former prefix everywhere else.
- **Data safety.** Destructive operations are undoable or confirmed; partial operations report
  exactly what happened.

## Feature IDs and traceability

Every feature has a stable ID (`NAV-001`, `OPS-014`, `MAC-G061` …), an owner package in the
feature specification `docs/plan/features/` (for example [01-nav.md](plan/features/01-nav.md))
and a Definition of Done in [CHECK.md](../CHECK.md).

```sh
swift scripts/traceability.swift               # coverage check (part of make lint)
swift scripts/traceability.swift --status      # acceptance progress per area and priority
swift scripts/traceability.swift --index       # feature index as Markdown
swift scripts/traceability.swift --by-package  # features grouped by owner package
swift scripts/traceability.swift --suites      # only the "Verified by:" test-suite checks
```

When you change behavior, update the specification, the CHECK.md entry and the tests in the
same change. Record surprising findings in [INSIGHTS.md](../INSIGHTS.md).

## Documentation

| Source | Notes |
|---|---|
| `README.md`, `docs/*.md`, `docs/guide/`, `docs/integrations/`, `CHANGELOG.md` | Repository documentation, English only (decision D-61). Links between documents are relative. |
| `docs/KEYBOARD_SHORTCUTS.md`, `docs/FEATURES.md` | The introduction above the `BEGIN GENERATED CONTENT` marker is written by hand; everything below it is generated by `make docs` from the key binding presets, the menu layout, the command catalog and the feature specification. Do not edit the generated part. |
| `docs/features/` | One generated page per feature area (from the feature specification in `docs/plan/features/`); `docs/FEATURES.md` is the overview that links to them. Do not edit these pages; change the specification or `scripts/docs/DocsExport`. |
| `docs/plan/`, `docs/research/` | The internal specification and the research behind it. They are not part of the HTML documentation; links into them are still checked. |
| `docs/images/` | Screenshots from `scripts/docs-screenshots.sh` and the icon from `make icon`. |
| `App/Help/en/` | The bundled in-app help: HTML pages and `topics.json`, maintained by hand (decision D-76: owned by the app, tested by `AppTests/HelpContentE2ETests`; `make docs` never writes it). Shortcuts and menu paths in the pages are filled in from the command catalog at run time (`HelpGeneratedContent`), so they always match the user's bindings and keyboard layout. When a behaviour is described both in the help and in `docs/guide/`, change both. |
| `docs/RELEASING.md` | How a release is built and published as a GitHub Release, with its checklist of manual verifications. |

`make docs` (`scripts/render-docs.sh`) builds the tools in `scripts/docs/DocsExport` with
`xcodebuild` (so the command titles are localized), regenerates the two generated documents
and the area pages, renders `README.md`, `CHANGELOG.md` and the product documentation under
`docs/` (not `docs/plan` and `docs/research`) to HTML in `build/docs/` (open
`build/docs/index.html`), and checks every relative link and `#anchor`. A rendered page must not
link to a folder without a `README.md`, because the HTML pages cannot show folders.

```sh
make docs                               # regenerate, render and check links
scripts/render-docs.sh --check          # change nothing in docs/; fail if a generated document is stale
SCREENSHOTS=1 make docs                 # re-render docs/images/ first (needs build/Products.noindex/MacExplorer.app)
```

Run `make docs` after changing commands, shortcuts, menus or the feature specification, and
before a release.

## Release process

The steps to build and publish a release, and the one-time signing setup of the release workflow,
are in [RELEASING.md](RELEASING.md); this is the engineering side.

1. **Bump the version**: `make bump VERSION=x.y.z` sets `MARKETING_VERSION` (semantic version,
   shown in About and in the DMG name) and `CURRENT_PROJECT_VERSION` (build number, the highest
   released build plus 1) in `project.yml` and adds the release-notes skeleton.
2. **Update the notes**: replace the `[RELEASE NOTES]` placeholders in [CHANGELOG.md](../CHANGELOG.md)
   and mention the version in the *What’s new* section of the in-app help
   (`App/Help/en/index.html`, anchor `whats-new`).
3. **Refresh the screenshots** if the UI changed: build the app, then run
   `scripts/docs-screenshots.sh` and look at every image.
4. **Run the gates**: `make lint`, `make test`, `scripts/render-docs.sh --check` and
   `swift scripts/l10n-check.swift --release`. The release gate fails while a Windows-verbatim
   glossary term is unverified ([LOCALIZATION.md](LOCALIZATION.md#verifying-windows-and-finder-terms)).
5. **Check the acceptance status** with `swift scripts/traceability.swift --status`. Every P0 and
   P1 item of CHECK.md should be ticked with a reference to its test or manual procedure.
6. **Build and package**: `make dmg` builds the universal Release app (the release gate runs
   again) and `build/MacExplorer-<version>.dmg`. With the local signing identity, the app and the
   DMG are signed with it; otherwise the app is signed ad hoc. The script verifies the image with
   `hdiutil verify`.
7. **Run the manual checks** of the [release checklist](RELEASING.md#checklist) on the DMG build:
   the installation on a clean user account (install from the DMG, run the first-run assistant,
   make MacExplorer the default file manager and restore Finder, then `make install` and
   `make uninstall`), the opt-in test runs (Launch Services read-back, the Performance test plan,
   the macOS 26 recordings), the keyboard-layout and collision matrices, the VoiceOver, Voice
   Control and Switch Control procedures, the display settings, and the hardware, network and
   cloud checks. Tick the CHECK.md items they verify and run step 5 again.
8. **Publish**: commit, tag the release commit `vx.y.z` and push the tag. The release workflow
   builds, signs (and notarizes, with a Developer ID) and publishes the GitHub Release at
   https://github.com/drlocke/MacExplorer/releases ([RELEASING.md](RELEASING.md)).

The disk image of `make dmg` is for testing: it is signed only with the local identity or ad hoc.
Published releases come only from the release workflow: signed with the project's own release
certificate, and with a Developer ID and notarization once the project has an Apple Developer
Program membership ([RELEASING.md](RELEASING.md#signing-and-notarization)). The signing credentials
are GitHub Actions secrets, never part of the repository. Published releases update themselves from
GitHub Releases after the user allowed it (decision D-16, MAC-G070); local builds without a signing
certificate never check for updates.
