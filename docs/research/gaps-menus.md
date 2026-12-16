# Research gaps: keymap validation on non-US layouts and system / assistive-technology shortcut collisions (area CMD, gap IDs MENUS-G)

This file fills two gaps that the completeness critic found in `menus.md`. **CMD-GAP-1** checks every binding of CMD-520 (and the shortcuts other areas propose) on German (QWERTZ), Swiss German and French (AZERTY) layouts. It covers `+`/`-`/`=`, brackets, `.` `/` `\` `` ` `` `<`, Option-produced characters, dead keys, F-keys and the numeric keypad. **CMD-GAP-2** checks the bindings against VoiceOver, Full Keyboard Access, Mission Control/Spaces, input-source switching, screenshots and the other system hotkeys, and specifies how the Keyboard settings pane shows conflicts. The fields are the same as in `menus.md`: id, name, windows, shortcut, mac, design, feasibility, priority. IDs continue as `MENUS-G1…`.

**How the facts were established.** The web search budget of this session was exhausted, so the web sources are Apple pages fetched directly (see Sources). Everything else was **measured on the development machine**, not recalled: macOS 27.0 (build 26A428), Xcode SDK MacOSX 26.5, a German ISO keyboard (`com.apple.keylayout.German`, `LMGetKbdType()` = 92, `KBGetLayoutType` = ISO), "Use F1, F2… as standard function keys" off, and Keyboard navigation on (`AppleKeyboardUIMode` = 2). The test programs are in `scratchpad/kbtest/`:

* `dump.swift` / `dump2.swift` produce `UCKeyTranslate` tables for every layout listed.
* `menutest3.swift` builds a real `NSMenu` in a running `NSApplication`, creates key events from **every physical key × all 16 ⌃⌥⇧⌘ combinations** (`CGEvent(keyboardEventSource:virtualKey:keyDown:)` → `NSEvent(cgEvent:)`, so AppKit computes the characters itself), and records which item fires, with and without `allowsAutomaticKeyEquivalentLocalization`.
* `disp.swift` reads back the localized `keyEquivalent` values.
* `probe.swift` runs the same probe against a detached menu.
* `opt*.swift` / `txt*.swift` test text-focus dispatch.
* `sym*.swift` lists the system hotkeys with `CopySymbolicHotKeys`.
* `hk.swift` registers a Carbon global hotkey.
* `esc.swift` isolates the Esc combination that kills an app.

Swiss German and French could **not** be measured through AppKit, because that requires switching the user's global input source. For them, only the layout data (`UCKeyTranslate`) is measured, and the AppKit result is an item in the test matrix (MENUS-G14).

---

### 1. How AppKit maps menu shortcuts to keyboard layouts (measured)

**MENUS-G1 — Automatic key-equivalent localization: measured behaviour on German and the resulting policy**
- windows: Windows accelerators are matched on **virtual-key codes**. Letter keys follow the layout (VK_Z is the key labelled Z on QWERTZ). The digit row is positional: VK_1…VK_0 are the number-row keys even on AZERTY, where they type `&é"'(§è!çà` unshifted, so Ctrl+1 on French Windows is Ctrl + the `&` key. Punctuation keys are VK_OEM_x codes whose position varies by layout. Explorer's Ctrl+Plus accepts numpad `+` (VK_ADD) and the main-row `+` key (VK_OEM_PLUS), which is unshifted on German. Windows has no automatic "remap unreachable shortcut" feature.
- shortcut: all CMD-520 bindings. Measured German results, with **localization ON (the default for apps linked against SDK 12+)**:

| Canonical binding (US) | Registered as | German, localization ON (measured) | German, localization OFF (measured) | Verdict |
|---|---|---|---|---|
| Back ⌘[ / Forward ⌘] | `"["`/`"]"` + ⌘ | **⌘Ö / ⌘Ä** (item's `keyEquivalent` reads back `"ö"`/`"ä"`) | ⌥⌘5 / ⌥⌘6 | OK. This is the Apple standard (SwiftUI docs name ⌘Ö). |
| Previous/Next Tab ⇧⌘[ / ⇧⌘] | `"["`/`"]"` + ⇧⌘ | **⇧⌘Ö / ⇧⌘Ä** | ⌥⇧⌘5 / ⌥⇧⌘6 | OK |
| Previous/Next Tab as `"{"`/`"}"` + ⌘ | — | **unreachable** (no key fires it) | ⌥⌘8 / ⌥⌘9 | Never encode ⇧-bracket bindings as `{ }` |
| Show All Tabs ⇧⌘\ | `"\\"` + ⇧⌘ | **⇧⌘#** (reads back `"#"`; ⌥⇧⌘3 also fires) | ⌥⇧⌘7 | OK |
| ⌘\ (not bound) | `"\\"` + ⌘ | ⌘# | unreachable | — |
| Zoom In ⌘+ | `"+"` + ⌘ | **⌘+** (the dedicated `+` key) and ⌘ Num+ | same | Use as the primary item |
| Zoom In ⌘= | `"="` + ⌘ | ⇧⌘+ (reads back `"*"`) and ⌘ Num* | ⇧⌘0, ⌘ Num= | Hidden US alternate only, with localization off (MENUS-G4) |
| Zoom Out ⌘− | `"-"` + ⌘ | **⌘−** (the `-` key right of `.`) and ⌘ Num− | same | OK |
| Actual Size ⌘0 | `"0"` + ⌘ | ⌘0 | ⌘0 | OK |
| Size All Columns to Fit ⌃= (CMD-520) | `"="` + ⌃ | **⌃⇧+ (reads back `"*"`)** and ⌃ Num* | ⌃⇧0 | Wrong for Windows muscle memory; replace (MENUS-G4) |
| Size All Columns to Fit ⌃+ (proposed) | `"+"` + ⌃ | **⌃+ and ⌃ Num+** | same | Matches Windows Ctrl+Plus exactly; adopt |
| Hidden Items ⇧⌘. | `"."` + ⇧⌘ | **⇧⌘.** | ⇧⌘. | OK (the Finder muscle memory is kept) |
| Status Bar ⌘/ | `"/"` + ⌘ | **⌘ß** (reads back `"ß"`) | ⇧⌘7, which collides with a system hotkey on the test machine (MENUS-G16) | OK only with localization on |
| Help ⌘? | `"?"` + ⌘ | **unreachable** (value stays `"?"`, nothing fires) | unreachable | Use the system ⇧⌘ß Help search and F1 (MENUS-G6) |
| Settings ⌘, | `","` + ⌘ | ⌘, | ⌘, | OK |
| ⌘ + grave accent (not bound) | `` "`" `` + ⌘ | ⌘< (reads back `"<"`) | ⇧⌘´ | Never bind (the system window cycling key, MENUS-G6) |
| ⌘; / ⌘' (not bound) | | ⌘Ü / **unreachable** (reads back the dead `"´"`) | ⇧⌘, / ⇧⌘# | Never bind `'` |
| ⌥⌘L, ⌥⌘C, ⌥⇧⌘C, ⌥⌘A, ⌥⇧⌘A, ⌥⌘V, ⌥⌘I, ⌥⌘R, ⌥⌘T, ⌥⌘Y, ⌥⌘W, ⌥⇧⌘H, ⌃⌥⌘E | letter + mask | same physical letter (⌥L would type `@`, but with ⌘ held the letter matches) | same | OK |
| ⌘⌫ / ⌥⌘⌫ / ⇧⌘⌫ | `"\u{8}"` (NSBackspaceCharacter) | ⌘⌫ / ⌥⌘⌫ / ⇧⌘⌫ | same | OK. **`"\u{7F}"` fires on ⌘⌦ (forward delete) instead.** |
| ⌦ / ⇧⌦ | `NSDeleteFunctionKey` | ⌦ / ⇧⌦ | same | OK, but see MENUS-G9 |
| ⌘↑, ⌃⌘↑, ⌃⌘←, ⌃⌘→ | arrow function keys | same | same | OK |
| ⌘↩, ⌥⌘↩, ⌥↩, ⌃↩ | `"\r"` | same | same | OK |
| ⌃⇥ | `"\t"` + ⌃ | ⌃⇥ | same | OK |
| ⌃⇧⇥ | `"\t"` + ⌃⇧ | **unreachable** | unreachable | Register as `"\u{19}"` (NSBackTabCharacter) + ⌃⇧; measured to fire on ⌃⇧⇥ |
| F2, F3, F5, ⇧F10 | F-key characters | same | same | OK (fn needed, MENUS-G11) |
| ⌘1…⌘9, ⌃⇧1…⌃⇧9, ⌃⌘0…⌃⌘9, ⌃⌥⌘0…⌃⌥⌘9 | digit + mask | all fire on the physical digit key | same | OK on German (French: MENUS-G7) |

- mac: `NSMenuItem.allowsAutomaticKeyEquivalentLocalization` and `allowsAutomaticKeyEquivalentMirroring` (macOS 12+, both default YES for apps linked against the 12.0+ SDK; header text: "Suppose the system detects a given key equivalent that is not reachable in the current keyboard layout; it will localize the key equivalent to something reachable"). The app-wide opt-out is `NSApplicationDelegate.applicationShouldAutomaticallyLocalizeKeyEquivalents(_:)`, which is called once in `finishLaunching`. SwiftUI: `.keyboardShortcut(_:modifiers:localization:)` with `.automatic` / `.withoutMirroring` / `.custom`. Measured facts:
  1. Localization is applied once the app has finished launching, including to menus that are **not** attached to the main menu.
  2. After that, the public `keyEquivalent` property **returns the localized string** (`"ö"`, `"ä"`, `"#"`, `"ß"`, `"*"`, `"<"`, `"´"`, `"ü"`), while `keyEquivalentModifierMask` keeps the canonical mask.
  3. Localization can produce unreachable results (`?`, `'`, and `{`/`}` with ⌘).
  4. Letters, digits, arrows, Return, Tab, F-keys and ⌫ are not changed.
- design: **Keep automatic localization ON app-wide.** The results match what German Mac users get in Apple's apps, and turning it off would move ⌘/ onto ⇧⌘7, which the test machine reports as a system hotkey. Turn it off only on the specific hidden alternates described in MENUS-G4. Never write a value read from `NSMenuItem.keyEquivalent` back into the registry (MENUS-G2). Mirroring: keep the default for Back/Forward and Previous/Next Tab, because Safari swaps ⌘[ / ⌘] in right-to-left languages. This matters only when an RTL localization is added (the initial languages are en and de).
- feasibility: full
- priority: P0

**MENUS-G2 — Canonical versus effective shortcut in the KeyBindingRegistry**
- windows: Explorer tooltips and menus show fixed English key names such as "Ctrl+Shift+N" regardless of layout. Localized Windows shows localized modifier names ("Strg+Umschalt+N").
- shortcut: n/a (architecture of CMD-000)
- mac: `KeyBindingRegistry` stores the **canonical** chord (US character + modifier mask, for example `"[" ⌘`) and its **kind**: `.character` (a menu key equivalent), `.physical(keyCode)` (global hotkeys and the digit-row fallback of MENUS-G7), or `.responder` (handled in `keyDown`, not in the menu; MENUS-G9). An `EffectiveShortcutResolver` computes the effective chord for the current layout:
  1. For menu items, read `item.keyEquivalent` + `item.keyEquivalentModifierMask` after `applicationDidFinishLaunching`. This is public API and measured to return the localized value.
  2. Run the reachability probe (MENUS-G3) to find the physical key that fires it.
  3. Build the display string with `UCKeyTranslate` for the current layout, so a French user sees `⌘A` on the key labelled A.

  Recompute on `NSTextInputContext.keyboardSelectionDidChangeNotification` (AppKit, macOS 10.6+) and on the distributed notification `kTISNotifySelectedKeyboardInputSourceChanged` (HIToolbox, 10.5+). Every surface that shows a shortcut must use the effective string: tooltips "Back (⌘Ö)", the Help › Keyboard Shortcuts window, the command palette and the Keyboard settings pane.
- design: Tooltips and help show the key the user must actually press. The settings pane shows the canonical form in a secondary column ("US: ⌘["), so documentation and support stay unambiguous. The help book (German) has a note: "Shortcuts adapt to your keyboard layout; the menus always show the keys to press on your keyboard."
- feasibility: full (whether localization is re-applied on a live input-source change must be verified, see MENUS-G14)
- priority: P0

**MENUS-G3 — Shortcut reachability probe and "Shortcut diagnostics" window**
- windows: no equivalent. A Windows shortcut that cannot be typed on a layout is simply unusable.
- shortcut: Help › Keyboard Shortcuts › "Diagnose…" (no key)
- mac: Build a hidden `NSMenu` that mirrors every `.character` binding (same key equivalents, target = probe). For every physical key (keycodes 0x00–0x32, keypad 0x41–0x5C) × the 16 ⌃⌥⇧⌘ combinations (skip Esc, see MENUS-G16), create `CGEvent(keyboardEventSource: nil, virtualKey:, keyDown: true)`, set `flags`, wrap it with `NSEvent(cgEvent:)`, call `probeMenu.performKeyEquivalent(with:)` and record the hits. **Measured cost: 795 events in 0.062 s**, so this can run at launch and on every input-source change without a visible delay. Output per binding: `reachable(physicalChords)`, `unreachable`, or `ambiguous` (two bindings share one physical chord). Dead-key characters are detected with `UCKeyTranslate` returning a non-zero `deadKeyState`. The same engine powers a unit-test target (MENUS-G14) that runs on whatever layout the CI machine uses (GitHub macOS runners use U.S.).
- design: The diagnostics window lists every command with the effective shortcut, the physical keys and a status icon (✓, "not typeable on German", "types a character", "taken by macOS", "taken by VoiceOver"). A live "Press a key" field echoes `keyCode`, `characters`, `charactersIgnoringModifiers`, modifiers, the matched command and the system owner, which is useful for support. Unreachable bindings are listed in the Keyboard settings pane with a "Choose another shortcut" action.
- feasibility: full
- priority: P1

---

### 2. Layout-safe bindings (corrections to CMD-520)

**MENUS-G4 — Zoom and "Size all columns to fit" with `+`, `-`, `=` on all layouts**
- windows: Ctrl+wheel changes the icon size (there is no documented Ctrl+Plus zoom in Explorer). "Ctrl+Plus (+)" = resize all columns to fit (numpad + and, on layouts with an unshifted `+`, the main-row key). Ctrl+Minus has no Explorer function.
- shortcut: Zoom In **⌘+** (primary), Zoom Out **⌘−**, Actual Size **⌘0**; Size All Columns to Fit **⌃+** (replaces the CMD-520 `⌃=`). Keypad: ⌘ Num+ / ⌘ Num− / ⌃ Num+ match automatically (measured).
- mac: Primary items use `keyEquivalent "+"` (⌘ or ⌃), because on German, Austrian and German–Standard `+` is a dedicated unshifted key. On US and French `+` is ⇧= (French: the `= +` key right of `:/`), so add a **hidden alternate** item per command with `keyEquivalent "="`, the same mask, `isHidden = true`, `allowsKeyEquivalentWhenHidden = true` (macOS 10.13+) and **`allowsAutomaticKeyEquivalentLocalization = false`**. That way US users can press ⌘= / ⌃= without Shift, and on German the alternate stays on the harmless ⇧⌘0 / ⌃⇧0 instead of being localized to `*`. Swiss German types `+` as ⇧1, so check in the matrix whether AppKit keeps ⌘+ on ⇧⌘1 or remaps it. ⌘− is reachable directly on all four layouts (French: the `- _` key right of `)`).
- design: Menus show "Zoom In ⌘+" and "Size All Columns to Fit ⌃+" on every layout. The US-only hidden alternate never shows. This also resolves the cross-area inconsistency: `views.md` proposes ⌘= / ⌘- and "⌘ + keypad-plus (alias ⌥⌘0)" for Size-to-fit, while `menus.md` proposes ⌘+ and ⌃=. **Adopt ⌘+ / ⌘− / ⌘0 and ⌃+ everywhere.**
- feasibility: full
- priority: P1

**MENUS-G5 — Bracket bindings: Back/Forward and Previous/Next Tab**
- windows: Alt+← / Alt+→ (Back/Forward), Ctrl+Tab / Ctrl+Shift+Tab (tabs). None of them uses brackets.
- shortcut: ⌘[ / ⌘] → German and Austrian **⌘Ö / ⌘Ä** (measured); ⇧⌘[ / ⇧⌘] → **⇧⌘Ö / ⇧⌘Ä** (measured). Swiss German and French: record in the matrix (typed forms: Swiss ⌥⌘5 / ⌥⌘6, French ⌥⇧⌘5 / ⌥⇧⌘ + the `) °` key). Layout-independent alternates that stay: ⌘← / ⌘→ and ⌫ in the file list (responder-level, MENUS-G9), the mouse buttons 4/5, the two-finger swipe, and ⌃⇥ / ⌃⇧⇥ for tabs.
- mac: Register ⇧-bracket bindings as `"["`/`"]"` with `[.command, .shift]`, **never** as `"{"`/`"}"` with `.command` (measured: unreachable on German with localization on). Previous Tab ⌃⇧⇥ is registered as `"\u{19}"` + `[.control, .shift]`; `"\t"` + ⌃⇧ never fires (measured). Do **not** add hidden "typed character" alternates (⌥⌘5/⌥⌘6) for German. They conflict with the VoiceOver-safe Sort By set (MENUS-G17), and ⌘Ö/⌘Ä is the system convention.
- design: The Help › "Coming from Windows" page lists the per-layout keys, for example "German keyboard: Back ⌘Ö, Forward ⌘Ä, previous/next tab ⇧⌘Ö/⇧⌘Ä or ⌃⇥". `tabs.md` TAB-013 already assumed this and is now confirmed for German.
- feasibility: full
- priority: P0

**MENUS-G6 — `.` `/` `?` `\` `` ` `` `<` bindings, the Help shortcut and the window-cycling key**
- windows: n/a (these are Mac-specific bindings: Hidden items, Status bar, Help, Show All Tabs).
- shortcut: Hidden Items **⇧⌘.** (German ⇧⌘. measured; Swiss ⇧⌘. predicted; French: `.` is ⇧; so the physical chord is ⇧⌘; , record in the matrix). Status Bar **⌘/** → German **⌘ß** (measured; ⌘ß is the key that types `ß ?`). Show All Tabs **⇧⌘\\** → German **⇧⌘#**. Help: **F1** (new default in the Windows preset, fn+F1 on Apple keyboards), plus the system "Show Help menu" hotkey. On the test machine that hotkey is stored as `('ß', keycode 0x1B, ⇧⌘)`, that is **⇧⌘ß** on German (symbolic hotkey 98). The app's own "MacExplorer Help ⌘?" item is **unreachable on German** (measured). Keep it for US/ABC and add "MacExplorer Help F1" as a hidden alternate.
- mac: ⌘ + grave accent (⌘\`) and the layout's own window-cycling key are never bound. On the test machine, "Move focus to next window" (symbolic hotkey 27) is `('´', keycode 0x18, ⌘)` = ⌘´, and "Move focus to the window drawer" (51) is ⌥⌘´. AppKit localizes a ⌘ + grave-accent item to ⌘< on German (measured), so neither ⌘< nor ⌘´ nor ⌥⌘´ may be used. The registry reads the actual system chords at runtime (MENUS-G15) instead of hard-coding ⌘ + grave accent.
- design: The Keyboard Shortcuts help window shows "Help: F1 or ⇧⌘ß (German keyboard)". The Finder-compatible preset keeps ⇧⌘. and ⌘/ exactly like Finder.
- feasibility: full
- priority: P1

**MENUS-G7 — Digit-row bindings on AZERTY (⌘1–9 tabs, ⌃⇧1–9 views, ⌃⌘0–7 Group By, ⌃⌥⌘1–7 Sort By)**
- windows: Digit shortcuts are positional (VK_1…VK_9): on French AZERTY, Ctrl+1 = Ctrl + the `& 1` key without Shift, and Ctrl+Shift+1 = Ctrl+Shift + the same key.
- shortcut: unchanged key equivalents. Measured on German: every digit binding fires on the physical digit key (including ⌃⇧1…⌃⇧9, although ⌃⇧1 types `!`). Layout data measured for French: plain and ⌘ digit keys type `& é " ' ( § è ! ç à`, ⇧ types the digits, and ⌃ / ⌃⇧ / ⌃⌘ / ⌃⌥⌘ give digits **except the 6, 9 and 0 keys**, which give the control characters U+001D, U+001C and nothing. Swiss German: all combinations give digits.
- mac: Primary mechanism: character key equivalents `"1"`…`"9"`. Whether AppKit matches ⌘1 on French when the user presses ⌘ + `&` (no Shift, as on Windows) or requires ⇧⌘ + `&` **must be measured** (MENUS-G14). The combinations with 6, 9 and 0 are the most likely to fail. **Fallback (only if the probe reports them unreachable):** a digit-row matcher in an `NSApplication` subclass `sendEvent(_:)` override (or `NSEvent.addLocalMonitorForEvents(matching: .keyDown)`). It maps `keyCode` ∈ {0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19, 0x1D} plus the exact modifier mask to the binding. It runs before the menu, never while a text view has marked text, and only for bindings whose probe result is "unreachable". This reproduces the Windows positional behaviour.
- design: A French user presses ⌘ + the key labelled `& 1` for tab 1, exactly as on Windows. The menu shows "⌘1". If the fallback is active, the settings pane marks the binding "works by key position on AZERTY".
- feasibility: full (the fallback is needed only if AppKit does not already do this)
- priority: P0

---

### 3. Text focus, Option characters, dead keys and input methods

**MENUS-G8 — Option-produced characters must stay typeable (⌥L `@`, ⌥5 `[`, ⌥7 `|`, ⌥N `~`, Swiss ⌥G `@`, German–Standard ⌥Q `@`)**
- windows: On German Windows AltGr = Ctrl+Alt. Any Ctrl+Alt+letter hotkey therefore swallows AltGr characters (AltGr+Q = `@`, AltGr+E = `€`, AltGr+7 = `{`), which is a well-known Windows pitfall. Explorer itself defines no Ctrl+Alt shortcuts.
- shortcut: rule: **no default binding may be ⌥-only, ⇧⌥-only, ⇧-only or unmodified on a printable key**. The only ⌥-only defaults, ⌥Space (toggle focused item), ⌥+arrows (move focus) and ⌥↩ (Properties), are responder-level keys of the file list (MENUS-G9) and never menu key equivalents. Layout data (measured): German ⌥L `@`, ⌥5 `[`, ⌥6 `]`, ⌥7 `|`, ⌥⇧7 `\`, ⌥8 `{`, ⌥9 `}`, ⌥N `~` (dead), ⌥E `€`, **⌥Space U+00A0 (no-break space)**. Swiss German ⌥G `@`, ⌥3 `#`, ⌥5/⌥6 brackets, ⌥7 `|`, ⌥⇧7 `\`. French ⌥⇧L `|`, ⌥⇧5 `[`, ⌥5 `{`, ⌥⇧: `\`, ⌥ on the `` ` `` key `@`. German–Standard (DIN 2137) ⌥Q `@`, ⌥8/⌥9 `[ ]`, ⌥7/⌥0 `{ }`, ⌥ß `\`, ⌥+ `~`, ⌥< `|`.
- mac: Measured dispatch:
  1. With an `NSTextField` being edited, menu items with ⌥-only printable equivalents (⌥L, ⌥5, ⌥Space) or unmodified ones (`x`) did **not** fire; the field received `@`, `[`, U+00A0 and `x`.
  2. With a non-text first responder that passes `keyDown` to `super`, the same menu items **did** fire after the view had seen the key.

  Consequences:
  - (a) Type-to-select (CMD-363 / NAV TypeSelectEngine) must consume every printable key, **including ⌥-produced characters**, and must build its buffer from `event.characters`. **`nav.md` currently specifies `event.charactersIgnoringModifiers`, which turns a German ⌥L (`@`) into `l`.** It must also compose dead keys (German `´` + `e` = `é`, French `^` + `e` = `ê`), either via `interpretKeyEvents(_:)` on a hidden `NSTextInputClient` or with `UCKeyTranslate` carrying `deadKeyState` between key events.
  - (b) Any `NSEvent.addLocalMonitorForEvents` handler must return the event unchanged when `window.firstResponder` is an `NSTextView` or conforms to `NSTextInputClient` with `hasMarkedText()` (dead key pending, input method composing).
  - (c) The key recorder refuses global hotkeys without ⌘ or ⌃ (MENUS-G18), and it warns on in-app bindings that `UCKeyTranslate` says produce a printable character on the current layout ("⌥L types @ on your German keyboard; the file list will treat it as typing").
- design: Users can type `@`, `[`, `|`, `~`, `€` in the rename field, address bar, search box and type-to-select on every layout. In help: "Option-letter keys type characters on many keyboards, so MacExplorer never uses them as shortcuts."
- feasibility: full
- priority: P0

**MENUS-G9 — Function keys, arrows, Return and Forward Delete versus text fields (rename, address bar, search)**
- windows: While a rename box, the address bar or the search box is editing, Delete deletes a character (not the file), Home/End/Ctrl+arrows move the caret, F2 does not start another rename, F4 opens the address history, Enter commits and Esc cancels. Explorer's accelerators are suspended while the edit control has focus.
- shortcut: affected CMD-520 keys: ⌦ / ⇧⌦ (Recycle / Delete permanently), ⌘← / ⌘→ (Back / Forward), ⌘↑ (Up), ⌘↓ / ↩ (Open), ⌘↩ / ⌥⌘↩ (Open in New Tab/Window), ⌥↩ (Properties), ⌃↩ (context menu), Home / End / Page Up / Page Down, Space (Quick Look), ⌥Space, ⌫ (Back), F2 / F3 / F4 / F5 / F6 / ⇧F10.
- mac: Measured in a harness with a *non-key* window (partly representative, must be re-verified with a real key window through an XCUITest):
  1. Function-key-class equivalents (⌦, ⇧⌦, ⌘/⌃ + arrows, Home/End, F2, F4) and ⌘↩ / ⌃↩ were delivered to the **menu item instead of the editing text field**. For example, ⌦ fired "Recycle" and left the text unchanged, and ⌘← fired "Back" instead of moving the caret.
  2. **Disabling the item in `validateMenuItem` did not give the key back to the text field.**
  3. Unmodified printable keys, ↩, ⌫, Space and ⌥↩ reached the text field first.

  Design rules that hold whatever the final dispatch order turns out to be:
  - (1) Keys that text editing needs are **responder-level bindings (kind `.responder`)**: ⌦, ⇧⌦, ⌫, ↩, Space, ⌥Space, ⌥/⌘/⇧ + arrows, Home/End/Page Up/Page Down, ⌥↩. They are handled in the file view's `keyDown(with:)`/`doCommand(by:)` (for example `deleteForward:`, `moveToBeginningOfLine:`, `insertNewline:`), so they act only when the file list, tree or tab strip is first responder.
  - (2) To still **show** them in the menu bar (Windows discoverability), set their `keyEquivalent` only while the menu is open: `NSMenuDelegate.menuWillOpen(_:)` sets them and `menuDidClose(_:)` clears them. Menu matching at keystroke time therefore cannot fire. Items are titled "Move to Recycle Bin ⌦" but the key is handled by the view.
  - (3) Real menu equivalents that remain (⌘⌫, F2, F3, F4, F5, ⇧F10, ⌘L, ⌘F …) validate against the editing context. F2 while renaming is a no-op. F4 while the address bar is editing opens the history dropdown (the address controller implements `validateMenuItem` and handles the action itself). ⌘⌫ while editing goes to the field editor; the harness showed the text view taking it first, and the XCUITest must confirm this.
  - (4) The rename field delegate rejects `insertNewlineIgnoringFieldEditor:`, `insertLineBreak:`, `insertTabIgnoringFieldEditor:` and `insertParagraphSeparator:` in `control(_:textView:doCommandBy:)`. The harness showed ⌥↩ inserting a line break into a plain `NSTextField`, and file names must not get newline or tab characters by accident.
- design: Mac users expect ⌦ and ⌘← to edit text in any field. Windows users expect the same (Explorer suspends accelerators while editing). A UI test types ⌦, ⌘←, ⌘→, ⌘↑, Home and F2 into the rename field, the address bar and the search box, and asserts that no file operation or navigation happened.
- feasibility: full
- priority: P0

**MENUS-G10 — Cut/Copy/Paste/Undo must be nil-targeted standard actions**
- windows: Ctrl+X/C/V/Z/A act on text inside edit controls and on files in the list, with the same keys.
- shortcut: ⌘X ⌘C ⌘V ⌘Z ⇧⌘Z ⌘A ⌥⌘V (unchanged)
- mac: Menu items use `target = nil` and the standard selectors `cut(_:)`, `copy(_:)`, `paste(_:)`, `selectAll(_:)`, `undo(_:)`/`redo(_:)` (via `NSUndoManager` / `NSResponder.undoManager`), and `pasteAsMove(_:)`, a custom action implemented only by the file views, for ⌥⌘V. While a field editor is first responder it receives text cut/copy/paste/undo and the file list is not involved. When the file list is first responder, it implements the same selectors for file cut/copy/paste (OPS area). The harness showed that target-bound items (`target = someObject`) fire regardless of focus. Custom-targeted clipboard items are therefore forbidden.
- design: The user's top priority is ⌘X / ⌘V for files, and it must never break ⌘X / ⌘V for text in the rename field or the address bar. The DoD test covers both in one session.
- feasibility: full
- priority: P0

**MENUS-G11 — Input methods, dead keys and marked text**
- windows: IMEs (Japanese, Chinese, Korean) compose inside edit controls, and accelerators still fire outside them.
- shortcut: n/a
- mac: Input-source shortcuts ⌃Space ("Select the previous input source", symbolic hotkey 60) and ⌃⌥Space ("Select next source in Input menu", 61) are never bound. On the test machine both are present but disabled; they are enabled when the user sets them up, so treat them as reserved. Other system-level switchers: the Globe/fn key ("Press 🌐 to change input source") and Caps Lock ("Use Caps Lock to switch to and from ABC"). Neither can be seen or used by apps. IME-specific shortcuts (for example Japanese Kotoeri ⌃⇧J/⌃⇧K/⌃⇧;) act only while that input method is selected and a text client is focused, so they do not collide with list-level bindings. Every list-level binding checks that no text client has marked text. Type-to-select must not start while a dead key is pending (`UCKeyTranslate` `deadKeyState` ≠ 0) and must accept the composed character (MENUS-G8).
- design: This prepares the planned additional UI languages. No binding uses ⌃Space or ⌃⌥Space.
- feasibility: full
- priority: P1

---

### 4. F-keys, fn/Globe and the numeric keypad

**MENUS-G12 — F-key bindings on Mac keyboards (fn/Globe, "Use F1, F2… as standard function keys", Touch Bar)**
- windows: F1 Help, F2 Rename, F3 Search, F4 Address history, F5 Refresh, F6 Cycle focus, F10 Menu, Shift+F10 Context menu, F11 Full screen. On laptops with an Fn-lock, users toggle Fn.
- shortcut: Every F-key command has a non-F-key equivalent in the Windows preset: F1 → Help menu / system ⇧⌘/ (German ⇧⌘ß); F2 → Rename via menu, or ↩ in the Finder preset (Windows preset: optional setting "↩ renames"); F3 → ⌘F; F4 → ⌘L (history: ⌥↓ in the address field); F5 → ⌘R; F6 → ⇥ / ⇧⇥; ⇧F10 → ⌃↩ / secondary click; F11 → ⌃⌘F.
- mac: On Apple keyboards F-keys send media/system functions unless fn/Globe is held or `com.apple.keyboard.fnState` is true (read `UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState")`, global domain, readable without a sandbox; unset = false on the test machine; re-read on `NSApplication.didBecomeActiveNotification`). Apple keyboards also send dedicated keycodes that apps never see as F-keys: Mission Control (0xA0; the system hotkeys list contains 0xA0 with several modifiers), Spotlight/Launchpad (0x83 and others), and the Dictation / Do Not Disturb keys. The system reserves F11 and ⇧F11 (Show Desktop, symbolic hotkeys 36/37), ⌃F1–⌃F8 (keyboard navigation 7–13 and 57), ⌘F5 (VoiceOver, 59) and ⌥⌘F5 (Accessibility shortcuts, 162). None of these is bound. Touch Bar Macs supported by macOS 26 show F-keys while fn is held; optionally provide an `NSTouchBar` with Back, Forward, Up, New Folder, Rename, Quick Look and Recycle (P2).
- design: The Keyboard Shortcuts help window shows "F2 (fn F2)" when `fnState` is false, and plain "F2" when it is true. Tooltips follow the same rule. The onboarding for Windows users explains fn and links to System Settings › Keyboard › Keyboard Shortcuts › Function Keys. This is only a link: the setting is never changed by the app.
- feasibility: full
- priority: P1

**MENUS-G13 — Numpad-only Windows bindings on keyboards without a keypad**
- windows: Navigation pane: Num * expands everything below the selected node, Num + expands and Num − collapses it. Details view: Ctrl+Num + (and, on German, Ctrl + the main-row `+`) sizes all columns to fit. These are VK_MULTIPLY / VK_ADD / VK_SUBTRACT, which are **numpad keys**. The main-row `*` / `+` / `-` go to type-ahead.
- shortcut: Tree: **Num \*** / **Num +** / **Num −** (keyboards with a keypad), and **⌥→** (expand recursively), **→** / **←** on every keyboard. Size to fit: **⌃+** (the main row on German; ⇧= on US, where the hidden ⌃= alternate also works), and **⌃ Num+** (measured to fire the ⌃+ item).
- mac: Identify keypad keys by **`keyCode`** (0x43 `*`, 0x45 `+`, 0x4E `-`, 0x4B `/`, 0x51 `=`, 0x41 `.`/`,`, 0x4C Enter, 0x52–0x5C digits, 0x47 Clear), not by `NSEvent.ModifierFlags.numericPad`, which arrow keys also carry. Implement Num \* / Num + / Num − in the outline view's `keyDown` (responder-level), so main-row `*`, `+` and `-` keep feeding type-to-select (file names such as `-draft.txt` or `+notes.md` are common on Mac). Menu `"+"` equivalents also match keypad `+` (measured), which is wanted for zoom and size-to-fit. When VoiceOver's NumPad Commander is on (toggled with VO-Clear), VoiceOver takes the keypad keys (MENUS-G17).
- design: MacBook and compact Magic Keyboard users get ⌥→ / → / ← and ⌃+, which are documented in the "Coming from Windows" help page next to the Num keys.
- feasibility: full
- priority: P2

---

### 5. Keyboard settings pane and key recorder

**MENUS-G14 — Keyboard layout test matrix (CHECK.md acceptance item)**
- windows: n/a
- shortcut: all bindings
- mac: Two parts.
  - **(a) Automated:** a Swift Testing target `KeymapLayoutTests` runs the MENUS-G3 probe against the real main menu of a launched app (a UI-test host) on the machine's current layout. It asserts: no binding unreachable except the documented ones; no two commands on one physical chord; no binding equal to an enabled system hotkey (MENUS-G15); none uses the VO namespace unless annotated (MENUS-G17).
  - **(b) Manual matrix:** the tester adds the layouts in System Settings › Keyboard › Text Input › Input Sources (U.S. or ABC, German, Swiss German, French), switches with the menu-bar input menu **while the app is running**, and records for each row: the key shown in the menu, the physical keys that fire it (Diagnostics window), and pass/fail.

  The German column is already measured (MENUS-G1), and it must be re-checked on macOS 26 because the measurement ran on macOS 27.0.
- design: **CHECK.md item "Keymap works on US, German, Swiss German and French layouts".** Definition of done: every row below passes on all four layouts. The menu shows the key that fires. The live input-source switch updates menus, tooltips and help without a relaunch. The German column matches the measured values.

| Command (canonical) | U.S./ABC (expected) | German (measured on macOS 27) | Swiss German (typed form, record AppKit) | French AZERTY (typed form, record AppKit) |
|---|---|---|---|---|
| Back ⌘[ / Forward ⌘] | ⌘[ / ⌘] | ⌘Ö / ⌘Ä | typed ⌥⌘5 / ⌥⌘6; record | typed ⌥⇧⌘5 / ⌥⇧⌘ + `) °` key; record |
| Prev/Next Tab ⇧⌘[ / ⇧⌘] | ⇧⌘[ / ⇧⌘] | ⇧⌘Ö / ⇧⌘Ä | record | record |
| Prev/Next Tab ⌃⇧⇥ / ⌃⇥ | same | same | same | same |
| Zoom In ⌘+ | ⌘= (hidden alt) and ⇧⌘= | ⌘+ and ⌘ Num+ | typed ⇧⌘1; record | ⌘= (hidden alt) and ⇧⌘= |
| Zoom Out ⌘− / Actual Size ⌘0 | ⌘− / ⌘0 | ⌘− / ⌘0 | ⌘− / ⌘0 | ⌘− (key right of `)`) / ⌘+`à 0` key: record |
| Size Columns to Fit ⌃+ | ⌃= (hidden alt) | ⌃+ and ⌃ Num+ | typed ⌃⇧1; record | ⌃= (hidden alt) |
| Hidden Items ⇧⌘. | ⇧⌘. | ⇧⌘. | ⇧⌘. | ⇧⌘; (the key that types `.` with ⇧); record |
| Status Bar ⌘/ | ⌘/ | ⌘ß | typed ⇧⌘7; record | typed ⇧⌘: ; record |
| Show All Tabs ⇧⌘\\ | ⇧⌘\\ | ⇧⌘# | typed ⌥⇧⌘7; record | typed ⌥⇧⌘: ; record |
| Help ⌘? / F1 | ⌘? / fn F1 | unreachable / fn F1 (system ⇧⌘ß) | record / fn F1 | typed ⇧⌘, ; record / fn F1 |
| Settings ⌘, | ⌘, | ⌘, | ⌘, | ⌘ + `, ?` key |
| Tabs ⌘1…⌘9 | ⌘1…⌘9 | ⌘1…⌘9 | ⌘1…⌘9 | **record: ⌘+`&` (no ⇧) expected, as on Windows** |
| Views ⌃⇧1…⌃⇧9 | same | same | same | record (6 and 9 are risky) |
| Group By ⌃⌘0…⌃⌘7 | same | same | same | record (0 and 6 are risky) |
| Sort By ⌃⌥⌘1…⌃⌥⌘7 | same | same | same | record (6 is risky) |
| ⌥⌘L Downloads, ⌥⌘C Copy as Path, ⌥⌘V Move Here | same | same | same | same (labelled letters) |
| Recycle ⌘⌫ / ⌦, Delete ⌥⌘⌫ / ⇧⌦ | same | same | same | same |
| Global "new window" ⌃⇧⌘E (MENUS-G18) | physical E | physical E | physical E | physical E |
| Type-to-select `@`, `é`, `ê` (typing a name prefix in the list) | ⇧2 `@`, ⌥E then E `é`, ⌥I then E `ê` | ⌥L `@`, `´` then E `é`, `^` then E `ê` (measured layout data) | ⌥G `@`, `´` via ⌥^ then E, `^` then E | `@` key, `é` key, `^` then E `ê` |

- feasibility: full
- priority: P0

**MENUS-G15 — Runtime detection of system shortcuts (symbolic hotkeys)**
- windows: Windows reserves Win-key combinations, Ctrl+Alt+Del, Alt+Tab and the input-switch hotkeys. Apps learn about conflicts only when `RegisterHotKey` fails.
- shortcut: n/a (conflict engine)
- mac: `CopySymbolicHotKeys(&array)` (HIToolbox, public in the SDK 26.5 header, available since 10.3, not deprecated) returns every system-wide hotkey: `kHISymbolicHotKeyCode`, `kHISymbolicHotKeyModifiers` (Carbon masks: cmdKey 0x100, shiftKey 0x200, optionKey 0x800, controlKey 0x1000, fn 0x20000) and `kHISymbolicHotKeyEnabled`. **Measured: 234 entries on the test machine, with defaults included.** The API does not give IDs or names ("There is currently no way to determine which hotkey … corresponds to a specific dictionary"), so names come from `CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)`. That dictionary is ID → `{enabled, value = {parameters = (ascii, keycode, modifiers)}}` and contains only customised or system-written entries. A built-in ID → name table covers 7–13, 15–26, 27, 28–31, 32–37, 51, 52, 57, 59–65, 79–82, 98, 118–133, 160, 162–164, 175, 184 and the tiling entries. Compare physical chords, using the effective physical chord of each binding from MENUS-G3. Refresh at launch, on `didBecomeActiveNotification` and on input-source change. Classify each binding as:
  - **hard** (system hotkey enabled; the key never reaches the app);
  - **latent** (present but disabled, for example ⌃1–9 desktop switching, ⌃Space, Zoom ⌥⌘8);
  - **unknown owner** (an enabled entry with no known name).

  The test machine has several unknown-owner entries: ⌃⌘S, ⇧⌘F, ⇧⌘7, ⌃⇧⌘7, ⌘⎋, ⇧⌘Space and ⌃⇧⌘Space. Finder itself uses ⌃⌘S (Show Sidebar) and ⇧⌘F (Recents), so unknown-owner entries are only a **soft warning**. Whether they swallow keys must be measured with the real app (CHECK item MENUS-G24).
- design: The settings pane shows a badge on the binding: "macOS: Mission Control › Move right a space (on)", "macOS shortcut, currently off", or "May be reserved by macOS". The pane offers "Open Keyboard Shortcuts…", which opens System Settings › Keyboard; verify the `x-apple.systempreferences:` identifier on macOS 26. The app never writes `com.apple.symbolichotkeys`.
- feasibility: full (the names of unknown entries are partial)
- priority: P1

**MENUS-G16 — Additions to the reserved-combination list of menus.md §17**
- windows: n/a
- shortcut: in addition to the §17 list, never bind:
  - **⌥⇧⌘⎋**: "Force quit the frontmost app". AppKit acts on it **inside the app**; the test process was terminated (SIGTERM) when a synthesized ⌥⇧⌘⎋ was sent to `NSMenu.performKeyEquivalent`.
  - **⌥⌘⎋** (Force Quit window).
  - **⌘⎋** (enabled system hotkey on macOS 27, owner unknown).
  - **⇧⌘6 / ⌃⇧⌘6** (Touch Bar screenshot) and **⇧⌘7 / ⌃⇧⌘7** (enabled on the test machine, owner unknown; this is exactly where German ⌘/ would land without localization).
  - **⇧⌘Space / ⌃⇧⌘Space** (enabled, owner unknown).
  - **⌃↩**: the system "Show contextual menu" hotkey (enabled). Keep it as the context-menu key (same meaning), but implement `accessibilityPerformShowMenu()` on the file list, tree, tabs and breadcrumb, so the system version opens the item's menu at the focused item.
  - **⌘M / ⌥⌘M** (now system hotkeys, Window section).
  - **⌃⌘D** (Look Up), **⌃⌘Space** (emoji), **⌃⌘Q** (Lock Screen).
  - **⌃⌥⌘P** (Full Keyboard Access pass-through mode).
  - **⌥⎋** (Speak Selection).
  - **⌥⌘D** (Dock hiding).
  - the layout's next-window and drawer keys (German test machine: **⌘´**, **⌥⌘´**; AppKit maps ⌘ + grave accent to **⌘<**).
  - the Help search key (**⇧⌘/**, German **⇧⌘ß**).
  - the Accessibility Zoom keys on their physical positions (German: ⌥⌘8, ⌥⌘´ = zoom in, ⌥⌘ß = zoom out, ⌥⌘# = smoothing, plus the keypad ⌥⌘ Num* / Num+ / Num−).
  - ⌃⌥⌘8 (Invert Colors), ⌃⌥⌘. / ⌃⌥⌘, (contrast).
  - the fn/Globe tiling keys.
- mac: A `ReservedChords` table ships with the app, and the runtime list from MENUS-G15 is added to it. The key recorder rejects hard-reserved chords and warns on latent ones.
- design: §17 of `menus.md` should be replaced by "static list + runtime detection". Do not hard-code ⌘ + grave accent: read symbolic hotkey 27 instead.
- feasibility: full
- priority: P0

**MENUS-G17 — VoiceOver: keep default bindings out of the VO namespace (⌃⌥ …)**
- windows: Narrator uses Caps Lock or Insert as the Narrator key, which Explorer shortcuts never use. The analogous Mac rule is to stay out of ⌃⌥.
- shortcut: VO = **⌃⌥ or Caps Lock** (default, Apple guide). While VoiceOver runs, VO + key, VO-⌘ + key, VO-⇧ + key and VO-⌘⇧ + key go to VoiceOver when VoiceOver defines them. Measured collisions with proposed bindings (Apple command lists):
  - **⌃⌥⌘1…⌃⌥⌘7 / ⌃⌥⌘0 Sort By** = VO-⌘-number "Describe hot spot" (VO-⌘⇧-number = hot-spot watching).
  - **⌃⌥⌘E** (the CMD-430 global hotkey) = VO-⌘-E "next misspelled word".
  - **⌃⌥⌘T** (NAV-077/DEV-128 Open in Terminal) = VO-⌘-T "next table".
  - **⌃⌥⌘M** (OPS-017 Move to) = VO-⌘-M "next same-level heading".
  - **⌃⌥⌘C** (OPS-018 Copy to) = VO-⌘-C "next style change".
  - **⌃⌥Space** (SRCH-093 global search) = VO-Space "default action", and also the system input-source hotkey 61.
  - **⌃⌥E** (TAB-031): no VO-E command is listed, but it is in the VO namespace.
  - **⌃⌥ held on drop** (CMD-401 drop menu): not a VO command by itself; keep it, because "Always ask on drop" and right-drag cover VoiceOver users.
  - Other VO-⌘ letters to avoid: B C D E F G H I J K L M O P Q S T U V W X Y, plus VO-⌘-/ , VO-⌘-↩, VO-⌘-Space, VO-⌘-⎋, VO-⌘-= and VO-⌘-[ ].
- mac: Policy: **no default binding contains both ⌃ and ⌥**. The one exception is Sort By ⌃⌥⌘1–7, kept for **Finder parity** (Finder uses the same keys and has the same VoiceOver collision), and it is annotated. Provide a Keyboard settings option **"Avoid VoiceOver keys"**, suggested automatically when `NSWorkspace.shared.isVoiceOverEnabled` is true (KVO-observable, macOS 10.13+). It remaps Sort By to **⌥⌘1…⌥⌘7**; these are free, and ⌥⌘8 is skipped because it is the Zoom toggle. While VoiceOver runs, the help window and tooltips mention **VO-Tab** ("Ignore next keypress": the next key combination goes to the app). Keypad bindings: VoiceOver's NumPad Commander (VO-Clear) takes the keypad. Keyboard Commander (VO-⇧-K, "Option key control") can take ⌥ + key, including the list's ⌥+arrows and ⌥Space. Arrow-key Quick Nav (VO-⇧-Q or ←→ together) takes the arrows, and single-key Quick Nav (VO-Q) takes letters, which disables type-to-select while it is on. All of these are expected VoiceOver behaviour and are documented, not fought.
- design: The Keyboard settings pane shows a "VoiceOver" badge on ⌃⌥ bindings, with the tooltip "While VoiceOver is on, press VO-Tab first". The "Avoid VoiceOver keys" switch lives in the same pane.
- feasibility: full
- priority: P1

**MENUS-G18 — Global "open MacExplorer" hotkey (Win+E) and other global hotkeys: re-checked**
- windows: Win+E opens a new Explorer window from anywhere. It is built into the shell and needs no registration.
- shortcut: **Change the default from ⌃⌥⌘E to ⌃⇧⌘E.** ⌃⌥⌘E is in the VoiceOver namespace (VO-⌘-E). ⌃⇧⌘E is absent from the measured symbolic hotkeys, contains no ⌥ (VoiceOver-safe), and no Apple app is known to use it (verify against Xcode and Safari during implementation). The optional global "Search in MacExplorer" hotkey stays **unassigned by default**, with a suggestion of **⌃⇧⌘F** (absent from the measured list) instead of ⌃⌥Space. This one decision replaces the inconsistent proposals in CMD-430, CMD-339, TAB-031 (⌃⌥E), DEV (⌃⌥⌘E) and SRCH-093 (⌃⌥Space).
- mac: `RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(cmdKey | shiftKey | controlKey), EventHotKeyID(signature:id:), GetApplicationEventTarget(), 0, &ref)`. **Measured on SDK 26.5 / macOS 27: compiles without a deprecation warning, returns noErr, and needs no TCC permission.** The hotkey is **physical** (`kVK_ANSI_E`), so it is the key labelled E on QWERTZ, AZERTY and QWERTY. The recorder displays it with `UCKeyTranslate`, for example "⌃⇧⌘E" everywhere, or ⌃⇧⌘A on AZERTY for kVK_ANSI_Q. With `kEventHotKeyExclusive`, `eventHotKeyExistsErr` means another app owns the chord: show "Taken by another app" in settings. Validation: global hotkeys must contain ⌘ or ⌃ (MENUS-G8), must not be a MENUS-G15 hard or latent entry, must not be VO namespace, and must not equal any in-app binding. The app must be running (login item, CMD-430).
- design: Settings › General › "Shortcut to open a new MacExplorer window: ⌃⇧⌘E", on by default in the Windows preset and shown in onboarding, with a recorder and an off switch.
- feasibility: partial (the app must be running)
- priority: P1

**MENUS-G19 — Mission Control, Spaces and window tiling versus the view, group and navigation bindings**
- windows: Win+Ctrl+←/→ switch virtual desktops, and Win+arrows snap windows. Explorer's own Ctrl+Shift+1…8 (views) and Ctrl+1…9 (tabs) never collide with them.
- shortcut: Reserved by the system (measured, all enabled): **⌃↑** Mission Control, **⌃↓** Application windows, **⌃← / ⌃→** Move a space, the ⌃⇧ variants of the four arrows, fn/Globe+⌃ tiling (fill F, centre C, return R, arrows) and fn+⌃⇧ / fn+⌃⌥⇧ arrows. **Latent**: ⌃1…⌃9 / ⌃0 "Switch to Desktop n" and ⌃⌥1…⌃⌥6 (plus the ⌃ keypad digits). Present but **disabled by default** on the test machine, but commonly enabled by power users. Result for the proposed keys:
  - ⌃⇧1–9 (views): free.
  - ⌃⌘0–7 (Group By): free.
  - ⌃⌘↑ / ⌃⌘← / ⌃⌘→: free.
  - ⌥+arrows (focus move): free.
  - ⌘1–9 (tabs): free.
  - ⌃ + digit: never used.
- mac: Checked through MENUS-G15 at runtime. **Cross-area conflict found:** `views.md` assigns view modes to **⌃⌘1…⌃⌘8**, while `menus.md` CMD-520 assigns them to **⌃⇧1…⌃⇧9** and uses **⌃⌘0…⌃⌘7 for Group By** (Finder parity). The same chord cannot mean both. **Resolution: views = ⌃⇧1…⌃⇧9.** On every Mac keyboard ⌃ sits where Ctrl sits on a PC, so this is Windows' literal Ctrl+Shift+digit, and it is free of system, VoiceOver and screenshot conflicts. Group By = ⌃⌘0…⌃⌘7, and Sort By = ⌃⌥⌘1…⌃⌥⌘7 (MENUS-G17 annotation), with Sort By capped at 7 because ⌃⌥⌘8 is Invert Colors. `views.md` VIEW entries and its menu sketch must be updated.
- design: The PLAN uses one binding table (MENUS-G23) as the only source of truth.
- feasibility: full
- priority: P0

**MENUS-G20 — Full Keyboard Access (Accessibility) and "Keyboard navigation"**
- windows: Tab/Shift+Tab/F6 move focus. The Space bar toggles check boxes. Windows has no separate keyboard-access mode.
- shortcut: Full Keyboard Access (System Settings › Accessibility › Motor › Keyboard) uses:
  - Tab / ⇧Tab for the next and previous element;
  - **Space to "select an item"**;
  - arrows inside groups;
  - **⌃⇥ / ⌃⇧⇥ to move between items/groups**;
  - **Tab as a command prefix** (Tab-F search, Tab-H help);
  - fn-⌃F2 menu bar, fn-A Dock;
  - **pass-through mode ⌃⌥⌘P**.

  Collisions: ⌃⇥ / ⌃⇧⇥ (tab switching), Space (Quick Look) and Tab (F6/Tab focus cycling). Alternates that stay free: ⇧⌘] / ⇧⌘[ (German ⇧⌘Ä / ⇧⌘Ö) for tabs, and the File › Quick Look menu item.
- mac: `NSApp.isFullKeyboardAccessEnabled` reflects only System Settings › Keyboard › **Keyboard navigation** (the header says it "isn't necessarily reflective of the separate accessibility setting named 'Full Keyboard Access'"; `AppleKeyboardUIMode` = 2 on the test machine). There is no public API for the Accessibility Full Keyboard Access state, so do not branch on it. Instead, make every control reachable and every command available through a menu item. Verify with FKA on (CHECK item) whether Space still reaches the list's Quick Look and whether ⌃⇥ still switches tabs. If FKA takes Space, the Finder-compatible binding ⌘Y = Quick Look can be enabled in the Windows preset through the "Redo on ⌘Y" switch (default on).
- design: The key-view loop (F6/Tab) is explicit (`nextKeyView`) and matches the FKA focus order: navigation pane → address bar → command bar → file list → details/preview pane → search. Focus rings are drawn with `focusRingType = .default` everywhere.
- feasibility: partial (the FKA state cannot be read)
- priority: P1

**MENUS-G21 — Screenshot shortcuts versus Windows Ctrl+Shift+digit**
- windows: Ctrl+Shift+1…8 switch views, and PrtScn / Win+Shift+S take screenshots.
- shortcut: Measured enabled: ⇧⌘3, ⌃⇧⌘3, ⇧⌘4, ⌃⇧⌘4, ⇧⌘5 (and ⌃⇧⌘5), ⇧⌘6, ⌃⇧⌘6, and on the test machine also ⇧⌘7, ⌃⇧⌘7. These are physical-key hotkeys (keycodes 0x14, 0x15, 0x17, 0x16, 0x1A), so they sit on the same keys on every layout, for example ⇧⌘ + the `3 §` key on German. Rule: **no ⇧⌘ + digit and no ⌃⇧⌘ + digit binding at all**. This is why the views use ⌃⇧ + digit. ⇧⌘1 / ⇧⌘2 / ⇧⌘8 / ⇧⌘9 are also left unused, to keep the rule simple and future-proof.
- mac: The MENUS-G15 runtime check covers user-changed screenshot keys.
- design: The "Coming from Windows" help says "Views: ⌃⇧1…⌃⇧9 (the Control key, as on Windows). ⇧⌘3/4/5 stay screenshots."
- feasibility: full
- priority: P0

**MENUS-G22 — Services shortcuts and user App Shortcuts (NSUserKeyEquivalents)**
- windows: n/a (shell extensions have no global keys, except for shortcut files with a "Shortcut key").
- shortcut: Services shortcuts (Services menu, for example Safari "Search With Google" ⇧⌘L, Stickies "Make New Sticky Note" ⇧⌘Y, and the Terminal man-page services) are **overridden inside our app by our own key equivalents**: an app's menu key equivalent takes precedence, as in Finder, which also uses ⇧⌘L and ⇧⌘A. This is accepted. User-defined App Shortcuts (System Settings › Keyboard › Keyboard Shortcuts › App Shortcuts) override our menu items **by menu title**.
- mac: Read `NSMenuItem.userKeyEquivalent` (and respect `NSMenuItem.usesUserKeyEquivalents`) when building the effective-shortcut table (MENUS-G2), so tooltips and help show the user's override. Because App Shortcuts match **localized titles**, a user override defined while the UI is German stops working if the app language changes to English. The help page documents this, and the settings pane says "Overridden in System Settings (App Shortcuts)".
- design: The registry is the app's own editor. App Shortcuts are shown as read-only and marked "set by macOS".
- feasibility: full
- priority: P2

---

### 6. Consolidated changes and acceptance checks

**MENUS-G23 — Corrected default bindings (delta to CMD-520 and the other areas)**
- windows: see the individual entries.
- shortcut:

| Command | Previous proposal(s) | New default | Reason |
|---|---|---|---|
| Size All Columns to Fit | ⌃= (CMD-520); "⌘ + keypad-plus, alias ⌥⌘0" (views.md) | **⌃+** (+ hidden ⌃= for US, localization off) | German ⌃= localizes to ⌃* (measured); ⌃+ fires on ⌃+ and ⌃ Num+ = Windows Ctrl+Plus |
| Zoom In / Out | ⌘+ / ⌘− (CMD-520); ⌘= / ⌘- (views.md) | **⌘+** (+ hidden ⌘= for US) / **⌘−** / ⌘0 | One mapping on all layouts |
| View modes | ⌃⇧1…9 (CMD-520); ⌃⌘1…8 (views.md) | **⌃⇧1…⌃⇧9** | ⌃⌘digits are Group By; ⌃⇧ = the literal Windows Ctrl+Shift |
| Group By | ⌃⌘0…7 | unchanged | Finder parity, no system/VO conflict |
| Sort By | ⌃⌥⌘1…7 (CMD-520); ⌃⌥⌘1…9 (views.md) | **⌃⌥⌘1…⌃⌥⌘7**, VoiceOver-annotated; option ⌥⌘1…⌥⌘7 | ⌃⌥⌘8 = Invert Colors; VO-⌘-number |
| Previous Tab ⌃⇧⇥ | "\t" + ⌃⇧ | **"\u{19}"** + ⌃⇧ | "\t" never fires (measured) |
| Previous/Next Tab ⇧⌘[ ] | (any encoding) | `"["`/`"]"` + ⇧⌘ | `{ }` unreachable on German (measured) |
| Recycle / Delete permanently via ⌦ / ⇧⌦, Back/Forward via ⌘←/⌘→ and ⌫, Open via ↩, Home/End, Space, ⌥Space, ⌥↩ | menu key equivalents | **responder-level** keys; menu shows them only while open | Text fields must keep these keys (MENUS-G9) |
| Help | ⌘? / F1 | ⌘? (US) + **F1** hidden alternate; the system ⇧⌘/ (German ⇧⌘ß) | ⌘? unreachable on German (measured) |
| Global new window (Win+E) | ⌃⌥⌘E (CMD-430, DEV); ⌃⌥E (TAB-031) | **⌃⇧⌘E** | VO-⌘-E; ⌃⌥ namespace |
| Global search | ⌃⌥Space (SRCH-093) | unassigned (suggest **⌃⇧⌘F**) | VO-Space and input-source hotkey 61 |
| Open in Terminal | ⌃⌥⌘T (NAV-077, DEV-128) | unassigned (suggest **⌃⇧⌘T**) | VO-⌘-T |
| Move To / Copy To | ⌃⌥⌘M / ⌃⌥⌘C (OPS-017/018) | unassigned (suggest **⌃⇧⌘M / ⌃⇧⌘C**) | VO-⌘-M / VO-⌘-C |
| New Text Document | ⌃⌥⌘N (CMD-002 note) | unassigned (suggest ⌃⇧⌘N) | ⌃⌥ namespace |
| Type-to-select input | `charactersIgnoringModifiers` (nav.md) | `characters` + dead-key composition | ⌥L `@` would become `l` (MENUS-G8) |

- mac: The `KeyBindings.json` presets (Windows, Finder-compatible) are regenerated from this table, and one unit test asserts that no two commands share an effective chord on the CI layout.
- design: A second inconsistency, outside the scope of these gaps and noticed while cross-checking, should be settled in PLAN.md: Details Pane is ⌥⌘I in CMD-520 but "⌥⇧⌘P" in the views.md menu sketch.
- feasibility: full
- priority: P0

**MENUS-G24 — CHECK.md acceptance item: system and assistive-technology collision matrix**
- windows: n/a
- shortcut: all bindings
- mac: The tester runs the release build with a real key window (the harness results of MENUS-G9 must be confirmed there) and checks every row:

| Situation | Steps | Expected |
|---|---|---|
| Default macOS settings | Press every binding of the Windows preset | Each fires its command. None triggers Mission Control, a screenshot, input switching, Spotlight or Force Quit. |
| ⌃1–9 desktops enabled | Enable "Switch to Desktop 1…9" in System Settings, press ⌃⇧1, ⌃⌘1, ⌘1 | View / Group By / Tab change; no desktop switch. The settings pane shows no conflict for them. |
| Input sources ⌃Space / ⌃⌥Space enabled | Add a second input source, press them | The input source changes; MacExplorer does nothing. No binding shows a conflict. |
| VoiceOver on (⌘F5) | Press ⌃⌥⌘1, then VO-Tab ⌃⌥⌘1 | The first is taken by VoiceOver (Describe hot spot); the second sorts by Name. The "VoiceOver" badges appear, and "Avoid VoiceOver keys" is offered and remaps Sort By to ⌥⌘1…7. |
| VoiceOver on, global hotkey | Press ⌃⇧⌘E from another app | A new MacExplorer window opens; VoiceOver is unaffected. |
| Full Keyboard Access on | Tab into the file list; press Space, ⌃⇥, ⇧⌘] (German ⇧⌘Ä) | The result is recorded. Quick Look works via Space or the documented fallback, and tabs switch via ⇧⌘] even if FKA takes ⌃⇥. |
| Editing rename / address / search field | Press ⌦, ⇧⌦, ⌘←, ⌘→, ⌘↑, ⌘↓, Home, End, ⌘⌫, F2, F4, ⌘C, ⌘V, ⌘X, ⌘Z | Only text editing happens (F4 opens the address history). No file is recycled, deleted, opened or navigated. |
| File list focused | ⌘X then ⌘V in another folder; ⌘C / ⌘V; ⌥⌘V | Move and copy of files (OPS area), with the Windows cut marker. |
| Unknown-owner system entries (⌃⌘S, ⇧⌘F) | Press them in MacExplorer | The Navigation pane toggles / Recents opens. If they do not, move the binding and record it. |
| ⌥⇧⌘⎋ and ⌥⌘⎋ | (not pressed; review only) | No binding and no recorder assignment is possible. |
| fn state | Toggle "Use F1, F2… as standard function keys" | The help and tooltips switch between "fn F2" and "F2" after reactivation. |
| Keyboard without a keypad | Use ⌥→, →, ←, ⌃+ | Tree expand-all / expand / collapse and column autosize work. |

- design: **Definition of done:** every row passes on macOS 26 (the minimum OS) and on the newest macOS available at release; the matrix results are attached to the release checklist.
- feasibility: full
- priority: P0

---

### Sources

Fetched and read for this research:

- Apple Developer Documentation, SwiftUI `KeyboardShortcut.Localization` (the German ⌘[ → ⌥⌘5 → ⌘Ö example; the `automatic` / `withoutMirroring` / `custom` options): https://developer.apple.com/tutorials/data/documentation/swiftui/keyboardshortcut/localization-swift.struct.json
- Apple WWDC21 session 10054 "What's new in AppKit" (transcript: automatic localization of menu keyboard shortcuts, ⌘\ on Japanese keyboards, bracket mirroring, `allowsAutomaticKeyEquivalentLocalization`, `allowsAutomaticKeyEquivalentMirroring`, `applicationShouldAutomaticallyLocalizeKeyEquivalents`): https://developer.apple.com/videos/play/wwdc2021/10054/
- Apple VoiceOver User Guide for Mac, table of contents: https://support.apple.com/guide/voiceover/welcome/mac
- Apple VoiceOver User Guide, "General commands" (VO = Control-Option or Caps Lock; VO-Tab ignore next keypress; VO-Clear; VO-Shift-K; VO-Q / VO-Shift-Q): https://support.apple.com/guide/voiceover/general-commands-cpvokys01/mac
- Apple VoiceOver User Guide, "Search commands" (VO-Command-letter list, including E, T, M, C, J, H, L, X): https://support.apple.com/guide/voiceover/search-commands-cpvokys08/mac
- Apple VoiceOver User Guide, "Navigation commands" (VO-Command-number describe hot spot, VO-number, VO-Shift-number, brackets and braces): https://support.apple.com/guide/voiceover/navigation-commands-cpvokys04/mac
- Apple VoiceOver User Guide, "Interaction commands" (VO-Space, VO-Command-Return, VO-Command-Space, VO-Command-Escape, VO-Backslash, VO-Command-Slash): https://support.apple.com/guide/voiceover/interaction-commands-cpvokys07/mac
- Apple VoiceOver User Guide, "Orientation commands": https://support.apple.com/guide/voiceover/orientation-commands-cpvokys03/mac
- Apple VoiceOver User Guide, "Text commands": https://support.apple.com/guide/voiceover/text-commands-cpvokys06/mac
- Apple VoiceOver User Guide, "Web commands" (VO-Command-Y, VO-Command-F, VO-Command-Equals): https://support.apple.com/guide/voiceover/web-commands-vo27972/mac
- Apple VoiceOver User Guide, "Customize key commands and trackpad gestures": https://support.apple.com/guide/voiceover/customize-key-commands-and-trackpad-gestures-vo14096/mac
- Apple VoiceOver User Guide, "Quick Nav": https://support.apple.com/guide/voiceover/quick-nav-vo27943/mac
- Apple Mac User Guide, "Navigate your Mac using Full Keyboard Access" (Tab, Space, Control-Tab, Tab-F, Tab-H, Fn-Control-F2, Fn-A, pass-through Control-Option-Command-P): https://support.apple.com/guide/mac-help/navigate-your-mac-using-full-keyboard-access-mchlc06d1059/mac

Local SDK headers read (Xcode, MacOSX 26.5 SDK):

- `AppKit/NSMenuItem.h`: `allowsAutomaticKeyEquivalentLocalization`, `allowsAutomaticKeyEquivalentMirroring`, `allowsKeyEquivalentWhenHidden`, `userKeyEquivalent`, `usesUserKeyEquivalents`.
- `AppKit/NSApplication.h`: `applicationShouldAutomaticallyLocalizeKeyEquivalents(_:)`, `isFullKeyboardAccessEnabled`.
- `AppKit/NSAccessibility.h`: `NSWorkspace.isVoiceOverEnabled` (KVO).
- `AppKit/NSTextInputContext.h`: `NSTextInputContextKeyboardSelectionDidChangeNotification`.
- `AppKit/NSEvent.h`: modifier flags, `characters(byApplyingModifiers:)`.
- `HIToolbox/CarbonEvents.h`: `CopySymbolicHotKeys`, `kHISymbolicHotKey*`, `RegisterEventHotKey`, `kEventHotKeyExclusive`, `eventHotKeyExistsErr`.
- `HIToolbox/TextInputSources.h`: `kTISNotifySelectedKeyboardInputSourceChanged`.

Measurements (this machine: macOS 27.0 build 26A428, German ISO keyboard). Programs and raw outputs are in `scratchpad/kbtest/`:

- Layout tables: `dump_de.md`, `dump_sw_fr.md`, `dump_other.md`, `dump_us.md`.
- Menu-matching results: `r3_loc.txt` / `r3_noloc.txt`.
- The user's system hotkey preferences: `com.apple.symbolichotkeys`, read-only.
- `CopySymbolicHotKeys` output (`sym`, `sym2`).

Not verified, and to be checked during implementation:

- AppKit's localized results for Swiss German and French.
- Whether localization is re-applied after a live input-source switch.
- Menu versus text-field dispatch with a real key window (the harness used a non-key window).
- The Space and ⌃⇥ behaviour under Full Keyboard Access.
- The owners of the unknown system hotkeys.
- Everything measured on macOS 27 must be re-checked on macOS 26.
