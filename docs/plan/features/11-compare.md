[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.11 Comparing folders and files

This area covers comparing two folders or two files in a tab, looking through the differences, and copying items from one side to the other. The functional reference is Beyond Compare; File Explorer has nothing comparable, so every entry is a Mac extension. Not included: taking over single lines, editing inside the comparison, and comparing three versions.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| CMP-001 | Comparison tab for two folders or two files | P1 | full | ExplorerModel |
| CMP-002 | Folder comparison: two trees side by side | P1 | full | ExplorerBrowserUI |
| CMP-003 | States of a pair | P1 | full | ExplorerCore |
| CMP-004 | Filters with counts | P1 | full | ExplorerBrowserUI |
| CMP-005 | Content comparison with progress and cancel | P1 | full | ExplorerFileSystem |
| CMP-006 | Text comparison with aligned lines | P1 | full | ExplorerBrowserUI |
| CMP-007 | Comparison options | P1 | full | ExplorerCommands |
| CMP-008 | Copy to the other side with a preview | P1 | full | ExplorerDialogsUI |
| CMP-009 | Image comparison | P1 | full | ExplorerBrowserUI |
| CMP-010 | Byte comparison of other files | P1 | full | ExplorerBrowserUI |
| CMP-011 | Ways to start a comparison | P1 | full | ExplorerCommands |
| CMP-012 | Differences and copying by keyboard | P1 | full | ExplorerCommands |
| CMP-013 | Comparisons with VoiceOver | P1 | full | ExplorerBrowserUI |

#### 6.11.1 Specification

**CMP-001 · Comparison tab for two folders or two files** — `P1` · `full` · owner: ExplorerModel(ComparisonModel) with ExplorerCore(ComparisonRequest)
- Behaviour:
  - A comparison is a location of its own and opens in a tab of its own, titled "Project ↔ Backup". The breadcrumb reads "Comparison: Project ↔ Backup › Texts › Offer.md".
  - Opening a pair of files inside a folder comparison shows the file comparison in the same tab. Up and Back return to the folders with their open folders, filters and selection.
  - Swap Sides exchanges left and right. Duplicating, moving and reopening the tab and the session restore keep the comparison.
  - A folder against a file, or an item that no longer exists, shows an error page with the reason and Try Again.
- Mac implementation: `Location.comparison(ComparisonRequest)` with the two roots and the path inside them; `TabModel.comparison` holds the `ComparisonModel`; `compare.swapSides`.
- Notes: Mac extension; File Explorer has no comparison. Changes by other programs appear after Refresh; changes by MacExplorer's own operations appear at once.

**CMP-002 · Folder comparison: two trees side by side** — `P1` · `full` · owner: ExplorerBrowserUI(ComparisonFolderController) with ExplorerFileSystem(FolderComparer)
- Behaviour:
  - Both trees are aligned by relative path. Each row has name, size and date modified of the left item, a symbol for the state, and the same columns of the right item. A missing item leaves a gray gap.
  - Names pair exactly first, then without regard to case. Folders with differences are open at the start, equal folders are closed.
  - `.DS_Store` and the like are left out. Hidden items are included unless the option is off (CMP-007). Symbolic links are compared by their target and never followed.
  - When a side gets narrow, the date column disappears first, then the size.
  - Double-click or `↩` opens a file pair or toggles a folder. The context menu copies, opens either item and shows it in a new tab.
- Mac implementation: `FolderComparer` lists both trees on dispatch queues; `ComparisonFolderController` is a table view with its own row views.
- Notes: The column widths follow the window and cannot be dragged. Icons are those of the file type, not of the single file.

**CMP-003 · States of a pair** — `P1` · `full` · owner: ExplorerCore(ComparisonTree)
- Behaviour:
  - States: same, different, left newer, right newer, only left, only right, not readable. A folder is different as soon as something inside it differs.
  - Equal contents count as the same even when the dates differ. Dates within 2 seconds count as equal (FAT and network volumes).
  - Different pairs are orange and the newer date is emphasized, items on one side have the accent colour, equal pairs a gray `=`. Every state also has its own symbol.
  - A pair that was compared only by size and date has a symbol of its own until its contents are known.
- Mac implementation: `ComparisonTree` in Core, colours from the `Theme` comparison tokens (contrast checked in light, dark and increased contrast).
- Notes: None.

**CMP-004 · Filters with counts** — `P1` · `full` · owner: ExplorerBrowserUI(ComparisonFilterBar) with ExplorerCore(ComparisonFilter)
- Behaviour:
  - A row of chips above the trees: All, Different, Left Newer, Right Newer, Only Left, Only Right, Same, and Not Readable when there are such pairs. Each shows its count.
  - Several filters can be on at once. Parents of matching pairs stay visible. A selection that a filter hides is dropped, so an action never reaches hidden pairs.
- Mac implementation: `ComparisonFilter` in Core, `ComparisonFilterBar` in BrowserUI; the chips wrap when the window is narrow.
- Notes: None.

**CMP-005 · Content comparison with progress and cancel** — `P1` · `full` · owner: ExplorerFileSystem(FolderComparer)
- Behaviour:
  - Different sizes decide at once. Files of the same size are read and compared until the first difference; the trees are usable meanwhile.
  - The status bar shows "Comparing contents: 84 of 119" with a progress bar and a Stop button. `⌘.` stops too. What was not compared keeps the mark of a comparison by size and date.
  - A second run reads only files whose size or date changed.
  - Files that are only in the cloud are not downloaded for a folder comparison; they stay compared by size and date.
  - A file or folder that cannot be read is reported and never counted as the same.
- Mac implementation: Four readers on dispatch queues with 1 MB blocks, results streamed in batches; ending the stream ends the work.
- Notes: None.

**CMP-006 · Text comparison with aligned lines** — `P1` · `full` · owner: ExplorerBrowserUI(ComparisonTextController) with ExplorerCore(TextComparison)
- Behaviour:
  - Both texts stand side by side with aligned lines and line numbers. Changed lines are tinted and the changed parts inside them highlighted; a missing line leaves a gray gap.
  - The header shows date, size, encoding and line endings of each file. A ruler at the right edge shows where the differences are; a click jumps there.
  - The status bar summarizes "3 differences – 1 changed, 1 only on the left, 1 only on the right".
  - The text of a side can be copied from the context menu.
- Mac implementation: Myers' algorithm on lines, then on words of changed lines (`SequenceAlignment`, `TextComparison`).
- Notes: The comparison never edits a file. Texts over 10 MB are compared byte by byte (CMP-010).

**CMP-007 · Comparison options** — `P1` · `full` · owner: ExplorerCommands(CompareCommands)
- Behaviour:
  - Ignore White Space, Ignore Case and Ignore Line Endings (on by default) apply to texts at once, without reading the files again.
  - Compare Hidden Items (on by default) starts the folder comparison again.
  - When only ignored differences remain, the result says that the files are not identical.
- Mac implementation: `compare.ignoreWhitespace`, `compare.ignoreCase`, `compare.ignoreLineEndings`, `compare.includeHiddenItems`; settings `ui.comparison.*` (Appendix B §B.3.1).
- Notes: The text options do not change the states of a folder comparison, which compares the bytes of the files.

**CMP-008 · Copy to the other side with a preview** — `P1` · `full` · owner: ExplorerDialogsUI(ComparisonCopySheet) with ExplorerCommands(CompareCommands) and ExplorerOperations(CopyJob)
- Behaviour:
  - Copy to Left and Copy to Right copy the selected pairs, in a file comparison the file. Equal pairs are skipped, missing parent folders are created. A selected folder includes everything below it that the filters show.
  - The preview "Copy 5 items to the right?" lists each change with its size: new, replaces older file, or, in red, replaces newer file. It appears whenever several items are copied or something is replaced.
  - A folder that stands against a file is left out, and the preview says so.
  - Replaced files go to the Trash; Undo brings them back. A file that changed after the preview is asked about with the normal conflict dialog.
- Mac implementation: `ComparisonCopyPlan` in Core; the copy runs as a normal operation whose approved replacements are checked by size and date before each file.
- Notes: Nothing is ever deleted to make two folders equal.

**CMP-009 · Image comparison** — `P1` · `full` · owner: ExplorerBrowserUI(ComparisonImageView)
- Behaviour:
  - Two images are shown side by side with their dimensions, or on top of each other with a slider that fades from the left to the right one.
  - The result tells whether the files are the same.
- Mac implementation: ImageIO, decoded off the main thread at the size of the display.
- Notes: Pixels are not compared: two files with the same picture but other metadata count as different.

**CMP-010 · Byte comparison of other files** — `P1` · `full` · owner: ExplorerBrowserUI(ComparisonByteController) with ExplorerFileSystem(FileContents)
- Behaviour:
  - Files that are neither texts nor images are compared byte by byte. The result comes first: the same or different, the first differing place, the number of differing bytes and which file is longer.
  - Below it the differing rows are listed with 16 bytes for each side, as numbers and characters.
- Mac implementation: `FileContents` reads both files in blocks and keeps a limited number of rows but counts every byte.
- Notes: The bytes are compared by position. After an inserted byte everything that follows counts as different.

**CMP-011 · Ways to start a comparison** — `P1` · `full` · owner: ExplorerCommands(CompareCommands)
- Behaviour:
  - Two selected folders or two selected files: Compare in the context menu, or Tools ▸ Compare.
  - Items in different places: Remember for Comparison on the first, then "Compare with “Name”" on the second.
  - Two open tabs: Compare with Tab ▸ in the menu of a tab, of a folder background and in Tools ▸ Compare lists the folders of the other tabs, also the second folder of a split tab.
  - A folder and a file cannot be compared; the command says so.
- Mac implementation: `compare.selection`, `compare.remember`, `compare.withRemembered`, `compare.withTab`; `AppModel.rememberedForComparison`.
- Notes: The remembered item is kept until MacExplorer quits. Aliases, and items in archives and in the Trash, cannot be compared.

**CMP-012 · Differences and copying by keyboard** — `P1` · `full` · owner: ExplorerCommands(CompareCommands) with ExplorerModel(ComparisonModel)
- Behaviour:
  - `⌥⌘↓` and `⌥⌘↑` go to the next and previous difference, in a folder comparison to the next pair that differs; closed folders open on the way. The command bar counts "Difference 1 of 3".
  - `⌥⌘←` and `⌥⌘→` copy to the left and to the right.
  - Arrow keys, `⇧` with arrow keys, Home, End and Page keys select pairs, `←` and `→` close and open folders, `↩` opens a pair, `⌘A` selects all shown pairs.
- Mac implementation: `compare.nextDifference`, `compare.previousDifference`, `compare.copyToLeft`, `compare.copyToRight`; both keyboard presets.
- Notes: None.

**CMP-013 · Comparisons with VoiceOver** — `P1` · `full` · owner: ExplorerBrowserUI(Comparison)
- Behaviour:
  - Each pair is read as one sentence: name, state, then size and date of the left and the right item. Each line of a text is read with its number, its state and both versions.
  - Filters, header, ruler, image slider and the arrangement of the images have names and values. The end of a comparison and each jump to a difference are announced.
- Mac implementation: Accessibility labels of the rows; announcements through the announcement service (A11Y-G020).
- Notes: None.
