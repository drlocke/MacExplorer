# INSIGHTS — project memory

Findings made while building MacExplorer. Read this before changing the build, localization or
platform integration. Newest entries at the top of each section.

## Reminder: when the project has an Apple Developer membership

**Look closely at FSKit again (owner's request, 2026-12-23).** With a Developer ID or App Store
signature MacExplorer could bring its own file system for servers (SFTP, FTP with writing, S3 …) that
macOS mounts like a drive. Today's builds are signed ad hoc, and `project.yml` rules out restricted
entitlements, because macOS refuses to launch an app that has them without a matching profile.

- `FSGenericURLResource` (macOS 26) opens a URL such as `ssh://`; the extension declares its schemes in
  `FSSupportedSchemes`. The entitlements are `com.apple.developer.fskit.fsmodule` and
  `com.apple.developer.fskit.mount`.
- To check first: whether a *Developer ID* profile may contain them (Apple confirmed only the App Store in
  the developer forums, thread 860680), how an extension in the sandbox reaches the SSH keys of the
  user, and the missing byte-range locks and high CPU load other developers report.
- Look at a File Provider extension at the same time: Mountain Duck 5 uses it for its Integrated mode. It
  brings offline files, status icons and Spotlight.
- Whatever talks to the server should stay independent of how its files are shown, so that FSKit or File
  Provider can replace the way they are shown later.

## Build and tooling

- **A package with a second library product** (its test-support target) gets one scheme per product,
  and its test targets are only in the generated `<Package>-Package` scheme: `xcodebuild -scheme
  <Package> test` fails with "Scheme … is not currently configured for the test action".
  `scripts/test.sh` picks the `-Package` scheme (app round 2, 2026-11-03).
- **The hosted test bundle compiles the test-support sources** (`project.yml`) instead of linking
  `ExplorerModelTestSupport` and `ExplorerDialogsUITestSupport`: linking a product that depends on
  ExplorerModel would put a second copy of every package next to the app's own.
- **The agent shell is zsh.** In the Claude Code Bash tool, commands run in zsh, which has no
  `PIPESTATUS` (`${PIPESTATUS[0]}` expands to nothing) and does not word-split `set -- $var`: exit
  codes after a pipe are lost. Run a command without a pipe when its exit code matters, or put the
  steps in a `#!/bin/bash` script (2026-11-03).
- **Spotlight and build copies.** Spotlight lists every app bundle it finds, so each build copy
  (DerivedData, per-package DerivedData, DMG staging, workspaces) showed up as one
  more "MacExplorer" next to the installed one. Spotlight skips every folder whose name ends in
  `.noindex`, including everything below it; a `.metadata_never_index` file inside a folder does not work
  on macOS 27 (only at a volume root). Hence `build/Products.noindex/MacExplorer.app` and the other
  `*.noindex` folders. Verified with probe bundles and `mdfind` (2026-11-03).
- **Xcode 27.2 type-checks large untyped `@Test(arguments:)` tables too slowly.** A 23-row array of
  `(String, [String])` tuple literals compiled with Xcode 26.5 but fails with Xcode 27.2 ("unable to
  type-check this expression in reasonable time", reported at the `@Test` macro expansion, not at the
  table). Give such tables an explicit type (`] as [(String, [String])])`).

- **zsh traps in scripts.** A `trap … EXIT` set inside a zsh function fires when that function returns,
  not when the script ends; set cleanup traps at the top level and let functions append to arrays
  of things to undo (mounts, temporary folders). The top-level EXIT trap does not run in command
  substitutions. A help text printed with a fixed line range (`sed -n '2,19p'`) silently loses its
  last line when the header grows; print the header up to the first line that is not a comment.

- **Script pitfalls (build-maintenance).** `URL.standardizedFileURL` removes `/private` only from paths
  that exist, so comparing the repository root (exists: `/tmp/…`) with a file that is about to be
  created (`/private/tmp/…`) can let a script write a file *inside* a repository under `/tmp`;
  compare `realpath()` of the existing parent folders instead. `diskutil image info` on an encrypted
  image blocks waiting for the passphrase even without a terminal (a session hung for two minutes);
  `hdiutil isencrypted <image>` answers `encrypted: YES` without the passphrase and without
  attaching. When renumbering IDs across files, match whole IDs (`\bD-104\b`): a plain
  `sed s/D-104/D-106/` also rewrote `CMD-104` in CHECK.md, the help and the command catalog.
  Interactive confirmations in scripts are testable with `/usr/bin/expect`; to test a confirmation
  prompt through `script -q /dev/null`, delay the piped answer (`(sleep 1; echo yes) | script …`):
  input that ends at once closes the pseudo-terminal before the child reads it.
- **App icon = Icon Composer document.** `App/Resources/AppIcon.icon` (icon.json + one SVG per
  layer) replaces the old `.appiconset`; there must not be a second `AppIcon` in an asset catalog.
  XcodeGen 2.46 does not know the `.icon` extension and would add it as a folder: `options.fileTypes`
  in `project.yml` declares `icon: {file: true, buildPhase: resources}`, after which Xcode runs actool
  on it and writes `Assets.car` (light, dark, tinted and clear Liquid Glass stacks) plus
  `AppIcon.icns` (the DMG volume icon reuses it). `ictool` inside Icon Composer.app renders any
  appearance headlessly (`scripts/render-icon.sh`); its renders are full bleed, the compiled icns
  has the system grid margin. Apple does not publish the icon.json schema; groups are listed front
  first, every property can be specialised per appearance with `<key>-specializations`.
- **Stale resource bundles:** Xcode's incremental build does not re-copy a package's resource
  bundle into test bundles or the app when its contents change (seen when a String Catalog got
  its first strings: every lookup returned the key). `scripts/dev/refresh-resource-bundles.sh`
  deletes the embedded copies before every test/build run; `scripts/test.sh` and
  `scripts/build.sh` call it.
- Parallel work packages must not share scratch files: each agent uses its own subfolder
  (one agent's helper files in the session scratchpad were overwritten by another).

- **String Catalogs need xcodebuild.** `swift build`/`swift test` copy `.xcstrings` files into
  the resource bundle uncompiled, so `String(localized:bundle:)` returns the key. All tests run
  through xcodebuild (`scripts/test.sh`); verified during planning.
- A package whose only product has the package's name gets an xcodebuild scheme of that name
  that includes its test target (`xcodebuild -scheme ExplorerCore test` works). With several
  products, only `<Package>-Package` contains the tests, and `-only-testing` does **not** prevent
  building broken sibling targets.
- XcodeGen supports package test targets in the app scheme (`- package: ExplorerCore/ExplorerCoreTests`),
  so `make test` builds everything once and runs all test bundles.
- Hosted app tests (`TEST_HOST` = the app) work from the command line; the app launches and the
  test bundle runs in-process.
- `.defaultIsolation(MainActor.self)` (SwiftPM 6.2) is used for Model, Design, UI and Commands
  packages; helpers that must be callable from anywhere are marked `nonisolated`.
- Hardened runtime is enabled only for Release: ad-hoc signed test bundles cannot be loaded into
  a hardened app (library validation).
- `/usr/bin/tar` is bsdtar 3.5 / libarchive 3.7: it reads and writes zip, 7z, tar, tar.gz/bz2/xz
  (`tar -a -cf x.7z …`) — no third-party archiver is needed. `ditto -c -k --sequesterRsrc` creates
  Finder-compatible zips.
- Scripts run with `set -euo pipefail`: a `grep` without a match inside `$(… | grep … | awk …)`
  fails the pipeline, and an assignment from that substitution ends the script **without any
  message**. Add `|| true` inside the substitution when "no match" is a valid answer and report it
  afterwards (`scripts/sign-release.sh`, identity lookup).
- Release signing (`scripts/sign-release.sh`): the only Mach-O in the bundle is
  `Contents/MacOS/MacExplorer`; the SwiftPM `*.bundle` folders in `Contents/Resources` hold no code
  and are sealed by the app's signature, and `mxopen` is a zsh script, also sealed as a resource.
  Do not `codesign` scripts or resource files separately: their signature would go into extended
  attributes, which copies can drop, and the app's resource seal already covers them.
- In CI, `scripts/make-dmg.sh` runs with `DMG_LAYOUT=0`: the Finder layout step needs Apple Events
  permission, which a hosted runner cannot grant.
- Without a paid Apple Developer Program membership nothing passes Gatekeeper: a free Apple Account
  only gets "Apple Development" certificates, and notarization needs a Developer ID. What a
  self-signed release certificate does buy is a stable designated requirement
  (`identifier "de.macexplorer.MacExplorer" and certificate leaf = H"…"`), so TCC grants (Full Disk
  Access, Desktop/Documents/Downloads) survive updates; an ad hoc requirement is the cdhash, which
  changes with every build. `sign-release.sh` checks for `certificate leaf` in self-signed mode.
- `security find-identity -v` lists only trusted identities; a self-signed certificate shows up as
  `CSSMERR_TP_NOT_TRUSTED` and only without `-v`. codesign signs with it anyway (by name or hash, with
  `--keychain` for a temporary keychain). Use `--timestamp=none` for it: the secure timestamp is
  only needed for notarization.
- The full `make test` does not fit a GitHub-hosted macOS runner (3 cores): it ran more than 100
  minutes without hanging (the test bundles run one after another, with coverage) and was still in
  ExplorerChromeUITests; window-size and main-thread budget checks failed there as well (a 200-tab
  switch took 39 ms against 16 ms with a load of only 1.8). CI therefore runs the CI test plan
  (`make test-ci`), and `make test` stays a local gate. A step-level `timeout-minutes` below the job
  limit plus `if: failure() || cancelled()` diagnostics (screenshot, `ps`, `sample`, the log tail)
  told a slow run from a hang.
- The first CI run of the CI plan found tests that only passed on a German Mac with real hardware:
  `LocalizationOverride.withLanguage("de")` only covers what runs inside the closure, so a view that
  loads later (in `ViewTesting.window(for:)`) or a `label` read afterwards is in the system language
  (the runner is English); a FAT image attached with `-owners on` is not writable for the runner's
  test process (`DiskImageFixture` now probes and skips); the runner's macOS declares no movie type
  for `.wtv`; and a virtual machine lacks some System Settings extensions. The plan's
  `skippedTests` entry did not skip that Swift Testing test; the test now checks `kern.hv_vmm_present`.
- A tolerance of 4 was not enough for the CI plan's main-actor budgets: one run measured a 35 ms
  median for the model's part of a 1,000-tab warm switch against 32 ms (4 ms × 2 for Debug × 4),
  while the run before passed. Timing on the shared 3-core runner varies by more than 2×, so the CI
  plan uses 8; the strict budgets stay with `make test` and `make perf` on a real Mac.

## Localization

- `String(localized:)` formats interpolated numbers with `Locale.current`, not with the forced
  `LocalizationOverride` language ("1.023 bytes" in an English lookup on a German machine).
  Formatters take an explicit `locale:` (Core: `FormattingLocalization.loc(_:locale:)`).
- Multi-argument plurals in String Catalogs need a substitution: root value `%#@count@`,
  substitution `count` (argNum 1, formatSpecifier `lld`), plural forms referencing `%2$@`.
- `% F` in a string like "% Full" is read as a format specifier by xcstrings and l10n-check
  (space flag + F); use a no-break space after `%`.

- The development machine runs with `AppleLanguages = (de-DE)`: tests that assert English text
  must load the `en.lproj` bundle explicitly (or assert keys/structure), never rely on the process
  language.
- The main app bundle must contain `en.lproj` and `de.lproj` (from `InfoPlist.xcstrings`/
  `Localizable.xcstrings`) and declare `CFBundleLocalizations`; module bundles are resolved
  against the app's localizations.
- Plural keys include the format specifier: `loc("status.items \(count)")` looks up
  `"status.items %lld"`.
- `String(localized:table:bundle:locale:)` does **not** select the language: `locale` only affects
  formatting. To force a language, look up in the `.lproj` sub-bundle. Every package's `loc()`
  does this through `LocalizationOverride` (Core): task-local `LocalizationOverride.language` for
  tests (`LocalizationOverride.withLanguage("de") { … }`, safe in parallel tests), a process-wide
  `globalLanguage` for the debug menu. Plurals work with the sub-bundle too (verified).

## Platform

- **macOS 27: a clip view ignores clicks inside its content insets.** A scroll view in the title-bar row
  of a full-size content view window gets `automaticallyAdjustsContentInsets` insets of the title-bar
  height (36 pt here). On macOS 27 `NSClipView.hitTest(_:)` returns nil for points inside that inset, so
  for the 32-pt tab strip every click on a tab or its close button fell through to the strip's empty-area
  handlers (left: window drag; middle: new tab). Turn the automatic insets off for scroll views that sit
  in the title bar (`automaticallyAdjustsContentInsets = false`, `contentInsets = NSEdgeInsetsZero`), and
  test such clicks through the window's frame view (`contentView.superview.hitTest`): tests that call a
  view's handlers directly cannot see this.

- `AppSettings[key]` returns the default for a key that has no catalog descriptor, even when a
  value is stored. A setting whose catalog entry lives in another package reads
  `storedValue(forKey:)` as fallback.
- In a module with `defaultIsolation(MainActor.self)`, members of an extension of a `nonisolated`
  type are MainActor-isolated again; mark them (and nested types) `nonisolated`. A static
  MainActor function stored as a default value of a non-isolated closure property fails ("loses
  global actor"); a closure literal `{ Type.function($0) }` compiles.
- A hidden `NSMenuItem` answers its key equivalent only with `allowsKeyEquivalentWhenHidden`.
- **Keychain and Secure Enclave notes.**
  - CryptoKit `SecureEnclave.P256.Signing.PrivateKey` works in ad hoc signed processes (tests, Debug
    builds) without any entitlement; the data protection keychain does not (`SecItemAdd` returns
    -34018 `errSecMissingEntitlement` without `keychain-access-groups`/`application-identifier`, which
    a Developer ID app may only carry with an embedded provisioning profile; AMFI refuses to launch
    it otherwise).
  - A Secure Enclave key's `dataRepresentation` is usable by **any** process of the same Mac that
    has the blob (verified with two separate binaries), so the blob's protection is where it is
    stored. The SE only guarantees that it is useless on another Mac.
  - ECDSA signatures are randomized, so tests must compare unsigned values or check validity, not
    equality of signed values.
  - A login-keychain item that `SecItemAdd` creates without `kSecAttrAccess` trusts the creating
    program. A `swift script.swift` runs as the interpreter `swift-frontend` (DR `identifier
    "com.apple.swift-frontend" and anchor apple`), so such an item is readable without a prompt by
    every Swift script on the Mac. Pass `kSecAttrAccess` from `SecAccessCreate(label, [] as
    CFArray, …)` (empty list = every read asks; `nil` = trust the caller) and check items with
    `SecKeychainItemCopyAccess` + `SecACLCopyContents` (a `nil` application list means *any*
    application); `kSecReturnRef`/`kSecReturnAttributes` lookups never prompt, only
    `kSecReturnData` does.
  - For file-based keychain items `kSecAttrAccessible` (also `…ThisDeviceOnly`) is ignored and
    `kSecAttrAccessControl` is unavailable (SecItem.h: they apply on macOS only with
    `kSecUseDataProtectionKeychain` or `kSecAttrSynchronizable`); `kSecAttrSynchronizable` must not be
    combined with `kSecAttrAccess`.
  - The SecKeychain/SecAccess/SecACL calls are deprecated without a successor for the file-based
    keychain; `swift script.swift` prints their warnings on every run. Methods marked
    `@available(macOS, deprecated: 10.10)` that witness a non-deprecated protocol requirement, called
    through an existential, keep the warnings out.
- `.xcstrings` files written by Xcode round-trip exactly through Python's
  `json.dumps(indent=2, separators=(",", " : "), ensure_ascii=False)` plus a trailing newline;
  check the round trip before rewriting a catalog with a script.
- `hdiutil create -size … -volname …` is deprecated on current macOS (it prints a warning); use
  `diskutil image create blank [--encrypt] --size 16m --volumeName … <path>` and
  `diskutil image attach`.

- `@Observable`: a `didSet` that assigns the same property again recurses until the stack overflows;
  use a computed property over a stored backing field.
- Components holding `unowned let app` must stop background work before the owner is released
  (FileOperationCenter.stopFollowingEngine resumes waiters with nil).
- Folder watching must start before (or be anchored to) the initial listing, otherwise changes in
  the gap are lost; FSEvents streams use since-event IDs.
- `VolumePolicy.policy(for: .network)` resolves to `Location.network`, not `VolumeClass.network`;
  spell out the type.

- **Linking VisionKit reads the user's Contacts in test runs.** VisionKit loads ContactsUI and
  ContactsUICore (VisionKit → VisionKitCore → DataDetectors → QuickLookUI → ScreenTimeUI →
  ContactsUI). XCTest's test discovery calls `objc_copyClassList`, which realizes every class;
  the Swift metadata of `ContactsUICore.ContactCardDetailsState` messages `CNContactStore`, and
  `+[CNContactStore initialize]` then (on a background queue, ~0.3 s later) calls
  `+[ABAddressBook sharedAddressBook]` when the process has Contacts access, which `xctest` has
  (status 3 = authorized): the log shows `CFPrefsPlistSource … com.apple.AddressBook`,
  `ABVersion`/`ABBirthDayVisible` writes, `com.apple.contactsd.persistence` and
  `AddressBook-v22.abcddb`. A plain process without Contacts access (status 0) never gets there,
  and merely loading the frameworks does nothing. The only VisionKit use was
  `VisualLookUpService`; it now takes an injected `VisualLookUpAnalyzing` (the image viewer that
  shows `ImageAnalysisOverlayView` supplies the VisionKit implementation) and ExplorerSystem no
  longer links VisionKit; `SupportComponentsTests.noContactsFrameworkIsLoaded` guards it.
  QuickLookUI alone pulls in the same chain, so ExplorerPreview's tests still log it. Diagnose
  with `lldb` on `xcrun xctest -XCTest <Target>.<Suite> <bundle>` and a breakpoint on
  `+[CNContactStore initialize]`.
- **Task-local localization does not reach GCD closures.** `LocalizationOverride.language` is a
  `@TaskLocal`; strings resolved inside `DispatchQueue` blocks follow the process language.
  Resolve user-facing strings on the calling task; tests wrap the whole async service call in
  `withLanguage { await … }`, not only the `#expect`.
- `withThrowingTaskGroup` timeouts wait for children that ignore cancellation (blocking work on a
  private queue); use a continuation race so the caller resumes at the deadline.
- `UserDefaults` is not `Sendable` in the macOS 26.5 SDK; ExplorerStores wraps it
  (`UserDefaultsSettingsStorage`, `@unchecked Sendable`, forwarding only). Tests use private suites.
- `FSEventStreamRef` needs an `@unchecked Sendable` wrapper to live in `Mutex` state; the C callback
  gets the watcher through an unretained context pointer, so owners must call `stop()` explicitly.
- `URL.standardizedFileURL`/`resolvingSymlinksInPath()` drop a leading `/private` when the shorter
  path exists and add a trailing slash for directories; `NSPasteboard` normalizes file URL strings.
  Compare `.path` values canonicalized the same way on both sides.
- `TemporaryDirectory` lives under `/private/var/folders`, which RecentItemsStore excludes as a
  temporary location (NAV-142); tests inject `RecentItemsStore.Options(excludedRoots: [])`.
- Setting `URLResourceValues.tagNames` writes `com.apple.metadata:_kMDItemUserTags`; reading the
  colour back needs `removeAllCachedResourceValues()` before `labelNumberKey`.
- `session.json` is written with a plain `JSONEncoder` (dates as reference-date numbers), because
  `SessionState.decode` uses a plain decoder; other store files use ISO-8601 dates.
- Finder sidebar favourites: `~/Library/Application Support/com.apple.sharedfilelist` returns EPERM
  even for `ls` without Full Disk Access; `LSSharedFileList` resolved with `dlsym` still reads
  Favorites/Locations read-only (D-69 amended).
- Symbolic hot keys: `CopySymbolicHotKeys` (~234 entries, Carbon masks) vs `AppleSymbolicHotKeys`
  (identifiers, NSEvent flags incl. fn for arrows/F11) — match both by physical chord; read-only.
- Git: `GIT_OPTIONAL_LOCKS=0` plus `-c core.fsmonitor=false -c core.hooksPath=/dev/null` keeps
  `git status` from touching `index.lock` or running hooks; repositories inside iCloud/CloudStorage
  are skipped (child processes cannot inherit the dataless I/O policy).
- Lossless rotation: `CGImageDestinationCopyImageSource` with `kCGImageDestinationOrientation`
  (+ merge metadata) keeps JPEG/TIFF entropy-coded data byte-identical; PNG/GIF/BMP are rotated by
  transposing the raw provider bytes (drawing into a premultiplied context is lossy).
- Vision foreground masks: `ImageRequestHandler(cgImage).perform(GenerateForegroundInstanceMaskRequest())`
  then `generateScaledMask(for:scaledToImageFrom:)`. Foundation Models (26.5 SDK): `tokenCount(for:)`
  needs macOS 26.4, no image attachments; the x86_64 slice compiles the `#else` branch of
  `#if arch(arm64) && canImport(FoundationModels)`.
- Quarantine tests write the `com.apple.quarantine` xattr directly; setting
  `quarantineProperties` with origin URLs does not round-trip and could touch the user's database.
- `NSFileVersion.addOfItem(at:withContentsOf:options:)` works for temporary files on the boot
  volume, so version restore is testable for real.

## Testing pitfalls (Swift Testing)

- **AppKit's "reopen windows?" alert blocks child app processes.** When a MacExplorer process
  crashes while windows are restorable, the next launch of the same bundle identifier shows "The last
  time you opened MacExplorer, it unexpectedly quit while reopening windows" as a modal alert. The
  snapshot children of the hosted tests (`--snapshot`, launched with `Bundle.main.executableURL`)
  then wait for a click, hit the 90 s limit of `awaitChildExit`, are killed, and the next one asks
  again. Xcode passes `-ApplePersistenceIgnoreState YES` only to the test host, not to children, so
  `main.swift` registers `ApplePersistenceIgnoreState = YES` and `NSQuitAlwaysKeepsWindows = NO` for
  every run mode except `.normal` (`RunMode.configureWindowPersistence()`, 2026-12-16).
- **Never build and test into the same DerivedData at the same time.** `scripts/build.sh` and
  `scripts/test.sh` both use `build/DerivedData.noindex`; running them in parallel replaced the
  resource bundles under a running test host, and every app process crashed in `NSBundle.module`
  (one crash report each, then the alert above) (2026-12-16).
- **Darwin 27.2 raises the descriptor soft limit after launch.** A snapshot child that set its soft
  `RLIMIT_NOFILE` to 300 (`-MXTestForceNOFILE`) or 10 240 reports 2 604 or 12 544: the limit grows
  by 2 304 after `HeadlessTasks.configureDescriptorLimit`, so `DescriptorLimitE2ETests` fails on that
  system independently of the app's code (open, 2026-12-16).

- **Swift Testing time limits count the wait at the gate.** A test's time limit runs from the start
  of the test case, including the time a `TestScoping` trait (the concurrency gate) keeps it waiting;
  gated packages with hundreds of cases must not use tight per-suite limits. DialogsUI holds each
  case to 120 s from its admission and uses a 15-minute `.suiteTimeLimit` (app round 2, 2026-11-03).
- **Never repeat `.limitedConcurrency` on a suite nested in a gated suite.** Each case then takes two
  slots, and a case holding one while waiting for the second deadlocks behind an exclusive waiter
  (GlassSurfaceTests.PixelChecks with the exclusive icon-row suite).
- **AddressBook reads in test runs** come from XCTest's class discovery at launch in every test bundle
  that links QuickLookUI, not from a test: the unified log shows the xctest process connecting to
  `com.apple.AddressBook.ContactsAccountsService` about 80 ms after launch; `swift test
  --disable-xctest` shows none. Only revoking the test runner's Contacts permission stops it.
- **`swift test` from a shell without a window-server session cannot run NSMenu tracking:** the
  process ends silently in the first `popUp`. Only xcodebuild runs of
  `ContextMenuIconRowKeyboardTests` count.
- **Texts a proposal resolves when it is made** (`DropProposal.refusalReason`) must be produced inside
  `LocalizationOverride.$language.withValue`; comparing them inside the scope afterwards fails on a
  German machine.
- **Quick Look prepares every visible item**, so a password prompt there would ask once per
  encrypted entry: previews use `ArchivePasswordStore.rememberedPassword(for:)`, which does not take
  a pending password that a job is about to read.
- **Hosted tests that need the key window or AppKit's window order (cause confirmed in app round 2:
  with another app frontmost the test host is never activated, its windows are not on the active
  Space and `NSApp.orderedWindows` keeps creation order; `WindowServer.shows(_:)` in
  `AppTests/Support/E2ESupport.swift` detects it, the window-order checks then become known issues,
  and opening a folder from an intent and Dock drops name the front window through the Model's
  hook).** On
  2026-11-03 four hosted tests failed in the full `make test` run and again when run alone:
  `AppIntentsE2ETests.openFolderOpensTheFolderInATab`, `SavedSearchE2ETests.itemsDroppedOnTheDockIconOpenFoldersAndRevealFiles`,
  `SessionPlacementE2ETests.framesZoomSelectionsAndScrollPositionsComeBack` and
  `WindowsE2ETests.mergeAllWindowsKeepsTheKeyWindowFirstThenFrontToBack`. They passed in the full run at
  13:47 the same day; during the failing runs another app was frontmost and in use. All four depend on
  the key window or `NSApp.orderedWindows`, and macOS's cooperative activation does not let a test host
  take the focus from an app the user is working in. Rerun them with the test host able to come to
  the front (nobody using the Mac) before treating them as regressions. The same four passed unchanged
  in a rerun at 17:00 (another app frontmost but idle), so this is the environment, not the code. The palette-menu tracking test
  `ExplorerDesignTests/ContextMenuIconRowKeyboardTests` failed in the same full run and passed alone.
- **Matching an optional associated value against a literal needs `?`.** A case such as
  `.invalidCode(attemptsLeft: Int?)` is matched with `case .invalidCode(attemptsLeft: 0?)`; put that
  case before a bare `.invalidCode` case, or the general one wins (2026-11-03).

- Test processes that link ExplorerPreview (QuickLookUI → ContactsUI) log CoreData errors about
  `AddressBook-v22.abcddb`/`contactsd`: XCTest's class enumeration initializes a ContactsUI class
  that opens the address book because the test runner has Contacts permission. The app never
  requests Contacts access; `scripts/xcfilter.sh` filters the noise. ExplorerSystem does not link
  VisionKit for the same reason (Visual Look Up gets its analyzer injected).
- Unstructured `Task`s created in a `@MainActor` async test before its first suspension point did not
  run within 5 s; `await Task.yield()` first.
- Long-lived model tasks inherit `LocalizationOverride.language` only when created inside the
  scope: create fixtures inside `LocalizationOverride.$language.withValue`.
- `NSAppearance(named: .accessibilityHighContrastAqua)` returns plain Aqua when Increase Contrast is
  off; `NSColor.whiteComponent` raises on sRGB-converted colours (read RGB components).
- The NSTextView text checker applies smart quotes/dashes asynchronously (`checkTextInDocument` +
  ~300 ms run loop); use `@Test(.enabled { await canary() })` for environment-dependent tests.
- `try #require` nested inside `#expect` produces "redundant #require" warnings; hoist it.

- Process-wide measurements are shared with every test running in parallel: descriptor
  budgets count only descriptors whose `F_GETPATH` lies in the test's own temporary folder, and
  deadline tests block for far longer (10 s, released afterwards) than the bound they assert.
- `#expect(xs.allSatisfy(\.prop))` does not compile (key-path function through the macro is a
  rethrowing call) — use a closure. `#expect(value.mutatingCall())` does not compile either.
- A `Mutex` cannot be captured by escaping closures (noncopyable); keep it in a class.
- Tag query tests pin the language: `TagMatcher.usesLegacyLabelClause` depends on the UI language.

- **Global dispatch queues do not overcommit.** Under load (1 000 parallel tests) work submitted
  to `DispatchQueue.global()` waited seconds, so process timeouts and pipe draining stalled.
  Blocking loops and timers use private serial queues (`DispatchQueue(label:)`), which overcommit.
- `AsyncThrowingStream`'s iterator ends with `nil` (no error) when the consuming task is
  cancelled; callers that must report cancellation check `Task.isCancelled` after the loop and
  use `withTaskCancellationHandler` to stop the producer (see `ProcessRunner.run`).

- `ExplorerCore.SortDescriptor` clashes with `Foundation.SortDescriptor`: outside Core, files
  that import both must write `ExplorerCore.SortDescriptor`.
- Foundation's `compare(_:options: [.numeric, .caseInsensitive, …])` is not a strict weak ordering
  for unusual strings; `NaturalCompare` builds its own multi-level key (100 000 names: 87 ms
  Release, ~0.7 s Debug).
- `MemoryLayout<FileItem>.stride` is 264 bytes before heap storage; the 256 B/item budget of
  VIEWS-G280 needs a compact item record in the folder model.
- `DateFormatter.doesRelativeDateFormatting` always compares with the real clock; tests with an
  injected "now" use `DateFormatterStyle.relativeDayWord`.
- A `Mutex` can guard non-Sendable `DateFormatter`s when formatting happens inside `withLock`.

- Research agents occasionally used the local account name in examples; examples in
  docs must use neutral names ("alex").

## UI, model and command findings (wave 4 round 1, raw notes)

- [wp4r1-commands-core] CommandDispatcher.title(of:) uses count titles ('Copy 3 Items') for every surface whenever more than one item is targeted, not only in context menus. Handlers return name and count titles only for the menu bar and Dock menu; a command bar that asked the dispatcher for titles would get the long form.
- [wp4r1-commands-core] SettingsStore validates writes and drops invalid values without an error: files.confirmOpeningMoreThan below 2, or batch-rename rules that are not objects. Tests that wait for such a setting to propagate time out.
- [wp4r1-commands-core] AnnouncementCenter merges queued announcements that share category and key: every pane toggle of one window uses the window id as key, so toggling panes quickly announces only the latest state. Tests must drain the 0.5 s queue by advancing the ManualScheduler (CommandFixture.postedAnnouncements()).
- [wp4r1-commands-core] The development machine runs in German: announcement texts are resolved when announced, in the process language. Compare them with texts computed outside LocalizationOverride.withLanguage.
- [wp4r1-commands-core] Stores that keep bookmarks (Quick access pins, recent destinations, favorites) need the folders to exist on disk even when listings come from FakeFileSystem. The fixture creates the standard home folders in its TemporaryDirectory before the stores open.
- [wp4r1-commands-core] After a search changes its scope to This Mac, request.scope no longer names the folder the search started in. SearchCommands.baseLocation takes the origin from the history's back entry.
- [wp4r1-commands-core] With defaultIsolation(MainActor), text tables become main-actor isolated; mark pure tables `nonisolated enum` so nonisolated test suites can call them. Fakes of nonisolated Sendable service protocols (ServicePerforming) must be `nonisolated final class … @unchecked Sendable` with a lock.
- [wp4r1-commands-core] SelectionModel.selectedItems is in display order: 'Open 3 Folders in New Tabs' opens tabs in view order (One, Three, Two), not click order.
- [wp4r1-commands-core] German ellipses in catalogs need a no-break space before '…' (LocalizationAudit rule germanEllipsisSpacing).
- [wp4r1-commands-core] Surfaces without their own Option-alternate menu items (command bar, tab strip, pane buttons) run the Core ContextMenuLayout.optionAlternates pair through CommandState.alternate; menus keep their separate [⌥] items.
- [wp4r1-chrome-core] Title bar: an empty NSToolbar with toolbarStyle .unifiedCompact on a fullSizeContentView window with a transparent title bar gives the macOS 26/27 title-bar row (40 pt, measured) with vertically centred traffic lights. Content-view hit testing under it still works. Remove the toolbar in full screen.
- [wp4r1-chrome-core] On macOS 27, windowBackgroundColor is pure white in light mode and about 0.118 in dark mode. A white 'raised' tab fill is therefore invisible in light mode; the selected tab needs a dark veil (black at alpha 0.1, 0.16 with Increase Contrast).
- [wp4r1-chrome-core] Tinting a template image with a translucent label colour using rect.fill(using: .sourceAtop) blends the colour with the opaque black glyph, so glyphs come out almost black in light mode and nearly invisible in dark mode. Use .sourceIn to keep the colour's alpha.
- [wp4r1-chrome-core] NSSearchField subclass: if it overrides cellClass, do not replace the cell with a fresh NSSearchFieldCell(textCell:). The fresh cell loses the rounded bezel and vertical centring (placeholder drawn at the top). Configure the cell AppKit creates instead, and set isBezeled and bezelStyle = .roundedBezel.
- [wp4r1-chrome-core] Calling makeFirstResponder again on an NSTextField that is already editing ends the editing session. When the field is already editing, select all in the current field editor instead.
- [wp4r1-chrome-core] NSSplitViewController asserts when removeSplitViewItem gets an item that was already removed. Track the current content item before swapping content view controllers.
- [wp4r1-chrome-core] Swift 6 with defaultIsolation(MainActor): value types whose Hashable/Equatable conformance is used from nonisolated code (Sendable payloads, Set members in background tasks) must be declared nonisolated, or the compiler reports main-actor-isolated conformance errors.
- [wp4r1-chrome-core] A #require nested inside another #require fails with 'recursive expansion of macro'. Hoist the inner one into its own let.
- [wp4r1-chrome-core] LocalizationOverride.withLanguage is async and causes 'sending' errors when awaited from MainActor tests. A synchronous helper using $language.withValue avoids them.
- [wp4r1-chrome-core] Package tests that drive AppKit tracking loops (splitter drags, menus) work by queueing events with NSApp.postEvent before the loop starts. NSApplication.shared must be initialised in the test process.
- [wp4r1-chrome-core] Swift Testing runs suites in parallel, so a process-wide ExplorerWindowController registry sees other tests' windows. Placement cascade tests must filter existing window frames to the fixture's own AppModel.
- [wp4r1-chrome-core] Members of transitive module types can be used without importing the module (for example ListingOptions via implicit .init(includesHiddenItems:)), so ChromeUI stays within its allowed imports.
- [wp4r1-chrome-core] The accessibility subrole for tab buttons is NSAccessibility.Subrole.tabButtonSubrole, not .tabButton.
- [wp4r1-chrome-core] Model's DropDecision has an internal initializer, so UI packages cannot build one. ChromeUI uses its own ChromeDropDecision; a public init would remove the duplicate.
- [wp4r1-model-locations] Location models holding `unowned let app` crash ("Attempted to read an unowned reference") when an async task or a session's compute closure retains the model past the AppModel (tests release the app mid-computation). The app-wide location models hold `weak var app`, capture their inputs on the main actor and run the async part in nonisolated static functions; the per-window NavigationTreeModel holds the app strongly like WindowModel (window close breaks the cycle).
- [wp4r1-model-locations] ManualScheduler plus AsyncStream deliveries: debounced work is scheduled only after the asynchronous delivery, so one `advance` right after the trigger races. Advance in small steps while polling. AppModel's midnight date-refresh work keeps `pendingCount > 0`, so pendingCount cannot signal that new work is scheduled.
- [wp4r1-model-locations] Search-backed locations (tag views, Gallery) stay `.loading` until their query finishes; tests wait for `DirectoryModel.hasDeliveredBatch` instead of the loaded state.
- [wp4r1-model-locations] The settings stream's first change carries empty changedKeys; observers that treat empty as 'everything' restart expensive work. The Gallery compares its collection roots before restarting the query (a spurious restart made a test flaky).
- [wp4r1-model-locations] A ComputedLocationSession with debounce 0 runs at once; scheduling `after: 0` on ManualScheduler would need an explicit advance.
- [wp4r1-model-locations] FolderSession starts content watching only after its first listing, so tests wait for `FakeFolderWatcher.contentSubscriptionCount > 0` before sending changes (union folders, libraries).
- [wp4r1-model-locations] URL equality includes the directory trailing slash: compare `modelPath` for folder URLs (drop destinations, tests).
- [wp4r1-model-locations] TrashSnapshot/TrashItem (ExplorerFileSystem) and QuickAccessStore.ResolvedPin (ExplorerStores) have internal initializers, so fakes cannot build them: Trash tests use the real TrashInventory over FixedTrashRootLocator/temporary roots (chmod 000 simulates missing Full Disk Access), and the tree maps ResolvedPin into its own facts.
- [wp4r1-model-locations] The development machine runs German: titles built outside LocalizationOverride follow the process language; tests compare node kinds or build the model inside withLanguage.
- [wp4r1-model-locations] Under heavy parallel load xcodebuild once printed 'Restarting after unexpected exit, crash, or test timeout' without any crash report; Swift Testing then reports '0 tests passed' and exit 65. Rerun before hunting; it did not reproduce in four further runs.
- [wp4r1-model-locations] Bookmark resolution in the stores logs 'ScanAllPluginsInLibraryOverXPC: no bundles in /Library/Filesystems/NetFSPlugins' per resolution; it is harmless noise.
- [wp4r1-dialogs-ops] Swift does not re-export types: a type named by a dependency's public API cannot be named by clients unless they import the owning module themselves. Member lookups and implicit member expressions (`.fullDiskAccess`) leak through, because MemberImportVisibility is not enabled. DialogPresenting's value types live in ExplorerOperations, so its implementer (ExplorerDialogsUI) must import ExplorerOperations, and scripts/packages.txt must allow it.
- [wp4r1-dialogs-ops] Do not override NSWindow.fieldEditor(_:for:) to return FileNameFieldEditor.fieldEditor(for:client:). AppKit calls it while a window whose field was being edited deallocates, and editor(for:) then forms a weak reference ('Cannot form weak reference to instance … in the process of deallocation', abort). FileNameTextFieldCell installs the editor itself.
- [wp4r1-dialogs-ops] NSAlert works as a sheet, app-modal or off-screen when its buttons get their own target/action and the window is presented directly. Off-screen, alert.window.performKeyEquivalent matches Return and Escape but never Cmd-period, and nothing matches Esc when the cancel answer has no Esc button. Route Esc and Cmd-period through a local key monitor. Synthesized test events have no window, so tests call DialogKeyMonitor.shared.handle(_:in:).
- [wp4r1-dialogs-ops] An off-screen NSHostingView exposes only one AXGroup and no accessibility children, so SwiftUI dialogs cannot have their VoiceOver labels, help or focus tested in package tests. The dialogs are AppKit (NSButton, NSTableView); SwiftUI is used only for the Swift Charts speed graph.
- [wp4r1-dialogs-ops] UI updated by ObservationTracker runs on later main-queue turns, outside a task-local LocalizationOverride. Tests that assert texts must trigger the update synchronously inside the language scope (for example FileOperationsWindowController.update()) or create the views there.
- [wp4r1-dialogs-ops] `[unowned app]` in long-lived environment closures crashed ('read an unowned reference but object was already destroyed') when async item-detail loads outlived the test fixture; use `[weak app]` with fallbacks.
- [wp4r1-dialogs-ops] German percent formatting inserts U+00A0 ('45 %'). Decimal sizes come from ByteCountFormatStyle ('3.2 GB'), binary sizes from the Windows 3-digit rule ('3.20 GB').
- [wp4r1-dialogs-ops] macOS has no `timeout` command. A test that awaits a dialog nobody answers hangs the whole xcodebuild run; run long suites in the background and list the tests that started but never finished in the log.
- [wp4r1-dialogs-ops] NSWindow.setFrameAutosaveName writes to the test runner's defaults; keep frame autosave opt-in (FileOperationsWindowController.enableFrameAutosave(), called by the App).
- [wp4r1-dialogs-ops] An NSButton with keyEquivalentModifierMask .command in a sheet (Cmd-R/S/L) is matched by the sheet window's performKeyEquivalent before the main menu, so the sheet's choices win over the menu chords while it is attached.
- [wp4r1-browser-core] With automaticallyAdjustsContentInsets = false, the NSScrollView header clip view still handles the NSTableHeaderView inset (the clip origin is at y = -header height). Do not add the header height to contentInsets manually, or the first row is hidden twice.
- [wp4r1-browser-core] NSOutlineView sends selectionDidChange during reloadData, collapseItem and removeItems. Suppress that feedback while syncing from the SelectionModel, or the model selection gets clobbered.
- [wp4r1-browser-core] In a Swift switch, `case .a, .b where cond:` applies the where clause only to the last pattern. Write a where clause for each pattern.
- [wp4r1-browser-core] The AX heading level (AXHeadingLevel) can only be set by overriding the deprecated accessibilityAttributeValue(_:). It must be a nonisolated override using MainActor.assumeIsolated and annotated @available(macOS, deprecated: 10.10) to compile warning-free under Swift 6.
- [wp4r1-browser-core] QLPreviewPanel control methods (acceptsPreviewPanelControl, beginPreviewPanelControl, endPreviewPanelControl) and NSServicesMenuRequestor need nonisolated overrides or an @preconcurrency conformance in defaultIsolation(MainActor) packages.
- [wp4r1-browser-core] German catalog titles from other packages contain U+00A0 before the ellipsis. Tests that compare menu titles should normalise non-breaking spaces.
- [wp4r1-browser-core] Test NSDraggingInfo fakes must not implement namesOfPromisedFilesDropped, because AppKit then treats the drag as a file-promise drag.
- [wp4r1-browser-core] Posting a mouseUp event to the window before calling mouseDown lets AppKit tracking loops (window.nextEvent) finish synchronously in unit tests.
- [wp4r1-browser-core] DirectoryModelRegistry returns a shared model that already failed without reloading it. After an access change you need tab.refresh() followed by replaceLocation to recover from an access-denied placeholder.
- [wp4r1-browser-core] FolderAccessClass values can be used through member access on app.services.folderAccess without importing ExplorerFileSystem, which keeps BrowserUI inside its layering.
- [wp4r1-browser-core] Design's ValidationBalloon defaults to 5 s, which conflicts with A11Y-G026 (no time limits). BrowserUI passes its own long duration for rename validation balloons.

## UI, app and command findings (wave 4 round 2, raw notes)

- [wp4r2-browser-icons] [wp4r2-browser-icons] ItemIconView (Design) starts loads as Task { [weak self] in await self?.load(...) }. The optional-chained async call keeps the view alive for the whole load, and nothing cancels the load when the view leaves its window. A detached layout's cells therefore kept loading (seen: Details 16 pt loads still running after switching to Large icons). Layouts must call iconView.clear() on their realized cells in detach(); DetailsViewController and IconGridViewController now do.
- [wp4r2-browser-icons] [wp4r2-browser-icons] Tiles/Content inline rename: showRenameEditor must lay out again right away (needsLayout + layoutSubtreeIfNeeded). Otherwise the field takes the stale name frame and covers the property lines until the first keystroke relays out the cell.
- [wp4r2-browser-icons] [wp4r2-browser-icons] An NSCollectionView subclass that overrides mouseDown/mouseDragged/mouseUp logs 'Gesture recognizer support has been disabled'. This is expected when the Windows click model owns the mouse; pinch still arrives through magnify(with:).
- [wp4r2-browser-icons] [wp4r2-browser-icons] A custom NSCollectionViewLayout must expose @objc var scrollDirection (like the flow layout) for NSCollectionView to size its frame horizontally, as List's column flow needs.
- [wp4r2-browser-icons] [wp4r2-browser-icons] AppKit's selection, drag and type-select are left off in the collection view. Selection is drawn from SelectionModel through the shared ItemSurface controllers, so all layouts behave identically. Accessibility is virtual (AXCollectionList/AXSectionList subroles have no Swift symbols; use raw values), so 100 000 items cost only their visible views.
- [wp4r2-browser-icons] [wp4r2-browser-icons] To run a single Swift Testing test with xcodebuild, -only-testing needs the trailing parentheses (Target/Suite/test()). Without them 0 tests run and the run still reports TEST SUCCEEDED.
- [wp4r2-browser-icons] [wp4r2-browser-icons] Off-screen visual review works in package tests: bitmapImageRepForCachingDisplay(in:) plus cacheDisplay(in:to:) on the browser view with an explicit NSAppearance. Snapshots mix languages on the German development machine: property titles ('Größe:') follow the process language while fixture type descriptions are English.
- [wp4r2-browser-icons] [wp4r2-browser-icons] A metadata value delivery that replaces a FileItem reconfigures the item's ItemIconView, which cancels and restarts its icon load. Tests that count in-flight loads must count per name and size, not total starts.
- [wp4r2-chrome-panes] NSTextField.intrinsicContentSize rounds the text width and is up to 4 pt too narrow for labels that truncate: '5 Objekte' at 11 pt reports 51 pt but shows '5 Obje…' below 55 pt with byTruncatingTail. Measure with cell.cellSize(forBounds:) (ChromeUI helper NSTextField.fittingTextWidth).
- [wp4r2-chrome-panes] Snapshots taken with bitmapImageRepForCachingDisplay/cacheDisplay do not draw NSVisualEffectView or sidebar materials (a source-list selection comes out black and vibrant text invisible). They also miss resizable SF Symbols and ItemIconView layers inside NSHostingView. Treat these as capture artefacts, not bugs.
- [wp4r2-chrome-panes] NSSegmentedControl reports role AXUnknown in off-screen test windows. Set setAccessibilityRole(.radioGroup) explicitly for a layout switch like the status bar's Details / Large icons buttons.
- [wp4r2-chrome-panes] A custom NSView with the toolbar role does not report its buttons as accessibility children; override accessibilityChildren() to return the visible buttons in bar order.
- [wp4r2-chrome-panes] A control that overrides acceptsFirstResponder (so F6 and arrow keys can focus it) must also override canBecomeKeyView to follow Keyboard navigation, or Tab stops on it with Keyboard navigation off (A11Y-G047). NSSegmentedControl refuses first responder with Keyboard navigation off, so a subclass is needed for the status bar to be an F6 stop in every mode.
- [wp4r2-chrome-panes] VoiceOver keeps the NSAccessibilityCustomRotor objects it was given: create one per kind for the window's lifetime and refresh its label, instead of new rotors on every accessibilityCustomRotors() call. Return ItemResult(itemLoadingToken:customLabel:) plus an NSAccessibilityElementLoading delegate so off-screen items are scrolled in and realised only when chosen.
- [wp4r2-chrome-panes] ContextMenuPresenter fills dynamic submenus (Tag Color ▸, Share ▸) in menuNeedsUpdate; tests must call submenu.delegate?.menuNeedsUpdate?(submenu) before inspecting their items.
- [wp4r2-chrome-panes] SwiftUI .keyboardShortcut(.defaultAction/.cancelAction) on buttons inside an NSHostingView pane can take Return and Esc for the whole window. Use onSubmit/onExitCommand on the edited field instead.
- [wp4r2-chrome-panes] Calling the deprecated accessibilityAttributeValue(_:) in tests produces warnings; call it through perform(NSSelectorFromString("accessibilityAttributeValue:"), with:) to read AXHeadingLevel.
- [wp4r2-chrome-panes] FakeJobBuilder records deletes and Trash drops in deleteRequests, not in intents (FileOperationCenter.delete goes through planDelete).
- [wp4r2-chrome-panes] Right after a tab loads, tab.contents.snapshot.visibleIDs can still change order while the contents are arranged. Tests that assert view order must wait for it (eventuallyOnMain).
- [wp4r2-chrome-panes] With navigation.pane.sectionStyle = headings the tree's root rows are headings with expanded children, so a 'visible rows == root rows' readiness check never succeeds; filter the visible rows by the root IDs instead.
- [wp4r2-chrome-panes] NavigationNode has no public init, but its properties are public vars: tests can mutate a copy (for example symbolName trash vs trash.fill for DEV-103) and configure a cell with it.
- [wp4r2-chrome-panes] The app-shell work package (wp4r2-app-shell) sets windowModel.preview = BrowserPreviewRouter after creating ExplorerWindowController. That replaces the chrome's own PreviewControlling (set in WindowPanesController.install), so refreshPreviewPane() no longer reaches the preview pane.
- [wp4r2-commands-rest] [wp4r2-commands-rest] ExplorerModel's FakeServices.init creates one EffectiveShortcutResolver per CommandCatalog descriptor inside a flatMap (O(n²)). That costs about 170 ms of main-actor time per fixture in Debug. With 437 fixture tests running in parallel, the main queue held more than a minute of such jobs and 190 eventuallyOnMain 5-second deadlines expired. ExplorerCommandsTests now admits 10 test cases at a time through a TestScoping suite trait (`@Suite(.limitedConcurrency)`, Support/ConcurrencyGate.swift). Hoisting the resolver out of the loop in ModelTestHarness would fix it for every package.
- [wp4r2-commands-rest] [wp4r2-commands-rest] Swift Testing's TestScoping works as a recursive SuiteTrait: implement scopeProvider(for:testCase:) to return self only when testCase != nil, so that the scope wraps each test case rather than the whole suite.
- [wp4r2-commands-rest] [wp4r2-commands-rest] FileManager.replaceItemAt(_:withItemAt:) fails with NSFileNoSuchFileError (Cocoa 4) when the item to replace is a dangling symbolic link. Creating the new link next to it and rename(2)-ing it over the old one replaces the link atomically.
- [wp4r2-commands-rest] [wp4r2-commands-rest] AppSettings.defaultEditors pre-fills integrations.editors with bundle identifiers (TextEdit, Preview, QuickTime). A settings override replaces the whole dictionary, and fakes must treat the values as bundle IDs, not app names.
- [wp4r2-commands-rest] [wp4r2-commands-rest] The .urlTemplate validator rejects an empty search.webSearchURL, so a test that waits for "" to propagate times out.
- [wp4r2-commands-rest] [wp4r2-commands-rest] SearchSession.changeScope replaces the search's history entry and does not push a new one. SearchCommands.baseLocation also returns the scope itself for folder scopes, so 'is this a custom scope' has to compare against the history's back entry (SearchRefineCommands.searchOrigin).
- [wp4r2-commands-rest] [wp4r2-commands-rest] While a search is shown, tab.viewSettings.folderType is .searchResults. The searched folder's type comes from app.viewSettingsService.resolve(.folder(scope), capabilities: .none, children: nil, volumeClass:).
- [wp4r2-commands-rest] [wp4r2-commands-rest] TabModel resolves the folder's view asynchronously after the first listing. A layout command performed right after openWindow can be overwritten by that resolution, so tests wait for tab.resolvedView.resolution != nil first.
- [wp4r2-commands-rest] [wp4r2-commands-rest] ThisMacContents.unmountedDiskItems is empty while view.hideEmptyDrives is on (the default). Tests of unmounted or locked disks must turn it off.
- [wp4r2-commands-rest] [wp4r2-commands-rest] UTType.jpeg.preferredFilenameExtension is "jpeg", not "jpg". AQSKeywordTable.Kind has a case `unknown`, so invalid-payload tests need another raw value. Tag search URLs carry the colour (macexplorer://search?tag=Rot&color=6).
- [wp4r2-commands-rest] [wp4r2-commands-rest] Invalidating ArchiveTreeCache right after submitting a ZipUpdateJob is too early. Await FileOperationCenter.completion(of:) and then invalidate and refresh the tabs that show the archive.
- [wp4r2-commands-rest] [wp4r2-commands-rest] NSWorkspace.urlForApplication(withBundleIdentifier:) is a Launch Services lookup that can block. Handlers call it through InstalledApplications.url(forBundleIdentifier:) (a detached task), never on the main actor.
- [wp4r2-commands-rest] [wp4r2-commands-rest] LocalizationTests enforces an allow-list of key prefixes for the package catalog; a new area's keys must use an owned prefix (the mail keys became share.mail.*).
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] If a test file uses `@testable import ExplorerFileSystem`, or any other package with an internal `loc`, then `loc(...)` becomes ambiguous. The compiler reports this as "ambiguous use of 'loc'" and sometimes only as "failed to produce diagnostic for expression". Test files that call loc must import such packages without @testable.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] scripts/l10n-check.swift keeps only the last "other" form it visits per language. For strings with two substitutions (conflicts.summary: files and verb) the result depends on dictionary iteration order, so make lint fails now and then with "placeholders differ (en [], de [%lld])". Rerunning passes.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] DialogFormatter.locale follows the task-local LocalizationOverride. Views refreshed inside inLanguage("en") format numbers and sizes in English, so tests must compute expected values inside the same language scope.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] A helper script defined the German ellipsis with a plain space and nine strings failed the germanEllipsisSpacing audit. Write " …" explicitly. LocalizationTests also enforce owned key prefixes: DialogsUI keys must use properties.*, not library.*.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] Commands started from dialogs need CommandContext(surface: .dialog, targetKind:, clickedItem:, items:). dispatcher.isEnabled returns .disabled when no handler is registered, so such buttons stay disabled until ExplorerCommands provides the handler. Tests register a BlockCommandHandler through app.commands.register.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] `diskutil info -plist <disk>` reports SMARTStatus, SolidState, BusProtocol and Content (the partition scheme) but not TRIM. TRIM comes from `system_profiler SPNVMeDataType SPSerialATADataType -json` (spnvme_trim_support / spsata_trim_support "Yes"/"No", keyed by bsd_name). DABusName is the controller class ("AppleANS3CGv2Controller"). Disk images report DA protocol "Virtual Interface" with model "Disk Image", while diskutil says BusProtocol "Disk Image".
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] Many kMDItem attributes (Codecs, AudioBitRate, LastUsedDate and others) are already in PropertyCatalog descriptors' spotlightAttributes. Details ▸ More (Spotlight) filters by that union and leaves out private _kMDItem attributes.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] LibraryStore returns resolved bookmark URLs whose path form can differ from the URL that was added (for example the /private prefix). Library Properties therefore finds the save location by position after Apply, not by comparing paths.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] PropertiesRequest.Tab (Model) has no tools or hardware case, so DialogsUI uses its own PropertiesTabID. Adding cases to the Model enum breaks the exhaustive switch in PropertiesTabID.init(_:) until DialogsUI is updated in the same change.
- [wp4r2-dialogs-properties] [wp4r2-dialogs-properties] A local variable named like a helper method in the same test suite (`let (_, sheet) = try await sheet(…)`) shadows the method for the rest of the scope and fails with "cannot call value of non-function type".
- [wp4r2-app-shell] Snapshot rendering: CALayer.render(in:) captures NSHostingView and layer-backed content, but it skips materials (NSGlassEffectView, NSVisualEffectView, layers whose class contains 'Backdrop') and everything they host. WindowSnapshot therefore renders a material's subviews one by one and leaves out the _NSCoreHostingView that draws the glass. It approximates the NSSearchField capsule (its glass is an _NSCoreHostingView<AppKitSearchField…>) and forces reduceTransparency in snapshot mode.
- [wp4r2-app-shell] When a view is the root of a layer render, a flipped view needs the flip applied to the context, and clip views need a translate by -bounds.origin. Otherwise scrolled content and top-down layouts render mirrored or offset.
- [wp4r2-app-shell] The hosted test host is the real app bundle (de.macexplorer.MacExplorer). Anything keyed by the bundle ID therefore reaches the real app's state: NSDocumentController recent documents, UserNotifications, the Dock tile, frame autosave, Services registration and Apple Event handlers. Every such side effect goes through AppConfiguration, which is nil or a recorder in tests and snapshots (clearDockRecents, dockTile, notificationCenter).
- [wp4r2-app-shell] AppDelegate builds no environment in hosted-test mode; each test builds its own AppEnvironment on a TemporaryDirectory and adopt()s it only when it needs the responder-chain fallbacks or the Dock menu. All hosted suites nest under one @Suite(.serialized) AppE2E, because they share NSApp's main menu, key window and delegate.
- [wp4r2-app-shell] main.swift starts NSApplication manually inside MainActor.assumeIsolated, so that the headless tasks (--reset-integration, the descriptor limit, the forced language) run before NSApplicationMain and the delegate exists before the launch Apple Events (odoc) are dispatched.
- [wp4r2-app-shell] AppKit keeps the first Services menu it is given, so a rebuilt menu bar must reuse that NSMenu instance. AppKit also inserts Start Dictation and Emoji & Symbols (plus hidden fn/globe alternates) into the Edit menu once per menu bar; tests count them once.
- [wp4r2-app-shell] Window frames come back from AppKit backing-aligned; placement tests compare within 0.5 pt.
- [wp4r2-app-shell] Running a coverage-instrumented Debug app binary from a script writes default.profraw into the current directory. scripts/snapshots.sh exports LLVM_PROFILE_FILE=/dev/null.
- [wp4r2-app-shell] '.localized' marker files do not localize standard folder names outside the real home. A fixture home shows Desktop/Documents in English in German snapshots, and its breadcrumb shows the temporary path (…/T/MacExplorer/Snapshot/Users/alex).
- [wp4r2-app-shell] SecItemDelete can remove only one match per call on file-based keychains; loop until errSecItemNotFound (bounded).
- [wp4r2-app-shell] CommandDispatcher.onPerform is the only generic after-command hook. The App uses it to clear the Dock recents after a confirmed Tools ▸ Clear History.
- [wp4r2-app-shell] ONLY="MacExplorerTests/AppE2E/<Suite>" scripts/test.sh selects nested Swift Testing suites of the hosted app tests. ONLY="ExplorerSystemTests" runs one package bundle through the app scheme.
- [wp4r2-app-shell] ExplorerSystem's SupportComponentsTests.noContactsFrameworkIsLoaded fails every time in the app-scheme run (scripts/test.sh without arguments; 3/3 runs, reproduced on a pristine copy of main without this WP). It passes when run alone and in the package scheme: another ExplorerSystem test running in parallel loads Contacts/AddressBookCore (Sharing.framework is among the loaded images) before the check, which fails at 0.16 s. This is not caused by the App.
- [wp4r2-app-shell] scripts/l10n-check.swift is order-dependent for strings with several substitutions. It keeps the placeholders of whichever '.other' form it visits last (dictionary order), so ExplorerDialogsUI's 'conflicts.summary %lld %lld %lld %lld' fails in about 1 of 3 runs ('placeholders differ'). lint.sh happened to pass.

## Findings (wave 4 round 3, raw notes)

- [wp4r3-services-requests] LSCopyKindStringForTypeInfo (resolved with dlsym, deprecated but still present) returns Finder's Kind text for a file name extension without touching a file, in the process language. UTType.localizedDescription is the terse form ('text', 'rich text (RTF)'). The kind of third-party types such as .csv comes from the claiming app and may be English on a German system (Finder shows the same text).
- [wp4r3-services-requests] FSEvents assigns event IDs asynchronously: a change made just before FSEventsGetCurrentEventId() can get a later ID. A listing anchor may therefore replay changes the listing already saw (harmless), so tests wait about 300 ms between setup and anchor.
- [wp4r3-services-requests] Recreating a volume FSEvents stream must replay from the oldest ID any subscriber still needs. Each subscriber then filters by its own 'seen' ID, and only subscribers whose folder the delivering stream covers are marked as seen; otherwise the old stream's batches hide the replay for a newly added folder.
- [wp4r3-services-requests] SettingsStore iterates AppSettings.catalog for change detection and managed values: rows that have a descriptor but are outside the catalog (supplementaryCatalog) must be added there, or their changes are never published (they are not 'unknown keys' either).
- [wp4r3-services-requests] ListFormatter.localizedString(byJoining:) uses the current locale; with a forced language, create a ListFormatter and set locale = LocalizationOverride.formattingLocale.
- [wp4r3-services-requests] Swift does not import Mach-O macros built with LC_REQ_DYLD (LC_LOAD_WEAK_DYLIB …); use the numeric values. Reading the load commands of the image that holds a module's code (dladdr on a type's metadata) gives a link check that does not depend on test order, unlike _dyld image lists (Sharing and others load Contacts at run time).
- [wp4r3-services-requests] A public initializer cannot use an internal symbol in a default argument; use an optional parameter and resolve the default inside.
- [wp4r3-services-requests] Running six package test suites in parallel (and other agents' builds) makes the performance tests fail (ItemSorter 100k sort, ProcessRunner timeouts, CrawlerPerformance first batch, DisplayMonitor burst); they pass when run alone with test-without-building -only-testing.
- [wp4r3-services-requests] String(describing:) of an NSError, CocoaError or POSIXError includes localized text; ExplorerError.logDescription(of:) maps those to code and domain and keeps the English description of Swift errors (DecodingError).
- [wp4r3-services-requests] The multi-valued Spotlight attribute kMDItemContentTypeTree with != has unclear semantics in metadata query strings; filter folders and apps after the query instead.
- [wp4r3-model-design-requests] NSTextView instances that own a TextKit text system are never deallocated in package test processes: NSTextView(frame:) and init(frame:textContainer:) with a local NSTextStorage both stay alive after an autorelease pool and a run-loop turn (only textContainer: nil deallocates). Tests cannot assert that a field editor goes away with its window.
- [wp4r3-model-design-requests] objc_getAssociatedObject/objc_setAssociatedObject on an NSWindow inside its deinit is safe (verified with a Swift subclass): per-window caches as associated objects avoid the 'Cannot form weak reference … in the process of deallocation' abort that WeakWindow(window) caused. A MainActor-isolated static key pointer cannot be referenced from nonisolated code (use nonisolated(unsafe) or MainActor-only access). isolated deinit works on NSWindow subclasses in tests.
- [wp4r3-model-design-requests] Protocol requirements with default implementations are satisfied silently by the default when a conformer's method has a different signature (for example a non-optional parameter); after extending a Model contract with defaults, build the UI packages and compare signatures (BrowserViewController.sizeColumnToFit(_ key: PropertyKey? = nil) matches, expand/collapse are still missing there, so the defaults run).
- [wp4r3-model-design-requests] ItemIconView-style loads: Task { [weak self] in await self?.load() } keeps self alive for the whole load; hold a weak box and look the view up again after every await, cancel in viewWillMove(toWindow: nil) (not viewDidMoveToWindow, which also fires for views never in a window), and cancel from deinit through a Sendable holder of the Task.
- [wp4r3-model-design-requests] Settings written through app.stores.settings.set reach app.settings asynchronously; model code that reads its own write right away (HomeModel.setExpanded then isExpanded) sees the old value — tests must wait (eventuallyOnMain).
- [wp4r3-model-design-requests] DiscoveredHost.hasFileSharing is true for any host with an SMB service record, whatever its category; test fakes for 'devices without file sharing' must have no SMB service.
- [wp4r3-model-design-requests] AQS path:="<absolute path>" is an exact full-path comparison ("" escapes a quote); OR-joined path restrictions select exactly a set of items, and Spotlight compiles them to kMDItemPath candidates that the evaluator post-filters — used for item-list tabs.
- [wp4r3-model-design-requests] An @Observable stored property may have a didSet as long as it never assigns the property again (TabModel.expandedFolders forwards changes to InlineExpansion).
- [wp4r3-model-design-requests] Under heavy machine load from parallel work packages (load average 10–14, another agent's app at 100 % CPU) whole suites fail with 'Condition not met within 5.0 seconds' (Model 'tab loads folder', DialogsUI 'volumes arrive', FolderPickerSheetTests); the same suites pass in isolation and on rerun. Check uptime before hunting regressions.
- [wp4r3-model-design-requests] FolderContents.item(withID:) only finds visible items; filtered-out items (needed for dimmed parents in Details tree mode) come from FolderContents.anyItem(withID:).
- [wp4r3-browser-pages] [wp4r3-browser-pages] Swift cannot declare NSAccessibilityElement subclasses conformant to NSAccessibilityElementProtocol (the overlay's accessibilityIdentifier() optionality differs, and overriding it returning String makes it worse). A runtime cast `as? any NSAccessibilityElementProtocol` returns nil too. The rotor APIs (RotorEntry, custom rotor results) need that type, so BrowserUI adopts the ObjC protocol at run time (objc_getProtocol("NSAccessibilityElement") + class_addProtocol on the virtual element classes, AccessibilityElementConformance) and sets element identifiers with setAccessibilityIdentifier instead of overriding accessibilityIdentifier().
- [wp4r3-browser-pages] [wp4r3-browser-pages] Destructuring a fixture tuple with `let (_, grid) = try await makeFixture()` releases the BrowserFixture at once (deinit tears the app down), so the view's snapshot empties mid-test. Keep the fixture in a named constant (withExtendedLifetime).
- [wp4r3-browser-pages] [wp4r3-browser-pages] NSTextField with lineBreakMode .byTruncatingTail/.byTruncatingMiddle never wraps, even as a wrappingLabel with maximumNumberOfLines. Use .byWordWrapping plus cell.truncatesLastVisibleLine for multi-line labels that truncate.
- [wp4r3-browser-pages] [wp4r3-browser-pages] NSTableHeaderCell drawn outside an NSTableHeaderView paints an opaque near-black background in Dark Mode. Custom list headers (Home lists) draw their own titles, separators and SF Symbol sort chevrons.
- [wp4r3-browser-pages] [wp4r3-browser-pages] In a flipped NSView, frameCenterRotation turns the other way: a chevron.right rotated -90° points up. Disclosure chevrons in flipped headers use +90° for expanded (down).
- [wp4r3-browser-pages] [wp4r3-browser-pages] DirectoryModel.extendedValue(of:key:) returns PropertyValue.none (not nil) for keys that are not loaded yet, so `extendedValue ?? item.extra[key]` never falls back. Treat .none as missing (GalleryViewController.value(_:of:)), or the Gallery loses Spotlight's dimensions and lays out again with default aspect ratios.
- [wp4r3-browser-pages] [wp4r3-browser-pages] String interpolation of Int in loc() formats with grouping separators ('4,000 × 3,000'). Pixel dimensions and other digit-only values pass String(value) (key '%@ %@').
- [wp4r3-browser-pages] [wp4r3-browser-pages] NSMenuItem titles lose the U+00A0 before the German ellipsis (they come back with a plain space); compare menu titles with NBSP normalized.
- [wp4r3-browser-pages] [wp4r3-browser-pages] Rendering a whole content area with CALayer.render(in:) shows layer-drawn content (CAShapeLayer borders, thumbnails), but a sticky header hides the rows scrolled under it. Pick visible items when reviewing selection drawing. A temporary package test that renders views to PNG is a quick visual review for pages that the snapshot fixture cannot populate (Gallery with thumbnails, Home with favorites/tags).
- [wp4r3-browser-pages] [wp4r3-browser-pages] This Mac's folder template sorts by Name, which would reorder the provider's fixed Folders order and the startup-volume-first drive order. BrowserUI reorders the snapshot rows inside each group by the provider's LocationSection order while the sort is the default Name ascending (ProviderOrder); ⇧-ranges follow it through ItemSurface.displayOrder.
- [wp4r3-browser-pages] [wp4r3-browser-pages] HomeModel.setExpanded writes the whole ui.home.expandedSections dictionary from app.settings, which has not propagated yet between writes. Several setExpanded calls in a row keep only the last one, so Collapse All writes one merged dictionary.
- [wp4r3-browser-pages] [wp4r3-browser-pages] Views like the Gallery bar and the page bars are configured by ObservationTracker turns, outside a task-local LocalizationOverride. Tests compare their texts with values resolved under `LocalizationOverride.$language.withValue(nil)` and check the English/German wording separately.
- [wp4r3-chrome-commands-requests] NSTextField(wrappingLabelWithString:) stops wrapping as soon as lineBreakMode is set to a truncating mode; use .byWordWrapping plus cell.truncatesLastVisibleLine = true to get wrapped text whose last visible line ends with an ellipsis.
- [wp4r3-chrome-commands-requests] For drag-hover panels (breadcrumb chevron drop panel), AppKit delivers draggingExited of the chevron before draggingEntered of the panel row, so the close must be delayed (closeDelay 0.4 s) and cancelled when a panel row is entered.
- [wp4r3-chrome-commands-requests] Implicit member construction (.init(...)) works for types of packages the test target does not import directly (for example CloudItemState via the Model); naming the type fails to compile.
- [wp4r3-chrome-commands-requests] App announcements (VoiceOver) are only posted for the key window in tests: set fixture.app.keyWindowID = window.id, otherwise the announcement list stays empty.
- [wp4r3-chrome-commands-requests] NSPopover with behavior .applicationDefined keeps a search-field popover (date picker) open while the field keeps typing focus; show it only when window.isVisible, offscreen test windows otherwise log 'Invalid view geometry'.
- [wp4r3-chrome-commands-requests] Create heavy per-window views (the search date popover) lazily; creating them eagerly per window saturated the main actor in the full ChromeUI suite and caused flaky 5 s eventually timeouts.
- [wp4r3-chrome-commands-requests] cacheDisplay renders omit materials, scroll view contents and sibling overlays, and dim controls of inactive windows; verify overlays (banners, drop panels) by rendering them alone. Snapshot-mode command-bar labels look grey for the same reason.
- [wp4r3-chrome-commands-requests] RecordingChromeController.navigationPaneRevealsLocations defaults to true, so tests of the model-tree fallback of Expand to Current Folder must turn it off.
- [wp4r3-chrome-commands-requests] Fixture-based command tests with 5 s 'tab loads folder' timeouts (HelpCommandsTests) fail under a parallel Release build (load average around 18); they pass on rerun. Consider longer timeouts for fixture setup.
- [wp4r3-chrome-commands-requests] While parallel work packages merge into main, recreate the workspace after the first merge and re-adopt the new Model/Core APIs in a second pass; workspace.sh diff compares against the baseline, not against current main.
- [wp4r3-chrome-commands-requests] In snapshot mode every dialog-backed command (Connect to Server…, Add Network Location…) is disabled because DialogPresenterFactory.make returns nil until the DialogsUI coordinator is wired.
- [wp4r3-dialogs-rest] A public class with an `isolated deinit` needs an explicit @MainActor even in a package with defaultIsolation(MainActor.self). Debug arm64 builds, but Release x86_64 fails with 'deinit is marked isolated, but containing class is not isolated to an actor'.
- [wp4r3-dialogs-rest] UndoManager.groupsByEvent merges every settings write in the same run-loop turn into one undo group (tests, or several writes from one click). Settings use groupsByEvent = false and open one group per step (SettingsModel.registerUndoStep).
- [wp4r3-dialogs-rest] SwiftUI view bodies run outside Swift task-locals, so a task-local LocalizationOverride does not reach them. Review renders must set the global override language.
- [wp4r3-dialogs-rest] An NSHostingController inside a toolbar-style NSTabViewController resizes the window and jitters on tab switches. Use sizingOptions = [] and set preferredContentSize from an estimated height capped at 80% of the screen.
- [wp4r3-dialogs-rest] The full ExplorerDialogsUI suite timed out under main-actor load. A shared TestConcurrencyGate (limit 10) with @Suite(.limitedConcurrency) on every suite fixed it; the run takes about 26 s.
- [wp4r3-dialogs-rest] UTType(filenameExtension: "savedSearch") returns a dynamic type. Saved searches must use UTType("com.apple.finder.smart-folder").
- [wp4r3-dialogs-rest] Activating an NSLayoutConstraint between views that have no common ancestor crashes. Use constants for spacers across separately built stacks.
- [wp4r3-dialogs-rest] Loc keys built by string interpolation (settings.tagColor.\(n)) are not picked up by catalog extraction; use a static switch. Integer placeholders that are not counts should be passed as String so they do not become %lld plural variants.
- [wp4r3-dialogs-rest] l10n-check rejects 'Verknüpfung' (the alias rule). Reword it to Alias or a neutral term.
- [wp4r3-dialogs-rest] Tests that apply Properties changes must wait until the submitted jobs have finished (PropertiesFixture.finishJobs(of:)); otherwise the apply-pipeline race hangs the run.
- [wp4r3-dialogs-rest] Debug app launch traps in BlockingCallGuard: AppDelegate.launch() calls ArchiveTemporaryStore.shared.removeAll() on the main thread. Release launches fine.
- [wp4r3-dialogs-rest] scripts/l10n-check.swift can fail once while another workspace is merging into main; a rerun without changes passes.

## Findings (wave 4 round 4, raw notes)

- [wp4r4-visual-qa] NSStackView as a window's content view: leading-aligned arranged views get an 'NSStackView.Align' leading constraint at priority 260 and a '>= 0' trailing edge, so fittingSize leaves out the trailing edge inset. A window narrower than a row then also loses the leading inset, because priority 260 breaks against NSWindow-current-width at 500. Add required leading >= inset and trailing <= inset constraints for every arranged view (DialogsUI SheetBuilder.keepInsideEdgeInsets, applied in DialogWindow.init).
- [wp4r4-visual-qa] A pull-down NSPopUpButton gets its width from its first item: size the sheet (window.setContentSize(content.fittingSize)) only after filling it.
- [wp4r4-visual-qa] Details (NSOutlineView with a header): the header floats over the rows. At the top, clip.bounds.minY is -header height and clip.contentInsets.top equals the header height, and documentVisibleRect.minY includes the area under the header. Measure scroll anchors from clip.bounds.minY + contentInsets.top, and clamp restores to [-insets.top, docHeight + insets.bottom - clipHeight]. Anchors cross layouts on a layout switch: a grid restore must snap positions inside its leading inset to 0, or Details (offset 0) scrolls the grid's inset away.
- [wp4r4-visual-qa] SF Symbols with NSImage.SymbolConfiguration(paletteColors:) and one colour paint every layer in that colour, which hides the checkmark or minus of checkmark.square.fill / minus.square.fill. Pass [mark, container], e.g. [.white, .controlAccentColor].
- [wp4r4-visual-qa] Off-screen review renders: a window that was never on screen has layers without contents, and layer-backed views draw their layer-less subviews into their own layer only when displayed. Call layer.setNeedsDisplay() + displayIfNeeded() on view-backed layers before CALayer.render(in:) (Design ViewSnapshot does this). Giving every view its own layer (wantsLayer) makes table cells and progress rows appear.
- [wp4r4-visual-qa] Render limits: SwiftUI Forms (Settings) come out blank through the layer tree but draw correctly through cacheDisplay. Vibrant SwiftUI styles (.secondary text, bordered buttons inside an inspector/material) render in their base colours (black in both appearances). macOS 26 hosted pop-ups and buttons (_NSCoreHostingView<AppKitPopUpButton>) that already drew through a SwiftUI CGDrawingLayer are missing from both capture methods. The selected NSTabView segment (glass) is transparent in the PNG.
- [wp4r4-visual-qa] macOS 26 NSButton subclasses and NSSearchField are drawn by hosted _NSCoreHostingView<AppKitButton> controls and report AXUnknown as accessibilityRole() while the window is off screen. Set the role explicitly (AccessibleButton now sets .button; the chrome search field sets textField/searchField).
- [wp4r4-visual-qa] The FileSystemAccessTests guard matches plain substrings, so a method name like makeDefaultFileManager() matches 'FileManager()'.
- [wp4r4-visual-qa] Running xcodebuild inside a workspace's .base copy creates .swiftpm folders there. workspace.sh diff then reports them as deletions (the ws listing excludes .swiftpm, the base listing does not). Remove them before merging.
- [wp4r4-visual-qa] Snapshot mode: --snapshot-layout is set before the tab's view resolves, and the resolution overwrites it, so every layout snapshot shows Details (or the template layout). Its side effect exposed the Details scroll bug above.
- [wp4r4-visual-qa] German text lengths: nothing is cut off in the window chrome at 560–1180 pt (the command bar collapses labels into icons in order), in the Settings tabs, the Properties tabs or the conflict and file-operation dialogs. The only German overflow was the sheet-margin bug above (Connect to Server 'Bezeichnung:', [Durchsuchen ▾] [+]).
- [wp4r4-logic-fixes] An App-hosted test that reaches app.dialogs.showAlert with the real DialogCoordinator blocks in NSApp.runModal until someone clicks. The AppTests run that took 30 615 s (FinderIntegrationE2ETests.aMissingFolderIsReported -> URLSchemeHandler.reportNotFound) waited about 8.5 h on such an alert. Hosted tests must inject RecordingDialogHost or a recording DialogPresenting.
- [wp4r4-logic-fixes] NSMetadataQuery can stay silent forever and never post finishedGathering, for example for scopes Spotlight does not index or while mds is busy. Every consumer must bound gathering; SpotlightGatheringBound does this with a stall timeout that does not count paused time.
- [wp4r4-logic-fixes] Spotlight never indexes /var/folders (TMPDIR), /tmp or /private/var/tmp; mdfind returns nothing there even with indexing on. Treat these as never indexed and crawl them, or tests that search in a TemporaryDirectory wait for results that never come.
- [wp4r4-logic-fixes] A Date round trip through URLResourceValues.creationDate loses nanoseconds, because Date is Double seconds since 2001. Keeping the exact creation time needs st_birthtimespec plus setattrlist(ATTR_CMN_CRTIME) with a timespec.
- [wp4r4-logic-fixes] Cleanup that runs after continuation.finish() in an AsyncStream races with the consumer, which may already check the result. Clean up before finish().
- [wp4r4-logic-fixes] A TaskGroup-based timeout still waits for children that ignore cancellation, because the group joins all children. Use a continuation race (IntegrationSupport.withTimeout / AsyncTimeout.run) that resumes on the first result and leaves the stuck child behind.
- [wp4r4-logic-fixes] Location identity for .search ignored the scope roots, raw query and connector, so two different multi-root or connector searches collapsed into one history entry. The identity must include every field that changes results; plain searches keep their old identity for stored history.
- [wp4r4-logic-fixes] Substring matching for forbidden type names in lint-style tests produces false positives (makeDefaultFileManager contains FileManager). Match names that start with an uppercase letter only as whole identifiers.
- [wp4r4-logic-fixes] Swift Testing requires the display name before traits: @Suite("Name", .timeLimit(...)) compiles, @Suite(.timeLimit(...), "Name") does not.
- [wp4r4-logic-fixes] Adding enum cases is only compatible for enums the UI reads with if-case (VirtualItemTarget, HomeRecommendationReason). Enums the UI switches over exhaustively (TabPlaceholder, HomeEntryRole, Location, PropertiesRequest.Tab) need a coordinated change.
- [wp4r4-logic-fixes] DynamicCommandMenus alternates (Option key) reuse the entry's payload unless Alternate.payload is set, so a menu builder that ignores alternate.payload runs the primary action.
- [wp4r4-logic-fixes] Running three xcodebuild test runs in parallel makes timing-sensitive tests (ModelFixture 'tab loads folder', ItemSorter 100k, CrawlerPerformance first batch) fail; they pass sequentially. Run package tests one after another for a final verdict.
- [wp4r4-logic-fixes] eventually() from ExplorerTestSupport in @MainActor suites needs eventuallyOnMain, or Swift 6 reports a Sendable error for the captured main-actor state.
- [wp4r4-app-integration] NSApp.runModal(for:) started inside DispatchQueue.main.async freezes every MainActor job: GCD does not drain the main queue re-entrantly, so the modal session runs while the block that started it is still executing. Scratch check: 1 tick versus 19 ticks when started from RunLoop.main.perform. In the hosted tests this turned one unanswered alert into a 30 615 s hang of the following test.
- [wp4r4-app-integration] AppKit key-equivalent matching: an item with a lowercase letter and .shift in its modifier mask also matches the unshifted chord. Write shifted letters as capitals.
- [wp4r4-app-integration] The hosted test app is never active: NSApp.keyWindow and mainWindow are nil, so nil-targeted actions go to the app delegate. Keys that views handle themselves must be delivered with NSWindow.sendEvent.
- [wp4r4-app-integration] Foundation Process passes arguments and the environment in decomposed (NFD) form. A test that needs exact precomposed bytes must pass them through a file read by the shell.
- [wp4r4-app-integration] Bundle.main.resourceURL is relative to the bundle URL, and URLComponents(url:resolvingAgainstBaseURL: false) then drops the base. Use absoluteURL before adding fragments.
- [wp4r4-app-integration] AppServices.live uses SystemTrash, the user's Trash. Every hosted test that deletes must replace it with a folder Trash in the fixture.
- [wp4r4-app-integration] xcodebuild -only-testing for Swift Testing suites nested in an extension needs the full path (MacExplorerTests/AppE2E/<Suite>). With a shorter path it runs 0 tests and still reports TEST SUCCEEDED.
- [wp4r4-app-integration] An empty .localized marker file inside a standard-named folder (Documents, Users ...) makes the system return its localized name, so fixtures can mimic a real home (Benutzer:innen, Dokumente).
- [wp4r4-app-integration] NSWorkspace.icon(forFile:) for a fixture folder that stands in for a volume root returns a folder icon. The snapshot mode injects an IconSource that answers with the startup disk's icon.
- [wp4r4-app-integration] main moved during the work package: Model gained its own NameIndexController, which duplicated App code. Sync non-owned paths from main into both the workspace and its .base before the final test run and merge.
- [wp4r4-app-integration] ChromeUI WindowRotorTests.cutItemsListWhatPasteWouldMove timed out once (5 s eventually) under the full parallel run. It passed in isolation and on the rerun, so it is load-sensitive.
- [wp4r4-app-integration] Final verification in the workspace: make debug, then scripts/test.sh fully green on the second run (233 hosted app tests with 3 intermittent known issues, plus 5879 package tests); swift scripts/l10n-check.swift OK (15 catalogs, 4941 keys); scripts/lint.sh passed; merged with workspace.sh merge. INSIGHTS.md is not an owned path, so the findings above still need to be added there.

## Findings (wave 5 round 1, raw notes)

- [wp5-r1-system, corrected in round 2] A11Y-G080: the round 1 recording was wrong. `FontSizeCategory` does not hold `UICTContentSizeCategory…` names, and the mapping is not one step per slider position: the slider stores short names (XXXS … AX5) with point sizes, and each position maps to the D-66 step nearest to points/13 (D-78; see "[wp5-r2-system] A11Y-G080" in the round 2 findings). Still valid from round 1: on macOS 27 the desktop text-style table is flat (CTFontDescriptorGetTextStyleSize(UICTFontTextStyleBody, <category>, platform 3) is 13 pt for every category) and NSFont/SwiftUI `.body` stay at 13 pt for every DynamicTypeSize, so the system gives no point size to follow; no distributed change notification is confirmed, so re-reading on app activation stays the mechanism.
- [wp5-r1-system] Local Network privacy (DEV-042/DEV-201): macOS grants it per process, so ExplorerSystem keeps one process-wide LocalNetworkPrivacyMonitor.shared. NetFS mounts and TCP probes report into it, and every NetworkBrowser follows it from init (it subscribes before reading the state), so the DEV-042 banner follows denials without any Model wiring (NetworkModel subscribes to browser events in AppModel init). Reports carry their source; browsing evidence wins: a browser answers a contradicting mount/probe report, but never another browser's report, otherwise two browsers would answer each other forever. Only LocalNetworkPrivacy.isLocalNetworkHost hosts (RFC 1918, link-local, ULA, .local; not loopback) report granted. Tests must inject their own monitor: `.shared` leaks reports between parallel tests, and any test that uses a real NetworkMounter or RemoteDesktopProber with the default would leak into the hosted app's state.
- [wp5-r1-system] An actor can start a long-lived follower Task in its init with [weak self] once all stored properties are set. A `for await` loop over a stream that never ends never re-checks the weak reference, though, so the actor's deinit must cancel the task through a Sendable holder (OwnedTask). The test aReleasedBrowserStopsFollowingThePrivacyState guards the subscriber count.
- [wp5-r1-system] [wp5-r1-app] A `Mutex` cannot be passed as a function parameter ('parameter of noncopyable type must specify ownership'), and a DispatchSourceTimer handler cannot capture it either. Wrap it in a small final Sendable class (SyncedHomeFolderCache) and capture the class; cancel the timer to break the retain cycle.
- [wp5-r1-system] `let error = await #expect(throws: ExplorerError.self) { … }` returns the thrown error (Swift Testing 6.1+). The old pattern `do { try await f() } catch let e as ExplorerError { #expect(…) }` passes silently when nothing is thrown; NetworkMounterTests had this hole.
- [wp5-r1-system] Errors built outside LocalizationOverride carry text in the process language (German on the development machine). Compare such fields with the text resolved in the same context, not inside withLanguage("en").
- [wp5-r1-system] Load-sensitive ExplorerSystem tests: DiskImageIntegrationTests (for example encryptedImagesUseStandardInputOnly, 'hdiutil: create failed - Ordner nicht leer') and AIActionsTests.theSystemModelReportsItsAvailabilityWithoutCrashing (contextSize 0) failed intermittently at load averages of 12–17 while other agents ran builds. They pass on rerun, in isolation and in the full runs of Oct 6; keep an eye on them as possible flakes.
- [wp5-r1-system] Mounting an APFS snapshot (mount_apfs -s) and unmounting that root-owned mount both need root. Under D-55 (no helper), listing local snapshots in Previous Versions would ask for an administrator password twice, once on open and once at the 5-minute idle unmount, so the list points to Time Machine instead, which browses local snapshots itself (DEV-155). AppleIDSettings.appex declares a settings scene 'icloud'; a deep link that opens iCloud directly with that scene is unverified, so SystemSettingsPane.iCloud uses the plain extension identifier.
- [wp5-r1-system] iCloud Desktop & Documents (DEV-075): detect it with isUbiquitousItem read from a fresh URL after removeAllCachedResourceValues(). Desktop and Documents count as iCloud Drive items whose root(for:) is the folder itself (pins and domain stop there). They must not become cloudRoots, otherwise the breadcrumb and navigation pane would show them as iCloud Drive. Status reads inside them re-probe, so toggling the option in System Settings is picked up on the next read.
- [wp5-r1-core-stores] LocalizationAudit.Glossary.builtIn is now loaded from Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json (.process flattens it to the bundle root; bundledURL checks both places). New forbidden variants apply to every package's LocalizationTests: Home-Ordner/Basisordner, Dateiendung, Auslassen, Stopp, Beides behalten, Papierkorb leeren, Volumen, Anwendungen (outside property.value.perceivedType.*), Folder Options/Ordneroptionen (outside command.app.settings.title.toolsMenu) and others. Workspaces that are not merged yet should run ExplorerCoreTests/LocalizationAuditTests.everyCatalogOfTheRepositoryFollowsTheGlossary after syncing.
- [wp5-r1-core-stores] The style audit has a new rule, germanQuotes: German values must not contain ASCII " or the English closing quote ”. LocalizationAudit.isSpokenKey also lints spoken keys outside accessibility./a11y. (segments accessibility, announcement, rotor, accessibilityLabel/Value, axLabel, …Spoken). New German strings in any package must follow both rules, or that package's LocalizationTests fail.
- [wp5-r1-core-stores] Built-in template columns now use the exact Appendix C widths (130/140/90). PropertyCatalog.measuredDefaultWidths apply only to columns the user adds later. BrowserUI's ColumnWidths.effectiveWidth still widens date columns that are at a default width to the readable date width at draw time.
- [wp5-r1-core-stores] CompactItemTable.replace(at:with:) must look up the new identity before writing the row. After the write, the row's index slot still sits at its old hash and can shadow the other row, which kept duplicate identities after renames onto existing names.
- [wp5-r1-core-stores] Under load average 11–13, ItemSorterTests.sortsHundredThousandItemsWithinTheBudget failed with 1.18 s against a 1.0 s bound and passed on the rerun (known load-sensitive). scripts/l10n-check.swift failed once on ExplorerDialogsUI 'conflicts.summary' (known order dependence) and passed on 4 reruns.
- [wp5-r1-fs-ops] To make tests match a CHECK 'Verified by' line, nest new suites in an extension of the named suite in their own files (`extension FileOperationEngineTests { @Suite(.timeLimit(.minutes(3))) struct NetworkDelete { … } }`). The test ID becomes FileOperationEngineTests/NetworkDelete/test().
- [wp5-r1-fs-ops] Operation journals record volume roots canonically (/private/var/…) but item paths as the job received them (/var/…). OperationRecovery.remapped therefore missed every record when a volume under /var or /tmp came back at another mount point; it now replaces both spellings (OperationRecovery.spellings(of:)). Volumes in /Volumes are not affected.
- [wp5-r1-fs-ops] An hdiutil -nobrowse FAT32 image keeps its volumeUUIDString when it is attached again at a different mount point, and FileManager.mountedVolumeURLs(options: []) lists it. The test DiskImage gained attach(atMountPointNamed:) to simulate a drive that comes back elsewhere.
- [wp5-r1-fs-ops] Progress.addSubscriber(forFileURL:) deliveries arrive within 0.2 s when the suite runs alone, but took 4–8 s while the whole package ran in parallel. Bound those waits generously (60 s), not by the typical latency.
- [wp5-r1-fs-ops] The NAV-G001 path lint (ColonNameFixtureTests) scans every Sources folder. Packages that have not adopted the rule yet are listed in pendingAdoption, and their findings are recorded with withKnownIssue(isIntermittent: true), so they do not block other packages while still being reported. Remove a package from the list once it is clean, or regressions in it go unnoticed.
- [wp5-r1-fs-ops] At load average ~13, ArchiveReaderTests.aPassphrasePromptStopsBsdtarAtOnce (3 s bound) and DirectoryWatchHubTests.manyFoldersStayWithinTheDescriptorBudget (10 s condition) failed once and passed on the rerun; they are load-sensitive.
- [wp5-r1-chrome] NSButton's built-in Space handling does not fire in off-screen test windows (never key in the test process). Buttons that must be pressable from the keyboard in package tests handle Space/↩/Enter in keyDown themselves (StatusBarButton, CommandBarButton). NSButton.accessibilityPerformPress returns false off-screen although it performs the click.
- [wp5-r1-chrome] During resignFirstResponder, window.firstResponder is still the resigning view, so UI that compares firstResponder (the tree's disclosure triangles) stays in the focused state. Track a flag set in becomeFirstResponder/resignFirstResponder (NavigationOutlineView.hasKeyboardFocus).
- [wp5-r1-chrome] Renaming an expanded folder in the navigation tree re-lists its children under the new node ID (a loading row first). The outline document shrinks and the clip view is clamped, so the pane keeps the intended scroll origin across tree changes until the rows are back or the user scrolls (keptScrollOrigin). With ManualScheduler, tests must advance until the children return.
- [wp5-r1-chrome] ValueFormatter already abbreviates path values with ~. Passing that text to PathText.abbreviated gave "/~/Documents", and URL(filePath: "~/Documents") gave a broken link for Original Location. Build links and display text from the raw value.
- [wp5-r1-chrome] Mixing NSPasteboard.writeObjects (item API) with addTypes/setPropertyList/setString (legacy API) on a cleared pasteboard loses the legacy types. Write one NSPasteboardItem that has every type. A directory URL's path keeps its trailing slash, so normalize it before writing paths as text.
- [wp5-r1-chrome] NavigationCellView loaded its icon only when the node changed, so navigation.pane.iconStyle, the sidebar row size and Differentiate Without Colour did not apply live. The cell now caches the icon by everything the icon depends on.
- [wp5-r1-chrome] F2 or ⌘⇧N on a tree node reached performOwn without menu validation, so This Mac, Network and the Libraries root opened a rename field. Own node commands now check their own state first.
- [wp5-r1-chrome] WindowModel.init and insert are internal. Tests build a 'Not connected' restored tab with TabModel(state:app:), then start(notConnected:), then app.move(tab, to: window, at:).
- [wp5-r1-chrome] TrashSnapshot has an internal initializer, so UI package tests cannot make TrashModel non-empty. ChromeDependencies.trashIsEmpty is the seam for the trash/trash.fill icon (TAB-020).
- [wp5-r1-chrome] FakeFileSystem streams every listing batch without a pause. Tests of streaming states ('Loading…', the count growing with batches) serve the folder with FakeLocationProvider (deliversOnStart = false) and send LocationBatch values by hand.
- [wp5-r1-chrome] navigation.pane.alwaysShowAvailabilityStatus defaults to true. Tests of hover-only glyphs must turn it off first.
- [wp5-r1-chrome] A local `let (window, model) = try await model(...)` that shadows a helper method of the same name produces misleading errors ('cannot infer contextual base in reference to member'). Name such helpers makeX.
- [wp5-r1-search-preview] Spotlight on macOS 27.0 (26A428): `kMDItemFSName == "*"` matches NOTHING (`"**"` and `kMDItemContentTypeTree == "public.item"` match everything); any comparison of `kMDItemFSInvisible` (== 0, == 1, != 1, !(…)) empties the whole query silently; positive `kMDItemPath` comparisons (exact, prefix or contains) match nothing while `kMDItemPath != …` is always true. Queries must avoid these attributes: hidden items and folders are post-filtered, a folder's index state is probed by kMDItemFSName in its parent.
- [wp5-r1-search-preview] The index reports kMDItemFSInvisible = 0 (mdls too) for UF_HIDDEN files, which ARE indexed; dot files and everything below dot folders are not indexed at all (moving a file into a `.Trash` folder drops it from the index at once); package contents (.app/.bundle) are not indexed under ~/Library/Application Support. Read st_flags with lstat to recognise UF_HIDDEN candidates.
- [wp5-r1-search-preview] Spotlight's `d` modifier folds é, è, ç, ñ, ï, ë, ø and ß (= ss) but not ä, ö, ü, å ("*grun*"cd misses "Grün"); NFC and NFD stored names are both found by an NFC value; `?` is literal; an inner `*` is unreliable ("report*.docx" finds nothing, "rep*01.docx" sometimes does). Compile wildcard terms to their longest literal and post-filter.
- [wp5-r1-search-preview] NSMetadataQuery live updates: the NSMetadataItem of a deleted file has no kMDItemPath when the removal is reported; keep a map ObjectIdentifier(item) → path of delivered items (MetadataQuerySession.pathsByItem).
- [wp5-r1-search-preview] Spotlight integration fixtures: TMPDIR, /tmp and dot folders under the home are never indexed; `~/Library/Application Support/MacExplorerTests/Spotlight-<UUID>` is (IndexStatusService still treats ~/Library as not indexed for planning, so tests use the backends directly). `mdimport` returns at once; indexing took 1–35 s depending on machine load, so waits are bounded at 150 s and the suite skips when a 90 s probe is not indexed.
- [wp5-r1-search-preview] Real-Spotlight latency criteria ("appears within 3 s") are measured from the moment an independent raw query sees the change to the moment the view has it; the indexing delay itself depends on mds load.
- [wp5-r1-search-preview] SwiftUI's `.accessibilityIgnoresInvertColors()` leaves no trace in an NSHostingView's view or layer tree on macOS 27 (identical trees with and without it); CALayer/NSView have no exemption property; Invert Colours is `CAWindowServerDisplay.invertsColors`, a display-wide filter. AppKit only reports the state (NSWorkspace.accessibilityDisplayShouldInvertColors). Re-probed on macOS 27.0.1 (26A434) including the NSHostingView's and its children's accessibility attribute names: no difference with .accessibilityIgnoresInvertColors() (its in-process AX tree has no children, and only the hosting view's generic type name changes). Decision: the "Keep photos in original colours" option is not offered; probe ExplorerPreviewTests/ThumbnailViewsTests.invertColoursCannotBeIgnoredPerView fails when a macOS starts honouring the modifier.
- [wp5-r1-search-preview] A Swift Testing `@Test(arguments:)` with 300+ CPU-bound cases runs them all in parallel and starved CrawlerPerformanceTests.theFirstIndexedBatchArrivesWithin100Milliseconds (1.6–2.4 s against a 0.8 s budget in every full run, 0.4 s alone); `.serialized` on the golden suite fixed it.
- [wp5-r1-search-preview] `withKnownIssue("…", isIntermittent: true)` pins a documented platform difference (Spotlight not folding ü) without failing on a system where it behaves differently; a suite-level `.enabled("…") { await probe() }` condition reports every test as skipped.
- [wp5-r1-search-preview] `LocalizationOverride.withLanguage("de") { … #expect(try await …) }` picks the synchronous overload and fails with 'errors thrown from here are not handled'; write the closure as `{ () async throws in … }`.
- [wp5-r1-search-preview] To create file names in an exact Unicode form (NFC vs NFD), write them with POSIX open()/rename() and String.withCString; APFS keeps the form but treats NFC and NFD names as the same name, so two such fixtures need different names.
- [wp5-r1-search-preview] Linking VisionKit in ExplorerPreview (the Visual Look Up viewer) does not change its test-process behaviour: QuickLookUI already loads the same ContactsUI chain (INSIGHTS Platform).
- [wp5-r1-commands] App-provided sheets that DialogsUI does not have yet can be added to ExplorerCommands' CommandPanelPresenting with default implementations returning `.unsupported`/nil; the handlers fall back (alert, Disk Utility) and the App keeps compiling until it implements the sheet.
- [wp5-r1-commands] `NSPrintPanelAccessorizing` needs no `@preconcurrency` in a defaultIsolation(MainActor) package (the compiler warns it has no effect); `RunLoop.main.perform { MainActor.assumeIsolated { operation.run() } }` runs an app-modal print panel outside a main-actor job.
- [wp5-r1-commands] PDFKit's printOperation view answers knowsPageRange with the PDF's page count, so print tests can assert pages without running the panel; NSPrintInfo() with an explicit paper size keeps tests independent of the Mac's printers.
- [wp5-r1-commands] Photo layouts on US Letter with ¼-inch margins: two 4×6 in, two 5×7 in (landscape), nine wallet prints only at 2.5×3.25 in (2.5×3.5 fits eight), 35 contact-sheet thumbnails.
- [wp5-r1-commands] `CommandResult.submitted(_:)` is a static function in ExplorerCommands (returns .performed/.cancelled), not an enum case: `guard case .submitted = result` does not compile; tests assert `.performed` and inspect `fixture.submittedJobs`.
- [wp5-r1-commands] FakeVolumeEvents.volume(...) records have no bsdName; tests of encryption or diskutil-based commands must set it. RecordingChromeController.renameSelectedNavigationNode() returns true only while focusedArea == .navigationPane.
- [wp5-r1-commands] VolumeEncryptionService.diskutil and ProcessResult helpers: the URL constant is internal to ExplorerSystem; `checked(tool:)` is public in Core. KeychainPasswordStore calls block on keychain prompts and belong on a private serial queue.
- [wp5-r1-design-browser] The full ExplorerBrowserUI suite (370+ fixture tests) hit many 5-second eventuallyOnMain timeouts under machine load: each BrowserFixture builds FakeServices and an AppModel on the main actor (~170 ms in Debug), and with hundreds of cases queued the deadlines expired. A TestConcurrencyGate (limit 8, Support/ConcurrencyGate.swift) with @Suite(.limitedConcurrency) on every MainActor suite fixed it: 434 tests in about 45 to 55 s.
- [wp5-r1-design-browser] AppKit menu tracking can be driven in package tests: queue keyDown/keyUp events with NSApp.postEvent, schedule menu.perform(#selector(NSMenu.cancelTracking), afterDelay: 3, inModes: [.common, .eventTracking]) as a bound, then call popUp(positioning:at:in:). NSMenuDelegate.menu(_:willHighlight:) records the highlighted items. The `.palette` icon row natively supports ↓ into the row, ←/→, ↩/Space and ↑/↓ out (verified, about 0.8 s per test).
- [wp5-r1-design-browser] An @objc method named perform(_:) on an NSObject subclass clashes with NSObject.perform(_:) (performSelector). Menu items targeting it crash with 'unrecognized selector'. Use another name in test recorders.
- [wp5-r1-design-browser] NSOutlineView keeps cell and row views attached to their items only with moveItem(at:inParent:to:inParent:). reloadData after a re-sort reuses views by row, so VoiceOver's element object for an item changes. DetailsViewController now moves rows for pure re-sorts of up to 2,000 rows (A11Y-G001 element identity).
- [wp5-r1-design-browser] VolumeEvent, VolumeList and VolumeCapacityCache are ExplorerSystem types. UI packages and their tests can still build and match them with implicit member syntax (`.volumesChanged(.init(volumes: [record]))`, `case .volume(.willUnmount(let record))`, `fakes.capacityCache = .init(fileURL: url)`) without importing ExplorerSystem.
- [wp5-r1-design-browser] DirectoryModel.extendedValue(of:key:) returns nil for keys not loaded yet and .some(.none) for keys that were loaded without a value. 'nil plus the key is in tab.metadata.valueKeys' is the pending (Calculating) test. The pending state can be observed deterministically by calling the layout's viewSettingsDidChange() right after adding a column, before any suspension point.
- [wp5-r1-design-browser] Testing This Mac live updates: the location re-lists through the ManualScheduler after volumesChanged, so tests must advance fakes.scheduler inside the eventually loop. Without that the new drive never appears.
- [wp5-r1-design-browser] QuickLookPanelController.selectionDidChange schedules its reload with RunLoop.main.perform, so panel.reloads changes one run-loop turn after the data source snapshot. Tests must wait for the reload count, not only for the snapshot.
- [wp5-r1-chrome] Edit ▸ Undo sends a nil-targeted undo:. NSTextView does not implement it, so it reaches NSWindow, which undoes on the window's undo manager (the file operations), not on a field editor's overridden undoManager. ChromeFieldEditor therefore implements undo:/redo: and validates them against its own textUndoManager (SRCH-009, NAV-034).
- [wp5-r1-chrome] FakeFileSystem counters (callCount, listedFolderPaths) are per fixture but not per path. The address bar's subfolder probe and the chevron loader can list the same folder twice, so 'only X was listed' assertions should use Set(listedFolderPaths).isSubset(of:) rather than array equality.
- [wp5-r1-chrome] LocationSymbols.symbolName(for:) now matches immediateIcon: 'tag' for colourless tags, nil for a coloured tag's dot, and 'magnifyingglass' for searches except coloured tag searches. TabView.iconSymbolName is therefore reliable for TAB-020 tests.
- [wp5-r1-chrome] Within ChromeUI, chevron menus can only list ancestors of the tab's own location. For a protected location such an ancestor is shown by a tab, so mayList already allows it. The real NAV-151 risk is listing a non-protected parent (home) that touches protected children; the new test shows only home is listed.
- [wp5-r1-design-browser] Quick Look's rename rule (MAC-G007 rule 6) works only for renames made in the app: FileOperationCenter.selectResults calls TabModel.expectResults before the watcher's remove+add arrives, so the selection moves to the new name. An external rename (FSEvents remove+add) empties the selection in SelectionModel.contentsDidChange, and in the selection model rule 1 closes the panel first. Tests that simulate a rename must call tab.expectResults([newID], renaming: false) before sending the change set.
- [wp5-r1-design-browser] `#selector(NSDraggingDestination.draggingEnded(_:))` warns in Swift 6 ('protocol as a type must be written any'); `#selector(NSOutlineView.draggingEnded(_:))` names the same selector without the warning. NSTableView does not implement draggingEnded(_:) on every macOS version, so call super only when instancesRespond(to:) says it does.
- [wp5-r1-design-browser] NSButton titles may turn the German U+00A0 before '…' into a plain space. Tests compare button titles with no-break spaces normalized.
- [wp5-r1-design-browser] [wp5-r1-chrome] Changing an ExplorerDesign string breaks tests in other packages that assert it: the German drop description in ChromeUI's AddressBarAcceptanceTests asserted the old caption, found only after syncing main into the workspace and building the dependent ChromeUI. Run the dependent UI packages' tests, or report the change as a cross-package request. The German drop-caption conflict itself (OPS-024/NAV-019 said „Verschieben nach „%@““, 03-views/10-a11y and the catalog „Nach „%@“ verschieben“) is settled by D-74 in favour of the catalog.
- [wp5-r1-design-browser] keyboard.returnKeyRenames (and the other preset-linked keyboard settings) are stored but never reach the effective key bindings: KeyBindingPreset.applying(_:to:) is internal and nothing calls it, so ↩ follows only the preset's table.
- [wp5-r1-commands] The App's AppApplicationActions (App/Sources/Composition/ChromeServices.swift) conforms to ExplorerCommands' ApplicationActionPerforming. Requirements added later with protocol-extension defaults (frontToBackWindowIDs, cascade) are therefore satisfied silently by the no-op defaults, and nothing tells the App to implement them. Every new requirement with a default needs a matching request to the App.
- [wp5-r1-commands] Browser NSWindows carry no NSWindow.identifier in production, although AppKitApplicationActions' identifier convention `de.macexplorer.browserWindow.<uuid>` assumes one. Only the App's WindowFactory registry (nsWindow(for:)) finds them. Window-level helpers should take an NSWindow, or a lookup closure, instead of relying on the identifier.
- [wp5-r1-commands] In package tests, borderless NSWindows ordered front at (-20000, -20000) show up in NSApp.orderedWindows and keep their relative order, which is enough to test z-order logic off screen. Set isReleasedWhenClosed = false before close(); a counting NSWindow subclass that overrides setFrame(_:display:) proves whether a placement was applied again.
- [wp5-r1-commands] LinkResolver.resolveAliasForDisplay returns .needsMount for an alias whose server volume is unmounted, and ItemDetails then sets FileItem.linkTarget to the recorded target path. linkTarget is nil only for broken aliases, so 'linkTarget != nil' correctly enables Show Original for remountable aliases.
- [wp5-r1-commands] IndexStatus.unknown is 'treated as not indexed' by the search planner, but Turn On Indexing does not offer it, because the state could not be read; performing it anyway runs nothing.
- [wp5-r1-commands] Retrying a workflow run after its merge: workspace.sh diff still lists every file changed against the baseline, and merge copies them again (identical content is harmless; catalogs are re-merged key by key). Before redoing work, compare main with the workspace (diff -rq) to see what is left.
- [wp5-r1-dialogs] scripts/dev/refresh-resource-bundles.sh deletes the embedded resource bundles. If you run it between `xcodebuild build-for-testing` and `test-without-building`, every test crashes with 'unable to find bundle named ExplorerDialogsUI_ExplorerDialogsUI', and the run reports 0 tests. Run it before building, or use `xcodebuild test -only-testing:…`.
- [wp5-r1-dialogs] Clean Up thresholds (DEV-021 ↔ PANE-145, resolved for DEV-021 as the sheet owner and now in the spec): large files are 1 GB (1024³ bytes) or more, searched in the home folder without ~/Library and without hidden items (on volumes without the home folder: the whole volume); old Downloads are top-level Downloads items added more than 90 days ago, by date added, whatever their size; only MacExplorer's caches are checked by default, like Windows Disk Cleanup. Clean Up runs as ordinary FileOperationCenter jobs (emptyTrash, deletePermanently, moveToTrash) and the cache removal happens in ExplorerDialogsUI behind CleanUpSafety, tested with an injected file system; there is no CleanUpJob, so CHECK DEV-021 names ExplorerDialogsUITests/CleanUpSheetTests only.
- [wp5-r1-dialogs] Clean Up runs the Trash before the moves: empty the volume's Trash and await FileOperationCenter.completion(of:) before moving large files or old Downloads to the Trash. Otherwise the moved items could be emptied with it and lose their undo.
- [wp5-r1-dialogs] Clean Up path rule (CleanUpSafety): compare canonical paths (standardized so `..` is gone, /private removed from /var, /tmp, /etc) and also the path with the parent folder's symlinks resolved, so a link inside Downloads cannot lead to /System. Large files never include hidden components (other users' .Trashes/<uid>, .Spotlight-V100, dot folders).
- [wp5-r1-dialogs] This development machine's uid is 502, not 501. Tests that build `.Trashes/<uid>` paths must use getuid().
- [wp5-r1-dialogs] ArchiveTemporaryStore.defaultRoot is inside the test runner's own TMPDIR (the same per-user temp dir the app uses). Any test that lets Clean Up remove MacExplorer caches must inject a temporary folder (DialogCoordinator.Services.archiveTemporaryRoot / CleanUpDialogs.archiveTemporaryRoot), or it could delete real app cache entries. CoordinatorFixture now passes a temporary folder.
- [wp5-r1-dialogs] FileOperationCenter.deletePermanently and moveToTrash return nil without submitting when a confirmation is needed and app.dialogs is nil. FakeJobBuilder.planDelete still records the request, so a test can assert what would be deleted without answering an alert. emptyTrash, by contrast, submits without asking when app.dialogs is nil, so tests must finish that job themselves (fixture.finish) or the caller's completion wait never ends.
- [wp5-r1-dialogs] Review renders (MX_RENDER_DIR) of sheets with check boxes, including NSButton check boxes inside NSTableView cells, show no buttons on macOS 26 (hosted button rendering). The layout and texts of the Clean Up sheet were reviewed in en/de light/dark with that limitation.
- [wp5-r1-model] NSFilePromiseReceiver.receivePromisedFiles raises NSInternalInconsistencyException unless called during prepareForDragOperation/performDragOperation/concludeDragOperation. The old Model code awaited before calling it, so every promise drop (Mail attachment, Photos) crashed the app. DragPasteboard.content(of:) now begins receiving synchronously when the pasteboard is the drag pasteboard (FilePromiseStaging.begin → FilePromiseReception); drop targets must read the content inside performDragOperation. Promises cannot be pasted.
- [wp5-r1-model] app.windows is front to back now (TAB-046): register() inserts new windows at index 0, key windows move to the front. Tests must use app.windows.first for the newest window.
- [wp5-r1-model] Main-thread budget tests: use Tests/Support/MainActorStallMonitor + TestBudget.scaled (§4.9 Release numbers × MACEXPLORER_PERF_TOLERANCE × 2 in Debug) inside .exclusive suites; a ticker in a .limitedConcurrency suite measured other tests' main-actor work (67 ms vs 50 ms).
- [wp5-r1-model] FakeFileSystem.list now filters and sorts on a detached task (from a snapshot taken at the call): with 100 000 items the main-actor filtering made catch-up measurements include fake overhead (2.9 s → 1.7 s).
- [wp5-r1-model] NavigationTreeModel expands a node before DirectoryTree.expandRecursively, so 'only newly visible rows count' skipped the root's children; expandRecursively(rootIsNew:) counts them (ChromeUI NavigationPaneTests.expansionStopsAtTheLimitAndAsksToContinue).
- [wp5-r1-model] View changes made before the folder's view resolution (updateView, setCalculatesAllSizes) are overwritten by the resolution; tests wait for tab.resolvedView.resolution != nil first.
- [wp5-r1-model] Windows' ascending Size sort keeps folders together (folders first even with keepFoldersOnTop off); pending folder sizes sort after measured folders inside that block.
- [wp5-r1-model] ForeignProgressMonitor.Snapshot has only an internal memberwise init; Model tests build snapshots with @testable import ExplorerFileSystem.
- [wp5-r1-app] AppModel (TAB-046) only moves the key window to the front of `windows`. The App must report other order changes through AppModel.updateWindowOrder(frontToBack:). WindowFactory now does this on didBecomeMain/didMiniaturize/didDeminiaturize and in AppEnvironment.willTerminate() before the session is written, so windows come back in z-order (SessionPlacementE2ETests).
- [wp5-r1-app] Folder capabilities (NAV-G020) disable Paste, Cut and Rename in folders the user cannot write as soon as the folder's access class is known. Error-injection tests that chmod before opening the folder race the listing and fail once the machine is fast enough. Change permissions after the command was enabled (unreadable source after ⌘C, read-only folder after ⌘X or while the rename editor is open).
- [wp5-r1-app] Foundation's Process.terminationStatus raises an Objective-C exception while the child still runs, and that ends the whole hosted test host. After terminate(), wait for the exit (AppTests awaitChildExit: SIGTERM, then SIGKILL after 5 s, bounded reaping).
- [wp5-r1-app] Swift Testing applies the shortest time limit, so AppE2E's 2 minutes caps every hosted test case. A case that exceeds it makes xcodebuild restart the test host ('Restarting after unexpected exit, crash, or test timeout'), and the remaining tests run in a new process.
- [wp5-r1-app] The hosted test host has fewer than 10 descriptors open, so setrlimit(RLIMIT_NOFILE, 256) in a hosted test reproduces -MXTestForceNOFILE 256 in-process. Anything that spawns processes must run serialized with it, which is why LocalizationGateTests lives inside AppE2E.
- [wp5-r1-app] FSEvents streams created with kFSEventStreamCreateFlagWatchRoot open a descriptor on every component of the watched path in the client library (watch_path). That is why 50 tabs exhaust 256 descriptors; the breakdown at the peak is mostly '/', '/private', '/private/var' … opened again and again.
- [wp5-r1-app] On macOS 26/27 the FAT32 (msdos) driver writes about 30 files a second on a disk image (AppleDouble files included). The Debug copy engine moves about 90 items a second onto disk images while 50 tabs watch. Stress scenarios with 12 000 items cannot fit the hosted 2-minute limit and are scaled (2 000 copied, 1 000 moved, a 400-level tree to FAT32).
- [wp5-r1-app] OSLogStore(scope: .currentProcessIdentifier) works in hosted tests without entitlements, but position(date:) is approximate: filter entry.date yourself. Use a composedMessage CONTAINS predicate, because reading every entry of a hosted run took about 9 s.
- [wp5-r1-app] Quit-then-relaunch tests must tear the quit environment down completely (environment.tearDown after willTerminate). Its folder watchers and memory are released asynchronously: compare descriptor counts as deltas, and do footprint arithmetic signed. UInt64 'restored - oneWindow' trapped with an arithmetic overflow and crashed the host.
- [wp5-r1-app] The details pane is SwiftUI (NSHostingView), and its accessibility tree is not walkable from inside the snapshot process. The localization review reads the texts it renders from DetailsPaneModel.content (header, section titles, row labels and values, actions).
- [wp5-r1-app] [wp5-r1-fs-ops] [wp5-r1-model] Failures observed in main during round 1, outside the App and identical on the unchanged package sources: ExplorerFileSystemTests FileSystemAccessTests.modelAndUIPackagesDoNotAccessTheFileSystemDirectly (findings in ExplorerModel and in the newly merged ExplorerDialogsUI PropertiesDataSource, which calls FileManager directly), ExplorerCommandsTests FileCommandsTests.newWindow* and DriveCommandsTests.openAutoPlayOffersTheChoicesOfTheDrive (they read app.windows.last as the newest window, but AppModel.windows is front to back since TAB-046), ClipboardCommandHandlerTests.copyAsPathQuotesEachPathOnItsOwnLine (OPS-014 format change) and FileCommandsTests.turningOnFinderSidebarPinsRunsTheSelfTest. The hosted app tests passed: 401 tests, 22 known issues of other packages.
- [wp5-r1-app] workspace.sh merge leaves deleted folders behind as empty directories. The empty App/Help/de had to be removed by hand: with generateEmptyDirectories (project.yml) it would otherwise ship as an empty help language.
- [wp5-r1-repo-owner] A11Y-G016, Office/iWork Quick Look accessibility, probed on macOS 27.0.1 (26A434) with a `QLPreviewView` (style .normal) in an off-screen window, 6 s after setting previewItem, walking accessibilityChildren in-process: RTF and ODT previews are an in-process QLTextScrollView › QLTextView, an AXTextArea whose value is the document text (readable). DOC and DOCX previews are a QLWeb2View (AXGroup over a WebKit view, WKFlippedView) with no children in-process, and a web archive preview is an NSAccessibilityRemoteUIElement (out-of-process view); whether VoiceOver reads them could not be checked without VoiceOver. A WordML file named .xml previews as plain XML text. ExplorerPreview's hidden text fallback (QuickLookPreviewContent.accessibilityText: a 1×1 AXTextArea "Text of %@" / „Text von „%@““ with up to 200 000 characters extracted by NSAttributedString) is therefore active for rtf, rtfd, doc, docx, odt, wordml and webarchive; for RTF and ODT it duplicates the readable QLTextView, so limiting it to the web-rendered and remote formats would avoid a second text area. Pages, Numbers, Keynote, XLSX and PPTX were not probed (no fixtures, no iWork apps on this Mac) and have no fallback; their VoiceOver result is part of the manual A11Y-G132 script 11. Probe pitfall: elements that are not NSViews (NSAccessibilityRemoteUIElement) raise NSUnknownKeyException for KVC keys such as accessibilityRole; use the NSAccessibilityProtocol methods. Applied: the fallback now covers only rtfd, doc, docx, wordml and webarchive; RTF and ODT rely on Quick Look's readable QLTextView.
- [wp5-r1-repo-owner] D-75 evidence, macOS 27.0.1: CloudSharingUI's string tables (ManageViewService.xpc, CloudSharingUISKExtension.appex) label the iCloud sharing options "Can make changes" / „Bearbeitung erlauben“ and "Can view only" / „Darf nur ansehen“; "View and Download Only" is „Nur anzeigen und laden“. System strings can be read with `plutil -convert json -o - <bundle>/Contents/Resources/Localizable.loctable` (one dictionary per language).
- [wp5-repo-owner-l10n] scripts/l10n-check.swift (OPS-G040) compares placeholders per variation path now; it used to keep only the last `.other` form it happened to visit, so strings with two substitutions (ops.conflicts.summary) passed or failed by dictionary order. Rules: the base value, every "other" form and every other variation must match between en and de (positions only compared when every placeholder of both values is positional); a plural form such as "one" may drop placeholders of its "other" form but not add or change one, with non-positional placeholders numbered in printf order (so "One item in %@" for "%lld items in %@" fails: %@ would take the count); every plural variation needs "one" and "other", German must be pluralized wherever English is; substitutions must agree on argNum and formatSpecifier, and every %#@name@ needs its substitution. Swift Testing's withKnownIssue fails a test once the known issue stops occurring, so fixing a gate bug includes removing the wrapper (AppTests/LocalizationGateTests).
- [wp5-repo-owner-l10n] Release gate (OPS-G041): `swift scripts/l10n-check.swift --release` also fails while Glossary.json has a concept with isWindowsVerbatim true and a status other than "verified"; scripts/build.sh runs it for CONFIG=Release (make build, make dmg) and scripts/make-dmg.sh with SKIP_BUILD=1. Glossary concepts may carry a `notes` string (verification sources); ExplorerCore's Codable Concept ignores unknown keys, so the JSON stays decodable without a Core change.
- [wp5-repo-owner-l10n] Windows' German check box for "Do this for all current items" is „Für alle aktuellen Elemente wiederholen“ (heise Windows 10/11 articles, windowspage tip with the registry value ConfirmationCheckBoxDoForAll), not the research proposal „… übernehmen“. MacExplorer uses „Für alle aktuellen Objekte wiederholen“ (D-12 item term); Glossary.json forbids „Für alle aktuellen … übernehmen“ so an old catalog merged back fails ExplorerCoreTests. Lowercase „wiederholen“ does not trip the tryAgain rule (its pattern \bWiederholen\b is case-sensitive). New folder („Neuer Ordner“, „Neuer Ordner (2)“) and the copy name („Name - Kopie“, „Name - Kopie (2)“, CopyNameTemplate) match Windows 11.
- [wp5-repo-owner-l10n] The template names of ExplorerOperations.xcstrings (template.*.newName) still record "verification status (OPS-G041): unverified" in catalog comments. They are not Glossary.json concepts, so the release gate does not see them; verifying them means moving them into the glossary (isWindowsVerbatim) or updating the comments. Windows 11 24H2 removed WordPad, so its "Neues RTF-Dokument" template may no longer exist there.
- [wp5-repo-owner-l10n] scripts/extract-system-terms.py (run with `python3 -I`): Finder's en.lproj holds only Localizable, LocalizableMerged, ServicesMenu and the Slices tables; the English nib strings are compiled into Base.lproj nibs, so nib tables come out German-only. Finder's LocalizableMerged has "untitled folder" and "New Folder" both as „Neuer Ordner“. Two runs on the same system produce byte-identical JSON (sorted keys, no timestamp).
- [wp5-repo-owner-l10n] scripts/uninstall.sh runs each installed copy's `MacExplorer --reset-integration [--purge]` before lsregister -u and rm. The headless reset also purges when PURGE=1/yes/true is in its environment (IntegrationReset.headlessOptions), so the script starts it with PURGE=0 and lets the --purge switch decide. The app's purge removes $TMPDIR/MacExplorer (QuickLook, Preview, Devices, Burn, FirstAid …) but not "$TMPDIR/MacExplorer Mail Attachments" or the de.macexplorer.templates-* staging folders; the script removes those too.
- [wp5-repo-owner-lint] scripts/lint.sh matches the code part of a line only: an awk pass removes the `//` comment (a `//` inside a string literal stays) and the rule regex runs again on the rest, so comments never trigger a rule while string literals still do (MAC-G087 "yyyy, DEV-198 AppleScript text). Pass regexes to awk through ENVIRON, not `awk -v` (which turns `\.` into `.` with a warning), and count zsh lines with `lines=("${(@f)text}"); $#lines`: `${#${(f)text}}` is the string length when the text has one line.
- [wp5-repo-owner-lint] Two allow mechanisms with different meanings: `// lint:allow <reason>` marks a legitimate exception on the line; scripts/lint-baseline.txt ("RULE|path|code", one entry per occurrence) lists real defects that wait for their owner (OPS-052 ChromeTheme address capsule colours, A11Y-G121 beeps in AddressBarView and five ExplorerPreview sites, A11Y-G083 Onboarding title 20 pt). Stale baseline entries are warnings, not failures, so a package team that fixes a defect in its workspace is not blocked by a file it does not own; the repository owner deletes the entry. scripts/verified-by-allowlist.txt works the same way for CHECK.md "Verified by" suites that do not exist (149 at the end of wave 5 round 1).
- [wp5-repo-owner-lint] ExplorerDialogsUI's DialogThemingTests honours its own marker `color:allow`; the lint honours `lint:allow`. A line that is an exception for both needs both words (ViewOptionsPanel's colour well carries `// lint:allow color:allow …`).
- [wp5-repo-owner-lint] OPS-G018 gaps the lint cannot see: DeviceDiscovery.exchange (ExplorerSystem/Network/DeviceDiscovery.swift) creates its UDP socket with socket() and never sets FD_CLOEXEC (Darwin has no SOCK_CLOEXEC; use fcntl(fd, F_SETFD, FD_CLOEXEC) right after socket()), and the lint recognizes a POSIX open() only by an oflag argument that starts with O_ or is a variable named *flag(s)/oflag.
- [wp5-repo-owner-lint] FileNameFieldEditor beeps for every refused key, but the OPS-086 balloon (which also posts the VoiceOver announcement) only appears when the rejection has a message; a rejection of control characters only (message nil) beeps with nothing visible, which A11Y-G121 does not allow.
- [wp5-repo-owner-lint] Verified-by references with the wrong test target (the suite exists in another target; the name-only check accepts them): ExplorerCoreTests/VolumeFilterTests and ExplorerCoreTests/VolumeNamingTests (in ExplorerSystemTests), ExplorerModelTests/EffectiveShortcutResolverTests (in ExplorerCoreTests), ExplorerSystemTests/FinderPreferencesReaderTests (in ExplorerStoresTests). Fixed in wave 5 round 2; scripts/traceability.swift now resolves a reference in the target it names (Packages/<Package>/Tests/<Target> or AppTests) and reports a suite of another target with the target that declares it.
- [wp5-r2-repo-owner] End of wave 5 round 2: scripts/lint-baseline.txt is empty (every listed defect was fixed), scripts/verified-by-allowlist.txt went from 136 to 90 entries. Most stale names were the suite of another name that verifies the item: a renamed suite (PermissionJobTests → PermissionsJobTests, ViewCommandsTests → ViewCommandHandlerTests, DeleteE2ETests/RenameE2ETests → RenameDeleteE2ETests), a suite of the file with another name (OperationAnnouncementTests.swift declares OperationAnnouncementTextTests and OperationAnnouncementEventTests; NavigationAnnouncementTests.swift and ImageActionsTests.swift likewise; FinderIntegrationE2ETests.swift declares AppleEventRevealE2ETests, URLSchemeE2ETests, ServicesE2ETests and DockMenuE2ETests) or a planned view test whose behaviour landed in the acceptance or round-two suites. Before naming `Suite.test`, resolve the type that encloses the function: tests in `extension DetailsViewControllerTests` belong to that suite, and the file name says nothing. The entries left need a test or a decision; they are listed in the round's owner report.
- [wp5-r2-repo-owner] scripts/l10n-check.swift (MAC-G088) also checks App/Resources/ServicesMenu.xcstrings and AppShortcuts.xcstrings, and compares the app catalogs that are not keyed by `loc` calls with what they localize: InfoPlist with the localizable strings of App/Info.plist (bundle names, copyright, usage descriptions, CFBundleTypeName and UTTypeDescription values, which InfoPlist.strings keys by the English value), ServicesMenu with the NSServices `NSMenuItem ▸ default` titles, AppShortcuts with the `phrases:` of App/Sources (`\(.applicationName)` is `${applicationName}` in the catalog, whose values are `stringSet`s). It reads the committed App/Info.plist that XcodeGen writes from project.yml, so a project.yml change needs `xcodegen generate` before the gate sees it.

## Findings (wave 5 round 2, raw notes)

- [wp5-r2] Plain ⌘E cannot be the global "open window" shortcut (D-05 settled on ⌥⌘E). ⌘E is MacExplorer's own Drive ▸ Eject (`drive.eject`, Finder parity, Appendix A §7 row 27) and "Use Selection for Find" in AppKit text apps (Safari, Mail, TextEdit, Xcode, Terminal); a system-wide `RegisterEventHotKey` chord would take it away from every app. KeyBindingRules rule 13 (`.globalEqualsInAppBinding`, severity `.refused`) rejects a global shortcut equal to an in-app binding, so a ⌘E default would fail the preset validation and the Settings recorder (`SettingsModel.globalShortcutProblem`) would refuse its own default. ⇧⌘E is Expand to Current Folder, plain ⌥ chords are dead keys on many layouts (⌥E types an accent) and ⌃⌥ chords belong to VoiceOver. The default lives in ExplorerCore (`AppSettings.GlobalShortcut.defaultOpenWindow`, `KeyBindingPreset+Data` `.appGlobalNewWindow`) and is quoted in about 25 places (CHECK.md MENUS-G18/TAB-031, docs/plan/features, docs/guide, docs/KEYBOARD_SHORTCUTS.md, README.md, App/Help/en/finder.html, Onboarding.swift, ShortcutRecorder.swift, GlobalHotKeyController.swift); change them together.
- [wp5-r2] Machine load: parallel agent workspaces push the load average to 20–45 on 18 cores (plus Defender scanning), and a whole xctest process can stall for about 3 s, so 1-s and 5-s wall-clock bounds fail although the logic is right. Prove ordering and timeouts structurally: hold a fake read with an `NSCondition` gate that has a bounded wait and release it after the result, use a long debounce so that a non-debounced event is the only way to pass, or show that an operation that never finishes (a FIFO without a writer) still returns. Keep wall-clock bounds only as hang guards with wide headroom. ExplorerSystem's `IntegrationSupport.withTimeout` and the fake Bonjour delays use `Task.sleep` on the cooperative pool and were affected.
- [wp5-r2-core-stores] Core timing at load 30–45: one wall-clock sort run took 1.25 s against a 1-s Debug budget, and a process "terminated after 200 ms" took 12–26 s. Single-threaded budgets are now measured in thread CPU time (`clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)`), and termination bounds sit far below a long tool's run time instead of being tight.
- [wp5-r2-fs-ops] At load ~44, `Progress.addSubscriber(forFileURL:)` deliveries took longer than 6 s and five ForeignProgressMonitorTests failed. Waits that assert no latency now use 60 s, and the pause/resume test waits for each round trip before the next request.
- [wp5-r2-search-preview] Under load 25–30 ExplorerPreview's shared `PreviewWork` queue backs up: a wait for animated-image frames took 17 s instead of 0.3 s. Waits on preview decodes need bounds of 10–15 s although they finish in well under 1 s on an idle machine.
- [wp5-r2] Parallel workspaces drift while a work package runs: other packages, and sometimes the owned paths, change in the repository. Before the final build, rsync every non-owned package from the repository into both `<WS>` and `<WS>.base` (otherwise the workspace compiles against stale APIs, for example without `ForeignProgressMonitor.Snapshot.isDownloading`); bring root changes of owned paths in with `git merge-file <ws file> <base file> <root file>`, copy the root version into `.base`, re-test, then merge. `workspace.sh diff` compares against the old baseline only. A resumed workspace whose package was already merged can still hold two-day-old copies of the other packages. A scratch copy of the current root with the owned paths overlaid, built with build-for-testing, shows whether every other package and test target still compiles.
- [wp5-r2-fs-ops] `workspace.sh merge` reports a false CONFLICT on a second merge of the same workspace: the repository then holds the first merged version, which differs from the pristine `.base`. After the first merge, align `<WS>.base` for the owned paths (rsync workspace → base), or copy the file once you have checked that only your own change differs.
- [wp5-r2-commands] Always call the repository's `scripts/dev/workspace.sh`. Run from inside a workspace, it resolves ROOT to the workspace and fails looking for `build/workspaces/<WS>.files.ws`.
- [wp5-r2-system] A11Y-G080, recorded on macOS 27.0.1 (26A434); supersedes the round 1 recording. System Settings ▸ Accessibility ▸ Display ▸ Text size stores short names in `com.apple.universalaccess` `FontSizeCategory` (global plus per-app entries): XXXS, XXS, XS, S, DEFAULT, M, L, XL, XXL, XXXL, AX1–AX5. Per-app entries can also be UseGlobal or Custom ("Customized in App"), which name no size. The values come from a static Swift array in `/System/Library/ExtensionKit/Extensions/AccessibilitySettingsExtension.appex/Contents/MacOS/AccessibilitySettingsExtension`, owned by UAPFontDefaultsHandler: 40-byte records of a small string (the stored value), a 64-bit point size (0 for DEFAULT) and the same small string again; the array header is the count followed by capacity × 2. The 15-entry table is the slider: XXXS 9, XXS 10, XS 11, S 12, DEFAULT, M 13, L 14, XL 15, XXL 16, XXXL 17, AX1 20, AX2 24, AX3 29, AX4 35, AX5 42 pt. The slider labels them "%@ pt" and shows "Default" for DEFAULT, which sits between 12 and 13 pt. The `UICTContentSizeCategory…` names that `strings` finds are only what System Settings writes for UIKit apps, and their letters mean other sizes (Dynamic Type XL is the 14-pt position L). MacExplorer maps each position to the D-66 step nearest to points/13 (D-78).
- [wp5-r2-system] A11Y-G080, UIKit apps: a 13-record subset of that table (no XXXS, no XXXL) serves UAPUIContentSizeFontHandler, which converts the short names to Dynamic Type and writes the result as UIPreferredContentSizeCategoryName: XXXS/XXS → XS, XS → S, S → M, DEFAULT/M → L, L → XL, XL → XXL, XXL/XXXL → XXXL, AX1…AX5 → AccessibilityM…AccessibilityXXXL. Finder registers its own FontSizeCategory preference with the default DEFAULT.
- [wp5-r2-system] Re-recording the text-size slider on a new macOS needs no slider moves (a system-settings change). ExplorerSystemTests' `SystemSettingsTextSizeTable` finds the table read-only on every run: it locates the DEFAULT record (the 16-byte Swift small string "DEFAULT" with 0xE7 in the last byte, next to an 8-byte zero), walks 40-byte records in both directions, checks the array header (count, then capacity × 2) and keeps the longest table. Both slices of the universal binary hold the same tables.
- [wp5-r2-system] Probing preference readers without changing real settings: a launch argument such as `-FontSizeCategory '{global = XL; version = "3.0";}'` (the NSArgumentDomain) overrides what `CFPreferencesCopyAppValue` and `UserDefaults(suiteName:)` return for com.apple.universalaccess in that process only. The private `-[NSApplication preferredContentSizeCategory]` stays UICTContentSizeCategoryL for a process without a per-app entry.
- [wp5-r2-system] Foundation Models on macOS 27.0.1: `SystemLanguageModel.default.contextSize` returned 0 while availability was `.available`, under heavy parallel load. SystemLanguageModelProvider falls back to 4096.
- [wp5-r2-system] macOS has no SOCK_CLOEXEC. Every BSD `socket()` gets FD_CLOEXEC through `fcntl(F_GETFD/F_SETFD)` right after creation, and the socket is closed if that fails (OPS-G018; ExplorerSystem's `MulticastExchange.makeSocket`).
- [wp5-r2-system] NAV-G001 in ExplorerSystem: `FileVersion.name` is a display name. Every API parameter that names a destination item (`FileVersionService.restore(_:to:name:)`, `DiskImageCreationOptions.name` for the file name, `CaptureItem.name` for the import target) is a display name and is converted with FileNameCodec. The path lint does not look at `appending(path:)`, which DialogsUI uses with display names (`PreviousVersionsTab.keepBothName`).
- [wp5-r2-search-preview] Since macOS 14, `NSView.clipsToBounds` defaults to false and `draw(_:)` can receive a dirtyRect larger than the bounds. The preview pane's transparency checkerboard filled whole 8-pt squares up to bounds.width/height while intersecting only with the dirtyRect, so it painted 2–8 pt outside a frame that is not a multiple of 8: a strip along the top and right edges of transparent images, up to the window edge. Fix: `clipsToBounds = true`, intersect with the bounds, fill only the image's aspect-fit rectangle (`backingAlignedRect` with `.alignAllEdgesInward`) and centre the clip view on whole points.
- [wp5-r2-search-preview] Control heights, measured on macOS 27.0.1 (26A434): NSButton (bezel .push, .recessed, .accessoryBar/.accessoryBarAction), NSPopUpButton, NSSegmentedControl and NSSearchField keep their height whatever their font: mini 16, small 20, regular 24, large 28, extraLarge 36 pt. A 29.25-pt title (13 pt at 225 %) is therefore clipped in a regular push button. Check boxes, labels, NSSecureTextField and bezel style `.flexiblePush` (24 pt at 13 pt, 42 pt at 29.25 pt) grow with their font. Text scaling in a view tree must remember each control's design font size (a weak NSMapTable keyed by the control or header cell), otherwise repeated live changes compound (13 → 29.25 → 65.8). ExplorerPreview's PreviewTextScaling steps the control size up until the control's height is at least the line height + 2.
- [wp5-r2-search-preview] ExplorerPreview's host contract (A11Y-G020, A11Y-G121, A11Y-G081, MAC-G051, NAV-G026). ExplorerPreview cannot import ExplorerModel or ExplorerDesign, so announcements, user feedback and the text scale arrive as injected values: PreviewPaneViewController exposes `feedback` (PreviewFeedback: announce, reportFailure), `textScale` (a Double), `foreignProgress` and `onForeignProgressAction`; QuickLookPanelController exposes `feedback`; `VisualLookUpWindowController(feedback:textScale:)` takes both; PreviewItem has `isLimitedAccess`. NSAccessibilityPriorityLevel raw values (10/50/90) equal ExplorerModel's AnnouncementPriority, so the host maps them with `AnnouncementPriority(rawValue:)`. The default `PreviewFeedback.none` announces nothing and never beeps; failures stay visible in the preview (PreviewNoticeView, the PDF find status), so a missing host connection never silences a message.
- [wp5-r2-search-preview] SpotlightBackend used to post-filter a whole NSMetadataQuery delivery before yielding any hit, and the test fake delivers all results in one event, so CrawlerPerformanceTests.theFirstIndexedBatchArrivesWithin100Milliseconds measured the full 5,000-candidate pass (0.83 s against 0.8 s under load). Deliveries are now checked in chunks of 256 (`SpotlightBackend.chunkSize`), so the first rows do not wait for the whole gathering.
- [wp5-r2-search-preview] `NSAttributedString(url:)` on .doc and .docx (the Word converters) returns the text with a trailing paragraph break; RTF does not. Trim before handing the text to VoiceOver or comparing it in tests.
- [wp5-r2-chrome] StatusBarView starts package-size walks inside a Task, so `FolderSizeProviding.sizes(of:)` and a fake's request counter run only after that task. Tests wait with `eventuallyOnMain` instead of asserting right after `update()`.
- [wp5-r2-chrome] A11Y-G081 in the chrome: `WindowChromeLayout.Input` takes `tabHeight` (the title-bar row is max(titleBar, tabHeight + 6)); without the tab bar the row grows to the navigation bar's height. ExplorerWindowController observes `dependencies.textScale` with its own ObservationTracker and calls `TabStripView.applyTextScale` and `NavigationBarView.applyTextScale`; at 100 % every height stays as before.
- [wp5-r2-chrome] SearchScopeBarView set its buttons' visible labels once, at creation, in the process language; only the accessibility labels followed LocalizationOverride. `update()` now calls `setLabel`. German catalog ellipses use U+00A0 ("Suche speichern\u{00A0}…"), so exact-string expectations must include it.
- [wp5-r2-chrome] ⌃-click arrives as `menu(for:)` followed by a mouseDown that carries `.control`, never as rightMouseDown; the outline view remembers the menu event's timestamp so that the following mouseDown does nothing. QLPreviewPanel's control methods are nonisolated overrides that need `MainActor.assumeIsolated`.
- [wp5-r2-core-stores] `URL(fileURLWithPath:)` without `isDirectory` checks the disk to decide the trailing slash. Identities and keys built from stored paths must pass `isDirectory` to stay disk-free (`StoredBookmark.comparablePath` and RecentItemsStore's ranked lists now do); otherwise a "disk-free" ranking stats every stored path, including those inside TCC-protected folders (NAV-151).
- [wp5-r2-core-stores] Background work asks `PrivacyProtectedLocations.BackgroundAccess` (Core) before touching a stored path. RecentItemsStore starts at `.unprotectedOnly`, so protected entries keep their last known path and are never pruned until the Model reports Full Disk Access or opened roots through `setBackgroundAccess`.
- [wp5-r2-core-stores] Repository-scanning tests must filter build folders on paths relative to the scanned folder. Work-package copies live below build/workspaces, so a "/build/" filter on absolute paths dropped every test source and made TraceabilityTests report every suite missing.
- [wp5-r2-core-stores] ExplorerCoreTests/TraceabilityTests and LocalizationAuditTests read CHECK.md, the test plan, the allow-list and every catalog of the checkout. Renaming a suite named in CHECK.md, or adding an `ops.*` key without a Glossary.json status, fails the Core tests although Core did not change.
- [wp5-r2-core-stores] Adding a provided command to Core's CommandCatalog fails ExplorerCommandsTests/RegistrationTests until Commands registers a handler. Land catalog additions and their handlers in the same round, or expect a red `make test` in between.
- [wp5-r2-fs-ops] FSEvents streams without `kFSEventStreamCreateFlagWatchRoot` still report the watched folder's own rename or removal: an event on the root path itself with ItemRenamed/ItemRemoved (with FileEvents). DirectoryWatcher, RootTracker and the content streams use it in place of RootChanged. Renames of the folder's ancestors are not seen that way; NAV-152's bookmark re-resolution on activation covers them.
- [wp5-r2-fs-ops] WatchRoot cost model, measured on macOS 27: (path components + 3) descriptors per path plus 1 per stream (`FileSystemEventStream.watchRootDescriptorCost`). At launchd's limit of 256 the watcher pool has 16 slots and the content share 8, so no content folder gets WatchRoot.
- [wp5-r2-fs-ops] `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor:create:)` for a folder under the test's /private/var/folders/…/T returns a fresh TemporaryItems/NSIRD_<process>_… folder on the same volume, so tests can use the production function. The engine checks `st_dev` itself and falls back to the in-directory temporary file when the folder lives on another volume.
- [wp5-r2-fs-ops] An in-process NSFilePresenter registered for a folder (`NSFileCoordinator.addFilePresenter`) receives `presentedSubitemDidChange`/`presentedSubitemDidAppear` for an `NSFileCoordinator(filePresenter: nil)` `.forReplacing` write of a new child. That makes the coordinated publish into a cloud domain testable without a File Provider extension.
- [wp5-r2-fs-ops] The NAV-G001 path lint keeps a per-occurrence baseline (ExplorerFileSystemTests/Support/PathLintBaseline.txt, lines "Package|File.swift|call text") instead of `pendingAdoption`: new findings fail in every package, baselined ones are reported as intermittent known issues, and lines that no longer occur are ignored, so owners who fix code in a workspace are never blocked. The ExplorerFileSystem owner prunes stale lines (ExplorerCommands, ExplorerPreview and ExplorerSystem became clean in round 2).
- [wp5-r2-fs-ops] The hosted test target is MacExplorerTests (not AppTests): `xcodebuild … -only-testing:MacExplorerTests/AppE2E/DescriptorStressE2ETests`. Under load ~30, the forced-256 stress case exceeded AppE2E's 2-minute limit, the host restarted, and the raised-limit case never ran.
- [wp5-r2-fs-ops] No iWork apps are installed on the development Mac, so the bundle layout that ApplicationDocumentTemplate assumes is unverified (OPS-096): Pages Contents/Resources/Templates/Blank.template, Numbers …/Blank.nmbtemplate, Keynote Contents/Resources/Themes/Basic White.kth or White.kth, searched two levels deep, names compared without case, spaces or sort prefixes. If the real bundles differ, the entries are simply not offered. Verify on a Mac with Pages, Numbers and Keynote (docs/RELEASING.md).
- [wp5-r2-commands] Sheets that do their own work: CommandPanelPresenting methods return CommandSheetOutcome (`.completed`/`.cancelled`/`.unsupported`), with FormatDriveChoice, DiskImagePasswordChoice and BurnOptionsChoice for the sheets that hand back data. `.unsupported` keeps the old alert, Disk Utility or System Settings path, so the App keeps compiling; each new requirement needs a matching App request, because the defaults are silent.
- [wp5-r2-commands] To test code that runs after a job ends (for example undo registration), clear FakeOperationRunner's auto outcome, run the job with `fixture.runLastJob()` so its side effects happen, then call `fixture.fakes.runner.finish(id, outcome:)`; `app.operations.completion(of:)` then resumes. With `setAutoOutcome` the engine finishes the job without running it.
- [wp5-r2-commands] Real Finder aliases can be created in a test TemporaryDirectory without TCC: `URL.writeBookmarkData(try target.bookmarkData(options: .suitableForBookmarkFile), to: aliasURL)`. `LinkResolver.resolveAliasForDisplay` resolves them. Compare paths with `resolvingSymlinksInPath()`, because the resolver drops the /private prefix.
- [wp5-r2-commands] The NAV-G001 path lint (ColonNameFixtureTests) reads one line at a time: an `appending(components:)` call split over several lines is reported even when every component is a literal. Keep such calls on one line.
- [wp5-r2-commands] VIEW-212: when `integrations.finder.useFinderVisibilitySettings` is turned off, SettingsStore restores MacExplorer's own values asynchronously. Tests wait for the setting (`waitForSetting`), not just for `finderMirroredKeys` to empty, otherwise the check-mark assertion is flaky.
- [wp5-r2-commands] The per-item read-only volume check stays cheap for large selections: it first collects the mount points of read-only volumes (usually none) and only then compares items. It uses the same `volume(containing:)` lookup as FolderLocationProvider, so the startup volume, whose read-only flag comes from the data volume, never counts as read-only.
- [wp5-r2-commands] Inside a type that has its own static `rename`, the POSIX call has to be written `Darwin.rename(...)`; otherwise Swift reports "use of 'rename' refers to instance method".
- [wp5-r2-commands] A job that wraps an engine job and renames its result can keep one undo step: change the path in the undo record's `.after` placement (a rename keeps the file ID, size and modification date). Use `renamex_np(RENAME_EXCL)` and fall back to a plain rename only when `lstat` shows the same inode, so that a case-only rename on a case-insensitive volume works (ExplorerCommands `Infrastructure/NamedAliasJob.swift`).
- [wp5-r2-dialogs] A tuple destructuring such as `let (_, monitor, url, tab) = try await open(...)` frees the discarded fixture at once. DialogFixture's isolated deinit then runs `app.tearDown()`, which stops the ForeignProgressCenter (and other model streams), so published snapshots never arrived. Keep fixtures alive with a named binding plus `defer { withExtendedLifetime(fixture) {} }`.
- [wp5-r2-dialogs] NSGridView (FormGridView) mirrors for right-to-left only if every view's `userInterfaceLayoutDirection` is `.rightToLeft` before the first layout pass; changing it later (even with needsLayout/needsUpdateConstraints) leaves the labels on the left. A package-level RTL review must build fresh tab views (`PropertiesTabFactory.tabs`) with RTL set, then lay them out.
- [wp5-r2-dialogs] `PropertiesWindowController.ok()` returns as soon as the apply plan is submitted (`apply(closing: true)`); the folder template and picture writes run afterwards in `model.pendingExecution`. Tests that check the store after OK must await `controller.model.pendingExecution?.value`.
- [wp5-r2-dialogs] SwiftUI's `HelpLink { }` (macOS 14+) gives the standard round "?" button in the Settings panes. Like other SwiftUI controls it cannot be found through accessibility in package tests, so the behaviour is tested via `SettingsModel.showHelp(for:)`. LocalizationTests do not allow a `help.` key prefix in ExplorerDialogsUI; the button strings are `dialog.help` / `dialog.help.hint`.
- [wp5-r2-dialogs] Quoted spec strings and catalog values often differ in shape: example values ("3 items copied" for "%lld items copied"), fragments ("…move these %lld items…", "Moving …" / "… verschoben"), two sentences in one value or one sentence per key, and file names with extensions. OpsCatalogTests.Index handles them: exact match, then containment (fragments or three or more words), then a placeholder regex in which `%lld` needs digits. Values whose own text has fewer than four letters (a bare "%@") are excluded, because they would match anything.
- [wp5-r2-dialogs] A pseudo double-length review of Properties (append each label, button and menu title to itself, `updateTabViewSize()`, select each tab) found one real clip: the "Opens with" pop-up is capped at valueWidth − 90 and truncated app names without a tooltip. It now carries the selected app's name as tooltip.
- [wp5-r2-dialogs] The new command-panel sheets (ProgressSheet, VolumePasswordSheet, ChecklistSheet) use only ExplorerDialogsUI and ExplorerSystem types, because ExplorerDialogsUI cannot import ExplorerCommands. The App maps ExplorerCommands' CommandSheets request and answer types onto them one to one; `VolumePasswordSheetContent.Purpose` uses the same raw values (encrypt, decrypt, unlock, changePassword).
- [wp5-r2-design-browser] NSOutlineView's first `beginUpdates()` switches its header to view-based (`NSTableHeaderView _switchToViewBasedIfNeeded` → tile → itemAtRow) and asks the data source for the rows it knows; if the tree was already rebuilt, it asks for rows that no longer exist. Run an empty beginUpdates/endUpdates before rebuilding the tree (`DetailsViewController.settleOutlineBeforeRebuild`), and keep `outlineView(_:child:ofItem:)` bounds-safe with a stand-in node that has no item. A stand-in of kind `.item` with snapshotRow 0 would resolve to the first row's item; use a contentless `.placeholder`.
- [wp5-r2-design-browser] `ForeignProgressMonitor.Snapshot` has only an internal memberwise init. UI package tests can build snapshots after adding ExplorerFileSystem to the test target only (lint's layering check covers Sources). Keep the `@testable import ExplorerFileSystem` in its own support file with no `loc()` calls, because ExplorerFileSystem's internal `loc` makes `loc` ambiguous.
- [wp5-r2-design-browser] Custom item surfaces whose first responder is a container view (the Gallery and Home document views, the Details header) get AppKit's system focus ring by overriding `drawFocusRingMask` and `focusRingMaskBounds` on the container, filling the focused item's shape converted into the container, and calling `noteFocusRingMaskChanged()` whenever focus or frames change. Return `.zero` from `focusRingMaskBounds` unless `window.firstResponder === self`.
- [wp5-r2-design-browser] A GridItemView owned by another surface (Home tiles) can turn off its own dashed ring with `usesSystemFocusRing` and expose `focusRingShape`. The icon grid and Details still draw the VIEW-144 dashed ring: A11Y-G048 and VIEW-144 disagree on the ring style for collection items, and the audit flagged only the Gallery and Home.
- [wp5-r2-design-browser] `NSView.cacheDisplay` honours `alphaValue`: a faded view (alpha 0) samples as transparent, so reveal it before pixel checks.
- [wp5-r2-design-browser] A thumbnail gate that limits concurrency must reserve the slot when it resumes a waiter (admitted set plus slot count); otherwise a request that arrives between the resume and the start takes the slot. Cancellation can hit three windows (before the continuation is installed, while queued, after admission), and each needs its own marker.
- [wp5-r2-design-browser] `ItemIconView.configure` restarts the icon load on every call. A progress overlay that changes up to 10 times a second needs a fast path: when only the progress differs, update the overlay layers and keep the image.
- [wp5-r2-design-browser] Grid helpers that look items up by home-relative name (`fixture.gridView(name)`, `rowID`) do not find virtual items such as device files, tags or disks. Look the ID up in `grid.snapshot.items` by name instead.
- [wp5-r2-design-browser] BrowserFixture injects a fixed ScrollerStyleObserver source (`fixture.scrollerSource`, overlay by default), so tests no longer depend on the Mac's "Show scroll bars" setting. Switch it with `scrollerSource.style = .legacy; environment.scrollerStyle.refresh()`.
- [wp5-r2-design-browser] The searching state has two code paths: `contents.loadingState == .loading` for locations that gather results, and the search branch after loading. Both have to use the search's own progress line (`BrowserContentState.searchingText`).
- [wp5-r2-design-browser] With `MACEXPLORER_LARGE_UI_FIXTURES=1` the 100,000-item Gallery scroll test takes about 164 s in Debug at load 25, close to the former 3-minute suite limit; it now lives in its own suite, GalleryLargeCollectionTests, with a 10-minute limit. xcodebuild forwards `TEST_RUNNER_`-prefixed environment variables to the test process without the prefix, for example `TEST_RUNNER_MACEXPLORER_LARGE_UI_FIXTURES=1`.
- [wp5-r2-model] `CompactItemTable.write` called a non-mutating helper `set(&sideTable, …)` with an inout to a stored property of self. Swift then copies self for the call, so the side-table dictionary was copied on every write: O(n) per row and quadratic per batch, for tables whose items carry tags, cloud status or extras. Helpers that take inout access to self's stored properties must be static (or mutating).
- [wp5-r2-model] FolderContents used to start one `Task.detached` arrangement per streamed batch. Cancelling the wrapping task does not cancel a detached task, so a 100k folder ran about 50 full arrangements at once: CPU, malloc contention, a 2 GB footprint peak and main-actor gaps of 100–350 ms. Data-change arrangements are now coalesced: at most one runs, and the next starts when it has been applied.
- [wp5-r2-model] Freeing big identity sets on the main thread stalls it too: a VisibleDifference of 100k ItemIDs, built in the background, cost about 100 ms to deallocate on main. ContentsChange now computes its difference from the items the change named, or lazily on first read.
- [wp5-r2-model] A `Set<ItemID>` of 100,000 path strings is allocation-bound: about 65 ms with -Onone and about 35 ms with -O (standalone benchmark); through ContentsSnapshot → ItemTable → `CompactItemTable.id(at:)` it costs about 120–145 ms in Debug. Whole-folder selections (⌘A, ⇧End over everything) therefore cannot meet the 50-ms R1 budget while the selection is a Set of identities.
- [wp5-r2-model] DirectoryModel applies events of tables over 2,000 items, and later batches beyond 500, off the main actor, in order. Queued events wait, and a result whose table version changed meanwhile is computed again off the main actor (MetadataScheduler's applyDetails changes the table while a batch is built). Tests that send 2,000 or more items to a fake session must wait (`eventuallyOnMain`) for `model.table` instead of reading it right after `send`.
- [wp5-r2-model] `TabActivityController.tier(of:)` used to filter recentTabs with `app.tab(withID:)` for every tab: O(tabs² × recent tabs) per recompute, and a recompute runs for every tab insert during session restore, so twenty windows of twenty tabs took over 2 s. Compute the warm set once per pass.
- [wp5-r2-model] LiveModelFixture-style fixtures with a real FileOperationEngine need `OperationDialogBridge` as the engine's interaction (`services.dialogBridge = bridge`). Without it the engine's automatic interaction silently skips conflicts and RecordingDialogPresenter never sees resolveConflicts.
- [wp5-r2-model] Suites with `.exclusive` (time budgets) keep every `.limitedConcurrency` test waiting, and the wait counts against the waiting test's `.timeLimit`. Two new exclusive suites pushed the only 1-minute gated suite (FilePromiseTests) over its limit; gated suites need the usual 3-minute limit.
- [wp5-r2-model] Finding main-actor stalls: run a probe test that logs the gaps of a main-actor ticker (`await Task.yield()` in a loop) with timestamps next to the model's events, and run `sample <xctest pid> 14 -f out.txt` while the test runs. The main-thread call tree showed CompactItemTable.write and DirectoryModel.handle directly.
- [wp5-r2-app] macOS 27 asks the user to confirm `NSWorkspace.setDefaultApplication(at:toOpen:)` for a content type, even for a test-only exported type ("Open documents with “mxfixture” with “test.old”?", CoreServicesUIAgent). The async call never returns while the prompt waits, so the hosted test hit its 120-s limit and xcodebuild restarted the host. Launch Services write tests are opt-in (`.enabled(if:)` on an environment variable; xcodebuild passes `TEST_RUNNER_<NAME>` to the hosted app as `<NAME>`); CMD-203's run is in docs/RELEASING.md.
- [wp5-r2-app] On Macs with the auto_home automount (corporate directory services), `open()` of /home or /System/Volumes/Data/home blocks for good (`perl -e 'alarm 15; exec @ARGV' ls /home` is killed after 15 s). The navigation tree's subfolder probes list /home while hidden items are shown and the startup disk is expanded; each probe takes one of IOScheduler's four serial listing queues of the root volume, so later listings in the same process hang at random. It showed up as 120-s timeouts of whichever hosted test came next. Diagnose with `sample <pid>` (a listing.N queue stuck in `DirectoryLister.listSynchronously` → open) and a logging FolderListing wrapper.
- [wp5-r2-app] ExplorerModel's ItemTable is a CompactItemTable: `ContentsSnapshot.items`, `itemIDs` and `ItemTable.items` materialize every row (O(n)). Test polls such as `snapshot.items.count == 100_000` in eventually loops starved the main thread (the 100k test exceeded its 30-s hard limit). Use `snapshot.count`, `contains(_:)` and `row(of:)`.
- [wp5-r2-app] Closed browser windows (ExplorerWindow) stay allocated in the hosted test process after their ExplorerWindowController is released, ordinary and spare windows alike; plain NSWindows and bare ExplorerWindowControllers without content are released, and an application-defined event does not release them either (so it is not an undrained autorelease pool). Footprint-drop checks on window close cannot pass until this is found; measure the tab, the browser view and the folder model instead.
- [wp5-r2-app] An async test that keeps a WindowAssembly (or any strong reference) in a local keeps it alive for the rest of the function. To observe a release, create and drop the reference in a nested closure and keep only weak references or IDs.
- [wp5-r2-app] AppModel's spare-window API: `makeSpareWindow(at:)` loads unregistered; `adoptSpare(_:at:)` at the prepared location registers without suspending. For another location the App adopts with `at: nil` and origin `.programmatic`, then runs `tab.replaceLocation` in a Task, so the window is revealed before the first batch arrives. `discardSpare` does not call `onWindowClosed`, so the App closes the window and releases the tab's browser view itself.
- [wp5-r2-app] MENUS-G14: on German layouts `KeyBindingRegistry.layoutRedundantAlternates` drops the hidden "=" alternates of Zoom In and Size All Columns to Fit. Menu tests that expect layout-specific items must consult it.
- [wp5-r2-app] Swift Testing arguments that are static members of MainActor-isolated types must be `nonisolated static let`: the @Test macro reads them outside the actor ("main actor-isolated static property cannot be accessed from outside of the actor").
- [wp5-r2-app] Performance baselines (VIEWS-G286) are keyed by `hw.model` plus the test build configuration (`#if DEBUG`); keys drop measured details in a trailing " (…)". Baselines are compared only in the Performance test plan (or with `MACEXPLORER_PERF_BASELINES=1`): in the default parallel run, main-thread maxima (the longest block) varied 2–3× between runs and failed even a 2× limit.
- [wp5-r2-app] `screencapture` run by an agent triggers macOS's screen-recording consent prompt for the hosting app. Do not use it for diagnosis.

## Findings (wave 6 and final round, raw notes)

### Build, tooling and workspaces

- [wp6-r5-search-preview, wp6-r5-core-stores] Adding a case to a public enum of a non-resilient package breaks every exhaustive `switch` over it in other packages (compile error), and teams merge in any order. A consumer that already has `@unknown default` gets only a warning ("switch must be exhaustive"), and while every case is covered `@unknown default` produces no warning at all (checked with `swiftc -swift-version 6` across two modules). Let consumers add `@unknown default` one wave before the producer adds the case (ExplorerPreview `CloudBadgeState.init(CloudItemStatus)` did this for the planned `CloudItemStatus.waitingToUpload`).
- [wp6-r5-model, wp6-r5-app] The `isolated deinit` pitfall (see wave 4 round 3) also hits the App target and every package that imports a defaultIsolation(MainActor) package: the default isolation is not serialized into the module interface, so whole-module Release builds fail while Debug compiles. Mark every class with an isolated deinit `@MainActor` explicitly (ObserverToken, DirectoryModelLease).
- [final-app] `a || object is NSWindow` inside a nested function of a MainActor-default test target warns only in the optimized (Performance/Release) build: "sending object risks causing data races", because the `||` autoclosure captures the object. Evaluate the check into a local first. Debug builds do not show it, so a warning sweep must include a Release build-for-testing.
- [final-core-services] In the Swift 6 SDK `DispatchQueue.concurrentPerform` takes a `@Sendable` closure. Parallel map helpers need `@Sendable` transforms and an `@unchecked Sendable` wrapper around the output buffer, because each chunk writes only its own disjoint range (ItemSorter.parallelMap, UncheckedBuffer).
- [wp6-r4-app] XcodeGen/SwiftPM: test plans cannot select a build configuration, and Swift packages need `ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES` on the command line for a Release test run, because project settings do not reach package targets (`make perf` passes them).
- [wp6-r5-app] Swift Testing ignores an Xcode test plan's `selectedTests`: the xctestrun carries them as OnlyTestIdentifiers, no Swift Testing test runs, and the run "passes" with "Executed 0 tests". A plan selects Swift Testing tests by tag per test target with `"selectedTags": {"tags": [".performance"]}` (a plain array makes the plan unreadable; tag identifiers start with a dot). `-only-testing:` on the command line does work.
- [wp6-r5-app] A test plan configuration's `environmentVariableEntries` replace those of `defaultOptions` instead of merging, so every configuration must list all of the plan's variables. The Performance plan has two configurations (reference machine and other machines): pass `-only-test-configuration "Reference machine"` for a single measurement, or every test runs twice.
- [wp6-r5-model, wp6-r4-dialogs] Hosted app tests from a package workspace: `xcodegen generate`, then xcodebuild with `-derivedDataPath build/DerivedData` and `-only-testing:MacExplorerTests/AppE2E/<Suite>/<test>()` (about 6 minutes with the app build). In zsh `log` is a builtin; read the unified log with `/usr/bin/log show --predicate 'subsystem == "de.macexplorer" AND category == "…"'`. A temporary Logger category plus one hosted run located a restore race within 10 minutes.
- [wp6-r4 several teams] A workspace name reused from an earlier round can be a stale copy whose work was merged and then superseded by a later round (`diff -rq <old WS>/Packages/<Pkg> <later WS>.base/Packages/<Pkg>` is empty). Merging it would three-way merge old code over newer code and revert later work. Re-create it with `workspace.sh create`, or rsync the repository into both `<WS>` and `<WS>.base` with the script's excludes (build/, .build/, *.xcodeproj, .swiftpm/, .DS_Store), which keeps the warm DerivedData.
- [wp6-r4 several teams] When a resumed workflow re-runs a step whose gap file in the session scratchpad is gone, the exact content is still in the earlier agent's transcript (`~/.claude/projects/<project>/<session>/subagents/workflows/<runId>/agent-<id>.jsonl`, the tool result of its first read of that file); the workflow state is in `wf_<runId>.json`. Recover it instead of guessing from audit notes.
- [wp6-r5-core-stores] `scripts/dev/workspace.sh diff <other team's workspace>` rewrites that workspace's `<NAME>.files.ws` and `<NAME>.files.base` lists, which its own merge reads; it can race with that team's merge. Only diff your own workspace.
- [wp6-r5-search-preview] To compile and test a change that depends on another package's unmerged change without touching non-owned paths, copy the packages involved (here ExplorerCore, ExplorerTestSupport, ExplorerPreview) into the scratchpad, apply the producer's change there and run xcodebuild on the copy.
- [wp6-r5-chrome] Profiling a package test's main thread: run the test with a high iteration count in the background and `sample <pid> 10 -f out.txt` the xctest child of your own xcodebuild (`pgrep -P <xcodebuild pid> xctest`); `pgrep -n xctest` picks another team's run. `sample` slows a hosted process about 6×, so use it for proportions only.
- [final-model-browser-design] For a one-off measurement in Swift Testing that must not fail the test, `withKnownIssue { Issue.record("…\(value)") }` prints the value in the xcodebuild log. Remove it after the measurement.
- [final-core-services] Launch Services registers fixture apps in temporary folders, but `NSWorkspace.urlsForApplications(withBundleIdentifier:)` never returns them. Only `lsregister -dump` (about 24 MB, 2.4 s, read only) shows the record, and `lsregister -u <path>` removes it, so a guard test checks the dump for its own unique path.
- [build-scripts] zsh scripts: inside a function `$0` is the function's name (FUNCTION_ARGZERO), so a `usage() { sed -n '2,37p' "$0" … }` helper read a file called "usage" and the help printed only a sed error; use `"$ZSH_ARGZERO"` there (top-level `${0:A:h:h}` is fine). `status` is a read-only special parameter and `LINES` is the terminal's line count (assigning an array fails with "attempt to assign array value to non-array"), so neither works as a script variable.
- [build-scripts] Swift scripts: a global helper with the same base name as a stored property (`func keyID(of:)` next to `struct Envelope { var keyID }`) cannot be called from the struct's methods ("use of 'keyID' refers to instance method rather than global function"); give global helpers distinct names instead of writing `main.keyID`.
- [build-scripts] `ISO8601DateFormatter` rolls an impossible date over (`2027-02-30T23:59:59Z` parses as 2 March) instead of failing; a tool that accepts `YYYY-MM-DD` checks that formatting the parsed date gives the same text back.

### Platform and AppKit

- [2026-12-01 test-fixes] **Column widths computed in code must allow for a legacy scroller.** With System Settings ▸ Appearance ▸ *Show scroll bars* = "Automatically" and a mouse attached (the developer Mac has a USB receiver) or "Always", every NSScrollView of the test process had `scrollerStyle == .legacy`; the vertical scroller (17 pt on macOS 27, `NSScroller.scrollerWidth(for:scrollerStyle:)`) then takes its width from the clip view, and `.firstColumnOnlyAutoresizingStyle` shrinks the first column by the difference. Properties ▸ Security and ▸ Hardware sized their lists with a fixed chrome of 2 pt and 10 pt, so at 225 % the name columns ended at 168 pt (minimum 180) and 266 pt (minimum 270): `DialogTextScaleTests.propertiesGrowsWithTheTextSizeOnEveryTabAndComesBack` and `VolumeTabsTests.theHardwareListGrowsWithTheTextSizeAndComesBack` failed although no code had changed (they passed in November without the mouse). The windows were not limited by the screen (1 299 pt wide on a 3 840 pt display). Fix in the product: `ListScrollView.contentChrome` measures border + scroller with `NSScrollView.frameSize(forContentSize:…scrollerStyle:)` at the view's current style, and its `scrollerStyle` didSet refits the columns and the window when AppKit switches the style live. A command-line `swift` probe on the same Mac reported `NSScroller.preferredScrollerStyle == .overlay` while the xctest process got legacy scroll views, so do not decide the style from a script; read `scrollView.scrollerStyle`. Tests that depend on the style set it on the scroll view (`securityNamesKeepTheirMinimumBesideEitherScrollerStyle`, `theNamesKeepTheirMinimumBesideEitherScrollerStyle`). Not verified: that AppKit's own live switch goes through the overridden setter (the System Settings preference cannot be changed from a test); the tests call the setter directly.
- [wp6-r4-search-preview] The FSEvents client library resolves (realpath) a watched path only if it exists when the stream is created. A stream on `/var/folders/…/X` created while X is missing keeps the unresolved spelling and never matches the kernel's `/private/var/…` event paths, so it never sees X come back. Create streams with the realpath of the nearest existing ancestor plus the missing components (ExplorerSearch NameIndex.resolvedPath). A stream without WatchRoot on a path that does not exist yet does get an ItemRenamed event on that path when a folder is moved there (FileEventStreamTests.aStreamOnAMissingResolvedPathSeesTheFolderArrive); the name-index and live-crawl streams treat ItemRenamed/ItemRemoved on their root path as the root change (OPS-G019).
- [wp6-r4-system] `hdiutil imageinfo` attaches the image while it reads it, without mounting it, and `hdiutil info` lists it during the call. Under heavy load DiskImages can keep such an attachment, or a "UDIF read-only [write once]" attachment held by a diskimages-helper, for minutes after the tool exited. Code that treats "listed in hdiutil info" as "mounted" must check the mount points.
- [wp6-r4-system] On Darwin 27, for an image already attached without a mounted volume, `hdiutil attach` (with or without `-nobrowse -mountpoint`, and for an AES-256 image even without a password) reuses that attachment and mounts its volumes, while `diskutil image attach` attaches the image a second time on new /dev nodes. DiskImageService therefore mounts an existing attachment with hdiutil.
- [wp6-r4-system] A test that returns early from a guard after a real attach must detach first, or the image stays attached system-wide after its temporary folder is gone.
- [wp6-r4-system, wp6-r5-system] Fixture-only hdiutil steps (create, convert, makehybrid, attach -nomount) fail transiently while other test runs create or attach images: "Resource temporarily unavailable" (EAGAIN; the 205 bytes of error output are the 147-byte deprecation warning plus that line) or "Operation not permitted". ExplorerSystem runs such steps through DeviceDiskImageSupport.fixture (3 attempts, half-written output removed in between); calls to the code under test are never retried.
- [wp6-r5-app] macOS 26/27 mounts FAT32 disk images through FSKit. `cp -R` of 1,000 small files takes 45 s without xattrs and 65 s with com.apple.provenance (the xattr becomes AppleDouble files); the copy engine reached about 4 files/s with 10 tabs watching the image. Bulk copies in tests go to an APFS image (decision D-80).
- [wp6-r5-fs-ops] stat() of a folder needs search permission on its ancestors only, so the owner of a denied 0700 folder (DEV-162) can be read without elevation. `/private/var/root` (root:wheel, drwxr-x---) is a hermetic fixture of another user's folder that an admin can stat but not list. FolderOwnership skips automount map roots without I/O, so a hanging auto_home map cannot hold up the access-denied page.
- [wp6-r4-fs-ops] Progress publish/subscribe lost update (macOS 27): if a publisher's isPaused changes twice within about 5 ms (a subscriber's pause() then resume()), the proxy keeps the first value for good, although both publisher handlers run; a later fraction change does not resend it. Show the state the user requested until the proxy confirms it. Such probes do not deliver from a plain swiftc command-line tool; probe inside the xctest host with a temporary Swift Testing file.
- [final-core-services] The Privacy & Security anchor `Privacy_AppBundles` (App Management) exists on macOS 27.0.1: it appears in `/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/*.lproj/PrivacySecurity.searchTerms`.
- [wp6-r5-model] `OSLogStore(scope: .currentProcessIdentifier)` returns a process's own `.info` messages; `.private` arguments read as `<private>`. To find one post among parallel tests, log a public correlation id and filter with `composedMessage CONTAINS id`. Read the store off the main actor.
- [wp6-r4-chrome] NSSearchFieldCell/NSTextFieldCell: `isScrollable = true` forces .byClipping, and `lineBreakMode = .byTruncatingTail` turns isScrollable off (each overrides the other). NSSearchFieldCell ignores the paragraph-style lineBreakMode of `placeholderAttributedString`; only the cell's lineBreakMode truncates the placeholder. On macOS 27 the text truncates when it is wider than `searchTextRect(forBounds:).width - 4`.
- [wp6-r4-design-browser] `NSTableHeaderCell(textCell:)` defaults to .byWordWrapping with wraps = true, so a custom header cell cuts a too-wide title without an ellipsis. Set `lineBreakMode = .byTruncatingTail` in both initializers. On macOS 26/27 the view-based NSTableHeaderView gives header cells its own font again whenever it tiles; a scaled header title needs a font getter override.
- [wp6-r5-design-browser] `NSCell.copy(with:)` copies the object byte by byte, and NSTableHeaderView copies a header cell for its filler area: Swift strong references in an NSCell subclass are then not retained (EXC_BAD_ACCESS) and weak ones are copied unregistered (thousands of "Attempted to unregister unknown __weak variable" lines). Override copy(with:) to build a fresh cell and keep plain values in cells.
- [wp6-r4-design-browser] NSTextField.maximumNumberOfLines also limits its cell's cellSize(forBounds:), so the label's own cell cannot tell whether a text fits in N lines; measure with a separate NSTextFieldCell (wraps, .byWordWrapping, same font) as InfoBarView.wrappedHeight does.
- [wp6-r4-design-browser] A fixed-height push bezel whose font fills it draws the title visibly above centre. Choose the control size by one line plus 6 pt and the flexible push bezel above that (ExplorerDesign.ButtonTextFitting); 100 % stays unchanged.
- [wp6-r4-design-browser] In a vertical NSStackView, a wrapping label whose preferredMaxLayoutWidth is larger than the width it gets asks for too few lines and is cut. Clamp the text width to the available width before reading fittingSize (EmptyStateView.fittingSize(forWidth:)).
- [wp6-r4-design-browser] Bars that recreate their buttons on every update (text size, settings, item count) drop the keyboard focus of a focused button. Reuse the buttons while the number and kinds of the actions stay the same.
- [wp6-r4-dialogs] NSGridView pulls a column to its narrowest content at priority 750: values with compression resistance 250, 260 and 750 were all narrowed and lost their second line; 751 holds (FormValueField). Wrapping labels keep the height computed at preferredMaxLayoutWidth, so a narrower frame cuts text instead of wrapping it.
- [wp6-r5-dialogs] `NSView.fittingSize` honours every constraint above `fittingSizeCompression` (50), including compression resistance at defaultLow (250). A view that should shrink instead of widening a sheet (the folder picker's NSPathControl) needs compression resistance below 50. In a horizontal NSStackView with .centerY alignment, a bezeled field next to a fixed 32-pt icon was squeezed to 32 pt at 225 %; required vertical compression resistance keeps its line height.
- [wp6-r5-dialogs] On macOS 26/27 NSTabView draws its tabs with its own segmented-control subview. A font walker that recurses through subviews scales that control behind the tab view's back (truncated "Allg…" titles, lost on re-tile). Scale through `tabView.font` and `controlSize` and size the tab view to the bar's intrinsic width. NSTabView keeps only the selected tab's view in the tree, so walkers (text scaling, Increase Contrast) must also visit `tabViewItems.map(\.view)`.
- [wp6-r4-dialogs, wp6-r5-dialogs] Properties sizes its tab view with constants computed from the tabs' fitting sizes, so every content change must resize it: async loads (PropertiesContext.contentDidLoad), More dates/More Info (contentSizeDidChange), text scale (DialogTextScaler.register) and live edits (coalesced setNeedsTabViewSize). A package audit that calls updateTabViewSize() itself hides the bug, and an audit finds only what its fixture shows (an empty Hardware tab hid the clipped "Solid-State-Laufwerk (SSD)").
- [wp6-r4-dialogs] Table cells and row views created during a later layout pass resolve loc() in the process language, not in the task-local LocalizationOverride. Tests that compare widths with localized texts should set the scale on their own task (DialogTextScaler.setFactor) and compare against the cell's actual string.
- [wp6-r5-chrome] SwiftUI bordered Button on macOS 27: a `.font` on the Button is overridden by the control size's font; set it on the label's Text. The bezel height follows `.controlSize` (small 20, regular 24, large 28, extra large 36 pt), so scaled titles need a larger control size. A custom Layout that proposes `.unspecified` lets a fixed-size label overflow a narrow pane; propose the row width and use minimumScaleFactor.
- [wp6-r5-chrome] With Keyboard navigation on, the window's tab order visits the content view's own nextKeyView chain (descendants only), then leaves the content area. An NSButton in that chain is skipped when it refuses first responder, because NSButton follows the system setting, not the injected AccessibilityEnvironment.
- [final-chrome-dialogs-commands] AppKit runs its keyboard interface (⇥ → selectNextKeyView) only for the key window. In a dialog test window that is never ordered in, ⇥ events sent with `window.sendEvent` never move focus off an NSTableView, while arrows, typing into the field editor and ↩ through performKeyEquivalent work. Key-only dialog tests call `window.recalculateKeyViewLoop()` once, run ⇥ as `window.selectNextKeyView(nil)` and send every other key as a real event. With the automatic key view loop the next key view after a table is its NSScroller, and in that offscreen window NSSearchField.canBecomeKeyView was false while an NSTextField's was true.
- [final-model-browser-design] A custom NSPopUpButton subclass that overrides accessibilityLabel() ignores setAccessibilityLabel(); name such controls in the override. For label-in-name, the name is the title the control shows and the purpose goes into accessibilityHelp.
- [wp6-r5-design-browser] Overriding accessibilityRole/Label on an NSSlider or NSPopUpButton does not stop AppKit from also exposing the cell as an element below it ("AXSlider > AXSlider “”" in audits). Make the control the only element (isAccessibilityElement true, accessibilityChildren [], value/min/max overrides). NSSlider.accessibilityPerformIncrement changes the value but returns false.
- [final-model-browser-design] Any setAccessibility…() setter on a mass-created NSAccessibilityElement makes AppKit allocate per-element attribute storage. For virtual item elements override the getters (role, parent, identifier) and keep the values in Swift properties; the lazy identifier alone cut the first icon-grid accessibilityChildren() from 29.3 to 20.0 ms at 10k items in Debug. Keep the `-> String?` signature when overriding accessibilityIdentifier(): a non-optional return compiles but breaks callers that use `?.`.
- [wp6-r5-design-browser] NSOutlineView loads root items lazily (about 100 around the visible rows), but expandItem on a parent, and reloadData while it is expanded, ask for every child; row(forItem:) scans every row before the item. That is why Details keeps a flat outline (group headers are rows without children), derives nodes on demand, never calls row(forItem:) and bounds its node cache (maximumKeptNodes), because prepared-content rows keep creating nodes during in-place inserts.
- [wp6-r5-chrome] ExplorerDesign's FocusRingView.setFrameSize always marks the view for display, so re-assigning an unchanged frame redraws every breadcrumb chevron on every layout pass (about 0.4 ms each in Debug); use `NSView.setFrameIfChanged`. Swapping NSSplitViewItems per tab switch rebuilt arranged views and constraints; the body now keeps one content item and swaps a child view controller (`old.parent === self` before removing, because addChild removes it from another parent first).
- [wp6-r5-chrome] ObservationTracker updates run as main-queue blocks, while AppKit's display cycle runs in the BeforeWaiting CA flush, i.e. only when the main queue goes idle. A test that awaits a main-queue sentinel and then calls layoutIfNeeded() and displayIfNeeded() measures the work up to the next frame. In Debug `_resetDragMarginsIfNeeded` costs about 1.5 ms per frame whenever a subview was added, removed or hidden.
- [final-app] Clip audits: `NSView.visibleRect` does not exclude views cut away by a superview or clip view while the window is not displayed; since macOS 14 views do not clip to their bounds, so a label frame lower than its line still draws its text (check heights only for editable fields, where the field editor clips); `NSTextField(labelWithString:)` has maximumNumberOfLines 0 yet shows one clipped line, so treat only `> 1` or the wrapping line-break modes as wrapping (SnapshotReview missed truncated labels without tooltip because of this); and a truncated NSTableView/NSOutlineView cell with allowsExpansionToolTips counts as having a tooltip. ExplorerDialogsUITests' clippedTexts also checks tab bars, placeholders and field heights (cellSize, not defaultLineHeight).
- [wp6-r5-dialogs] Off-screen layer renders draw the selected tab of a macOS 26 NSTabView as a blank white capsule (not a real defect). A pseudo double-length review must lay the window out first so table rows exist, double the texts once per window and size the window again.
- [wp6-r5-app] The snapshot mode's startup volume is the fixture's (no BSD name), so its Properties has no Hardware tab. NSPopover balloons are separate _NSPopoverWindow windows; render them on their own. Inline rename in the snapshot needs the late row updates to settle (about 1 s) and a FileNameFieldEditor as first responder before typing.
- [1.0.1-settings] A SwiftUI `Table` inside `Form { }.formStyle(.grouped)` does not scroll: the Form's scroll view turns off scrolling in the table's ListCoreScrollView (no vertical scroller, elasticity none), so a fixed-height table shows only the rows that fit and wheel events go nowhere. `.scrollDisabled(false)` and a nested `NSHostingView` did not help. The shortcut editor uses an NSTableView in its own NSScrollView through NSViewRepresentable; a nested NSScrollView scrolls before the Form. Synthetic wheel events sent with `window.sendEvent` or to a scroll view in an off-screen test window were unreliable across a full package run, so the regression test checks the scroller, the elasticity and the document height instead.

### Model, views and commands

- [wp6-r4-model] Details always creates TabModel.inlineExpansion, which sets SelectionModel.rowSource; every selection read then built an InlineRow plus FileItem per row (End + selectedItems about 400 ms at 100k in Debug). SelectionModel uses the source only while `hasExpandedRows`, and large-folder budget tests must create the expansion the way Details does. InlineExpansion also bumped `revision` on every contents change, and Details turned each bump into a full rebuild; it now reports contents changes only while rows below the root level are shown.
- [wp6-r4-chrome] FolderContents replaces its snapshot in place on DirectoryModel `.valuesLoaded` without changing `generation`; a cache keyed only on the contents generation misses these updates, add `tab.directory?.revision`.
- [wp6-r5-design-browser, final-model-browser-design] ContentsSnapshot.replacingTable ran for every `.valuesLoaded` metadata batch on the main actor and rebuilt the row index over the whole table (55–139 ms per scroll step in a 100k Gallery in Debug, found by sampling the xctest process while a 2-ms ticker showed the gaps). Reusing the index when count and order are unchanged brought the longest block to 28 ms.
- [wp6-r5-design-browser] Reading ContentsChange.removedIDs/addedIDs is O(n) when the change hint was .unknown (more than 2,048 named items). Read the difference only after checking that the count change and updatedIDs are small, and apply a change only to rows built from change.previous. The Gallery's relayout after a corrected aspect ratio now caches ratios per timeline and lays out only the changed section (GalleryLayout.relayOut: 5–20 ms instead of about 300 ms at 100k in Debug).
- [wp6-r5-model] FolderContents observers run in registration order and TabModel registers first, so a view-state restore from the tab's own observer scrolled a view that did not have the anchor row yet; restores now run in the settled-observer phase (addSettledObserver). A streaming large folder's DirectoryModel can be `.loaded` while FolderContents still shows an older snapshot; use `FolderContents.showsLatestItems` before treating an order as final.
- [wp6-r4-model] Watcher events sent with FakeDirectoryWatcher.sendChanges before the folder's content subscription exists are lost; wait for `contentSubscriptionCount(for:) >= 1` first and give eventuallyOnMain 30 s as a hang guard.
- [wp6-r4-model, wp6-r5-fs-ops] A service package can carry T2 values in FileItem.extra under its own underscore-prefixed PropertyKeys, which no column, sort or AQS keyword addresses (`_partialDownloadBytesSoFar`, `_partialDownloadTotalBytes`, `_partialDownloadSource`); write `.none` when the detail was loaded but is missing. The `.partialDownload` detail loads only while the Status column is among MetadataScheduler.setColumns. Use `ItemFlags.partialDownload` by symbol (it is `1 << 18`, not the `1 << 14` a request quoted).
- [wp6-r5-fs-ops] CloudStatusReader is a pure mapping over CloudStatusReader.Values (ubiquity resource values plus pin and dataless facts), so the cloudStatus detail is testable without iCloud or a File Provider domain.
- [wp6-r5-core-stores] AddressResolver colon fallback (NAV-G004): a display-form path is resolved by joining the missing components below the deepest existing ancestor with ':', longest join first and recursively, then one ancestor up at a time, so a sibling 'Q1' does not hide 'Q1:Q2 Folder' (limits colonFallbackComponentLimit 8, colonFallbackProbeLimit 64).
- [final-chrome-dialogs-commands] Erase Disc's "only burner" fallback must not apply when that burner reports a medium with a different BSD name: the disc to erase is then in a read-only drive, and the fallback would erase the burner's disc.
- [wp6-r5-commands] A real interrupted copy outside EngineHarness: run `TransferJob(mode: .copy, …).run(in: RecordingOperationContext(cancelsAfterItems: 2))`; the journal records the job as cancelled and the partial-copy xattr stays on the top-level folder, so Resume Copy can be tested end to end. ItemFactsProvider caches partial-copy answers for 5 s of app.scheduler time, which never advances under the fake scheduler, so invalidation is deterministic to prove; BrowserViewController.invalidateAppearance(of:) redraws with the labels already stored in BrowserContext, so dropping that cache alone does not remove a badge.
- [wp6-r5-commands] To check an alert text in German end to end, perform the command inside `LocalizationOverride.$language.withValue("de") { … }` and compare the recorded AlertRequest.message with the literal German text, using a folder with a non-standard name. ViewSettingsResolver.Records `==` compares content only, so a test can compare `app.stores.viewSettings.records` before an action and after one Undo.
- [wp6-r5-commands, wp6-r5-model] Evolving shared API without breaking other packages: give a protocol requirement new parameters through a new requirement whose extension default forwards to the old one (such defaults pass silently, so the App gets no compile-time reminder), and add a new enum case plus a static factory instead of an associated value on an existing case, which would break other packages' tuple patterns.
- [wp6-r5-model] Re-sort cost profile for 100,000 FileItems (Release, best of 3, before the final-round sorter work): materialize 19 ms, NaturalCompare name keys 47 ms, sort by name 51 ms, by Date modified or Size 82 ms, by Type 64 ms, grouped by Date modified 166 ms; Debug 0.35–0.56 s per sort. Under load 6–10 on this 6P+12E Mac the in-test numbers were 2–3 times higher, so off-main arrangement budgets need a quiet machine.
- [final-core-services] Foundation's `String.folding(options:locale:)` was most of a NaturalCompare key's cost: about 0.4 µs per name, 44 ms for 100k names, serially or on all cores alike, so it does not scale across threads. For ASCII strings the byte table already folds case, so keys skip folding except in Turkish, Azerbaijani and Lithuanian locales. 100k keys now take 1.5 ms in parallel and 17 ms serially (Release).
- [final-core-services] PropertyValue.comparePaths built natural-order keys for every path component on every comparison: sorting 100k search results with repeated names by path took 1.8 s in Release. Precomputing component keys once per tied item brings it under 0.1 s (Debug is still 1.1–2.2 s, see Known limitations).
- [cleanup-dead-code] A clipped `NSScrollView` does not clip hit testing done by hand: `TabStripView.tabView(at:)` converted the point into the scrolled container and matched tabs scrolled out of view, whose frames lie under the ◀ ▶ and `+` buttons, so the `+` button of an overflowing strip was no free strip space (and a middle-click release there could hit a hidden tab). Check the scroll view's frame first.
- [cleanup-dead-code] The breadcrumb's `SubfolderMenuLoader` cache had no caller of `invalidate()`, so a chevron menu opened once kept listing the old subfolders for the life of the window. It is now dropped on navigation and whenever the address bar sees the current folder's contents change. Before deleting an "unused" invalidation or cancellation helper, check whether the state it resets is reset anywhere else.
- [cleanup-dead-code] "Only used at its definition" is not the same as "not needed": several unused strings and types are the pieces of specified behaviour that was never connected (the DEV-154 Time Machine explanation, the DEV-085 archive password prompt with `ArchivePasswordStore.offer`, the DEV-079 refusal message). Check the spec ID in the doc comment before removing.

### Testing

- [wp6-r4-design-browser] `NSWindow(contentRect:…)` in a test needs `isReleasedWhenClosed = false` before close(); otherwise the next main-actor job's autorelease-pool pop over-releases it, xctest crashes with SIGSEGV in objc_release, and xcodebuild reports every test of the selected suites as failed without a message.
- [wp6-r4-app] The hosted-test "window leak" (VIEWS-G220) is not a leak: XCTest's synchronous waiter runs the main run loop without a pool per turn, and -[NSApplication windows] autoreleases every window into that outer pool, so any window that lived through one turn stays alive until the test ends. Measure footprint drops in a child process (`--snapshot-measure-spare`). There, a spare window costs about 8.9 MB steady state with 93 % returned; resolving all ~400 catalog symbols costs about 20 MB that is never returned, so the prewarmer warms only the new-window symbols.
- [wp6-r4-app, wp6-r5-app] Hosted key presses: while another app is frontmost, NSApp.sendEvent does not reach menu key equivalents; synthesized '\u{7F}' does not match '\u{8}' equivalents, and localized equivalents (⌘[ on a German layout) match only CGEvent-based events (AppTestFixture.sendKey mirrors AppKit's order). NSApp.currentEvent is whatever the run loop dispatched last, often an earlier test's click, so controls that refuse focus during pointer events reject keyboard focus; post an applicationDefined event first (KeyboardOnlyE2ETests.clearCurrentPointerEvent).
- [wp6-r4-app] Snapshot child processes of parallel test runs shared one fixture folder and deleted each other's fixtures; it is now per process ID and removed at exit.
- [wp6-r5-app] Swift Testing applies the shortest time limit of a test and all enclosing suites: AppE2E's suite-level 2 minutes capped every hosted case, so AppE2E sets no limit and every nested suite carries its own. An `.exclusive` gate trait must not be combined with a suite-level `.limitedConcurrency` (the test holds a normal slot while waiting for all slots and deadlocks); put budget tests in their own `@Suite(.exclusive, …)`.
- [wp6-r5-chrome] `#expect(size == (NSFont.smallSystemFontSize * step).rounded())` with `step: Double` failed while both sides printed the same value (implicit CGFloat/Double conversion through the macro); compute the expected value as CGFloat or compare with a tolerance. Breadcrumb segment views are reused in place across navigations, so a kept view shows the new segment at the same index.
- [wp6-r5-search-preview, wp6-r5-fs-ops] Timing tests stay load-sensitive under full parallelism (CrawlerPerformanceTests first batch 1.9–3.9 s against 0.8 s, cancellation 0.75–1.66 s against 0.5 s at load 4–22; DirectoryListerPerformanceTests over its 3-minute limit at load ~23, mostly creating the 100k fixture). They pass alone; re-run such a test alone once before treating it as a regression, and prefer structural proofs or wall-clock best-of-N measurements for new budgets.
- [release-verifier] Export a long test run's results before the next xcodebuild: starting `make build` pruned the 51-minute `make test` result bundle from build/DerivedData/Logs/Test, and a single-suite re-run through scripts/test.sh overwrites build/test.log. `xcrun xcresulttool get test-results tests --path <bundle> > build/test-results-<date>.json` right after the run keeps the per-test results; scripts/dev/tick-checklist.py reads that JSON as well as a bundle.
- [release-verifier] Swift Testing suite nodes in a result bundle carry the display name (`@Suite("AQS evaluator")`) and no identifier; map CHECK.md suite names through each test case's `nodeIdentifier` (`AppE2E/RenameDeleteE2ETests/f2RenamesTheFocusedItem()`) instead.
- [release-verifier] AppTests RenameDeleteE2ETests.f2RenamesTheFocusedItem waits 5 s for the inline editor; in the full parallel run (hosted suite 36 min) it timed out once and passed when its suite ran alone.
- [release-cleanup] Audit evidence often cites test *files* or extensions (OpeningTests, PropertiesOtherTabsTests, DragAndDropTests, CustomIconJobTests) instead of the Swift Testing suite types they declare (OpenIntentResolverTests, VolumePropertiesTests, DropPolicyTests, an extension of PropertyWriterTests); resolve a cited test function to its enclosing struct before writing it into a CHECK.md "Verified by" line. Hosted rename tests: an F2 sent before the layout realizes the row only waits 40 × 50 ms (BrowserViewController pending-rename retries), so they wait for `visibleItemIDs` first and use `MachineLoad.patient` deadlines (AppTests/Support/E2ESupport.swift).
- [cleanup-dead-code] Running four to seven package test schemes at once (separate DerivedData, 18 cores) turned load-sensitive tests red (ItemSorter/ItemGrouper budgets, `aPassphrasePromptStopsBsdtarAtOnce`, ForeignProgressMonitor, SessionStore and SettingsStore coalescing, hover and info tips) and once stalled ExplorerDialogsUI's main actor until 20 suites hit their 120-s limits; every one of them passed when its package ran alone. Run the UI packages one at a time.
- [cleanup-dead-code] A settings row added to Appendix B also needs the ExplorerCore catalog descriptor, its `SettingKey`, a typed accessor and the two lists in `AppSettingsAccessorTable.swift`; `SettingsCatalogTests` (row count, order, feature IDs) and `AppSettingsAccessorTests` fail otherwise. A UI-side constant key that reads unknown values "verbatim" hides the gap at run time.
- [ui] The row hover (`Theme.hoverFill`, `quaternaryLabelColor` at 50 %, about 5 % black) is too
  faint for bar buttons: on the command bar it read as "no hover at all", and borderless
  `.momentaryChange` buttons show no pressed state of their own. `AccessibleButton` draws
  `Theme.buttonHoverFill` (8 % / 11 %) and, while `isHighlighted` (mouse down, ▾ menu open),
  `Theme.buttonPressedFill` (15 % / 19 %). `NSButton.draw(_:)` still runs for borderless buttons on
  macOS 26 (probed), so the custom fill reaches the screen.
- [devices] AutoPlay choosers must follow their drive: the coordinator ran one `chooseInApp` per
  mount event without waiting for the previous one, and nothing closed a chooser when the drive
  was unmounted, so every drive of a session left an alert to click away. Cancelling the task
  that awaits `DialogPresenting.showAlert` closes the alert (`DialogSession` dismisses on task
  cancellation, answering the cancel button), which is how a removed drive's chooser goes away.
- [dragdrop] macOS 27 implements `draggingEnded:` on no AppKit view class (probed: NSView,
  NSTableView and NSOutlineView all answer `instancesRespond(to:)` = false; `draggingExited:`,
  `concludeDragOperation:` and the drag-source methods of NSOutlineView exist). An override that
  calls `super.draggingEnded(_:)` unconditionally raises "unrecognized selector" when a drag that
  visited the view ends: from a dispatch block the app aborts, and when HIServices swallows it
  ("SOME_OTHER_THREAD_SWALLOWED_AT_LEAST_ONE_EXCEPTION" in a crash report) the drag system is left
  half-finished and no further drag starts. Guard the super call with
  `NSOutlineView.instancesRespond(to:)` (DetailsOutlineView already did; NavigationOutlineView did
  not).
- [archives] The Compression framework's `OutputFilter` hands its callback `Data` that points into
  the filter's reusable output buffer (probed on macOS 27: chunks kept past the callback read the
  bytes of later buffer fills). Appending to a `Data` inside the callback is safe; handing the
  chunk on (`AsyncThrowingStream.yield`, a queue) is not. The entry stream of `ArchiveReader` did
  exactly that, so ⌘C/⌘V out of a ZIP wrote files of the right size with wrong bytes whenever the
  extraction lagged behind the decoder (large deflated images). Copy first:
  `Data.detachedCopy`.
- [rename] A table row inserted with an animation sits in a temporary `NSTableRowsClipView` until
  the animation stops; AppKit then moves it back with `removeFromSuperview`, which ends any field
  editor inside it (`endEditingFor:` → `controlTextDidEndEditing` → commit). An inline editor
  opened on a new row during the animation (New Folder in a non-empty folder) closed at once.
  `DetailsViewController.renameHost(for:)` returns no host while the cell's row view is not a
  direct subview of the outline; the browser's pending-rename retries open it afterwards.
- [2026-12-01 gallery-scrollers] **A layout that observes its clip view's frame must not decide
  from the clip view's width what changes that width.** The Gallery laid out on
  `NSView.frameDidChangeNotification` of its clip view, decided the scrubber from a layout at
  `clip.bounds.width`, and then set `hasVerticalScroller = !showsScrubber` and the grid's size.
  With legacy scrollers (the test process gets them on a Mac with a mouse attached, see the
  [2026-12-01 test-fixes] entry) both calls tile the scroll view synchronously (`-[NSScrollView
  _update]` → `tile`, and `setFrameSize` → `-[NSClipView _reflectDocumentViewFrameChange]` →
  `tile` for an autohiding scroller); the clip view's width changes by the scroller width, the
  notification is delivered synchronously (`queue: .main` on the main thread), and the nested
  `layoutPage` flipped the decision back. It was real recursion, not a large stack frame: the
  crash reports' `recursionInfoArray` shows depth 1 141 of the cycle, about 26 000 frames, and
  `___chkstk_darwin` in `GalleryLayout.layOut` only marks the frame that touched the guard page
  (the report prints 181 frames because it elides the repeats). `_tileWithoutRecursing` does not
  help, because every level is a new call from app code. Justified rows make it likelier: a
  narrower width lowers every full row, so the content can fit beside a legacy scroller and
  overflow without it, which also makes AppKit's own autohiding flip. The trigger was
  `KeyboardFocusSurfacesTests.galleryTilesPostFocusChangesAndMatchTheirDrawnFrames` (12 pictures,
  attach at the controller's initial 800-pt width); without the crash the same re-entrancy left
  the grid 17 pt narrower than the clip view or showed the scrubber for content that fit. Fix:
  `GalleryViewController.GridChrome` (`.scrubber`, `.scroller`, `.none`) is decided from widths
  measured with `NSScrollView.contentSize(forFrameSize:…verticalScrollerClass:…scrollerStyle:)`
  (with and without a scroller), applied before the geometry, and a legacy scroller does not
  autohide beside `.scroller` (its width is already taken); a nested request only asks for one
  more pass (at most `maximumLayoutPasses`, counted in `layoutPassLimitHits`). Content heights
  per chrome are cached per width, row height and item count, so a height-only resize decides
  again without a layout. Regression test:
  `GalleryViewControllerTests.theScrubberAndScrollerSettleAtEveryWindowSize` (both styles, 3
  widths × 167 heights, forced layouts); it crashed the test process with the old code.
- [2026-12-01 gallery-scrollers] `BrowserScrollView.applyScrollerInsets` ran only when Details
  applied its settings, so the bottom inset for the overlay horizontal scroller was decided once,
  at the style the scroll view was created with. A scroll view created legacy (mouse attached) and
  switched to overlay kept inset 0, and the overlay scroller covered the last row
  (`LastItemVisibleTests` overlay case: row maxY 2 880, usable maxY 2 863, 17 pt short). The code
  was wrong, not the test: macOS 27.2 was not the cause, the test only ran into the switch since
  this Mac's scroll views start legacy. `BrowserScrollView.scrollerStyle` now re-applies the
  insets in `didSet`, and the test sets the other style first so either argument is reached by a
  live switch on any Mac. Still not verified: that AppKit's own live switch goes through the
  overridden setter (same open point as `ListScrollView`).

- [volumes] The capacity bars, This Mac tiles, the status bar, the details pane and Properties
  all read `VolumeRecord.capacity` from `AppModel.volumes`, which the volume service fills from
  the mount table only when it lists (launch, mount, unmount). `VolumeCapacityCache` refreshed
  on its own, but nothing registered visible volumes (so its 60 s timer never ran) and nothing
  copied its values back into the records: after deleting a lot in another app the drives kept
  the launch values until a relaunch. Now `VolumeCapacities.store` hands every changed value to
  `AppModel.applyCapacity`, new listings are overlaid with the cache (purgeable carried
  forward), every mounted volume is "visible" while a browser window is
  (`AppModel.updateVisibleVolumes` from `TabActivityController.recompute`), activation refreshes,
  and Properties read the capacity when they open. Any new capacity consumer should read the
  record (or `VolumeCapacities.capacity(of:)`), never cache its own copy.

- [volumes] `volumeIsEjectable` / `kDADiskDescriptionMediaEjectableKey` and `volumeIsRemovable` are
  both false for many USB SSD enclosures ("Removable Media: Fixed"), yet Finder ejects them. A
  rule built only on those flags left such drives without ⏏ and without their top-level
  navigation-pane node (DEV-009). `VolumeRecordBuilder.isExternalDevice(kind)` (external disk,
  USB drive, memory card, disk image, optical) now makes them ejectable too.

- [drag] `NSView.beginDraggingSession(with:event:source:)` enumerates the dragging items
  concurrently (`dispatch_apply` on root queues) and calls `convert(_:to:)` there, which reads
  `isFlipped` of every view up to the window. A main-actor `override var isFlipped` traps on
  such a worker thread in the Swift 6 isolation check (`_checkExpectedExecutor` →
  `dispatch_assert_queue`): the app crashed when a Details drag started (2026-12-10, via
  `BrowserContainerView`). When AppKit takes the concurrent path is not documented (not
  verified; the earlier drags worked). Every `isFlipped` override is `nonisolated` now (they return
  constants), `make lint` rule FLIPPED enforces it, and
  `DragGeometryThreadingTests` reads the property through the Objective-C getter on background
  threads along a real row-to-window chain. Other getters AppKit may read off the main thread
  during geometry work need the same treatment if they are ever overridden.

## Findings (1.0.2)

- macOS 27 hides menu item images by default (`NSMenuItem.preferredImageVisibility` `.automatic`):
  symbols, bitmaps and app icons alike, also in an app built for macOS 26 that runs on 27. Our
  context menus and command bar menus showed no icons at all. `NSMenuItem.setVisibleImage(_:)`
  (ExplorerDesign) sets the image together with `.visible`; use it for every menu image that
  should show (context menus, command bar menus, and images that carry content: tag colours,
  locations, apps, symbol choosers). The menu bar keeps the system's choice (plain `image =`).
  `ContextMenuBuilderTests.symbolsStayVisibleOnMacOS27` guards the context menus.
  The release runner builds with the macOS 26 SDK, which lacks the property (`#available` does
  not help at compile time), so the helper sets it through key-value coding after a
  `responds(to:)` check.
- Since macOS 26.6.2, LaunchServices refuses every folder handler except Finder: CoreServicesUIAgent
  logs "changing default handler: bindable public.folder failed validation",
  `setDefaultApplication(at:toOpen: .folder)` fails with Cocoa error 256 ("can't be read") and
  the `LSSetDefaultRoleHandlerForContentType` fallback returns -50. It is not quarantine and not a
  stale registration; ForkLift reports the same and found no workaround. `makeDefault()` therefore
  still sets `NSFileViewer` (reveal requests keep working) and throws `protectedBySystem`; the
  settings row and the menu command say that reveal requests come to MacExplorer while folders
  stay with Finder (`DefaultFileViewerStatus.handlesRevealRequestsOnly`).
- macOS 27: `+[NSFileHandle initialize]` (Foundation) calls `setrlimit(RLIMIT_NOFILE)` and adds
  2304 to the soft limit (300 became 2604, 12544 became 14848). AppKit reaches it after launch
  through `NSPersistentUIPreservedStateDirectory`, so the value OPS-G018 set at launch was
  overwritten, and `DescriptorLimitE2ETests` failed locally. Found by interposing `setrlimit`
  with `DYLD_INSERT_LIBRARIES` on the Debug build (not through `timeout`, which drops the
  variable). `configureDescriptorLimit` now touches `FileHandle.standardError` before it reads
  or sets the limit; the launch test accepts a limit at or above the specified one.
- `NSFilePromiseProviderDelegate`: the SDK marks `fileNameForType` and
  `operationQueue(for:)` `NS_SWIFT_UI_ACTOR`, and Swift 6 makes the witnesses main-actor even in a
  `nonisolated` class. Foundation calls them on `com.apple.FileCoordination` when the receiver
  asks through file coordination (Bambu Studio and other 3D slicers; Finder doesn't), so the
  `@objc` thunk's isolation check trapped: dragging an STL or 3MF file out of a ZIP archive crashed
  1.0.2. Every promise delegate declares its witnesses `nonisolated`;
  `FilePromiseDelegateThreadingTests` calls them through Objective-C on a background queue.

## Findings (updater, 1.0.4)

- The own updater (MAC-G070) verifies a download against the running copy's designated
  requirement (`SecCodeCopySelf` → `SecCodeCopyDesignatedRequirement` →
  `SecStaticCodeCheckValidity` of the staged app), not against a fixed certificate in the source.
  A copy signed ad hoc has no certificate (`kSecCodeInfoCertificates` empty) and would accept any
  ad-hoc app, so such builds report `supportsUpdates == false` and never check.
- Files that URLSession downloads carry no quarantine attribute, and `hdiutil attach` plus `ditto`
  keep it that way, so an app updated from the disk image starts without the Gatekeeper prompt of
  the first manual install. Homebrew quarantines casks itself.
- Replacing the running bundle: stage the verified copy next to the target on the same volume
  (`.MacExplorer-update-<UUID>`), quit, and let a detached `/bin/sh` swap it with two renames after
  `kill -0 <pid>` fails. The script is a static string with positional arguments, so no path is
  ever interpolated into shell code; `ProcessRunner.minimalEnvironment` plus Homebrew's `bin`
  folder in `PATH` is enough for `brew`.
- GitHub's release body contains the installation notes after `---`; the offer cuts the notes
  there and strips Markdown, because `NSAlert` shows plain text.
- The update scheduler waits for a browser window before it asks or offers anything, so a launch
  at login shows no app-modal alert; `app.set` mirrors settings asynchronously, so the check waits
  (`settle`) for `ui.updates.lastCheck` before the next scheduler tick reads it.

## Findings (filling columns)

- Details columns have two widths (VIEW-025): their own one (stored per folder) and the displayed
  one, which adds their share of the empty space. Never write `NSTableColumn.width` or store it
  directly; `setOwnColumnWidths` stores and `applyColumnWidths` displays. Otherwise a filled width
  becomes the column's own width and it no longer shrinks with the window.
- `NSTableColumn` clamps `width` to `maxWidth`. A filled column may be wider than the 2,000 pt the
  user can choose, so `maxWidth` rises with it.
- `NSTableView` in the `.fullWidth` style draws a 6 pt margin before the first and after the last
  column that no `NSTableColumn.width` contains (`rect(ofColumn:)` shows it). Columns whose widths
  add up to the clip view's width are 12 pt too wide; measure `rect(ofColumn:).maxX` instead.
- The fill follows `NSView.frameDidChangeNotification` of the clip view, not the window: panes, a
  sidebar and a legacy scroller that appears change the width too. A switch of the scroller style
  without a visible scroller changes no frame, so `BrowserScrollView.onScrollerStyleChange` covers it.

## Findings (Spotlight reading, tags, default pins)

- Every `NSMetadataItem.value(forAttribute:)` is a round trip to the metadata server. Reading 21
  attributes one by one took 7 s for the 1,700 items of a Downloads folder, 11 s with parallel
  queries; `values(forAttributes:)` takes 0.4 s. `valueListAttributes` as a prefetch is slower (2.4 s).
- Search as you type starts a query per prefix (`*`, `*.`, `*.3`), and those match everything. A
  query that keeps reading after it was cancelled delays the next ones, and a read that reports
  nothing until its end looks like a stall to `SpotlightGatheringBound`. `MetadataQuerySession`
  therefore checks a cancellation flag at every item and yields slices of 256 results.
- When the process may not read a folder (Files & Folders privacy), Spotlight ignores
  `searchScopes` without an error and answers for the whole Mac. `SpotlightBackend` fails when the
  first results all lie outside the folder, and the engine crawls it instead, which also reports the
  refusal. A single result from outside is a stale path of the index (seen once in Downloads for
  `*`), so it is dropped and is no reason to crawl.
- Never make a folder search wait for a Spotlight timeout. The engine crawls beside a query that has
  not reported anything after `companionCrawlDelay` (300 ms). A crawl answers queries of names and
  file-system attributes completely (`SearchQuery.isAnsweredByListing`), so the search finishes with
  it; content terms still wait for Spotlight, whose silence ends after `folderStallTimeout`.
- `xctest` started by xcodebuild has no access to `~/Downloads`; started from a terminal with
  `xcrun xctest -XCTest <Test> <bundle>` it inherits the terminal's access. Never leave such a probe
  in a suite: without access its query walks the index of the whole Mac.
- Spotlight knows tag names without colours. `SearchResultsSession.tagColor` fills them in from the
  tag registry. Menu circles get theirs through `CommandState.tagColor`; a command source that
  drops the field draws gray circles.
- The production listing (`getattrlistbulk`) reports no tags; every view has to request `.tags`
  through `MetadataScheduler.setColumns` when it shows tag dots. Fakes that put tags on the listed
  items hide a missing request: use `FakeFileSystem.setDetails` in tests.
- A changed default of a seeded store never reaches existing profiles. `quick-access.json` carries
  `defaultsRevision`: older lists get new default pins once, so an unpinned folder stays unpinned.
- Tests that post mouse events for a real tracking loop (`NSTableHeaderView.mouseDown`) share one
  event queue with every other test of the process. A stray `leftMouseUp` ends the tracking at
  once; drain the mouse events before posting.
- `WindowModel.activeTab` is the focused side of a split tab, `activeStripTab` the tab in the strip,
  and `activeTabID` the identity of the strip tab. Code that looks up tabs by identity (view cache,
  announcements, dispatcher) must search `allTabs`, not `tabs`, or the second side is missing.
- Replacing every tab of a window (`replaceTabs`) must assign the new list before it closes the old
  tabs: `closeTab` on the last tab closes the window.
- A view that a workspace saved is applied when the folder's own view is resolved
  (`TabModel.requestedView`), not right after the tab was created: the resolution would overwrite it.
- Default shortcuts never use ⌃⌥ with letters or digits (VoiceOver keys); ⌥⇧⌘ with digits was free in
  both presets.
- `NSTextField.intrinsicContentSize` is 2 to 3 pt too narrow for modifier glyphs (`⌥⇧⌘1`); size such
  labels with `fittingTextWidth`. The snapshot report lists them under `clippedTexts`.
- Sizes from `getattrlistbulk`: `ATTR_FILE_ALLOCSIZE` counts every hard link, so an analysis must
  remember file identities with a link count above 1. Clones report their full allocated size; only
  `ATTR_CMNEXT_PRIVATESIZE` tells what a removal frees.
- `ItemSorter` keeps folders and files apart even when "folders on top" is off (folders last when
  descending). Size columns that measure folders (`storageSize`, `storageShare`) compare both kinds
  together; other keys must not. Missing values sort as the largest, which would put folders that are
  not measured yet on top, so these columns rank them as the smallest.
- Results that only live in memory need a location that can open without them: a restored
  `Location.storage` page shows its start button and must never begin to scan by itself.
- `NSAccessibilityElement` subclasses in a `defaultIsolation(MainActor)` package must be `nonisolated`
  and `@unchecked Sendable`, with `MainActor.assumeIsolated` in the overrides.
- A snapshot of the Details list in a dark, 760 pt wide window is the quickest check of a page with an
  accessory view: the chart moves above the list there (`--snapshot-state disk-space`).

## Findings (3D models)

- macOS 27.2 cannot read 3MF anywhere: `QLThumbnailGenerator` fails with error 102, Model I/O and
  RealityKit have no importer. Quick Look's STL thumbnail is a flat grey front view, so a cube is a
  grey square; Quick Look's preview generator is no alternative in the pane. `qlmanage -t` hangs in
  a sandboxed shell, use `QLThumbnailGenerator` from a small program for probes.
- The type of `.3mf` depends on the installed slicer (`com.bambulab.3mf`, plain `public.data`) or is
  dynamic, and never conforms to `public.3d-content`. Decide by the file name extension.
- Many binary STL files start with "solid" like ASCII files. Only the size tells: 84 + 50 × the
  triangle count at offset 80.
- Bambu Studio and OrcaSlicer store each object in its own model part (`p:path`, Production
  Extension) and mark modifiers and negative volumes as `type="other"`; a `.gcode.3mf` has an empty
  model and only pictures.
- Sizes and offsets of a ZIP64 archive are untrusted 64-bit values: `offset + size` traps on
  overflow. `EmbeddedZip` compares with subtraction and checks the inflated size per output chunk,
  because one input step can inflate to a thousand times its size.
- `realityViewCameraControls(.orbit)` can neither pan nor be driven from the keyboard, and a reset
  needs a new view. The model preview moves its own `PerspectiveCamera` instead; the lights are
  children of the camera, so the visible side is always lit, and an own image-based light keeps
  undersides from turning black.
- An `NSHostingView` with a `RealityView` reports a small intrinsic height, so the bar above it in a
  stack view grew to fill the pane. `sizingOptions = []` leaves the size to the container.
- A `RealityView` with an async `make` closure shows a spinner in its corner; pass a clear
  `placeholder`.
- Snapshots (`WindowSnapshot`, `cacheDisplay`) leave a `RealityView` blank. To look at a scene, render
  its root entity with `RealityRenderer` into a texture.

## Findings (comparing)

- `NSMenuItem` does not retain its target, and a subclass of it cannot be main-actor isolated. A small
  target object that is also the item's `representedObject` keeps closures alive (`ComparisonMenuAction`).
- Filled symbols such as `checkmark.circle.fill` drawn with one colour in a layer render as solid dots;
  use the outlined variants where a view draws symbols itself.
- A column measured with one sample size ("888.8 MB") cuts off others: "888 bytes" is wider in English
  and German. Measure every unit that can appear.
- A new `Location` case has to be added to every exhaustive switch over locations in Model, Search,
  ChromeUI and BrowserUI; the default layout of a location is chosen in `IconGridViewController`.
- `CALayer.render(in:)` leaves the table of a sheet empty; render sheets through AppKit
  (`drawsThroughAppKit`).
- Chords with arrow keys and no `⌃` are text-editing keys (Appendix A §1.3 rule 9): bind them with
  `scope: .browser`, or the menu takes them away from text fields. `KeyBindingRulesTests` checks it.
- An `ObservationTracker` only follows what its closure reads through observable properties. A view
  that stores the shown model in a plain property needs one tracker that first reads the current
  model from the tab and then updates; a second tracker keeps watching the old model.

## Findings (documentation screenshots)

- `NSWindow.center()` always centers on the main display. With a 1x monitor as the main display every
  snapshot came out at half the resolution; `--snapshot-scale 2` places the window on a Retina
  display itself and does not call `center()`.
- A `WKWebView` draws in another process, so `CALayer.render(in:)` can leave it empty.
  `WindowSnapshot.webPictures(in:)` waits for the page and asks WebKit (`takeSnapshot`). On a busy
  Mac the web process needs more than ten seconds.
- A fixed delay is not enough for thumbnails under load either: the snapshot waits until
  `ThumbnailService.pendingJobCount` is 0.
- Large sample files need no written data: `fcntl(F_PREALLOCATE)` plus `ftruncate` allocates the
  blocks, so the disk space analysis counts them (`SnapshotFixture.addLargeFiles`).
- Home shows the parent folder of each pin. For the fixture's home folder that is the temporary
  folder of the Mac that renders, so the Home pictures leave this pin out.
- A view that takes over new models must re-read them through its `ObservationTracker`
  (`updateNow()`). A plain `update()` call shows the right values once but keeps observing the old
  models: the sides of a second split tab stayed at "0 items" until a click.

## Findings (command finder)

- A key-capable child panel passes chords it does not handle on to the menu bar, and the commands then
  act on the browser window behind it: `⌘⌫` in a text field of the panel would move the selection to the
  Trash. `CommandFinderPanelController` keeps every chord with `⌘` or `⌃` and lets a short list pass.
- `NSPanel.hidesOnDeactivate` hides the panel in snapshots and hosted tests, where the app is not
  active. Close it in `windowDidResignKey` instead.
- Capture the `CommandContext` before the panel becomes key. Afterwards the first responder is the
  field of the panel, and every command that needs the file list is unavailable.
- `LocalizationOverride` is task-local: a detached task that prepares texts in both languages has to
  set the language itself.

## Findings (rules)

- FSEvents tell that something changed, not that a file is complete. A rule needs two looks with the
  same size and date (`RuleSettling`); files whose dates are older than a minute count at once.
- "New since the rule was turned on" cannot rely on the creation or modification date: a moved or
  unpacked file keeps its old ones. `dateAdded` is right, but FAT and many servers do not record it, so
  a `RuleBaseline` of the folder decides there.
- Record an item as handled *before* the first step. Recording it afterwards runs the rule again after
  a crash and lets two rules that move an item back and forth never see each other's work.
- A plural variation in a String Catalog must contain its number. "Also apply to the 5 existing items"
  and "Also apply to existing items" are therefore two keys.
- The right side of `&&` and `||` is an autoclosure and cannot contain `await`; split the expression.
- Key equivalents inside a SwiftUI `Menu` or `contextMenu` exist only once the menu was opened. The
  Automatic Rules window handles them in `performKeyEquivalent`; the menu items only show them.
- `WindowSnapshot` draws a view that contains a material view by view, so text and lines a hosting view
  draws itself are missing next to a SwiftUI `ScrollView` (its soft edge is a material). The note at the
  bottom of the Automatic Rules window is therefore only in the snapshot of the activity list. A glass
  sidebar renders black text in dark snapshots; with Reduce Transparency, which snapshots turn on, the
  window uses a plain split item.
- `AppTests` compile the sources of `ExplorerModelTestSupport` and `ExplorerDialogsUITestSupport` into
  their own bundle. Importing one of these modules there builds only when another target happened to
  build it before; leave the import out.
- `#expect(items.allSatisfy(\.isOn))` does not compile (the key path becomes a throwing closure in the
  macro); write `{ $0.isOn }`. Mutating calls cannot stand inside `#expect` either.

## Findings (cloud files on demand)

- "Not reported" is not "uploaded". The resource keys of a cloud item are missing when its provider does
  not run or does not support them. Freeing treats every missing value as an obstacle
  (`CloudSpaceObstacle.unknownStatus`).
- `evictUbiquitousItem(at:)` answers with NSFileProviderError codes: −2007 changes not uploaded, −2008 not
  evictable, −2006 a child is not evictable. An unresolved conflict is −2015 (not −1006). A call that
  returns without an error proves nothing: look at the item again.
- Free Up Space has to take away the pin first. When the eviction fails, put it back, or the file has
  silently lost "Always Keep on This Device".
- Asking `proc_listpidspath` whether one file is open took about 390 ms per file. One snapshot of the
  file descriptors of all processes of the user takes about 15 ms and serves a whole batch. Neither sees
  processes of other users, nor a file that was closed after it was mapped into memory.
- With the policy "do not materialize", listing a cloud-only *folder* fails with `EDEADLK`, too. A folder
  the user opens needs a thread without the policy, on a lane of its own (`.cloudListing`): the first
  listing can take as long as the network does.
- `SF_DATALESS` cannot be set on a test file. Everything about cloud-only files goes through a fake
  (`CloudSpaceAccessing`, `FakeFileSystem`), never through the user's cloud folders.
- `Data(contentsOf:)`, `NSImage(contentsOf:)`, `FileHandle`, `NSWorkspace` icons, bookmarks and signature
  checks download a cloud-only file on any thread without the policy. The places that did are listed in
  the `fix(…): …cloud-only…` commits.
- Not solved: single paths from FSEvents in `NameIndex.apply(_:)`, the active tab of a restored session and
  the start folder of a new window can still load the list of a cloud-only folder (never its files). An
  archive that takes longer than 120 s to download has to be opened again.
- A package whose library product and test-support product differ has its tests in the scheme
  `<Package>-Package`. `build-for-testing` with the plain scheme succeeds without compiling one test.

## Findings (servers)

- `NWConnection` reports a closed port as `.waiting(.posix(.ECONNREFUSED))`, not as `.failed`. It proves
  that the computer is there, so "Remote Desktop doesn't answer" and "not reachable" are different
  results (`ServerStatus`). A name that cannot be resolved arrives as `.waiting(.dns(…))`.
- A name that only `ssh` knows is an alias of `~/.ssh/config`: DNS does not find it, and "not reachable"
  would be wrong. Imported hosts keep the alias (`ServerWay.sshAlias`) and are never probed; a typed name
  that DNS does not know and that has only a Terminal way shows Unknown.
- `ssh://-oProxyCommand=…` is an option for `ssh`, and a line break in a host or user name adds a setting
  to an `.rdp` file. `ServerValidation` checks the fields and `RemoteAccessLauncher` checks again, because
  addresses also come from imports, discovered hosts and `servers.json`.
- `Match exec` in `~/.ssh/config` runs a command. `SSHConfigParser` skips `Match` blocks completely.
- AppKit dims the `textField` outlet of an `NSTableCellView` in a group row when the row is inserted after
  the first load. Headings that must look alike leave the outlet empty (`NavigationHeadingView`).
- "Files doesn't answer" is wrong in both languages: names of buttons do not work as subjects of a
  sentence. `ServerEntry.subject(of:)` says "File access".
- `lldb` in the `PATH` can be the one of the Android NDK; use `/usr/bin/xcrun lldb`.

## Findings (sections of the navigation pane)

- A group row of a source list that `shouldSelectItem` refuses can still be dragged: `NSOutlineView` asks
  for its pasteboard writer on a drag anyway. No own mouse tracking is needed for the headings.
- `validateDrop` proposes a row or a gap near the pointer. For something that may only land between
  groups of rows, compute the gap from `draggingLocation` and the middle of each group, and call
  `setDropItem(nil, dropChildIndex:)`. The proposed item flips between rows and gaps on the way.
- `AppModel.settings` follows the settings store asynchronously. Code that writes a setting and shows the
  result in the same event (order and folding of the sections) reads `stores.settings` directly; the tree
  also applies the change from its own observation, for the other windows.
- Expanding a row in the outline and a saved "unfolded" are different things: springing open during a drag
  and revealing the open folder expand rows as well. Only the way through the user's click, key or command
  (`expand(_:byUser: true)`) writes the setting.
- AppKit's show/hide button of a group row in a source list is at the trailing edge and hidden until the
  pointer is over the row. It covers a button the cell has there, and a folded section looks empty.
  `NavigationHeadingView` has its own chevron, and `makeView(withIdentifier:)` of the outline returns nil for
  `showHideButtonIdentifier`. `shouldShowOutlineCellForItem` = false is no way: `collapseItem` then does
  nothing.

## Findings (saved server passwords)

- `NetFSMountURLAsync` with user, password and `kNAUIOptionNoUI` never shows a dialog; a wrong password is
  status 80 (`EAUTH`). A mirror test guards that only a saved server password sets `NetFSMountOptions.credentials`.
- `ssh` reads a password only from the terminal or from `SSH_ASKPASS`. With `SSH_ASKPASS_REQUIRE=force`
  every question goes to that program, also host keys and one-time codes, so the script has to compare the
  question and pass everything else on to `/dev/tty`.
- After every ad-hoc signed build macOS asks again whether the app may read its keychain items. Listing
  accounts (`kSecReturnAttributes`) does not ask, reading the data does.

## Findings (test runs, 1.1.0)

- `xcodebuild build-for-testing` once, then several `test-without-building -xctestrun … -only-testing:<target>`
  with their own `-derivedDataPath`, runs all suites in parallel. Hosted app tests have to be named
  `MacExplorerTests/AppE2E/<Suite>`; an unknown name runs no test and still succeeds.
- A real menu that a test opens under the pointer follows the pointer instead of the queued keys. Open it
  beside `NSEvent.mouseLocation`.
- A fixed `Date` is another day in another time zone. Tests of "today" and "yesterday" start from noon of the
  current calendar.
- The release workflow builds with the newest Xcode of the macos-26 runner (26.6, Swift 6.3), which rejects
  code that Swift 6.4 accepts, for example tasks of a group that capture a local `Mutex`. Run *Actions ▸ CI ▸
  Run workflow* with only the release build before you push a tag.
- `scripts/test.sh ExplorerFileSystem` runs suites at the same time, unlike the test plan; on a busy Mac
  `cancellingStopsTheWalk()` then misses its 3 seconds.
