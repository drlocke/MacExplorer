[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.14 Servers

This area covers a list of the user's servers with every way into them: files, Terminal, Remote Desktop and Screen Sharing (D-134). Files open inside MacExplorer, everything else opens the right app. Mapped drives, network locations and the Network page (area 8) stay as they are. Not included: SFTP, a terminal or remote screen inside MacExplorer, and any check in the background.

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| SRV-001 | Servers in the navigation pane | P1 | full | ExplorerModel |
| SRV-002 | Order, groups, names and removing | P1 | full | ExplorerModel |
| SRV-003 | Connecting | P1 | full | ExplorerCommands |
| SRV-004 | Overview of a group and of all servers | P1 | full | ExplorerBrowserUI |
| SRV-005 | Ways in | P1 | partial | ExplorerCore |
| SRV-006 | Editor for a server | P1 | full | ExplorerDialogsUI |
| SRV-007 | Addresses fill in the fields | P1 | full | ExplorerCore |
| SRV-008 | Whether a server answers | P1 | full | ExplorerModel |
| SRV-009 | Taking over servers | P1 | full | ExplorerCommands |
| SRV-010 | Undo, saving and transfer | P1 | full | ExplorerStores |
| SRV-011 | Saved passwords | P1 | partial | ExplorerSystem |

#### 6.14.1 Specification

**SRV-001 · Servers in the navigation pane** — `P1` · `full` · owner: ExplorerModel(NavigationTreeModel) with ExplorerChromeUI(NavigationPaneViewController) and ExplorerCore(ServerList)
- Behaviour:
  - The section Servers is the last one of the pane and folded by default; its place and folding can be changed (PANE-169). It lists groups with their servers, then the servers without a group. The chevron of a server shows its ways in; a server with one way has no chevron. Without servers the section has the row New Server….
  - A click on a server connects over its first way in, a click on a way in uses that one, a click on a group shows its overview. The arrow keys only move the selection; `↩` connects. After a click the selection returns to the open folder.
  - The heading has a + button for a new server. The section can be hidden (`navigation.pane.showServers`). Which groups are folded is kept and is the same in every window.
  - Files dropped on a server or a way in are copied into its mounted folder. When nothing is mounted, the drop is refused; a drag never connects.
- Mac implementation: `AppSettings.NavigationPaneSection.servers`; node kinds `server`, `serverGroup`, `serverWay`, `newServer`.
- Notes: Mac extension; the closest relatives are the site lists of transfer programs and the connection lists of remote desktop apps.

**SRV-002 · Order, groups, names and removing** — `P1` · `full` · owner: ExplorerModel(ServerCenter) with ExplorerCommands(ServerCommands)
- Behaviour:
  - Servers and groups are put in order by dragging or with Move Up and Move Down. A server dragged onto a group moves into it. Groups do not nest and stand before the servers without a group.
  - New Server Group… adds a group and starts renaming it in the pane. Rename works there for servers and groups alike.
  - Remove… asks first. It removes the entry only: nothing changes on the server, and mounted volumes stay. For a group with servers the question says how many and offers both: "Remove Group Only" / „Nur Gruppe entfernen“ (the default; the servers stay in the list without a group) and "Remove Group and Servers" / „Gruppe und Server entfernen“.
- Mac implementation: `server.newGroup`, `server.rename`, `server.moveUp`, `server.moveDown`, `server.remove`; private pasteboard type `de.macexplorer.server`.
- Notes: None.

**SRV-003 · Connecting** — `P1` · `full` · owner: ExplorerCommands(ServerCommands)
- Behaviour:
  - Files mount like in Connect to Server… and open in the tab, or in a new one. A folder that is mounted already opens at once. SMB without a shared folder, user and port shows the shares of the computer; with a user macOS signs in and asks which share to open.
  - Terminal, Remote Desktop and Screen Sharing open their app with address, user and port. The app asks for the password, unless one is saved for Terminal (SRV-011).
  - Connect Using ▸ lists all ways in. Find Command or Folder… finds servers by name, group and address.
  - The connection starts at once. When it fails, the message names the likely reason (SRV-008).
  - Host and user names are checked before anything reaches another app: values that could be read as an option of `ssh` or add a line to an `.rdp` file are refused with a message.
- Mac implementation: `server.open`, `server.connect`, `server.openInNewTab`, `server.disconnect`; `NetworkCommands.connect`, `RemoteAccessLauncher`.
- Notes: A server that needs other settings for `ssh` gets them through its entry in `~/.ssh/config`.

**SRV-004 · Overview of a group and of all servers** — `P1` · `full` · owner: ExplorerBrowserUI(ServersPageController) with ExplorerModel(ServersLocationProvider)
- Behaviour:
  - One row per server: symbol of the system, name, address, status in words, and a button per way in with the first one emphasised. The overview of all servers has a heading per group. Ways without room go into a "…" menu; narrow windows show the status as a symbol, its text stays in the tooltip and for VoiceOver.
  - `↩` and a double-click connect, the context menu has every command, the command bar has New Server… and Check Again.
  - Without servers the page offers New Server… and Import from SSH Configuration….
  - One server is selected at a time. Sorting, layouts and Select All do not apply; the order is the user's.
- Mac implementation: virtual location `Location.servers(group:)`, `server.showAll`.
- Notes: None.

**SRV-005 · Ways in** — `P1` · `partial` · owner: ExplorerCore(ServerWay)
- Behaviour:
  - Files over SMB, NFS, WebDAV (https or http) and FTP (read-only, a limit of macOS), Terminal over SSH, Remote Desktop, Screen Sharing.
  - Each has an optional port and, except NFS, an optional user name; files also have a shared folder or path. The order is the priority: the first one is the default. Use as Default moves a way in to the front.
  - A server can have several ways of one kind, such as two shares; their names then tell them apart.
- Mac implementation: `ServerWayKind` is an open value: a kind of a newer version is kept when the list is saved, but not shown.
- Notes: SFTP is missing because macOS cannot mount it without another program.

**SRV-006 · Editor for a server** — `P1` · `full` · owner: ExplorerDialogsUI(ServerEditorSheet, ServerEditorModel)
- Behaviour:
  - One sheet for new and existing servers: address, name, system, group (chosen or typed) and the ways in with their order and details. Without a name the address is the name.
  - The system proposes the ways in: Linux Terminal; Windows Remote Desktop and SMB; Mac SMB, Screen Sharing and Terminal; NAS or cloud SMB and WebDAV. Ways the user changed are not replaced.
  - A problem is named below its field, in words, after the field was left or Add was pressed. The focus goes to the first one.
  - Files and Terminal have a password field (SRV-011); a line says where passwords are kept.
- Mac implementation: `server.new`, `server.edit`, `server.duplicate`.
- Notes: None.

**SRV-007 · Addresses fill in the fields** — `P1` · `full` · owner: ExplorerCore(ServerAddressParser)
- Behaviour:
  - `smb://`, `nfs://`, `http(s)://`, `ftp://`, `ssh://`, `rdp://`, `vnc://`, `\\server\share`, `user@host` and `host:port` are understood in the address field, also IPv6 in brackets. The parts go to their fields and the host stays.
  - A password inside an address is dropped at once and never saved; it has to be typed into its field.
  - An address of an unknown kind says so instead of guessing.
- Mac implementation: `ServerAddressParser`, `ServerValidation`.
- Notes: None.

**SRV-008 · Whether a server answers** — `P1` · `full` · owner: ExplorerModel(ServerCenter) with ExplorerSystem(ServerProber)
- Behaviour:
  - A server is checked when it is opened, when an overview that lists it is shown, and with Check Again. There is no check in the background and none for servers nobody opened.
  - The status is Reachable, Computer answers but none of its ways in, Not reachable, Checking or Unknown, each with its own symbol and text. A way in that does not answer is named: "Remote Desktop does not answer", not "server off".
  - When macOS does not allow access to the local network, the status says so. Entries of `~/.ssh/config` are not checked, because only `ssh` knows where they lead; their status is Unknown.
  - Connecting never waits for the check.
- Mac implementation: `ServerProber` opens a TCP connection to the port of each way in and closes it (2.5 seconds at most, a few at a time, results kept for a short time); `LocalNetworkPrivacyMonitor`.
- Notes: A port that answers does not mean that signing in works.

**SRV-009 · Taking over servers** — `P1` · `full` · owner: ExplorerCommands(ServerCommands) with ExplorerDialogsUI(SSHImportSheet) and ExplorerCore(SSHConfigParser)
- Behaviour:
  - Add to Servers… on a computer of the Network page or a mounted network volume opens the editor with what is known.
  - Connect to Server… and Map Network Drive… can keep the address in the list; an address of a server in the list becomes one more way in.
  - Import from SSH Configuration… reads `~/.ssh/config` with its included files and lists the hosts with checkboxes. Hosts of the list are not checked again. Patterns (`*`, `?`, `!`) are no hosts, but their values apply. The file is never changed.
- Mac implementation: `server.add`, `server.importSSH`; `SSHConfigReader` reads files only, `Match` blocks are skipped because they can run commands.
- Notes: Existing mapped drives and network locations are not moved into the list.

**SRV-010 · Undo, saving and transfer** — `P1` · `full` · owner: ExplorerStores(ServerListStore)
- Behaviour:
  - Adding, editing, moving, renaming, removing and importing can be undone and redone. Undo changes only the entries of that step.
  - The list is part of the exported settings. Merging keeps existing entries.
  - One entry that cannot be read does not take the others along.
- Mac implementation: `servers.json` in the application support folder; unknown fields are written back.
- Notes: None.

**SRV-011 · Saved passwords** — `P1` · `partial` · owner: ExplorerSystem(ServerPasswords, SSHPasswordSession, NetworkMounter) with ExplorerDialogsUI(ServerEditorSheet) and ExplorerCommands(ServerCommands)
- Behaviour:
  - SMB, WebDAV, FTP and Terminal ways in with a user name can have a password (optional). It is kept in the login keychain and used without asking, also when a share is reconnected or its address is typed.
  - A saved password is never shown: the field says "Saved in your keychain" / „Im Schlüsselbund gesichert“. Typing replaces it, Delete removes it, and leaving the field empty changes nothing. Nothing reaches the keychain before Save.
  - A password belongs to the login: kind, user, server and port. Two shares of one user have one password; another server or user name never gets it.
  - When a server refuses the password, the dialog of macOS opens, and a message says that the saved one was refused. When the server cannot be reached, nothing asks for a password.
  - Terminal: MacExplorer answers only the password question of the named user on the named server, once. Host keys, key passphrases, one-time codes, jump hosts and a second question stay with the user.
  - Removing a server, a way in or a login deletes its password unless another server uses the same login; the question before removing says so. Undo brings the server back without its password. Forget Password… on a connected share deletes it too.
  - Passwords are never written to the server list, the exported settings or the log. Uninstalling with "Also remove my data" removes them.
- Mac implementation: generic-password items with the service `de.macexplorer.MacExplorer.server` and the login as account; `NetFSMountURLAsync` with user and password and `kNAUIOptionNoUI`, then `kNAUIOptionAllowUI`; `SSH_ASKPASS` with `SSH_ASKPASS_REQUIRE=force` and a named pipe in a private folder that is withdrawn after 120 seconds.
- Notes: partial: Remote Desktop and Screen Sharing take no password from other apps and can remember it themselves; NFS has none; entries of `~/.ssh/config` sign in as that file says. SSH keys stay the better way into a server.
