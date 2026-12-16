# MacExplorer — notes for Claude

MacExplorer is a native macOS 26+ file manager (Swift 6, AppKit + SwiftUI, no third-party
dependencies, non-sandboxed) that replaces Finder and clones Windows File Explorer 1:1 in
behaviour with native Mac presentation.

Before changing anything, read:
1. `PLAN.md`: scope, architecture, UI design, the feature specification (§6, every feature has an
   ID and an owner package) and the catalogs (appendix A commands/shortcuts/menus, B settings,
   C properties, D features per package).
2. `CHECK.md`: the Definition of Done for every feature ID (acceptance checklist).
3. `INSIGHTS.md`: pitfalls and findings. **Add new findings there.**
4. `docs/research/`: the raw Windows File Explorer research behind §6 (reference only).

## Build and test

- `make build` (Release, universal), `make debug`, `make test` (all packages + hosted app tests in
  one xcodebuild run), `make lint`, `make l10n-check`, `make install`, `make dmg`.
- One package: `scripts/test.sh ExplorerCore` (own DerivedData under `build/dd.noindex/<Package>`, so
  several packages can be tested in parallel).
- Always use xcodebuild (via the scripts). `swift build`/`swift test` do not compile String
  Catalogs, so localized strings resolve to their keys there.
- `grep` may be aliased to ugrep in interactive shells; scripts call `/usr/bin/grep -a`.

## Rules

- **English only** in code, identifiers, comments, docs, commit messages, logs. User-facing text
  is localized (English + German) through `loc("semantic.key")` with the package's own
  String Catalog (`Sources/<Package>/Resources/<Package>.xcstrings`). Add en *and* de values in
  the same change. Keys stored in tables are declared with `locKey("…")` and resolved with
  `locDynamic(_:)`. German UI text follows decision D-12 in PLAN.md: informal "du" like current
  macOS, macOS German terms for Mac concepts (Tab, Papierkorb, Alias, Schreibtisch, Programme,
  Teilen, Aktivieren, Auswerfen, Objekt/Objekte), "Eigenschaften" for Properties, and Windows
  German terms for Windows-only concepts (Navigationsbereich, Detailbereich, Vorschaubereich,
  Schnellzugriff, Befehlsleiste, Adressleiste, "Neuer Ordner", "Name - Kopie (2)").
- **Layering** (enforced by `make lint`, source of truth `scripts/packages.txt`): Core ← service
  packages (FileSystem, Operations, System, Stores, Search, Preview; they never import each other)
  ← Model; Design builds on Core + Preview; BrowserUI / ChromeUI / DialogsUI build on Model +
  Design (DialogsUI may also use the service packages' value types that the Model contracts expose) and never import each other; Commands builds on Model and the services and talks to UI
  only through Model contracts; the App target is the composition root.
- UI packages, Model and Commands use `defaultIsolation(MainActor.self)`; service packages are
  nonisolated by default. Swift 6 strict concurrency; blocking system calls never run on the
  cooperative pool.
- Closures handed to system callbacks (FSEvents, copyfile, NetFS, Quick Look, Process handlers)
  are built in `nonisolated` contexts with explicit `@Sendable`; otherwise Swift 6 inserts
  main-actor checks that trap at run time.
- No `print`, `NSLog`, `try!` or `fatalError` in production code (use `Log`); user-facing string
  literals must go through `loc` (`make lint` checks both; `// lint:allow <reason>` for real
  exceptions).
- Tests use Swift Testing, `ExplorerTestSupport` (`TemporaryDirectory`, `Fixtures`,
  `eventually`, `TestPasteboard`) and never touch the user's real home folders, Trash, settings or
  the general pasteboard. Every service takes injectable roots/stores for that.
- Never change system defaults (default folder handler, `NSFileViewer`, login items) from tests or
  scripts; only the user triggers them in the app.
- Bundle identifier `de.macexplorer.MacExplorer`, log subsystem `de.macexplorer` (D-83; `make lint`
  rejects the former prefix). Never derive names from the user's account, email or machine.
