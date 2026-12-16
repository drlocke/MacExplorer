# MacExplorer research: gap supplement for drives, devices and network (DEVICES-G)

This file adds the features that the completeness review found missing from `devices.md` (DEV-001 to DEV-205). It covers two gaps. **DEV-GAP-1** is remote access to computers in the Network view: Finder's computer header with "Share Screen…" and "Connect As…", the share list after connecting, and the Windows counterpart, Remote Desktop. **DEV-GAP-2** covers how ejecting a drive interacts with the Recycle Bin (Trash): the delete policy for removable drives, an optional warning before eject, how the Recycle Bin view and the undo stack change when a volume leaves or comes back, and some related edge cases found during the research. The fields and conventions match `devices.md` (⌘ ⌥ ⌃ ⇧ ⌫ ⌦ ↩; feasibility full/partial/not-applicable; P0/P1/P2; "verify" marks details to confirm on a live Windows 11 25H2 machine or on macOS 26). Facts checked on the development Mac (macOS 27.0 build 26A428, Xcode SDK 26.5) are marked "(verified locally)". The session's web-search budget was used up before this supplement, so the pages listed under Sources were fetched directly. The Windows 10 ribbon's "Connect with Remote Desktop Connection" command comes from the existing inventory (`menus.md` CMD-156) and from knowledge. It is marked for verification.

Existing entries this file builds on: DEV-014 (Eject), DEV-015 (Eject All), DEV-041 to DEV-046 (Network discovery, share list, mapping, credentials), DEV-048 (Disconnect), DEV-094 to DEV-106 (Recycle Bin), DEV-121 (OS metadata files), DEV-201 (Local Network privacy), NAV-153 (volume ejected while open), OPS-003 (cut-state lifecycle), OPS-048 (network interruption), OPS-106 to OPS-111 (undo), CMD-156 and CMD-276 (Network commands and context menus).

---

### A. Network computers: Share Screen, Remote Desktop and the computer header (DEV-GAP-1)

#### DEVICES-G1 — Computer header in the Network view (connection status, "Share Screen…", "Connect As…" / "Disconnect")
- **Windows:** Explorer has no such header. Opening a computer in the Network folder (`\\SERVER`) lists its shared folders and printers. If authentication is needed, Windows shows the "Enter network credentials" dialog first (DEV-043, DEV-046). The Windows 8/8.1/10 ribbon has a contextual **Network** tab (Properties, Open, Map network drive, Open Network and Sharing Center, Add devices and printers, View device webpage, **Connect with Remote Desktop Connection**; see CMD-156). Windows 11 has no ribbon, and the command bar in Network offers only "…" ▸ Map network drive / Disconnect network drive (verify on 25H2). The connection state ("which user am I connected as") is not shown anywhere. Windows allows only one set of credentials per server per logon session (DEV-046).
- **Shortcut:** none on Windows or in Finder. Mac: none by default. The commands can be assigned in the keymap. ↩ / ⌘↓ opens the computer (lists its shares).
- **Mac:** Finder's behaviour: when a computer in Network is opened, a strip at the top of the file area shows the connection status ("Not Connected", "Connected as: Guest", "Connected as: <name>") and the buttons **Share Screen…** (only when the computer offers screen sharing) and **Connect As…**. When connected as a registered user, the second button reads **Disconnect** (verify on macOS 26). Apple documents that double-clicking a computer reveals "Connect As", which leads to Guest / Registered User / Apple Account authentication and then to share selection, and that "Share Screen" can be clicked instead of mounting shares. MacExplorer implementation:
  - A `NetworkHostHeaderView` (SwiftUI in an `NSHostingView` pinned above the file list, the same slot as the DEV-042 banner) is shown for every *computer* location (virtual `macexplorer://network/<host-id>`), in all layouts including Columns.
  - Connection state comes from the mounted volumes: `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeURLForRemountingKey, .volumeIsLocalKey, .volumeNameKey])`, filtered to `volumeIsLocal == false`. The remount URL's `host` is compared case-insensitively with all known names of the host (Bonjour instance name, resolved `.local` host target, NetBIOS name, IP addresses; see DEVICES-G4). The URL's `user` component gives the user name. A guest session is detected from the user component ("guest", or an empty user; verify the exact form of guest remount URLs on macOS 26, for example with `mount | grep smbfs`). The header updates on `NSWorkspace.didMountNotification`/`didUnmountNotification`.
  - **Connect As…** calls `NetFSMountURLAsync` for `smb://<host>` with no share path, `kNAUIOptionKey: kNAUIOptionForceUI` and `kNetFSForceNewSessionKey: true` (keys verified in SDK 26.5, DEV-046). This shows the system NetAuth dialogs: "Connect As: Guest / Registered User / Using an Apple Account", Name, Password, "Remember this password in my keychain", then the volume picker. MacExplorer never sees the password. Afterwards `smbutil view -N //<host>` reuses the new session and fills the share list (DEV-043). Verify how an existing guest session and a new registered-user session coexist on macOS 26. If macOS refuses a second session, first ask "Disconnect the shares mounted as Guest?" and unmount them.
  - **Disconnect** unmounts every volume of that host (DEV-048 unmount path, busy handling with one aggregated error). Saved mappings (DEV-044) stay unless the user chose "Disconnect and forget".
  - **Share list after connecting:** the computer folder lists all shares (DEV-043). Mounted shares carry a small "connected" badge and open their mount path directly. Unmounted shares mount on open (DEV-044 mount path, reusing the session). Hidden `$` shares follow the DEV-043 setting.
  - **Share Screen…** goes to DEVICES-G2, and **Connect with Remote Desktop…** goes to DEVICES-G3. Each button appears only when DEVICES-G4 reports the capability.
- **Design:** A Mac-style header: the computer's icon (DEV-041 model icon), the name in `.headline`, the status in secondary text, and trailing bordered push buttons in Finder's order: [Share Screen…] [Connect As…] (or [Disconnect]). When the host is RDP-capable, a [Remote Desktop…] button goes before [Connect As…]. The same status and buttons appear in the Details pane when a computer is *selected* (the Windows details-pane counterpart). The header is an accessibility group, and each button has an accessibility label that includes the host name ("Share screen of Alex's Mac mini"). Localized strings (English/German): "Not Connected" / "Nicht verbunden", "Connected as: %@" / "Verbunden als: %@", "Guest" / "Gast", "Share Screen…" / "Bildschirm teilen …", "Connect As…" / "Verbinden als …", "Disconnect" / "Trennen". Compare the German strings with Finder's German localization (verify).
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G2 — "Share Screen…" (VNC through Screen Sharing)
- **Windows:** Explorer has no VNC or screen-sharing command. The functional counterpart is Remote Desktop (DEVICES-G3).
- **Shortcut:** none (Finder has none either). Mac: no default shortcut, so no conflict. The command can be assigned in the keymap. The command bar button and the context-menu item are the primary entry points.
- **Mac:**
  - **When:** the host advertises `_rfb._tcp`. Macs do this when Screen Sharing or Remote Management is on. Some third-party VNC servers (for example on Linux or Windows) register it too. `_rfb._tcp` must be listed in `NSBonjourServices` (DEV-042/DEV-201), or `NWBrowser` never sees it under Local Network privacy.
  - **Resolve:** the `NWBrowser` result endpoint is `.service(name:type:domain:interface:)`. Resolve it to host target and port with `DNSServiceResolve` (dns_sd; the reply gives `hosttarget`, for example `Alexs-Mac-mini.local.`, and the port, 5900 by default), or open a short `NWConnection` to the endpoint and read `currentPath?.remoteEndpoint`.
  - **URL:** `vnc://<hosttarget without trailing dot>`. Append `:<port>` only when it isn't 5900. IPv6 literals go in brackets. If the user is known from the current SMB session, prefill it as `vnc://user@host`. MacExplorer never puts passwords in the URL.
  - **Open:** `NSWorkspace.shared.open(url)` opens the default `vnc` handler. On macOS 27 that is **Screen Sharing** (`com.apple.ScreenSharing`, version 7.0, at `/System/Applications/Utilities/Screen Sharing.app`; it registers the `vnc` URL scheme and the `.vncloc` "VNC Internet Location" document type; verified locally). Setting "Screen sharing app: System default / Always use Screen Sharing": with the second option, use `NSWorkspace.shared.open([url], withApplicationAt: urlForApplication(withBundleIdentifier: "com.apple.ScreenSharing")!, configuration:)`, so a third-party VNC viewer that took over `vnc://` is bypassed.
  - **Security:** the viewer handles authentication and consent (credentials, Apple Account, "Ask for permission"). MacExplorer needs no TCC permission beyond Local Network. Multiple selection opens one session per computer. More than 4 at once asks "Open N screen sharing sessions?".
  - **Also:** a host typed in Connect to Server or the address bar as `vnc://…` opens the same way (DEVICES-G5; `nav.md` already routes `vnc://` in the address bar).
- **Design:** The label is "Share Screen…", Finder's wording. `menus.md` CMD-276's host item "Screen Sharing" should be renamed to this. Placement:
  - Computer context menu: Open · Open in New Tab · Open in New Window | **Share Screen…** · Connect with Remote Desktop… · Connect As… | Map Network Drive… · Pin to Quick Access · Create Shortcut | Open Device Webpage | Properties.
  - The DEVICES-G1 header.
  - A contextual command-bar group that appears when a computer is selected in Network: [Share Screen] [Remote Desktop] [Map network drive]. This is the Windows 10 Network-tab counterpart.
  - File menu "Share Screen…", enabled when the selection contains at least one capable computer.
  - The customizable toolbar palette.
  - Icon: SF Symbol `rectangle.inset.filled.and.person.filled` (verify availability in SF Symbols 7; fallback `display`).
  - Hosts without `_rfb._tcp`: the item is hidden in the context menu and header (as in Finder) and disabled in the command bar with the tooltip "This computer doesn't offer screen sharing." / "Dieser Computer bietet keine Bildschirmfreigabe an."
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G3 — "Connect with Remote Desktop…" (Windows' Remote Desktop entry point)
- **Windows:**
  - The Windows 8/8.1/10 ribbon's Network tab has **Connect with Remote Desktop Connection**. It is enabled when a computer is selected in the Network folder and starts `mstsc.exe /v:<computer>` (per CMD-156; verify on a live Windows 10 22H2).
  - The Windows 11 modern context menu for network computers (Open, Open in new window, Map network drive…, Pin to Quick access, Pin to Start, Create shortcut, Properties) and its command bar have no Remote Desktop command (verify on 25H2). Users start "Remote Desktop Connection" (MSTSC) or Windows App instead.
  - The host must run Windows Pro (or Enterprise/Education) with Remote Desktop turned on. The default port is TCP/UDP 3389.
  - Microsoft names Windows App as the client for connecting from macOS.
- **Shortcut:** none. Mac: none by default (keymap-assignable).
- **Mac:** macOS has no built-in RDP client.
  - **Detect a client:** `NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.rdc.macos")` (Windows App), otherwise any app returned by `NSWorkspace.shared.urlsForApplications(toOpen: UTType("com.microsoft.uti.rdpfile")!)`. This also finds Royal TSX, Jump Desktop and other clients that claim `.rdp`. Verified locally: Windows App 11.4.2 has bundle ID `com.microsoft.rdc.macos`, registers the URL schemes `rdp` and `ms-rd`, owns `.rdp`/`.rdpw` (`LSHandlerRank` Owner), and exports the UTI `com.microsoft.uti.rdpfile`.
  - **Launch (preferred):** write a temporary `.rdp` file to `~/Library/Caches/<bundle-id>/RDP/<host>.rdp` (UTF-8, CRLF) containing `full address:s:<host>[:<port>]` and `prompt for credentials on client:i:1`. Add `username:s:<DOMAIN\user>` only when the user is known from the current SMB session. Open the file with the chosen client (`NSWorkspace.shared.open([file], withApplicationAt:configuration:)`). Delete these files at app launch.
  - **Launch (fallback):** the legacy URI `rdp://full%20address=s:<host>:3389`, which Microsoft documents as supported by the macOS client. Do not use `ms-rd:`: Microsoft documents it only for the Windows Desktop client (the `subscribe` command).
  - **No client installed:** alert "To connect with Remote Desktop, install Windows App." with [Open App Store] and [Cancel]. The App Store product page for Windows App is ID 1295203466 (verify that the ID is unchanged after the 2024 rename).
  - **Availability:** DEVICES-G4 (port probe). MacExplorer never handles the RDP password. The client stores it in its own Keychain items.
- **Design:** The label is "Connect with Remote Desktop…" (Windows wording, shortened from "…Remote Desktop Connection" because the Mac client is not called that; German: "Mit Remotedesktop verbinden …"; compare with Windows' German ribbon string, verify). The item goes under Share Screen… in the context menu, in the contextual command-bar group ([Remote Desktop]) and in the header (DEVICES-G1). Icon: SF Symbol `pc`. The item is shown for Windows-classified hosts and for hosts with port 3389 open. In the command bar it is always present but disabled (with a tooltip) for hosts that fail the probe.
- **Feasibility:** partial (needs a third-party client, normally Microsoft's free Windows App; RDP availability is detected heuristically)
- **Priority:** P2

#### DEVICES-G4 — Remote-access capability detection and host merging
- **Windows:** Explorer does not probe for remote-access services. Its Remote Desktop ribbon button was enabled for any selected computer, and a failure surfaced only inside MSTSC ("Remote Desktop can't connect to the remote computer…") (verify).
- **Shortcut:** none
- **Mac:**
  - **Capability model:** every discovered computer (DEV-041) gets `RemoteCapabilities { screenSharing: NWEndpoint?, rdp: (host, port)?, ssh: NWEndpoint?, deviceWebpage: URL? }`.
  - **Bonjour sources:** `_rfb._tcp` gives screen sharing. `_ssh._tcp` and `_sftp-ssh._tcp` give SSH, used for the optional "Connect with SSH…", which opens `ssh://user@host` in Terminal (Terminal registers the `ssh` and `telnet` URL schemes, verified locally; P2). `_http._tcp` gives the device webpage (DEV-057). Services come and go live through `NWBrowser` `browseResultsChangedHandler` (`.added`/`.removed`/`.changed`), so buttons appear and disappear without a refresh.
  - **Merging:** the Bonjour instance name is normally the same across `_smb._tcp`, `_rfb._tcp`, `_ssh._tcp` and `_device-info._tcp` for one Mac. The primary key is the instance name plus the resolved host target. WS-Discovery, SSDP and NetBIOS hosts (DEV-041) are joined by IP address. Two services that resolve to the same IPs belong to one computer item.
  - **RDP probe:** runs only for hosts that are classified as Windows (WS-Discovery `wsdp:Types` containing `pub:Computer`, a NetBIOS name, or the SMB server's native OS string, verify how to read it) or that were typed by the user. The probe opens `NWConnection(host: .init(name), port: 3389, using: .tcp)` and treats `.ready` within 1.5 s as capable, then cancels immediately. It runs lazily when a host is shown or selected, at most 4 in parallel, with results cached for 5 minutes. Hosts on non-local networks are probed only on explicit user action. The probe falls under Local Network privacy (the same prompt as DEV-042, `NSLocalNetworkUsageDescription`). A denied permission leaves the capability "unknown" and the command enabled.
- **Design:** The capabilities also show as a small row of symbols in the Details pane of a selected computer: `rectangle.inset.filled.and.person.filled` for screen sharing, `pc` for Remote Desktop, `terminal` for SSH. Each symbol has a tooltip.
- **Feasibility:** full (RDP detection is a heuristic port probe)
- **Priority:** P2

#### DEVICES-G5 — Remote-access addresses in "Connect to Server" and remote shortcuts
- **Windows:** "Map network drive" and the address bar accept only file-sharing paths. Remote Desktop connections are saved as `.rdp` files from MSTSC ("Save As"). "Create shortcut" on a network computer creates a `.lnk` to `\\SERVER` (CMD-276).
- **Shortcut:** Mac: ⌘K (Connect to Server, DEV-044), ⌘L / ⇧⌘G (address bar).
- **Mac:**
  - **Connect to Server (⌘K)** and the address bar accept `vnc://host[:port]`, `rdp://full%20address=s:host` and `ssh://user@host`. Instead of mounting, they hand the URL to the scheme's handler (`NSWorkspace.shared.urlForApplication(toOpen:)`). If there is no handler: "There's no app on this Mac to open “vnc://…”." Finder's Connect to Server also opens `vnc://` addresses in Screen Sharing (widely documented; verify on macOS 26; Apple's Connect to Server help page lists only SMB, NFS, WebDAV and FTP). These entries go into the same "Recent Servers" list as SMB servers, with their own icons.
  - **Create shortcut** on a computer offers a choice when it has remote capabilities: "Shortcut to the computer's shares" (an alias or `.inetloc` to `smb://host`, per OPS/DEV-173), "Screen Sharing shortcut" (a `.vncloc` file, the document type Screen Sharing registers, verified locally; a plist with `URL = vnc://host` (verify the exact `.vncloc` keys by saving one from Screen Sharing)), or "Remote Desktop shortcut" (an `.rdp` file as in DEVICES-G3, saved persistently). Double-clicking any of these in MacExplorer opens the handler app.
- **Design:** In the ⌘K sheet, a hint below the field: "Examples: smb://server/share, vnc://mac.local, rdp://…". The Create Shortcut choice is a small popover with three radio buttons. The default is the shares shortcut (Windows parity).
- **Feasibility:** full
- **Priority:** P2

---

### B. Eject, removable media and the Recycle Bin (DEV-GAP-2)

#### DEVICES-G6 — Delete policy on removable drives (Windows: no bin; macOS: per-volume Trash)
- **Windows:**
  - A Recycle Bin exists only on **fixed** drives. USB flash drives and memory cards (drive type `DRIVE_REMOVABLE`, from the device's removable-media bit) and network drives have none. Wikipedia sums it up: the bin only stores "files deleted from hard drives, not from removable media".
  - On these drives, Delete removes items permanently and **always** asks, whatever the "Display delete confirmation dialog" setting: "Are you sure you want to permanently delete this file?" (title "Delete File"; "…this folder?", "…these N items?") with [Yes] [No].
  - Such drives are not listed in Recycle Bin Properties.
  - External USB hard disks and SSDs report as fixed and get `$RECYCLE.BIN`. Some fast USB sticks also report as fixed and then get a bin too.
  - Per-volume settings live in `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\BitBucket\Volume\{GUID}` (`MaxCapacity`, `NukeOnDelete`).
- **Shortcut:** Mac: ⌘⌫ and ⌦ (delete, DEV-095); ⌥⌘⌫ and ⇧⌦ (delete immediately, DEV-097).
- **Mac:**
  - **Finder's behaviour:** Finder puts a `.Trashes/<uid>` folder on every writable local volume, USB sticks and SD cards included. Trashed items keep using space until the Trash is emptied. Verified locally on a FAT32 disk image: `trashItem` moved 5 MB to `/Volumes/GAPFAT/.Trashes/502/`, `volumeAvailableCapacity` stayed the same, and `df` showed the 5 MB free only after the folder was emptied. The uid folder is the real uid (502 on this Mac), even on FAT, which has no ownership.
  - **Setting:** "Deleting on removable drives: (•) Move to the Recycle Bin (macOS standard) ( ) Delete immediately (as in Windows)". This is a **decision point** for the core plan. The recommended default is "Move to the Recycle Bin", because it is undoable and matches macOS. DEVICES-G7 deals with the space still in use.
  - **Classification** mirrors Windows' rule:
    - DiskArbitration `kDADiskDescriptionMediaRemovableKey == true` (or `URLResourceValues.volumeIsRemovable`), `volumeIsLocal == true`, and **not a disk image**.
    - Disk images must be excluded explicitly. Verified locally, a mounted `.dmg` reports `DAMediaRemovable = 1`, `DAMediaEjectable = 1`, no `DADeviceInternal`, `DADeviceProtocol = "Virtual Interface"`, `DADeviceModel = "Disk Image"`, `DADeviceVendor = "Apple"`, and `diskutil info` shows "Protocol: Disk Image". Match on protocol "Virtual Interface" plus model "Disk Image".
    - SD cards in built-in readers (protocol "Secure Digital", internal but removable media) count as removable, as in Windows.
    - External SSDs and HDDs ("Removable Media: Fixed") keep the Trash, which is Windows parity for fixed external drives.
  - **Overrides:** the per-volume override from DEV-101 ("Don't move files to the Recycle Bin. Remove files immediately when deleted.") wins over the class default. It is keyed by `volumeUUIDString`. FAT/exFAT volumes have a UUID derived from the volume serial number that stayed the same across detach and re-attach (`68ECE6EE-…` both times, verified locally).
  - **"Delete immediately" mode:** Delete shows the DEV-097 permanent-delete confirmation every time (Windows parity) and registers no undo.
- **Design:**
  - Settings ▸ General ▸ Recycle Bin: the class setting.
  - Recycle Bin Properties (DEV-101): connected removable drives are listed with their effective setting and "(default for removable drives)".
  - The first time the user deletes on a removable drive in "Move" mode, a one-time inline tip in the status bar: "Items deleted from “KINGSTON” stay on the drive until you empty the Recycle Bin." with a [Settings…] link. The tip is dismissible and never shown again.
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G7 — Eject when the drive's Recycle Bin has items (optional "Empty and Eject")
- **Windows:** There is no check. Removable drives have no bin. Fixed external drives keep their `$RECYCLE.BIN` contents silently across eject: the items disappear from the Recycle Bin view and return when the drive is reconnected (DEVICES-G8).
- **Shortcut:** ⌘E (Eject, DEV-014); ⌥⌘E (Eject All, DEV-015). In the alert, ↩ = Eject and Esc = Cancel. "Empty and Eject" deliberately has no key equivalent.
- **Mac:**
  - **Finder's behaviour and the problem:** Finder ejects without asking (verify on macOS 26). The items keep using space and show up on Windows PCs as a `.Trashes` folder. On FAT/exFAT, AppleDouble companions come along: `trashItem` on the FAT test image created `._a.txt`, `._big.bin`, `.DS_Store` and `._.DS_Store` inside `.Trashes/502`, and the `.DS_Store` contains `ptbL`/`ptbN` put-back records (verified locally).
  - **Which ejects are checked:** only ejects started inside MacExplorer (⌘E, the sidebar ⏏ button, the context menu, dragging the volume to the Recycle Bin, Eject All, Disconnect), and only on removable and external physical volumes. Disk images and network volumes are excluded.
  - **Counting:** count the top-level entries of `/Volumes/X/.Trashes/<getuid()>`, excluding `.DS_Store` and `._*`. Sum `totalFileAllocatedSize` on a background task with a 1-second budget. If the budget runs out, the size is left out of the message.
  - **Locating the folder:** `FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false)` throws `NSFeatureUnsupportedError` (Cocoa error 3328, underlying `ENOENT`) while the volume has no per-user trash yet (verified locally). Treat that as "empty". Never pass `create: true` from a scan, because that would create `.Trashes` on the stick. On APFS the `.Trashes` root itself is not listable by the user ("Permission denied", verified locally), so open `<uid>` directly. If counting fails for any reason (permission, TCC), skip the check. The check must never block an eject.
  - **Alert (sheet on the window):**
    - Message: "The Recycle Bin contains 3 items from “KINGSTON”."
    - Informative text: "They still use 1.2 GB on the drive. If you eject now, they stay on the drive and appear in the Recycle Bin again the next time you connect it."
    - Buttons: [Eject] (default), [Empty and Eject] (`hasDestructiveAction = true`), [Cancel].
    - Suppression checkbox "Don't ask again". It only turns the check off (plain eject in future) and never silently empties.
  - **Settings:** Settings ▸ General ▸ Recycle Bin: "When ejecting a drive that has items in the Recycle Bin: Ask (default) / Eject and keep the items / Empty the items, then eject". The third option can be chosen only there, never through the suppression checkbox.
  - **Empty and Eject:**
    1. Delete the contents of `.Trashes/<uid>` with the DEV-100 engine (locked items, progress in the operations panel).
    2. Drop the matching DEV-095 records. The DEVICES-G9 undo entries that pointed into this trash become "no longer in the Recycle Bin" (OPS-109 message).
    3. Eject (DEV-014).

    If emptying fails partly, do not eject. Show the errors with [Eject Anyway] [Cancel].
  - **Eject All** shows one aggregated alert: "The Recycle Bin contains items from 2 drives: “KINGSTON” (3 items, 1.2 GB), “SD CARD” (1 item, 20 MB)." [Eject All] [Empty and Eject All] [Cancel].
  - **Ejects started elsewhere** (Finder, the menu bar, `diskutil`, pulling the cable) are not intercepted. MacExplorer must **not** register `DARegisterDiskUnmountApprovalCallback`/`DARegisterDiskEjectApprovalCallback` (both present in SDK 26.5, verified) to hold other apps' ejects for a prompt. That would make ejects fail system-wide while MacExplorer runs.
- **Design:** A standard Mac alert with the drive icon. German strings: "Der Papierkorb enthält 3 Objekte von „KINGSTON“.", "Auswerfen", "Leeren und auswerfen", "Abbrechen", "Nicht mehr fragen". The Recycle Bin sidebar row shows a per-volume count in the tooltip ("3 items on KINGSTON").
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G8 — Recycle Bin view when a volume leaves or returns
- **Windows:**
  - Items in a disconnected drive's bin disappear from the Recycle Bin view at once (shell change notifications). The icon switches to "empty" when nothing is left, and the items reappear when the drive is reconnected.
  - "Empty Recycle Bin", "Restore all items", the item count and the details pane total cover connected drives only.
  - A damaged bin on a reconnected drive can trigger "The Recycle Bin on E:\ is corrupted. Do you want to empty the Recycle Bin for this drive?"
- **Shortcut:** none
- **Mac:** Finder's Trash window likewise shows only the `.Trashes` of mounted volumes (verify on macOS 26). MacExplorer:
  - **`NSWorkspace.willUnmountNotification`** (it arrived about 0.2 s before `didUnmountNotification` in a local `diskutil eject` test): cancel enumerations, size calculations, thumbnail and Quick Look requests for `/Volumes/X/.Trashes/<uid>`. Ordinary open descriptors block the unmount: an open file made `diskutil eject` fail with "Unmount was dissented by PID …" (verified locally). `O_EVTONLY` `DispatchSource` watchers and FSEvents streams on the trash folder do **not** block the eject, and the DispatchSource receives `.revoke` afterwards (verified locally).
  - **`didUnmountNotification`**, or DiskArbitration `DARegisterDiskDisappearedCallback` for surprise removal:
    - Remove the rows under that volume and drop them from the selection.
    - Update the status-bar count, the Details pane total, the empty/full icon (DEV-103) and the enabled state of Restore/Empty.
    - A running Restore or Empty that still has items on that volume reports "The drive “KINGSTON” was disconnected. N items weren't restored." with [Show Details].
  - **Records survive:** DEV-095 records are kept, with `trashVolumeUUID`. An optional footer (setting, default on): "3 items on “KINGSTON” aren't shown because the drive isn't connected." [Show] opens a read-only list (name, original location, date deleted) from the records. This is a Mac extra that Windows lacks.
  - **Empty Recycle Bin** (DEV-100) counts only connected items. When records show absent volumes, its confirmation adds "Items on drives that aren't connected aren't affected."
  - **`didMountNotification`:** match `volumeUUIDString`, re-scan that volume's `<uid>` folder and reconcile:
    - Rows that are found again get their record back.
    - Records whose items are gone (emptied on another Mac, deleted on Windows) are dropped.
    - Items without a record take their original location from `ptbL`/`ptbN` in the trash's `.DS_Store` (written by `trashItem` on FAT, verified locally) or show "Unknown".
    - The mount point can change (`/Volumes/KINGSTON 1`), so records store paths relative to the volume root.
  - **Date Deleted on FAT/exFAT:** `addedToDirectoryDate` returned nil on the FAT image (it works on APFS; both verified locally), so it comes from the record or shows "Unknown".
  - **Unreadable trash on a reconnected drive:** an inline error row "The Recycle Bin items on “X” can't be read." with [Get Info], instead of Windows' "corrupted, empty?" prompt. MacExplorer never empties a bin automatically.
- **Design:** The footer uses secondary text with an info symbol. The absent-drive list is dimmed. Restore is disabled there, with the tooltip "Connect “KINGSTON” to restore these items."
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G9 — Undo and redo entries that depend on a disconnected volume
- **Windows:** The undo history keeps the entry. Ctrl+Z after the drive was removed fails because the items can't be found. Explorer shows an "Item Not Found" style error or silently does nothing (verify on 25H2). Entries are never removed.
- **Shortcut:** ⌘Z (Undo), ⇧⌘Z (Redo).
- **Mac:**
  - **Volumes per record:** each undo record in the OPS-106 coordinator stores the set of volume UUIDs it touches: the trash location for Move to Recycle Bin, the destination for Copy/New/Rename/Duplicate/Create shortcut/Extract/Compress, and both source and destination for Move.
  - **Unmount and remount:** on `didUnmount`, mark the affected records `.volumeUnavailable(name)`. On `didMount` of the same UUID, clear the mark. When the undo runs, OPS-110 still validates the items by volume-relative path plus size plus modification date, and by file ID only where `volumeSupportsPersistentIDs` is true (true on the APFS image, false on the FAT image, verified locally).
  - **Menu:** Edit ▸ Undo keeps its title ("Undo Move to Recycle Bin") and stays enabled. The window controller implements `undo:`/`redo:` and `validateMenuItem(_:)`. It checks the top record *before* calling `UndoManager.undo()`, so a blocked entry is never popped.
  - **Alert:** "Can't undo “Move to Recycle Bin”." / "The items are on “KINGSTON”, which isn't connected. Connect the drive and try again, or skip this step to undo earlier actions." Buttons: [OK] (default; the entry stays) and [Skip This Step] (the entry is discarded, and the next ⌘Z undoes the previous action).
  - **Skip implementation:** call `undo()` with the coordinator in discard mode, so the handler registers nothing. `UndoManager` then drops the group and creates no redo entry. Verified locally with a test harness: after undoing a no-op group, `canRedo == false` and the previous action's name became `undoActionName`.
  - **Mixed records** (part of the items on the missing volume): "Some items are on “KINGSTON”, which isn't connected." [Undo Remaining] [Cancel]. This follows the OPS-110 pattern: the remaining part is undone and the missing part is discarded.
  - **Redo:** redo records follow the same rules.
  - **No nagging:** a volume leaving never produces a message by itself. The explanation appears only when the user invokes Undo.
- **Design:** The context-menu "Undo …" item (OPS-106) behaves the same way. The alert is a sheet on the active window. German: "„In den Papierkorb legen“ kann nicht widerrufen werden.", "Diesen Schritt überspringen".
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G10 — Eject while MacExplorer's own operations, views or a pending Cut use the volume
- **Windows:**
  - Ejecting while Explorer copies to or from the drive fails with "Problem Ejecting USB Mass Storage Device — This device is currently in use…" (DEV-014). Explorer doesn't say that it is itself the user.
  - Pulling a drive during a copy ends the job with an error dialog that has [Try Again] [Skip] [Cancel] (for example "The device is not ready."; verify the exact text).
  - A pending cut keeps its paths on the clipboard. Pasting after the drive is gone fails as "Item Not Found" (OPS). After reconnecting (same drive letter), the paste works again.
- **Shortcut:** ⌘E
- **Mac:**
  - **Own operations first:** before any eject or disconnect, check MacExplorer's operation queue for jobs whose source or destination is on the volume. Alert: "“KINGSTON” is being used by MacExplorer (Copying 12 items to “KINGSTON”)." [Stop and Eject] [Cancel]. Stop cancels the job (the copy engine removes its partial files), waits until its descriptors are closed, then ejects.
  - **Other in-app users are released without asking** (extends DEV-014 and NAV-153): tabs and history move to This Mac; the preview pane and Quick Look close; thumbnail and Spotlight/crawl searches scoped to the volume are cancelled; archive folders opened from the volume (DEV-078) close; `git` status processes with their working directory there are terminated (DEV-127).
  - **External blockers** are named as in DEV-014 (lsof/libproc).
  - **Surprise removal during a job:** for removable and external volumes, the job enters "Waiting for “KINGSTON”…" (the same pattern as OPS-048's "Waiting for network"). It resumes when a volume with the same UUID mounts again and restarts the current file from zero. [Cancel] and [Skip Remaining] are available, and after 5 minutes the row offers [Stop].
  - **Pending Cut** from the volume: the pasteboard is left untouched (it is not MacExplorer's to clear). Paste validation checks `checkResourceIsReachable()` for each URL at paste time. If none is reachable: "The items you cut are on “KINGSTON”, which isn't connected." Once the drive is back, the paste works again (Windows parity). Ghosting (OPS-001/OPS-003) resumes automatically when the items become visible again.
- **Design:** The alert uses the drive icon and names the operation. The operations panel shows the waiting state with the drive name and a ⏏ symbol.
- **Feasibility:** full
- **Priority:** P1

#### DEVICES-G11 — Recycle Bin items from other users, other computers and Windows on external drives
- **Windows:** `$RECYCLE.BIN` has one subfolder per user SID. Explorer shows only the current user's subfolder, so items deleted on another PC or by another user stay hidden but use space. Such folders are a common cause of the "The Recycle Bin on E:\ is corrupted" prompt (DEVICES-G8). Each deleted item is a pair of files: `$I<id>.<ext>` (metadata) and `$R<id>.<ext>` (data). The `$I` format version 2 (Windows 10 and later) is: int64 version = 2, int64 original size, int64 FILETIME deletion time, int32 path length in UTF-16 code units (including NUL), then the UTF-16LE original path. Version 1 (Vista to 8.1) is: version = 1, size, FILETIME, then a fixed 260-character (520-byte) path (verify against sample files).
- **Shortcut:** none
- **Mac:** `.Trashes/<uid>` is per numeric uid. On FAT/exFAT, which have no ownership (the test image showed the mounting user as the owner of everything), folders created by other Macs with other uids (for example 501 versus 502) are readable but never appear in Finder's Trash. MacExplorer adds an optional group, "Items deleted on other computers". Setting "Show items deleted on other computers on external drives": default off.
  - **Other uid folders:** labelled "Deleted on another Mac (user 501)". The original location comes from `ptbL`/`ptbN` if the `.DS_Store` is present.
  - **Windows `$RECYCLE.BIN\S-1-5-…`:** labelled "Deleted on Windows". The original path "E:\Photos\x.jpg" is shown as written. Date Deleted comes from the FILETIME (100-ns ticks since 1601-01-01 UTC).
  - **Actions:** Empty (permanent, with confirmation); Restore to the original location relative to the volume root (the drive letter is dropped: `E:\Photos\x.jpg` → `/Volumes/X/Photos/x.jpg`; restoring removes both the `$R` and `$I` files); drag out or copy.
  - **NTFS drives:** read-only on macOS (DEV-012), so only view and copy.
  - These items are excluded from the DEVICES-G7 count. The drive Properties (DEV-018) can show "Recycle Bin: 1.2 GB (800 MB from other computers)".
- **Design:** A collapsible group at the end of the Recycle Bin view with a Windows or Mac badge per item. Restore asks for confirmation the first time, because these items belong to other users.
- **Feasibility:** partial (no writes on NTFS; `$I` parsing needs verification against real files)
- **Priority:** P2

#### DEVICES-G12 — "Eject for Windows": remove macOS helper files before ejecting FAT/exFAT drives (Mac extra)
- **Windows:** Not applicable. Windows users see what a Mac leaves on a stick: `.Trashes`, `._*` AppleDouble files, `.fseventsd`, `.Spotlight-V100`, `.DS_Store`, `.TemporaryItems`.
- **Shortcut:** none (the context-menu item appears with ⌥ held on "Eject", as an alternate item).
- **Mac:**
  - **Entry points:** the drive context menu "Eject for Windows…" (the ⌥ alternate of Eject), and the setting "Remove macOS helper files when ejecting FAT and exFAT drives" (default off).
  - **Only on** `msdos` and `exfat` volumes (`volumeTypeName`).
  - **Steps, all before the unmount:**
    1. Run the DEVICES-G7 "Empty and Eject" flow for the user's own trash.
    2. Delete `.Trashes` only if every uid folder in it is empty.
    3. Delete `.fseventsd`, `.Spotlight-V100` and `.TemporaryItems`, plus `.DS_Store` files (MacExplorer writes none itself, DEV-060).
    4. Remove `._*` files by merging them with `dot_clean -m` (the local man page says `-m` means "Always delete dot underbar files"). On FAT/exFAT there are no native xattrs to merge into, so tags, quarantine flags and resource forks stored in them are lost.
  - **Warning:** the confirmation states this loss: "Finder tags and other Mac-only information on files on “KINGSTON” will be removed." [Clean and Eject] [Cancel].
  - **Safety:** the cleanup is limited to the volume, never follows symlinks, and runs as the user (no helper).
  - **Spotlight:** macOS may recreate `.Spotlight-V100` on the next mount unless indexing is disabled. The optional "Don't index this drive" writes `.metadata_never_index` (verify that this marker is still honoured on macOS 26).
- **Design:** Only shown for FAT/exFAT volumes. The result toast reads "“KINGSTON” was cleaned and can be removed safely."
- **Feasibility:** full
- **Priority:** P2

---

### Items to verify before sign-off

- Windows 10 22H2: the exact label, and the enabled/disabled rules, of the ribbon Network tab command "Connect with Remote Desktop Connection". Windows 11 25H2: confirm there is no Remote Desktop entry in the Network command bar or the network-computer context menu.
- macOS 26: Finder's computer header strings and when "Disconnect" replaces "Connect As…". Coexistence of a guest SMB session with a new registered-user session. The guest remount URL format. Whether Finder warns before ejecting a drive whose Trash has items (expected: no). Whether Finder's Connect to Server opens `vnc://`.
- The `.vncloc` plist keys. The Windows App App Store ID. The SF Symbol `rectangle.inset.filled.and.person.filled`.
- Whether listing a removable volume's `.Trashes/<uid>` needs only the Removable Volumes consent or Full Disk Access. The local tests used a disk image, which may not count as a removable volume for TCC.
- The Windows `$I` file layout (v1/v2) against sample files. The Windows error texts for undo after removal and for a drive pulled during a copy.
- Whether `.metadata_never_index` is still honoured on macOS 26 and 27.

### Sources

- Apple Support — Connect your Mac to shared computers and servers (Connect As, Share Screen): https://support.apple.com/guide/mac-help/connect-mac-shared-computers-servers-mchlp1140/mac
- Apple Support — Share the screen of another Mac (Screen Sharing app entry points): https://support.apple.com/guide/mac-help/share-the-screen-of-another-mac-mh14066/mac
- Apple Support — Connect to a computer or server by entering its address (documented schemes: SMB, NFS, WebDAV, FTP): https://support.apple.com/guide/mac-help/connect-to-a-computer-or-server-mchlp3015/mac
- Microsoft Learn — Remote Desktop URI scheme (`ms-rd:` only for the Windows Desktop client; legacy `rdp://full%20address=s:…` for macOS/iOS/Android): https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/clients/remote-desktop-uri
- Microsoft Learn — What is Windows App? (macOS client, remote PC connections): https://learn.microsoft.com/en-us/windows-app/overview
- Microsoft Support — How to use Remote Desktop (Pro edition required on the host; Windows App from a Mac): https://support.microsoft.com/en-us/windows/how-to-use-remote-desktop-5fe128d5-8fb1-7a23-3b8a-41e636865e8c
- Wikipedia — Trash (computing) (Recycle Bin excludes removable media and network drives; macOS `.Trashes` per volume): https://en.wikipedia.org/wiki/Trash_(computing)
- Building Windows 8 blog — Improvements in Windows Explorer (checked; it doesn't list the Network tab's commands, so the Remote Desktop ribbon command stays marked "verify"): https://learn.microsoft.com/en-us/archive/blogs/b8/improvements-in-windows-explorer
- Local verification on the development Mac (macOS 27.0 build 26A428, Xcode SDK 26.5):
  - Screen Sharing.app location, bundle ID, `vnc` scheme and `.vncloc` type. Windows App 11.4.2 bundle ID, `rdp`/`ms-rd` schemes, `.rdp` ownership and `com.microsoft.uti.rdpfile`. Terminal's `ssh`/`telnet` schemes.
  - FAT32 and APFS disk-image tests: `trashItem` targets `.Trashes/502`; trashed space isn't freed; `url(for: .trashDirectory, …, create: false)` error 3328 before first use; the `.Trashes` root isn't listable on APFS; AppleDouble and `.DS_Store` `ptbL`/`ptbN` files on FAT; `addedToDirectoryDate` nil on FAT; `volumeSupportsPersistentIDs` false on msdos and true on APFS; the FAT volume UUID is stable across remounts; DiskArbitration description of disk images (`Virtual Interface`, `Disk Image`, removable = 1).
  - Eject tests: `O_EVTONLY` and FSEvents watchers don't block `diskutil eject` and receive `.revoke`; an ordinary open descriptor produces "Unmount was dissented by PID …"; `willUnmount`/`didUnmount` ordering.
  - An `UndoManager` harness showing that a no-op undo group leaves no redo entry.
  - The `dot_clean` man page. The `DARegisterDiskUnmountApprovalCallback`/`DARegisterDiskEjectApprovalCallback` and `NSURLVolumeSupportsPersistentIDsKey` headers.
