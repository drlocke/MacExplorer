# Localization

MacExplorer speaks **English** and **German**. This guide is for developers and translators: how
the app picks its language, where the strings live, which words to use, how the quality gates
work, how Windows and Finder terms are verified, and how a new language would be added.

## Contents

- [How the language is chosen](#how-the-language-is-chosen)
- [Where the strings live](#where-the-strings-live)
- [Looking strings up in code](#looking-strings-up-in-code)
- [Formats: numbers, sizes and dates](#formats-numbers-sizes-and-dates)
- [Terminology](#terminology)
- [Style rules](#style-rules)
- [Quality gates](#quality-gates)
- [Verifying Windows and Finder terms](#verifying-windows-and-finder-terms)
- [Adding or changing a string](#adding-or-changing-a-string)
- [Adding a language](#adding-a-language)
- [The in-app help](#the-in-app-help)
- [Repository documentation](#repository-documentation)

## How the language is chosen

MacExplorer has no language picker of its own. It follows macOS:

1. macOS walks the user's preferred languages (System Settings ▸ General ▸ Language & Region)
   and takes the **first language MacExplorer supports**. A per-app language set under
   *Applications* in the same pane takes precedence; a running app may need to be reopened.
2. If no language in the list is supported, MacExplorer uses **English**.

| Preferred languages | MacExplorer shows |
|---|---|
| German (Germany), German (Austria), German (Switzerland) | German |
| French | English |
| French, then German | German |
| English (UK) | English |

*Settings ▸ General* shows the current language ("Language: English (follows macOS)") with a
**Change in System Settings…** button that opens Language & Region.

The app declares `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations = [en, de]` in
`project.yml`.

![MacExplorer in German](images/window-details-light-de.png)

*The main window in German: „Dieser Mac“, „Katalog“, „Papierkorb“, dates as `25.09.2026 05:33`.*

![Home in German: Schnellzugriff with Schreibtisch, Downloads, Dokumente, Bilder, Musik and Filme, then Favoriten and Zuletzt verwendet](images/home-light-de.png)

*Home in German: „Start“, „Schnellzugriff“, „Favoriten“, „Zuletzt verwendet“, „10 Objekte“.*

## Where the strings live

Every package owns exactly one String Catalog, named after the package. The app target owns
four catalogs.

| Catalog | Content |
|---|---|
| `Packages/<Package>/Sources/<Package>/Resources/<Package>.xcstrings` | The strings of that package, table `<Package>` (for example `ExplorerCore.xcstrings`: command titles, menu titles, property names, settings tabs). |
| `App/Resources/Localizable.xcstrings` | Strings of the app target (composition, integration, help, diagnostics). |
| `App/Resources/InfoPlist.xcstrings` | Info.plist values: display name and the privacy usage descriptions macOS shows in permission prompts. |
| `App/Resources/ServicesMenu.xcstrings` | The Services menu items ("Open in MacExplorer" …). |
| `App/Resources/AppShortcuts.xcstrings` | App Shortcuts phrases for Siri, Spotlight and the Shortcuts app. |

The catalogs are JSON files in Xcode's String Catalog format. Edit them in Xcode's catalog editor
or as JSON. Every entry has an `en` and a `de` localization in the state `translated`.

**Keys are semantic identifiers**, never English sentences, and start with the area they belong
to: `command.edit.copy.title`, `ops.conflict.title`, `setting.search.bypassIndex.label`. A
missing translation is therefore visible as a key, and `make l10n-check` can find it.

**Counts use plural variations.** The key carries the format specifier
(`status.items %lld`), and English and German provide at least the forms `one` and `other`:

| Key | English `one` / `other` | German `one` / `other` |
|---|---|---|
| `accessibility.count.items %lld` | `%lld item` / `%lld items` | `%lld Objekt` / `%lld Objekte` |

A string with several arguments where one is a count uses a substitution: the root value is
`%#@count@`, the substitution `count` has `argNum` 1 and `formatSpecifier` `lld`, and its plural
forms reference the other arguments positionally (`%2$@`).

## Looking strings up in code

Each package has three small helpers in its `Localization.swift`:

| Helper | Use |
|---|---|
| `loc(_ key: String.LocalizationValue) -> String` | Looks up a key in the package's own catalog. Interpolations become placeholders: `loc("status.items \(count)")` looks up `status.items %lld`. |
| `locKey(_ key: String) -> String` | Marks a literal as a catalog key that is resolved later, for example in a static table. `make l10n-check` counts it as used. |
| `locDynamic(_ key: String) -> String` | Resolves a key that is only known at run time (declared elsewhere with `locKey`). |

```swift
// ExplorerModel: the key in the catalog is "operation.cloud.waitingToUpload %@".
let text = loc("operation.cloud.waitingToUpload \(provider)")

// ExplorerDialogsUI (SettingsStrings.swift): keys in a table, resolved later.
static let labels = ["files.copyAsPath.format": locKey("setting.files.copyAsPath.format.label")]
let label = labels["files.copyAsPath.format"].map(locDynamic)
```

User-facing string literals must not bypass these helpers; `make lint` rejects
`Text("…")`, `Button("…")`, `NSMenuItem(title: "…")`, `.toolTip = "…"` and similar patterns
([DEVELOPMENT.md](DEVELOPMENT.md#lint-rules)).

### Forcing a language

`String(localized:table:bundle:locale:)` cannot select a language: its `locale` parameter only
changes formatting. Every `loc` helper therefore asks ExplorerCore's `LocalizationOverride` for
the `.lproj` sub-bundle of a forced language:

1. the task-local `LocalizationOverride.language`, set with
   `LocalizationOverride.withLanguage("de") { … }` (tests; safe in parallel tests, but it does
   not reach work dispatched to GCD queues);
2. otherwise the process-wide `LocalizationOverride.globalLanguage`, set by the launch argument
   `-MacExplorerLanguage de` (snapshots, manual checks);
3. otherwise the system's choice.

A forced language without a localization falls back to English. To see system strings (AppKit
menus, panels) in the same language, also pass `-AppleLanguages "(de)"`.

## Formats: numbers, sizes and dates

- Numbers, sizes, dates, durations and percentages are formatted with Foundation formatters and
  the current locale, never with hard-coded patterns. The locale combines the UI language with
  the user's region: an English UI on a German region shows "1,50 MB" and "25.09.2026 14:03".
- Sizes use binary units by default (1 KB = 1,024 bytes, decision D-02); dates in the Date
  columns use the short date with a four-digit year plus the short time (D-22).
- Formats update when the region changes, without relaunch.
- macOS standard folders show their system names (`URLResourceValues.localizedName`):
  Schreibtisch, Dokumente, Programme, Benutzer:innen.
- Numbers interpolated into a localized string are formatted with the locale of the forced
  language when one is forced (`loc` passes `LocalizationOverride.formattingLocale`), so a German
  test run on an English machine shows German number formats.

## Terminology

The rule (decision D-12): **Mac terms for Mac concepts, Windows terms for Windows-only
concepts**, plus a list of fixed choices. German uses the informal „du“, like current macOS.

| Concept | English | German | Why |
|---|---|---|---|
| Paste | Paste | **Einsetzen** | macOS German (D-39); „Einfügen“ is never used for pasting. „Alias einsetzen“, „Als neue Datei einsetzen“. |
| Share | Share… | **Teilen …** | macOS. Network file sharing keeps „Freigabe“ (SMB shares, the Sharing tab, Screen Sharing). |
| Mount / Eject | Mount / Eject | **Aktivieren / Auswerfen** | macOS. |
| Properties | Properties… | **Eigenschaften …** | The Windows dialog, in both languages (not „Informationen“). |
| item / items | item / items | **Objekt / Objekte** | macOS („Element“ is not used). |
| Trash | Trash | **Papierkorb** | macOS (never „Recycle Bin“ in English). |
| Desktop, Applications | Desktop, Applications | **Schreibtisch, Programme** | The system's names. |
| tab, folder, alias | tab, folder, alias | **Tab, Ordner, Alias** | macOS. |
| Panes and bars | Navigation pane, Details pane, Preview pane, Command bar, Address bar, Status bar | **Navigationsbereich, Detailbereich, Vorschaubereich, Befehlsleiste, Adressleiste, Statusleiste** | Windows 11 German, because these are Windows concepts (D-40). |
| Quick access | Quick access | **Schnellzugriff** | Windows. |
| This Mac, Home, Gallery | This Mac, Home, Gallery | **Dieser Mac, Start, Katalog** | Windows concepts named for the Mac. |
| Default new folder name | New folder | **Neuer Ordner** | Windows, verbatim. |
| Copy name | Name - Copy (2) | **Name - Kopie (2)** | Windows, verbatim (D-11 for aliases: „Name - Alias“). |
| Try Again / Redo | Try Again / Redo | **Erneut versuchen / Wiederholen** | „Wiederholen“ is reserved for Redo. |
| Ellipsis | Settings… | **Einstellungen …** | German puts a no-break space before the ellipsis, as macOS German does. |

### The glossary file

The binding vocabulary is machine-readable:
`Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json`. Each concept
has:

| Field | Meaning |
|---|---|
| `id` | A stable identifier (`paste`, `previewPane`, `newFolder` …). |
| `english`, `german` | The binding terms. |
| `forbidden` | Spellings that must not appear: a regular expression per language, optionally limited to keys matching `onlyKeysMatching` or exempting keys matching `exceptKeysMatching`. Example: „Vorschaufenster“, „Mülleimer“, „Put Back“, „Get Info“. |
| `status` | `verified` or `unverified`. |
| `isWindowsVerbatim` | The term quotes Windows literally. A release fails while such a term is `unverified` (see [Verifying Windows and Finder terms](#verifying-windows-and-finder-terms)). |
| `notes` | Optional: how and against which sources the term was verified. |

The localization test suites check every catalog against the forbidden variants. When you
introduce a new user-visible concept that has a Windows or macOS name, add it to the glossary.

## Style rules

These rules (OPS-G037) apply to every catalog entry and are checked by the localization tests:

| Rule | English | German |
|---|---|---|
| Address | — | Informal „du“; Windows „Sie“ strings are rewritten, not copied. |
| Quotes | “…” and ‘…’ | „…“ and ‚…‘; never ASCII quotes around a placeholder. |
| Apostrophe | ’ in contractions ("can’t") | — |
| Ellipsis | "…" (U+2026) directly after the word: "Settings…" | "…" after a no-break space: „Einstellungen …“, also in progress texts. Never "...". |
| Case | Title case for menu items and buttons, sentence case for messages. Quoted Windows names keep Windows case ("New folder"). | German capitalization rules. |
| Placeholders | Positional (`%1$@`, `%2$@`) when a string has more than one. | Same placeholders as English. |
| Counts | Plural variations, and a separate key for zero where the sentence changes ("No items" / „Keine Objekte“). | Same. |
| Spoken strings | Accessibility labels and announcements (`accessibility.` and `a11y.` keys and keys with a spoken segment) contain no "…", "›" or emoji. | Same. |

Sentences are never assembled from fragments: every sentence is one catalog entry with
placeholders, so translators can reorder words.

## Quality gates

### `make l10n-check`

`scripts/l10n-check.swift` checks every package catalog and the app's `Localizable`,
`InfoPlist`, `ServicesMenu` and `AppShortcuts` catalogs (MAC-G088). It is also the first step of
`make lint`.

| Check | Fails when |
|---|---|
| Completeness | A key lacks an English or German value, a value is empty, or a value is not in the state `translated` (variations, substitutions and App Shortcut phrase sets included). |
| Plurals | A plural variation lacks `one` or `other`, or English pluralizes a string that German does not pluralize at the same variation path. |
| Placeholders | English and German differ in their placeholders (compared per variation path; a `one` form may drop the count but never add or change a placeholder; substitutions agree on argument number and format). |
| Usage | A key used in Swift through `loc("…")` or `locKey("…")` is missing from its package's catalog, or a catalog key is not used anywhere. |
| App catalogs | `InfoPlist` lacks or has more than the localized strings of `App/Info.plist` (bundle names, copyright, usage descriptions, document type names, type descriptions); `ServicesMenu` lacks or has more than the `NSServices` menu titles; `AppShortcuts` lacks or has more than the `phrases:` of the App Shortcuts in `App/Sources`, or a phrase does not name the app (`${applicationName}`) or changes its key's `${…}` parameters. |

### Release mode

```sh
swift scripts/l10n-check.swift --release
```

`--release` adds the release gate of OPS-G041: it fails while `Glossary.json` contains a
Windows-verbatim concept whose status is not `verified`. `scripts/build.sh` runs it before every
Release build, so `make build`, `make install` and `make dmg` stop when the gate fails.

The Windows-verbatim concepts today are `newFolder` ("New folder" / „Neuer Ordner“),
`copyName` ("Name - Copy (2)" / „Name - Kopie (2)“) and `applyToAll` ("Do this for all current
items" / „Für alle aktuellen Objekte wiederholen“). All three are verified; their `notes` name the
public sources they were checked against. A new Windows-verbatim term starts as `unverified` and
blocks the next release until it is verified with the procedure below.

### Localization tests

Every package has a `LocalizationTests` suite built on ExplorerCore's `LocalizationAudit`. In
addition to the checks above, the audit covers the style rules, glossary conformance, spoken
strings, key prefixes per package, and the compiled `en.lproj`/`de.lproj` tables (same keys and
placeholders). `AppTests/LocalizationGateTests` checks that the gate script itself catches every
seeded violation.

The **Localization** test plan (`AppTests/TestPlans/Localization.xctestplan`) runs the
localization suites in five configurations:

| Configuration | Launch arguments | Checks |
|---|---|---|
| English | `-AppleLanguages (en) -AppleLocale en_US` | Strings and layouts in English. |
| German | `-AppleLanguages (de) -AppleLocale de_DE` | Strings and layouts in German. |
| German double length | German plus `-NSDoubleLocalizedStrings YES` | No clipped buttons or menus with very long text. |
| Pseudo accented | `-AppleLanguages (en) -NSAccentuateLocalizedStrings YES` | Localized strings are shown accented, so text that bypasses the catalogs stands out. |
| Fallback French | `-AppleLanguages (fr) -AppleLocale fr_FR` | An unsupported language shows English. |

```sh
xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer \
  -destination 'platform=macOS,arch=arm64' -testPlan Localization test
```

For a visual review, `make snapshots` renders Documents, Downloads and Pictures in five layouts
(Details, Large icons, List, Tiles, Content) plus the special pages (Home, This Mac, Gallery,
Network, Trash, Libraries, All Tags), light and dark, in English and German, into
`build/snapshots/` (`LANGUAGES=de` for German only; `LAYOUTS="extraLargeIcons mediumIcons
smallIcons"` renders the other three layouts).

## Verifying Windows and Finder terms

MacExplorer quotes some Windows texts verbatim (the default name „Neuer Ordner“, the copy name
„Name - Kopie (2)“, the conflict dialog's „Für alle aktuellen Objekte wiederholen“, where
„Objekte“ replaces Windows' „Elemente“ under D-12) and uses
Finder's terms for Mac concepts. Before a release, every quoted term must be checked against the
original (OPS-G041). MacExplorer writes its own sentences; it never bundles or copies system
string tables.

### Windows strings

On a **German Windows 11 25H2** installation:

1. **Extract the resource strings** of the copy engine and the conflict dialogs from
   `C:\Windows\System32\de-DE\windows.storage.dll.mui`, and of the shell from
   `C:\Windows\System32\de-DE\shell32.dll.mui`. Load each file with
   `LoadLibraryEx(path, NULL, LOAD_LIBRARY_AS_DATAFILE)` and read the strings with `LoadString`,
   or open them in a resource viewer. Search for the English and German candidates
   ("New folder", „Neuer Ordner“, „Kopie“, „Für alle aktuellen Elemente“).
2. **Take a screenshot of each dialog scenario** in File Explorer: creating a new folder (twice,
   for the numbered name), copying a file into its own folder (the copy name, twice for the
   number), the *Replace or Skip Files* dialog with several conflicts (the "Do this for all
   current items" check box), the per-file decision dialog, the folder merge confirmation, the
   delete confirmation and the copy progress dialog with *More details*.
3. For terms (not sentences), the Microsoft Terminology Collection (German) can serve as a
   reference. Download it only after the project owner agreed.
4. **Record the result** in `Glossary.json`: correct the `english` or `german` value if the
   original differs (and update the catalogs, the tests and `NameGenerator` where the term is
   used), set `status` to `verified` and describe the evidence in `notes`. Keep the screenshots
   outside the repository.

Public documentation (Microsoft's German support pages, articles that quote the dialogs) can
confirm a term when no German Windows installation is at hand; record the sources in `notes`.
The resource extraction above remains the authoritative check.

### Finder and macOS strings

Finder, AppKit, Foundation, DesktopServices and Disk Utility terms are read from the system's own
string tables with `scripts/extract-system-terms.py`, a developer tool that is not shipped. For
each bundle it converts the `.strings` files of the requested languages with
`plutil -convert json`, reads `.stringsdict` and `.loctable` files with Python's `plistlib`, and
writes everything into one JSON file with sorted keys and no timestamp, so two runs on the same
system produce identical files.

```sh
# Finder only, English and German (the default):
python3 -I scripts/extract-system-terms.py build/terms/macos-27.json

# Finder, AppKit, Foundation, DesktopServices and Disk Utility:
python3 -I scripts/extract-system-terms.py build/terms/macos-27-all.json --all-known

# One bundle and explicit languages:
python3 -I scripts/extract-system-terms.py build/terms/disk-utility.json \
  --bundle "/System/Applications/Utilities/Disk Utility.app" --language en --language de
```

1. Run it on each new macOS major release. Keep the output outside the sources: the script
   refuses to write into `App/` or `Packages/`, and `build/` is a good place.
2. Diff the new file against the one from the previous release.
3. When a term MacExplorer relies on changed (for example the German name of a Finder menu
   command), update the glossary and the catalogs.

Nothing the script reads is copied into the app.

## Adding or changing a string

1. Use a semantic key with the right prefix in the package's catalog and look it up with `loc`.
2. Add the **English and German values in the same change**, state `translated`.
3. Use plural variations for counts and positional placeholders for several arguments.
4. Check the terms against the [terminology table](#terminology) and the glossary.
5. Run `make l10n-check` and the package's tests (`make test-<Package>`).
6. For visible layout changes, render snapshots in both languages
   (`LANGUAGES="en de" make snapshots`) and look for truncation.

Changing an English value usually means changing the German value too. Removing a key from code
means removing it from the catalog (the usage check fails otherwise).

## Adding a language

MacExplorer ships English and German only. A new language, for example French, needs:

1. **Catalogs**: a `fr` localization for every key in every catalog listed in
   [Where the strings live](#where-the-strings-live), including plural forms the language
   needs.
2. **Bundle**: `fr` in `CFBundleLocalizations` in `project.yml`.
3. **Gates**: the language in `requiredLanguages` of `scripts/l10n-check.swift`, in the
   `languages` option of `LocalizationAudit` (default `["en", "de"]`, used by every package's
   `LocalizationTests`), and a configuration in the Localization test plan.
4. **Glossary**: the glossary has one column per language (`english`, `german`); add a column
   for the new language to the schema (`LocalizationAudit.Glossary` in ExplorerCore) and fill it,
   including forbidden variants.
5. **Terminology**: the same rule as for German. Mac concepts take the macOS terms of that
   language (from `scripts/extract-system-terms.py`), Windows-only concepts take the Windows
   terms of that language, verified with the procedure above on a Windows installation in that
   language.
6. **Style rules**: decide the form of address, quotes and ellipsis spacing for the language and
   extend the audit's style checks where needed.
7. **Review**: snapshots in the new language, and the double-length and fallback configurations.

## The in-app help

The bundled help (*Help ▸ MacExplorer Help*) is **English only** (decision D-61), in every UI
language. The structure already allows a translation:

- The pages live in `App/Help/<language>/`: one HTML file per page plus `topics.json`, the topic
  index that the Help menu's search field uses (topic `id`, `title`, `page`, `anchor`,
  `keywords`). Today only `App/Help/en/` exists.
- `HelpLibrary` (`App/Sources/Help/HelpLibrary.swift`) chooses the help language from the app's
  language. A language without a help folder, and a page missing in a language, fall back to
  English.
- Shortcuts and menu paths inside the pages are generated at run time from the command catalog
  (`HelpGeneratedContent`): `<kbd data-mx-command="edit.copy">` and similar elements are filled
  in with the user's actual chord on the current keyboard layout and with menu titles in the
  app's language. Translated pages keep these elements unchanged.

To add a translated help:

1. Copy `App/Help/en/` to `App/Help/<language>/` and translate the HTML text and the `title` and
   `keywords` of every topic in `topics.json`. Keep the topic `id`s, page names, anchors and the
   `data-mx-…` attributes, because the app and the context help buttons refer to them.
2. Add the language code to `HelpLibrary.languages`.
3. Run the help tests (`AppTests/HelpE2ETests`, `AppTests/HelpContentE2ETests`) and open the
   help in that language (`-MacExplorerLanguage <code>`).

## Repository documentation

`README.md`, everything in `docs/` and `CHANGELOG.md` are written in English only
(decision D-61). Screenshots in the documentation are English, with one German example
(above).
