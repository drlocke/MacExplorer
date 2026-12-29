# Troubleshooting

Solutions for the problems people run into most often with MacExplorer, plus how to reset it, collect diagnostics, uninstall it and report a problem. Menu paths use ▸; key symbols are ⌘ Command, ⌥ Option, ⌃ Control and ⇧ Shift.

| Symptom | Section |
|---|---|
| macOS won't open MacExplorer, or it opens from the disk image | [Installing and starting](#installing-and-starting) |
| An update fails, or Check for Updates… is missing | [Updates](#updates) |
| "MacExplorer doesn't have permission to access …", an empty Trash, macOS asks again after every update | [Permissions and privacy](#permissions-and-privacy) |
| Servers don't appear, a network drive doesn't reconnect | [Network shares](#network-shares) |
| A folder takes long to load | [Slow folders](#slow-folders) |
| Search is slow or doesn't find a file | [Search is slow or misses files](#search-is-slow-or-misses-files) |
| The disk space analysis or the duplicates search leaves something out | [Disk space and duplicates](#disk-space-and-duplicates) |
| A 3D model has no preview | [3D models](guide/06-panes-and-preview.md#3d-models) in the User Guide |
| Folders from other apps still open in Finder | [Folders still open in Finder](#folders-still-open-in-finder) |
| ⌥⌘E or another global shortcut does nothing | [A global shortcut does not work](#a-global-shortcut-does-not-work) |
| Another app no longer reacts to ⌥⌘E while MacExplorer is running | [Another app no longer reacts to the shortcut](#another-app-no-longer-reacts-to-the-shortcut) |
| A shortcut inside MacExplorer does nothing | [A keyboard shortcut does not work](#a-keyboard-shortcut-does-not-work) |
| Something is set up wrong and you want to start over | [Resetting MacExplorer](#resetting-macexplorer) |
| You need logs or a report | [Logs and diagnostics](#logs-and-diagnostics) |
| You want to remove MacExplorer | [Uninstalling MacExplorer](#uninstalling-macexplorer) |
| Very large folders, 20 restored windows or 200 tabs feel slower than expected | [Known limitations](#known-limitations) |

## Installing and starting

**macOS says MacExplorer can't be opened or can't be checked.** The disk images on the [releases page](https://github.com/drlocke/MacExplorer/releases), which Homebrew also installs, are signed with the project's own certificate but not yet notarized by Apple (that needs a paid Apple Developer Program membership), so macOS blocks the first launch of each new version once. The same happens with a copy built on another Mac (`make dmg`):

1. Try to open MacExplorer once and choose **Done**.
2. Open **System Settings ▸ Privacy & Security** and scroll to **Security**.
3. Click **Open Anyway** next to the message about MacExplorer and confirm with your password.

Every release is signed with the same certificate, so Full Disk Access and the other permissions you granted stay in place after an update. Donations toward the Apple Developer Program membership remove this step for everyone ([Support MacExplorer](../README.md#support-macexplorer)). A copy you build and install yourself with `make install` is not affected.

**Homebrew refuses to install MacExplorer** with *Refusing to load cask drlocke/tap/macexplorer from untrusted tap*. Homebrew loads casks from taps outside its own repository only after you trust them: run `brew trust --cask drlocke/tap/macexplorer`, then `brew install --cask macexplorer` again. `brew uninstall` removes that trust, so run `brew trust` again before you reinstall. If Homebrew reports that an app already exists in Applications, move the copy you installed from the disk image to the Trash first.

**MacExplorer runs from the disk image or from Downloads.** MacExplorer then offers **Move to Applications**. Accept it: a copy that runs from a disk image or from a temporary location can't open at login and can't become the default file manager (*MacExplorer is running from a disk image or a temporary location. Move it to the Applications folder to make it the default file manager.*). You can also drag MacExplorer from the disk image into the Applications folder yourself.

**Another copy is registered.** If an older copy elsewhere is the default file manager, MacExplorer asks *Another copy of MacExplorer at … is set as the default file manager. Use this copy?* Click **Use This Copy**, then delete the other copy.

**MacExplorer quit unexpectedly.** At the next start, the first window shows *MacExplorer quit unexpectedly last time.* with **Create Report…** (opens Collect Diagnostics, see [below](#logs-and-diagnostics)) and **Don't Show Again**. MacExplorer also offers to reopen your windows (Settings ▸ General ▸ *Offer to reopen windows after an unexpected quit*).

**MacExplorer crashes right after starting.** Hold down ⌥ Option while you open MacExplorer and choose **Reset…** in *Start with default settings?*. This resets settings, keyboard shortcuts and folder views; a backup is kept. To skip only the window restore once, hold down ⇧ Shift instead.

## Updates

**Check for Updates… is missing from the MacExplorer menu.** Only published releases update themselves. A copy built from source (`make install`, `make dmg`) has no signing certificate to verify an update with, so it never checks; build the new version again instead.

**An update fails.** The alert says why, and nothing is changed:

| Message | What to do |
|---|---|
| *GitHub couldn't be reached.* | Check the internet connection, then choose **MacExplorer ▸ Check for Updates…** again. |
| *The download is damaged* or *isn't signed like this copy of MacExplorer* | Try again later; if it repeats, download the disk image from the release page (**Open Release Page**) and report it. |
| *MacExplorer can't replace itself in "…"* | Move MacExplorer to the Applications folder (or a folder you may write to), then update again. |

For a Homebrew installation, MacExplorer quits and runs `brew update` and `brew upgrade --cask macexplorer`; if it doesn't open again, run those two commands in Terminal to see Homebrew's message. Both kinds of update write what they did to `~/Library/Logs/MacExplorer/update.log`.

**Stop the automatic checks**: turn off **Settings ▸ Advanced ▸ Updates ▸ Check for updates automatically**. A skipped version is offered again by Check for Updates….

## Permissions and privacy

macOS protects some folders and features and asks you once per app. MacExplorer explains why before macOS asks; [Getting started](guide/01-getting-started.md#permissions-what-macos-asks-and-why) describes the first launch. If you said **Don't Allow**, the folder shows *MacExplorer needs permission to show this folder.* with **Open Privacy Settings**. File operations report *MacExplorer doesn't have permission to access "Downloads".*

| Needed for | macOS setting | Without it |
|---|---|---|
| Desktop, Documents and Downloads folders | Privacy & Security ▸ Files & Folders | The folder stays empty with a note and **Open Privacy Settings** |
| Removable drives, network volumes | Privacy & Security ▸ Files & Folders | The same for those volumes |
| The Trash (list, restore, empty), Time Machine backups, other apps' data folders (Mail, Messages, Safari), other users' files | Privacy & Security ▸ **Full Disk Access** | *MacExplorer needs Full Disk Access to show the Trash.* You can still empty the Trash from the Dock or Finder. |
| Discovering servers and computers on the local network | Privacy & Security ▸ **Local Network** | The Network view shows *Local network access is turned off. Network computers and devices aren't visible.* Click the bar to open the setting. |
| Restoring items from the Trash with Finder, adding songs to Music, printing documents through their apps | Privacy & Security ▸ **Automation** | *MacExplorer isn't allowed to control "Finder". You can allow it in System Settings ▸ Privacy & Security ▸ Automation.* |

**To give MacExplorer Full Disk Access:**

1. Choose **Help ▸ Set Up MacExplorer…** and go to the *Full Disk Access* step, or open **System Settings ▸ Privacy & Security ▸ Full Disk Access** directly.
2. Turn on **MacExplorer**. If it isn't in the list, click **+** and choose MacExplorer in the Applications folder.
3. If macOS asks you to quit MacExplorer, choose **Quit & Reopen**.

The setup assistant shows a green check mark as soon as access is granted. You can skip this step: macOS then asks for each protected folder.

**macOS asks for the same permissions again after every update or rebuild.** macOS remembers permissions by the app's code signature. Builds without a stable signature get a new one every time. If you build MacExplorer yourself, run `make signing-identity` once; `make build`, `make install` and `make dmg` then sign with the certificate "MacExplorer Local Signing" and permissions survive rebuilds.

**To make macOS ask again** (for example after you denied something by mistake), quit MacExplorer and run:

```sh
tccutil reset All de.macexplorer.MacExplorer
```

**"You need permission to access …"** is a different problem: the file system permissions (owner, read and write rights) don't allow the action. Check them in **File ▸ Properties… ▸ Security**, or choose to continue as administrator when MacExplorer offers it.

## Network shares

| Problem | What to do |
|---|---|
| A server shows *Not reachable* or *Unknown* | *Not reachable*: turn the computer on, check the network or VPN and the address, then choose **Check Again**. *Unknown* with a note about the local network: allow MacExplorer under **System Settings ▸ Privacy & Security ▸ Local Network**. Hosts from your SSH configuration can't be checked; connect anyway. |
| The Network view shows no computers | Check **System Settings ▸ Privacy & Security ▸ Local Network** for MacExplorer. Computers that don't announce themselves never appear; connect by address instead. |
| Connecting by address | **Go ▸ Connect to Server…** (⌘K) or **Tools ▸ Map Network Drive…**. Both accept `smb://server/share` and `\\server\share`. |
| "*server* doesn't answer." | The computer is off, asleep or on another network. Check the name or use its IP address. |
| "*server* is reachable but refuses file sharing connections." | File sharing (SMB) is turned off on the server, or a firewall blocks it. |
| "*server* is reachable. The problem may be the share name or your permissions." | Check the share name and your account on the server. |
| A wrong password is stored | **Tools ▸ Network ▸ Forget Password…**, then connect again; or check *Connect using different credentials* when you connect. For one of your servers: **Edit Server…**. |
| Shares ending in `$` are missing | Turn on **Settings ▸ Navigation ▸ Show hidden shares ($)**. |
| A mapped drive doesn't come back after login | Check *Reconnect at login* when you map it (or **Tools ▸ Network ▸ Reconnect at Login** on the drive). Reconnecting happens when MacExplorer starts, so turn on **Settings ▸ General ▸ Open MacExplorer at login**. A failure is reported as *Couldn't reconnect all network drives.* |
| Browsing a server is slow | See **Settings ▸ View ▸ Network and slow volumes**: turn off thumbnails and reading file contents for columns. |
| Windows users see `._` files you copied | Turn on **Settings ▸ Files ▸ Don't create ._ files on non-Mac volumes**. |
| Copying fails because of a file name | Windows doesn't allow some characters (such as `: * ? " < > \|`). **Settings ▸ Files ▸ Names with characters Windows doesn't allow:** asks, keeps or replaces them with `_`. |

## Slow folders

MacExplorer shows large folders while it is still reading them and never blocks the window. After a moment, a slow folder shows *Working on it…*; a sleeping disk shows *Waking disk "name"…*.

- **Stop loading** with ⌘. or ⎋ Escape, or go back.
- **Sorting or grouping by a slow column** (dimensions, duration, pages…) first reads that detail for every item; the status bar shows *Reading details for N items…*. Sort by name or date to avoid it.
- **Folder sizes** are calculated only when **Settings ▸ View ▸ Calculate folder sizes** is on. Leave it off for large folders; the Details pane still shows the size of one selected folder.
- **Thumbnails**: turn on **Settings ▸ View ▸ Always show icons, never thumbnails**, or use the Details or List view. **Settings ▸ Advanced ▸ Maintenance ▸ Clear Thumbnail Cache** frees the memory they use.
- **Network and external drives**: the options in **Settings ▸ View ▸ Network and slow volumes** avoid reading file contents over the network.
- **New windows open slowly**: keep **Settings ▸ View ▸ Enable window preloading for faster launch times** turned on.

## Search is slow or misses files

MacExplorer searches with Spotlight, the index of macOS, and scans folders that Spotlight doesn't index. When Spotlight doesn't answer right away, or may not look into the folder, MacExplorer scans the folder itself. Results appear while the search is running, and Stop ends it at once. The status line of the results says which one was used (*Searched with Spotlight*, *Searched with Spotlight and by scanning folders*).

| Problem | What to do |
|---|---|
| *Searches might be slow in locations Spotlight doesn't index* | The location isn't indexed (many external and network drives). Turn on **Settings ▸ Search ▸ Fast name search for drives Spotlight doesn't index** and add the drive, or turn on indexing for the volume in **File ▸ Properties…** (needs an administrator). |
| *Spotlight may still be indexing; results can be incomplete.* | Wait until macOS has finished indexing (for example after connecting a new drive). |
| A file you know exists isn't found | Check that its folder isn't excluded in **System Settings ▸ Spotlight** (**Spotlight Settings…** in Settings ▸ Search takes you there). If the index seems damaged, use **Settings ▸ Search ▸ Index ▸ Rebuild Spotlight Index for Volume…**. |
| Files in system folders, ZIP files or hidden files are missing | Turn on the matching options in **Edit ▸ Find ▸ Advanced Options** or **Settings ▸ Search ▸ When searching non-indexed locations**. |
| Search only looks in the current folder | That is the Windows behavior. Choose **Search This Mac** in **Settings ▸ Search ▸ When performing a search:**, or use **Edit ▸ Find ▸ Find in This Mac** (⌥⌘F). |
| `grun` doesn't find "Grün.txt" | In indexed folders, Spotlight keeps ä, ö, ü and å apart from a, o, u. Type the umlaut: `grün` finds "Grün" and "Grun". In folders MacExplorer scans itself, `grun` finds "Grün" too. Accents such as é, ç and ñ are matched either way. Details in [Search](guide/07-search.md#accents-and-umlauts-diacritics). |
| Tagged items are missing from a tag view | Tag views use Spotlight; items on drives Spotlight doesn't index aren't shown, and MacExplorer says so. |
| Recent files of other apps don't appear on Home | They need Spotlight indexing of the startup disk. |

## Disk space and duplicates

**Analyze Disk Space** and its **Duplicates** list run only when you start them. The bar below the list says what the numbers leave out.

| Problem | What to do |
|---|---|
| Folders could not be read | MacExplorer may not look into them. Choose **Full Disk Access…** in the bar below the list, allow it in System Settings, then choose **Analyze Again**. |
| Files in the cloud are missing from the total | Files that are only in the cloud take no space on this Mac. They are not downloaded, and duplicates among them are not found. |
| The numbers are out of date | They follow what you do in MacExplorer. After changes by other apps, choose **Analyze Again**. |
| Removing copies freed less than expected | The space becomes free when you empty the Trash. Copies on an APFS drive can also share their storage; removing one of them then frees less than its size. |
| Two identical files are not listed as duplicates | Files under 100 KB, apps and other packages, hidden folders, system folders and your Library folder are left out on purpose. |
| *This drive has no Trash. Nothing was removed.* | The files are still there. On such a drive you can only delete them permanently (⌥⌘⌫), which can't be undone. |

More in [What uses the space](guide/08-locations-and-devices.md#what-uses-the-space).

## Folders still open in Finder

| Situation | Explanation and fix |
|---|---|
| **Make Default** is not available | MacExplorer runs from a disk image or a temporary location. Move it to the Applications folder. |
| *MacExplorer is only partly the default file manager. Another app changed a setting.* | macOS keeps two settings (folders and reveal requests), and another app changed one of them. Click **Make Default** again in **Settings ▸ Advanced ▸ Default file manager**. |
| *MacExplorer opens “Show in Finder” requests from other apps. macOS keeps Finder for opening folders.* | Since macOS 26.6.2, macOS lets only Finder open folders (Terminal's `open ~/Documents`, the Dock, Spotlight). **Make Default** still makes MacExplorer the app for reveal requests (“Show in Finder” in Safari's downloads, Xcode and other apps). Other file managers are affected in the same way; MacExplorer cannot work around it. **Restore Finder** undoes the change. |
| *macOS didn’t allow MacExplorer to become the default file manager.* | macOS refused both settings. Delete other copies of MacExplorer, also those in the Trash, empty the Trash and click **Make Default** again. |
| *Another copy of MacExplorer opens folders.* | Click **Use This Copy** when MacExplorer offers it, or **Make Default** in Settings ▸ Advanced, then delete the other copy. |
| One app still opens Finder | The app talks to Finder by name instead of using the macOS function. Use MacExplorer's **Services** or the app's "copy path" and **Go ▸ Go to Folder…** (⇧⌘G). |
| The desktop, the Dock's Finder icon, AirDrop, Open/Save dialogs | These always belong to Finder, see [Using MacExplorer instead of Finder](guide/11-mac-and-finder.md#what-stays-with-finder). |
| You deleted MacExplorer without uninstalling it and now "Show in Finder" does nothing | Reinstall MacExplorer and uninstall it as described [below](#uninstalling-macexplorer), which restores Finder. Alternatively, check `defaults read -g NSFileViewer`; if it prints `de.macexplorer.MacExplorer`, remove it with `defaults delete -g NSFileViewer` and log out and back in. |

To go back to Finder on purpose, use **Settings ▸ Advanced ▸ Default file manager ▸ Restore Finder** or **MacExplorer ▸ Restore Finder as Default…**.

## A global shortcut does not work

The global shortcuts (**Settings ▸ General ▸ Global shortcuts**) work in every app while MacExplorer is running. **Open MacExplorer from anywhere:** is ⌥⌘E (⌥ Option, ⌘ Command, E) unless you changed it; it is the key labelled E on every keyboard layout. Inside MacExplorer, ⌥⌘E does the same as in other apps (a new window, or what *The shortcut opens:* says); Eject All is ⌥⇧⌘E.

| What the Settings row says | Meaning and fix |
|---|---|
| *Taken by another app* | Another app has reserved the same keys. MacExplorer keeps your previous shortcut. Choose other keys, or change the other app. |
| *Taken by macOS (…)* | macOS uses the keys (for example for Spotlight or Mission Control). Choose other keys, or turn the macOS shortcut off in System Settings ▸ Keyboard ▸ Keyboard Shortcuts. |
| *A shortcut for use from anywhere needs ⌘ or ⌃.* | Add ⌘ Command or ⌃ Control to the keys. |
| *Already used inside MacExplorer by "…"* | A MacExplorer command has these keys (for example ⌥⇧⌘E is Eject All). Choose other keys, or first give that command other keys in **Settings ▸ Keyboard**. |
| *Suggested: …* | **Use Suggestion** assigns a free combination. |
| *Off* | The shortcut is turned off; click the field and press keys to set one. |

Global shortcuts need MacExplorer to be running: keep **Settings ▸ General ▸ Keep running when all windows are closed** on, and turn on **Open MacExplorer at login** so it is always available.

### Another app no longer reacts to the shortcut

A global shortcut is taken system-wide. While MacExplorer is running, macOS hands ⌥⌘E to MacExplorer before the app in front sees it, in every app. A command that another app puts on ⌥⌘E (for example Safari's **Develop ▸ Empty Caches**) and a launcher or Keyboard Maestro hot key on the same keys then do nothing. To free the keys:

1. Choose **MacExplorer ▸ Settings… ▸ General**.
2. Under **Global shortcuts**, click the field next to **Open MacExplorer from anywhere:** and press other keys, for example ⌃⇧⌘E (⌃ Control, ⇧ Shift, ⌘ Command, E). To switch the shortcut off, click **Turn Off**.

The other app gets ⌥⌘E back as soon as you change the shortcut, and whenever MacExplorer is not running. **Use Suggestion** next to the field, or **Restore Defaults…** at the bottom of the General tab, brings ⌥⌘E back. A shortcut you chose yourself stays when you update MacExplorer.

## A keyboard shortcut does not work

1. Choose **Help ▸ Shortcut Diagnostics…**. It shows the keys of each shortcut on your keyboard layout and marks shortcuts that can't be typed on your layout or are taken by macOS or VoiceOver. Under *Test a key*, press the shortcut to see what MacExplorer receives.
2. **Function keys** (F2, F5, F6…) need fn on most Mac keyboards, unless System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Function Keys uses them as standard function keys.
3. **App Shortcuts** that you defined in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ App Shortcuts replace MacExplorer's own shortcut for that menu item. They are matched by the menu title, so they stop working when MacExplorer runs in another language.
4. **VoiceOver** catches ⌃⌥ combinations first. Turn on **Settings ▸ Keyboard ▸ Avoid VoiceOver keys (⌃⌥)**.
5. **The preset**: ↩ Return, ⌫ Delete, ⌘R, ⌘Y and ⌘1–⌘9 behave differently in the Windows and the Finder-compatible preset, see [Keyboard](guide/10-keyboard.md#the-two-presets-windows-and-finder-compatible).
6. **Mission Control** and input source switching use ⌃ and the arrow keys or ⌃Space by default; they win over every app.

## Resetting MacExplorer

From the smallest to the largest step:

| Reset | How |
|---|---|
| Undo recent setting changes | Edit ▸ Undo (⌘Z) while the Settings window is in front |
| One Settings tab | **Restore Defaults…** at the bottom of the tab |
| Your keyboard shortcuts | **Settings ▸ Keyboard ▸ Reset to Preset…** |
| One folder's view | **View ▸ Folder View ▸ Reset This Folder** |
| All folder views | **View ▸ Folder View ▸ Reset All Folders…** |
| Thumbnails | **Settings ▸ Advanced ▸ Maintenance ▸ Clear Thumbnail Cache** |
| History | **Settings ▸ Privacy ▸ Clear MacExplorer History…** |
| Everything you choose | **Settings ▸ Advanced ▸ Maintenance ▸ Reset All Settings…**: settings and shortcuts, folder views, pins and favorites, tags, custom actions, and optionally Finder as the default file manager. MacExplorer saves a backup and relaunches. |
| When MacExplorer doesn't start properly | Hold down ⌥ Option while it opens, then **Reset…** |

Backups are kept in `~/Library/Application Support/MacExplorer/Backups`. If MacExplorer ever finds its settings damaged, it starts with the defaults, keeps a copy of the damaged file there and tells you: *Your settings couldn't be read and were reset to their defaults. A copy was saved in the Backups folder.*

To keep your setup before experimenting, use **Settings ▸ Advanced ▸ Maintenance ▸ Export Settings…**, see [Settings](guide/09-settings.md#exporting-and-importing-settings).

## Logs and diagnostics

### Collect Diagnostics

**Help ▸ Collect Diagnostics…** (also in Settings ▸ Advanced ▸ Maintenance) creates a report for support. Choose what to include:

| Part | Included by default |
|---|---|
| App version and system information | Yes |
| Changed settings (without file and server names) | Yes |
| The last 5 crash reports | Yes |
| Performance and diagnostic reports | Yes |
| Log messages of the last 24 hours | Yes |
| Include file and folder names | **No** |

**Create** saves "MacExplorer Diagnostics *date time*.zip" on your Desktop and shows it in MacExplorer. Nothing is sent anywhere; you decide whether and with whom you share the file. Without *Include file and folder names*, every path and server name is removed from the settings and your home folder is written as `~`; log messages stay anonymized either way. Open the ZIP and look at it before you share it.

### Live logs

MacExplorer writes to the macOS unified log under the subsystem `de.macexplorer`. To watch it while you reproduce a problem:

```sh
log stream --level debug --predicate 'subsystem == "de.macexplorer"'
```

(`make logs` in the source folder runs the same command.) To read the last hour afterwards:

```sh
log show --last 1h --info --debug --predicate 'subsystem == "de.macexplorer"'
```

Narrow it down with a category, for example `subsystem == "de.macexplorer" AND category == "ops"`. The categories are `app`, `ui`, `nav`, `fs`, `ops` (file operations), `search`, `preview`, `system` and `stores` (settings and data). The **Console** app shows the same messages; search for `de.macexplorer`.

### Reports kept on your Mac

| What | Where |
|---|---|
| Crash reports | `~/Library/Logs/DiagnosticReports/MacExplorer*.ips` |
| Performance and diagnostic reports from macOS | `~/Library/Logs/MacExplorer/Diagnostics` |

### For advanced users

Starting MacExplorer with `--debug-menu` adds a **Debug** menu with a performance overlay (memory, folder models, thumbnails, running operations) and a dump of the internal state. Quit MacExplorer first, then:

```sh
open -a MacExplorer --args --debug-menu
```

## Where MacExplorer keeps its data

| Data | Location |
|---|---|
| Settings | The preferences domain `de.macexplorer.MacExplorer` |
| Keyboard shortcuts, pins, favorites, folder views, tags, history, session, mapped drives, custom actions | `~/Library/Application Support/MacExplorer` |
| Backups of settings | `~/Library/Application Support/MacExplorer/Backups` |
| Caches | `~/Library/Caches/de.macexplorer.MacExplorer` |
| Logs and reports | `~/Library/Logs/MacExplorer` |
| Saved window state | `~/Library/Saved Application State/de.macexplorer.MacExplorer.savedState` |
| Network passwords | Your login keychain |

Don't edit these files while MacExplorer is running; use Export and Import Settings to move your setup.

## Uninstalling MacExplorer

### In the app

1. Choose **Help ▸ Uninstall MacExplorer…** (or **Settings ▸ Advanced ▸ Maintenance ▸ Uninstall MacExplorer…**).
2. MacExplorer lists what it will do. Check **Also remove my data** if you want your settings, pins, history and caches removed too (off by default).
3. Confirm. MacExplorer reports when it is done (*MacExplorer was uninstalled.*) or which steps failed.

The uninstall runs these steps; a failing step never stops the others:

1. Restore Finder as the default file browser
2. Send reveal requests to Finder again
3. Stop opening MacExplorer at login
4. Remove the MacExplorer helper
5. Remove MacExplorer from the list of apps that open folders
6. Reset MacExplorer's privacy permissions
7. With *Also remove my data*: remove your data (settings, pins, history, caches). The passwords you saved in MacExplorer (disk images, encrypted drives, servers) go too. Passwords saved in the macOS dialog stay; remove them first with **Tools ▸ Network ▸ Forget Password…** or in Keychain Access.
8. Move MacExplorer to the Trash

### With Homebrew

```sh
brew uninstall --zap --cask macexplorer
```

`--zap` quits MacExplorer, runs the same reset as the in-app uninstall (steps 1–6) with the installed app, then removes the app, the `mxopen` link and the data locations listed [above](#where-macexplorer-keeps-its-data). A plain `brew uninstall --cask macexplorer` removes only the app and `mxopen`, because Homebrew also runs those steps for every upgrade; if MacExplorer was your default file manager, folders then no longer open anywhere until you reinstall it and uninstall with `--zap`, or follow the `NSFileViewer` row in [Folders still open in Finder](#folders-still-open-in-finder).

### From the source folder

```sh
make uninstall           # resets the integration and removes the app
make uninstall PURGE=1   # also removes settings, data, caches, logs and temporary files
```

`make uninstall` quits MacExplorer, runs the same reset as the in-app uninstall (steps 1–6) with the installed app, and deletes `MacExplorer.app` from `/Applications` and `~/Applications` (set `PREFIX=…` for another folder). With `PURGE=1` it also removes the data locations listed [above](#where-macexplorer-keeps-its-data); it also removes the passwords you saved in MacExplorer; those saved in the macOS dialog stay. If the app is missing or damaged, the script warns that Finder and the other settings could not be reset: reinstall MacExplorer and uninstall again.

The headless reset can also be run on its own, without opening a window:

```sh
/Applications/MacExplorer.app/Contents/MacOS/MacExplorer --reset-integration          # steps 1–6
/Applications/MacExplorer.app/Contents/MacOS/MacExplorer --reset-integration --purge  # also removes your data
```

### Leftovers

- The `mxopen` command is not removed. Delete it with `rm /usr/local/bin/mxopen` (or from the folder you chose with `CLI_PREFIX`).
- The integration recipes you added to Alfred, Raycast or Keyboard Maestro stay in those apps.
- Your files are never touched.

## Known limitations

MacExplorer 1.0 meets its speed targets for everyday folders and windows. With very large folders, many restored windows or very many search results, some targets of the specification are still missed. These are the numbers measured for 1.0 on the reference Mac (Apple silicon, Release build, one run each, unless noted). Decision D-79 in [PLAN.md](../PLAN.md) accepts them for 1.0; the affected items in [CHECK.md](../CHECK.md) stay open until a later version meets the target.

| What you may notice | Measured in 1.0 | Target | Feature |
|---|---|---|---|
| At launch, 20 restored windows with 20 tabs each appear together after about 1.6 s | 1,626 ms until every window showed its first frame (the first window after 1,518 ms) | 1,000 ms | TABS-G14 |
| Switching tabs in a window with 200 tabs | 37 ms per switch to an already loaded tab | 16 ms | TABS-G16 |
| Opening a folder with 100,000 items | complete after 1,001.4 ms; the window pauses for up to 59.5 ms (72.0 ms while a 10,000-item folder opens) | 1,000 ms, pauses of at most 50 ms | VIEWS-G222 |
| Sorting or grouping 100,000 items again | 265.4 ms per re-sort with a 141.6 ms pause; grouping by Date modified pauses for 53.6 ms | 250 ms, pauses of at most 50 ms | VIEWS-G286 |
| Expanding 49 folders of 1,000 items at once in the Details view | one 952 ms pause | 100 ms | VIEWS-G286 |
| Scrolling while a search streams 100,000 results | pauses of up to 114.0 ms | 50 ms | SRCH-020 |
| Another app changes 1,000 items in a 100,000-item folder | the list is up to date 7.4 s after the last change (measured before the final round's improvements and not measured again) | 1,000 ms | VIEW-204 |
| VoiceOver enters an icon view of 100,000 items | about 870 ms until the first list of items | 200 ms | A11Y-G005 |

If this affects you: keep very large folders in the Details or List view without grouping, expand folders one at a time, and close windows you no longer need before you quit, so fewer windows are restored at the next launch. Nothing is lost in any of these cases; the window only reacts later.

### Causes and planned fixes

For developers; the hosted tests named in each item keep a known-issue marker that must be removed once the target holds.

- **20 restored windows (TABS-G14).** Each browser window builds and lays out its whole chrome before its first frame: about 75 ms per window in Release (an earlier profile: about 50 % layout in `makeKeyAndOrderFront`, about 40 % `ExplorerWindowController.init` with `WindowPanesController.applyWidths`, `CommandBarView.rebuildButtons`, `SearchScopeBarView.init` and `TabStripView.realize`). `AppModel.restoreSession` opens all 20 windows in one main-queue turn, so even the first window draws only after all of them are assembled. Fix: build the command bar buttons, the search scope bar and the panes lazily after the first frame, apply the pane widths without the extra `layoutSubtreeIfNeeded` (target under 45 ms per window), and show the frontmost window first and the others in later run-loop turns (this changes the synchronous `WindowFactory.assemble` contract that AppleScript and display code rely on). Test: `TabPerformanceE2ETests.twentyWindowsOfTwentyTabsShowTheirFirstFramesWithinASecond`.
- **Tab switch with 200 tabs (TABS-G16).** The Model's share is small (median 0.85 ms in Debug for the title, breadcrumb and placeholder reads) and the chrome's own share passes `TabSwitchChromeBudgetTests`; the rest is the content swap, layout and drawing in ExplorerChromeUI, ExplorerBrowserUI and AppKit (Debug 62.4 ms against 48 ms). Fix: profile the TabOpen interval in Release and reduce the layout work per switch; if needed, cache `SearchSession.placeholder` and the breadcrumb context per tab behind an `AppModel.breadcrumbContextRevision`. Test: `TabPerformanceE2ETests.twoHundredTabsSwitchWarmUnder16AndPaintColdUnder150Milliseconds`.
- **Opening 100,000 items (VIEWS-G222).** The remaining main-thread time is applying the listing snapshot in ExplorerModel and ExplorerBrowserUI; the Model's own share is within budget, and Debug passes its budgets. Fix: profile `DirectoryModel` apply → `DetailsViewController.contentsDidChange` in Release and split the apply into slices of at most 50 ms.
- **Re-sorting, grouping and expanding (VIEWS-G286).** ExplorerCore's sorter alone needs 9–34 ms per re-sort of 100,000 items in Release; the rest is applying the new arrangement on the main actor, and the 49,000 expanded rows are inserted in one step. With many tied names and a path tie-break (search results), the sort takes 47–125 ms in Release but 1.1–2.2 s in Debug, because every tied item still builds a standardized path and collation keys per component. Fix: apply arrangements and expanded children incrementally per visible range, and keep precomputed path component keys in the item table. ExplorerModel's `LargeFolderBudgetTests` was not re-run after the final sorter work; re-run it in Debug and Release and drop `unoptimizedSorterIssue` if 250 ms holds. Test: `LargeFolderPerformanceE2ETests`.
- **Streaming 100,000 search results (SRCH-020).** The known O(n) causes (Details tree rebuild, inline-expansion revision, status bar scan) are fixed; the remaining pause is in the per-batch apply in ExplorerBrowserUI and ExplorerChromeUI and was not profiled. Fix: profile the hosted test in Release and apply at most one batch per frame. Test: `SearchE2ETests.aHundredThousandHitsStreamWhileTheListScrolls`.
- **1,000 external changes (VIEW-204).** Details now applies data changes from the named identities in O(changes), and metadata batches no longer rebuild the Model's row index; the end-to-end test was not run again. Fix: re-run `LargeFolderPerformanceE2ETests.aThousandChangesApplyToAHundredThousandItemFolder` and the 100,000-item open and re-sort scenarios in the Performance plan, then drop `changesIssue`, `hundredThousandIssue` and `resortIssue` where they pass.
- **VoiceOver and 100,000 items (A11Y-G005, GATE-R1).** `accessibilityChildren()` must return one element per item; allocating 100,000 elements and caching them by path is the remaining cost (about 2 µs per element; 20.0 ms for 10,000 items in Debug after making the identifier lazy, 29.3 ms before). Fix: answer ranged child requests (`accessibilityArrayAttributeCount` and `accessibilityArrayAttributeValues(_:index:maxCount:)`) from the element cache, and measure in the app what VoiceOver actually requests.

### Test suite (for developers)

- **Timing tests under load.** A few tests compare wall-clock or CPU time with fixed limits and fail while other test runs load the machine, then pass when run alone: `ItemSorterTests.sortsHundredThousandItemsWithinTheBudget` (1.078 s against 1.0 s, CPU time of the calling thread on efficiency cores), `PreviewProviderRegistryTests.theDeadlineDoesNotWaitForBlockingWork` (2.14 s against 2 s), `ThumbnailServiceTests.visibleRequestsRunBeforePrefetch` (timed out after 5 s) and `ArchiveReaderTests.aPassphrasePromptStopsBsdtarAtOnce` (4.7 s against 3 s). Re-run such a test alone once before treating it as a regression. Fix: wall-clock best-of-N measurements like `LargeSortTests`, a load factor like `TestBudget.scaled`, or waiting on events instead of elapsed time.
- **Performance baselines.** `AppTests/TestPlans/PerformanceBaselines.json` still holds the older, higher Release values (for example 5,277 ms for a complete 100,000-item folder), because recording with `TEST_RUNNER_MACEXPLORER_PERF_RECORD_BASELINES=1` did not produce `build/perf-baselines.json`; the regression guard is therefore loose. Fix: add `MACEXPLORER_PERF_RECORD_BASELINES` to a recording configuration of `Performance.xctestplan`, run `make perf` once on the idle reference machine and copy the machine's entry into the file.
- **Log noise.** Package and hosted test logs contain CoreData errors ("Unable to create token NSXPCConnection … AddressBook-v22.abcddb", 31 lines in the ExplorerCommands log) because a system framework loaded by the tests tries to open the Contacts store and is refused. No MacExplorer source imports Contacts, and nothing is written. Fix: find the call with a symbolic breakpoint on `-[NSPersistentStoreCoordinator addPersistentStoreWithType:…]` in one package run, then fake it in ExplorerTestSupport.

## Reporting a problem

A good report makes a problem quick to find:

1. Choose **Help ▸ Collect Diagnostics…** right after the problem happened and keep the ZIP.
2. Write down the steps that lead to the problem, what you expected and what happened instead.
3. Mention your macOS version, your keyboard layout and the keyboard preset (Windows or Finder-compatible) if the problem involves keys, and the kind of volume (internal, external, network, cloud) if it involves files.
4. Include screenshots if something looks wrong (⇧⌘4, then Space, then click the window).

Report the problem on the project's issue tracker at https://github.com/drlocke/MacExplorer/issues. Issues are public: look through the ZIP before you attach it. Barriers for assistive technologies are bugs too, see [Accessibility](guide/12-accessibility.md#reporting-a-barrier).
