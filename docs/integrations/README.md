# Integrations: Alfred, Raycast, Keyboard Maestro, Terminal

Ready-to-use recipes for pointing launchers and automation tools at MacExplorer. Every example uses one of MacExplorer's documented entry points; they are described in detail in the user guide chapter [Automation](../guide/13-automation.md).

| Entry point | Used by these recipes for |
|---|---|
| `open -b de.macexplorer.MacExplorer PATH` | Opening folders (folders open in a tab, files are shown in their folder) |
| `macexplorer://search?q=…&scope=…` | Searching |
| AppleScript `insertion location` and `selection` | Reading the current folder and the selected items |
| Shortcuts actions *Get Current Folder* and *Get Selected Items* | The same without AppleScript |
| `mxopen` (optional, `make install-cli`) | Opening from Terminal with extra options |

## Files in this folder

| File | What it is |
|---|---|
| [`macexplorer.zsh`](macexplorer.zsh) | Shell functions for Terminal: `mx`, `cdx`, `mxsel`, `mxsearch` |
| [`raycast/open-in-macexplorer.sh`](raycast/open-in-macexplorer.sh) | Raycast Script Command "Open in MacExplorer" |
| [`raycast/macexplorer-get-selection.sh`](raycast/macexplorer-get-selection.sh) | Raycast Script Command "MacExplorer: Get Selection" (copies the selected paths) |
| [`raycast/search-in-macexplorer.sh`](raycast/search-in-macexplorer.sh) | Raycast Script Command "Search in MacExplorer" |
| [`alfred/open-in-macexplorer.zsh`](alfred/open-in-macexplorer.zsh) | Script for an Alfred Run Script action: open a folder |
| [`alfred/search-in-macexplorer.zsh`](alfred/search-in-macexplorer.zsh) | Script for an Alfred Run Script action: search |
| [`applescript/front-folder.applescript`](applescript/front-folder.applescript) | Returns the folder of the front MacExplorer window |
| [`applescript/selection.applescript`](applescript/selection.applescript) | Returns the selected items' paths, one per line |

## Before you start

- **Install MacExplorer in the Applications folder**, so that macOS finds it by its identifier `de.macexplorer.MacExplorer`.
- **Allow automation.** Recipes that read the current folder or the selection use AppleScript. The first time, macOS asks whether the tool (Raycast, Alfred, Keyboard Maestro, Terminal…) may control MacExplorer. Answer **Allow**; you can change it later in **System Settings ▸ Privacy & Security ▸ Automation**.
- **Choose free hot keys.** While MacExplorer is running, macOS gives its global shortcut (⌥⌘E by default, set in **MacExplorer ▸ Settings… ▸ General ▸ Global shortcuts**) to MacExplorer in every app, so a launcher or macro hot key on the same keys never fires. You don't need a recipe to open a new MacExplorer window: ⌥⌘E does that.
- **Use full paths in launchers.** Launchers run scripts with a short `PATH` that usually doesn't include `/usr/local/bin`. The recipes therefore use `open`, `osascript` and `pbcopy`, which are always available; if you call `mxopen`, write `/usr/local/bin/mxopen`.

## Alfred

Alfred workflows need the Alfred Powerpack. The recipes are described step by step, so you can build them in a minute and keep full control over keywords and hot keys.

### "Open in MacExplorer"

1. Open **Alfred Preferences ▸ Workflows**, click **+** and choose **Blank Workflow**. Name it "MacExplorer".
2. Right-click the canvas and choose **Inputs ▸ File Filter**. Set the keyword to `mx` and the title to "Open in MacExplorer". Drag any folder into the **File Types** list so that only folders are offered (with files allowed too, a file is shown in its folder).
3. Right-click the canvas and choose **Actions ▸ Run Script**. Set **Language** to `/bin/zsh` and the input to **with input as argv**. Paste the contents of [`alfred/open-in-macexplorer.zsh`](alfred/open-in-macexplorer.zsh) as the script.
4. Connect the File Filter to the Run Script action.

Type `mx docu` in Alfred and press ↩ Return to open Documents in MacExplorer.

**Optional: a file action.** Add **Triggers ▸ File Action** named "Open in MacExplorer" (accepting files and folders) and connect it to the same Run Script action. "Open in MacExplorer" then appears in Alfred's action panel for every file result (→ on a result).

### "Search in MacExplorer"

1. In the same workflow, add **Inputs ▸ Keyword** with the keyword `mxs`, **Argument Required** and the title "Search in MacExplorer".
2. Add **Actions ▸ Run Script** (`/bin/zsh`, **with input as argv**) with the contents of [`alfred/search-in-macexplorer.zsh`](alfred/search-in-macexplorer.zsh). The script searches your home folder and its subfolders; change `scope=$HOME` in it to another folder path, or to `thisMac` for the whole Mac, if you like.
3. Connect the keyword to the action.

Type `mxs kind:picture beach` and press ↩ Return; MacExplorer opens a tab with the results.

## Raycast

1. Copy the `raycast` folder with its three scripts ([`open-in-macexplorer.sh`](raycast/open-in-macexplorer.sh), [`macexplorer-get-selection.sh`](raycast/macexplorer-get-selection.sh) and [`search-in-macexplorer.sh`](raycast/search-in-macexplorer.sh)) to a place you keep (for example `~/Scripts/raycast-macexplorer`). The scripts are executable; if they lost that while copying, run `chmod +x *.sh` in the folder.
2. Open **Raycast ▸ Settings ▸ Extensions**, click **+** and choose **Add Script Directory**, then select the folder.
3. Raycast now offers:

| Command | What it does |
|---|---|
| Open in MacExplorer | Takes a folder path (`~` works; empty = your home folder). Folders open in a tab; files are shown in their folder. |
| MacExplorer: Get Selection | Copies the paths of the selected items to the clipboard, one per line, and says how many were copied |
| Search in MacExplorer | Takes a search text and searches your home folder and its subfolders (edit `scope=` in the script to change it) |

Give any of them a hot key or an alias in Raycast's settings.

## Keyboard Maestro

Keyboard Maestro's `%FinderInsertionLocation%` and `%FinderSelections%` tokens always ask Finder. With the AppleScript files of this folder, macros work with MacExplorer instead.

### Macro "Open Terminal at the MacExplorer folder"

1. Create a macro group "MacExplorer" and set it to **Available in these applications: MacExplorer**, so the hot key only works there.
2. Add a new macro, name it "Open Terminal Here", and add a **Hot Key Trigger** (for example ⌃⌥⌘T).
3. Add the action **Execute an AppleScript**. Choose **Execute text script** and paste [`applescript/front-folder.applescript`](applescript/front-folder.applescript). Set **save results to variable** and name the variable `MacExplorerFolder`.
4. Add the action **Execute a Shell Script** with **Execute text script**, output **ignore results**, and this script:

   ```sh
   [ -n "$KMVAR_MacExplorerFolder" ] && open -a Terminal "$KMVAR_MacExplorerFolder"
   ```

(MacExplorer also has this built in: **File ▸ Open in Terminal**. The macro shows the pattern for any other tool.)

### Macro "Copy the selected paths"

1. Add a macro with a hot key trigger.
2. Add **Execute an AppleScript** with [`applescript/selection.applescript`](applescript/selection.applescript) and choose **save results to clipboard**.

### Macro "Open a folder in MacExplorer"

1. Add a macro with a hot key trigger, available in all applications.
2. Add **Prompt for File** and save the chosen path to the variable `Folder` (a folder opens; a file is shown in its folder).
3. Add **Execute a Shell Script** with:

   ```sh
   open -b de.macexplorer.MacExplorer "$KMVAR_Folder"
   ```

## Terminal

Load the functions in your `~/.zshrc`:

```sh
source /path/to/MacExplorer/docs/integrations/macexplorer.zsh
```

| Function | What it does |
|---|---|
| `mx [path…]` | Opens folders in MacExplorer (default: the current folder); files are shown in their folder |
| `cdx` | Changes to the folder of the front MacExplorer window, like the popular `cdf` for Finder |
| `mxsel` | Prints the paths of the selected items, one per line (`mxsel \| xargs -I{} cp {} /backup/`) |
| `mxsearch QUERY [folder]` | Searches in MacExplorer, by default in the current folder and its subfolders |

Without the functions:

```sh
open -a MacExplorer .                                   # show the current folder
open -a MacExplorer ~/Downloads/report.pdf              # show a file in its folder
mxopen --tab ~/Projects                                 # needs make install-cli
open "macexplorer://search?q=invoice&scope=thisMac"     # search This Mac
```

MacExplorer opens Terminal the other way round with **File ▸ Open in Terminal** (hold ⌥ Option for a new Terminal tab); choose another terminal app in **Settings ▸ Integrations ▸ Terminal app:**.

## Shortcuts

Any tool that can run a shortcut can use MacExplorer's Shortcuts actions instead of AppleScript:

1. In the Shortcuts app, create a shortcut named "MacExplorer Selection".
2. Add the action **Get Selected Items** (from MacExplorer). Optionally add **Get Details of Files ▸ File Path** to return paths instead of files.
3. Run it from a script or launcher:

   ```sh
   shortcuts run "MacExplorer Selection" | cat
   ```

**Get Current Folder** works the same way for the folder of the front window.

## If something doesn't work

| Problem | Fix |
|---|---|
| "Not authorized to send Apple events to MacExplorer" (error -1743) | Allow the tool in **System Settings ▸ Privacy & Security ▸ Automation**, then run it again. |
| "MacExplorer isn't running" | The selection and folder recipes don't start MacExplorer on purpose. Open MacExplorer first. |
| Nothing happens in a launcher | Run the script in Terminal to see its output; use full paths for anything outside `/usr/bin` and `/bin`. |
| A search link opens the wrong folder | `scope=` needs an absolute path that starts with `/` (not `~`), or one of `thisMac`, `shared`, `trash`, `gallery` and `home`. `home` is the Home page, which searches everything Spotlight indexes on the Mac, not only your home folder. |

More help is in [Troubleshooting](../TROUBLESHOOTING.md).
