# Research gaps: Tabs, windows and session (prefix TABS-G)

This file adds the features a completeness review found missing from `tabs.md`, which remains the main inventory for this area. The additions fall into three groups. Group 1 covers window placement when displays change: disconnected or re-arranged displays, resolution changes, the clamshell switch, Spaces and Stage Manager. Group 2 is a resource policy for many tabs and windows: watcher and file-descriptor limits, background suspension, occlusion, and catch-up refresh. Group 3 is a Mac extension that disambiguates tab titles when several tabs show folders with the same name. The entries use the same fields as `tabs.md`. **(verify)** marks details that could not be confirmed from documentation and must be checked on a real Windows 11 25H2 machine or on macOS 26. At the end, a short section lists the existing TAB entries that these additions refine or supersede. The Windows facts come from Microsoft Learn and Microsoft Support. The macOS facts come from Apple documentation and the macOS 26 SDK headers and man pages on the build machine, all listed under Sources.

Conventions follow `tabs.md`: ⌘ ⌥ ⌃ ⇧ for modifiers, `<bundle-id>` for the project's bundle identifier (never derived from the user or machine), macOS title case for menu items.

---

### 1. Window placement across display changes (TAB-GAP-1)

#### TABS-G1 · Display-independent storage of window frames
- **id:** TABS-G1
- **name:** Store window frames relative to their display, keyed by a stable display identity
- **windows:** Win32 `WINDOWPLACEMENT` stores the restored rectangle (`rcNormalPosition`) in **workspace coordinates**. These are relative to the monitor's work area, which excludes the taskbar and other app toolbars. Microsoft warns that restoring such values with screen-coordinate APIs makes windows "creep" when the taskbar is at the top. Explorer persists folder-window placement per user in the ShellBags. Those placement values are keyed by screen resolution and monitor count, with value names of the form `WinPos1920x1080x96(1).left/.top/.right/.bottom` **(verify exact naming on 25H2)**, so Windows effectively keeps one placement per display configuration (see TABS-G3).
- **shortcut:** n/a
- **mac:** Replace the single global `frameDescriptor` used by TAB-053 and TAB-070 with a `PlacementRecord`. Its fields are `displayUUID: String`, `displayName: String`, `topLeftOffset: CGPoint` (relative to the top-left corner of that screen's `visibleFrame`), `size: CGSize` (points), `visibleFrameSizeAtSave: CGSize`, `backingScale: CGFloat`, `isZoomed: Bool`, `userFrameBeforeZoom: CGRect?`, `isFullScreen: Bool`, `frameBeforeFullScreen: CGRect?` and `isMiniaturized: Bool`.
  - **Why relative:** AppKit's global coordinate space has its origin at the bottom-left of the *primary* display (`NSScreen.screens[0]`, the display that carries the menu bar in the Displays arrangement). If the primary display changes (clamshell mode, a new arrangement, a different main display), every saved global frame shifts, so a window restored from it can be off-screen. Storing the frame relative to `visibleFrame` is the Mac equivalent of Windows' workspace coordinates: it excludes the menu bar, notch and Dock.
  - **Top-left anchoring:** the tab strip and traffic lights sit at the top (TAB-001) and must stay reachable. AppKit's y axis points up, so derive the origin from the top edge: `origin.y = visibleFrame.maxY - offset.y - size.height`.
  - **Display identity:** get the display ID from `NSScreen.CGDirectDisplayID` (new in macOS 26, `NS_REFINED_FOR_SWIFT`) or, as a fallback, from `screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID`. Convert it with `CGDisplayCreateUUIDFromDisplayID` (ColorSync framework, macOS 10.13+) and store the UUID string. **Never persist the `CGDirectDisplayID`**: Apple documents that it usually stays constant only until the machine restarts. `NSScreen.localizedName` (macOS 10.15+) is stored as a secondary matching key and for diagnostics.
  - **Validation on decode:** accept only finite values with 0 < width, height < 100 000 pt. Otherwise drop the record and use default placement. A corrupted `Session.json` must never produce a NaN-sized, 0×0 or gigantic window.
- **design:** Invisible to the user.
- **feasibility:** full
- **priority:** P0

#### TABS-G2 · Off-screen rescue and clamping (the "reachable window" invariant)
- **id:** TABS-G2
- **name:** Never create, restore or keep a window that the user cannot see or grab
- **windows:** Microsoft documents that `SetWindowPlacement` adjusts a placement that would be completely off the screen so the window becomes visible, taking changed resolutions and monitor configurations into account. Restored Explorer windows therefore land on a connected monitor, normally the primary one **(verify: the target monitor, and whether a partly visible window is left alone)**. Manual rescue on Windows: Alt+Space → Move → arrow keys, Shift+right-click on the taskbar button → Move, and Win+Shift+←/→ to move a window to the neighbouring monitor.
- **shortcut:** Win+Shift+←/→ → the macOS Window menu's "Move to <display>" items (system-provided with the macOS 15+ window tiling, **verify location on macOS 26**). No custom default shortcut. See also TABS-G9.
- **mac:** One pure function, `WindowPlacer.place(record:screens:minSize:context:) -> Placement`. It uses only `Sendable` value types and no AppKit objects, so unit tests can run it. `ScreenSnapshot` holds `uuid`, `name`, `frame`, `visibleFrame`, `safeAreaInsets`, `auxiliaryTopLeftArea/TopRightArea`, `backingScale` and `isPrimary`.
  1. **Target screen:** the screen whose UUID matches. Otherwise a screen with the same `localizedName` and pixel size (the UUID can differ when a display is connected through another adapter or dock, **verify**). Otherwise: for a new window, the screen with the key window or, failing that, the pointer (`NSEvent.mouseLocation`); for session restore, the primary screen.
  2. **Size:** if the display changed, keep the size but shrink it to fit the target `visibleFrame`, never below `window.minSize`. If `minSize` exceeds the screen, use the whole `visibleFrame`.
  3. **Position:** apply the top-left offset. If the display changed, scale it proportionally (`offset.x × newWidth / oldWidth`, the same for y). Then enforce the invariant.
  4. **Invariant:**
     - (a) The **title-bar band** (the top 38 pt holding the traffic lights and tab strip) lies vertically inside one screen's `visibleFrame`, so it is never under the menu bar, never under the notch (`safeAreaInsets.top`, which matters when the menu bar auto-hides), and never below the Dock.
     - (b) At least `min(width, max(160 pt, width / 3))` of that band is horizontally on that screen, so the traffic lights or a drag area can always be grabbed.
     - (c) Width and height are finite and at least `minSize`, and the frame is pixel-aligned with `backingAlignedRect(_:options: .alignAllEdgesNearest)`.

     When the record matches the current display configuration exactly (TABS-G3), the saved frame is kept as long as it satisfies the invariant, so a user who parked a window half off-screen keeps it there. In every other case the window is fitted **fully** inside the target `visibleFrame`.
  5. **Apply before showing:** create the window with `NSWindow(contentRect:styleMask:backing:defer:screen:)` for the target screen, call `setFrame(_:display: false)`, and only then call `makeKeyAndOrderFront(_:)`. This avoids a flash on the wrong display.
  6. **Do not rely on `constrainFrameRect(_:to:)`.** Apple documents that it only moves the top edge onto the screen and fits the height, and leaves the width and horizontal position unchanged. A window restored at x = 3000 for a missing right-hand display stays invisible. The `NSWindow` subclass overrides `constrainFrameRect(_:to:)` to call `WindowPlacer.clamp`, so AppKit's own placements follow the same rule.
  7. **Re-check points:** after session restore, after every display reconfiguration (TABS-G4), after `NSWorkspace.didWakeNotification`, in `windowDidDeminiaturize`, and in `applicationShouldHandleReopen` (TAB-059). Any window with `screen == nil` or that fails the invariant is placed again.

  **Tests. This is the acceptance proof that TAB-053 and TAB-070 never produce an invisible window.**
  - Scenario fixtures:
    - a window saved on a right-hand external display that is now disconnected;
    - an external display arranged to the left (negative x) that is now gone;
    - a display arranged above the main one (y beyond the main display's height);
    - clamshell mode: the built-in display disappears and the external becomes primary, so the global origin moves;
    - the resolution drops from 2560×1440 to 1280×800 while the window is larger than the new screen;
    - switching the display scaling between "More Space" and "Larger Text";
    - the Dock moved to the left, or set to auto-hide;
    - a notched MacBook with an auto-hiding menu bar;
    - mirrored displays;
    - a Sidecar or AirPlay display that is gone;
    - a `minSize` larger than the screen;
    - corrupted values (NaN, ∞, negative sizes, 0×0, 1e9).
  - Property-based test: 10 000 seeded random records against random layouts of 1 to 4 screens (sizes 800×600 to 6016×3384 pt, random arrangements, including negative coordinates) must all satisfy the invariant.
  - Integration test: launch a debug build with an injected `ScreenProvider` (launch argument `-MXTestScreens <json>`) and a `Session.json` full of off-screen and corrupted frames. Every window must satisfy the invariant with `isVisible == true`, and must report `occlusionState.contains(.visible)` when nothing covers it.
- **design:** No alert. The window simply appears on a visible display.
- **feasibility:** full
- **priority:** P0

#### TABS-G3 · Per-display-configuration frame memory
- **id:** TABS-G3
- **name:** Remember window frames separately for each display arrangement
- **windows:** Placement is remembered per monitor configuration, through ShellBag values keyed by resolution and monitor count (TABS-G1, **verify**) and through the Windows 11 setting Settings > System > Display > Multiple displays > **"Remember window locations based on monitor connection"** (default **on**, **verify**). Microsoft Support describes the behaviour: after re-docking, Windows puts everything back exactly where it was.
- **shortcut:** n/a
- **mac:** `ConfigSignature` is a stable hash (SHA-256 via CryptoKit, stored as hex) of the sorted list of (display UUID, frame size in points, origin relative to the primary screen, backing scale) over `NSScreen.screens`. Two stores:
  1. `window[windowID][signature] → PlacementRecord`. It is updated on `windowDidMove`, `windowDidEndLiveResize`, zoom changes and `windowWillClose`, debounced by 500 ms. It records **user** changes only: moves made by MacExplorer or by the window server during a reconfiguration are ignored, using an `isApplyingPlacement` flag plus a 2-second quiet period after each reconfiguration.
  2. `newWindow[signature][displayUUID] → PlacementRecord`, the per-display memory for new windows that feeds TAB-053. A new window on the external display gets the size last used on that display, and a new window on the laptop gets the laptop size.

  Lookup order: exact signature, then the same set of display UUIDs at a different resolution (scaled proportionally), then any record for the target display, then the TABS-G2 fallback. Example: on a MacBook alone the window fills the left half; docked to a 5K display it is large on the external display. Undocking restores the laptop frame instead of a squashed copy of the 5K frame, and redocking restores the 5K frame. Persist the stores in `~/Library/Application Support/<bundle-id>/Placement.json` (atomic write). Cap them with LRU at 16 signatures per window and 32 signatures for new-window memory. A window's entries are deleted when the window is closed and is no longer referenced by the reopen stack (TAB-080) or the session.
- **design:** Settings > Windows & Tabs > "Remember window positions for each display arrangement" (default on, Windows parity).
- **feasibility:** full
- **priority:** P1

#### TABS-G4 · Live display reconfiguration while the app runs
- **id:** TABS-G4
- **name:** Handle display disconnect, connect, resolution, arrangement and clamshell changes
- **windows:** When a monitor disappears, Windows moves its windows to a remaining monitor. With **"Minimize windows when a monitor is disconnected"** (Windows 11, Settings > System > Display > Multiple displays, default **on**, **verify**), it minimizes them instead (TABS-G6). On reconnection they return (TABS-G5). After resolution or DPI changes, maximized windows are resized to the new work area.
- **shortcut:** n/a
- **mac:**
  - **Signals:**
    - `NSApplication.didChangeScreenParametersNotification`: posted on the main actor when the display configuration changes, with no `userInfo`.
    - `CGDisplayRegisterReconfigurationCallback`: called once before and once after each reconfiguration, for every affected display, with flags such as `kCGDisplayBeginConfigurationFlag`, `kCGDisplayAddFlag`, `kCGDisplayRemoveFlag`, `kCGDisplaySetModeFlag`, `kCGDisplayMovedFlag`, `kCGDisplaySetMainFlag`, `kCGDisplayMirrorFlag` and `kCGDisplayDesktopShapeChangedFlag`. Remove the registration with `CGDisplayRemoveReconfigurationCallback` on teardown.
    - `NSWindow.didChangeScreenNotification` and `NSWorkspace.didWakeNotification`, because displays can change during sleep.
  - **Debounce:** docking, undocking and clamshell produce bursts over about 1–2 s, so act once, 500 ms after the last event, on a stable `[ScreenSnapshot]`.
  - **Procedure:**
    1. At the begin-configuration callback, snapshot every window's `PlacementRecord` under the *old* signature. This is the frame the user had.
    2. Let the window server migrate windows first. macOS moves windows from a removed display to a remaining one **(verify the algorithm on macOS 26)**. Then run the TABS-G2 invariant and fix only the windows that violate it.
    3. If the new signature has stored records (TABS-G3), apply them. Use `setFrame(_:display:animate: true)` only for visible windows, and only when Reduce Motion is off.
    4. Mark windows that left a removed display as displaced (`displacedFrom: displayUUID`, `recordBeforeRemoval`, `systemPlacedFrame`) for TABS-G5.
    5. When the resolution changes on the same display, shrink windows that no longer fit. The earlier frame stays in the TABS-G3 memory, so switching back restores it.
    6. Re-zoom zoomed windows to the new `visibleFrame` (TABS-G7).
    7. Dock or menu-bar changes alter `visibleFrame` and may not post the screen-parameters notification **(verify)**, so also re-check on `didChangeScreenNotification` and on app activation.
  - **In-flight interactions:** if the display under the pointer disappears during a tab tear-out (TAB-017), end the drag at the last valid position. Reset the tab-width freeze (TAB-007).
- **design:** Silent. The window arrangement quietly follows the displays.
- **feasibility:** full
- **priority:** P1

#### TABS-G5 · Move windows back when a display is reconnected
- **id:** TABS-G5
- **name:** Return displaced windows to their display
- **windows:** With "Remember window locations based on monitor connection" on, windows that were on an external monitor go back there, at their previous positions, when it is reconnected (Microsoft Support, Multiple displays).
- **shortcut:** n/a
- **mac:** When a display UUID recorded in `displacedFrom` reappears (TABS-G4), check each displaced window. If its frame still equals `systemPlacedFrame` within 2 pt (the user has not moved or resized it since), move it back to its record for the restored signature (TABS-G3), or to `recordBeforeRemoval`. If the window server has already moved it back, do nothing. Windows the user moved in the meantime stay where they are, and their displaced flag is cleared. For full-screen windows, see TABS-G7.
- **design:** Settings > Windows & Tabs > "Move windows back when a display is reconnected" (default on, Windows parity).
- **feasibility:** full
- **priority:** P2

#### TABS-G6 · Minimize windows when a display is disconnected
- **id:** TABS-G6
- **name:** Optional minimizing of windows from a removed display
- **windows:** Windows 11 option under Settings > System > Display > Multiple displays. When the computer is undocked, windows from the external monitor are minimized, and on re-docking they return (Microsoft Support).
- **shortcut:** n/a
- **mac:** When the option is on, windows displaced from a removed display are first placed validly on the remaining screen (TABS-G2), so that un-minimizing them later is always visible, and then minimized with `miniaturize(nil)`. When the display comes back and TABS-G5 is on, they are de-minimized (`deminiaturize(nil)`) and moved back.
- **design:** Settings > Windows & Tabs > "Minimize windows when a display is disconnected". Default **off**, a deliberate deviation: the macOS convention is that windows move to the remaining display, and Mac users do not expect them to disappear into the Dock. Document it in PLAN.md.
- **feasibility:** full
- **priority:** P2

#### TABS-G7 · Zoomed, full-screen and minimized windows across display changes
- **id:** TABS-G7
- **name:** Window states survive display changes and restores
- **windows:** `WINDOWPLACEMENT.showCmd` records maximized and minimized state separately from the normal rectangle (`rcNormalPosition`), so a maximized window is maximized again on the monitor that contains its normal rectangle, and a minimized window un-minimizes to that rectangle.
- **shortcut:** n/a
- **mac:**
  - **Zoomed:** save the pre-zoom `userFrameBeforeZoom` and `isZoomed`. On restore, place the user frame (TABS-G2) and then call `zoom(nil)` on that screen, so the window fills the *current* `visibleFrame`. A zoomed frame saved on a 5K display must never be applied literally to a 13-inch display.
  - **Full screen:** capture the normal frame in `windowWillEnterFullScreen`. On restore, if the saved display is present, place the window there and call `toggleFullScreen(nil)` after `makeKeyAndOrderFront` (TAB-070 step 4), because full screen always uses the display the window is on. If the display is gone, enter full screen on the primary screen. Leaving full screen must land on a frame that satisfies TABS-G2 on the current display. Check in `windowDidExitFullScreen` and fix if needed. Whether macOS moves a full-screen Space to the remaining display or ends full screen when its display is disconnected is system behaviour **(verify on macOS 26 and record it in the test notes)**.
  - **Minimized:** set the validated frame *before* `miniaturize(nil)`. Check the invariant again in `windowDidDeminiaturize`, because the display the window was minimized from may be gone.
- **design:** Standard macOS behaviour, with no surprises after docking changes.
- **feasibility:** full (full-screen Space handling on disconnect is controlled by the system)
- **priority:** P1

#### TABS-G8 · Spaces and Stage Manager assignment
- **id:** TABS-G8
- **name:** Restore windows to their Space, and integrate with Stage Manager
- **windows:** Logon restore (TAB-070) reopens Explorer windows on the current virtual desktop, apparently without restoring their virtual-desktop assignment, and snap groups are not restored for Explorer windows **(verify both)**.
- **shortcut:** n/a
- **mac:** macOS has no public API that reads or sets a window's Space or Stage Manager stage.
  - **(a) Restore through AppKit (proposal that revises TAB-070).** The only public route back to a window's Space is AppKit state restoration: Resume, "Reopen windows when logging back in", `NSQuitAlwaysKeepsWindows`. With it, the system is expected to return windows to their Spaces, including full-screen Spaces **(verify on macOS 26)**. The proposal is a hybrid:
    - Set `isRestorable = true` with a `restorationClass` (`ExplorerWindowRestoration: NSWindowRestoration`). Encode only the window UUID in `encodeRestorableState(with:)`.
    - In `restoreWindow(withIdentifier:state:completionHandler:)`, build the window and fill its tabs from `Session.json`, which stays the single source of truth for tabs.
    - After `applicationDidFinishLaunching`, restore from `Session.json` only the windows AppKit did not restore.
    - If the "Reopen windows and tabs" setting forbids a restore ("Never", or "When logging in" on a launch that is not a login launch, TAB-071), call the completion handler with `nil` and an `NSUserCancelledError` **(verify that this suppresses the window cleanly)**.
    - Frames restored by AppKit also go through TABS-G2.
  - **(b) Stage Manager:** set `collectionBehavior = [.primary, .fullScreenPrimary]`. `.primary` (macOS 13+) marks a window as primary for Stage Manager and full screen, and Apple recommends it for document and viewer windows. `.primary`, `.auxiliary` and `.canJoinAllApplications` are mutually exclusive. New windows join the active stage (system behaviour), and stage membership after a restore is up to the system **(verify)**. Stage Manager's strip of recent apps is not subtracted from `visibleFrame` **(verify)**, so TABS-G2 still counts such windows as visible, which is correct.
  - **(c) Active Space routing:** folders opened from outside (TAB-034) go to a new tab in `NSApp.orderedWindows.first { $0 is ExplorerWindow && $0.isOnActiveSpace }`. This avoids an unexpected jump to another Space. If no window is on the active Space, open a new window there (the default `.managed` behaviour).
  - **(d) "Displays have separate Spaces":** check `NSScreen.screensHaveSeparateSpaces`. When it is false, one Space spans all displays and a window may straddle two of them. The horizontal part of the TABS-G2 invariant (b) is then evaluated against the union of the `visibleFrame`s, but the title band (a) must still sit on one display.
- **design:** Nothing custom and no settings. Pure system behaviour.
- **feasibility:** partial (there is no public Space or stage API; only AppKit restoration can return windows to their Spaces)
- **priority:** P2

#### TABS-G9 · Window rescue commands
- **id:** TABS-G9
- **name:** Gather all windows onto the current display
- **windows:** Rescue uses system features: Alt+Space → Move → arrow keys, Shift+right-click on the taskbar button → Move, Win+Shift+←/→ between monitors, and Win+↑ to maximize on the current monitor.
- **shortcut:** Windows system keys → macOS system Window menu items (Move & Resize, Fill, Center, "Move to <display>"). The MacExplorer command has no default shortcut but can be bound through App Shortcuts.
- **mac:** The system Window menu items appear automatically when `NSApp.windowsMenu` is set (TAB-054). Mac extension: Window > "Gather Windows" moves every MacExplorer window onto the screen under the pointer, fitted per TABS-G2 and cascaded by 20 pt when frames coincide. The command is also in the Dock menu (TAB-051), so a user who cannot see any window can still rescue it. `applicationShouldHandleReopen` (TAB-059) runs the TABS-G2 check on all windows before it activates them.
- **design:** Window menu, after "Merge All Windows" (TAB-081). The English name "Gather Windows" is the historic macOS Displays-preferences term; German "Fenster sammeln" **(verify the Apple German wording)**.
- **feasibility:** full
- **priority:** P2

---

### 2. Resource policy for many tabs and windows (TAB-GAP-2)

#### TABS-G10 · Tab activity tiers and visibility detection
- **id:** TABS-G10
- **name:** Foreground, warm and cold tabs, driven by window occlusion
- **windows:** Microsoft documents no per-tab throttling and no tab limit. Each tab hosts its own shell view with its own change-notification registration, so background tabs keep updating live **(verify internals)**. Explorer does no documented occlusion-aware work reduction.
- **shortcut:** n/a
- **mac:** A `TabActivityController` (`@MainActor`) gives every tab exactly one tier and publishes tier changes to the services in TABS-G11 to TABS-G13. The tiers are:
  - **Foreground:** the selected tab of a *visible* window. Visible means `window.occlusionState.contains(.visible)`, the window is not miniaturized, the app is not hidden, the displays are awake and the session is active.
  - **Warm:** a non-selected tab whose content view controller is still cached (TAB-023 LRU, now defined as 8 per window and 24 app-wide), plus the selected tab of an occluded or minimized window.
  - **Cold:** every other tab. Only the model stays in memory: location plus bookmark, history, selection IDs, scroll anchor, and cached title and icon. The item snapshot and view controller are released.

  **Signals:**
  - `NSWindow.didChangeOcclusionStateNotification` and `NSApplication.didChangeOcclusionStateNotification`. Apple's energy guidance says to halt work that is no longer useful as soon as a window is hidden or fully occluded.
  - `windowDidMiniaturize` and `windowDidDeminiaturize`.
  - `NSApplication.didHideNotification` and `didUnhideNotification`.
  - `NSWorkspace.screensDidSleepNotification` and `screensDidWakeNotification`.
  - `NSWorkspace.sessionDidResignActiveNotification` and `sessionDidBecomeActiveNotification` (fast user switching).
  - Tab selection changes.

  **Hysteresis:** demote 2 s after a window becomes invisible, so Mission Control, quick ⌘⇥ switches and brief overlaps cause no churn. Promote immediately. The tab strip of a visible window shows the titles and icons of all its tabs, so identity tracking (TAB-022) stays on for every tab of a visible window regardless of tier (TABS-G11).
- **design:** Invisible. The user only notices that tabs switch instantly and are always up to date.
- **feasibility:** full
- **priority:** P0

#### TABS-G11 · Watcher and file-descriptor budget
- **id:** TABS-G11
- **name:** Bounded, deduplicated file-system watchers
- **windows:** No documented limit. Explorer registers change notifications per view.
- **shortcut:** n/a
- **mac:**
  - **Facts, checked on the build machine:**
    - GUI apps inherit launchd's default soft `RLIMIT_NOFILE` of **256** (`launchctl limit maxfiles` → `256 unlimited`).
    - `setrlimit(2)` rejects `RLIM_INFINITY` as the soft limit for `RLIMIT_NOFILE` and says to use `min(OPEN_MAX, rlim_max)`, where `OPEN_MAX` = **10240** (`sys/syslimits.h`).
    - `kern.maxfilesperproc` is higher.
    - Each `DispatchSource.makeFileSystemObjectSource` needs one `open(path, O_EVTONLY)` descriptor. An FSEvents stream needs no descriptor per watched path.
  - **Policy:**
    1. First thing at launch (`applicationWillFinishLaunching`), raise the soft limit to `min(OPEN_MAX, rlim_max)`, and log a failure with `Logger`.
    2. A `DirectoryWatchHub` actor is the only owner of watchers. It deduplicates by folder identity (volume UUID plus `fileResourceIdentifierKey`, or the canonical path as a fallback) and counts references. Thirty tabs showing Downloads cost one descriptor.
    3. **Identity watchers** (kqueue `.rename/.delete/.revoke`, TAB-022, NAV-152) cover every tab in a visible window plus the navigation-pane tree. Budget: **1 024 descriptors** app-wide, about 10 % of the raised limit, which leaves room for the copy engine, SQLite, previews and archives. Beyond the budget, the least recently activated tabs fall back to FSEvents root tracking (`kFSEventStreamCreateFlagWatchRoot` on the per-volume stream) and bookmark re-resolution on activation. Tabs of windows that stay occluded for 60 s release their identity watchers. When the window becomes visible again they re-validate by resolving their bookmark with `[.withoutUI, .withoutMounting]` and then re-arm their watchers.
    4. **Content watching:** one FSEvents stream per volume (`FSEventStreamCreateRelativeToDevice` with `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagUseCFTypes`, delivered through `FSEventStreamSetDispatchQueue`). It covers the folders of foreground and warm tabs. When the path set changes, the stream is re-created after a 250 ms debounce, with `sinceWhen` set to the last event ID seen, so no event falls into the gap. Events are routed by parent path through a hash map, so an event for a background folder costs one dictionary lookup.
    5. **Network volumes** (`volumeIsLocalKey == false`): FSEvents does not report changes made by other clients. macOS smbfs supports change notifications for kqueue watchers (they can be disabled with `notify_off` in `nsmb.conf(5)`), and each one keeps a request open on the server **(verify server-side limits)**. Content kqueue watchers on network volumes are therefore used only for foreground tabs, at most 16 app-wide. Other network tabs are polled (TABS-G12) or caught up on activation (TABS-G13). No watcher is ever opened on a network path from the main thread, because stale SMB and NFS mounts can block.
    6. **Before unmount** (DEV-014, `NSWorkspace.willUnmountNotification`), the hub drops every watcher and stream on that volume.
    7. **Diagnostics:** a Help > "Diagnostics…" panel (debug and support builds) shows the open descriptor count (`proc_pidinfo(getpid(), PROC_PIDLISTFDS, …)`), kqueue watchers, FSEvents streams and paths, and tabs per tier. Debug builds assert when the budget is exceeded.
  - **Tests:**
    - 500 tabs on 500 distinct folders: descriptor count ≤ baseline + 1 024 + slack, with no `EMFILE`.
    - 50 tabs on one folder: exactly 1 watcher.
    - A folder shown only by a cold tab is renamed externally: the tab shows the new name when it is activated.
    - Unmount with 20 tabs open on the volume: the unmount is not blocked (no dissenter).
- **design:** Invisible. The diagnostics panel is for support.
- **feasibility:** full
- **priority:** P0

#### TABS-G12 · Background suspension of polling, thumbnails, folder sizes, searches and Git
- **id:** TABS-G12
- **name:** What keeps running, what pauses and what stops for background tabs and occluded windows
- **windows:** Background tabs stay live, and network folders refresh through SMB change notify. Microsoft documents no suspension **(verify)**.
- **shortcut:** n/a
- **mac:** The work that runs depends on the tier (TABS-G10):

  | Work | Foreground | Warm | Cold |
  |---|---|---|---|
  | Content diffing (VIEW-204) | live, 0.1 s latency, animated | changes recorded only (TABS-G13) | none |
  | Network polling (VIEW-204 and DEV-060, 5 s) | every 5 s while the window is key; every 15 s while it is visible but not key; one immediate poll on activation | off | off |
  | Thumbnails (VIEW-157, VIEW-158) | visible items and prefetch | in-flight requests cancelled (`QLThumbnailGenerator.shared.cancel(_:)`), results kept in the cache | memory-cache entries may be evicted; disk cache kept |
  | Folder sizes (VIEW-029, VIEW-171 info tips, PANE-077) | running | paused at the next batch boundary with the enumerator state kept, resumed on promotion | cancelled; the partial result is kept for a quick restart |
  | Spotlight searches (SRCH-028) | live updates | `NSMetadataQuery.disableUpdates()` | `stop()` after 10 minutes as cold; re-run on activation **(timeout is a product decision)** |
  | Crawler searches (non-Spotlight) | `.userInitiated` | keep running at `.utility` (the user started it and is waiting); results buffered without UI diffing | same as warm |
  | Git status (DEV-127) | on | off | off |
  | iCloud / File Provider status queries | live | `disableUpdates()` | `stop()` |
  | Navigation-pane tree watchers (window level) | live while the window is visible | paused while the window is occluded | n/a |

  - **Never throttled:** file operations (copy, move, delete, archive, empty Trash). They belong to the operation queue, not to a tab, and continue with full priority when their window is hidden. The operation engine holds `ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason:)` only while an operation runs.
  - **Timers:** every periodic job uses a `DispatchSourceTimer` with leeway of at least 10 % of the interval, or `Timer.tolerance`, so the system can coalesce timers. No timer runs for warm or cold tabs, so a fully occluded MacExplorer can enter App Nap.
  - **Preview pane:** the preview pane belongs to the window. Occlusion does not stop audio or video playback that the user started (QuickLook-like expectation). Animated image previews stop rendering while the window is occluded.
- **design:** Invisible. There is no setting except the existing network toggles.
- **feasibility:** full
- **priority:** P1

#### TABS-G13 · Catch-up refresh when a tab becomes visible
- **id:** TABS-G13
- **name:** Bring a background tab up to date on activation
- **windows:** A tab you switch to shows the folder's current contents because its view was kept live. F5 is the fallback (VIEW-203).
- **shortcut:** n/a (⌘R / F5 still force a full refresh, VIEW-203)
- **mac:** When a tab is promoted to foreground:
  1. **Show immediately.** A warm tab paints its cached snapshot in under 16 ms (TAB-023). A cold tab re-enumerates, with the "Working on it…" overlay from VIEW-202 appearing only after 300 ms.
  2. **Validate identity.** If the folder was renamed, moved or deleted in the meantime (bookmark resolution, or a pending FSEvents `RootChanged`), apply NAV-152: go to the new path or to the nearest existing ancestor, with a banner.
  3. **Apply changes.** A warm tab has a pending change set: the child names FSEvents reported while it was in the background, capped at 2 000 per tab. It re-stats only those names and applies the diff. A **full background re-enumeration diff** runs instead when:
     - the cap overflowed;
     - an event carried `kFSEventStreamEventFlagMustScanSubDirs`, `…UserDropped` or `…KernelDropped`;
     - the volume keeps no FSEvents history (network, read-only or some removable media, **verify per file system**);
     - the tab is cold.

     A stopped FSEvents stream resumes from its last event ID when restarted, and replayed events end with `kFSEventStreamEventFlagHistoryDone` (FSEvents.h). The hub relies on this after a stream is re-created.
  4. **Network folders:** poll immediately, then resume the TABS-G12 schedule.
  5. **Preserve state:** selection by file resource identifier, the focused item, and the scroll anchor (first visible item ID plus offset). Items that disappeared drop out of the selection. Catch-up diffs apply **without** insert or remove animations (the user did not see them happen) and without VoiceOver announcements.
  6. **Resume background work:** thumbnails for visible items (cache hits appear instantly), paused folder-size jobs, and Spotlight `enableUpdates()`.

  **Targets:** local folders with up to 10 000 items are consistent within 250 ms of activation. A 100 000-item folder is consistent within 2 s, with the stale snapshot visible meanwhile. Network folders are consistent within one poll round trip.

  **Tests:** create, delete and rename files while a tab is warm, cold, or in a minimized window, then activate it, and assert the list equals a fresh enumeration within the targets. An overflow case (3 000 new files) takes the full-rescan path. Selection and scroll anchor survive.
- **design:** No visible "refreshing" state unless it takes longer than 300 ms.
- **feasibility:** full
- **priority:** P0

#### TABS-G14 · Restoring many tabs at launch without an I/O storm
- **id:** TABS-G14
- **name:** Lazy session restore
- **windows:** Logon restore reopens all windows and their tabs (TAB-070). Whether background tabs enumerate immediately is undocumented **(verify)**.
- **shortcut:** n/a
- **mac:** At launch, only foreground tabs (the selected tab of each visible restored window) enumerate. All other tabs come back **cold**, showing the title and icon saved in `Session.json`. For this, the TAB-070 `TabState` gains `cachedTitle`, `cachedIconKind` and `cachedIconPath`. Background validation resolves bookmarks with `[.withoutUI, .withoutMounting]` at `.utility` QoS, at most 4 at a time per local volume. It never runs for network or unmounted volumes: those tabs keep their saved title with a "not connected" badge until activated (TAB-070 step 3). No `stat` or `open` on a network path ever runs on the main thread. Thumbnails, folder sizes, Git and polling start only for foreground tabs.
- **design:** Windows appear immediately with all tabs. Background tabs look normal.
- **feasibility:** full
- **priority:** P1
- **target:** 20 windows × 20 tabs restored with the first frame in under 1 s, and CPU back to idle within 5 s.

#### TABS-G15 · Memory pressure, thermal state and Low Power Mode
- **id:** TABS-G15
- **name:** Shed work under system pressure
- **windows:** No Explorer equivalent is documented.
- **shortcut:** n/a
- **mac:**
  - **Memory pressure:** listen with `DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue:)`.
    - `.warning`: demote all warm tabs except the two most recent per window to cold, and empty the thumbnail memory cache (`NSCache.removeAllObjects()`) but keep the disk cache.
    - `.critical`: keep only the foreground snapshots.
  - **Thermal state:** on `ProcessInfo.thermalStateDidChangeNotification` with state `.serious` or `.critical`, pause folder-size jobs and thumbnail prefetch. Visible thumbnails still load, at a concurrency of 2.
  - **Low Power Mode:** when `ProcessInfo.processInfo.isLowPowerModeEnabled` is true (observed through `NSProcessInfoPowerStateDidChange`), poll network folders every 15 s instead of 5 s and switch prefetch off.
  - **Recovery and logging:** revert each change when the condition clears. Log transitions with `Logger(subsystem: <bundle-id>, category: "resources")`.
- **design:** Invisible.
- **feasibility:** full
- **priority:** P1

#### TABS-G16 · Performance and energy budgets for many tabs
- **id:** TABS-G16
- **name:** Measurable acceptance budgets
- **windows:** Windows has no tab limit, and MacExplorer has none either.
- **shortcut:** n/a
- **mac:** Performance tests use XCTest `measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()])` with `os_signpost` intervals. The budgets are:
  - With 200 tabs in one window, a warm tab switches in under 16 ms and a cold local tab paints its first frame in under 150 ms. The strip scrolls at the display refresh rate.
  - A cold tab uses less than 50 KB of memory (model only).
  - Idle with 100 tabs (2 of them on SMB) and every window occluded: no timer fires in 60 s. Tests count timer firings through an injected clock. Energy is checked manually with Activity Monitor's "Energy Impact" and `powermetrics`.
  - The descriptor budget from TABS-G11 holds.

  Manual profiling uses Instruments (Time Profiler, File Activity, Energy Log).
- **design:** n/a
- **feasibility:** full
- **priority:** P1

---

### 3. Tab title disambiguation (TAB-GAP-3, Mac extension)

#### TABS-G17 · Parent-folder suffix for tabs with the same name
- **id:** TABS-G17
- **name:** Disambiguate tabs that show different folders with the same name
- **windows:** **Not available.** Tabs on `C:\A\src` and `C:\B\src` both read "src", and the hover tooltip shows the same title (TAB-021). Only "Display the full path in the title bar" (TAB-049) tells them apart, and it lengthens every tab.
- **shortcut:** n/a
- **decision:** **Implement it, on by default**, with the toggle Settings > Windows & Tabs > "Show parent folder for tabs with the same name". Reasons:
  - It is purely additive. The folder name stays first and unchanged, and the suffix appears only when two titles collide.
  - Switching the toggle off restores exact Windows behaviour, so parity stays one click away. PLAN.md records this as a deliberate deviation, and CHECK.md tests both states.
  - There is precedent: VS Code's default editor label format adds the distinguishing parts of each file's path when two files in one editor group have the same name. Safari and Finder do not do this for tabs **(verify)**.
- **mac:** A pure, unit-testable function, `TabTitleDisambiguator.suffixes(for: [TabTitleInput]) -> [TabID: String]`. `TabTitleInput` carries `id`, `displayName` (TAB-019), `identity` (volume UUID plus file resource ID; canonical path via `canonicalPathKey` as a fallback), `ancestorDisplayNames` (parent first, taken from the breadcrumb model's cached `localizedName`s, so no file-system access on the main thread) and `kind` (`.folder`, `.volumeRoot(mountPointName, bsdName)`, `.virtual`, `.search(scope)`). Rules:
  1. **Grouping:** group tabs whose display names are equal after Unicode NFC normalization and case folding. This catches visually identical NFD/NFC names on HFS+/APFS and "Src" versus "src".
  2. **Same folder:** within a group, tabs with the *same* identity are one folder shown twice and never get a suffix because of each other. Two tabs on `/private/tmp/src` and `/tmp/src`, or on a firmlinked path, resolve to one identity.
  3. **Distinct folders:** find the smallest *k* for which the last *k* ancestor names differ pairwise. The suffix is:
     - for k = 1, the parent name ("src — ProjectA");
     - for k = 2, "<grandparent> › <parent>";
     - for k > 2, "<distinguishing ancestor> › … › <parent>".
     The " › " separator matches the breadcrumb bar (NAV area).
  4. **No distinguishing ancestor:** for example, two volumes both named "Untitled", whose mount points are `/Volumes/Untitled` and `/Volumes/Untitled 1`. Fall back to the mount-point name, then the BSD name (`disk5s1`), then the volume name for items on different volumes, and finally an ordinal ("2").
  5. **Virtual locations:** Home, This PC, Network, Trash and Gallery are unique and never get a suffix. Search tabs ("Search Results in src") are disambiguated by their scope folder: "Search Results in src — ProjectA".
  6. **Scope:** the comparison runs across the tabs of one window (one strip). Window titles are handled in TABS-G18.
  7. **Recompute** on every navigation, rename (TAB-022), tab open, close or move between windows, and setting change. Closing the other "src" tab removes the suffix. The cost is O(n · depth) and trivial for 1 000 tabs.
  8. **Full-path mode (TAB-049):** disambiguation is off, because full paths are already unique.
- **design:**
  - **Look:** the folder name in `labelColor`, followed by " — " and the suffix in `secondaryLabelColor`. The em dash follows the Mac window-title convention. The String Catalog format key is `"%1$@ — %2$@"`, so languages can reorder it (German uses the same form).
  - **Truncation order:** the suffix truncates first (tail). The name keeps its space and truncates only after the suffix is gone. Below about 90 pt of text width the suffix is hidden in the tab but stays in the accessibility label.
  - **Accessibility:** the accessibility label is "src, ProjectA" (the comma gives VoiceOver a pause).
  - **Tooltip:** unchanged. It stays the display name plus the full path (TAB-021).
  - **Tests:** no collision; collision at the parent; at the grandparent; deeper; same folder twice; three-way collision; case-only difference; NFC versus NFD; two volumes with the same name; search tabs; setting off; full-path mode; German format string; RTL layout (the suffix sits after the name in reading order). A UI test covers two "src" tabs and closing one of them.
- **feasibility:** full (Mac extension)
- **priority:** P2

#### TABS-G18 · Disambiguated window titles
- **id:** TABS-G18
- **name:** Distinguishable window titles in the Window menu, Mission Control and Dock
- **windows:** The window title is the active tab's title plus " - File Explorer" (TAB-048), with no disambiguation. Two windows on different "src" folders look identical in Alt+Tab and on the taskbar.
- **shortcut:** n/a
- **mac:** Run the TABS-G17 algorithm across the active-tab titles of all MacExplorer windows and set `window.title` to "src — ProjectA". This feeds the Window menu list, the Dock's window list, Mission Control and App Exposé labels, and `AXTitle`. Recompute when the active tab of any window changes, and on window open and close. `representedURL` stays the tab's folder (TAB-048). The TABS-G17 setting controls this as well.
- **design:** Same visual rules as TABS-G17 wherever the system draws titles (plain text only, no secondary colour).
- **feasibility:** full (Mac extension)
- **priority:** P2

---

### 4. Changes to existing entries in tabs.md

- **TAB-023:** the line "Each tab's directory watcher runs even in the background" is replaced by the tier model of TABS-G10 to TABS-G13. Identity tracking covers every tab in a visible window. Content tracking is tiered and budgeted.
- **TAB-053:** `constrainFrameRect(_:to:)` alone is not enough, because it constrains only the top edge. Use TABS-G2. The single `lastWindowFrame` becomes the per-display, per-configuration memory of TABS-G3.
- **TAB-070:** `WindowState.frameDescriptor` and `screenID` become a `PlacementRecord` (TABS-G1). `TabState` gains `cachedTitle` and `cachedIcon*` (TABS-G14). Step 4 ("constrainFrameRect against the current screens") becomes TABS-G2. `isRestorable = false` is revised by the hybrid restoration proposal in TABS-G8 **(product decision for PLAN.md)**.
- **TAB-034:** routing to "the frontmost window" means the frontmost window **on the active Space** (TABS-G8 c).
- **TAB-019 / TAB-048:** titles may carry a disambiguation suffix (TABS-G17, TABS-G18).

### 5. Open questions to verify

1. The Windows 11 25H2 defaults for "Remember window locations based on monitor connection" and "Minimize windows when a monitor is disconnected" (both believed to be on).
2. The ShellBag `WinPos…` value naming, and whether Explorer's logon restore uses a per-configuration placement.
3. Which monitor Windows chooses when it adjusts a completely off-screen placement.
4. How macOS 26 migrates windows when a display is removed, and whether it moves them back on reconnect by itself.
5. How macOS 26 handles a full-screen window whose display is disconnected.
6. Whether AppKit restoration returns windows to their Spaces and Stage Manager stages, and whether refusing a restore through the completion handler suppresses the window cleanly.
7. Whether Dock and menu-bar changes post `didChangeScreenParametersNotification`.
8. SMB server limits on concurrent change-notify requests from macOS smbfs.
9. Which file systems keep FSEvents history for catch-up (APFS and HFS+ do; exFAT, FAT, NTFS read-only and network volumes need checking).
10. The Apple German wording for "Gather Windows".

### Sources

- Microsoft Learn, SetWindowPlacement (automatic adjustment of off-screen placements): https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowplacement
- Microsoft Learn, WINDOWPLACEMENT (workspace coordinates, showCmd, rcNormalPosition, "creep" warning): https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-windowplacement
- Microsoft Support, How to use multiple monitors in Windows ("Remember window locations based on monitor connection", "Minimize windows when a monitor is disconnected"): https://support.microsoft.com/en-us/windows/how-to-use-multiple-monitors-in-windows-329c6962-5a4d-b481-7baa-bec9671f728a
- Apple, Energy Efficiency Guide for Mac Apps, "Minimize work when windows are not visible" (occlusion notifications): https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/WorkWhenVisible.html
- Apple Developer Documentation, `NSWindow.constrainFrameRect(_:to:)` (only the top edge is constrained; width and horizontal position unaffected): https://developer.apple.com/documentation/appkit/nswindow/constrainframerect(_:to:)
- Apple Developer Documentation, `NSWindow.occlusionState`: https://developer.apple.com/documentation/appkit/nswindow/occlusionstate-swift.property
- Apple Developer Documentation, `NSWindow.CollectionBehavior.primary` (Stage Manager and full screen, macOS 13+): https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/primary
- Apple Developer Documentation, `NSApplication.didChangeScreenParametersNotification`: https://developer.apple.com/documentation/appkit/nsapplication/didchangescreenparametersnotification
- Apple Developer Documentation, `CGDisplayRegisterReconfigurationCallback(_:_:)`: https://developer.apple.com/documentation/coregraphics/cgdisplayregisterreconfigurationcallback(_:_:)
- Apple Developer Documentation, `CGDirectDisplayID` (not stable across restarts): https://developer.apple.com/documentation/coregraphics/cgdirectdisplayid
- Apple Developer Documentation, `CGDisplayCreateUUIDFromDisplayID(_:)` (ColorSync, macOS 10.13+): https://developer.apple.com/documentation/colorsync/cgdisplaycreateuuidfromdisplayid(_:)
- macOS 26 SDK headers on the build machine: `AppKit/NSScreen.h` (`CGDirectDisplayID` property, macOS 26; `screensHaveSeparateSpaces`; `safeAreaInsets`; `auxiliaryTopLeftArea`; `localizedName`), `AppKit/NSWindow.h` (`NSWindowOcclusionState`), `AppKit/NSApplication.h` (`NSApplicationDidChangeOcclusionStateNotification`), `FSEvents.framework/Headers/FSEvents.h` (stop/restart resumes from `sinceWhen`, `HistoryDone`, `MustScanSubDirs`, `UserDropped`/`KernelDropped`), `sys/syslimits.h` (`OPEN_MAX` 10240)
- macOS man pages on the build machine: `setrlimit(2)` (use `min(OPEN_MAX, rlim_max)` for `RLIMIT_NOFILE`), `nsmb.conf(5)` (`notify_off`), and the output of `launchctl limit maxfiles` (256 soft) and `sysctl kern.maxfilesperproc`
- VS Code source, `workbench.editor.labelFormat` (default adds distinguishing path sections for same-name tabs): https://raw.githubusercontent.com/microsoft/vscode/main/src/vs/workbench/browser/workbench.contribution.ts
