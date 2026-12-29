# Releasing

How a MacExplorer version becomes a disk image on
[GitHub Releases](https://github.com/drlocke/MacExplorer/releases), and the manual verifications
that go with it. The engineering steps (version bump, release notes, quality gates) are in
[DEVELOPMENT.md](DEVELOPMENT.md#release-process).

## Contents

- [Overview](#overview)
- [Build](#build)
- [Test image (DMG)](#test-image-dmg)
- [Publishing a GitHub Release](#publishing-a-github-release)
- [Signing and notarization](#signing-and-notarization)
- [Checklist](#checklist)

## Overview

```text
make bump VERSION=x.y.z ─► notes in CHANGELOG.md and the in-app help ─► make lint, make test,
make docs, l10n release gate ─► make dmg ─► manual checklist ─► push tag vx.y.z ─► release workflow:
build, signature (and notarization, with a Developer ID), GitHub Release with the DMG
```

MacExplorer is open source under the GPL-3.0. A release is a tagged commit with a signed disk
image attached, produced by the release workflow
([`.github/workflows/release.yml`](../.github/workflows/release.yml)). There is no
separate update feed: the app reads the latest GitHub Release and offers it to users who allowed the
check (D-16), so a published release reaches them within a day. The repository holds no credentials or signing keys; the workflow takes them from
GitHub Actions secrets.

## Build

| Command | Result |
|---|---|
| `make build` | Release build, universal (arm64 + x86_64), in `build/Products.noindex/MacExplorer.app`. Runs the localization release gate (`swift scripts/l10n-check.swift --release`). |
| `make install` | `make build`, then installs the app into /Applications (quits a running instance first). |
| `make dmg` | `make build`, then `build/MacExplorer-<version>.dmg` (see below). |
| `make debug` | Debug build for development. |
| `DISTRIBUTION=1 make dmg` | The same disk image, built with the `DISTRIBUTION` compilation condition: the snapshot mode and the test-only launch arguments are compiled out. Use it for the manual checklist. |
| `make signed-dmg` | What the release workflow publishes: a `DISTRIBUTION=1` build, Developer ID signed, app and disk image notarized and stapled (`scripts/sign-release.sh`). Needs a Developer ID and notary credentials, see [Signing and notarization](#signing-and-notarization). |

The app is signed ad hoc, or with the stable local identity "MacExplorer Local Signing" when it
exists (`make signing-identity`, [DEVELOPMENT.md](DEVELOPMENT.md)). A stable signature keeps the
privacy permissions (Full Disk Access, Desktop, Documents, Downloads) across rebuilds.

## Test image (DMG)

`make dmg` builds the Release app and packs it into `build/MacExplorer-<version>.dmg` with the
background window and an Applications link, then verifies the image with `hdiutil verify`. The
image is **not** signed with a Developer ID and **not** notarized. It is for testing only; on
another Mac, Gatekeeper asks to confirm the first launch (System Settings ▸ Privacy & Security ▸
Open Anyway). Published releases come from the release workflow, signed and notarized.

## Publishing a GitHub Release

1. Follow the [release process](DEVELOPMENT.md#release-process): `make bump VERSION=x.y.z`, write
   the notes in [CHANGELOG.md](../CHANGELOG.md) and the *What's new* section of the in-app help,
   run `make lint`, `make test`, `scripts/render-docs.sh --check` and
   `swift scripts/l10n-check.swift --release`.
2. `DISTRIBUTION=1 make dmg`, then work through the [checklist](#checklist) on that build and commit
   the release record.
3. Give the version its date in CHANGELOG.md (`scripts/bump-version.sh --mark-released YYYY-MM-DD`)
   and commit. Push `main` and run *Actions ▸ CI ▸ Run workflow* with only the release build: the runner's
   Xcode can be older than yours and reject code that builds locally.
4. Tag the commit and push the tag:

   ```sh
   git tag -a vx.y.z -m "MacExplorer x.y.z"
   git push origin vx.y.z
   ```

5. The [release workflow](../.github/workflows/release.yml) starts on its own. It checks that the tag
   matches `MARKETING_VERSION` in `project.yml`, builds with `DISTRIBUTION=1`, signs the app and the
   disk image with the certificate from the secrets (hardened runtime) and publishes the GitHub
   Release with `MacExplorer-x.y.z.dmg`, its `.sha256` file and the CHANGELOG.md section of the
   version. With a Developer ID and the notary secrets it also notarizes and staples the app and the
   disk image and checks both with `spctl` like Gatekeeper on a user's Mac; notarization usually
   takes a few minutes, the whole run about half an hour. Without them the release notes tell users
   how to confirm the first launch ([signing modes](#signing-and-notarization)).
   Then it updates the [Homebrew cask](#homebrew-tap) in the tap.
6. Open the release page, download the disk image on a second Mac (or a fresh user account) and
   check that it opens without any Gatekeeper prompt (notarized) or after *Open Anyway*
   (self-signed), and that Full Disk Access granted to the previous release is still in place.

If a run fails, fix the cause, delete the tag (`git push --delete origin vx.y.z`,
`git tag -d vx.y.z`), and tag again. The *Upload logs* step attaches the build log and Apple's
notary log to the failed run.

### Homebrew tap

Homebrew users install MacExplorer from the project's tap, the repository
[drlocke/homebrew-tap](https://github.com/drlocke/homebrew-tap), with
`brew tap drlocke/tap`, `brew trust --cask drlocke/tap/macexplorer` and
`brew install --cask macexplorer`. The official homebrew/cask repository accepts only apps that pass
Gatekeeper, so MacExplorer can move there once releases are notarized.

The cask's template is [packaging/homebrew/macexplorer.rb](../packaging/homebrew/macexplorer.rb).
`scripts/homebrew-cask.sh <version> <sha256> [output]` fills in a version and the checksum of its disk
image, and the release workflow's *Update the Homebrew tap* step commits the result to the tap as
`Casks/macexplorer.rb`. Its uninstall directives only quit the app, because Homebrew also runs them on
every upgrade; `brew uninstall --zap` runs `MacExplorer --reset-integration` before it removes the app
and moves the settings and data to the Trash.

One-time setup:

1. Create the public repository `drlocke/homebrew-tap` on GitHub with `Casks/macexplorer.rb` (render
   it with the script for the latest release) and a README with the install commands.
2. Create a fine-grained personal access token for that repository only, with the permission
   *Contents: Read and write*, and add it to MacExplorer's repository secrets as `HOMEBREW_TAP_TOKEN`.
   A different tap repository goes into the repository variable `HOMEBREW_TAP_REPOSITORY`.

Without the secret, the release still succeeds, and the step writes the rendered cask into the
workflow run's summary; copy it to the tap by hand. To check a cask before it goes out, copy it into a
local tap and run `brew style --cask`, `brew audit --cask --strict --online` and
`brew install --cask --appdir=<test folder>` (with `brew trust --cask` first).

**Dry run.** *Actions ▸ Release ▸ Run workflow* runs the same build, signature and notarization (if
configured) without a tag and attaches the disk image to the workflow run instead of publishing a release. Use
it once after the [setup](#signing-and-notarization) and whenever the signing secrets change.

## Signing and notarization

Users can open a release without confirming anything only when it is signed with an Apple
**Developer ID** and **notarized** by Apple. Both need a paid
[Apple Developer Program](https://developer.apple.com/programs/) membership (99 USD per year); a
free Apple Account can only create development certificates, which neither Gatekeeper nor the
notary service accepts. The release workflow therefore has two modes, chosen by the secrets:

| Mode | Secrets | What users see |
|---|---|---|
| **Self-signed** (current) | `MACOS_CERTIFICATE` holds the project's own certificate "MacExplorer Release Signing" | macOS blocks the first launch of each downloaded version until the user clicks *Open Anyway* in *System Settings ▸ Privacy & Security*. Privacy permissions (Full Disk Access, Desktop, Documents, Downloads) survive updates, because every release has the same code-signing requirement. |
| **Notarized** | `MACOS_CERTIFICATE` holds the Developer ID certificate, plus the three notary secrets | Opens without any prompt. |

Without `MACOS_CERTIFICATE` the workflow publishes nothing: an ad hoc signature would change with
every build, and users would have to grant every permission again after each update.

### Signing without a Developer ID

1. Create the certificate once: `scripts/create-release-certificate.sh`. It writes
   `build/release-certificate/` with the `.p12` (certificate and private key), its password and the
   base64 text for the secret, and puts nothing into a keychain.
2. Add the repository secrets `MACOS_CERTIFICATE` and `MACOS_CERTIFICATE_PASSWORD` (the script
   prints the `pbcopy` commands; *GitHub ▸ the repository ▸ Settings ▸ Secrets and variables ▸
   Actions ▸ New repository secret*).
3. Store the `.p12` and its password in a password manager, then delete
   `build/release-certificate/`. Never commit it.
4. Run the [dry run](#publishing-a-github-release): its summary ends with
   "signed with "MacExplorer Release Signing" (not notarized)".

Keep this certificate for every release. A new one gives the app a new code-signing requirement,
and every user has to grant the privacy permissions again. The switch to a Developer ID does that
once; mention it in the release notes of that version.

### Signing with a Developer ID and notarization

1. **Developer ID certificate.** In Xcode, *Settings ▸ Accounts ▸* your team *▸ Manage
   Certificates ▸ + ▸ Developer ID Application* (only the Account Holder can create it). Then, in
   *Keychain Access*, open *My Certificates*, select "Developer ID Application: …" with its private
   key, *File ▸ Export Items…* as `.p12` and set a strong password.
2. **App Store Connect API key** for notarization. At
   [App Store Connect ▸ Users and Access ▸ Integrations ▸ Team Keys](https://appstoreconnect.apple.com/access/integrations/api),
   generate a key with the *Developer* role. Download `AuthKey_<KEYID>.p8` (it can be downloaded
   only once) and note the key ID and the issuer ID shown above the list.
3. **Repository secrets.** At *GitHub ▸ the repository ▸ Settings ▸ Secrets and variables ▸
   Actions ▸ New repository secret*, add:

   | Secret | Value |
   |---|---|
   | `MACOS_CERTIFICATE` | the `.p12` file, base64-encoded: `base64 -i DeveloperID.p12 \| pbcopy` (replaces the self-signed certificate) |
   | `MACOS_CERTIFICATE_PASSWORD` | the password of the `.p12` export |
   | `NOTARY_API_KEY` | the full text of `AuthKey_<KEYID>.p8`: `pbcopy < AuthKey_<KEYID>.p8` |
   | `NOTARY_API_KEY_ID` | the key ID |
   | `NOTARY_API_ISSUER_ID` | the issuer ID |

4. Delete the exported `.p12` and keep the `.p8` file in a password manager (or delete it too; a new
   key can be generated at any time). Never commit either of them.
5. Run the [dry run](#publishing-a-github-release) and check its summary: "accepted" for both
   notarizations and "Notarized Developer ID" for the app and the disk image.

The workflow imports the certificate into a temporary keychain that it deletes at the end of the
run, and secrets are never passed to pull-request runs from forks. The Developer ID certificate is
valid for five years; renew it before it expires and replace `MACOS_CERTIFICATE` and
`MACOS_CERTIFICATE_PASSWORD`.

### Signing locally

`make signed-dmg` does the same on the maintainer's Mac, with the Developer ID in the login
keychain and the notary credentials in a keychain profile:

```sh
# Once: store the notary credentials (an app-specific password or the API key).
xcrun notarytool store-credentials "macexplorer-notary" --key AuthKey_<KEYID>.p8 \
  --key-id <KEYID> --issuer <ISSUER-ID>

NOTARY_PROFILE=macexplorer-notary make signed-dmg
```

`scripts/sign-release.sh` picks the only "Developer ID Application" identity of the keychain, else
"MacExplorer Release Signing" (or `SIGNING_IDENTITY`), signs nested code before the app, builds the
disk image and signs it. With notary credentials it also notarizes and staples the app and the disk
image and verifies both with `stapler` and `spctl`; without them it checks that the designated
requirement names the certificate rather than the code hash. Without `NOTARY_PROFILE`,
`make signed-dmg` signs self-signed, which needs the certificate imported into a keychain.

## Checklist

The manual verifications of a MacExplorer release. They cover everything the automated gates
(`make lint`, `make test`, `make docs` and the localization release gate) cannot check: steps
that need a person at the Mac, real hardware, a real server or Apple Account, a system setting
that tests must never change, or a judgement of what is seen or heard.
[CHECK.md](../CHECK.md) names these procedures in its "Verified by: … manual: …" lines and its
"(manual)" criteria. This checklist gives each of them its steps, its expected result and the
place where the result is recorded.

Run it after steps 1 to 6 of the [release process](DEVELOPMENT.md#release-process), on the build
that will be shipped.

- [Before you start](#before-you-start)
- [1. Opt-in test runs](#1-opt-in-test-runs)
- [2. Keyboard and shortcuts](#2-keyboard-and-shortcuts)
- [3. Assistive technologies](#3-assistive-technologies)
- [4. Display settings and visual review](#4-display-settings-and-visual-review)
- [5. Installation, permissions and system integration](#5-installation-permissions-and-system-integration)
- [6. Localization](#6-localization)
- [7. Hardware, network and cloud](#7-hardware-network-and-cloud)
- [8. Mouse, drag and drop, and other apps](#8-mouse-drag-and-drop-and-other-apps)
- [9. Resources, energy and diagnostics tools](#9-resources-energy-and-diagnostics-tools)
- [10. Documentation reviews](#10-documentation-reviews)
- [11. Release gates](#11-release-gates)
- [12. Release record template](#12-release-record-template)
- [Keeping this checklist complete](#keeping-this-checklist-complete)

### Before you start

#### Machines and macOS versions

- Run every procedure on **macOS 26** (the oldest supported release) and on the **newest macOS
  available at release**, unless the procedure names one version. The hardware, network and
  cloud procedures of section 7 need one run on either version.
- Use the release build: the app installed from the DMG (section 5.1) or with `make install`.
  The opt-in test runs of section 1 build from the sources of the release.

#### Test account

- Create a standard (non-administrator) user account for the tests, for example "MX Test"
  (System Settings ▸ Users & Groups ▸ Add User…). Steps that need an administrator say so.
- **Never run the procedures in your own account or on your own files.** Several steps change
  the default file manager, login items, default apps, Finder's sidebar, privacy permissions and
  system settings. MacExplorer's tests and scripts never change them; only the tester does, by
  hand, in the test account.
- Steps that need iCloud Drive sign in to the test account with a test Apple Account.

#### Fixture files

Run this in Terminal **in the test account**. It creates only files below the test account's
home folder and uses only tools that ship with macOS:

```sh
cd ~ && mkdir -p Downloads Documents/Archive Pictures
printf 'Quarterly figures\n' > /tmp/mx-report.txt
textutil -convert docx -output Downloads/report.docx /tmp/mx-report.txt
cp Downloads/report.docx Documents/report.docx
cupsfilter /tmp/mx-report.txt > Documents/report.pdf 2>/dev/null
textutil -convert docx -output "Documents/Quarterly Report.docx" /tmp/mx-report.txt
for i in {1..41}; do printf 'Sample %d\n' $i > "Downloads/Sample $i.txt"; done
for i in {1..23}; do printf 'Invoice %d\n' $i > "Documents/invoice-$i.txt"; done
for i in {1..3}; do printf 'Move me %d\n' $i > "Documents/move-$i.txt"; done
for i in {1..12}; do touch -t "$(date -v-7d +%Y%m%d%H%M)" "Documents/invoice-$i.txt"; done
for i in {13..17}; do touch -t "$(date -v-1d +%Y%m%d%H%M)" "Documents/invoice-$i.txt"; done
rm -f /tmp/mx-report.txt
```

Downloads then holds 42 items, Documents holds `report.docx` (the conflict of VoiceOver script
2), `report.pdf`, `Quarterly Report.docx`, 23 files matching "invoice" (12 dated last week, 5
yesterday, 6 today), three files to move and the folder `Archive`. Phrases in the procedures that
name a size or a count refer to these files; where your fixture differs, the phrase names your
value.

#### Languages

- English system: System Settings ▸ General ▸ Language & Region ▸ Preferred Languages with
  English first.
- German system: German first, then log out and in. VoiceOver, Voice Control and the system
  dialogs follow the system language.
- MacExplorer alone in German: System Settings ▸ General ▸ Language & Region ▸ Applications ▸ `+`
  ▸ MacExplorer ▸ Deutsch, or launch with `-MacExplorerLanguage de -AppleLanguages "(de)"`.

#### System settings

Turn on only what a step asks for and turn it off again when the step ends. Note in the record
every setting you changed and whether you restored it.

#### The release record

- Copy the template of [section 12](#12-release-record-template) to `docs/releases/<version>.md`
  (for example `docs/releases/1.0.0.md`), fill it in while you work and commit it with the
  release.
- Put attachments (window screenshots, exported Accessibility Inspector results, Shortcut
  Diagnostics reports) into `docs/releases/<version>/` and refer to them by file name. Keep them
  small: PNG screenshots of one window, plain-text reports.
- Every procedure below ends with **Record:**, the section of the release record it fills in.
  A result is *pass* only when the expected result holds completely. Otherwise it is *fail*,
  with a note and a bug report.
- When a procedure has passed on every required macOS version, tick the CHECK.md criteria it
  verifies (`- [x]`) in the same change as the release record.

### 1. Opt-in test runs

Automated suites that the default `make test` does not run, because they need a person at the
Mac, the reference machine running nothing else, or another macOS version.

#### 1.1 Launch Services read-back (CMD-203, PANE-110, DEV-186)

macOS 27 asks the user to confirm each change of a type's default app (CoreServicesUIAgent),
even for a test-only type, so `AppTests/OpenWithE2ETests` runs only on request.

1. Sign in to an account where you can answer system prompts. The suite registers the
   test-only type `mxfixture` and the fixture apps Old and New from its temporary folder; no
   default of a real type changes, and Old is restored at the end.
2. `make debug`
3. `TEST_RUNNER_MACEXPLORER_LAUNCH_SERVICES_TESTS=1 ONLY=MacExplorerTests/AppE2E/OpenWithE2ETests scripts/test.sh`
4. Stay at the Mac. For each prompt such as "Open documents with “mxfixture” with “test.old”?",
   choose the button that allows the change, within the suite's two-minute limit.
5. Finder comparison, in the test account: create `a.png` and `b.png` on the Desktop (copy any
   picture twice) and pick a second app that opens PNG files (for example Safari). In
   MacExplorer, on `a.png`:
   1. File ▸ Open With ▸ Choose Another App… ▸ select the app ▸ **Always**. Check Finder's
      Get Info ▸ Open with for `a.png` and `b.png`.
   2. File ▸ Always Open With ▸ Preview on `a.png`. Check Finder's Get Info for both files.
   3. File ▸ Properties ▸ General ▸ Opens with ▸ the second app ▸ **Change All…** ▸ confirm.
      Check Finder's Get Info for both files.
   4. Restore Preview as the default: Finder ▸ Get Info ▸ Open with ▸ Preview ▸ Change All….

**Expected:** the suite passes. After 5.1 Finder shows the chosen app for both files (type-wide),
after 5.2 only `a.png` opens with Preview, after 5.3 both files open with the second app. A
change that macOS refuses shows an alert naming the app and the type. No default app changes
without one of these actions.

**Record:** section 1.1 (suite result, macOS version, Finder results per entry point).

#### 1.2 Performance test plan (VIEWS-G286, G-08)

1. Use the reference machine: the hardware model with an entry in
   `AppTests/TestPlans/PerformanceBaselines.json`. Machine keys are the hardware model plus the
   build configuration of the tests (for example `<model> Debug`); `sysctl -n hw.model` prints
   the model. Quit other apps, stop every other build or test run and connect power.
2. `make project`
3. `xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer -destination 'platform=macOS,arch=arm64' -testPlan Performance -only-test-configuration "Reference machine" test`
   (on any other machine use the configuration "Other machines", which allows 1.5 times the
   budgets).
4. `TEST_RUNNER_MACEXPLORER_LARGE_UI_FIXTURES=1 scripts/test.sh ExplorerBrowserUI` runs the
   100,000-item Gallery and accessibility fixtures (several minutes in Debug).
5. Only for a new reference machine or an intended speed change: repeat step 3 with
   `TEST_RUNNER_MACEXPLORER_PERF_RECORD_BASELINES=1`, copy the machine entry of
   `build/perf-baselines.json` into `AppTests/TestPlans/PerformanceBaselines.json` and commit it.

**Expected:** every absolute budget of VIEWS-G222 (decision D-63) holds, and no check is slower
than twice its baseline by more than half its budget. The large-fixture suites pass. The
baselines are compared only in this plan (or with `MACEXPLORER_PERF_BASELINES=1`); the default
test plan checks the absolute budgets only.

**Record:** section 1.2 (machine key, macOS version, the summary line of each run).

#### 1.3 Recordings on macOS 26 (A11Y-G080, A11Y-G094)

1. On macOS 26: `scripts/test.sh ExplorerSystem`. Its
   `AccessibilityPreferencesReaderTests.theRecordingMatchesTheSliderTableOfThisMacOS` reads the
   text-size table of System Settings read-only and compares it with the recording of D-78.
2. On macOS 26: `scripts/test.sh ExplorerPreview`. Its
   `ThumbnailViewsTests.invertColoursCannotBeIgnoredPerView` checks that
   `.accessibilityIgnoresInvertColors()` still has no effect.
3. On both versions, with Settings ▸ Accessibility ▸ Text size set to *Follow system*: move
   System Settings ▸ Accessibility ▸ Display ▸ Text size to 12 pt, then 15 pt, then 24 pt. After
   each move, run `defaults read com.apple.universalaccess FontSizeCategory` in Terminal, then
   activate MacExplorer and look at the item names. Move the slider back to Default at the end.

**Expected:** steps 1 and 2 pass. In step 3 the `global` value reads `S`, `XL` and `AX2`, and
MacExplorer's text changes to 85 %, 125 % and 175 % (compare with View ▸ Text Size ▸ Smaller and
Bigger, which step through the same values) when the app becomes active again. If step 1 fails,
the slider table changed: update `AccessibilityPreferencesReader.recordedSliderPositions`,
A11Y-G080 and D-78. If step 2 fails, the modifier works on that macOS: record it, because the
"Keep photos in original colours" option of A11Y-G094 becomes possible.

**Record:** section 1.3.

### 2. Keyboard and shortcuts

Open *Help ▸ Shortcut Diagnostics…* for these procedures: its *Test a key* field shows which
keys macOS reports and which command they run.

#### 2.1 Keyboard layout matrix (MENUS-G14, MENUS-G1, MENUS-G7)

1. Add the input sources U.S. (or ABC), German, Swiss German and French (System Settings ▸
   Keyboard ▸ Text Input ▸ Input Sources ▸ Edit… ▸ `+`).
2. Open a MacExplorer window on Documents with a few tabs.
3. For each input source, switch to it **while MacExplorer runs** (input menu in the menu bar).
4. For each row below, note the key the menu shows, press the physical keys that should fire
   it and check the result in the window and in Shortcut Diagnostics.

| Command (canonical chord) | U.S./ABC | German (measured) | Swiss German | French AZERTY |
|---|---|---|---|---|
| Back `⌘[` / Forward `⌘]` | `⌘[` / `⌘]` | `⌘Ö` / `⌘Ä` | record (typed `⌥⌘5` / `⌥⌘6`) | record (typed `⌥⇧⌘5` / `⌥⇧⌘` + the `) °` key) |
| Previous/Next Tab `⇧⌘[` / `⇧⌘]` | same | `⇧⌘Ö` / `⇧⌘Ä` | record | record |
| Previous/Next Tab `⌃⇧⇥` / `⌃⇥` | same | same | same | same |
| Zoom In `⌘+` | `⌘=` (hidden) and `⇧⌘=` | `⌘+`, `⌘` keypad `+` | record (typed `⇧⌘1`) | `⌘=` (hidden) and `⇧⌘=` |
| Zoom Out `⌘−` / Actual Size `⌘0` | same | same | same | `⌘−` / record `⌘` + the `à 0` key |
| Size All Columns to Fit `⌃+` | `⌃=` (hidden) | `⌃+`, `⌃` keypad `+` | record (typed `⌃⇧1`) | `⌃=` (hidden) |
| Hidden Items `⇧⌘.` | same | `⇧⌘.` | `⇧⌘.` | record (`⇧⌘;`) |
| Status Bar `⌘/` | `⌘/` | `⌘ß` | record (typed `⇧⌘7`) | record (typed `⇧⌘:`) |
| Help `⌘?` / F1 | `⌘?` / fn F1 | unreachable / fn F1 (system `⇧⌘ß`) | record / fn F1 | record / fn F1 |
| Settings `⌘,` | same | same | same | `⌘` + the `, ?` key |
| Tabs `⌘1`…`⌘9` | same | same | same | record: `⌘` + the `& 1` key (no `⇧`) expected |
| Layouts `⌃⇧1`…`⌃⇧8` | same | same | same | record (6 is risky) |
| Group By `⌃⌘0`…`⌃⌘7`, Sort By `⌃⌥⌘1`…`⌃⌥⌘7` | same | same | same | record (0 and 6 are risky) |
| `⌥⌘L`, `⌥⌘C`, `⌥⌘V` | same | same | same | same (labelled letters) |
| `⌘⌫` / `⌦`, `⌥⌘⌫` / `⇧⌦` | same | same | same | same |
| Global new window `⌥⌘E` (from another app) | physical E | physical E | physical E | physical E |
| Type-ahead `@`, `é`, `ê` in a folder with such names | `⇧2`, `⌥E`+E, `⌥I`+E | `⌥L`, `´`+E, `^`+E | `⌥G`, `´`+E, `^`+E | the `@` key, the `é` key, `^`+E |

**Expected:** every row passes on all four layouts: the menu shows the key that fires the
command. The German column matches the measured values on macOS 26 (MENUS-G1: Back `⌘Ö`, Forward
`⌘Ä`, Status Bar `⌘ß`, Zoom In `⌘+`, Hidden Items `⇧⌘.`; ⌘⌫ fires Move to Trash and ⌘⌦ does not).
On French AZERTY, `⌘` + the `& 1` key selects tab 1 and `⌃⇧` + the `é 2` key selects Large Icons;
bindings that work only by key position are marked "Works by key position (AZERTY)" in Settings
▸ Keyboard (MENUS-G7). Cells that say "record" are filled with what you observe; a binding
that cannot be typed is moved and the change recorded.

**Record:** section 2.1 (the completed matrix, one cell per command and layout: menu key, keys
that fire it, pass/fail).

#### 2.2 Live input-source switch (MENUS-G14, MENUS-G2)

1. With U.S. active, open a window, *Help ▸ Keyboard Shortcuts* and Settings ▸ Keyboard.
2. Switch the input source to German without quitting MacExplorer.
3. Check the Go menu, the tooltip of the Back button, the Keyboard Shortcuts window, Settings ▸
   Keyboard and the help page *Keyboard* (*Help ▸ MacExplorer Help*). Press `⌘Ö`.
4. Define an App Shortcut for "Refresh" (System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ App
   Shortcuts ▸ `+` ▸ MacExplorer ▸ Refresh), return to MacExplorer and look at the tooltip and
   the help; remove the App Shortcut afterwards.
5. Switch back to U.S.

**Expected:** without relaunch, the menu shows Back `⌘Ö`, the tooltip reads "Back (⌘Ö)", the
Keyboard Shortcuts window and the help show `⌘Ö`, Settings shows "US: ⌘[" in the secondary
column, and `⌘Ö` goes back. The App Shortcut is shown as the effective chord of Refresh. After
switching back everything shows `⌘[` again.

**Record:** section 2.2.

#### 2.3 System and assistive-technology collision matrix (MENUS-G24)

With the release build and a real key window, on macOS 26 and on the newest macOS. This matrix
also verifies the manual parts of MENUS-G9, MENUS-G17, MENUS-G19, MENUS-G20 and A11Y-G050.

| Situation | Steps | Expected |
|---|---|---|
| Default macOS settings | Press every binding of the Windows preset (Help ▸ Keyboard Shortcuts lists them) | Each fires its command; none triggers Mission Control, a screenshot, an input-source switch, Spotlight or Force Quit |
| `⌃1`–`⌃9` desktops enabled | System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ Mission Control: turn on "Switch to Desktop 1…9"; press `⌃⇧1`, `⌃⌘1`, `⌘1`; assign `⌃1` to a command in Settings ▸ Keyboard | Extra Large Icons, Group By Name, tab 1; no desktop switch; no conflict badge on the three chords; the recorder shows the badge "macOS: Switch to Desktop 1 (on)" for `⌃1` (MENUS-G15, MENUS-G19) |
| Input sources `⌃Space` / `⌃⌥Space` enabled | Add a second input source; press both chords | The input source changes; MacExplorer does nothing; no binding shows a conflict |
| VoiceOver on (`⌘F5`) | Press `⌃⌥⌘1`, then VO-Tab and `⌃⌥⌘1`; open Settings ▸ Keyboard | The first goes to VoiceOver, the second sorts by Name; "VoiceOver" badges are shown with the tooltip "While VoiceOver is on, press VO-Tab first"; *Avoid VoiceOver keys* is offered and, when turned on, moves Sort By to `⌥⌘1`…`⌥⌘7` (MENUS-G17) |
| VoiceOver on, global hotkey | Press `⌥⌘E` in another app | A new MacExplorer window opens; VoiceOver is unaffected |
| Full Keyboard Access on | System Settings ▸ Accessibility ▸ Keyboard ▸ Full Keyboard Access; Tab into the list; press Space, `⌃⇥`, `⇧⌘]` (German `⇧⌘Ä`) | Record what Space and `⌃⇥` do; Quick Look works with Space or File ▸ Quick Look; tabs switch with `⇧⌘]` / `⇧⌘[` (MENUS-G20, A11Y-G050) |
| Editing rename / address / search field | In each field press `⌦`, `⇧⌦`, `⌘←`, `⌘→`, `⌘↑`, `⌘↓`, Home, End, `⌘⌫`, F2, F4, `⌘C`, `⌘V`, `⌘X`, `⌘Z`, then `⌥↩`, `⌃↩`, `⌥⇥`, `⌃⇥` in the rename field | Only text editing happens (F4 opens the address history); no file is trashed, deleted, opened or navigated, no new rename starts; the committed name contains no newline or tab (MENUS-G9) |
| File list focused | `⌘X` then `⌘V` in another folder; `⌘C` / `⌘V`; `⌘C` / `⌥⌘V` | Move and copy of files with the cut marker |
| Unknown-owner system entries | Press `⌃⌘S` and `⇧⌘F` | The navigation pane toggles and Recents opens; if not, the binding is moved and the change recorded |
| `⌥⇧⌘⎋`, `⌥⌘⎋` | Review only, do not press | No binding uses them and the recorder cannot assign them |
| fn state | Toggle System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ Function Keys ▸ "Use F1, F2, etc. keys as standard function keys", reactivate MacExplorer | Help and tooltips switch between "fn F2" and "F2" (MENUS-G12) |
| Keyboard without keypad | On the tree and the Details header use `⌥→`, `→`, `←`, `⌃+` | Expand all, expand, collapse and Size All Columns to Fit work |

**Expected:** every row passes on both macOS versions, or the binding is moved and the change is
recorded with its reason.

**Record:** section 2.3 (one result per row and macOS version; attach the *Copy Report* output
of Shortcut Diagnostics for each version).

#### 2.4 Keyboard-only smoke test K1–K34 (A11Y-G133, A11Y-G040)

Do not touch the mouse or trackpad. Run every row in configuration (c) by hand; (a) and (b) are
covered by `AppTests/KeyboardOnlyE2ETests` (record "auto" when the suite passed in `make test`)
and are run by hand only when the suite has a known issue for that row.

- (a) Keyboard navigation off (System Settings ▸ Keyboard ▸ Keyboard navigation)
- (b) Keyboard navigation on
- (c) Full Keyboard Access on (System Settings ▸ Accessibility ▸ Keyboard ▸ Full Keyboard Access)

| # | Mouse-only interaction | Keyboard path to perform (Windows preset) |
|---|---|---|
| K1 | Rubber-band selection | ⇧-arrows, ⇧Home/⇧End, ⇧PgUp/⇧PgDn; ⌥-arrows + ⌥Space; ⌘A; ⌥⌘A; ⌥⇧⌘A |
| K2 | ⌘-click toggle | ⌥-arrows move the focus, ⌥Space toggles |
| K3 | Drag to move | ⌘X, then ⌘V at the destination; Edit ▸ Move To ▸; ⌘C then ⌥⌘V |
| K4 | Drag to copy | ⌘C then ⌘V; Edit ▸ Copy To ▸ |
| K5 | ⌥⌘-drag to make an alias | ⌘C then Paste Alias (⌃⌘V); Create Alias (⌃⌘A) |
| K6 | Right-drag drop menu | After ⌘C: Paste, Move Item Here, Paste Alias; or "Always ask what to do when dropping" |
| K7 | Drop onto a segment, tab or pane node | Move To ▸ / Copy To ▸ list the other tabs' folders, pins and recent destinations |
| K8 | Drop onto an app | File ▸ Open With ▸ <app> |
| K9 | Drop onto the Trash or a drive | ⌘⌫ or ⌦; Move To ▸ <volume> |
| K10 | Drag a tab to reorder | Window ▸ Move Tab Left / Right (⌃⇧PgUp / ⌃⇧PgDn) |
| K11 | Tear a tab out, merge windows | Window ▸ Move Tab to New Window; Window ▸ Merge All Windows |
| K12 | Drag a pin or a section heading to reorder | Context menu (⇧⌘M) Move Up / Move Down; sections in Settings ▸ Navigation |
| K13 | Drag a column header | Header menu Move Column Left / Right; Choose Details Move Up / Move Down |
| K14 | Drag a column divider | Choose Details width field; Size Column to Fit; Size All Columns to Fit (⌃+) |
| K15 | Double-click a column divider | Focus the header, ⇧⌘M ▸ Size Column to Fit |
| K16 | Click a header to sort | View ▸ Sort By ▸ <column>, Ascending / Descending (⌃⌥⌘1…⌃⌥⌘7) |
| K17 | Hover filter on a header | Header menu Filter “<column>”; command bar Filter ▾ |
| K18 | Click a group chevron | ←/→ on the focused header; ⌃⌘← / ⌃⌘→ |
| K19 | Click a breadcrumb chevron | Focus the breadcrumb (F6 or Tab), ←/→ between segments, ↓ opens the subfolder menu |
| K20 | Drag a pane splitter | VoiceOver/Switch Control: the splitter is adjustable; plain keyboard: record the missing command (open issue 1 of A11Y-G040) |
| K21 | Middle-click a folder | ⌘↩ Open in New Tab; ⌥⌘↩ Open in New Window |
| K22 | Middle-click a tab | ⌘W; focused tab: Space, then ⌘W; ⇧⌘M or the custom action Close Tab |
| K23 | Hover the tab "×" | "×" visible on keyboard focus; ⌘W; custom action |
| K24 | Hover actions on Home cards | Visible on focus; custom actions; context menu |
| K25 | Infotips on hover | Shown after focus rests 1 s; the Details pane (⌥⌘I) |
| K26 | Slow click to rename | F2; File ▸ Rename |
| K27 | Spring-loaded folders | ⌘X/⌘V; during a drag Space springs the target |
| K28 | Swipe back/forward | ⌘[ / ⌘], ⌘↑ Up |
| K29 | ⌥-click a chevron | ⌥→ on the focused row; ⌃⌘→ Expand All Groups |
| K30 | Drag the Gallery scrubber | Focus the scrubber: ↑/↓ month, PgUp/PgDn year, Home/End |
| K31 | Thumbnail size slider | ⌘+ / ⌘− |
| K32 | Drag window edges or the title bar | Window ▸ Move & Resize; Full Keyboard Access; Accessibility Keyboard |
| K33 | Drag items into another app | ⌘C here, paste in the other app |
| K34 | Drag files from another app in | Copy in the other app, ⌘V here |

**Expected:** every row reaches its result without a pointing device in each configuration;
every focus stop shows a focus ring; no focus trap. K20 records the VoiceOver/Switch Control
path until Appendix A adds a plain-keyboard command.

**Record:** section 2.4 (the K1–K34 table with one result per configuration).

#### 2.5 Other keyboard and menu checks

Each row once per required macOS version.

| ID | Steps | Expected result |
|---|---|---|
| TAB-015 | Keyboard-only pass over the tab strip with Full Keyboard Access on and off: F6 to the strip, ←/→, Space, ⇧F10, ⌃⇧PgDn, type "do" | Focus ring on the active tab; arrows move focus without activating; Space/↩ activate; ⇧F10 opens the tab menu; the active tab moves right; typing focuses the first tab starting with "Do" |
| NAV-095 | VoiceOver and Full Keyboard Access pass over the address bar | With Full Keyboard Access, → moves between segments, ↩ navigates, ↓ opens the subfolder menu; without it, F6 into the address bar enters edit mode; VoiceOver reads segments and chevrons with their labels |
| A11Y-G047 | Full Keyboard Access pass: 30 × Tab and 30 × ⇧Tab from the item list in each keyboard mode; Tab through every dialog | The A11Y-G047 order (tab strip, navigation bar, address bar, search, command bar, navigation pane, content, details/preview pane, status bar) and back; hiding a pane removes it from the loop; Return triggers the default button, Esc cancels, no destructive button is default |
| CMD-450 | With Keyboard navigation on, open a pop-up in Settings and in the Create Archive sheet with Space and with ↓; choose with ↩; open again and press ⎋ | The pop-up opens with both keys; ↩ chooses; ⎋ keeps the old value |
| CMD-453 | Keyboard-only pass through each sheet: conflict, delete confirmation, Properties, every Settings tab, Choose Application, Customize Command Bar | Tab visits all controls in visual order (text fields and lists only with Keyboard navigation off); ⎋ leaves embedded lists and popovers; no trap |
| CMD-436 | ⌃⌘Space in the rename field, the address field and the search field; insert an emoji | The Character Viewer opens and the emoji is inserted at the caret; Edit ▸ Emoji & Symbols exists in English and German |
| MENUS-G3 | Switch to the German layout, open Shortcut Diagnostics, press ⌘Ö in *Test a key* | The report lists ⌘? as unreachable and Back as reachable on the physical Ö key; the field shows key code, characters, modifiers and the matched command (Back) |
| MENUS-G11 | Add the Japanese Romaji input source, rename a file and compose Japanese text; press ↩ during composition | ↩ confirms the composition and does not commit the rename; list keys do nothing while text is marked |
| MENUS-G15 | Toggle "Switch to Desktop 1" in System Settings while a ⌃1 assignment is shown in Settings ▸ Keyboard; return to MacExplorer | The badge changes between "macOS: Switch to Desktop 1 (on)" and "macOS shortcut, currently off" without relaunch; "Open Keyboard Shortcuts…" opens System Settings ▸ Keyboard |
| MENUS-G22 | Define an App Shortcut for "Duplicate" (System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ App Shortcuts) for MacExplorer; check the File menu, Settings ▸ Keyboard and the help; remove it | The chord fires Duplicate, Settings shows "Set by macOS (App Shortcuts)" and does not allow editing it, the help page on App Shortcuts mentions localized titles |
| TAB-031, MENUS-G18 | With the German layout and Safari frontmost (MacExplorer hidden, then with no windows), press ⌥⌘E; change "Open MacExplorer from anywhere" to open a tab, then to bring the front window; turn the shortcut off | A new window opens at the start location (Home) and MacExplorer is active; the other modes add a tab or bring the window forward; with the switch off ⌥⌘E does nothing; no Accessibility or Input Monitoring permission is requested |

**Record:** section 2.5.

### 3. Assistive technologies

#### 3.1 VoiceOver walkthroughs (A11Y-G132)

VoiceOver at default verbosity (turn it on with ⌘F5). Run the twelve scripts with the system
language English, then repeat them with the system language German, where the expected phrases
are the German catalog values of the same announcements (A11Y-G021 to A11Y-G028 in
[the accessibility specification](plan/features/10-a11y.md)). Use the fixture files.

| # | Steps | Expected phrases (English) |
|---|---|---|
| 1 | Start in Documents; ⌘L, type `~/Downloads`, Return | "Address, edit text"; then "Downloads, 42 items"; focus on the first item |
| 2 | Select `report.docx` in Downloads, ⌘C, ⌘[ back to Documents (which has `report.docx`), ⌘V, then ⌘S or VO to "Skip this file" and VO-Space | "report.docx copied"; "Replace or Skip Files, The destination already has a file named report.docx"; "No items copied. 1 item was skipped." |
| 3 | Select `move-1.txt` … `move-3.txt`, ⌘X, VO-arrow over them, open `Archive`, ⌘V | "3 items cut"; each item reads "…, cut, …"; "Moved 3 items to Archive" |
| 4 | F2 on a file, type `report:final`, fix the name, Return | "edit text, report selected"; the invalid-character message; "Renamed to <new name>" |
| 5 | ⌘⌫ on a file, then ⌘Z | "Moved 1 item to the Trash"; the undo announcement; the item is back and focused |
| 6 | In Documents ⌘F, type `invoice`, ↓ into the results, VO-⌘-Space | "Search Documents, search text field"; "23 results"; the actions list "Show in Enclosing Folder" |
| 7 | ⌘T, ⌃⇥, Window ▸ Move Tab Right, ⌘W | "New tab, Home"; "Documents tab selected"; "Tab moved to position 2 of 2"; "Tab closed. Documents tab selected" |
| 8 | In Documents, View ▸ Group By ▸ Date Modified; VO-U Headings rotor, choose "Last week", ← | "Grouped by Date modified"; the rotor lists "Today", "Yesterday", "Last week"; "Last week, 12 items, collapsed" |
| 9 | F6 to the navigation pane, ↓ to Downloads, ⇧⌘M ▸ Move Down | "Quick access, heading"; "Downloads, pinned"; "Downloads moved to position n of m" |
| 10 | ⌘I on `report.docx`, Tab through General, ⌃⇥ to Details | "report.docx Properties, window"; "Size: <size> (<bytes> bytes)" with the spoken size; the Details tab |
| 11 | ⇧⌘P, F6 into the pane with `report.pdf` selected; then select `report.docx` and, where available, a Pages, Numbers, Keynote, XLSX and PPTX file | "Preview pane shown"; "Preview: report.pdf"; VoiceOver reads the PDF text; for each Office/iWork file record whether VoiceOver reads the text (A11Y-G016) |
| 12 | VO-⌘-Space on a file and on a folder; run each action | Open, Quick Look, Open in New Tab (folders), Rename, Copy, Cut, Copy as Path, Move to Trash, Properties, Show Context Menu; each works |

**Expected:** in both languages every expected phrase is heard (VoiceOver's own additions such as
"row 3 of 42" are allowed), nothing is announced twice, focus never ends in an unlabelled
element, and "selected" is spoken exactly once per item. This also verifies the manual parts of
A11Y-G002 (script 3), A11Y-G006 (8), A11Y-G007 (9), A11Y-G008 (12), A11Y-G013 (2), A11Y-G015 (10),
A11Y-G016 (11), A11Y-G023 (6), A11Y-G026 (4), A11Y-G027 (3) and A11Y-G028 (1 and 7: VoiceOver does
not say the folder name twice).

**Record:** section 3.1 (one result per script and language, with the phrases that differed).

#### 3.2 Other VoiceOver passes

| ID | Steps | Expected result |
|---|---|---|
| A11Y-G003 | Set Settings ▸ Accessibility ▸ item descriptions to Full; VO onto an item; VO-⌘-/ | The label adds size, date, tags and cloud status; the other properties are reachable as "More content" |
| A11Y-G004 | In Details, VO-arrows across Name, Date Modified and Size; VO-Space on a header | Table navigation by row and column; the sorted header ends with "sorted ascending/descending"; sizes and dates are spoken in full ("2.10 megabytes") |
| A11Y-G009 | In a grouped folder with 3 cut items, VO-U | Exactly four rotors: Headings, Selected Items, Cut Items, Tabs; Cut Items lists the three items; choosing a tab in the Tabs rotor selects it |
| A11Y-G017 | Space to open and close Quick Look with VoiceOver on and with Zoom on | The panel title is the display name; after closing, VoiceOver and Zoom focus are on the last previewed item |
| A11Y-G041 | Select three non-adjacent items with VoiceOver commands only | The three items are selected and the status bar shows "3 items selected" |
| A11Y-G141 | Read the Accessibility chapter of the help (*Help ▸ MacExplorer Help*) and docs/guide/12-accessibility.md with VoiceOver | Headings navigate, every image has alt text, nothing is conveyed by images only; the keyboard page contains K1–K34 |
| NAV-160 | VoiceOver pass over the navigation bar; open a folder with 42 items | Breadcrumb group "Address", segments "Path component n of m", chevrons "Subfolders of <name>"; the announcement "<name>, 42 items" |
| TAB-076 | VoiceOver pass over the tab strip in English and German | Tab group with tabs; title as label, path as help; the custom actions Close Tab, Duplicate Tab, Close Other Tabs, Move Tab to New Window, Move Tab Left/Right; the A11Y-G028 announcements in both languages |
| PANE-038 | VoiceOver walkthrough of the navigation pane | Rows read name, level and expanded state; the eject button is its own element "Eject “<volume>”"; truncated rows show their full name as tooltip |
| PANE-060 | VoiceOver on the Gallery scrubber, VO-Shift-↑/↓ (increment, decrement) | Adjustable with the month as value; increment moves one month |
| PANE-167 | VoiceOver walkthrough of Home and of every Properties tab; operate each tab with Full Keyboard Access | The rating reads "3 stars", the capacity donut "Used … of …"; every control is reachable and changeable by keyboard, OK applies |
| VIEW-194 | VoiceOver on, ⇧↓ three times in a list | The count is announced once per change ("3 items selected"), debounced; with "Announce selection changes" off nothing is announced |
| SRCH-005 | VoiceOver on, type "re" in the search field, ↓ twice | The drop-down is read as the list "Suggestions" and each highlighted row is spoken |
| SRCH-029 | VoiceOver on, search Documents for `invoice` | The result count is announced once when gathering finishes and not while typing |
| SRCH-073 | Keyboard-only pass over the search scope bar with VoiceOver | F6 reaches the bar after the command bar; ←/→ move between items; VoiceOver announces the toolbar "Search options" |
| SEARCH-G012 | VoiceOver on a tag tab (open the red tag) in English and German | VoiceOver reads "Red, tag" / „Rot, Tag“; the tooltip reads "Items tagged “Red” on This Mac" |

**Record:** section 3.2.

#### 3.3 Voice Control (A11Y-G134 steps 1–7, A11Y-G060, A11Y-G061, A11Y-G062)

Turn on System Settings ▸ Accessibility ▸ Voice Control. Run in English and, where the German
Voice Control language is available, in German. Open Documents in Details with the navigation
pane shown.

1. Say "Show names". Compare the names with the tooltips of the navigation-bar, command-bar,
   breadcrumb, tab and status-bar controls (A11Y-G060).
2. Say "Click Back", "Click Forward", "Click Up", "Click New Tab", "Click Close Tab", "Click
   Downloads" (navigation pane), "Click Quarterly Report" (list), "Click See more" (A11Y-G061).
3. Say "Show numbers", then "Click 12".
4. Say "Show grid", then "Click 5".
5. Say "Drag Quarterly Report to Archive" (a folder in the list); repeat onto a navigation-pane
   node, a breadcrumb segment and a tab (A11Y-G062).
6. Say "Press Command X", "Click Documents" (navigation pane), "Press Command V".
7. Say "Right-click Quarterly Report", "Click Rename", dictate a new name, "Press Return".

**Expected:** steps 1–4, 6 and 7 do what they say; the names of step 1 equal the tooltips. Step 5
is recorded with its result for each of the four targets (moved, copied, nothing). When
synthesized drags fail, the help page *Voice Control and Switch Control* documents cut and paste
by voice as the supported path.

**Record:** section 3.3 (results per step and language, macOS version, the four drag results).

#### 3.4 Switch Control and Accessibility Keyboard with Dwell (A11Y-G134, A11Y-G063)

1. Switch Control with a single keyboard switch (System Settings ▸ Accessibility ▸ Switch
   Control): scan to a file, open its actions, perform Cut; scan to a folder and Paste; close a
   tab; open Properties and change an attribute (for example Locked).
2. Accessibility Keyboard (System Settings ▸ Accessibility ▸ Keyboard ▸ Accessibility Keyboard)
   with Dwell turned on (in the Accessibility Keyboard's panel options or under Pointer Control,
   depending on the macOS version): rest the pointer over items, tabs and navigation-pane nodes
   without a drag; rest on a selected item's name.

**Expected:** step 1 succeeds without hover, drag or a timed double action; while Switch Control
runs every tab shows "×" and slow-click rename is off. In step 2 resting performs nothing but the
dwell click: no node expands on hover, no rename starts by resting.

**Record:** section 3.4.

#### 3.5 Sticky Keys drags (A11Y-G111)

1. Turn on System Settings ▸ Accessibility ▸ Keyboard ▸ Sticky Keys.
2. Latched: press ⌥ once, then drag a file from Documents onto `Archive`. Watch the label next
   to the pointer, drop, and check whether the file was copied or moved.
3. Locked: press ⌥ twice, drag another file onto `Archive`, drop; press ⌥ again to unlock.
4. Repeat steps 2 and 3 with ⌘ for a drop onto a mounted disk image (another volume) and with
   ⌥⌘ (alias).
5. Read the help: Files ▸ Drag and drop (the Sticky Keys paragraph).

**Expected:** a locked modifier works for the whole drag and the label always names the
operation that is performed. For a latched modifier the label and the operation agree as well;
record whether the latched key survived until the drop. The help paragraph describes what you
observed.

**Record:** section 3.5 (latched and locked results per modifier, macOS version).

#### 3.6 Timing, Slow Keys and spring-loading (A11Y-G112, A11Y-G065, A11Y-G064, NAV-G013)

| ID | Steps | Expected result |
|---|---|---|
| A11Y-G112 | Turn on Slow Keys (System Settings ▸ Accessibility ▸ Keyboard); type-ahead "inv" in Documents slowly | Type-ahead keeps collecting the letters (timeout at least 3 s) and selects `invoice-1.txt` |
| A11Y-G065 | Walk the timed-interaction inventory of A11Y-G065 in [the accessibility specification](plan/features/10-a11y.md) row by row | Each row's alternative works: F2 instead of a slow click, Return/⌘↓ instead of a double-click, adjustable type-ahead delay, Space for spring-loading, the invalid-character popover still open after 10 s, infotips stay while hovered and close with Esc |
| A11Y-G064 | Drag a file over a folder, a tab, a navigation-pane node and a breadcrumb segment and press Space; repeat with Settings ▸ Accessibility ▸ spring-loading "Space bar only" and rest 5 s | Space opens each target at once; with "Space bar only" resting opens nothing |
| NAV-G013 | Turn on spring-loading, drag a file over Back and over Up and wait | Back and Up spring after the system delay; cancelling the drag returns to the original folder |

**Record:** section 3.6.

#### 3.7 Accessibility Inspector audit (A11Y-G131)

Open Xcode ▸ Open Developer Tool ▸ Accessibility Inspector and choose MacExplorer as the target.
For each window state below run Audit ▸ Run Audit, then inspect label, value, role, help,
actions and custom actions of every element type of A11Y-G001 to A11Y-G018 with the inspection
pointer. Finally toggle the Inspector's display settings (Increase Contrast, Reduce
Transparency, Reduce Motion, Differentiate Without Colour) once and look at the window.

States (from A11Y-G130): (1) Details of a fixture folder, grouped and ungrouped, sorted
descending; (2) Large icons, List, Tiles, Content; (3) search results and the empty search state;
(4) Home with all sections expanded and one collapsed; (5) Gallery; (6) This Mac; (7) navigation
pane expanded to a deep folder; (8) tab strip with 15 tabs; (9) preview pane with image, PDF,
text, video and "No preview available."; (10) Details pane; (11) Properties, every tab;
(12) Replace or Skip Files; (13) File Conflicts; (14) File Operations window compact and
expanded with a paused and an error row; (15) rename with the invalid-character popover;
(16) Choose Details; (17) Move to folder picker; (18) Settings, every tab; (19) empty folder;
(20) access-denied folder; (21) address bar in edit mode with suggestions.

**Expected:** each audit has 0 issues, or each remaining issue is justified in the record;
highlighted frames match the drawn elements; no unlabelled group appears in the hierarchy.

**Record:** section 3.7 (issue count and justification per state for the release's macOS
version; attach the audit results as screenshots or saved reports).

### 4. Display settings and visual review

#### 4.1 System display settings matrix (A11Y-G135)

For each setting: turn it on, look at the A11Y-G130 states that the row names (at least
Details, Large icons, Home, the navigation pane, the preview pane and Properties), take a
screenshot of the window, then turn the setting off. The automated rows (light and dark, app
text size 225 % in German, app-level overrides) are screenshots of
`AppTests/DisplaySettingsSnapshotE2ETests` in `build/snapshots/a11y/`; check that they exist.

| Setting (System Settings) | Also verifies | Expected result |
|---|---|---|
| Accessibility ▸ Display ▸ Increase contrast | A11Y-G090, VIEW-146, VIEW-140, VIEWS-G246, PANE-167 | Separators are stronger, the selection has a 1-pt border, focus rings have the 2-pt outline, cut and hidden badges are visible (hidden icons at 60 % with `eye.slash`), the capacity track has a border, breadcrumb separators are visible, chrome is solid, labels over a picture background get a plate; toggling updates open windows without relaunch |
| Accessibility ▸ Display ▸ Reduce transparency | A11Y-G091, TAB-001, PANE-167 | Chrome, tab strip, drop HUD, infotips and the Gallery scrubber are opaque (no content shows through) |
| Accessibility ▸ Display ▸ Show borders (macOS 26.1 and later) | A11Y-G091 | Icon-only buttons draw a 1-pt border |
| Accessibility ▸ Display ▸ Reduce highlighting effects (macOS 26.4 and later) | A11Y-G091 | No drop-target glow and no selection shine |
| Accessibility ▸ Display ▸ Differentiate without colour | A11Y-G092 | Cut items show the scissors badge, hidden items `eye.slash`, compressed/encrypted names their badges, tag dots one shape per colour |
| Accessibility ▸ Display ▸ Reduce motion (Accessibility ▸ Motion where the macOS version has it) | A11Y-G100, A11Y-G017, MAC-G004, NAV-101, VIEW-146, PANE-167 | Walk the animation inventory of A11Y-G100: tab reorder, group collapse, refresh, layout switch, icon zoom and scroll-to-item are instant; Quick Look opens without the zoom from the icon; swipes play no slide; drags still follow the pointer |
| Accessibility ▸ Display ▸ Text size at the largest position, MacExplorer in German, Settings ▸ Accessibility ▸ Text size: Follow system | A11Y-G080, A11Y-G083 | Text at 225 %; no label is clipped mid-word in the states; truncated names use the middle ellipsis and show a tooltip |
| Appearance ▸ Sidebar icon size: Small, Medium, Large | A11Y-G082, PANE-016 | Navigation-pane rows and icons match Finder's for each size (screenshots side by side) and change without relaunch; capacity bars and eject buttons resize |
| Appearance ▸ Show scroll bars: Always | A11Y-G102, A11Y-G103 | Scroll bars are visible in every scrolling surface and never cover the last row or column |
| Accessibility ▸ Display ▸ Invert colours | A11Y-G094 | Thumbnails and previews are inverted with the screen like everything else (no exemption exists, 1.3); MacExplorer never tints them in Dark Mode |
| Accessibility ▸ Display ▸ Colour filters | A11Y-G094, A11Y-G092 | No information depends on hue (badges and text still tell the state) |
| Accessibility ▸ Display ▸ Pointer ▸ Pointer size at maximum | A11Y-G110 | While dragging a file, the drop label is fully visible next to the pointer and not covered by it |
| Accessibility ▸ Zoom at 8× with "Follow keyboard focus" | A11Y-G029 | Arrowing through 50 items keeps the focused item inside the zoomed view |
| Accessibility ▸ Audio ▸ "Flash the screen when an alert sound occurs" | A11Y-G121 | Typing ":" in the rename field flashes the screen and shows the note |
| Accessibility ▸ Captions (a caption style, "Prefer closed captions and SDH") | A11Y-G120 | A movie with an embedded subtitle track shows captions in the preview pane in the system caption style |

**Expected:** every row passes. Attach one screenshot per row and macOS version.

**Record:** section 4.1 (pass/fail and screenshot file name per row).

#### 4.2 Increase Contrast measurement (A11Y-G093)

1. Turn on Increase contrast. Open Documents in Details, cut one file (⌘X, so it is ghosted),
   turn on hidden items and the coloured names for compressed and encrypted files (VIEW-114),
   and open This Mac for a capacity bar.
2. Open Digital Color Meter (Applications ▸ Utilities), set it to *Display in sRGB*, and measure
   the foreground and background of: secondary text (Date Modified column) on the row
   background; the ghosted name; the blue and green coloured names; the capacity track border
   against its surroundings; the keyboard focus ring.
3. Repeat in Dark Mode, and with `accessibility.increaseTextContrast` set to *Always* in
   Settings ▸ Accessibility.
4. Compute each contrast ratio with the WCAG formula: linearize each sRGB channel c (0–1) as
   c / 12.92 when c ≤ 0.04045, else ((c + 0.055) / 1.055)^2.4; luminance L = 0.2126 R +
   0.7152 G + 0.0722 B; ratio = (L1 + 0.05) / (L2 + 0.05) with L1 the lighter colour.

**Expected:** text reaches at least 4.5:1 (3:1 at 18 pt or 14 pt bold), the capacity track border
and the focus ring at least 3:1, with Increase Contrast on in light and dark mode.

**Record:** section 4.2 (each measured pair as hex values and the ratio). A failing value is a
bug; A11Y-G093 is not ticked until it is fixed.

#### 4.3 Snapshot and visual review

Render the review matrix with `make snapshots` (English and German, light and dark, into
`build/snapshots/`; `LAYOUTS="extraLargeIcons mediumIcons smallIcons"` renders the other icon
layouts) and look at every image.

| ID | Steps | Expected result |
|---|---|---|
| VIEW-002 | Compare the Extra large icons snapshots, light and dark | 256-pt icons with centred labels; pictures, PDFs and image folders show previews; the selection has the rounded rectangle and the label pill |
| VIEW-140 | Snapshots with hidden items shown, all eight layouts | Hidden icons at 50 %, labels in the secondary colour |
| VIEW-142 | Active and inactive selection, light and dark; change the system accent colour (System Settings ▸ Appearance) | Accent colour while the list is focused, grey otherwise; the accent change updates live |
| VIEW-146 | Snapshots light and dark, then with Increase contrast on | Correct colours in both appearances; no hard-coded colour is visible |
| TAB-012 | Tab strip snapshots, light and dark | The active tab has the selected fill and a primary title; inactive tabs have no fill and secondary titles |
| CMD-510 | Main window snapshots on first launch, English and German | Rows in the order tab strip, navigation bar, command bar; the command bar shows the default items of Appendix A §6.1 |
| TAB-077 | Launch with `-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES` and take a window snapshot | The strip starts left of the traffic lights on the right, tab order is mirrored, ← moves focus visually left, the menu reads "Close Tabs to the Left" |
| VIEWS-G246 | Set a dark picture as background of an icon view (View Options, ⌘J) in light and dark mode | Labels stay legible; Details ignores the background; nothing is written into the folder |

**Record:** section 4.3.

### 5. Installation, permissions and system integration

#### 5.1 Disk image window (MAC-G085, G-05)

1. `make dmg`, then `hdiutil verify build/MacExplorer-<version>.dmg`.
2. Open the DMG in Finder. Look at its window on a display that runs at 1× (a non-Retina
   external display) and on a Retina display (2×). Without a 1× display, check both
   representations of the background:
   `tiffutil -info "/Volumes/MacExplorer <version>/.background/background.tiff"` and
   `tiffutil -extract 0 "/Volumes/MacExplorer <version>/.background/background.tiff" -out /tmp/dmg-1x.tiff`,
   then open `/tmp/dmg-1x.tiff` in Preview.
3. Drag MacExplorer onto the Applications alias, eject the DMG and launch the installed copy.

**Expected:** `hdiutil verify` passes; there is no licence agreement; the window shows the app
icon, the Applications alias, the volume icon and the background with "Drag MacExplorer to
Applications" and „MacExplorer in den Ordner „Programme“ ziehen“ with the arrow to the alias,
sharp at 1× and at 2× and not cut off. The installed copy launches.

**Record:** section 5.1 (screenshots at 1× and 2×).

#### 5.2 Installation, first run and removal

In the test account, unless a row says otherwise.

| ID | Steps | Expected result |
|---|---|---|
| G-04 | `make install` with MacExplorer running; launch the installed app; `make uninstall`, then `make uninstall PURGE=1` after reinstalling | The running instance quits first, the app lands in /Applications and launches; uninstall removes it and resets the default folder handler, `NSFileViewer`, the login item and the global shortcut; PURGE also removes settings and data |
| G-05 | Smoke test of the DMG-installed copy: open a window, navigate, copy and paste a file, open a tab, show the preview pane | Everything works |
| MAC-G077 | Launch MacExplorer from the mounted DMG | The "Move to Applications" info bar appears and Make Default is disabled; no system default changes |
| MAC-G076 | Install, make MacExplorer the default file manager, then use Help ▸ Uninstall MacExplorer… | The confirmation lists each step, the summary reports each result, the app ends in the Trash, Finder is the folder handler again and "Show in Finder" in another app reveals in Finder |
| DEV-199 | Fresh install without Full Disk Access: go through the first-run assistant, skip the Full Disk Access step once, then grant it (System Settings ▸ Privacy & Security ▸ Full Disk Access) | The step explains the access and opens the pane; skipped, the app stays usable and the Trash shows its banner; granted, the check mark appears; the step is not shown again |
| DEV-106 | Remove Full Disk Access again and open the Trash; move a file to the Trash and undo | The card "MacExplorer needs Full Disk Access to show the Trash." appears; trashing and undo work; granting access removes the card on the next activation |
| DEV-200 | Run `make signing-identity` (once), rebuild and reinstall with `make install`; open the Desktop before and after | The app is signed with "MacExplorer Local Signing" and Desktop access survives the rebuild without a new prompt |
| MAC-G080, NAV-151 | Reset the privacy decisions of the app (`tccutil reset All de.macexplorer.MacExplorer`), set the system language German, open the Desktop and deny the prompt | The prompt shows the German usage text; after the denial the folder shows the placeholder with Open Privacy Settings, no modal alert |
| OPS-072 | Deny Documents access (System Settings ▸ Privacy & Security ▸ Files & Folders) and copy a file into Documents | The message names Documents and offers Open Privacy Settings, which opens the Privacy & Security pane |
| OPS-069 | Fill a small disk image (`hdiutil create -size 20m -fs APFS -volname Small /tmp/small.dmg`, open it, copy a larger folder into it) and click Open Storage Settings in the error | System Settings ▸ General ▸ Storage opens |
| DEV-204, OPS-066 | As an administrator: copy a file into a root-owned test folder (`sudo mkdir /Library/MXTest`); choose *Continue as Administrator*; first cancel the system authentication prompt, then repeat and approve it | No helper is offered or installed (D-55); cancelling the prompt skips the item and copies nothing; after approval the copy succeeds and Edit ▸ Undo does not offer it; remove the test folder afterwards |
| DEV-161 | As a standard user, copy a file into /Applications | "You'll need to provide administrator permission to copy to this folder." with Continue…, Skip, Cancel; Continue… asks for authorization and copies |
| DEV-162 | Open another user's home folder | The empty state with Open as Administrator (Read-Only) and Get Access Permanently…; both work after authentication |
| PANE-121 | Edit the permissions of a root-owned test folder in Properties ▸ Security | Administrator authentication is requested and the change is visible with `ls -le` |
| PANE-122 | Take ownership of a test folder in Properties ▸ Security ▸ Advanced | Authentication is requested and `stat` shows the new owner |
| CMD-253 | Install Font for All Users… on a valid `.ttf` | Administrator authorization is requested; the font lands in /Library/Fonts; cancelling writes nothing |
| MAC-G071 | Crash a debug build (`kill -SEGV <pid>`) and relaunch | The info bar "MacExplorer quit unexpectedly last time." appears once; nothing is sent over the network |
| MAC-G072 | As a standard user, Help ▸ Collect Diagnostics… ▸ Create, with and without "Include file and folder names" | The ZIP lands on the Desktop; without names, `unzip -p` of the ZIP piped to `grep "$HOME"` finds nothing |
| MAC-G070 | With the previous release installed (disk image and Homebrew), choose MacExplorer ▸ Check for Updates… and Install and Relaunch | The app quits and opens again as the new version; `~/Library/Logs/MacExplorer/update.log` ends with "updated" (disk image) |

**Record:** section 5.2.

#### 5.3 Default file manager and requests from other apps

| ID | Steps | Expected result |
|---|---|---|
| DEV-192 | Settings ▸ Advanced ▸ Make Default; run `open ~/Documents` in Terminal; Restore Finder; repeat `open ~/Documents` | Documents opens in MacExplorer, then in Finder again; the setting shows the state read back from the system |
| DEV-193, MAC-G062 | With MacExplorer as default, use "Show in Finder" in Safari's Downloads and in Xcode; open two files of one folder | MacExplorer opens the folder in a new tab with the items selected; two folders give two tabs |
| DEV-203 | With MacExplorer as default, File ▸ More Options ▸ Show in Finder on a file | Finder reveals the file (never MacExplorer) |
| CMD-257 | With MacExplorer as default, open the context menu of a file and of a folder; use Services and Show in Finder | Quick Look, Duplicate, the Tags row, Services ▸ and Show in Finder are present and work |
| DEV-194 | Finder ▸ select a folder ▸ Quick Actions/Services ▸ Open in MacExplorer; also Reveal in MacExplorer on a file | The folder opens in MacExplorer; the file is selected in its folder |
| MAC-G081 | After `/System/Library/CoreServices/pbs -update`, use the three services from Finder's context menu in English and German | „In MacExplorer öffnen“, „Neuer MacExplorer-Tab hier“ and „In MacExplorer zeigen“ appear in German and each works |
| MAC-G091 | Turn Terminal's "New Terminal at Folder" and "New Terminal Tab at Folder" services on and off (System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ Services) and open a folder's context menu; hold ⌥ in the File menu | The services appear only while enabled; "Open in Terminal (New Tab)" opens a new Terminal tab |
| DEV-128 | Open in Terminal on a folder with Terminal and with iTerm2 set in Settings ▸ Integrations | The chosen terminal opens at the folder |
| DEV-129 | `make install-cli`, then `mxopen ~/Documents`, `mxopen -R ~/Documents/report.pdf`, `mxopen --new-window ~/Documents`, `mxopen --tab ~/Documents`, `mxopen --help` | Each option does what its help says |
| DEV-195 | Run OpenFolder, RevealFile and NewWindow from the Shortcuts app; open `macexplorer://open?path=…` | Each action and URL works |
| MAC-G082 | Open the Shortcuts app with the system language German and add a MacExplorer action; say a German phrase to Siri | The actions have German names; the phrase runs the action |
| MAC-G060 | After granting Automation for Terminal (System Settings ▸ Privacy & Security ▸ Automation), run the AppleScript snippets of docs/integrations with `osascript` | `target of front window`, `selection`, `insertion location`, `reveal` and `set target` work as documented |
| MAC-G061 | Run the Raycast script command and the Alfred workflow of docs/integrations against a running MacExplorer | Both return or open the current folder and selection |
| MAC-G090 | File ▸ Folder Actions Setup… on a test folder and attach a folder action | Folder Actions Setup opens for that folder and the action runs |
| SRCH-093 | Services ▸ Search in MacExplorer on text selected in TextEdit; the Shortcuts action "Search Files in MacExplorer"; assign ⌃⇧⌘F as the global search shortcut and press it in another app | Each opens the search in MacExplorer; the global search shortcut is unassigned until you set it |
| NAV-047 | Type `zsh` in the address bar and press Return | Terminal opens at the current folder |
| OPS-012 | On macOS 26, in the test account: quit MacExplorer, run `defaults write de.macexplorer.MacExplorer EnablePasteboardPrivacyDeveloperPreview -bool yes`, use MacExplorer for one session (menus, command bar, context menus, a pending cut for 10 s), then quit and run `defaults delete de.macexplorer.MacExplorer EnablePasteboardPrivacyDeveloperPreview` | No pasteboard access prompt appears except when you paste |
| SEARCH-G006 | In the test account `defaults write com.apple.finder FXDefaultSearchScope -string SCcf`, open the onboarding search page; install a test configuration profile that sets `search.defaultScope` | The page shows Finder's setting; with the profile the pop-up is disabled with "This setting is managed by your organization."; remove profile and default afterwards |

**Record:** section 5.3.

#### 5.4 Windows, Dock, login and Finder integration

| ID | Steps | Expected result |
|---|---|---|
| TAB-001 | Set System Settings ▸ Desktop & Dock ▸ "Prefer tabs when opening documents: Always", open three windows, look at the menus | No AppKit tab bar, no "Show Tab Bar"/"Show All Tabs" items, exactly one "Merge All Windows" |
| TAB-026 | Set "Double-click a window's title bar to" Zoom, Minimize, Do Nothing and double-click empty tab-strip space each time | Zoom, minimize, nothing; never a new tab |
| TAB-050 | Open three windows, invoke Mission Control and App Exposé, open the Dock's window list | Every window appears with its title |
| TAB-051 | Right-click the Dock icon (English and German) | Pinned Folders ▸, Frequent Folders ▸, New Window, New Tab, then the system items; choosing a pin opens it |
| TAB-054 | Hover the green window button; use Window ▸ Fill and Center | The tiling menu appears and works |
| TAB-071, DEV-196 | Turn on "Open MacExplorer at login", log out and in; check System Settings ▸ General ▸ Login Items; turn it off | MacExplorer starts at login and restores the session per its setting; the login item is listed while on and gone when off |
| TABS-G8 | Two Spaces with Stage Manager off and on: windows on both Spaces, open a folder from another app on Space 2; log out with "Reopen windows when logging back in" and log in | The folder opens in a tab on Space 2 without switching Spaces; windows return to their Spaces; record the macOS 26 behaviour |
| MAC-G030 | On a test account with a customised Finder sidebar, run the onboarding import of Finder favourites | Finder's favourites appear in Finder order with Finder's names; import pins them without duplicates |
| MAC-G031 | Add two servers to Finder's Connect to Server favourites, run the import | "Server favorites (2)" appears and the servers are imported; no password is read |
| MAC-G032 | Turn on the experimental "Add pins to Finder's sidebar" in a test account and pin a folder | The self-test runs; the folder appears in Finder's sidebar, or the setting turns off with "Finder's sidebar can't be changed on this Mac." |
| VIEWS-G250 | Toggle Show Library Folder in the home folder's View Options | Finder shows the same state for ~/Library |
| NAV-G030 | Turn on Settings ▸ General navigation click; navigate with and without System Settings ▸ Sound ▸ "Play user interface sound effects" | The click plays only with both on; with UI sounds off the Settings row shows the note and the System Settings button |
| SRCH-069 | Change Indexed Locations… and its "Spotlight Settings…" button | Settings opens on the Search tab; the button opens System Settings ▸ Spotlight |
| SRCH-065 | On a Mac with Apple Intelligence, turn on natural language search and search "pdfs from last week" | The text becomes an editable AQS query with `ext:pdf` and a date restriction; on a Mac without Apple Intelligence the setting is absent |
| SRCH-032 | Without Full Disk Access, search ~/Library/Mail | The search completes without an alert; the footnote lists the folder and offers the Full Disk Access button |

**Record:** section 5.4.

### 6. Localization

#### 6.1 German Windows 11 terminology spot check

MacExplorer quotes some German Windows 11 terms verbatim and uses Windows terms for Windows-only
concepts (D-12, D-40). The glossary entries of the three verbatim terms were verified from public
sources; this check confirms them, and the concept terms, on a real installation. The full
resource-extraction procedure is in
[LOCALIZATION.md](LOCALIZATION.md#verifying-windows-and-finder-terms).

1. On a German Windows 11 (25H2 or newer) PC or virtual machine, open File Explorer.
2. Create a new folder twice in one folder; copy a file into its own folder twice; copy several
   files onto existing files; open the View menu, the panes and the navigation pane.
3. Note the German text Windows shows for each row and compare it with MacExplorer's term.

| Concept | MacExplorer (German) | Where to look in Windows |
|---|---|---|
| New folder (verbatim) | „Neuer Ordner“, „Neuer Ordner (2)“ | The new folders of step 2 |
| Copy name (verbatim) | „Name - Kopie“, „Name - Kopie (2)“ | The copies of step 2 |
| Conflict check box (verbatim, „Objekte“ under D-12) | „Für alle aktuellen Objekte wiederholen“ | The check box of the conflict dialog (Windows: „… Elemente …“) |
| Navigation pane | „Navigationsbereich“ | View ▸ Show / the pane menu |
| Details pane | „Detailbereich“ | View ▸ Show |
| Preview pane | „Vorschaubereich“ | View ▸ Show |
| Quick access, Home, Gallery | „Schnellzugriff“, „Start“, „Katalog“ | Navigation pane |
| Address bar, status bar | „Adressleiste“, „Statusleiste“ | View ▸ Show ▸ Status bar; the address bar's context menu |
| Item check boxes (D-12) | „Kontrollkästchen für Objekte“ | View ▸ Show (Windows: „… Elemente“) |
| File name extensions, hidden items | „Dateinamenerweiterungen“, „Ausgeblendete Objekte“ | View ▸ Show (Windows: „Ausgeblendete Elemente“) |
| Copy as path | „Als Pfad kopieren“ | A file's context menu |

**Expected:** every term equals the Windows text, or the difference is a recorded decision
(D-12 „Objekte“ for „Elemente“, D-39 „Einsetzen“ for „Einfügen“, Mac terms for Mac concepts).
A verbatim term that differs is corrected in `Glossary.json`, the catalogs and the tests before
the release (the release gate of OPS-G041 then blocks until it is verified again).

**Record:** section 6.1 (the Windows text per row, Windows version and build). Keep Windows
screenshots outside the repository.

#### 6.2 German system pass

With the system language German (G-06), then once with French to check the English fallback.

| ID | Steps | Expected result |
|---|---|---|
| G-06 | Open every window, menu, dialog, context menu and Settings tab; trigger an error message; hover tooltips | Everything is German with the D-12/D-39/D-40 terms and the informal „du“; numbers, dates and sizes use German formats (`1.234 KB`, `25.09.2026 14:03`); with French everything is English |
| MAC-G084 | Search "Quick Look" and „Übersicht“ in the Help menu's search field; press ⌘? | The topic is listed for both search terms and opens its page; ⌘? opens the help window |
| CMD-508 | Read *Help ▸ Coming from Windows* | It covers Space = Quick Look, ⌘D = Duplicate, ⌘E = Eject, the ⌃ layout keys, the per-layout keys and the ribbon mapping |
| CMD-049 | Type "Extract" into the Help menu search field | File ▸ Extract All… is listed and runs |

**Record:** section 6.2.

#### 6.3 Finder and macOS terms on a new macOS (OPS-G041)

On each new macOS major release, run `python3 -I scripts/extract-system-terms.py build/terms/macos-<version>.json --all-known`
and diff the result with the file of the previous release
([LOCALIZATION.md](LOCALIZATION.md#finder-and-macos-strings)).

**Expected:** no term MacExplorer relies on changed; a changed term is updated in the glossary and
the catalogs.

**Record:** section 6.3 (macOS versions compared, changed terms).

### 7. Hardware, network and cloud

One run on either macOS version is enough unless a row names a version.

#### 7.1 Removable media, devices and disk images

| ID | Steps | Expected result |
|---|---|---|
| PANE-008 | Insert a USB stick, then remove it with ⏏ and with ⌘E | The stick appears under This Mac and as a root node with ⏏; ejecting removes it from every window |
| DEV-027 | Insert a USB stick and an SD card on a Mac without Full Disk Access; copy, rename, trash and search on the stick | The external-drive and SD card symbols; the Removable Volumes prompt shows MacExplorer's text; file operations work; a card with DCIM offers Import Pictures and Videos… |
| DEV-014 | Open a file of the stick in Preview, eject the stick | The alert names Preview and offers Force Eject…, Try Again, Cancel; MacExplorer's own tabs and previews do not block |
| DEVICES-G6 | Delete a file on a USB stick with Settings ▸ Files "Move to Trash" and with "Delete immediately" for removable drives | Moved to the stick's Trash and undoable, or the permanent-delete confirmation every time |
| DEV-011 | Attach an ext4-formatted USB stick | "This disk isn't readable by macOS" with Format…, Eject, Open Disk Utility; no alert of MacExplorer's own |
| DEV-024 | Attach a BitLocker-encrypted USB stick | It is labelled "Windows partition (NTFS, ReFS or BitLocker)" |
| DEV-025 | Insert an SD card with a DCIM folder with AutoPlay set to "Ask every time" | The notification offers Open folder, Import photos and videos, Take no action, and each works |
| DEV-028 | Connect a camera (PTP) | It appears under Devices and drives, read-only, with a browsable DCIM tree; copying a photo out gives the original file |
| DEV-029, PANE-014 | Connect an iPhone, trust the Mac, browse DCIM, import one photo | The iPhone appears with its name and symbol; the photo is imported |
| PANE-064 | Add Phone Photos… and import into ~/Pictures/Imported | The sheet offers three choices and the import lands in the folder |
| DEV-030 | Connect an Android phone in MTP mode and in PTP mode | MTP shows "Switch your phone to “Transfer photos (PTP)”…"; PTP is browsable read-only |
| DEV-037 | With an optical burner, burn a test ISO to a CD-RW with Verify on | The burn and the verification succeed |
| DEV-038 | Put CD-RW media in the drive, add files, Finish Burning; Erase Disc… | The disc is readable; erase offers Quick and Full |
| DEV-040 | Insert an audio CD in an external optical drive | Tracks appear as .aiff files that play and copy; ⌘E ejects |
| DEV-008 | On This Mac, use About This Mac and Disk Utility from the context menu on macOS 26 | System Settings ▸ About (or System Information) and Disk Utility open |
| PANE-117 | Create Encrypted Disk Image… from Properties ▸ Advanced, then mount the image | An AES-256 image is created after the password prompt and mounts after entering it |
| SRCH-012 | Mount a test image with indexing off (`sudo mdutil -i off /Volumes/<name>`) and search This Mac | Its matching file appears with "include non-indexed drives" on and not with it off |
| SRCH-022 | Search a folder on that image | The non-indexed banner names the path; Don't Show Again and the Settings check box work |
| SEARCH-G015 | Tag a file on that image red and open the red tag view | The banner lists the volume; "Scan These Drives (slower)" finds the file |
| SRCH-102 | Turn On Indexing for This Volume… on that image | Administrator authentication is asked before `mdutil -i on` runs |
| DEV-168 | Check an item inside a folder named `x.noindex` in Properties ▸ Advanced | "Indexed by Spotlight: No" and the Spotlight Privacy Settings… link |

**Record:** section 7.1.

#### 7.2 Displays, mice and trackpads

| ID | Steps | Expected result |
|---|---|---|
| TAB-017 | With two displays, tear a tab out onto the second display | The new window follows the pointer and keeps the tab's history and selection |
| TABS-G4 | Undock and re-dock a MacBook with three windows on the external display | All windows stay visible on the remaining display; nothing is lost on re-dock |
| TABS-G7 | Put a window in full screen on an external display, then disconnect it | The window returns on a visible screen with a valid frame |
| DEV-146 | Run a slide show (⌥⌘Y) on an external display | Full screen on that display; ←/→, Space and ⎋ work |
| NAV-100 | Use a 5-button mouse's back and forward buttons over the content | Back and forward |
| NAV-101 | Two-finger swipe on a trackpad and swipe on a Magic Mouse with "Swipe between pages" on | Back and forward |

**Record:** section 7.2.

#### 7.3 Network

Needs a real SMB server or NAS, a second Mac and, where named, a Windows PC.

| ID | Steps | Expected result |
|---|---|---|
| NAV-049 | Type `\\server\share\sub` in the address bar | The share mounts and the folder opens |
| PANE-009, DEV-041 | Open Network with a Mac, a Windows PC and a printer on the local network | The hosts appear under Computer, Printers, Media Devices; a NAS lists its shares |
| DEV-043 | Open a NAS in Network and open a share | The share mounts and opens; the address shows `smb://server` or `\\server` per the setting |
| DEV-044 | Map Network Drive… on a real SMB server with a label | The share mounts, appears under Network locations and survives a relaunch |
| DEV-046 | Connect as a registered user with "Remember this password in my keychain", disconnect, reconnect | No password prompt the second time |
| DEV-048 | Disconnect a share while a file of it is open in TextEdit | The confirmation with a destructive Disconnect appears |
| DEV-052 | Unplug the network while a share is open | The share is shown disconnected; the window stays responsive |
| DEV-054 | Delete a file on an SMB share | The permanent-delete confirmation appears at once |
| DEV-056, PANE-137 | Share a test folder on the network (Properties ▸ Sharing, File Sharing on) and connect from another Mac | The folder shows "Shared" and the other Mac reaches it; turn sharing off afterwards |
| DEV-060 | With a share open, add a file from a Windows PC | It appears within 10 s; no `.DS_Store` is created on the share |
| DEVICES-G1 | Connect to a Mac as Guest and as a user | The header reads "Connected as: Guest" / "Connected as: <user>" |
| DEVICES-G2 | Share Screen… on another Mac with Screen Sharing on | Screen Sharing opens the connection |
| DEVICES-G3 | Remote Desktop… to a Windows Pro PC with Windows App installed | Windows App opens the connection |
| PANE-153 | Properties of a mounted SMB share from a NAS; Disconnect | Network Volume, server URL, "Connected as" and protocol; Disconnect unmounts |
| PANE-154 | Make an alias of a file on a NAS share, eject the share, then ⌥⌘R on the alias | The share is remounted (system authentication), then the original is selected |
| VIEW-204 | Keep a share folder open and change a file from another Mac | The change appears without Refresh |
| OPS-048 | Unplug the network during a copy to an SMB share, then reconnect | The row shows "Waiting for network…" and resumes after reconnecting |
| OPS-121 | Copy to and from an SMB share, with a conflict | The same File Operations window and dialogs as local copies |
| SRCH-016 | Search on an SMB share of a Mac and of a NAS | Results arrive with the non-indexed notice; Stop ends the crawl within 1 s |
| SEARCH-G005 | Mount an SMB share and search with the Shared scope | The Shared segment appears after mounting and searches only network volumes |

**Record:** section 7.3.

#### 7.4 iCloud Drive and other cloud providers

Needs a test Apple Account with iCloud Drive and, where named, OneDrive or Google Drive.

| ID | Steps | Expected result |
|---|---|---|
| NAV-009 | Open a folder in iCloud Drive; ⌘L | The breadcrumb reads `iCloud Drive › …`; edit mode shows the real path |
| NAV-021 | Look at the cloud indicator of an iCloud Drive folder while a file uploads | The indicator and its popover show the state; Manage iCloud Storage… opens System Settings |
| DEV-061 | With OneDrive and iCloud Drive installed | Both appear in the navigation pane |
| DEV-062 | An iCloud Drive folder with a cloud-only and a downloading file | The Status column shows the states and the progress |
| DEV-064 | Always Keep on This Device on a folder in iCloud Drive and in OneDrive | The folder downloads and stays downloaded |
| DEV-065 | Free Up Space on a downloaded iCloud file | The file becomes cloud-only |
| DEV-066, OPS-058 | Copy a cloud-only file to the Desktop | "Downloading … from iCloud Drive…" first, then a complete copy |
| DEV-067, VIEWS-G274 | With "Optimize Mac Storage", browse a large cloud-only folder (iCloud Drive and OneDrive) in every layout | Nothing downloads (check the status column and the provider's activity) |
| MAC-G008 | Quick Look a cloud-only iCloud file with "Download cloud files for Quick Look" off and on | Off: thumbnail only, the file stays cloud-only; on: the file downloads and previews |
| PANE-080 | Details pane of an online-only OneDrive photo | A thumbnail or the cloud-badged icon; the file stays online-only |
| DEV-068 | Create a conflict by editing a file on two Macs | The conflict badge; Resolve Conflicts… keeps the chosen version |
| MAC-G041 | Move a file out of iCloud Drive | The warning sheet appears before anything moves; Cancel leaves it in place |
| MAC-G043 | Share a folder from iCloud Drive, then trash it as owner | "Delete Shared Folder?" with the lose-access text |
| MAC-G045 | With Google Drive installed, move a file out of it | The provider's own warning appears |
| PANE-049 | Have a shared iCloud folder | Home's Shared section lists it with Shared by and Date modified |
| PANE-074 | Details pane of a shared iCloud file (read-write and view-only) | "Shared by <name> · You can make changes" and "… · View only" |
| SRCH-014 | Search from Home for an evicted iCloud file | The file is found |

**Record:** section 7.4.

#### 7.5 Freeing space of cloud files

DEV-210, DEV-211. The tests use fakes only, so whether a provider really gives space back is checked here.
Run it for iCloud Drive, OneDrive and Google Drive (**Stream files**), each with a test account.

**Use one new test file and nothing else.** Do not run *Free Up Space in …* for the whole cloud, do not
use a rule, and do not touch files that were there before. Keep the original on the Desktop until the end.

1. Create the file: `head -c 5000000 /dev/urandom > ~/Desktop/mx-evict-test.bin && shasum -a 256 ~/Desktop/mx-evict-test.bin`.
   Write down the checksum.
2. In Settings ▸ Files ▸ Cloud set this cloud to **Right after the upload**, and every other one to **Never**.
3. In MacExplorer copy the file into the top folder of the cloud (Google Drive: into My Drive) and wait
   until the website of the provider shows it.
4. Wait up to five minutes. Expected: the Status column shows *Available when online*, and
   `stat -f "%Sf %b" <file>` prints `dataless` and `0` blocks (or a few).
5. Open the file's Properties: the size is still 5 MB. The website still shows the file.
6. Choose **Download Now**, wait for *Available on this device*, and compare the checksum with step 1.
7. Choose **Always Keep on This Device**, wait 15 minutes. Expected: the file stays downloaded.
8. Set the cloud back to **Never**, delete the test file in the cloud, then the original on the Desktop.

| Result | Meaning |
|---|---|
| Steps 4 to 7 as expected | Eviction works for this provider. Note provider, app version and macOS version. |
| A notification says that the cloud kept the files, or doesn't say whether files are uploaded | MacExplorer behaves as designed; freeing is not possible for this provider. Note the log lines of `log show --last 30m --predicate 'subsystem == "de.macexplorer"'`. |
| The checksum differs, the file is missing on the website, or a file you did not choose became online-only | **Release blocker.** Stop, set every cloud to **Never**, and keep the original. |

The default of the setting (`AppSettings.CloudFreePolicy.standard`, D-135) changes only after this passed
for OneDrive and Google Drive.

**Record:** section 7.5.

### 8. Mouse, drag and drop, and other apps

| ID | Steps | Expected result |
|---|---|---|
| OPS-001, OPS-010 | Copy in MacExplorer and paste in Finder; copy in Finder and ⌘V / ⌥⌘V in MacExplorer; cut in MacExplorer and ⌘V in Finder | Copies, copies, moves (⌥⌘V), copies (Finder ignores the cut) |
| OPS-007 | Drag a Mail attachment and a Photos image into a folder | Real files appear with the promised names |
| OPS-030 | Drop a folder and a file onto the MacExplorer Dock icon | The folder opens in a new tab; the file is shown selected in its folder |
| OPS-033 | Drag a file from MacExplorer to the Dock Trash | It is trashed and disappears from the view |
| OPS-034 | Drag a file into Mail, Terminal and Finder | Attached; escaped path inserted; copied or moved; MacExplorer never deletes the source |
| OPS-036 | Drag 5 items | The system badge "5"; inside MacExplorer's Details the list formation |
| OPS-051 | Copy a large file into a folder open in Finder | Finder shows a progress bar on the arriving item |
| OPS-G012 | Interrupt a Finder copy into a folder open in MacExplorer | The partial item shows "Partial copy (Finder)" |
| NAV-011 | Drag the address bar's location icon into Finder, TextEdit and another folder | An alias (or a copy with ⌥) in folders, the path in TextEdit; the folder is never moved |
| NAV-019 | Drag a file from Finder onto a breadcrumb segment of another volume | The file is copied there |
| NAV-020 | Drag a breadcrumb segment into Terminal | The folder's path is inserted |
| NAV-G022 | Drop a file onto another user's ~/Public/Drop Box | The warning sheet appears once; Cancel copies nothing |
| TAB-007 | Open 10 tabs and close them by clicking repeatedly at one spot | Consecutive tabs close; widths recompute after the pointer leaves the strip |
| TAB-021 | Hover tabs, then drag a tab | The tooltip shows name and path; no tooltip while dragging |
| TAB-082 | Press a tab's icon for 0.5 s and drag it to Terminal, then to the Dock Trash | The path is inserted; the Trash neither moves nor deletes the folder |
| MAC-G001 | Open the Quick Look panel, switch tabs and windows, deactivate and reactivate the app | The panel follows the selection, hides and returns |
| MAC-G004 | Open and close Quick Look with and without Reduce motion | The zoom from and to the icon, none with Reduce motion |
| MAC-G006 | Select 5 images, open Quick Look in full screen, press ⌘↩ and Play | The index sheet and the slideshow work; ⎋ leaves full screen |
| MAC-G009 | Compare the Quick Look panel's buttons and a PNG's context menu | Rotate, Markup and Open With are offered where the help says |
| MAC-G051 | Download a large file with Chrome into an open folder | A progress bar and (x) on the icon; Details shows the percentage; the preview pane shows the download state |
| SRCH-089, SEARCH-G016 | Save a search and a tag view, open the files in Finder | Finder shows them as Smart Folders with the same items |
| SEARCH-G014 | Tag and untag a file in Finder while the tag view is open | It appears and disappears within 3 s |
| CMD-195 | Run a Shortcuts Quick Action on a file | The shortcut runs with the file |
| CMD-216 | Send To ▸ Mail Recipient with two files | A new message with both files attached |
| CMD-218 | Send To ▸ AirDrop with a folder to another Mac | The folder arrives |
| DEV-138 | Share a file via Messages | The share picker opens and the file is sent |
| DEV-139 | AirDrop a file to an iPhone | The file arrives |
| DEV-147 | Print a photo as a contact sheet to PDF | The PDF shows the contact sheet |
| DEV-148 | Play a video on an Apple TV with the AirPlay button | Playback on the Apple TV |
| DEV-131 | Visual Look Up on a photo of a landmark and on a blank image | Results, or "No results found for this image." |
| DEV-154, PANE-130 | Restore a file from a real Time Machine disk; open Properties ▸ Previous Versions of a document with an older backup | Versions are listed; Restore asks first and restores |
| PANE-140 | Set a custom folder icon in Properties ▸ Customize | Finder shows the icon too |
| VIEW-154 | Install a third-party Quick Look thumbnail extension (for example for Markdown) and look at a matching file in Large icons | The extension's thumbnail appears |
| OPS-096 | On a Mac with Pages, Numbers and Keynote installed, open File ▸ New | Pages, Numbers and Keynote documents are offered and each creates a document the app opens |

**Record:** section 8.

### 9. Resources, energy and diagnostics tools

| ID | Steps | Expected result |
|---|---|---|
| TABS-G15 | With a debug build, run `memory_pressure -S -l warn`, then `-l critical`, with several tabs open | The app keeps running; warm tabs shrink as specified; the `resources` log category shows one entry per transition (`make logs`) |
| VIEWS-G284 | `memory_pressure -S -l critical` with 10 tabs open | The app keeps running with all 10 tabs |
| TABS-G16 | 100 idle tabs (2 on an SMB share), all windows covered, for 10 minutes; Activity Monitor ▸ Energy and Instruments' Energy Log | Energy Impact stays near zero; no periodic wake-ups |
| VIEWS-G265 | `sudo fs_usage -w -f filesys <pid>` for 10 idle minutes with an external HDD attached | No access to the HDD |
| VIEWS-G285 | Record launch, navigation and scrolling with Instruments' Points of Interest | All intervals and events of the spec appear under `de.macexplorer`, category Performance |

**Record:** section 9.

### 10. Documentation reviews

Open [FEATURES.md](FEATURES.md), its area pages in `docs/features/`, the [User Guide](USER_GUIDE.md)
and the in-app help, and check each entry.

| ID | What to check |
|---|---|
| NAV-170, NAV-171, NAV-172 | Documented as not applicable with their Mac alternatives (System Settings for Control Panel; device import; Go to Folder in system panels) |
| VIEWS-G253 | The user guide has the "what is remembered where" table |
| VIEW-128 | The Windows advanced settings that MacExplorer drops are listed in FEATURES.md and the user guide |
| OPS-055 | Encryption loss: not applicable, FileVault and encrypted images as alternative |
| OPS-121 | FTP write and MTP documented as not supported with their alternatives |
| SRCH-019, SRCH-039, SRCH-098 | Search in system dialogs and Stack by as not applicable; the Windows 7 search options mapped in "Coming from Windows" |
| CMD-175, CMD-047, CMD-105, CMD-217, CMD-418, CMD-454 | Ribbon, ribbon minimise, fax, touch long-press and underlined mnemonics as not applicable with their alternatives; Coming from Windows has the ribbon mapping table |
| CMD-350, CMD-354, CMD-433, CMD-437, CMD-440, CMD-442 | Menu bar focus, screenshots, Win+X, clipboard history, Win+Ctrl+F and Win+Shift+S mapped to their Mac alternatives |
| TAB-050, TAB-054 | Taskbar thumbnails, Win+1…9, snap layouts and shake mapped to the Dock, Mission Control and tiling |
| MAC-G070 | Own updater: asks before checking, daily check of the latest GitHub Release, verified disk image or `brew upgrade --cask` |
| DEV-198 | The user guide page "Using MacExplorer instead of Finder" with the what-moves / what-stays table |
| A11Y-G093 | The light-mode secondary-text contrast of 3.95:1 is recorded as a platform deviation |
| A11Y-G094 | Invert Colours documented as partially applicable with Dark Mode as alternative |
| G-12 | README, the user guide, KEYBOARD_SHORTCUTS, FEATURES, TROUBLESHOOTING, ARCHITECTURE, DEVELOPMENT, LOCALIZATION and CHANGELOG are accurate for the release and English; *Help ▸ MacExplorer Help* opens the bundled help |

**Expected:** each entry is documented as described.

**Record:** section 10.

### 11. Release gates

| Gate | Steps | Expected result |
|---|---|---|
| G-09 | A 30-minute exploratory session in the test account: all layouts, all panes, every dialog, a folder with 10,000 items, a network volume if available | No crash, hang or leaked window |
| G-10 | Covered by 3.1 (VoiceOver) and 2.4 (keyboard only) | Both passed |
| G-11 | Run `nettop -p MacExplorer` in Terminal during 10 idle minutes and during normal use without servers | No network traffic except user-initiated actions (server connections, Bonjour discovery, opening URLs); no update check; no telemetry |
| G-07 | Repeat the four priority scenarios by hand once: cut, copy and paste (with Finder); the address bar in every location type; tabs (new, close, reopen, reorder, tear out, merge, restore); the preview pane for every file type of G-07 | Everything works as specified |
| Window order | `ONLY=MacExplorerTests/AppE2E/SessionPlacementE2ETests scripts/test.sh` and the same for `WindowsE2ETests`, while nobody uses the Mac | No known issue recorded (with another app frontmost the window-order checks are recorded as known issues) |

**Record:** section 11.

### 12. Release record template

Copy everything below the line into `docs/releases/<version>.md`.

---

```markdown
# Release record <version> (build <build>)

- Date:
- Tester:
- Build: DMG checksum (`shasum -a 256 build/MacExplorer-<version>.dmg`):
- Machines and macOS versions (model, macOS version and build):
- System settings changed and restored:

Result values: pass, fail (with a note and a bug), n/a (with the reason).

## 1. Opt-in test runs
| Procedure | macOS 26 | Newest macOS | Notes |
|---|---|---|---|
| 1.1 Launch Services read-back (suite, Finder per entry point) | | | |
| 1.2 Performance plan (machine key, summary line), large fixtures | | | |
| 1.3 macOS 26 recordings, slider spot check | | | |

## 2. Keyboard and shortcuts
### 2.1 Layout matrix
| Command | U.S./ABC | German | Swiss German | French AZERTY |
|---|---|---|---|---|
| (one row per row of checklist 2.1: menu key / keys that fire / result) | | | | |

### 2.2 Live input-source switch
| Check | macOS 26 | Newest macOS |
|---|---|---|

### 2.3 Collision matrix
| Situation | macOS 26 | Newest macOS | Notes |
|---|---|---|---|
| (one row per situation of checklist 2.3) | | | |

### 2.4 K1–K34
| # | (a) | (b) | (c) | Notes |
|---|---|---|---|---|
| K1 … K34 | | | | |

### 2.5 Other keyboard and menu checks
| ID | macOS 26 | Newest macOS | Notes |
|---|---|---|---|

## 3. Assistive technologies
### 3.1 VoiceOver scripts
| # | English | German | Phrases that differed |
|---|---|---|---|
| 1 … 12 | | | |

### 3.2 to 3.6
| Section and ID or step | macOS 26 | Newest macOS | Notes |
|---|---|---|---|

### 3.7 Accessibility Inspector
| State | Issues | Justification | Attachment |
|---|---|---|---|
| 1 … 21 | | | |

## 4. Display settings and visual review
| Section and row | macOS 26 | Newest macOS | Screenshot or measured values |
|---|---|---|---|

## 5. to 11.
| Section and ID | macOS 26 | Newest macOS | Notes |
|---|---|---|---|
```

### Keeping this checklist complete

- Every CHECK.md entry whose Verified-by line has a "manual:" part, or that has a "(manual)"
  criterion, appears in this checklist. When a CHECK.md entry gains or loses a manual procedure,
  this file changes in the same change.
- This command lists the CHECK.md entries with a manual procedure that the checklist does not
  name (it prints nothing when the checklist is complete):

  ```sh
  comm -23 <(awk '/^##+ /{id=""} /^### [A-Z][A-Z0-9]*-G?[0-9]+ /{id=$2} /manual/{if (id != "") print id}' CHECK.md | sort -u) \
           <(/usr/bin/grep -oE '[A-Z][A-Z0-9]*-G?[0-9]+' docs/RELEASING.md | sort -u)
  ```
