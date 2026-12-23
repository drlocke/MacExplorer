[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.12 Automatic rules

This area covers rules that watch a folder and move, rename, tag or otherwise handle the items in it. File Explorer has nothing comparable, so every entry is a Mac extension. Three principles apply everywhere: the user sees what a rule does before it does it, a rule never deletes anything permanently, and everything a rule changed can be undone. Not included: rules that run while MacExplorer is closed, and rules shared between Macs through a cloud service.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| RULE-001 | Automatic Rules window with the list of rules | P1 | full | ExplorerDialogsUI |
| RULE-002 | What starts a rule | P1 | full | ExplorerModel |
| RULE-003 | A rule as a sentence, with templates | P1 | full | ExplorerDialogsUI |
| RULE-004 | Conditions | P1 | full | ExplorerCore |
| RULE-005 | Actions | P1 | full | ExplorerModel |
| RULE-006 | Taken names and no permanent deletion | P1 | full | ExplorerOperations |
| RULE-007 | Live preview, activity list and Undo | P1 | full | ExplorerModel |
| RULE-008 | New rules are off, existing items only on request | P1 | full | ExplorerModel |
| RULE-009 | Protection against loops | P1 | full | ExplorerCore |
| RULE-010 | Complete files, missing folders and running | P1 | full | ExplorerModel |
| RULE-011 | Export and import | P2 | full | ExplorerModel |
| RULE-012 | Rules by keyboard and with VoiceOver | P1 | full | ExplorerDialogsUI |
| RULE-013 | Free up space in cloud folders | P1 | partial | ExplorerModel |
| RULE-014 | Rules never download cloud-only files | P0 | full | ExplorerModel |

#### 6.12.1 Specification

**RULE-001 · Automatic Rules window with the list of rules** — `P1` · `full` · owner: ExplorerDialogsUI(RulesWindowController) with ExplorerModel(RulesCenter) and ExplorerStores(RulesStore)
- Behaviour:
  - Tools ▸ Automatic Rules opens a window of its own. The list on the left shows each rule with a switch, its name, one plain sentence ("New in Downloads, Kind is PDF: move to Invoices"), and a hint when something is wrong.
  - Rules can be added, duplicated, deleted after a question, and moved up or down. The first rule in the list gets an item first.
  - A rule without a name shows an automatic one ("PDF from Downloads").
- Mac implementation: `tools.automaticRules`; `NSSplitViewController` with a sidebar and SwiftUI views; `rules.json` and `rule-history.json` in Application Support. Unknown fields, conditions and actions of a newer version are kept as they are, and such a rule cannot be turned on.
- Notes: Mac extension; the closest relative is Hazel.

**RULE-002 · What starts a rule** — `P1` · `full` · owner: ExplorerModel(RulesCenter) with ExplorerFileSystem(DirectoryWatcher)
- Behaviour:
  - An item appears in the folder (with or without its subfolders), an item changes, a time is reached (every hour, day or week), the drive with the folder is connected, or only Run Now.
  - A time that passed while the Mac slept or MacExplorer was closed is caught up once.
  - Run Now works for every rule, on or off. It says how many items it will handle and asks first.
- Mac implementation: `DirectoryWatcher.changeSignals`; folders are read half a second after a change; one rule works at a time, in the order of the list.
- Notes: Network volumes send no events and are read once a minute.

**RULE-003 · A rule as a sentence, with templates** — `P1` · `full` · owner: ExplorerDialogsUI(RuleEditorView) with ExplorerCore(RuleTemplate)
- Behaviour:
  - The editor reads as a sentence: "When [an item appears] in the folder [Downloads] and [all of these are true]: [Kind] [is] [PDF], then [move to] [Invoices]". Each part is a menu, field or token; − and + remove and add parts.
  - A new rule starts from an example: sort PDFs, tidy 3D models, archive old downloads, unpack archives, screenshots into month folders, clean up installers, or empty.
  - Create Rule for This Folder… (More Options in the context menu of a folder and of the background) starts with that folder.
  - A rule that is off is saved with each change. A rule that is on goes on as before until Apply Changes; closing the window with unapplied changes asks.
- Mac implementation: `tools.createRuleForFolder`, `RulesWindowModel`, `RuleFlow` (a layout that wraps in narrow windows).
- Notes: None.

**RULE-004 · Conditions** — `P1` · `full` · owner: ExplorerCore(RuleQueryCompiler)
- Behaviour:
  - Name, extension, kind, size, date created, modified, added and last opened (also as an age: "older than 30 days"), tags, text inside, download address, folder path, and "search", which accepts the whole search syntax and so every property.
  - All, any or none of the conditions must be true. Groups can be nested up to three levels.
  - Without a condition the rule applies to every item. A condition that is not filled in never matches.
- Mac implementation: conditions become a `SearchQuery` and are matched by the evaluator, metadata reader and contents reader of the search.
- Notes: Screenshots are recognized by the marker macOS sets, or by the usual English and German file names.

**RULE-005 · Actions** — `P1` · `full` · owner: ExplorerModel(RuleRunner) with ExplorerCore(RulePlanner)
- Behaviour:
  - Move, copy, sort into subfolders (year, month, kind, extension, website …), rename (pattern, replace text, add text, change case), add and remove tags, compress, extract, create an alias, open with an app, move to the Trash, show a notification, run a shortcut, a shell script or an AppleScript.
  - Several actions run in order, each on what the one before left. After a failure the remaining actions do not run.
  - Missing target folders are created. An action with nothing to do (the tag is there already) is left out.
- Mac implementation: each file change is one job of the operations engine; scripts get the path as an argument, never as part of the script text, and are stopped after five minutes.
- Notes: Placeholders never lead out of the target folder. What a script, a shortcut or another app changes cannot be undone by MacExplorer.

**RULE-006 · Taken names and no permanent deletion** — `P1` · `full` · owner: ExplorerOperations(UnattendedJob)
- Behaviour:
  - When the name is taken, both items stay and the new one gets a number: "Report (2).pdf". Optional: skip the item, or replace, where the replaced item goes to the Trash.
  - Rules never delete permanently. On a drive without a Trash, Move to Trash fails with a message, and Replace keeps both.
  - A rule never asks in between and never uses administrator rights. Where an answer is needed (locked or shared items), the item stays and the activity list says so.
- Mac implementation: `UnattendedJob` wraps any operation and answers from the rule's policy; its outcome opens no window, plays no sound and is not on the Undo stack of the app.
- Notes: None.

**RULE-007 · Live preview, activity list and Undo** — `P1` · `full` · owner: ExplorerModel(RulesCenter)
- Behaviour:
  - Below the sentence the editor lists which items match right now and what would happen to each, with new names and folders. The preview changes nothing.
  - Activity lists what was done, when, by which rule and with which result, or why it failed. Undo takes one line back, last step first. The item is then left alone by the rules.
  - The list keeps 500 lines. Clear List and Clear MacExplorer History empty it.
- Mac implementation: preview and run share `RuleScanner` and `RulePlanner`; Undo runs the undo records of the operations.
- Notes: Undo from the Edit menu does not include rules, so it always undoes the user's own last step.

**RULE-008 · New rules are off, existing items only on request** — `P1` · `full` · owner: ExplorerModel(RulesCenter) with ExplorerCore(RuleFolderPolicy)
- Behaviour:
  - New, duplicated and imported rules are off.
  - Turning a rule on affects items that appear from then on. When items match already, a question offers "Also apply to the 5 existing items".
  - System folders, the Library, `/Applications`, a Trash, and the home folder together with its subfolders cannot be watched. System folders cannot be a target either.
- Mac implementation: the date an item was added to its folder decides; where a drive does not record it, the contents of the folder at the time of turning on.
- Notes: iCloud Drive and other cloud folders inside the Library are allowed.

**RULE-009 · Protection against loops** — `P1` · `full` · owner: ExplorerCore(RuleLedger)
- Behaviour:
  - A rule handles the same version of an item once. What a rule makes counts as handled by all rules that had a part in it, so two rules that push an item back and forth stop after one round.
  - A rule that handles the same item more than 5 times (changed items: 60 times) or more than 2,000 new items within 10 minutes pauses itself, says why and shows a notification.
- Mac implementation: `RuleLedger` keeps hashes, no paths; `RuleRateGuard`.
- Notes: None.

**RULE-010 · Complete files, missing folders and running** — `P1` · `full` · owner: ExplorerModel(RulesCenter) with ExplorerCore(RuleReadiness)
- Behaviour:
  - Unfinished downloads (`.crdownload`, `.download`, `.part` …) are left out. A new item is handled when its size and date did not change for 2 seconds, a folder when nothing inside it changed.
  - When the folder or its drive is missing, the rule waits and goes on by itself. Without permission it says where to allow it.
  - Rules run only while MacExplorer is open; the window says so. What appears in the meantime is handled at the next start.
  - Without a rule that is on there is no watcher and no timer.
- Mac implementation: `RuleReadiness`, `RuleSettling`; `RulesCenter.start()` is called only by the production app, never in tests, snapshots or headless modes.
- Notes: A folder with more than 100,000 items is not handled; the rule says so.

**RULE-011 · Export and import** — `P2` · `full` · owner: ExplorerModel(RulesCenter)
- Behaviour:
  - One rule or all rules are written into a JSON file and read back. Imported rules are off.
- Mac implementation: `RuleExport`.
- Notes: Folders are stored as paths and may have to be chosen again on another Mac.

**RULE-012 · Rules by keyboard and with VoiceOver** — `P1` · `full` · owner: ExplorerDialogsUI(RulesWindowController)
- Behaviour:
  - `⌘N` new rule, `⌘D` duplicate, `⌫` delete, `⌥⌘↑` and `⌥⌘↓` move, `⌘S` apply changes. Every control can be reached with `⇥`.
  - Each control has a label that says what it is for; results and moves are announced.
- Mac implementation: standard SwiftUI controls with accessibility labels.
- Notes: None.

**RULE-013 · Free up space in cloud folders** — `P1` · `partial` · owner: ExplorerModel(RulesCenter) with ExplorerSystem(CloudSpaceReclaimer)
- Behaviour:
  - The action "free up space" / „Speicherplatz freigeben“ removes the local copy of a file that is in the cloud. It works only for folders in a cloud; elsewhere the rule says so and cannot be turned on.
  - After an action that brings the item into the cloud (move, copy …), the space is freed once the file is uploaded, whatever the setting of DEV-210 says.
  - The preview names files that would stay and why (not uploaded yet, always kept on this device …). Files that stay leave no line in the activity list.
  - The template "Keep cloud folders lean" frees files not opened for 30 days, once a day.
  - When the cloud refuses, the rule says so; Run Now tries again.
- Mac implementation: `RuleAction.Kind.freeUpSpace`; the conditions of DEV-211; one run writes at most 100 lines into the activity list. A rule that only frees space, on a schedule or by Run Now, looks at files again although it handled them before.
- Notes: partial like DEV-210. There is no Undo: opening the file downloads it again. Older versions show the action as unknown, keep it and do not run the rule.

**RULE-014 · Rules never download cloud-only files** — `P0` · `full` · owner: ExplorerModel(RuleScanner)
- Behaviour:
  - A file that is only in the cloud is left alone by every rule until it is on this Mac. The preview says so.
  - Conditions about the text inside a file are not met by a cloud-only file, neither "contains" nor "does not contain", because its text is not known.
- Mac implementation: `RulePlan.downloadsItem(cloudRoot:)`, `SearchQuery.withoutContents(termsMatchContents:isNegated:)`.
- Notes: before, moving such a file downloaded it without a word, and "does not contain" was true for files nobody had read.
