# Locations, drives and devices

[User Guide](../USER_GUIDE.md) › Locations, drives and devices

This chapter is about the places beyond your own folders: the drives of your Mac, USB sticks and
memory cards, disk images, computers and shares on your network, iCloud Drive and other cloud
storage, phones and cameras, archives, the Trash, libraries and tags.

> **Keys in this guide.** ⌘ Command, ⌥ Option, ⌃ Control, ⇧ Shift, ↩ Return. Shortcuts are those
> of the default **Windows** keyboard preset; see [Conventions](../USER_GUIDE.md#conventions).

**In this chapter**

- [This Mac](#this-mac)
- [Drives and volumes](#drives-and-volumes)
- [Network](#network)
- [Your servers](#your-servers)
- [iCloud Drive and other cloud storage](#icloud-drive-and-other-cloud-storage)
- [Phones and cameras](#phones-and-cameras)
- [Archives as folders](#archives-as-folders)
- [The Trash](#the-trash)
- [Libraries](#libraries)
- [Tags](#tags)
- [Special folders](#special-folders)

**Quick reference**

| Go to | Press | Menu |
|---|---|---|
| This Mac | — | Go ▸ This Mac |
| Network | ⇧⌘K | Go ▸ Network |
| Connect to a server or share | ⌘K | Go ▸ Connect to Server… |
| Your servers | — | Go ▸ Servers ▸ Show All Servers |
| iCloud Drive | ⇧⌘I | Go ▸ iCloud Drive (other providers: Go ▸ Cloud Storage ▸) |
| Trash | ⇧⌘B | Go ▸ Trash |
| Applications, Utilities | ⇧⌘A, ⇧⌘U | Go ▸ Applications, Go ▸ Utilities |
| Your Library folder | ⇧⌘L | Go ▸ Library |
| AirDrop | ⇧⌘R | Go ▸ AirDrop |
| Libraries | — | Go ▸ Libraries |
| A tag | — | Go ▸ Tags ▸ |
| Eject the selected drive / all drives | ⌘E / ⌥⇧⌘E | File ▸ Eject, File ▸ Eject All |

## This Mac

**This Mac** is the Mac's version of **This PC** on Windows. Open it from the navigation pane or
with **Go ▸ This Mac**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/this-mac-dark.png">
  <img src="../images/this-mac-light.png" alt="This Mac: the Folders group with Desktop, Documents, Downloads, Music, Pictures and Movies, and Devices and drives with Macintosh HD and its capacity bar">
</picture>

It has three groups (a shorter overview is in [Navigating](02-navigation.md#this-mac)):

| Group | Contains |
|---|---|
| Folders | Desktop, Documents, Downloads, Music, Pictures and Movies. |
| Devices and drives | The startup disk (usually **Macintosh HD**), other internal and external disks, USB sticks, memory cards, mounted disk images, CDs and DVDs, and connected phones and cameras. |
| Network locations | Network shares you mapped or connected to, and network locations you added. |

Each drive shows a capacity bar and "926 GB free of 1.81 TB". The bar turns red when less than 10 %
is free; the tooltip also shows the space macOS can free by itself ("purgeable"). This Mac uses the
Tiles layout. In Details view (⌃⇧6) the columns are Name, Type, Total Size and Free Space;
Control-click a column header to add File system, Percent full, Mount point and more. The command
bar adds **Connect to Server…** and **Disconnect Network Drive…**.

> **Coming from Windows.** Mac drives have names, not letters. **Macintosh HD** is your `C:`. Paths
> start at `/`, and other drives live under `/Volumes`. If you like, MacExplorer accepts drive
> letters in the address bar: turn on **Settings ▸ Advanced ▸ Compatibility ▸ Accept Windows drive
> letters in the address bar (C:\)** and assign letters to your drives there.

Related settings:

| Setting | Default |
|---|---|
| Settings ▸ Navigation ▸ This Mac and Network ▸ Show standard folders on This Mac | On |
| Settings ▸ Navigation ▸ This Mac and Network ▸ Show all volumes, including system volumes | Off |
| Settings ▸ Navigation ▸ Navigation pane ▸ Name “This Mac”: This Mac / The computer name | This Mac |
| Settings ▸ View ▸ Advanced settings ▸ Hide empty drives | On. When off, disks without a usable volume appear as "Not mounted" with **Mount** and **Format…**. |
| Settings ▸ View ▸ Advanced settings ▸ Show device identifiers of volumes (disk3s1) | Off |

## Drives and volumes

### USB sticks, external disks and memory cards

Connected drives appear under **Devices and drives** and as their own entries in the navigation
pane (turn that off with **Settings ▸ Navigation ▸ Navigation pane ▸ Show removable drives at the
top level**). They work like any folder. The first time MacExplorer opens a removable drive, macOS
may ask whether MacExplorer may access files on removable volumes.

**AutoPlay.** When you connect a drive or memory card while MacExplorer is running, a notification
offers **Open folder to view files**, **Import photos and videos** (memory cards and cameras) or
**Take no action**; you can choose to always do the same. Set the defaults in **Settings ▸
Integrations ▸ AutoPlay**, and open the choices again with **Tools ▸ Drive ▸ Open AutoPlay…**.

**Copying to FAT and exFAT drives.** Before copying starts, MacExplorer checks what the drive can
hold: files of 4 GB or more don't fit on FAT32, and names with `\ / : * ? " < > |` are not allowed
on Windows file systems. You are asked once for all affected items: **Rename Automatically**
(invalid characters become `_`), **Skip** or **Cancel**. Choose a fixed answer in **Settings ▸ Files
▸ Copy and move ▸ Names with characters Windows doesn’t allow**.

**Read-only drives.** NTFS disks, CDs, DVDs, ISO images and write-protected cards are read-only on
the Mac: you can open and copy files from them, but New, Paste, Rename and Delete are disabled and
the status bar says "Read-only volume".

### Eject

Before you unplug a drive, eject it:

- Press **⌘E** with the drive selected, click the ⏏ button next to it in the navigation pane, or
  choose **Eject** in its context menu.
- **Eject All** (⌥⇧⌘E, **File ▸ Eject All**, **Tools ▸ Drive ▸ Eject All**, or the context menu
  of This Mac) ejects every external drive, disk image and network share. Its shortcut has ⇧
  Shift because ⌥⌘E is the global shortcut that opens a new MacExplorer window.

When a removable drive can be unplugged, a "Safe to Remove Hardware" notification appears (turn it
off with **Settings ▸ General ▸ Notifications and sounds ▸ Show a notification when a drive can be
safely removed**).

If a drive can't be ejected, MacExplorer names the apps that are using it ("“Preview” is using
it") and offers **Try Again** and **Force Eject…**. Force-ejecting can lose unsaved changes in the
open files. If MacExplorer itself is still copying to the drive, it asks whether to **Stop and
Eject**. MacExplorer releases everything else it holds on the drive by itself: tabs move to This
Mac, previews close and searches stop.

**Items in the drive's Trash.** Files you deleted from a USB drive stay on the drive until you empty
the Trash. When you eject a drive with such items, MacExplorer tells you how much space they use
and offers **Eject** (keep them), **Empty and Eject** and **Cancel**. Check **Don’t ask again** to
always keep them, or choose in **Settings ▸ Files ▸ Delete and Trash ▸ When ejecting a drive with
items in the Trash**.

**Eject for Windows.** Hold ⌥ in the context menu of a FAT or exFAT drive: **Eject for Windows**
removes the hidden helper files macOS creates (`.DS_Store`, `._` files, `.Trashes`, `.Spotlight-V100`
and others) and then ejects, so the drive looks clean on a Windows PC. To do this on every eject,
turn on **Settings ▸ Files ▸ Delete and Trash ▸ Remove macOS helper files when ejecting FAT and
exFAT drives**.

### Drive commands

**Tools ▸ Drive ▸** and the context menu of a drive offer:

| Command | Does | Windows equivalent |
|---|---|---|
| Rename (F2) | Renames the volume. FAT and exFAT allow 11 characters (FAT names are upper case). | Rename |
| Format… | Erases the drive: **File system** (APFS, ExFAT, MS-DOS (FAT32), Mac OS Extended and their variants), **Allocation unit size** (FAT and ExFAT), **Volume label**, **Scheme**, **Quick Format**, **Restore Device Defaults**. | Format |
| Encrypt…, Decrypt…, Unlock…, Change Password… | Encryption of external APFS volumes. The startup disk uses FileVault (System Settings). | BitLocker |
| Check for Errors… | Runs macOS First Aid on the volume. | Check for errors |
| Clean Up… | Lists what you can remove: the Trash on this volume, MacExplorer's caches, user caches, large files and old downloads, with the space you gain. Checked files go to the Trash. | Disk Cleanup |
| Import Pictures and Videos… | See [Phones and cameras](#phones-and-cameras). | Import pictures and videos |

**Properties** of a drive (⌘I) have the tabs General (capacity chart, file system, mount point,
encryption and more), Tools (error checking, Clean Up), Hardware, Sharing, Security, Previous
Versions and Customize (a custom drive icon).

> **Not needed on the Mac.** "Optimize and defragment": macOS maintains its drives by itself.

### What uses the space

**Analyze Disk Space** shows which folders and files fill a drive or a folder. Choose it in the
context menu of a folder, a drive or the empty area of a folder, in the **File** menu, or in the
command bar while a drive is selected. The analysis opens in the current tab and runs only when you
ask for it, never in the background. You can go on working in other tabs, or stop it with
**Cancel**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/disk-space-dark.png">
  <img src="../images/disk-space-light.png" alt="The disk space analysis of a home folder: a ring chart next to a list of folders with the largest first">
</picture>

- **Folders** shows a ring chart and a list with the largest folder first. Click a segment or
  double-click a folder to look inside; the centre of the chart, **Up** (⌘↑) and **Back** (⌘[) lead
  out again. Point at a segment to see its name, size and share.
- **Largest Files** lists the largest files of the folder and everything inside it. **File ▸ Open
  File Location** (⌥⌘R) shows a file in its folder.
- **Duplicates** finds files with identical contents (see below).

The items are normal files and folders: open them, look at them with Quick Look or move them to the
Trash, and take that back with ⌘Z. The numbers follow what you do in MacExplorer. After changes by
other apps, choose **Analyze Again**.

The bar below the list says what the numbers leave out: folders MacExplorer may not read, other
drives inside the folder, and files that are only in the cloud. Those use no space on this Mac and
are not downloaded. A file with several hard links counts once. Copies that share their storage (APFS
clones) each count with their full size, although removing one frees less. If many folders can't be
read, give MacExplorer
[Full Disk Access](01-getting-started.md#full-disk-access).

#### Find and remove duplicates

Open **Duplicates** on the same page to compare the files of the folder. Each group holds files with
the same contents, and the group that can free the most space comes first. One file of each group is
kept; the check boxes of the others are on. **Keep** chooses which one stays: the original
(recommended), the newest or the oldest file. Check or uncheck single files with a click on the box
or ⌥Space. The last unchecked file of a group can't be checked, so one copy always stays.

![The Duplicates page with groups of identical files: one file of each group stays, the others are checked for the Trash](../images/duplicates-light.png)

**Move to Trash** moves the checked files to the Trash, and ⌘Z brings them back. The space becomes
free when you empty the Trash. A file that changed after the comparison is left alone.

The search skips files smaller than 100 KB, apps and other packages, hidden folders, system folders and
your Library folder, because apps keep identical files there on purpose. It shows at most 1,000 groups.

### Disk images

Disk images are files that contain a whole disk (`.dmg`, `.iso`, `.img`, `.cdr`, `.sparseimage`,
`.sparsebundle`).

- Double-click one to **mount** it: it appears as a drive and opens in the current tab. ISO images
  are read-only. Encrypted images ask for their password; images with a license agreement show it
  first.
- **Tools ▸ Disk Image ▸ Mount** mounts without opening; **Verify** checks the image.
- **⌘E** ejects the mounted image. **File ▸ Open File Location** (⌥⌘R) shows the image file.
- **Tools ▸ Disk Image ▸ New Disk Image from Folder…** creates an image from a folder, with a choice
  of formats and optional encryption.

**Settings ▸ Files ▸ Archives and disk images** decides whether opening an image mounts it in
MacExplorer (default) or opens it with its default app, and whether images are verified first.
VHD and VHDX images of Windows can't be mounted on macOS.

### CDs and DVDs

With an optical drive attached, **Tools ▸ Disk Image ▸** offers **Burn Disc Image…**, **Burn to
Disc…**, **Finish Burning** and **Erase Disc…**. Audio CDs show their tracks as files you can play
or copy.

## Network

### Browse the network

Click **Network** in the navigation pane or press ⇧⌘K. Computers and devices that announce
themselves appear in groups: Computer, Media Devices, Network Infrastructure, Printers, Scanners and
Other Devices.

The first time, macOS asks whether MacExplorer may find devices on your local network. If you said
no, a bar says "Local network access is turned off" and takes you to the privacy settings.

Open a computer to see its shared folders. A strip at the top shows whether you are connected
(**Not Connected**, **Connected as: Guest**, **Connected as:** *name*) and buttons as available:
**Share Screen…**, **Remote Desktop…** (Windows PCs, needs the Windows App), **Connect As…** and
**Disconnect**. Opening a shared folder connects to it. Name and password are entered in the macOS
dialog, which can save them in your keychain; MacExplorer doesn't see them. Only for
[your servers](#your-servers) you can save a password in MacExplorer itself.

### Connect to a server or map a network drive

**Go ▸ Connect to Server…** (⌘K) and **Tools ▸ Map Network Drive…** open the same sheet:

1. Under **Folder:**, type the address, for example `smb://server/share` or `\\server\share`, or
   click **Browse** to pick a computer.
2. Leave **Reconnect at login** on to connect again automatically every time MacExplorer starts.
3. Optionally check **Connect using different credentials**, and give a **Label:** (such as `Z:`,
   shown next to the name).
4. Click **Connect**.

The share opens in the tab and appears under **This Mac ▸ Network locations**. A mapped share that
isn't connected is shown dimmed as "Disconnected"; open it to connect again.

> **Coming from Windows.** A Mac has no network drive letters. A mapped drive is a saved connection
> that MacExplorer restores at login. Use the **Label** for the letter you are used to.

**Addresses you can use** (in Connect to Server, the address bar and **Go ▸ Go to Folder…**; more
address forms in [Navigating](02-navigation.md#what-you-can-type)):

| You type | Connects with |
|---|---|
| `\\server\share\folder` or `smb://server/share/folder` | SMB (Windows file sharing) |
| `\\server@SSL@443\DavWWWRoot\folder` or `https://server/folder` | WebDAV |
| `nfs://server/path` | NFS |
| `ftp://server` | FTP (read-only) |
| `afp://server` | AFP, only on macOS versions that still include it |
| `vnc://`, `ssh://`, `rdp://` | Opens Screen Sharing, Terminal or your Remote Desktop app |

To show network paths in Windows style (`\\server\share`) in the address bar, set **Settings ▸
Navigation ▸ Address bar ▸ Show network paths as**. **Edit ▸ Copy Path As ▸ Copy as UNC Path** copies
the Windows form of a path on a share. Hidden `$` shares appear when you turn on **Settings ▸
Navigation ▸ This Mac and Network ▸ Show hidden shares ($)**.

### Disconnect

| Command | Effect |
|---|---|
| **Eject** (⌘E) | Disconnects the share and **keeps** the saved mapping. |
| **Tools ▸ Network ▸ Disconnect** | Disconnects and **removes** the saved mapping (Windows behavior). |
| **Tools ▸ Disconnect Network Drive…** | Lists all mappings with their status; check the ones to disconnect and remove. |

**Tools ▸ Network ▸** also holds **Connect As…**, **Forget Password…** (removes the saved password
from your keychain), **Share Screen…**, **Remote Desktop…**, **Connect with SSH…**, **Open Device
Webpage** (routers, printers, media devices), **Copy Server Address** and **Reconnect at Login**.

### Network locations for websites and FTP

**Tools ▸ Add a Network Location…** saves a WebDAV, FTP or SMB address under **This Mac ▸ Network
locations** without connecting: enter the address, the user name for FTP (or **Log on
anonymously**), and a name. MacExplorer connects when you open it. **Remove Network Location**
deletes the entry.

### Good to know about shares

- **Deleting** on most shares can't use the Trash: MacExplorer asks whether to delete the items
  immediately. This can't be undone.
- **Changes by other people** are picked up: the open folder is refreshed every few seconds while
  its window is active.
- MacExplorer **never writes `.DS_Store` files** to shares.
- **Settings ▸ View ▸ Network and slow volumes** lets you turn off thumbnails, folder previews,
  custom icons and item counts on slow shares, and sets the size up to which previews load
  automatically.
- Not available on the Mac: Offline Files and Sync Center, HomeGroup. To share your own folders, see
  [Share and AirDrop](05-files-and-folders.md#share-and-airdrop).

## Your servers

Keep the servers you use in one list, with every way into them. Files open inside MacExplorer; Terminal,
Remote Desktop and Screen Sharing open the app for the job with the right address and user.

### Add a server

Click **+** next to **Servers** at the bottom of the navigation pane, or choose **Go ▸ Servers ▸ New Server…**:

1. Type the **Address**, for example `nas.local` or `192.168.1.20`. You can also paste a link such as
   `smb://nas/photos`, `\\server\share`, `ssh://admin@web1:2222` or `rdp://office-pc`; MacExplorer puts
   the parts into the right fields.
2. Give it a **Name**, or leave it empty to use the address.
3. Choose the **System**. MacExplorer suggests the ways in that fit it.
4. Optionally choose a **Group** or type a new one.
5. Check the **Ways in**: user, port and shared folder are optional. The first way in is the default; the
   arrows change the order, **Add Way In** adds another one.

| Way in | Opens |
|---|---|
| Files (SMB, WebDAV, NFS, FTP) | The folder in MacExplorer. FTP is read-only |
| Terminal (SSH) | Terminal |
| Remote Desktop | The Windows App |
| Screen Sharing | Screen Sharing |

### Save a password

Files (SMB, WebDAV, FTP) and Terminal have a **Password** field below the user. It is optional: enter a
user, then the password, and MacExplorer signs in without asking from then on.

- The password goes to your **keychain**, not to the server list and not into exported settings. A saved
  one is never shown; type a new one to replace it, or click **Delete**.
- It belongs to this user on this server. After you change the address, the user or the port, enter it again.
- If the server refuses it, for example because it was changed, macOS asks for the right one. Change the
  saved one with **Edit Server…**.
- **Terminal:** MacExplorer answers the password question once. Everything else, such as a new host key or
  a one-time code, is yours to answer.
- **Remote Desktop** and **Screen Sharing** can't take a password from MacExplorer. Let the Windows App or
  Screen Sharing remember it. NFS has no passwords, and servers from your SSH configuration sign in as
  that file says.
- macOS may ask once whether MacExplorer may use the saved password, also after an update. Choose
  **Always Allow**.

A password inside a pasted link is dropped; type it into the field.

### Connect

| Do this | Result |
|---|---|
| Click a server | Connects with its first way in |
| Click the arrow of a server, then a way in | Connects with that one |
| Click a group | Shows its servers with their status and a button for every way in |
| **Go ▸ Servers ▸ Show All Servers** | Shows all servers in one list |
| ⌥⌘P, then the name of the server | Finds and connects to it |
| Drop files on a server | Copies them to its folder; the server has to be connected |
| Right-click a server | **Connect Using ▸**, **Edit Server…**, **Copy Address**, **Disconnect** and more |

Drag servers and groups to put them in order or to move a server into another group. **Remove…** only
takes the entry off the list; nothing changes on the server. When you remove a group, MacExplorer asks
whether its servers stay in the list without a group or go too. **Edit ▸ Undo** brings everything back,
except saved passwords: those are deleted from your keychain with the server.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../images/servers-dark.png">
  <img src="../images/servers-light.png" alt="The overview of all servers in two groups, each with its status and buttons for files, Terminal, Remote Desktop and Screen Sharing; the navigation pane shows the same servers">
</picture>

### Is the server there?

MacExplorer checks a server when you open it, when you open a group, and when you choose **Check Again**.
It never checks in the background.

| Status | Means |
|---|---|
| Reachable | At least one way in answers. The line below names the ones that don't |
| Doesn't answer | The computer is there, but none of its ways in answers |
| Not reachable | No answer: the computer may be off, asleep or in another network |
| Unknown | Not checked yet, or it can't be checked, for example because macOS does not allow access to the local network |

*Reachable* does not mean that your password is right. Connecting never waits for the check.

### Take over servers you already have

- **Network page and connected shares:** right-click a computer or a share and choose **Add to
  Servers…**.
- **Connect to Server…** (⌘K): turn on **Keep in the server list**.
- **SSH:** **Go ▸ Servers ▸ Import from SSH Configuration…** lists the hosts of `~/.ssh/config`. Check
  the ones you want. The file is only read, and Terminal keeps using its settings and keys.

## iCloud Drive and other cloud storage

**iCloud Drive** (⇧⌘I) and the folders of other cloud apps that use the macOS file provider system
(for example OneDrive, Google Drive or Dropbox) appear in the navigation pane and in **Go ▸ Cloud
Storage ▸**. Hide them with **Settings ▸ Navigation ▸ Navigation pane ▸ Show iCloud Drive and cloud
providers**.

Inside cloud folders a **Status** column and small icons show where each file is:

| Status | Meaning |
|---|---|
| Always available on this device | Kept downloaded, never removed to save space (Finder: "Keep Downloaded"). |
| Available on this device | Downloaded; macOS may remove the local copy when space is low. |
| Available when online | Only in the cloud; opening it downloads it. |
| Sync pending (45 %) | Uploading or downloading. |
| Sync paused, Sync error, Conflict, Excluded from sync | Needs your attention; the tooltip explains the error. |

**Tools ▸ Cloud Files ▸** (also a submenu named after the provider in the context menu):

| Command | Does |
|---|---|
| Download Now | Downloads the selection without opening it. |
| Always Keep on This Device | Keeps the selection downloaded (Windows: "Always keep on this device"). |
| Free Up Space | Removes the local copy; the file stays in the cloud. |
| Free Up Space in OneDrive… (the name of the cloud) | The same for a whole cloud, see [below](#free-up-space-in-the-cloud). |
| Pause Syncing | Pauses syncing, for providers that support it. |
| Don’t Sync This Item | Stops syncing the item; it is removed from your other devices. |
| Resolve Conflicts… | Shows the conflicting versions with **Keep This Version**, **Keep Both** and **Keep All**. |
| Open Provider App, iCloud Settings… | Opens the cloud app or the iCloud settings. |

MacExplorer never downloads cloud-only files in the background: thumbnails come from the provider,
and folder sizes, searches and previews don't download anything. Quick Look downloads a file when
you ask to see it (**Settings ▸ View ▸ Preview pane and Quick Look ▸ Download cloud-only files for
Quick Look**).

Opening a file that is only in the cloud downloads it. Opening a folder loads its list, but not the
files in it. The details pane says so for each item.

### Free up space in the cloud

A file that is safely in the cloud does not have to use space on your Mac as well. MacExplorer can
remove the local copies in three ways:

- **After uploading**: in **Settings ▸ Files ▸ Cloud** choose for each cloud when files you copy, move or
  save there with MacExplorer are freed: right after the upload, or after 1 or 7 days without opening.
  The default is **Never**.
- **A whole cloud at once**: right-click the cloud in the navigation pane and choose **Free Up Space in
  …**. MacExplorer first counts what is on this Mac, what can be freed and what stays, without
  downloading anything. You can limit it to files you haven't opened for 30 or 90 days.
- **By itself, regularly**: the [automatic rule](13-automation.md#automatic-rules) **Keep cloud folders
  lean** frees files you haven't opened for 30 days.

MacExplorer frees a file only when macOS reports it as uploaded. These files stay on your Mac: files
that are not uploaded yet, have a sync error or a conflict, are open in an app, changed a moment ago, or
are marked **Always Keep on This Device**. When MacExplorer cannot find out whether a file is uploaded,
it stays, too. Nothing is deleted from the cloud.

If a cloud app doesn't let MacExplorer free space, MacExplorer tells you once and stops asking. Your
files stay as they are. Free the space in the cloud app instead, or choose **Try Again** in **Settings ▸
Files ▸ Cloud**.

### Download files only when you need them

Whether a cloud shows files without downloading them is decided in the settings of its own app.
MacExplorer cannot change the settings of another app.

- **Google Drive**: open the settings of Google Drive for desktop, choose **Folders from Drive** (or
  **Google Drive**) and select **Stream files**. With **Mirror files** everything in My Drive is always
  on your Mac, and Free Up Space has no effect there. Before you switch from Mirror to Stream, wait
  until everything is uploaded, and check that before you delete the old local folder. Shared drives are
  always streamed.
- **OneDrive**: files are downloaded on demand by default. Folders marked **Always Keep on This Device**
  are downloaded completely, including everything added to them later. Turn the mark off for folders
  that don't have to be on your Mac.
- **iCloud Drive**: turn on **System Settings ▸ your name ▸ iCloud ▸ Drive ▸ Optimize Mac Storage**.
  macOS then removes local copies by itself when space runs low.
- **Other clouds**: look for "online-only", "on-demand" or "virtual files" in the settings of the app.

Moving items out of iCloud Drive or deleting them there removes them from all your devices;
MacExplorer warns you first (**Settings ▸ Files ▸ Delete and Trash ▸ Show warning before removing
from iCloud Drive**).

Some cloud apps add their own commands (View online, Version history, Copy link) only to Finder's
menus. Use **File ▸ Show in Finder** for those.

## Phones and cameras

Cameras, iPhones, iPads and Android phones in photo transfer (PTP) mode appear under **Devices and
drives** and in the navigation pane (**Settings ▸ Navigation ▸ Navigation pane ▸ Show connected
devices (iPhone, cameras)**). Unlock an iPhone or iPad and tap **Trust** first.

- Browse the folders (for example `DCIM`) with thumbnails, Quick Look the photos and copy them out
  with drag and drop or ⌘C and ⌘V.
- **Delete from Device…** removes photos from the device after asking.
- You can't copy files onto a phone or camera, rename or create folders there.

**Import Pictures and Videos…** (Tools ▸ Drive, or the device's context menu) imports everything at
once:

| Field | Choices |
|---|---|
| Import to: | Default: your Pictures folder. |
| Subfolders: | None, Year, Year-Month (group by month), Date taken |
| Delete from device after importing | Off by default |

Photos you imported before are recognized and skipped. **Open Photos** hands the import to the
Photos app instead.

**File ▸ Import from iPhone or iPad ▸** uses your iPhone's camera to take a photo or scan a document
straight into the open folder (Continuity Camera).

An Android phone in file transfer (MTP) mode shows "Switch your phone to “Transfer photos (PTP)” to
see its photos here, or use a file transfer app." Backups and syncing of an iPhone or iPad stay in
Finder; select the device in Finder's sidebar.

## Archives as folders

ZIP files open like folders, and 7z, RAR, tar, ISO and CAB archives open read-only: you can browse
them, preview files and copy items out. Archives also expand in the navigation pane. See
[Compress and extract](05-files-and-folders.md#compress-and-extract) for everything about archives.

## The Trash

The Trash (the Windows **Recycle Bin**) collects what you delete from every connected drive in one
place. Open it with **Go ▸ Trash** (⇧⌘B) or **Trash** in the navigation pane. The icon shows
whether the Trash is empty or full.

- The Details view shows **Original Location** and **Date Deleted**; sort or group by them.
- Select items and click **Restore Selected Items** (or **File ▸ Restore**) to put them back.
  **Restore All Items** and **Restore To…** are next to it. Dragging items out, or cutting and
  pasting them, restores them to that folder.
- **Empty Trash** (⇧⌘⌫) asks first and deletes everything permanently. **Empty Trash on This
  Volume…** empties only the Trash of one drive.
- Double-clicking an item in the Trash shows its Properties, as on Windows. Choose Quick Look
  instead in **Settings ▸ Files ▸ Delete and Trash ▸ Double-clicking an item in the Trash**.
- In the Windows preset, ⌘⌫ and ⌦ inside the Trash delete permanently (after asking). In the
  Finder preset ⌘⌫ restores the item, like Finder's Put Back.

How you delete items is described in [Delete, the Trash and
restoring](05-files-and-folders.md#delete-the-trash-and-restoring).

**Full Disk Access.** macOS lets apps see the contents of the Trash only with Full Disk Access.
Without it, deleting still works, but the Trash view shows "MacExplorer needs Full Disk Access to
show the Trash." with a button that opens the privacy settings (System Settings ▸ Privacy &
Security ▸ Full Disk Access). The view updates as soon as you allow it.

**Trash settings** (**MacExplorer ▸ Trash Settings…**, or **Settings ▸ Files ▸ Delete and Trash**):

| Setting | Default |
|---|---|
| Display delete confirmation dialog | Off |
| Don’t move items to the Trash. Remove items immediately when deleted. (per drive) | Off |
| On removable drives, deleting: Moves items to the Trash / Deletes items immediately (like Windows) | Moves items to the Trash |
| When ejecting a drive with items in the Trash: Ask / Eject and keep the items / Empty them, then eject | Ask |
| Show a note about items on disconnected drives | On |
| Show items deleted on other computers on external drives | Off |
| Limit the Trash size to: | No limit |
| Double-clicking an item in the Trash: Shows its properties / Opens Quick Look | Shows its properties |
| Play sound effects when moving items to the Trash and emptying it (Settings ▸ General) | On |

Removing items automatically after 30 days is a Finder setting (Finder ▸ Settings ▸ Advanced).
**Settings ▸ Files ▸ Delete and Trash** shows whether it is on ("Remove items from the Trash after
30 days: On (set in Finder)"); macOS, not MacExplorer, removes those items.

**Drives that aren't connected.** Items deleted from a USB drive stay on that drive. While it is
disconnected, they aren't shown, and a note at the bottom of the Trash says how many items are on
which drive; **Show** lists them. They reappear when you connect the drive. **Show items deleted on
other computers on external drives** also lists items another Mac or a Windows PC left in a drive's
Trash or Recycle Bin, so you can restore or remove them.

The Trash in the Dock belongs to Finder and keeps working: dropping items there moves them to the
Trash too.

## Libraries

Libraries combine several folders into one view, as on Windows. They are hidden by default; show
them with **Settings ▸ Navigation ▸ Navigation pane ▸ Show libraries**, **View ▸ Navigation Pane ▸
Show Libraries** or **Go ▸ Libraries**.

The default libraries are **Documents**, **Music**, **Pictures**, **Videos** (your Movies folder),
**Camera Roll** and **Saved Pictures**, each only when its folder exists. A library shows the
contents of all its folders, grouped by folder; **View ▸ Arrange By ▸** arranges them by author,
date, album, rating and more.

| To | Use |
|---|---|
| Add a folder to a library | **File ▸ Include in Library ▸**, or **+** in the library's Properties |
| Choose where new items go | **Tools ▸ Libraries ▸ Set Save Location ▸** |
| Change the folder type | **Tools ▸ Libraries ▸ Optimize Library For ▸** |
| Create, delete or restore libraries | **New Library…**, **Delete Library…** (the folders stay), **Restore Default Libraries** in **Tools ▸ Libraries ▸** |
| See everything about a library | **Tools ▸ Libraries ▸ Manage Library…** or ⌘I |

Pasting or dropping items into a library saves them in its save location.

## Tags

Every tag you use appears under **Tags** in the navigation pane (your chosen tags and the five you
used last) and in **Go ▸ Tags ▸**. Click a tag to see all items with that tag on your Mac, wherever
they are. This is a live search: items appear and disappear as you tag and untag them.

- **All Tags…** at the end of the list shows every tag with its color and number of items.
- Type into the search box to search within a tag; **Save Search…** saves the tag view.
- **Edit ▸ Find ▸ Show All Items with This Color** shows everything with the tag color of the
  selected item.
- Control-click a tag for **Rename Tag…**, **Tag Color ▸**, **Delete Tag…**, **Add to Favorite
  Tags** and **Remove from Navigation Pane**.
- Drop items onto a tag to tag them.

Tag views use the Spotlight index, so items on drives that Spotlight doesn't index are not found.
Network shares are included only with **Settings ▸ Search ▸ Search scope ▸ Include connected servers
in tag views**. How to tag items: [Tags](05-files-and-folders.md#tags).

## Special folders

| Folder | Notes |
|---|---|
| Home folder (⇧⌘H) | Your user folder (`/Users/alex` for a user named alex). Windows: `%USERPROFILE%`. |
| Desktop (⇧⌘D), Documents (⇧⌘O), Downloads (⌥⌘L), Pictures, Music, Movies | Pinned in the navigation pane by default. Movies is the Mac's Videos folder. |
| Applications (⇧⌘A), Utilities (⇧⌘U) | Your apps and the system's apps in one view; new items go to `/Applications`. |
| Library (⇧⌘L) | Your hidden Library folder (`~/Library`), the Mac's AppData. |
| Recents (⇧⌘F) | Opens Home with the Recent section. |
| iCloud Drive (⇧⌘I) | See [iCloud Drive and other cloud storage](#icloud-drive-and-other-cloud-storage). |
| AirDrop (⇧⌘R) | Opens the AirDrop window. |

When the Mac runs in another language, folders show their translated names (in German
"Schreibtisch", "Dokumente", "Bilder"), while their real names on disk stay English. You can type
either in the address bar, and Copy as Path always copies the real path. The address bar also
understands Windows shortcuts such as `%USERPROFILE%\Desktop` and `shell:Downloads`.

---

Previous: [7. Search](07-search.md) · Next: [9. Settings](09-settings.md) · [Contents](../USER_GUIDE.md)
