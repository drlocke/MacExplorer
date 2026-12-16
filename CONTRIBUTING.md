# Contributing to MacExplorer

Thank you for your interest in MacExplorer. Bug reports, feature ideas, translations, documentation
fixes and code are all welcome. This guide explains how to get a working build, which rules the code
follows and how to propose a change.

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md). Please report security
vulnerabilities privately as described in [SECURITY.md](SECURITY.md), never in a public issue.

## Contents

- [Ways to contribute](#ways-to-contribute)
- [Getting started](#getting-started)
- [Building and testing](#building-and-testing)
- [Architecture and layering](#architecture-and-layering)
- [Code rules](#code-rules)
- [Localization](#localization)
- [Tests](#tests)
- [Feature IDs and documentation](#feature-ids-and-documentation)
- [Commit messages](#commit-messages)
- [Pull requests](#pull-requests)
- [License](#license)

## Ways to contribute

- **Report a bug** with the [bug report form](https://github.com/drlocke/MacExplorer/issues/new/choose).
  Include your macOS version, the MacExplorer version and the steps to reproduce.
  **Help ▸ Collect Diagnostics…** in the app creates a ZIP file with logs you can attach (check it for
  anything private first).
- **Suggest a feature** with the feature request form. MacExplorer follows File Explorer in
  Windows 11 closely, so tell us which File Explorer behaviour you are missing, or why a Mac-specific
  addition would help.
- **Ask a question or discuss an idea** in
  [Discussions](https://github.com/drlocke/MacExplorer/discussions).
- **Improve the documentation** in `docs/`, or **translate** the app (see [Localization](#localization)).
- **Fix a bug or implement a feature.** For anything larger than a small fix, please open an issue or a
  discussion first, so we can agree on the approach before you invest time.

## Getting started

Requirements:

| Tool | Notes |
|---|---|
| macOS 26 or later | The app's deployment target is macOS 26.0. |
| Xcode 26.4 or later | Swift 6.2 or later; the code uses APIs of the macOS 26.4 SDK. |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | Generates `MacExplorer.xcodeproj` from `project.yml`: `brew install xcodegen`. |

There are no other dependencies: no package manager downloads and no third-party code.

```sh
git clone https://github.com/<your-account>/MacExplorer.git
cd MacExplorer
brew install xcodegen
make debug      # Debug build → build/Products.noindex/MacExplorer.app
make run        # Debug build, then open it
```

Before changing anything, read:

1. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): packages, layering, concurrency and the main
   subsystems.
2. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): every make target and script, testing, extension points
   and lint rules.
3. [INSIGHTS.md](INSIGHTS.md): pitfalls and findings that cost time before. Add your own findings there.
4. [PLAN.md](PLAN.md) and [CHECK.md](CHECK.md) when you work on a specified feature (see
   [Feature IDs and documentation](#feature-ids-and-documentation)).

`MacExplorer.xcodeproj` is generated and ignored by git; never edit it by hand. Change `project.yml`
instead (`make project` regenerates the project; the build and test scripts do it themselves).

> [!TIP]
> macOS remembers privacy permissions (Full Disk Access, Desktop, Documents, Downloads) per code
> signature, and an ad-hoc signed build gets a new signature with every build. Run
> `make signing-identity` once to create a local self-signed identity that the build scripts use
> automatically, so macOS stops asking after each rebuild.

## Building and testing

| Command | What it does |
|---|---|
| `make build` | Release build (universal) → `build/Products.noindex/MacExplorer.app` |
| `make debug` / `make run` | Debug build (arm64) / build and open it |
| `make test` | All package tests and the hosted app tests in one `xcodebuild` run |
| `scripts/test.sh <Package>` | The tests of one package, e.g. `scripts/test.sh ExplorerCore` (same as `make test-ExplorerCore`) |
| `make test-app` | Only the hosted app tests |
| `make test-ci` | The CI test plan (CI runs it only when started by hand): the package tests that need no windows, without coverage |
| `make lint` | Static checks: localization, forbidden patterns, traceability, layering |
| `make l10n-check` | Localization completeness on its own |
| `make install` | Release build installed to `/Applications` (`PREFIX=…` to change) |

`scripts/test.sh <Package>` uses its own DerivedData folder (`build/dd.noindex/<Package>`), so several
packages can be tested in parallel. Logs are in `build/test.log` and `build/test-<Package>.log`.

**Always build and test through `xcodebuild`**, which the scripts do. `swift build` and `swift test` do
not compile String Catalogs, so every localized string resolves to its key and localization tests fail.

Before you open a pull request, run at least:

```sh
make lint
make l10n-check
scripts/test.sh <every package you changed>   # or make test
```

## Architecture and layering

The app consists of local Swift packages under `Packages/`, composed by the app target. The allowed
dependencies are enforced by `make lint`; the source of truth is `scripts/packages.txt`.

```
ExplorerCore
  ← service packages: FileSystem, Operations, System, Stores, Search, Preview
    (they never import each other)
      ← ExplorerModel
ExplorerDesign builds on Core + Preview
ExplorerBrowserUI, ExplorerChromeUI, ExplorerDialogsUI build on Model + Design
  (they never import each other; DialogsUI may also use the service packages' value types
   that the Model contracts expose)
ExplorerCommands builds on Model and the services and talks to UI only through Model contracts
App target = composition root
```

Concurrency:

- UI packages, Model and Commands use `defaultIsolation(MainActor.self)`; service packages are
  nonisolated by default. Swift 6 strict concurrency is on everywhere.
- Blocking system calls never run on the cooperative thread pool.
- Closures handed to system callbacks (FSEvents, copyfile, NetFS, Quick Look, `Process` handlers) are
  built in `nonisolated` contexts and marked `@Sendable`; otherwise Swift 6 inserts main-actor checks
  that trap at run time.

## Code rules

- **English only** in code, identifiers, comments, documentation, commit messages and log messages.
- No `print`, `NSLog`, `try!` or `fatalError` in production code; use `Log`. `make lint` enforces this.
  A genuine exception carries `// lint:allow <reason>` on the same line.
- No user-facing string literals outside `loc(…)` (see below); `make lint` checks this too.
- Colours come from the design tokens in ExplorerDesign, dates and numbers from Foundation formatters
  with the current locale. The full list of lint rules is in
  [DEVELOPMENT.md](docs/DEVELOPMENT.md#lint-rules).
- MacExplorer never changes system defaults (default folder handler, `NSFileViewer`, login items) on
  its own: only the user triggers them in the app. Tests and scripts never do.
- Never derive names, identifiers or branding from a user account, e-mail address or machine name.
  The bundle identifier is `de.macexplorer.MacExplorer`, the log subsystem `de.macexplorer`.
- Keep changes focused; follow the style of the surrounding code
  ([Code style](docs/DEVELOPMENT.md#code-style)).

## Localization

The UI ships in **English and German**. Every user-facing string goes through
`loc("semantic.key")` and lives in the String Catalog of its package,
`Packages/<Package>/Sources/<Package>/Resources/<Package>.xcstrings`.

- **Add the English and the German value in the same change.** `make l10n-check` fails otherwise.
- Keys stored in tables are declared with `locKey("…")` and resolved with `locDynamic(_:)`.
- German text uses the informal "du" like current macOS, macOS German terms for Mac concepts (Tab,
  Papierkorb, Alias, Schreibtisch, Programme, Teilen), "Eigenschaften" for Properties and the Windows
  German terms for Windows-only concepts (Navigationsbereich, Detailbereich, Vorschaubereich,
  Schnellzugriff, Adressleiste, "Neuer Ordner"). Decision D-12 in [PLAN.md](PLAN.md) has the full rule.
- If you do not speak German, add your best English text and say so in the pull request; a maintainer
  or another contributor will help with the German value.

Adding a new language is described in [docs/LOCALIZATION.md](docs/LOCALIZATION.md#adding-a-language).

## Tests

- Tests use [Swift Testing](https://developer.apple.com/documentation/testing) and the helpers of
  `ExplorerTestSupport` (`TemporaryDirectory`, `Fixtures`, `eventually`, `TestPasteboard`).
- Tests never touch your real home folders, Trash, settings or the general pasteboard. Every service
  takes injectable roots and stores for that; use them.
- Add or update tests with every behaviour change. A bug fix comes with a test that fails without it.

## Feature IDs and documentation

MacExplorer is built from a specification: every feature has an ID (for example `NAV-070` for Back or
`OPS-001` for Copy) and an owning package in [PLAN.md](PLAN.md) §6, and a Definition of Done in
[CHECK.md](CHECK.md).

- When you implement or change a specified feature, mention its ID in the pull request and keep the
  specification and CHECK.md in step. `make lint` checks the traceability between them.
- Update the user documentation in `docs/` when you change visible behaviour. Parts of
  `docs/FEATURES.md`, `docs/features/` and `docs/KEYBOARD_SHORTCUTS.md` are generated by `make docs`;
  edit only the text outside the generated blocks.
- Add notable changes to [CHANGELOG.md](CHANGELOG.md).

## Commit messages

Commits follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):

```
<type>(<optional scope>)<optional !>: <description>

<optional body>

<optional footer(s)>
```

- **Types**: `feat`, `fix`, `refactor`, `perf`, `style`, `test`, `docs`, `build`, `ops` (CI and
  infrastructure), `chore`.
- **Scope** (optional): the part of the codebase, for example `feat(search): …` or
  `fix(preview): …`. Do not use an issue number as a scope.
- **Description**: imperative, present tense ("add", not "added"), lowercase first letter, no period at
  the end, about 72 characters at most.
- **Body** (optional): explains the motivation and how the behaviour differs from before.
- **Footer** (optional): trailers such as `Refs: #123` or `Closes #123`.
- **Breaking changes**: `!` before the colon and/or a `BREAKING CHANGE: …` footer.
- One kind of change per commit. If a change fits several types, split it.

Examples:

```
feat(search): support the size:gigantic filter
fix(operations): keep the timestamps of copied folders
docs: describe the Finder-compatible preset
```

## Pull requests

1. Fork the repository and create a branch from `main` (for example `fix/rename-conflict`).
2. Make your change in small, focused commits.
3. Run `make lint`, `make l10n-check` and the tests of the packages you changed.
4. Open a pull request against `main` and fill in the template: what changed, why, how you tested it,
   and the feature IDs or issues involved. Add screenshots for visible changes (light and dark mode if
   relevant).
5. CI runs the lint, localization and build checks. A maintainer reviews the change; please respond to
   review comments by pushing new commits to the same branch.

Pull requests are merged when CI passes and a maintainer has approved them.

## License

MacExplorer is licensed under the [GNU General Public License v3.0](LICENSE). By contributing, you agree
that your contributions are licensed under the same license.
