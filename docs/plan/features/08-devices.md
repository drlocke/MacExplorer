[← PLAN.md](../../../PLAN.md) · Feature specification, part of PLAN.md §6

> **Precedence:** the decision log (PLAN.md §5.9) overrides the catalogs (appendices A–C), and both override this file. Where this file conflicts with a decision, the decision applies.

### 6.8 Drives, devices, network, cloud, archives, Trash, libraries, special folders and integrations

This area covers everything outside a plain local folder: the *This Mac* page and every kind of volume (internal, removable, disk image, optical, network), drive maintenance (eject, rename, format, First Aid, encryption), cameras and phones, network discovery, mounting and remote access, iCloud Drive and File Provider cloud folders, archives (browse, extract, compress), the Trash (Windows *Recycle Bin*) and how it interacts with ejecting drives, libraries, special folders, Git status, AI and image actions, sharing, printing, versions and backups, permissions, attributes, alias and link semantics, default apps, and the integration that makes MacExplorer a Finder replacement. Windows behaviour is reproduced where macOS permits; every deviation names its reason and the Mac alternative. Terminology follows D-12 (English "Trash", "This Mac", "Alias"; German „Papierkorb“, „Dieser Mac“, „Aktivieren“, „Auswerfen“, „Teilen“, „Eigenschaften“, „Objekt/Objekte“, informal „du“, "…" preceded by a space). Sizes follow D-02 (binary, adaptive, `view.sizeUnits`), dates D-22, cloud wording D-13. Commands are referenced by Command ID (Appendix A), settings by key (Appendix B), properties by key (Appendix C).

Cross-cutting services introduced or refined here (see 6.8.20): `ProcessRunning` protocol in ExplorerCore with the `ProcessRunner` implementation in ExplorerSystem (injected into ExplorerFileSystem and ExplorerOperations by `AppEnvironment`), the `VolumeMonitor` inside `VolumeService`, the dataless-file I/O policy, and the privileged helper (`PrivilegedExecutor` client in ExplorerOperations, helper daemon target embedded by the app).

**Summary of the features owned by this area**

| ID | Name | Priority | Feasibility | Owner package |
|---|---|---|---|---|
| DEV-001 | This Mac root view | P0 | full | ExplorerBrowserUI + ExplorerModel |
| DEV-002 | Drive tiles with capacity bar and free-space text | P0 | full | ExplorerDesign + ExplorerSystem |
| DEV-003 | Drive naming, type labels and icons | P0 | partial | ExplorerSystem |
| DEV-004 | This Mac Details view columns | P1 | full | ExplorerCore + ExplorerSystem |
| DEV-005 | Hide empty drives | P2 | partial | ExplorerSystem |
| DEV-006 | Filtering system, hidden and helper volumes | P0 | full | ExplorerSystem |
| DEV-007 | Live tracking of mounts, renames and capacity | P0 | full | ExplorerSystem |
| DEV-008 | This Mac command bar and context menu | P1 | full | ExplorerCommands |
| DEV-009 | Drive nodes in the navigation pane with eject buttons | P0 | full | ExplorerChromeUI |
| DEV-010 | Drive context menu | P0 | full | ExplorerCore + ExplorerCommands |
| DEV-011 | Unformatted or unreadable media | P1 | full | ExplorerBrowserUI + ExplorerSystem |
| DEV-012 | Read-only file systems | P1 | partial | ExplorerSystem + ExplorerCommands |
| DEV-013 | File system constraints when copying to drives | P1 | full | ExplorerOperations + ExplorerCore |
| DEV-014 | Eject | P0 | full | ExplorerSystem |
| DEV-015 | Eject All | P2 | full | ExplorerCommands |
| DEV-016 | Rename a volume | P1 | full | ExplorerSystem + ExplorerCore |
| DEV-017 | Format drive | P1 | partial | ExplorerDialogsUI + ExplorerSystem |
| DEV-018 | Volume Properties: General | P1 | partial | ExplorerDialogsUI |
| DEV-019 | Check for errors (First Aid) | P2 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-020 | Optimize and defragment drive | P2 | n/a | — |
| DEV-021 | Disk Cleanup (Clean Up…) | P2 | partial | ExplorerDialogsUI + ExplorerSystem |
| DEV-022 | Hardware section | P2 | full | ExplorerDialogsUI + ExplorerSystem |
| DEV-023 | Other volume tabs (Sharing, Security, Previous Versions, Quota, ReadyBoost, Customize) | P2 | partial | ExplorerDialogsUI |
| DEV-024 | BitLocker → FileVault and APFS encryption | P2 | partial | ExplorerSystem |
| DEV-025 | AutoPlay | P2 | partial | ExplorerSystem |
| DEV-026 | Change volume icon | P2 | full | ExplorerOperations |
| DEV-027 | USB drives and memory cards | P0 | full | ExplorerSystem |
| DEV-028 | Cameras and phones (PTP) as browsable devices | P2 | partial | ExplorerSystem + ExplorerModel |
| DEV-029 | iPhone and iPad | P2 | partial | ExplorerSystem |
| DEV-030 | Android and other MTP devices | P2 | partial | ExplorerSystem |
| DEV-031 | Import pictures and videos | P2 | full | ExplorerOperations + ExplorerDialogsUI |
| DEV-032 | Phone Link wireless phone node | P2 | n/a | — |
| DEV-033 | Mount ISO and IMG images | P1 | full | ExplorerSystem |
| DEV-034 | Mount VHD / VHDX | P2 | partial | ExplorerSystem |
| DEV-035 | Mac disk images (DMG, sparse, CDR) incl. encrypted | P1 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-036 | Eject a disk image and show its source | P1 | full | ExplorerSystem |
| DEV-037 | Burn disc image | P2 | partial | ExplorerSystem |
| DEV-038 | Burn files to disc, Finish burning, Erase disc | P2 | partial | ExplorerSystem |
| DEV-039 | New disk image from a folder | P2 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-040 | Optical drives and audio CDs | P2 | full | ExplorerSystem |
| DEV-041 | Network discovery | P1 | full | ExplorerSystem |
| DEV-042 | Local network access banner | P1 | full | ExplorerBrowserUI + ExplorerSystem |
| DEV-043 | Browse a server: share list | P1 | full | ExplorerSystem + ExplorerModel |
| DEV-044 | Map network drive | P1 | partial | ExplorerDialogsUI + ExplorerSystem + ExplorerStores |
| DEV-045 | Reconnect at login | P1 | full | ExplorerSystem |
| DEV-046 | Credentials and Keychain | P1 | full | ExplorerSystem |
| DEV-047 | "Connect to a Web site…" link | P2 | full | ExplorerDialogsUI |
| DEV-048 | Disconnect network drive | P1 | full | ExplorerCommands + ExplorerSystem |
| DEV-049 | Add a network location | P2 | full | ExplorerDialogsUI + ExplorerStores |
| DEV-050 | UNC and network path syntax | P1 | full | ExplorerCore |
| DEV-051 | Protocol support matrix | P1 | partial | ExplorerSystem |
| DEV-052 | Disconnected mapped drives and offline behaviour | P1 | full | ExplorerSystem + ExplorerModel |
| DEV-053 | Network error messages | P1 | full | ExplorerCore + ExplorerSystem |
| DEV-054 | Deleting on network locations | P0 | full | ExplorerSystem + ExplorerOperations |
| DEV-055 | Characters Windows doesn't allow on SMB | P2 | full | ExplorerOperations + ExplorerCore |
| DEV-056 | Share a folder on the network | P2 | partial | ExplorerSystem + ExplorerDialogsUI |
| DEV-057 | Media devices, routers and device webpage | P2 | partial | ExplorerSystem |
| DEV-058 | Offline Files and Sync Center | P2 | n/a | — |
| DEV-059 | HomeGroup | P2 | n/a | — |
| DEV-060 | Performance and hygiene on network volumes | P0 | full | ExplorerFileSystem + ExplorerModel |
| DEV-061 | Cloud provider nodes | P0 | full | ExplorerSystem + ExplorerChromeUI |
| DEVICES-G1 | Computer header in the Network view | P1 | full | ExplorerBrowserUI + ExplorerSystem |
| DEVICES-G2 | Share Screen… | P1 | full | ExplorerSystem |
| DEVICES-G3 | Remote Desktop… | P2 | partial | ExplorerSystem |
| DEVICES-G4 | Remote-access capability detection and host merging | P2 | full | ExplorerSystem |
| DEVICES-G5 | Remote-access addresses in Connect to Server and remote aliases | P2 | full | ExplorerCore + ExplorerSystem |
| DEV-062 | Availability status icons and the Status column | P0 | full | ExplorerSystem + ExplorerDesign |
| DEV-063 | Availability status text column | P1 | full | ExplorerCore |
| DEV-064 | Always Keep on This Device | P1 | partial | ExplorerSystem |
| DEV-065 | Free Up Space | P1 | full | ExplorerSystem |
| DEV-066 | Download on open, Download Now and progress | P1 | full | ExplorerSystem + ExplorerOperations |
| DEV-067 | Preventing accidental hydration | P0 | full | ExplorerCore + all service packages |
| DEV-068 | Sync errors and conflicts | P1 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-069 | Pause and resume syncing | P2 | partial | ExplorerSystem |
| DEV-070 | Shared-item indicators | P2 | full | ExplorerSystem |
| DEV-071 | Provider-specific actions | P2 | partial | ExplorerCommands |
| DEV-072 | Cloud storage quota | P2 | partial | ExplorerCommands |
| DEV-073 | Don't Sync This Item | P2 | full | ExplorerSystem |
| DEV-074 | Legacy `.icloud` placeholder files | P2 | full | ExplorerFileSystem |
| DEV-075 | iCloud Desktop & Documents (Known Folder Backup) | P2 | partial | ExplorerBrowserUI |
| DEV-076 | OneDrive Personal Vault | P2 | n/a | — |
| DEV-077 | Storage Sense dehydration schedule | P2 | n/a | — |
| DEV-078 | Browse a ZIP file as a folder | P0 | full | ExplorerFileSystem + ExplorerModel |
| DEV-079 | Browse other archive formats (read-only) | P1 | partial | ExplorerFileSystem |
| DEV-080 | Opening a file inside an archive | P1 | full | ExplorerFileSystem + ExplorerCommands |
| DEV-081 | Copy or drag items out of an archive | P0 | full | ExplorerModel + ExplorerOperations |
| DEV-082 | Add, delete, rename and create folders inside a ZIP | P1 | full | ExplorerOperations |
| DEV-083 | Extract All | P0 | full | ExplorerDialogsUI + ExplorerOperations |
| DEV-084 | Extract Here and Extract to "Name" | P2 | full | ExplorerOperations |
| DEV-085 | Password-protected archives | P1 | full | ExplorerFileSystem + ExplorerOperations |
| DEV-086 | Compress to ZIP | P0 | full | ExplorerOperations |
| DEV-087 | Compress to 7z and TAR | P1 | full | ExplorerOperations |
| DEV-088 | Create Archive (Additional Options…) | P1 | partial | ExplorerDialogsUI + ExplorerOperations |
| DEV-089 | Unicode names and legacy code pages | P1 | full | ExplorerCore + ExplorerFileSystem |
| DEV-090 | Archive security | P0 | full | ExplorerCore + ExplorerOperations |
| DEV-091 | macOS metadata in archives | P1 | full | ExplorerOperations + ExplorerModel |
| DEV-092 | Archive engine | P0 | full | ExplorerCore + ExplorerFileSystem + ExplorerOperations |
| DEV-093 | Archive progress, cancellation and errors | P0 | full | ExplorerOperations |
| DEV-094 | Trash as a special folder | P0 | full | ExplorerFileSystem + ExplorerModel |
| DEV-095 | Moving to the Trash: targets and ledger | P0 | full | ExplorerOperations |
| DEV-098 | Trash columns: Original Location and Date Deleted | P0 | full | ExplorerFileSystem |
| DEV-099 | Restore and Restore All Items | P0 | full | ExplorerOperations |
| DEV-100 | Empty Trash | P0 | full | ExplorerOperations |
| DEV-101 | Trash settings (Recycle Bin Properties) | P2 | partial | ExplorerDialogsUI + ExplorerOperations |
| DEV-102 | Automatic removal after 30 days | P2 | full | ExplorerDialogsUI |
| DEV-103 | Empty and full Trash icon | P2 | full | ExplorerChromeUI |
| DEV-106 | Full Disk Access dependency of the Trash | P0 | full | ExplorerModel + ExplorerBrowserUI |
| DEVICES-G6 | Delete policy on removable drives | P1 | full | ExplorerOperations + ExplorerSystem |
| DEVICES-G7 | Eject when the drive's Trash has items | P1 | full | ExplorerCommands + ExplorerSystem |
| DEVICES-G8 | Trash view when a volume leaves or returns | P1 | full | ExplorerModel + ExplorerFileSystem |
| DEVICES-G9 | Undo entries that depend on a disconnected volume | P1 | full | ExplorerModel |
| DEVICES-G10 | Eject while MacExplorer uses the volume | P1 | full | ExplorerCommands + ExplorerOperations |
| DEVICES-G11 | Trash items from other users, other Macs and Windows | P2 | partial | ExplorerFileSystem |
| DEVICES-G12 | Eject for Windows | P2 | full | ExplorerOperations |
| DEV-107 | Libraries root and default libraries | P2 | full | ExplorerStores + ExplorerModel |
| DEV-108 | Library Properties | P2 | full | ExplorerDialogsUI |
| DEV-109 | Include in Library | P2 | full | ExplorerCommands |
| DEV-110 | Merged library view and Arrange By | P2 | full | ExplorerModel |
| DEV-111 | New library, show/hide, restore default libraries | P2 | full | ExplorerCommands + ExplorerStores |
| DEV-112 | Saving into a library | P2 | partial | ExplorerModel |
| DEV-113 | Standard user folders | P0 | full | ExplorerModel |
| DEV-114 | Mac-only special locations | P0 | full | ExplorerModel |
| DEV-115 | Localized folder names | P0 | full | ExplorerFileSystem + ExplorerCore |
| DEV-116 | Screenshots, Camera Roll, Saved Pictures | P2 | partial | ExplorerModel |
| DEV-119 | Known-folder Location tab | P2 | n/a | — |
| DEV-120 | Send To folder customization | P2 | full | ExplorerCommands |
| DEV-123 | Git: enabling repositories | P2 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-124 | Git: repository information in the details pane | P2 | full | ExplorerSystem + ExplorerChromeUI |
| DEV-125 | Git: per-file status and last-commit columns | P2 | full | ExplorerSystem |
| DEV-126 | Git: status-bar summary | P2 | full | ExplorerChromeUI |
| DEV-127 | Git: safety, performance and tooling | P2 | full | ExplorerSystem |
| DEV-128 | Open in Terminal | P1 | full | ExplorerSystem + ExplorerCommands |
| DEV-129 | Command-line launching | P1 | full | App |
| DEV-130 | AI Actions submenu and settings | P2 | full | ExplorerSystem + ExplorerCommands |
| DEV-131 | Visual Look Up | P2 | partial | ExplorerSystem |
| DEV-132 | Blur Background | P2 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-133 | Erase Objects | P2 | partial | ExplorerCommands |
| DEV-134 | Remove Background | P2 | full | ExplorerSystem |
| DEV-135 | Summarize a document | P2 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-136 | Ask About This File | P2 | partial | ExplorerSystem + ExplorerDialogsUI |
| DEV-137 | AI availability, privacy and localization | P2 | full | ExplorerSystem |
| DEV-138 | Share | P1 | full | ExplorerCommands + ExplorerChromeUI |
| DEV-139 | AirDrop (Nearby sharing) | P1 | full | ExplorerCommands |
| DEV-140 | Drop tray (share while dragging) | P2 | partial | ExplorerBrowserUI |
| DEV-141 | Mail Recipient with picture resizing | P2 | full | ExplorerCommands + ExplorerDialogsUI |
| DEV-142 | Send To submenu | P1 | full | ExplorerCommands |
| DEV-143 | Send to My Phone | P2 | partial | ExplorerCommands |
| DEV-144 | Set as Desktop Picture | P2 | partial | ExplorerSystem |
| DEV-145 | Rotate Left and Rotate Right | P1 | full | ExplorerSystem + ExplorerOperations |
| DEV-146 | Slide Show | P2 | full | ExplorerPreview |
| DEV-147 | Print | P2 | full | ExplorerCommands |
| DEV-148 | Cast to Device (AirPlay) | P2 | partial | ExplorerPreview |
| DEV-149 | Play, Play All, Add to Music Playlist | P2 | partial | ExplorerCommands |
| DEV-150 | Edit with … | P2 | full | ExplorerCommands |
| DEV-151 | Pin to Start | P2 | n/a | — |
| DEV-152 | Previous Versions | P2 | partial | ExplorerSystem + ExplorerDialogsUI |
| DEV-153 | Document versions (NSFileVersion) | P2 | full | ExplorerSystem |
| DEV-154 | Time Machine backups | P2 | partial | ExplorerSystem |
| DEV-155 | Local snapshots | P2 | partial | ExplorerSystem |
| DEV-156 | File History settings → Time Machine | P2 | partial | ExplorerDialogsUI |
| DEV-157 | Security tab: viewing permissions | P1 | full | ExplorerFileSystem + ExplorerDialogsUI |
| DEV-158 | Editing permissions | P1 | full | ExplorerOperations + ExplorerDialogsUI |
| DEV-159 | Advanced security settings | P2 | partial | ExplorerDialogsUI + ExplorerOperations |
| DEV-160 | Take Ownership | P2 | full | ExplorerOperations |
| DEV-161 | Administrator permission prompts | P1 | full | ExplorerOperations + ExplorerDialogsUI |
| DEV-162 | "You don't currently have permission to access this folder" | P1 | full | ExplorerBrowserUI + ExplorerOperations |
| DEV-163 | Read-only attribute ↔ Locked | P1 | full | ExplorerOperations |
| DEV-164 | Hidden attribute | P1 | full | ExplorerOperations |
| DEV-165 | System and Archive attributes | P2 | n/a | — |
| DEV-166 | Compressed attribute ↔ APFS/HFS+ compression | P2 | full | ExplorerOperations |
| DEV-167 | Encrypt attribute (EFS) | P2 | n/a | — |
| DEV-168 | Content indexing ↔ Spotlight | P2 | partial | ExplorerDialogsUI |
| DEV-169 | Unblock ↔ quarantine | P1 | full | ExplorerFileSystem + ExplorerOperations |
| DEV-170 | Scan with Microsoft Defender → Check Security | P2 | partial | ExplorerSystem |
| DEV-171 | Ignore ownership on this volume | P2 | full | ExplorerSystem |
| DEV-172 | Attributes column | P2 | partial | ExplorerCore |
| DEV-176 | Opening aliases, symbolic links and their targets | P0 | full | ExplorerFileSystem + ExplorerModel |
| DEV-177 | Alias properties and Show Original | P1 | partial | ExplorerDialogsUI |
| DEV-178 | Broken aliases and links | P1 | full | ExplorerModel + ExplorerDialogsUI |
| DEV-179 | Symbolic links and hard links | P1 | full | ExplorerFileSystem |
| DEV-180 | Internet shortcuts (.url, .webloc, .inetloc) | P2 | full | ExplorerFileSystem + ExplorerCommands |
| DEV-181 | Windows .lnk files | P2 | partial | ExplorerCore + ExplorerFileSystem |
| DEV-184 | Open with the default app | P0 | full | ExplorerSystem + ExplorerCommands |
| DEV-185 | Open With submenu | P0 | full | ExplorerSystem + ExplorerCommands |
| DEV-187 | Properties "Opens with" | P1 | full | ExplorerDialogsUI |
| DEV-188 | Default apps management | P2 | full | ExplorerDialogsUI + ExplorerSystem |
| DEV-189 | No associated app | P1 | full | ExplorerCommands |
| DEV-190 | Executables, scripts, Uninstall | P2 | partial | ExplorerCommands |
| DEV-191 | Accept folder open requests | P0 | full | App |
| DEV-192 | Make MacExplorer the default folder handler | P0 | full | ExplorerSystem |
| DEV-193 | `NSFileViewer` and reveal requests | P0 | partial | ExplorerSystem + App |
| DEV-194 | Services menu and Quick Actions | P1 | full | App |
| DEV-195 | URL scheme, App Intents and AppleScript | P2 | full | App |
| DEV-196 | Launch at login, keep running, Dock reopen | P1 | full | App |
| DEV-198 | Coexisting with Finder | P1 | partial | docs + ExplorerCommands |
| DEV-199 | Full Disk Access onboarding | P0 | full | ExplorerSystem + ExplorerDialogsUI |
| DEV-200 | TCC prompts and stable signing | P0 | full | App + build |
| DEV-201 | Local Network privacy | P1 | full | ExplorerSystem |
| DEV-202 | Automation (Apple Events) permission | P2 | full | ExplorerSystem |
| DEV-203 | Show in Finder | P1 | full | ExplorerSystem |
| DEV-204 | Privileged operations | P1 | full | ExplorerOperations |
| DEV-205 | Preferred external apps | P2 | full | ExplorerStores + ExplorerSystem |
| DEV-206 | Disk space analysis | P2 | full | ExplorerModel + ExplorerFileSystem + ExplorerBrowserUI |
| DEV-207 | Largest files | P2 | full | ExplorerModel |
| DEV-208 | Find duplicates | P2 | full | ExplorerFileSystem + ExplorerModel |
| DEV-209 | Remove duplicates safely | P2 | full | ExplorerModel + ExplorerBrowserUI |
| DEV-210 | Free up space after uploading | P1 | partial | ExplorerModel |
| DEV-211 | Conditions for freeing a cloud file | P0 | full | ExplorerSystem |
| DEV-212 | Free Up Space in a whole cloud | P1 | full | ExplorerDialogsUI |
| DEV-213 | Cloud-only items explained, known providers | P2 | full | ExplorerSystem + ExplorerChromeUI |

Cross-referenced IDs (specified by their owning area, one line each at their position below): DEV-019, DEV-022, DEV-061, DEV-096, DEV-097, DEV-104, DEV-105, DEV-117, DEV-118, DEV-121, DEV-122, DEV-173, DEV-174, DEV-175, DEV-182, DEV-183, DEV-186, DEV-197.

#### 6.8.1 This Mac and drive presentation

**DEV-001 · This Mac root view** — `P0` · `full` · owner: ExplorerBrowserUI(ThisMacViewController) + ExplorerModel(ThisMacLocationProvider)
- Behaviour: `Location.thisMac` is a virtual root with three collapsible groups in fixed order (`thisMacGroup`): *Folders* / „Ordner“ (Desktop, Documents, Downloads, Music, Pictures, Movies, in that order; shown while `navigation.thisMac.showFolders` = true, default true), *Devices and drives* / „Geräte und Laufwerke“ (internal, removable, disk-image and optical volumes, cameras and phones, unmounted media when DEV-005 applies; startup volume first, then `name` ascending), *Network locations* / „Netzwerkadressen“ (mounted network volumes, mapped drives and saved network locations, DEV-044/DEV-049). Default layout Tiles; Details uses DEV-004. The node and page title is "This Mac" / „Dieser Mac“, or the computer name when `navigation.pane.thisMacLabel` = computer name. `general.startLocation` = `thisMac` opens new windows here.
- Mac implementation: volumes from `FileManager.mountedVolumeURLs(includingResourceValuesForKeys:options: [.skipHiddenVolumes])`; unmounted media from DiskArbitration (`DASessionCreate`, `DARegisterDiskAppearedCallback`/`…DisappearedCallback`/`…DescriptionChangedCallback`, queue via `DASessionSetDispatchQueue`); cameras/phones from DEV-028; network locations from `NetworkLocationStore` plus mounted volumes with `volumeIsLocal == false`. Reached by `go.thisMac` (Finder preset ⇧⌘C; Windows preset unbound), the navigation pane node (PANE-007) and the Go menu.
- Notes: the Folders group is shown by default although Windows 11 removed it (§5.5, Appendix B open issue 2). Drive letters are not shown (DEV-003).

**DEV-002 · Drive tiles with capacity bar and free-space text** — `P0` · `full` · owner: ExplorerDesign(CapacityBar) + ExplorerSystem(VolumeService)
- Behaviour: each volume tile shows icon, name, a horizontal capacity bar and "N GB free of M GB" / „N GB frei von M GB“ (both numbers adaptive in `view.sizeUnits`, D-02; Appendix C §C.4.7). The bar uses the accent colour and turns `systemRed` when free space is below 10 % of capacity. The tooltip adds the strictly free value and the purgeable amount ("12.3 GB purgeable" / „12,3 GB löschbar“). Network volumes show the bar only when the server reports a capacity.
- Mac implementation: `freeSpace` = `volumeAvailableCapacityForImportantUsageKey` for local volumes, `volumeAvailableCapacityKey` for network volumes; `totalSize` = `volumeTotalCapacityKey`; `purgeableSpace` = important-usage − available (Appendix C §C.1.18). Values come from the persisted capacity cache (VIEWS-G261) and are refreshed on `NSWorkspace` mount/unmount/rename notifications, when a file operation touching the volume finishes, and at most once per 60 s per volume while the page is visible, never on the main thread. SwiftUI `Gauge(.linear)` or `CapacityBar` view; the bar is an accessibility value ("73 percent used").
- Notes: research proposed decimal `ByteCountFormatter`; D-02 overrides (binary by default).

**DEV-003 · Drive naming, type labels and icons** — `P0` · `partial` · owner: ExplorerSystem(VolumeService)
- Behaviour: the display name is the volume name, never a fake drive letter. An empty name falls back to a type name: "Local Disk" / „Lokaler Datenträger“, "USB Drive" / „USB-Laufwerk“, "Memory Card" / „Speicherkarte“, "DVD Drive" / „DVD-Laufwerk“, "CD Drive" / „CD-Laufwerk“, "Disk Image" / „Festplattenimage“. The tile's secondary line shows type and format ("USB drive · ExFAT" / „USB-Laufwerk · ExFAT“; "Disk image" for images, DEV-036). Network volumes are named "share on server" / „share auf server“ (Finder) or "share (\\\\server)" when `navigation.addressBar.networkPathStyle` = UNC.
- Mac implementation: name from `volumeLocalizedNameKey` → `volumeNameKey`; type from `volumeIsInternalKey`, `volumeIsRemovableKey`, `volumeIsEjectableKey`, `volumeIsLocalKey`, `volumeIsRootFileSystemKey`, `volumeTypeNameKey` (apfs, hfs, msdos, exfat, ntfs, smbfs, nfs, webdav, cd9660, udf, cddafs) and DiskArbitration `kDADiskDescriptionDeviceProtocolKey` (USB, Thunderbolt, PCI-Express, SATA, Secure Digital, Virtual Interface). Icon: `NSWorkspace.icon(forFile: volumePath)` (includes custom `.VolumeIcon.icns`); SF Symbols for virtual states (`externaldrive`, `sdcard`, `opticaldisc`, `server.rack`). Properties `protocol`, `fileSystem`.
- Notes: partial because macOS has no drive letters; typed `C:\` paths are an opt-in compatibility mapping (`advanced.interpretDriveLetters`, `advanced.driveLetters`, NAV-053).

**DEV-004 · This Mac Details view columns** — `P1` · `full` · owner: ExplorerCore(PropertyCatalog) + ExplorerSystem(VolumeService)
- Behaviour: default Details columns Name 200 · Type 140 · Total Size 90 · Free Space 90 (Appendix C §C.2.2); the header menu adds `fileSystem`, `percentFull`, `mountPoint`, `device` (BSD name), `protocol`, `encryptionStatus`, `isReadOnly`, `volumeUUID`, `purgeableSpace`. All sortable; `fileSystem`, `protocol`, `encryptionStatus`, `isReadOnly` groupable and filterable.
- Mac implementation: `VOL:` sources per Appendix C §C.1.18 (`volumeLocalizedFormatDescriptionKey`, `volumeIsEncryptedKey`, `volumeIsReadOnlyKey`, `volumeUUIDStringKey`, `DADiskGetBSDName`). Same `DetailsViewController` as folders; `view.layoutDetails` (⌃⇧6).
- Notes: the complete Windows 25H2 column list is unverified (Appendix C open issue).

**DEV-005 · Hide empty drives** — `P2` · `partial` · owner: ExplorerSystem(VolumeService)
- Behaviour: `view.hideEmptyDrives` (default true, View › Advanced settings). When false, disks that are present but have no mounted file system (unformatted, unreadable, not mountable, ejected but still attached) appear under Devices and drives as "Not mounted" / „Nicht aktiviert“ tiles with the actions Mount (`drive.mount`, `DADiskMount`) and Format… (`drive.format`); empty optical drives appear when DiscRecording reports them (DEV-040).
- Mac implementation: DiskArbitration disks with `kDADiskDescriptionVolumeMountableKey == false` or `kDADiskDescriptionVolumePathKey == nil`; whole disks without any mounted child.
- Notes: partial because macOS does not report empty card-reader slots at all (built-in SD readers show no disk when empty).

**DEV-006 · Filtering system, hidden and helper volumes** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: only user-relevant volumes appear. The APFS system/data pair appears once as the root volume "/" (named "Macintosh HD" or its user-given name). Hidden: `/System/Volumes/*` (Preboot, Recovery, VM, Update, xarts, iSCPreboot, Hardware, Data), volumes with `volumeIsBrowsable == false`, Time Machine snapshot mounts (`/Volumes/.timemachine/…`) and `nobrowse` mounts. `navigation.thisMac.showAllVolumes` (default false) lists all of them.
- Mac implementation: `.skipHiddenVolumes` plus an explicit deny list of mount-point prefixes; the rule set is a pure function `VolumeFilter` in ExplorerCore fed with resource values (unit-testable).
- Notes: matches Finder's sidebar and Computer window.

**DEV-007 · Live tracking of mounts, renames and capacity** — `P0` · `full` · owner: ExplorerSystem(VolumeMonitor)
- Behaviour: This Mac, the navigation pane, Send To volume entries and the status bar update within 1 s of a mount, unmount, rename or eject, without a manual refresh; new tiles animate in (none with *Reduce motion*). Tabs, history entries and panes that show a volume that disappears navigate to This Mac (NAV-153). No extra toast is shown on insertion; AutoPlay (DEV-025) is the only insertion notice.
- Mac implementation: `VolumeMonitor` (actor) owns `NSWorkspace.shared.notificationCenter` observers (`didMountNotification`, `willUnmountNotification`, `didUnmountNotification`, `didRenameVolumeNotification`, `didWakeNotification`) and the DiskArbitration session. On `willUnmount` it tells every volume user (directory watchers, thumbnail and Quick Look requests, preview providers, Git status processes, archive browsers, searches) to release the volume before the unmount (DEVICES-G10, 6.8.20). It publishes an `AsyncStream<VolumeEvent>` consumed by `AppModel`.
- Notes: B.6 fixes "go to This Mac" (no close option).

**DEV-008 · This Mac command bar and context menu** — `P1` · `full` · owner: ExplorerCommands(DriveCommands, NetworkCommands)
- Behaviour: on This Mac the command bar adds the contextual group `network.connectToServer` · `network.disconnectNetworkDrive`, and "…" adds `network.mapNetworkDrive`, `network.disconnectNetworkDrive`, `network.addNetworkLocation` (Appendix A §6.2/§6.3). The page background menu is: View ▸ · Sort ▸ · Group ▸ · Refresh | Connect to Server… · Map Network Drive… · Disconnect Network Drive… · Add a Network Location… | Eject All | Disk Utility · About This Mac (Appendix A §5.18). The same commands are in Tools ▸ Network and Tools ▸ System.
- Mac implementation: Windows "Properties" of This PC → `tools.aboutThisMac` (System Settings ▸ General ▸ About, `x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension`, verify on 26; fallback `/System/Applications/Utilities/System Information.app`); "Open Settings" → `tools.systemSettings` (`x-apple.systempreferences:`); "Manage" → `tools.diskUtility` (`/System/Applications/Utilities/Disk Utility.app`); "Uninstall or change a program" → `go.applications` (uninstall per DEV-190).
- Notes: Win+Pause has no Mac equivalent.

**DEV-009 · Drive nodes in the navigation pane with eject buttons** — `P0` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: This Mac expands lazily to its volumes; removable and ejectable volumes also appear as top-level nodes while `navigation.pane.removableDrivesAtTopLevel` = true (default). Every ejectable volume row shows an inline ⏏ button (hover and selected rows; always visible with Full Keyboard Access focus) that runs `drive.eject` for that volume; while ejecting it shows a spinner and the row is disabled. The button's accessibility label is "Eject “NAME”" / „„NAME“ auswerfen“.
- Mac implementation: ejectable = `volumeIsEjectable || volumeIsRemovable || !volumeIsLocal`; rows are fed by `VolumeMonitor` events; context menus per Appendix A §5.19 (volume rows use §5.11–§5.13 preceded by Expand/Collapse).
- Notes: depends on PANE-007, PANE-008; Windows has no tree eject button (Mac-native addition).

**DEV-010 · Drive context menu** — `P0` · `full` · owner: ExplorerCore(ContextMenuLayout) + ExplorerCommands
- Behaviour: one flat menu (no legacy second menu) per volume kind, exactly as Appendix A §5.11 (internal), §5.12 (removable, disk image, optical) and §5.13 (network). Order: Open group · Pin · (Eject) · Rename Volume… · AutoPlay/Import · burn items · Format / Encrypt / Decrypt / Check for Errors… · Open in Terminal · Copy as Path · Create Alias on Desktop · More Options ▸ (Advanced Sharing…, Restore Previous Versions…, Include in Library ▸, Clean Up…, Show in Finder) · Properties last. The startup volume never shows Format, Encrypt/Decrypt or Eject. With ⌥ held, Eject becomes "Eject for Windows" on FAT/exFAT (DEVICES-G12).
- Mac implementation: `ContextMenuBuilder` evaluates volume capabilities (`VolumeCapabilities`: ejectable, renamable, formattable, encryptable, isBoot, isNetwork, isDiskImage, isOptical, hasDCIM) supplied by `VolumeService`.
- Notes: "Pin to Start" is not applicable (DEV-151); BitLocker items map to DEV-024; "Scan with Microsoft Defender" maps to `tools.checkSecurity` (DEV-170, files only).

**DEV-011 · Unformatted or unreadable media** — `P1` · `full` · owner: ExplorerBrowserUI(ThisMacViewController) + ExplorerSystem(VolumeService)
- Behaviour: macOS itself shows "The disk you attached was not readable by this computer." [Initialize…] [Ignore] [Eject]; MacExplorer does not duplicate that alert. Opening an unmounted/unreadable disk tile (visible via DEV-005) shows a content-unavailable view: "This disk isn't readable by macOS" / „Dieses Volume kann von macOS nicht gelesen werden“, a detail line naming the detected format when known ("Windows partition (NTFS, ReFS or BitLocker)" / „Windows-Partition (NTFS, ReFS oder BitLocker)“, "Linux file system" / „Linux-Dateisystem“), and the buttons Format… (`drive.format`), Eject (`drive.eject`), Open Disk Utility (`tools.diskUtility`).
- Mac implementation: `kDADiskDescriptionMediaContentKey` partition type GUIDs: `EBD0A0A2-B9E5-4433-87C0-68B6B72699C7` (Microsoft basic data), `0FC63DAF-8483-4772-8E79-3D69D8477DE4` (Linux filesystem), `E3C9E316-0B5C-4DB8-817D-F92DF00215AE` (Microsoft reserved); `kDADiskDescriptionVolumeKindKey`. SwiftUI `ContentUnavailableView` hosted in the browser.
- Notes: Windows' "You need to format the disk…" prompt is replaced by the system alert.

**DEV-012 · Read-only file systems** — `P1` · `partial` · owner: ExplorerSystem(VolumeService) + ExplorerCommands
- Behaviour: on read-only volumes (NTFS, ISO 9660/UDF images, optical media, write-protected cards, volumes mounted read-only) New, Paste, Rename, Move to Trash, Delete, New Folder and drops are disabled (base command bar items dimmed, Appendix A §6.4); the tile gets a lock badge and the folder status bar shows "Read-only volume" / „Schreibgeschütztes Volume“. Copying out works.
- Mac implementation: `volumeIsReadOnlyKey` (`isReadOnly` property); command validation reads `VolumeCapabilities.isWritable`. NTFS is mounted read-only by `ntfs.fs`.
- Notes: partial because NTFS write needs third-party drivers (FSKit or macFUSE), which MacExplorer neither ships nor installs; the user guide explains it.

**DEV-013 · File system constraints when copying to drives** — `P1` · `full` · owner: ExplorerOperations(FileOperationEngine preflight) + ExplorerCore(FileSystemConstraints)
- Behaviour: before a copy or move starts (during discovery, OPS-046), items that cannot exist on the destination are reported in one list, not halfway through: files ≥ 4 GiB on FAT32 ("The file “X” is too large for the destination file system." / „Die Datei „X“ ist zu groß für das Zieldateisystem.“), names with characters or forms the target rejects (msdos/exfat/smbfs: `\ / : * ? " < > |`, trailing dot or space, reserved names CON, PRN, AUX, NUL, COM1–COM9, LPT1–LPT9), names longer than the target limit, symlinks or hard links on volumes without support. The conflict detector uses the destination's case rules ("a.txt" and "A.txt" coexist on case-sensitive APFS, collide elsewhere). Choices per item: Skip, Skip All, Cancel; for names DEV-055 applies.
- Mac implementation: `volumeMaximumFileSizeKey` (FAT32: 4 GiB − 1), `volumeSupportsCaseSensitiveNamesKey`, `volumeSupportsCasePreservedNamesKey`, `volumeSupportsHardLinksKey`, `volumeSupportsSymbolicLinksKey`, `volumeSupportsExtendedSecurityKey`, `volumeMaximumFileNameLength` (via `pathconf(_PC_NAME_MAX)`); pure rule evaluation in `FileSystemConstraints` (Core).
- Notes: shares the conflict dialog of OPS-059 with a reason line.

#### 6.8.2 Drive operations

**DEV-014 · Eject** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: `drive.eject` (⌘E; ⏏ in the navigation pane; context menus; command bar group when an ejectable volume is selected) unmounts and ejects the selected volume(s). Order of steps: (1) DEVICES-G10 check of MacExplorer's own jobs; (2) DEVICES-G7 Trash check; (3) MacExplorer releases its own handles on the volume; (4) unmount; (5) eject. If the whole disk has several mounted volumes: "Do you want to eject “X” only, or all N volumes on the disk?" / „Möchtest du nur „X“ oder alle N Volumes auf dem Datenträger auswerfen?“ [Eject All] [Eject] [Cancel]. Busy volume: "The disk “NAME” wasn't ejected because one or more programs may be using it." / „Das Volume „NAME“ wurde nicht ausgeworfen, da es von einem oder mehreren Programmen verwendet wird.“ listing the blocking apps ("“Preview” is using it"), buttons [Force Eject…] [Try Again] [Cancel]; Force Eject asks once more ("Force-ejecting can cause data loss in the open files." / „Das erzwungene Auswerfen kann zu Datenverlust in geöffneten Dateien führen.“). Success is silent in the UI (the volume disappears); with `general.notifications.driveCanBeRemoved` (default true) a notification says "“NAME” can now be safely removed." / „„NAME“ kann jetzt sicher entfernt werden.“. Ejecting a disk image detaches it; optical drives open the tray.
- Mac implementation: `DADiskCreateFromVolumePath` → `DADiskCopyWholeDisk` → `DADiskUnmount(whole, kDADiskUnmountOptionWhole)` (or the single volume) → `DADiskEject`; dissenter status via `DADissenterGetStatus`/`DADissenterGetStatusString`; force: `kDADiskUnmountOptionForce`. Blocking processes via libproc (`proc_listpids`, `proc_pidinfo(PROC_PIDLISTFDS)`, `proc_pidfdinfo`) with `lsof -Fpcn +f -- <mount>` as fallback through `ProcessRunner`; names from `NSRunningApplication(processIdentifier:)`. Network volumes: `FileManager.unmountVolume(at:options:)`. Before unmounting, `VolumeMonitor` releases FSEvents streams, `DispatchSource` watchers, Quick Look and thumbnail requests, previews, archive readers and Git processes for the volume and navigates tabs to This Mac (NAV-153). `UNUserNotificationCenter` for the notification.
- Notes: `O_EVTONLY` watchers and FSEvents streams do not block the unmount, ordinary descriptors do (verified locally; DEVICES-G8). MacExplorer never registers DiskArbitration approval callbacks (DEVICES-G7).

**DEV-015 · Eject All** — `P2` · `full` · owner: ExplorerCommands(DriveCommands)
- Behaviour: `drive.ejectAll` (⌥⇧⌘E, a normal File menu item below Eject and in Tools ▸ Drive ▸; ⌥⌘E is the global new-window shortcut, D-05; This Mac background menu and navigation pane This Mac node) ejects every ejectable volume (removable, external, disk images, optical, network). The DEVICES-G7 Trash check and DEVICES-G10 job check run once, aggregated, before anything is ejected; afterwards failures are reported in one alert listing each volume with its reason; successfully ejected volumes stay ejected.
- Mac implementation: iterates DEV-014 per whole disk (partitions of one disk are ejected together), sequentially to keep error attribution clear.
- Notes: Mac extra (Windows ejects one device at a time).

**DEV-016 · Rename a volume** — `P1` · `full` · owner: ExplorerSystem(VolumeService) + ExplorerCore(VolumeNameValidator)
- Behaviour: `file.rename` (title "Rename Volume…" / „Volume umbenennen …“; F2, Finder preset also ↩) edits the name inline in the tile or navigation pane row with the file rename editor; Properties ▸ General also has the name field. Limits by format: msdos (FAT) 11 characters, stored in upper case (the editor shows the upper-case result before commit), exfat 11 characters, APFS/HFS+ 255 UTF-8 bytes and no ":" on HFS+. Errors are shown in the rename balloon: "The name is too long for this volume." / „Der Name ist zu lang für dieses Volume.“; network volumes and read-only volumes: "The volume can't be renamed." / „Das Volume kann nicht umbenannt werden.“ (the command is disabled for them). Renaming the startup volume asks for administrator authorization.
- Mac implementation: `URLResourceValues.volumeName` via `setResourceValues` (settable), fallback `DADiskRename(disk, name, kDADiskRenameOptionDefault, …)`, last resort `diskutil rename <disk> <name>`; the startup volume through the privileged helper (DEV-204). Validation is pure (`VolumeNameValidator` keyed by `volumeTypeName`).
- Notes: undoable (rename back) like file renames.

**DEV-017 · Format drive** — `P1` · `partial` · owner: ExplorerDialogsUI(FormatSheet) + ExplorerSystem(VolumeService)
- Behaviour: `drive.format` opens the sheet "Format “NAME”" / „„NAME“ formatieren“ with fields in Windows order: Capacity (read-only), File system (pop-up: APFS, APFS (Case-sensitive), APFS (Encrypted), ExFAT, MS-DOS (FAT32), Mac OS Extended (Journaled), Mac OS Extended (Case-sensitive, Journaled)), Allocation unit size (FAT and ExFAT only, "Default allocation size" / „Standardgröße der Zuordnungseinheit“ plus the valid sizes; hidden otherwise), [Restore Device Defaults], Volume label, Scheme (whole disk only: GUID Partition Map, Master Boot Record), [x] Quick Format. Default file system: MS-DOS (FAT32) for removable media up to 32 GB, ExFAT above 32 GB, APFS for internal and external SSD/HDD. Unchecking Quick Format is disabled on SSDs with the tooltip "A full format isn't useful on solid-state drives." / „Ein vollständiges Formatieren ist auf SSDs nicht sinnvoll.“. [Start] shows a destructive alert "Formatting will erase all data on “NAME”." / „Beim Formatieren werden alle Daten auf „NAME“ gelöscht.“ with a red [Erase] / [Löschen] and [Cancel] (default). Progress appears in the sheet; completion: "Format complete." / „Formatieren abgeschlossen.“. The startup volume and its APFS container cannot be formatted (command disabled; "You can't format the startup disk." / „Das Startvolume kann nicht formatiert werden.“).
- Mac implementation: `diskutil eraseVolume <personality> <name> <disk>` (single volume) or `diskutil eraseDisk <personality> <name> <GPT|MBR> <wholeDisk>`; allocation unit: `diskutil eraseVolume %noformat%` then `newfs_msdos -c` / `newfs_exfat -b`; APFS (Encrypted): `diskutil apfs eraseVolume … -stdinpassphrase` (passphrase only on stdin); full format on HDD: `diskutil secureErase`. Progress parsed from diskutil output (`[ / 0%..10%..`). External disks owned by the console user are erased without root; internal disks go through the helper (DEV-204). Hard block list: boot volume, its container, the Recovery container.
- Notes: partial: no NTFS or ReFS, allocation unit only for FAT/ExFAT.

**DEV-018 · Volume Properties: General** — `P1` · `partial` · owner: ExplorerDialogsUI(PropertiesWindow, Volume tab)
- Behaviour: `file.properties` (⌘I, ⌥↩) on a volume opens the Properties window with tabs General · Tools · Hardware · Sharing · Security · Previous Versions · Customize (PANE-107 order), showing only tabs with content (DEV-023); error checking is on the Tools tab (PANE-147), the disk details on the Hardware tab (PANE-149). General shows: icon (clickable, DEV-026) and name field; Type; File system; Used space, Free space and Capacity, each as exact bytes plus the adaptive size; a donut chart (used/free, purgeable shaded); Mount point; Device (`disk4s1`); Connection (protocol); Encrypted; Journaled; Case-sensitive; Owners enabled (DEV-171); Volume UUID; Created; Purgeable; Spotlight indexing status; Trash use (DEVICES-G11); for disk images the source (DEV-036); the button [Clean Up…] (DEV-021).
- Mac implementation: capacity keys as in DEV-002, `volumeIsJournalingKey`, `volumeCreationDateKey`, `volumeSupportsCaseSensitiveNamesKey`; SwiftUI `Chart` with `SectorMark`; indexing status `mdutil -s <mount>` (toggling needs root: `mdutil -i on|off` via the helper, DEV-204).
- Notes: "Compress this drive" is not applicable (APFS per-file compression, DEV-166); Quota and ReadyBoost tabs are omitted (DEV-023).

**DEV-019 · Check for errors (First Aid)** — `P2` · `full` · owner: ExplorerSystem(VolumeService) + ExplorerDialogsUI(PropertiesWindow, Tools tab)
- Behaviour: Properties ▸ Tools ▸ Error checking (PANE-147) and the drive context-menu command `drive.firstAid` "Check for Errors…" / „Auf Fehler überprüfen …“ (DEV-010) open the same progress sheet. It verifies the volume and reports "No errors were found." / „Es wurden keine Fehler gefunden.“, or offers [Repair] when errors are found. The startup volume can only be verified; instead of [Repair] it shows "Repair the startup disk from macOS Recovery." / „Repariere das Startvolume in der macOS-Wiederherstellung.“. [Show Details] reveals the raw log. The S.M.A.R.T. status belongs to the Hardware section (DEV-022).
- Mac implementation: `diskutil verifyVolume` and `repairVolume`, output streamed by `ProcessRunner` (6.8.20 rule 1); a repair that needs administrator rights runs through `PrivilegedExecutor` with the system authentication prompt (D-55, DEV-204).
- Notes: PANE-147 refers here (one specification, one checklist section).

**DEV-020 · Optimize and defragment drive** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: APFS on SSDs issues TRIM automatically and HFS+ defragments small files on the fly; `trimforce` needs root and a reboot.
- Mac implementation: none; the user guide explains it.
- Notes: Mac alternative: none needed (the system maintains the disk); First Aid through Check for Errors… (PANE-147) for health.

**DEV-021 · Disk Cleanup (Clean Up…)** — `P2` · `partial` · owner: ExplorerDialogsUI(CleanUpSheet) + ExplorerSystem(VolumeService)
- Behaviour: `drive.cleanUp` opens a checklist with sizes and a running total, computed off the main thread: that volume's Trash (DEV-100), MacExplorer's own caches (thumbnail memory cache, archive temp folders, RDP temp files), the user's `~/Library/Caches` (unchecked by default, warning "Apps may need to rebuild these files." / „Apps müssen diese Dateien eventuell neu erstellen.“; sandbox containers excluded), Large files (1 GB = 1 024³ bytes or more, without hidden items: on the volume that holds the home folder they are searched in the home folder without `~/Library`, on other volumes on the whole volume; shown as a list the user reviews; removal moves them to the Trash), old Downloads (top-level items of Downloads added more than 90 days ago by date added, whatever their size; moved to the Trash), and the purgeable space line (informational) with [Storage Settings…] (`tools.storageSettings`, `x-apple.systempreferences:com.apple.settings.Storage`). Only MacExplorer's own caches are checked when the sheet opens (Windows Disk Cleanup checks only what is rebuilt automatically); volumes that do not hold the home folder offer only their Trash and Large files. [Clean Up] runs the checked categories as normal operations (Trash moves are undoable).
- Mac implementation: Spotlight `kMDItemFSSize > 1 GB` scoped to the volume, crawler fallback on non-indexed volumes (dataless files skipped, DEV-067).
- Notes: partial: macOS has no cleanup-handler registry; system files are never touched.

**DEV-022 · Hardware section** — `P2` · `full` · owner: ExplorerDialogsUI(PropertiesWindow, Hardware tab) + ExplorerSystem(VolumeService)
- Behaviour: Properties ▸ Hardware of a volume (PANE-149) lists the disks of the volume with Name, Type and the key/value block Vendor, Model, Connection, Bus, Media name, Media size, Removable, Internal, Solid state, SMART status, Partition scheme; [System Information…] opens System Information.
- Mac implementation: DiskArbitration and `diskutil info -plist`.
- Notes: PANE-149 refers here.

**DEV-023 · Other volume tabs (Sharing, Security, Previous Versions, Quota, ReadyBoost, Customize)** — `P2` · `partial` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: Sharing → DEV-056 for the volume root; Security → DEV-157 for the root plus "Ignore ownership on this volume" (DEV-171); Previous Versions → DEV-152/DEV-154; Customize → volume icon (DEV-026). Quota: APFS volume quota and reserve shown read-only in General when set. ReadyBoost: omitted. Tabs without content are not shown.
- Mac implementation: quota/reserve from `diskutil apfs list -plist` (changing needs `diskutil apfs setQuota` as root; not offered in 1.0).
- Notes: partial (Quota read-only, ReadyBoost not applicable).

**DEV-024 · BitLocker → FileVault and APFS encryption** — `P2` · `partial` · owner: ExplorerSystem(VolumeService)
- Behaviour: startup volume: Properties shows FileVault status and [FileVault Settings…] (`x-apple.systempreferences:com.apple.preference.security?FileVault`, verify on 26). External APFS volumes: `drive.encrypt` ("Encrypt “NAME”…") asks for password, verification and hint in a sheet, then encrypts in the background (progress in the File Operations window); `drive.decrypt` ("Decrypt “NAME”…") asks for the password. HFS+ volumes: Encrypt explains "“NAME” must be erased as APFS (Encrypted) first." with [Format…]. Locked APFS volumes show a padlock badge and open a password sheet ("Enter the password to unlock “NAME”." / „Gib das Passwort ein, um „NAME“ zu entsperren.“, [ ] Remember this password in my keychain). Change password is offered in the Encrypt sheet when already encrypted. BitLocker volumes are labelled "BitLocker-encrypted (not supported on macOS)" / „Mit BitLocker verschlüsselt (von macOS nicht unterstützt)“.
- Mac implementation: `fdesetup status` (no root); `diskutil apfs encryptVolume <disk> -user disk -stdinpassphrase`, `diskutil apfs setPassphraseHint`, `diskutil apfs decryptVolume`, `diskutil apfs unlockVolume <disk> -stdinpassphrase`, `diskutil apfs changePassphrase`; passwords only over stdin; `NSSecureTextField`; optional Keychain item (`kSecClassGenericPassword`, service = bundle identifier + ".volume", account = volume UUID). Locked detection: DiskArbitration (not mounted, APFS role) plus `diskutil apfs list -plist` "Locked": true.
- Notes: partial: BitLocker itself is not supported. Unlock and Change Password have no Command ID (open issue 3).

**DEV-025 · AutoPlay** — `P2` · `partial` · owner: ExplorerSystem(AutoPlayService)
- Behaviour: while MacExplorer runs and `integrations.autoPlay.enabled` = true, inserting a removable drive, memory card or camera posts a notification "USB Drive “NAME”" / „USB-Laufwerk „NAME““ with the body "Choose what happens with removable drives." / „Wähle aus, was mit Wechseldatenträgern geschehen soll.“ and actions per class: removable drive (`integrations.autoPlay.removableDrive`: ask · openFolder · takeNoAction) and memory card (`integrations.autoPlay.memoryCard`: ask · importPhotos · openFolder · takeNoAction); cameras/phones offer Import Photos and Videos and Open Image Capture. "Ask" shows the actions "Open folder to view files" / „Ordner öffnen, um Dateien anzuzeigen“, "Import photos and videos" / „Fotos und Videos importieren“ (cards and cameras), "Take no action" / „Keine Aktion durchführen“; a chosen action for a class can be remembered from the chooser. `drive.openAutoPlay` shows the chooser for the selected volume. If notifications are denied, an in-app HUD is used in the frontmost window. AutoPlay is **off by default** (D-133): connecting a drive asks nothing until the user turns it on in Settings ▸ Integrations ▸ AutoPlay; `drive.openAutoPlay` works either way. At most one in-app chooser is on screen; the prompts of further drives wait (one per drive) and follow one after the other. When a drive is unmounted or ejected, or a device disconnected, its open chooser closes without an action, its waiting prompt is dropped and its notification is withdrawn; a late answer to it does nothing.
- Mac implementation: `DARegisterDiskAppearedCallback` (whole disks with mountable volumes) + `didMountNotification` (path); classification: memory card = DA protocol "Secure Digital", media name containing "SD"/"Card", or a `DCIM` folder; cameras via `ICDeviceBrowser` (DEV-028); optical via DEV-040. `UNUserNotificationCenter` with a `UNNotificationCategory` per class. Import opens Photos (`/System/Applications/Photos.app`) or runs DEV-031; per-camera "Connecting this device opens" = `ICDevice.autolaunchApplicationPath` (read/write) in the device's Properties.
- Notes: partial: macOS has no AutoPlay handler registry; MacExplorer must be running (DEV-196).

**DEV-026 · Change volume icon** — `P2` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: in Properties ▸ General (and Customize), selecting the icon and pasting an image (⌘V), dropping an image or choosing [Change Icon…] sets a custom volume icon; ⌫ on the selected icon or [Restore Default] removes it. FAT/ExFAT media with an `autorun.inf` `icon=` entry show that icon read-only when no Mac custom icon exists.
- Mac implementation: `NSWorkspace.shared.setIcon(image, forFile: volumeRoot, options: [])` (writes `.VolumeIcon.icns` and the custom-icon flag; `nil` restores); `autorun.inf` parsed as INI (`[autorun] icon=file.ico[,index]`), `.ico` decoded with ImageIO.
- Notes: undoable (restores the previous icon data).

#### 6.8.3 Removable media, phones and cameras

**DEV-027 · USB drives and memory cards** — `P0` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: USB sticks, external disks and memory cards appear under This Mac ▸ Devices and drives and as top-level navigation pane nodes (DEV-009) with the `externaldrive` or `sdcard` symbol; they behave like any folder (all views, operations, search). Memory cards with a `DCIM` folder offer `drive.importPictures` and trigger the memory-card AutoPlay class (DEV-025). The first access asks the Removable Volumes consent ("MacExplorer would like to access files on a removable volume."); with Full Disk Access no prompt appears.
- Mac implementation: standard mounted volumes; card detection via `kDADiskDescriptionDeviceProtocolKey == "Secure Digital"`, the media name, or `DCIM`; `NSRemovableVolumesUsageDescription` (DEV-200).
- Notes: delete policy on removable drives is DEVICES-G6.

**DEV-028 · Cameras and phones (PTP) as browsable devices** — `P2` · `partial` · owner: ExplorerSystem(DeviceBrowser) + ExplorerModel(DeviceLocationProvider)
- Behaviour: connected cameras, iPhones, iPads and phones in PTP mode appear under Devices and drives and in the navigation pane (`navigation.pane.showDevices`, default true) with a camera or phone symbol and a read-only badge. Opening one shows its folder tree (for example DCIM ▸ 100APPLE) with thumbnails and the basic columns Name, Date, Size, Type. Supported: copy out (drag, ⌘C/⌘V, Copy to…), Quick Look after download to a temp folder, Delete from device (`file.moveToTrash` becomes "Delete from Device…" with a permanent-delete confirmation), Import… (`drive.importPictures`, DEV-031), Open Image Capture. Not supported: copying onto the device, rename, new folder.
- Mac implementation: `ImageCaptureCore`: `ICDeviceBrowser` (`browsedDeviceTypeMask` = camera + local/shared/Bonjour/Bluetooth location masks), `deviceBrowser(_:didAdd:moreComing:)`, `ICCameraDevice.requestOpenSession()`, `mediaFiles`/`contents` (`ICCameraFolder`/`ICCameraFile`), `requestThumbnail`, `requestMetadata`, `requestDownloadFile(_:options:downloadDelegate:didDownloadSelector:contextInfo:)` with `ICDownloadOption.downloadsDirectoryURL`, `.saveAsFilename`, `.overwrite`, and `requestDeleteFiles(_:deleteFailed:completion:)`. The copy engine treats a device item as a download source. A virtual `Location` case for devices is needed (open issue 4).
- Notes: the iOS-only ICC authorization calls (`requestContentsAuthorization`) do not exist on macOS; uploading is not supported by ICC for most devices. Depends on PANE-014.

**DEV-029 · iPhone and iPad** — `P2` · `partial` · owner: ExplorerSystem(DeviceBrowser)
- Behaviour: same as DEV-028 after the user taps "Trust" on the device; the name comes from the device ("Alex's iPhone") with the `iphone`/`ipad` symbol. App documents (Finder ▸ iPhone ▸ Files) are not available; the device's context menu offers Show in Finder (DEV-203) for them.
- Mac implementation: ICC as DEV-028 (`ICDevice.name`); the MobileDevice framework is private and not used.
- Notes: partial: photos and videos only.

**DEV-030 · Android and other MTP devices** — `P2` · `partial` · owner: ExplorerSystem(DeviceBrowser)
- Behaviour: phones in PTP / "Transfer photos" mode work as DEV-028. When an Android phone is connected in MTP mode, its device node shows the empty state "Switch your phone to “Transfer photos (PTP)” to see its photos here, or use a file transfer app." / „Stelle dein Telefon auf „Fotos übertragen (PTP)“ um, um seine Fotos hier zu sehen, oder verwende eine App zur Dateiübertragung.“.
- Mac implementation: MTP detection via IOKit (`IOServiceMatching("IOUSBHostDevice")`, USB interface class 6/subclass 1 or the MTP interface string, known Android vendor IDs); no MTP stack in 1.0.
- Notes: partial: full MTP needs libmtp/libusb (third-party, excluded by D-31); an own MTP implementation over IOUSBHost is a post-1.0 option.

**DEV-031 · Import pictures and videos** — `P2` · `full` · owner: ExplorerOperations(ImportJob) + ExplorerDialogsUI(ImportSheet)
- Behaviour: `drive.importPictures` ("Import Pictures and Videos…") on a camera, phone or card opens a sheet: destination (default `~/Pictures`), subfolder naming (None · Year · Year-Month (default, "Group by month") · Date taken), [ ] Delete from device after importing, [Import]; plus buttons [Open Photos] and [Open Image Capture]. Import runs as a file operation with progress, conflicts (OPS-059) and cancel; items already imported are recognised by name + size + date and skipped. On completion the destination opens in a new tab.
- Mac implementation: ICC downloads (DEV-028) for devices, ordinary copies for cards; date from `requestMetadata`/EXIF (`dateTaken`), falling back to the file date; Photos/Image Capture via `NSWorkspace.open(_:withApplicationAt:configuration:)` (Photos shows its import view for connected cameras).
- Notes: —

**DEV-032 · Phone Link wireless phone node** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: macOS has no public API for wireless phone file systems; iPhone Mirroring has no API.
- Mac implementation: none.
- Notes: Mac alternative: AirDrop (DEV-139) and the PTP device node (DEV-028).

#### 6.8.4 Disk images and optical media

**DEV-033 · Mount ISO and IMG images** — `P1` · `full` · owner: ExplorerSystem(VolumeService.DiskImages)
- Behaviour: opening an `.iso`, `.img`, `.dmg`, `.cdr`, `.sparseimage` or `.sparsebundle` (double-click, ↩, `file.open`) with `files.diskImages.open` = mountAndOpen (default) attaches it and navigates the current tab to the mounted volume; with `defaultApp` it opens with the default app. `drive.mount` ("Mount" / „Aktivieren“) attaches without navigating. ISO 9660/UDF images mount read-only. While attaching, an indeterminate progress HUD shows "Mounting “NAME”…" / „„NAME“ wird aktiviert …“ ("Verifying…" / „Überprüfen …“ while `files.diskImages.verify` = true). Failure: "“NAME” couldn't be mounted." / „„NAME“ konnte nicht aktiviert werden.“ with the reason. An already attached image is not attached twice; its volume opens.
- Mac implementation: `diskutil image attach --plist [--readOnly] <url>` when available (macOS 27 deprecates `hdiutil attach`), otherwise `hdiutil attach -plist [-readonly] [-noverify] <file>` (never `-nobrowse`, so the volume stays visible; `-noverify` only when `files.diskImages.verify` = false); raw `.img` may need `-imagekey diskimage-class=CRawDiskImage`. Parse the plist for `mount-point`. Never hand images to DiskImageMounter (it would open a Finder window). `drive.verifyImage` runs `hdiutil verify`.
- Notes: Windows opens the mounted drive, so does MacExplorer.

**DEV-034 · Mount VHD / VHDX** — `P2` · `partial` · owner: ExplorerSystem(VolumeService.DiskImages)
- Behaviour: fixed-size `.vhd` files mount experimentally as raw images; dynamic/differencing VHD and all `.vhdx` show "This disk image format isn't supported on macOS." / „Dieses Image-Format wird von macOS nicht unterstützt.“ and `drive.mount` is disabled with the tooltip "macOS cannot mount VHD images" (Appendix A §5.10) for them.
- Mac implementation: read the 512-byte footer (`conectix` cookie, disk type 2 = fixed); fixed VHD via `hdiutil attach -imagekey diskimage-class=CRawDiskImage` (verify that the trailing footer is tolerated).
- Notes: partial (fixed VHD only).

**DEV-035 · Mac disk images (DMG, sparse, CDR) incl. encrypted** — `P1` · `full` · owner: ExplorerSystem(VolumeService.DiskImages) + ExplorerDialogsUI(PasswordSheet)
- Behaviour: as DEV-033. Encrypted images ask for the password in a sheet ("Enter a password to access “NAME”." / „Gib ein Passwort ein, um auf „NAME“ zuzugreifen.“, [ ] Remember password in my keychain). Images with a license agreement show the agreement text with [Agree] [Disagree]; only Agree continues. Properties of a mounted image show whether it came from the internet (quarantine, DEV-169); Gatekeeper still assesses apps inside.
- Mac implementation: `hdiutil isencrypted <file>`; password via `-stdinpass` (`--stdinpassphrase` for `diskutil image`), never on the command line; SLA: `hdiutil attach` with the agreement printed, "Y" written to stdin only after Agree; Keychain item (`kSecClassGenericPassword`, account = image path hash).
- Notes: not a Windows feature; required for a Finder replacement.

**DEV-036 · Eject a disk image and show its source** — `P1` · `full` · owner: ExplorerSystem(VolumeService.DiskImages)
- Behaviour: `drive.eject` (⌘E) detaches the image. The tile's secondary line reads "Disk image" / „Festplattenimage“; Properties show "Disk image: /path/file.dmg" with [Show Disk Image]; `file.openFileLocation` titled "Show Disk Image" / „Image zeigen“ (⌥⌘R) reveals and selects the image file.
- Mac implementation: `hdiutil detach /dev/diskN` or `DADiskEject`; source path from `hdiutil info -plist` (`images[].image-path` matched by `system-entities[].dev-entry`). Disk images are recognised by DA protocol "Virtual Interface" + model "Disk Image" (DEVICES-G6).
- Notes: —

**DEV-037 · Burn disc image** — `P2` · `partial` · owner: ExplorerSystem(BurnService)
- Behaviour: `drive.burnImage` ("Burn Disc Image…", shown only when a burner is attached) opens a sheet: burner pop-up, [x] Verify disc after burning, [x] Eject when done, [Burn]; progress and result in the sheet.
- Mac implementation: DiscRecordingUI `DRBurnSetupPanel`/`DRBurnProgressPanel` (native flow) or `hdiutil burn <image> [-verifyburn] [-eject]` with progress parsing; burner presence from `DRDevice.devices()`.
- Notes: partial: requires optical hardware; test coverage is manual.

**DEV-038 · Burn files to disc, Finish burning, Erase disc** — `P2` · `partial` · owner: ExplorerSystem(BurnService)
- Behaviour: with blank media inserted, the optical drive node shows a virtual "Files Ready to Be Written to the Disc" folder; dropped items are collected there (aliases, no copy). `drive.burnToDisc` / `drive.finishBurning` opens the burn sheet (disc title, speed, [x] Close after burning) and writes a mastered disc. `drive.eraseDisc` on RW media asks Quick/Full and erases.
- Mac implementation: DiscRecording `DRFolder`/`DRFile` virtual hierarchy, `DRTrack.trackForRootFolder`, `DRBurn`; alternatively `hdiutil makehybrid -iso -joliet -udf` then DEV-037; erase `DRErase` or `drutil erase quick|full`.
- Notes: partial: Windows' "Like a USB flash drive" (Live File System) is not supported on macOS; only mastered discs.

**DEV-039 · New disk image from a folder** — `P2` · `full` · owner: ExplorerSystem(VolumeService.DiskImages) + ExplorerDialogsUI(NewDiskImageSheet)
- Behaviour: `drive.newDiskImageFromFolder` ("New Disk Image from “Folder”…") opens a sheet: name (default = folder name, unique-name rule "Name (2).dmg"), format (Compressed UDZO (default), ULFO, ULMO, bzip2 UDBZ, Read-only UDRO, Read/write UDRW, Sparse UDSP), encryption (None, AES-128, AES-256) with password fields, destination (default = parent folder). Runs as a file operation; the new image is selected when done.
- Mac implementation: `hdiutil create -srcfolder <folder> -format <fmt> -volname <name> [-encryption AES-256 -stdinpass] <out.dmg>` (or `diskutil image create` on 27+).
- Notes: Mac extra.

**DEV-040 · Optical drives and audio CDs** — `P2` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: optical volumes use the `opticaldisc` symbol and the media label; audio CDs show their tracks as `.aiff` files (cddafs) that can be played or copied. An empty optical drive appears only when `view.hideEmptyDrives` = false. `drive.eject` (⌘E) ejects media or opens the tray of an empty drive.
- Mac implementation: `cd9660`, `udf`, `cddafs` volume types; empty drives via `DRDevice.devices()`; eject without media `DRDevice.ejectMedia()` or `drutil eject`.
- Notes: —

#### 6.8.5 Network

**DEV-041 · Network discovery** — `P1` · `full` · owner: ExplorerSystem(NetworkBrowser)
- Behaviour: `Location.network` (`go.network`, ⇧⌘K; navigation pane Network node, PANE-009) lists discovered devices, grouped by `networkCategory` in the fixed order Computer, Media Devices, Network Infrastructure, Printers, Scanners, Other Devices (German: Computer, Mediengeräte, Netzwerkinfrastruktur, Drucker, Scanner, Andere Geräte); default layout Large icons, Details columns Name 200 · Category 130 · Workgroup 120 · Network location 200 (Appendix C §C.2.2). Hosts appear and disappear live. Opening a computer lists its shares (DEV-043). Saved mapped servers appear with `discoveryMethod` "Saved". Icons: `desktopcomputer`, `laptopcomputer`, `server.rack`, `printer`, `scanner`, `tv`, `wifi.router` (Mac model from `_device-info._tcp` TXT `model=`).
- Mac implementation: `NWBrowser(for: .bonjour(type:domain:))` for `_smb._tcp`, `_afpovertcp._tcp` (only where `/sbin/mount_afp` exists, i.e. macOS 26; AFP was removed in 27), `_nfs._tcp`, `_webdav._tcp`, `_webdavs._tcp`, `_sftp-ssh._tcp`, `_ssh._tcp`, `_ftp._tcp`, `_adisk._tcp`, `_device-info._tcp`, `_airplay._tcp`, `_raop._tcp`, `_ipp._tcp`, `_ipps._tcp`, `_printer._tcp`, `_uscan._tcp`, `_scanner._tcp`, `_rfb._tcp`, `_http._tcp` (all listed in `NSBonjourServices`). Windows PCs without Bonjour: own WS-Discovery Probe (UDP multicast 239.255.255.250:3702 via `NWConnectionGroup` + `NWMulticastGroup`) and SSDP M-SEARCH (239.255.255.250:1900; fetch the `LOCATION` description for friendlyName, manufacturer, modelName, presentationURL). Entries are merged into one host (DEVICES-G4). Properties `workgroup` (from the WS-Discovery metadata of Windows computers), `networkLocation`, `discoveryMethod`, `ipAddress`, `model`, `services`.
- Notes: all discovery needs the Local Network permission (DEV-201). Whether macOS 26 requires the `com.apple.developer.networking.multicast` entitlement for the WS-Discovery/SSDP multicast sockets of a non-sandboxed Developer ID app must be verified (it is required on iOS); without it only Bonjour discovery remains.

**DEV-042 · Local network access banner** — `P1` · `full` · owner: ExplorerBrowserUI(InfoBar) + ExplorerSystem(NetworkBrowser)
- Behaviour: when Local Network access is denied, Network (and a failing mount of a local server) shows a dismissible banner under the command bar: "Local network access is turned off. Network computers and devices aren't visible. Click to open Privacy settings…" / „Der Zugriff auf das lokale Netzwerk ist deaktiviert. Computer und Geräte im Netzwerk sind nicht sichtbar. Klicke hier, um die Datenschutzeinstellungen zu öffnen …“. Clicking opens System Settings; the banner disappears automatically once browsing succeeds. The first browse triggers the system prompt "Allow “MacExplorer” to find devices on local networks?".
- Mac implementation: `NSLocalNetworkUsageDescription` + `NSBonjourServices` (DEV-200); denial detected from `NWBrowser` state `.waiting` with `kDNSServiceErr_PolicyDenied` (−65570); deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork`; `network.settings` opens the same pane.
- Notes: the "File Sharing is off" hint only appears when the user tries to share (DEV-056).

**DEV-043 · Browse a server: share list** — `P1` · `full` · owner: ExplorerSystem(NetworkBrowser) + ExplorerModel(NetworkHostLocationProvider)
- Behaviour: opening a host (`Location.networkHost`) or typing `\\server` / `smb://server` lists its disk shares as folders with the network-share icon (columns Name, Type, Comments); `$` admin shares are hidden unless `navigation.network.showHiddenShares` = true; printers are listed under Type "Printer" and open Printers & Scanners. If authentication is needed, the system NetAuth dialog appears first (DEV-046). Opening a share mounts it (DEV-044 mount path, reusing the session) and navigates into the mount; already mounted shares open directly and carry a "connected" badge. The address bar shows `smb://server` or `\\server` per `navigation.addressBar.networkPathStyle`.
- Mac implementation: `smbutil view -N //[domain;][user@]server` (reuses the session, never prompts; `-G` allows guest, `-g` guest only) parsed as the Share/Type/Comments table; fallback `NetFSMountURLAsync(smb://server)` with `kNAUIOptionKey: kNAUIOptionAllowUI` (system share picker). Header view DEVICES-G1.
- Notes: SMB only; NFS exports via `showmount -e` are a P2 addition.

**DEV-044 · Map network drive** — `P1` · `partial` · owner: ExplorerDialogsUI(ConnectToServerSheet) + ExplorerSystem(NetworkMounter) + ExplorerStores(NetworkLocationStore)
- Behaviour: `network.mapNetworkDrive` ("Map Network Drive…") and `network.connectToServer` ("Connect to Server…", ⌘K) open the same sheet: Folder/Server combo box with recent servers and favorites (+), [Browse…] (network browser DEV-041/DEV-043 in a sheet), example line "Examples: smb://server/share, \\\\server\\share, vnc://mac.local" (DEVICES-G5), [x] Reconnect at login (default on), [ ] Connect using different credentials, optional Label (Windows' drive letter becomes a free text label such as "Z:" shown in brackets), link "Connect to a Web site that you can use to store your documents and pictures" (DEV-047), [Connect] / [Cancel]. A progress sheet "Connecting to “server”…" / „Verbindung zu „server“ wird hergestellt …“ with Cancel appears while mounting. On success the tab navigates to the share (plus sub-path) and the mapping appears in This Mac ▸ Network locations and the navigation pane, named "share (\\\\server) (Z:)" in UNC style or "share on server (Z:)".
- Mac implementation: the input is normalized by DEV-050; `NetFSMountURLAsync(url, nil, user, pass, openOptions, mountOptions, &requestID, queue, callback)` with `kNAUIOptionKey: kNAUIOptionAllowUI` and mount options `kNetFSSoftMountKey` (avoids hangs); the callback returns mount points. Record in `NetworkLocationStore` (`mappedDrives.json`): `{id, url, label, displayName, reconnectAtLogin, useDifferentCredentials, lastMountPath, lastConnected}`; recent servers keep 20 entries.
- Notes: partial: no drive letters. Connect to Server without "Reconnect at login" is Finder's plain connect (no saved mapping).

**DEV-045 · Reconnect at login** — `P1` · `full` · owner: ExplorerSystem(NetworkMounter)
- Behaviour: at app launch (and therefore at login when `general.openAtLogin` is on, DEV-196), on network path changes to satisfied and on wake, every mapping with `reconnectAtLogin` = true that is not mounted is mounted silently. Failures mark the mapping disconnected (DEV-052) and post one aggregated notification "Couldn't reconnect all network drives." / „Nicht alle Netzlaufwerke konnten wieder verbunden werden.“ when `general.notifications.networkDrivesNotReconnected` = true. `network.reconnectAtLogin` toggles the flag per mapping from its context menu.
- Mac implementation: `NetFSMountURLAsync` with `kNAUIOptionKey: kNAUIOptionNoUI` (Keychain and Kerberos credentials are used automatically); `NWPathMonitor`; `NSWorkspace.didWakeNotification`; attempts spaced 5 s apart, at most 3 per trigger.
- Notes: requires MacExplorer to run at login for Windows parity; this stays opt-in (D-09).

**DEV-046 · Credentials and Keychain** — `P1` · `full` · owner: ExplorerSystem(NetworkMounter)
- Behaviour: credentials are always entered in the system NetAuth dialog (Guest / Registered User / Apple Account, Name, Password, [ ] Remember this password in my keychain); MacExplorer never sees an SMB password, except one the user saved for a server of the list (SRV-011). "Connect using different credentials" and `network.connectAs` ("Connect As…" / „Verbinden als …“) force the dialog and a new session. A mapping's context menu offers "Forget Password…" which, after confirmation, deletes the saved Keychain item. If macOS refuses a second session for another user, MacExplorer first asks "Disconnect the shares mounted as “Guest”?" / „Die als „Gast“ aktivierten Freigaben trennen?“ and unmounts them.
- Mac implementation: `kNAUIOptionForceUI`, `kNetFSForceNewSessionKey: true`, guest `kNetFSUseGuestKey`; Keychain items are `kSecClassInternetItem` with `kSecAttrProtocol` (SMB, HTTP(S), FTP), `kSecAttrServer`, `kSecAttrAccount`, removed with `SecItemDelete`. Kerberos/AD tickets are used by NetFS automatically.
- Notes: "Forget Password…" has no Command ID yet (open issue 3).

**DEV-047 · "Connect to a Web site…" link** — `P2` · `full` · owner: ExplorerDialogsUI(ConnectToServerSheet)
- Behaviour: the link at the bottom of the Map Network Drive sheet opens the Add a Network Location flow (DEV-049), closing the first sheet.
- Mac implementation: `DialogPresenting.showAddNetworkLocation()`.
- Notes: —

**DEV-048 · Disconnect network drive** — `P1` · `full` · owner: ExplorerCommands(NetworkCommands) + ExplorerSystem(NetworkMounter)
- Behaviour: `network.disconnect` ("Disconnect" / „Trennen“) on a mapped network volume unmounts it **and removes the saved mapping** (Windows semantics); `drive.eject` (⌘E) on a network volume unmounts and keeps the mapping. `network.disconnectNetworkDrive` ("Disconnect Network Drive…") opens a sheet listing Label, Network path and Status of all mappings with check boxes and [Disconnect]. Open files on the volume: "There are open files on “share”. Disconnecting can lose unsaved changes. Disconnect anyway?" / „Auf „share“ sind Dateien geöffnet. Beim Trennen können ungesicherte Änderungen verloren gehen. Trotzdem trennen?“ [Disconnect] (destructive) [Cancel]; force uses `diskutil unmount force`. DEVICES-G10 runs first.
- Mac implementation: `FileManager.unmountVolume(at:options:)` or `DADiskUnmount` (`kDADiskUnmountOptionForce` after confirmation); open descriptors via libproc (DEV-014).
- Notes: the difference between Disconnect and Eject is stated in both items' help tags.

**DEV-049 · Add a network location** — `P2` · `full` · owner: ExplorerDialogsUI(AddNetworkLocationSheet) + ExplorerStores(NetworkLocationStore)
- Behaviour: `network.addNetworkLocation` opens a three-step sheet: (1) "Specify the location of your website" / „Gib den Speicherort der Website an“ with examples `\\server\share`, `http://webserver/share`, `ftp://ftp.example.com`; (2) for FTP only: [x] Log on anonymously, User name; (3) "What do you want to name this location?" / „Wie möchtest du diese Netzwerkadresse benennen?“ and [x] Open this network location when I click Done. It saves a record without mounting; the entry appears in This Mac ▸ Network locations with a globe or server icon. Opening it, now or later, mounts through NetFS (SMB, NFS, WebDAV `http(s)://`, FTP read-only) and navigates; a WebDAV or NFS address mounts the folder it names, not the server root. `network.removeNetworkLocation` deletes the record.
- Mac implementation: FTP via `ftp.fs` (`mount_ftp`, read-only); anonymous FTP with `kNetFSUseGuestKey` / user "anonymous"; record `{id, url, name, anonymous, userName}` in `NetworkLocationStore`.
- Notes: Windows writes a folder shortcut in Network Shortcuts; MacExplorer keeps its own record (no `.inetloc` written).

**DEV-050 · UNC and network path syntax** — `P1` · `full` · owner: ExplorerCore(NetworkPathParser)
- Behaviour: the address bar, Go to Folder (⇧⌘G) and Connect to Server accept and convert: `\\host\share\p` → `smb://host/share` + `p`; `\\host@SSL@port\DavWWWRoot\p` → `https://host:port/p`; `\\host@port\DavWWWRoot\p` → `http://host:port/p`; `\\host\DavWWWRoot\p` → `http://host/p`; `file://host/share` → `smb://host/share`; `cifs://` → `smb://`; native `smb://`, `nfs://`, `afp://` (macOS 26 only), `ftp://`, `http(s)://` (WebDAV). `\\?\` and `\\.\` device paths are rejected: "Windows device paths aren't supported on macOS." / „Windows-Gerätepfade werden unter macOS nicht unterstützt.“. After mounting, navigation continues at mount point + sub-path, and the mapping `smb://host/share` ↔ `/Volumes/share` lets the breadcrumb and Copy as Path show the network form while the volume is mounted (`navigation.addressBar.networkPathStyle`: url (default) or UNC; `edit.copyAsUNCPath` for SMB).
- Mac implementation: pure parser + formatter in Core (`NetworkPathParser`, `NetworkPathFormatter`); the mount-point map comes from `volumeURLForRemountingKey` of mounted volumes. Address-bar integration is NAV-049.
- Notes: `\\wsl.localhost\…` has no target (PANE-010).

**DEV-051 · Protocol support matrix** — `P1` · `partial` · owner: ExplorerSystem(NetworkMounter)
- Behaviour: supported: SMB 2/3 read/write, NFS, WebDAV read/write (http/https), FTP read-only, AFP only on systems that still have the AFP client (macOS 26). Unsupported schemes (for example `sftp://`) give "This kind of server isn't supported on this Mac." / „Diese Art von Server wird auf diesem Mac nicht unterstützt.“; `vnc://`, `rdp://`, `ssh://` are handed to their apps (DEVICES-G5).
- Mac implementation: capability detection at runtime by the presence of `/System/Library/Filesystems/<fs>.fs` and `/sbin/mount_<fs>` (smbfs, nfs, webdav, ftp, afp).
- Notes: partial: FTP read-only, no SFTP in 1.0 (an FSKit module is a later option).

**DEV-052 · Disconnected mapped drives and offline behaviour** — `P1` · `full` · owner: ExplorerSystem(NetworkMounter) + ExplorerModel(ThisMacLocationProvider)
- Behaviour: saved mappings that are not mounted stay visible in This Mac ▸ Network locations and the navigation pane, drawn dimmed with a red `xmark.circle.fill` badge and the status "Disconnected" / „Getrennt“. Opening one mounts with UI allowed (DEV-045 path); failure shows DEV-053. Mounted volumes that stop responding never freeze the UI: all file I/O on network volumes runs off the main actor with timeouts (listing 15 s, attribute reads 5 s), and a stale mount shows "The server “host” isn't responding." / „Der Server „host“ antwortet nicht.“ with [Try Again] [Disconnect].
- Mac implementation: soft mounts (`kNetFSSoftMountKey`); `didUnmountNotification`; stale detection with `statfs` on a background thread with timeout.
- Notes: operations interrupted by network loss follow OPS-048.

**DEV-053 · Network error messages** — `P1` · `full` · owner: ExplorerCore(ExplorerError) + ExplorerSystem(NetworkMounter)
- Behaviour: mapping of NetFS/POSIX errors to Windows-equivalent alerts with the technical code in a disclosure section: `ENOENT`/`EHOSTUNREACH`/`ETIMEDOUT`/`ECONNREFUSED` → "MacExplorer can't reach “\\\\server\\share”. Check the spelling of the name, or check your network connection." / „MacExplorer kann „\\\\server\\share“ nicht erreichen. Überprüfe die Schreibweise oder deine Netzwerkverbindung.“; `EAUTH` (80) / `EACCES` → "Access is denied, or the user name or password is incorrect." / „Zugriff verweigert, oder Benutzername oder Passwort sind falsch.“; user cancel (−128, `ECANCELED`) → no alert; `EINVAL` → "The server address isn't valid." / „Die Serveradresse ist ungültig.“; `ENOTSUP` → DEV-051 message; `EEXIST` → reuse the existing mount silently; guest access blocked by the server → "The server doesn't allow guest access. Connect as a registered user." / „Der Server erlaubt keinen Gastzugriff. Verbinde dich als registrierter Benutzer.“. [Diagnose] runs a reachability probe (`NWConnection` to port 445 of the host, 3 s) and shows the result.
- Mac implementation: `ExplorerError.network(kind:)` built in the single mapping point (§4.6).
- Notes: Wireless Diagnostics is not launched automatically.

**DEV-054 · Deleting on network locations** — `P0` · `full` · owner: ExplorerSystem(VolumeService) + ExplorerOperations(FileOperationEngine)
- Behaviour: on volumes without a usable Trash (most SMB/NFS/WebDAV/FTP shares), Move to Trash never attempts a trash first; it goes straight to the permanent-delete confirmation of OPS-078: "“X” can't be moved to the Trash. Do you want to delete it immediately? You can't undo this action." / „„X“ kann nicht in den Papierkorb gelegt werden. Möchtest du es sofort löschen? Du kannst diese Aktion nicht widerrufen.“ [Delete] (destructive) [Cancel], "Apply to all current items". No undo entry is registered.
- Mac implementation: `VolumeCapabilities.supportsTrash` = local volume and `FileManager.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false)` resolvable or creatable; network volumes default to false. If a trash attempt still fails (`NSFeatureUnsupportedError`, `EPERM`, `ENOTSUP`), OPS-078 handles it. Permanent deletion uses `removefile` (OPS-076).
- Notes: Windows semantics (no Recycle Bin on network drives).

**DEV-055 · Characters Windows doesn't allow on SMB** — `P2` · `full` · owner: ExplorerOperations(FileOperationEngine) + ExplorerCore(NameValidator)
- Behaviour: copying, moving, creating or renaming onto `smbfs` (and msdos/exfat) volumes with names containing `\ / : * ? " < > |` or ending in a space or period follows `files.windowsInvalidCharacters` (ask (default) · replace · keep): Ask shows "“a:b.txt” contains characters that Windows doesn't allow." / „„a:b.txt“ enthält Zeichen, die Windows nicht erlaubt.“ with [Replace with _] [Keep] [Skip] and "Apply to all"; the rename editor shows the same warning inline. Names written to SMB volumes and archives are normalized to NFC.
- Mac implementation: smbfs maps such characters to Unicode private-use characters (Services for Macintosh mapping, ":" → U+F022), which is what "Keep" produces; replacement and NFC normalization happen in `NameGenerator`/`NameValidator` (`precomposedStringWithCanonicalMapping`).
- Notes: `files.windowsNameRulesEverywhere` applies the rules to all volumes (NAV-G005).

**DEV-056 · Share a folder on the network** — `P2` · `partial` · owner: ExplorerSystem(FileSharingService) + ExplorerDialogsUI(PropertiesWindow, Sharing tab)
- Behaviour: Properties ▸ Sharing (and `share.advancedSharing`, "Advanced Sharing…" / „Erweiterte Freigabe …“) shows "[ ] Share this folder on the network" / „[ ] Diesen Ordner im Netzwerk freigeben“, Share name, and "Open Sharing settings…" (`tools.sharingSettings`). Enabling asks for administrator authorization. If File Sharing is off: "File Sharing is turned off on this Mac." / „Die Dateifreigabe ist auf diesem Mac deaktiviert.“ with [Open Sharing Settings…]. `share.giveAccessMenu` ▸ `share.specificPeople` opens the Security tab's principal editor (DEV-158); `share.removeAccess` stops sharing the folder. Shared folders show `sharingStatus` "Shared".
- Mac implementation: state from `sharing -l` (cached); `sharing -a <path> -S <name> -s 001` (SMB) and `sharing -r <name>` via the privileged helper (DEV-204); File Sharing state from `launchctl print system/com.apple.smbd`. Per-user access uses POSIX/ACL (DEV-158).
- Notes: partial: requires File Sharing and admin rights; no caching or user-limit options.

**DEV-057 · Media devices, routers and device webpage** — `P2` · `partial` · owner: ExplorerSystem(NetworkBrowser)
- Behaviour: UPnP/DLNA media servers and renderers appear under Media Devices, routers under Network Infrastructure; `network.openDeviceWebpage` ("Open Device Webpage" / „Gerätewebseite öffnen“) opens the device's presentation URL (SSDP `presentationURL` or `_http._tcp`) in the default browser. Double-clicking a media device opens its webpage when it has one; DLNA content browsing is not offered in 1.0.
- Mac implementation: SSDP descriptions (DEV-041); `NSWorkspace.shared.open(url)` for http/https URLs only.
- Notes: partial: DLNA ContentDirectory browsing is a later option; playback belongs to DEV-149.

**DEV-058 · Offline Files and Sync Center** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: macOS has no client-side cache for SMB shares.
- Mac implementation: none; Windows Offline Files properties are listed as not available (Appendix C §C.1.24).
- Notes: Mac alternative: cloud folders with Always Keep on This Device (DEV-064).

**DEV-059 · HomeGroup** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: removed from Windows 10 1803; nothing to map.
- Mac implementation: none.
- Notes: Mac alternative: File Sharing (DEV-056) and AirDrop (DEV-139).

**DEV-060 · Performance and hygiene on network volumes** — `P0` · `full` · owner: ExplorerFileSystem(DirectoryLister) + ExplorerModel(FolderContents)
- Behaviour: network folders list progressively (first batch ≤ 500 items, then 2,000-item batches, §4.4) with "Loading…" / „Wird geladen …“ in the status bar; only the keys of visible columns are prefetched; thumbnails follow `view.network.thumbnails` (default true), folder previews `view.network.folderPreviews` (false), custom icons `view.network.customIcons` (false), item counts `view.network.countFolderItems` (false), content-derived columns `view.network.readContentsForColumns` (true), preview auto-load limit `view.network.previewAutoLoadLimitMB` (50). MacExplorer never writes `.DS_Store` files. Because FSEvents misses changes made by other clients on SMB, the visible folder is re-listed every 10 s while its window is key and on window activation (diffed, selection preserved).
- Mac implementation: `contentsOfDirectory(at:includingPropertiesForKeys:)`/`getattrlistbulk` with the reduced key set; cost tiers per Appendix C §C.0.3 (VIEWS-G273); poll timer in `FolderContents` for `volumeIsLocal == false`.
- Notes: the poll interval is fixed (no setting).

**DEVICES-G1 · Computer header in the Network view** — `P1` · `full` · owner: ExplorerBrowserUI(NetworkHostHeaderView) + ExplorerSystem(NetworkBrowser)
- Behaviour: every computer location (`Location.networkHost`, in every layout) shows a header strip above the share list: the host icon, its name (headline), the status "Not Connected" / „Nicht verbunden“, "Connected as: Guest" / „Verbunden als: Gast“ or "Connected as: %@" / „Verbunden als: %@“, and trailing buttons in this order: [Share Screen…] (only when offered, DEVICES-G2), [Remote Desktop…] (only when RDP-capable, DEVICES-G3), [Connect As…] (not connected or guest) or [Disconnect] (connected as a registered user). Connect As… opens the system NetAuth dialog, then refreshes the share list; Disconnect unmounts every volume of that host with one aggregated busy error and keeps saved mappings unless the user chose Disconnect (DEV-048). The same status and buttons appear in the details pane when a computer is selected in Network. The header is one accessibility group; each button's label includes the host ("Share screen of “Alex's Mac mini”" / „Bildschirm von „Alexs Mac mini“ teilen“). The strip updates on mount/unmount without a refresh.
- Mac implementation: `NetworkHostHeaderView` (SwiftUI in `NSHostingView`, the slot of the DEV-042 banner). Connection state: mounted volumes with `volumeIsLocal == false` whose `volumeURLForRemountingKey` host matches any known name of the host (Bonjour instance, resolved `.local` target, NetBIOS name, IP addresses; DEVICES-G4), user from the URL's `user` (empty or "guest" = guest; verify the guest form on 26). Connect As… = `NetFSMountURLAsync(smb://host)` with `kNAUIOptionForceUI` + `kNetFSForceNewSessionKey`; afterwards `smbutil view -N //host`. Commands `network.connectAs`, `network.disconnect`.
- Notes: Finder-derived (Windows shows no header; its credentials dialog appears on open, DEV-046).

**DEVICES-G2 · Share Screen…** — `P1` · `full` · owner: ExplorerSystem(RemoteAccessLauncher)
- Behaviour: `network.shareScreen` ("Share Screen…" / „Bildschirm teilen …“) opens a screen-sharing session to the selected computer(s). Available when the host advertises `_rfb._tcp`: shown in the host context menu (Appendix A §5.14), the DEVICES-G1 header, the Network contextual command-bar group (disabled there with the tooltip "This computer doesn't offer screen sharing." / „Dieser Computer bietet keine Bildschirmfreigabe an.“ when not offered), Tools ▸ Network, and the command-bar customization palette. More than 4 hosts at once ask "Open N screen sharing sessions?" / „N Bildschirmfreigaben öffnen?“. A typed `vnc://…` address opens the same way (DEVICES-G5).
- Mac implementation: resolve the Bonjour endpoint with `DNSServiceResolve` (host target + port; default 5900) or a short `NWConnection` to the service; URL `vnc://[user@]host[:port]` (port only when ≠ 5900; IPv6 in brackets; user prefilled from the current SMB session; never a password). `integrations.screenSharingApp` = systemDefault → `NSWorkspace.shared.open(url)`; = screenSharing → open with `com.apple.ScreenSharing` (`/System/Applications/Utilities/Screen Sharing.app`), bypassing third-party `vnc` handlers. SF Symbol `rectangle.inset.filled.and.person.filled` (fallback `display`).
- Notes: authentication and consent happen in Screen Sharing; only the Local Network permission is needed.

**DEVICES-G3 · Remote Desktop…** — `P2` · `partial` · owner: ExplorerSystem(RemoteAccessLauncher)
- Behaviour: `network.remoteDesktop` ("Remote Desktop…" / „Remotedesktopverbindung …“) connects to a Windows host with an installed RDP client. Shown for hosts classified as Windows or with port 3389 open (DEVICES-G4); in the command bar it is present but disabled (tooltip) for hosts that failed the probe. Without a client: "To connect with Remote Desktop, install Windows App." / „Installiere Windows App, um dich per Remotedesktop zu verbinden.“ [Open App Store] [Cancel].
- Mac implementation: client = `com.microsoft.rdc.macos` (Windows App) or any app for `UTType("com.microsoft.uti.rdpfile")` (`urlsForApplications(toOpen:)`). Preferred launch: write `~/Library/Caches/de.macexplorer.MacExplorer/RDP/<host>.rdp` (UTF-8, CRLF) with `full address:s:<host>[:<port>]`, `prompt for credentials on client:i:1` and, when known from the SMB session, `username:s:<DOMAIN\user>`, then open it with the client; these temp files are deleted at launch. Fallback: `rdp://full%20address=s:<host>:3389` (not `ms-rd:`). App Store product page ID 1295203466 (verify). SF Symbol `pc`.
- Notes: partial: needs a third-party client (normally Microsoft's free Windows App); MacExplorer never handles the RDP password.

**DEVICES-G4 · Remote-access capability detection and host merging** — `P2` · `full` · owner: ExplorerSystem(NetworkBrowser)
- Behaviour: every discovered computer carries `RemoteCapabilities { screenSharing, rdp, ssh, deviceWebpage }`; buttons and menu items appear and disappear live as services come and go. Hosts with the same Bonjour instance name + resolved host target, or the same IP addresses, are one item. The details pane of a selected computer shows a row of capability symbols with tooltips (screen sharing, Remote Desktop, SSH).
- Mac implementation: `_rfb._tcp` → screenSharing; `_ssh._tcp`/`_sftp-ssh._tcp` → ssh (used by an optional "Connect with SSH…" that opens `ssh://user@host` in Terminal, P2, no Command ID yet); `_http._tcp` → deviceWebpage. `NWBrowser.browseResultsChangedHandler` (`.added`/`.removed`/`.changed`). RDP probe only for hosts classified as Windows (WS-Discovery `wsdp:Types` with `pub:Computer`, a NetBIOS name, or the SMB server OS string) or typed by the user: `NWConnection(host:port: 3389, using: .tcp)`, `.ready` within 1.5 s = capable, cancelled immediately; lazy (when shown/selected), ≤ 4 in parallel, cached 5 minutes; non-local hosts only on explicit action. Denied Local Network permission leaves the capability unknown and the command enabled.
- Notes: RDP detection is a heuristic.

**DEVICES-G5 · Remote-access addresses in Connect to Server and remote aliases** — `P2` · `full` · owner: ExplorerCore(NetworkPathParser) + ExplorerSystem(RemoteAccessLauncher)
- Behaviour: Connect to Server (⌘K) and the address bar accept `vnc://host[:port]`, `rdp://full%20address=s:host` and `ssh://user@host`; instead of mounting they open the scheme's handler. No handler: "There's no app on this Mac to open “vnc://…”." / „Auf diesem Mac gibt es keine App zum Öffnen von „vnc://…“.“. These entries join Recent Servers with their own icons. Create Alias on a computer with remote capabilities asks in a popover (default first, Windows parity): Alias to the computer's shares (an `.inetloc` to `smb://host`), Screen Sharing alias (`.vncloc`, plist with `URL = vnc://host`; verify the keys), Remote Desktop alias (a persistent `.rdp` file as in DEVICES-G3). Opening any of them in MacExplorer opens the handler app.
- Mac implementation: `NSWorkspace.shared.urlForApplication(toOpen:)`; `.vncloc` is the document type Screen Sharing registers.
- Notes: Finder's Connect to Server also opens `vnc://` in Screen Sharing (verify on 26).

#### 6.8.6 Cloud storage (iCloud Drive and File Provider)

**DEV-061 · Cloud provider nodes** — `P0` · `full` · owner: ExplorerSystem(CloudStatusService) + ExplorerChromeUI(navigation pane)
- Behaviour: the navigation pane shows one root per cloud below Home and Gallery: iCloud Drive and every File Provider domain under `~/Library/CloudStorage`, labelled with the provider's display name derived from the folder name, for example "OneDrive – Personal" with an en dash; roots appear and disappear live as domains are added or removed; `navigation.pane.showCloudProviders` (default true) hides the section. A File Provider domain root can be read-only (`dr-x------`, seen with Google Drive), so New and Paste are disabled at such a root and enabled in its subfolders. `go.iCloudDrive` ⇧⌘I and `go.cloudStorage` ▸ are NAV-076's; the File Provider consent prompt and its usage string are DEV-200's.
- Mac implementation: the domain folders of `~/Library/CloudStorage` plus iCloud Drive, watched for additions and removals.
- Notes: PANE-005 refers here and adds the tree integration (root order PANE-002, lazy expansion PANE-018, status glyphs PANE-016, node context menu PANE-035).

**DEV-062 · Availability status icons and the Status column** — `P0` · `full` · owner: ExplorerSystem(CloudStatusService) + ExplorerDesign(ItemIconView)
- Behaviour: inside cloud folders the `cloudStatus` column (56 pt, centred) is inserted after Name (Appendix B §B.4.2 cloud overlay) and icon views draw a small badge. States (declared order, used for sort/group/filter): pinned (white check on solid green circle, `checkmark.circle.fill`) "Always available on this device"; available (green outline check, `checkmark.circle`) "Available on this device"; cloudOnly (blue cloud outline, `icloud`) "Available when online"; syncing (circular arrows, `arrow.triangle.2.circlepath`, with percent) "Sync pending"; paused (`pause.circle`) "Sync paused"; error (red `xmark.circle.fill`) "Sync error"; conflict (warning badge) "Conflict"; excluded "Excluded from sync"; shared items add a people overlay (`person.2.fill`). Tooltips and accessibility text use the D-13/Appendix C wording in both languages. Status changes appear within 1 s of the file system event.
- Mac implementation: resource keys `ubiquitousItemIsUploadedKey`, `…IsUploadingKey`, `…IsDownloadingKey`, `…DownloadingStatusKey` (`.notDownloaded` → cloudOnly, `.downloaded`/`.current` → available), `…DownloadRequestedKey`, `…UploadingErrorKey`, `…DownloadingErrorKey`, `…HasUnresolvedConflictsKey`, `…IsSharedKey`, `…IsExcludedFromSyncKey`, `…IsSyncPausedKey` (verify the Swift name, Appendix C open issue 23), percent keys; pinned = xattr `com.apple.fileprovider.pinned#PX` on the item or an ancestor up to the domain root. Updates: re-read on FSEvents (materialization and eviction produce events), `NSMetadataQuery` with `NSMetadataQueryUbiquitousDocumentsScope`/`…DataScope` for iCloud progress, `Progress.addSubscriber(forFileURL:)` for File Provider transfers (MAC-G051).
- Notes: provider-specific Finder decorations (custom badges) are not accessible to other apps.

**DEV-063 · Availability status text column** — `P1` · `full` · owner: ExplorerCore(PropertyCatalog)
- Behaviour: `availabilityStatus` (200 pt, text, sortable/groupable/filterable in the enum order) renders the same states as text: "Always available on this device" / „Immer auf diesem Gerät verfügbar“, "Available on this device" / „Auf diesem Gerät verfügbar“, "Available when online" / „Verfügbar, wenn online“, "Sync pending (45 %)" / „Synchronisierung ausstehend (45 %)“, "Sync paused", "Sync error", "Conflict", "Excluded from sync" (German per Appendix C §C.1.16). `navigation.pane.alwaysShowAvailabilityStatus` (default true) shows the status icons in the navigation pane and on items permanently; when off they appear only on hover and for non-available states.
- Mac implementation: same source as DEV-062; offered in the header menu of every cloud folder.
- Notes: the Windows default of "Always show availability status" is unverified (Appendix B open issue 1).

**DEV-064 · Always Keep on This Device** — `P1` · `partial` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: `cloud.keepOnDevice` ("Always Keep on This Device" / „Immer auf diesem Gerät beibehalten“, D-13; toggle with a check mark) in the item's provider submenu (`cloud.providerMenu`, named after the provider), the Cloud Files menu and the cloud root node menu. Turning it on downloads the item (folders: all contents) and keeps it from being evicted; new files in a pinned folder inherit the state. The tooltip mentions Finder's name "Keep Downloaded". Turning it off keeps the local copy but allows eviction.
- Mac implementation: set/remove xattr `com.apple.fileprovider.pinned#PX` = `1` (0x31) with `setxattr`/`removexattr` on the item (folders: only the folder), then `FileManager.startDownloadingUbiquitousItem(at:)`; state = item or any ancestor pinned. Runs as a `PropertyWriter` job (undoable).
- Notes: partial: relies on an undocumented Finder xattr; third-party provider behaviour must be verified per provider (OneDrive, Google Drive, Dropbox).

**DEV-065 · Free Up Space** — `P1` · `full` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: `cloud.freeUpSpace` ("Free Up Space" / „Speicherplatz freigeben“; Finder: "Remove Download") makes the selection online-only; the icon becomes a cloud and `size` stays the logical size. A pinned item is unpinned first. Items that can't be evicted report "“X” can't be made online-only because it hasn't finished uploading." / „„X“ kann nicht nur online verfügbar gemacht werden, da es noch nicht vollständig hochgeladen wurde.“ (also for open files); other items continue.
- Mac implementation: remove the pin xattr, then `FileManager.default.evictUbiquitousItem(at:)` (folders recursively; verify per provider); `NSFileWriteUnknownError` mapped to the message above.
- Notes: `files.iCloud.warnBeforeRemoving` governs deletion warnings, not eviction (MAC-G040).

**DEV-066 · Download on open, Download Now and progress** — `P1` · `full` · owner: ExplorerSystem(CloudStatusService) + ExplorerOperations(FileOperationEngine)
- Behaviour: opening a cloud-only file downloads it transparently and opens it when done; `cloud.downloadNow` ("Download Now" / „Jetzt laden“) downloads without opening. Progress shows as a circular indicator in the Status column and as a status-bar activity item ("Downloading 3 items…" / „3 Objekte werden geladen …“). Copying or moving cloud-only files out of the cloud first downloads them in a job phase "Downloading N items from iCloud Drive…" / „N Objekte werden aus iCloud Drive geladen …“, cancellable, before the copy phase (OPS-058). Legacy `.icloud` stubs download the real file (DEV-074).
- Mac implementation: `NSWorkspace.open` materializes; `startDownloadingUbiquitousItem(at:)`; progress from `ubiquitousItemPercentDownloadedKey` via `NSMetadataQuery` (iCloud) or `Progress.addSubscriber` (File Provider); the copy engine sets `IOPOL_MATERIALIZE_DATALESS_FILES_ON` only on its user-initiated copy thread (DEV-067).
- Notes: —

**DEV-067 · Preventing accidental hydration** — `P0` · `full` · owner: ExplorerCore(IOPolicy) + all service packages
- Behaviour: no background activity downloads a cloud-only file: folder size calculation, content search, hashing, thumbnails, previews, metadata columns, Git status, archive listing and Clean Up never materialize dataless files. Sizes of dataless files show the logical size (`fileSize`), "Size on disk" 0. A cloud-only file in the preview pane shows its thumbnail (when the provider supplies one) plus "Download to preview" / „Zum Anzeigen der Vorschau laden“ and a [Download] button; Quick Look downloads only while `view.quickLook.downloadCloudFiles` = true (default).
- Mac implementation: every background worker thread calls `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)` explicitly (the process may inherit ON); the thread that performs a user-initiated open or copy sets `…_ON`. Dataless = `SF_DATALESS` in `st_flags`; with OFF, access fails (`EDEADLK` for directories; verify the error for files) instead of downloading. Thumbnails only through `QLThumbnailGenerator`. A shared helper `withIOPolicy(_:_:)` is defined in ExplorerCore (pure wrapper around the libc call, permitted helper) and used by every package.
- Notes: correctness requirement, invisible when it works. Opening or expanding a cloud-only folder is a request of the user and loads its list on a lane of its own (`IOScheduler` `.cloudListing`), so that a slow cloud holds up nothing else; opening a cloud-only archive downloads it first.

**DEV-068 · Sync errors and conflicts** — `P1` · `full` · owner: ExplorerSystem(CloudStatusService) + ExplorerDialogsUI(ResolveConflictsSheet)
- Behaviour: items with upload/download errors show the error badge; the tooltip carries the provider's `localizedDescription`. The status bar shows "1 sync issue" / „1 Synchronisierungsproblem“ (plural variants) with a click that selects the affected items. Items with unresolved conflicts offer `cloud.resolveConflicts` ("Resolve Conflicts…" / „Konflikte lösen …“): a sheet lists the current and each conflicting version with modification date and saving computer, with [Keep This Version], [Keep Both] (the other version is saved as a copy named with the duplicate style) and [Keep All]; afterwards the conflicts are marked resolved.
- Mac implementation: `NSFileVersion.currentVersionOfItem(at:)`, `unresolvedConflictVersionsOfItem(at:)`, `localizedNameOfSavingComputer`, `replaceItem(at:options:)`, `isResolved = true`, `removeOtherVersionsOfItem(at:)`, all under `NSFileCoordinator`.
- Notes: third-party providers may resolve conflicts themselves (for example "file-PCNAME.docx" copies).

**DEV-069 · Pause and resume syncing** — `P2` · `partial` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: `cloud.pauseSync` ("Pause Syncing" / „Synchronisierung anhalten“ ⇄ "Resume Syncing" / „Synchronisierung fortsetzen“) is shown only when the item's provider supports sync controls; paused items show the paused badge. Resume asks how to handle changes when the provider reports a conflict: Keep My Changes · Use the Version in the Cloud · Cancel.
- Mac implementation (macOS 26): `FileManager.pauseSyncForUbiquitousItem(at:completionHandler:)`, `resumeSyncForUbiquitousItem(at:with:completionHandler:)` (behaviours preserve local changes, fail on conflict, overwrite with remote), `fetchLatestRemoteVersionOfItem(at:)`, `uploadLocalVersionOfUbiquitousItem(at:withConflictResolutionPolicy:)`, keys `ubiquitousItemSupportedSyncControlsKey`, `ubiquitousItemIsSyncPausedKey`.
- Notes: partial: per item only; Windows' account-wide "Pause syncing (2/8/24 hours)" has no API (link `cloud.openProviderApp`).

**DEV-070 · Shared-item indicators** — `P2` · `full` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: shared cloud items show the people overlay; columns `sharingStatus` ("Shared" / „Geteilt“, "Shared with you" / „Mit dir geteilt“), `sharedBy`, `lastEditedBy`; the details pane status line uses the strings of PANE-074: "Shared by Anna Müller · You can make changes" / „Geteilt von Anna Müller · Du kannst Änderungen vornehmen“ (read-only access: "View only" / „Nur anzeigen“, D-75; own items: "Shared by you" / „Von dir geteilt“).
- Mac implementation: `ubiquitousItemIsSharedKey`, `ubiquitousSharedItemCurrentUserRoleKey`, `ubiquitousSharedItemOwnerNameComponentsKey`, `ubiquitousSharedItemMostRecentEditorNameComponentsKey`, `ubiquitousSharedItemCurrentUserPermissionsKey`; names formatted with `PersonNameComponents.FormatStyle`.
- Notes: the participant list has no public API (Appendix C §C.1.24).

**DEV-071 · Provider-specific actions** — `P2` · `partial` · owner: ExplorerCommands(CloudCommands)
- Behaviour: the provider submenu `cloud.providerMenu` (title = provider name) holds Download Now, Always Keep on This Device, Free Up Space, Pause Syncing, Don't Sync This Item, Resolve Conflicts…, then Share… (`share.share`, which offers iCloud collaboration for iCloud Drive items), `cloud.openProviderApp` ("Open %@"), and "Show in Finder" (`file.showInFinder`) labelled in the tooltip as the way to reach the provider's own actions (View online, Version history, Manage access, Copy link).
- Mac implementation: `NSSharingServicePicker` with the file URL (collaboration options for iCloud items, verify on 26); provider app from the domain's owning bundle (`NSWorkspace.urlForApplication(withBundleIdentifier:)`).
- Notes: partial: File Provider custom actions (`NSExtensionFileProviderActions`) are only presented by Finder; there is no public API to enumerate or invoke them.

**DEV-072 · Cloud storage quota** — `P2` · `partial` · owner: ExplorerCommands(CloudCommands)
- Behaviour: inside a cloud folder the "…" menu and the cloud root context menu offer `cloud.iCloudSettings` ("iCloud Settings…" / „iCloud-Einstellungen …“) for iCloud Drive and `cloud.openProviderApp` for other providers; no used/total figure is shown.
- Mac implementation: `x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings` (verify on 26).
- Notes: partial: no public quota API; volume capacity keys on `~/Library/CloudStorage/X` return the local disk and are not shown as cloud quota.

**DEV-073 · Don't Sync This Item** — `P2` · `full` · owner: ExplorerSystem(CloudStatusService)
- Behaviour: `cloud.excludeFromSync` ("Don't Sync This Item" / „Dieses Objekt nicht synchronisieren“, toggle) in the provider submenu, after the warning "“X” will no longer sync and will be removed from your other devices." / „„X“ wird nicht mehr synchronisiert und von deinen anderen Geräten entfernt.“ [Don't Sync] [Cancel]; excluded items show the excluded state.
- Mac implementation: `ubiquitousItemIsExcludedFromSyncKey` (read/write, macOS 11.3+); iCloud also ignores names ending in `.nosync`, which are shown as excluded.
- Notes: Mac extra (Windows configures this in OneDrive settings).

**DEV-074 · Legacy `.icloud` placeholder files** — `P2` · `full` · owner: ExplorerFileSystem(FileItemFactory)
- Behaviour: hidden stubs `.Name.ext.icloud` are presented as "Name.ext" with the cloudOnly state and the logical size; opening or Download Now downloads the real file; the stub itself is never shown, renamed or copied as such.
- Mac implementation: parse the stub (binary plist with `NSURLNameKey`, `NSURLFileSizeKey`); `startDownloadingUbiquitousItem(at:)` on the real URL.
- Notes: occurs in some app containers and pre-File-Provider data.

**DEV-075 · iCloud Desktop & Documents (Known Folder Backup)** — `P2` · `partial` · owner: ExplorerBrowserUI(InfoBar)
- Behaviour: when Desktop and Documents are synced with iCloud, they get the cloud overlay (Status column, badges) automatically. When they are not synced, no banner is shown by default; the user guide and the Desktop/Documents Properties link to the setting ("Sync Desktop and Documents with iCloud…" / „Schreibtisch und Dokumente mit iCloud synchronisieren …“).
- Mac implementation: detection: `~/Desktop` and `~/Documents` return `isUbiquitousItem == true`; link `x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings` (iCloud ▸ iCloud Drive).
- Notes: partial: enabling it is a system setting; no nagging banner (principle 5).

**DEV-076 · OneDrive Personal Vault** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: OneDrive-specific feature without a macOS counterpart.
- Mac implementation: none.
- Notes: Mac alternative: an encrypted disk image (DEV-039) or a password-protected ZIP (DEV-085).

**DEV-077 · Storage Sense dehydration schedule** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: "Optimize Mac Storage" evicts automatically when space is low; there is no schedule API.
- Mac implementation: none; the user guide mentions it and `tools.storageSettings` opens Storage settings.
- Notes: Mac alternatives: Free Up Space (DEV-065), freeing after the upload (DEV-210), the rule "Keep cloud folders lean" (RULE-013) and System Settings ▸ General ▸ Storage.

#### 6.8.7 Compressed folders and archives

Engine summary (DEV-092): ZIP is handled in-process by MacExplorer's own ZIP implementation (`ZipFormat` in ExplorerCore for headers, central directory, ZIP64, CRC-32 and name decoding; inflate/deflate with the system zlib; ZipCrypto and WinZip AES with CommonCrypto). All other formats use the system `/usr/bin/bsdtar` (libarchive 3.7, zlib/bzip2/xz filters) through `ProcessRunner`. No third-party code is vendored (D-31).

**DEV-078 · Browse a ZIP file as a folder** — `P0` · `full` · owner: ExplorerFileSystem(ArchiveReader) + ExplorerModel(ArchiveLocationProvider)
- Behaviour: with `files.archives.open` = asFolder (default), opening a `.zip` navigates into it (`Location.archive(archiveURL:innerPath:)`); the navigation pane expands it like a folder while `navigation.pane.archivesAsFolders` = true (default). The breadcrumb continues inside the archive (`…/Archive.zip/sub/folder`). Default Details columns: Name 250 · Type 140 · Compressed size 90 · Password protected 80 · Size 90 · Ratio 60 · Date modified 130; header menu adds Method and Path (Appendix C §C.2.2). Thumbnails, Quick Look, the preview pane and the details pane work for entries (extracted on demand to the session temp folder). The item type reads "Compressed (zipped) Folder" / „ZIP-komprimierter Ordner“; the command bar shows `archive.extractAll`. With `files.archives.open` = archiveUtility, opening hands the file to Archive Utility (Finder behaviour).
- Mac implementation: read the End of Central Directory (and ZIP64 locator) once, build an in-memory tree (path, size, compressed size, method, CRC, mtime (DOS time or extended timestamp 0x5455), mode, symlink flag, encryption flag, UTF-8 flag), cache per (path, modification date, size); implied parent folders are synthesized. Entry extraction to `NSTemporaryDirectory()/MacExplorer/archives/<hash>/`; the temp root is removed on quit and at the next launch. Properties `compressedSize`, `compressionRatio`, `passwordProtected`, `compressionMethod`.
- Notes: the archive location is read-only except for ZIP updates (DEV-082).

**DEV-079 · Browse other archive formats (read-only)** — `P1` · `partial` · owner: ExplorerFileSystem(ArchiveReader)
- Behaviour: `.7z`, `.rar` (RAR4/RAR5), `.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`/`.tbz2`, `.tar.xz`/`.txz`, `.cab`, `.xar`/`.pkg`, `.cpio`, `.iso` (as archive when not mounted), `.lha`/`.lzh`, `.ar`, and single-stream `.gz`/`.bz2`/`.xz` (one entry named after the file) browse like ZIP, read-only (badge "Read-only" / „Schreibgeschützt“). Dropping onto or into them is refused with "Items can only be added to ZIP archives." / „Objekte können nur zu ZIP-Archiven hinzugefügt werden.“ in the window's status bar while the drag hovers (`DropPolicy.archiveDropRefusal`). `.tar.zst`/`.tzst` browse only when a `zstd` executable is installed (`/opt/homebrew/bin/zstd`, `/usr/local/bin/zstd`); otherwise "Zstandard archives need the “zstd” tool, which isn't installed on this Mac." / „Zstandard-Archive benötigen das Programm „zstd“, das auf diesem Mac nicht installiert ist.“.
- Mac implementation: `bsdtar -tvf <archive>` parsed into entries (mode, size, mtime, name; compressed size is not available and stays blank), extraction of single entries with `bsdtar -xf <archive> -C <temp> -- <entry>`; zstd via `bsdtar --use-compress-program '<zstd> -d'`.
- Notes: partial because the system libarchive lacks zstd and MacExplorer does not vendor it (D-31; open issue 5).

**DEV-080 · Opening a file inside an archive** — `P1` · `full` · owner: ExplorerFileSystem(ArchiveReader) + ExplorerCommands(FileCommands)
- Behaviour: opening an entry extracts it to the session temp folder, makes it read-only, applies the archive's quarantine (DEV-090) and opens it with its default app (like Windows; edits are not written back). For `.app` bundles and HTML files the whole enclosing folder is extracted first. Opening an app or executable asks "This app might need other files in the archive. Extract all files first?" / „Diese App benötigt eventuell weitere Dateien aus dem Archiv. Zuerst alle Dateien extrahieren?“ [Extract All] [Run Anyway] [Cancel].
- Mac implementation: `chmod a-w` on the extracted copy; `NSWorkspace.open`; temp cleanup as DEV-078.
- Notes: —

**DEV-081 · Copy or drag items out of an archive** — `P0` · `full` · owner: ExplorerModel(FileClipboard) + ExplorerOperations(ExtractJob)
- Behaviour: ⌘C in an archive and ⌘V in a folder, drag and drop into a folder, and `archive.extractToMenu` ▸ (Desktop, Documents, Downloads, recent destinations, Choose Folder…) extract the selection with the normal File Operations progress ("Extracting 12 items from “Archive.zip” to “Desktop”" / „12 Objekte werden aus „Archive.zip“ nach „Schreibtisch“ extrahiert“), the Replace or Skip dialog (OPS-059) and cancel. Dragging to other apps delivers real files when they have been extracted. Cut is disabled inside archives except ZIP (move out = extract + delete from archive, DEV-082).
- Mac implementation: a MacExplorer-private pasteboard type (`de.macexplorer.archive-entries`: archive bookmark + entry paths) plus file promises; paste inside MacExplorer runs an `ExtractJob`; `NSFilePromiseProvider` with `filePromiseProvider(_:writePromiseTo:completionHandler:)` for other apps; receivers that do not accept promises (for example Finder in some cases) get files pre-extracted to temp.
- Notes: Windows parity (P0 cut/copy/paste behaviour, OPS-004).

**DEV-082 · Add, delete, rename and create folders inside a ZIP** — `P1` · `full` · owner: ExplorerOperations(ArchiveWriter)
- Behaviour: inside a writable ZIP: drop or paste adds items ("Updating “Archive.zip”…" / „„Archive.zip“ wird aktualisiert …“), `archive.deleteFromArchive` (and ⌘⌫/⌦ there) deletes with the confirmation "Are you sure you want to permanently delete “X” from the archive?" / „Möchtest du „X“ wirklich endgültig aus dem Archiv löschen?“ (no Trash), `file.rename` renames entries, `file.newFolder` (⇧⌘N) creates a folder entry. Conflicts inside the archive use OPS-059. The operations are undoable only for Add (removes the added entries) and New Folder; deletion is permanent.
- Mac implementation: rewrite into a temp file on the same volume: kept entries are copied **with their compressed data unchanged** (local header + data + descriptor), new entries are deflated (level 6), renamed entries get new headers; the central directory is rewritten; `FileManager.replaceItemAt(_:withItemAt:)` swaps atomically. Encryption of new entries follows the archive's existing method when the user supplies the password.
- Notes: other formats are read-only (DEV-079).

**DEV-083 · Extract All** — `P0` · `full` · owner: ExplorerDialogsUI(ExtractSheet) + ExplorerOperations(ExtractJob)
- Behaviour: `archive.extractAll` ("Extract All…" / „Alle extrahieren …“; context menu, File menu, command bar inside or on an archive) opens a sheet "Extract Compressed Files" / „Komprimierte Dateien extrahieren“: "Files will be extracted to this folder:" / „Dateien werden in diesen Ordner extrahiert:“ with a path control defaulting to `<parent>/<archive name without extension>` (both extensions stripped for `.tar.gz`, `.tar.bz2`, `.tar.xz`, `.tar.zst`), [Choose…] (`NSOpenPanel`, directories, can create), [x] Show extracted files when complete (remembered), [Extract]. The job shows progress against the total uncompressed size, uses OPS-059 for conflicts, and on cancel deletes partially written files. When done, the destination opens in a **new tab** if the check box is on. Errors: "The compressed folder “X” is invalid." / „Der komprimierte Ordner „X“ ist ungültig.“, "The destination file couldn't be created." / „Die Zieldatei konnte nicht erstellt werden.“.
- Mac implementation: ZIP streams entries directly with per-entry conflict resolution; other formats extract with `bsdtar -xf <archive> -C <staging>` into a staging folder `<destination-parent>/.MacExplorer-extract-<uuid>` on the destination volume, then the staged items are moved into place through the copy engine's move-with-conflicts, then the staging folder is removed. The check-box state is stored with `ui.*` state (open issue 6).
- Notes: DEV-085 (passwords), DEV-090 (security) and DEV-093 (errors) apply.

**DEV-084 · Extract Here and Extract to "Name"** — `P2` · `full` · owner: ExplorerOperations(ExtractJob)
- Behaviour: with `files.archives.extraExtractCommands` = true (default false, Windows parity), context menus add `archive.extractHere` and `archive.extractToFolderNamed` ("Extract to “Name”" / „Nach „Name“ extrahieren“) that run DEV-083 without a sheet. Extract Here does not create a wrapper folder when the archive already has exactly one top-level folder (Archive Utility behaviour); otherwise it extracts into the current folder. Extract to “Name” creates the folder with the unique-name rule ("Name (2)").
- Mac implementation: same job; unique names from `NameGenerator`.
- Notes: Windows has only Extract All (7-Zip adds these).

**DEV-085 · Password-protected archives** — `P1` · `full` · owner: ExplorerFileSystem(ArchiveReader) + ExplorerOperations(ArchiveWriter)
- Behaviour: encrypted ZIP entries (ZipCrypto and WinZip AES-128/192/256) show a lock and "Password protected: Yes"; opening or extracting asks "Password needed" / „Kennwort erforderlich“: "The file “X” is password protected. Enter the password below." / „Die Datei „X“ ist kennwortgeschützt. Gib unten das Kennwort ein.“ with [ ] Remember for this session. A wrong password repeats the prompt with "The password is incorrect." / „Das Kennwort ist falsch.“. Quick Look shows an encrypted entry with the password remembered for the session and never asks (the panel prepares every visible item). Creating ZIPs with a password (AES-256 default, ZipCrypto for compatibility) is available in Create Archive (DEV-088). Encrypted 7z and RAR archives, which Windows cannot open either, show "This archive is encrypted with a method MacExplorer can't open." / „Dieses Archiv ist mit einem Verfahren verschlüsselt, das MacExplorer nicht öffnen kann.“.
- Mac implementation: ZipCrypto (own implementation of the PKWARE stream cipher), WinZip AES (AE-1/AE-2: PBKDF2-HMAC-SHA1 via `CCKeyDerivationPBKDF`, AES-CTR via `CCCryptorCreateWithMode(kCCModeCTR)`, HMAC-SHA1 via `CCHmac`, password verifier); passwords live only in memory (the session's `ArchivePasswordStore`, keyed by archive identity, cleared on quit; extract and ZIP update jobs ask through their recovery path, which ExplorerDialogsUI answers with the "Password needed" sheet and `offer(_:for:rememberForSession:)`; opened entries ask through `DialogPresenting.askArchivePassword`; Quick Look, which prepares every visible item, never asks and previews with the password remembered for the session) and are never passed as a process argument (`bsdtar --passphrase` is never used). `bsdtar -x` is never driven interactively (it loops on "Enter passphrase:" without a terminal).
- Notes: exceeds Windows (AES read/write).

**DEV-086 · Compress to ZIP** — `P0` · `full` · owner: ExplorerOperations(ArchiveWriter)
- Behaviour: `archive.compressToZip` ("ZIP File" in Compress To ▸, "Compress to ZIP File" in "…"), `share.sendToCompressedFolder` and `file.newCompressedFolder` create a ZIP in the same folder named after the clicked (focused) item plus ".zip" (several items: still the clicked item's name, Windows behaviour); an existing name gets "Name (2).zip", "Name (3).zip" (duplicate style `files.copyNaming`). Empty folders and hidden files are included; `.DS_Store` is excluded; no `__MACOSX`/AppleDouble unless `files.archives.includeMacMetadata`. The new file is selected in rename mode. An unreadable file stops the job with the error dialog (Try Again / Skip / Cancel, OPS-065). Undo moves the new ZIP to the Trash.
- Mac implementation: deflate level 6 via system zlib (raw deflate, windowBits −15), UTF-8 names with general-purpose bit 11, NFC-normalized, extended timestamps, Unix mode in external attributes, symlinks stored as links while `files.archives.storeSymlinks` = true (default) else followed, ZIP64 when sizes or counts exceed the classic limits.
- Notes: —

**DEV-087 · Compress to 7z and TAR** — `P1` · `full` · owner: ExplorerOperations(ArchiveWriter)
- Behaviour: Compress To ▸ `archive.compressTo7z` ("7z File" / „7z-Datei“, LZMA2) and `archive.compressToTar` ("TAR File" / „TAR-Datei“, uncompressed restricted pax) create the archive next to the items with the same naming, rename-mode and undo rules as DEV-086.
- Mac implementation: `bsdtar -c --format 7zip --options 7zip:compression=lzma2 -f <out> -C <parent> -- <items>` and `bsdtar -c --format paxr -f <out> …`; progress by counting `-v` output lines against the discovered item count.
- Notes: the TAR flavour Windows writes by default is unverified; restricted pax is libarchive's default.

**DEV-088 · Create Archive (Additional Options…)** — `P1` · `partial` · owner: ExplorerDialogsUI(CreateArchiveSheet) + ExplorerOperations(ArchiveWriter)
- Behaviour: `archive.compressWithOptions` opens a sheet with the Windows fields in order: Destination (path + [Choose…], default = source folder, file name editable), Archive format (7zip · tar (GNU) · tar (POSIX pax interchange) · tar (Restricted POSIX pax interchange) · tar (POSIX ustar) · ZIP), Compression method (ZIP: Store, Deflate; 7z: Store, Deflate, BZIP2, LZMA1, LZMA2 (default), PPMd; TAR: None, BZIP2, Gzip, xz, Zstandard), Compression level (0–9; the valid range per method), [x] Retain symbolic links, [x] Retain hard links (TAR only), then a collapsed "More options": Password and confirmation (ZIP only: AES-256 · ZipCrypto), [ ] Include macOS metadata (`files.archives.includeMacMetadata`), [x] Exclude .DS_Store files. [Create]. Methods not valid for the format are disabled; Zstandard is disabled with the tooltip "Zstandard needs the “zstd” tool." unless `zstd` is installed. The last options (never the password) are remembered in `ui.createArchive.lastOptions` (default ZIP, level 6).
- Mac implementation: ZIP by the own writer; others by `bsdtar -c --format 7zip|gnutar|pax|paxr|ustar` with `--options 7zip:compression=copy|deflate|bzip2|lzma1|lzma2|ppmd,7zip:compression-level=N`, filters `-j` (bzip2), `-z` (gzip), `-J` (xz), `--use-compress-program 'zstd -N'`, `-L` when symlinks are not retained, `--mac-metadata` for metadata.
- Notes: partial: Zstandard depends on an optional user-installed tool; 7z passwords are not supported by the system libarchive.

**DEV-089 · Unicode names and legacy code pages** — `P1` · `full` · owner: ExplorerCore(ZipFormat) + ExplorerFileSystem(ArchiveReader)
- Behaviour: ZIP entry names with the UTF-8 flag (bit 11) or valid UTF-8 are shown as is; other names are decoded with a code page chosen from the system language (de/fr/es/it → CP850, en-US → CP437, ja → CP932, zh-Hans → CP936, ru → CP866). When non-UTF-8 names are detected, the archive's status bar shows a "Filename encoding" / „Dateinamencodierung“ pop-up to re-decode (CP437, CP850, CP852, CP866, CP932, CP936, CP949, CP1252, UTF-8). Written names are always UTF-8 with the flag, NFC-normalized.
- Mac implementation: `String(data:encoding:)` with `CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingDOSLatinUS / DOSLatin1 / DOSLatin2 / DOSRussian / DOSJapanese / DOSChineseSimplif / DOSKorean / WindowsLatin1)`; bsdtar formats with `--options hdrcharset=<CP>`; the chosen encoding is kept per archive for the session.
- Notes: libarchive stored NFD names in 7z in local tests, so names are normalized explicitly before writing.

**DEV-090 · Archive security** — `P0` · `full` · owner: ExplorerCore(ArchivePathSanitizer) + ExplorerOperations(ExtractJob)
- Behaviour: extraction never writes outside the destination: entries with `..` components, absolute paths or paths that resolve through a symlink outside the destination are skipped and reported ("“../../x” was skipped because it points outside the destination folder." / „„../../x“ wurde übersprungen, da es auf einen Ort außerhalb des Zielordners verweist.“). Zip-bomb protection: before extracting, the declared uncompressed total is compared with free space (`volumeAvailableCapacityForImportantUsage`); a ratio above 1:1000 or a total above 10× the free space asks "“X” would expand to 2.40 TB. Extract anyway?" / „„X“ würde auf 2,40 TB anwachsen. Trotzdem extrahieren?“; during extraction, writing beyond the declared size of an entry aborts that entry. Quarantine: when the archive has `com.apple.quarantine`, every extracted item gets the same xattr so Gatekeeper checks apps (`com.apple.provenance` is system-managed).
- Mac implementation: pure path checks in `ArchivePathSanitizer` (normalize, reject `..`, absolute, NUL, drive-letter prefixes), plus `realpath` of the parent before creating each item; bsdtar keeps its default secure flags (never `-P`); quarantine copied with `getxattr`/`setxattr` after each item.
- Notes: non-negotiable defaults (no setting).

**DEV-091 · macOS metadata in archives** — `P1` · `full` · owner: ExplorerOperations(ArchiveWriter) + ExplorerModel(ArchiveLocationProvider)
- Behaviour: MacExplorer writes clean archives by default (no `__MACOSX/`, no `._*`, no `.DS_Store`); with `files.archives.includeMacMetadata` = true, extended attributes, tags and resource forks are stored (AppleDouble entries in `__MACOSX/` for ZIP, `--mac-metadata` for tar). When browsing, `__MACOSX` folders and `._*` entries are hidden while `files.archives.hideMacMetadata` = true (default). When extracting, `__MACOSX/._name` entries are merged back into the extracted items' metadata and no `__MACOSX` folder is created.
- Mac implementation: AppleDouble packing/unpacking with `copyfile(COPYFILE_PACK)` / `copyfile(COPYFILE_UNPACK | COPYFILE_METADATA)`; Finder's Compress (`ditto -c -k --sequesterRsrc --keepParent`) is the compatibility oracle in tests.
- Notes: —

**DEV-092 · Archive engine** — `P0` · `full` · owner: ExplorerCore(ZipFormat, ArchiveReading protocol) + ExplorerFileSystem(ArchiveReader) + ExplorerOperations(ArchiveWriter)
- Behaviour: invisible; all archive work runs off the main actor, is cancellable within 250 ms, reports progress at most 10 times per second, and passes no secrets as process arguments.
- Mac implementation: (1) `ZipFormat` (Core, pure): EOCD/ZIP64 parsing, local and central headers, extra fields (0x0001 ZIP64, 0x5455 timestamps, 0x9901 AES; Unix owner IDs (0x7875) are neither written nor restored, like Windows), CRC-32 table, name decoding. (2) `ArchiveReader` (ExplorerFileSystem): ZIP listing and entry streams (zlib inflate, ZipCrypto/AES decryption), raw compressed-entry streams for rewriting; other formats via `bsdtar -tvf` / `-xf` through the injected `ProcessRunning`. It implements `ArchiveReading` (Core protocol), which ExplorerOperations' extract and update jobs use, so the service packages do not import each other. (3) `ArchiveWriter` (ExplorerOperations): ZIP create/update (zlib deflate, CommonCrypto), 7z/tar via bsdtar. `/usr/bin/bsdtar`, `ditto` and `/usr/bin/zip` are test oracles as well.
- Notes: the research recommended vendoring libarchive and zstd; D-31 excludes that. Linking the SDK's `libarchive.tbd` with an own module map is an alternative for in-process 7z/tar progress (open issue 5).

**DEV-093 · Archive progress, cancellation and errors** — `P0` · `full` · owner: ExplorerOperations(ExtractJob, ArchiveWriter)
- Behaviour: compress, extract and update run in the File Operations window like copies (compact and More details views, pause/resume, cancel with ⎋, speed graph). Error mapping: truncated/corrupt → "The compressed folder “X” is invalid or damaged." / „Der komprimierte Ordner „X“ ist ungültig oder beschädigt.“; unsupported method → "“X” uses a compression method that isn't supported." / „„X“ verwendet eine nicht unterstützte Komprimierungsmethode.“; wrong password → DEV-085; `ENOSPC` → "There isn't enough space on “Volume”." / „Auf „Volume“ ist nicht genügend Speicherplatz.“; `EACCES` → access denied with DEV-161 recovery. Every error names the archive and the entry.
- Mac implementation: ZIP errors from `ZipFormat` validation (signatures, CRC mismatch, truncated data); bsdtar errors from exit status and stderr lines (`bsdtar: …`), mapped in `ExplorerError.archiveError`.
- Notes: —

#### 6.8.8 Trash (Windows Recycle Bin)

**DEV-094 · Trash as a special folder** — `P0` · `full` · owner: ExplorerFileSystem(TrashInventory) + ExplorerModel(TrashLocationProvider)
- Behaviour: `Location.trash` ("Trash" / „Papierkorb“; `go.trash` ⇧⌘B, navigation pane node while `navigation.pane.showTrash` = true (default; ≠ Win), Home/This Mac icon) merges the user's trash folders of every mounted local volume into one Details view (DEV-098). Command bar group: `trash.empty` · `trash.restoreAll` (no selection) or `trash.restore` titled "Restore Selected Items" (selection) (Appendix A §6.2); background menu §5.15; item menu §5.16; `trash.settings` in the Properties position. Double-click on an item follows `files.trash.doubleClick` (default: Properties). New, Paste and Rename are disabled inside the Trash; dropping items onto the Trash node or into the view moves them to the Trash.
- Mac implementation: `~/.Trash` plus `/Volumes/<X>/.Trashes/<uid>/` for each mounted local volume, located with `FileManager.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volumeURL, create: false)` (error 3328/`ENOENT` = no trash yet = empty; never `create: true` from a scan); the APFS `.Trashes` root is not listable, so `<uid>` is opened directly. Watched with FSEvents; injectable trash roots for tests. Listing needs Full Disk Access (DEV-106).
- Notes: depends on PANE-012.

**DEV-095 · Moving to the Trash: targets and ledger** — `P0` · `full` · owner: ExplorerOperations(TrashLedger, FileOperationEngine)
- Behaviour: the command flow (`file.moveToTrash`, ⌘⌫ and ⌦; no confirmation unless `files.confirmTrash`; selection moves to the next item; undo) is OPS-075. This entry fixes the Trash side: each item goes to the trash of its own volume; for every trashed item MacExplorer records where it came from so Restore works even when Finder's put-back data is missing; the status bar confirms "3 items moved to the Trash" / „3 Objekte in den Papierkorb gelegt“; the Finder trash sound plays when `general.sounds.trash` = true and the system "Play user interface sound effects" is on. Locked items: OPS-081. Volumes without a trash: DEV-054 / OPS-078; removable drives: DEVICES-G6.
- Mac implementation: `FileManager.trashItem(at:resultingItemURL:)` per top-level item on the operation queue; ledger record `{trashedPath (volume-relative), trashVolumeUUID, originalPath (volume-relative), originalVolumeUUID, originalName, dateDeleted, size, isDirectory, fileResourceIdentifier}` appended to `trash-ledger.json` (atomic, debounced); records are pruned when their items leave the trash (emptied, restored, deleted elsewhere) and kept while the volume is disconnected (DEVICES-G8). Sound `com.apple.sound.uiaudio.enabled`.
- Notes: MacExplorer keeps its own records because Finder's `.DS_Store` put-back entries can be lost when many items are trashed quickly (race on the trash `.DS_Store`).

**DEV-096 · Delete confirmation setting** → specified in File operations: OPS-077

**DEV-097 · Permanent delete** → specified in File operations: OPS-076

**DEV-098 · Trash columns: Original Location and Date Deleted** — `P0` · `full` · owner: ExplorerFileSystem(TrashInventory, DSStoreReader)
- Behaviour: Details columns Name 250 · Original Location 250 · Date Deleted 130 · Size 90 · Item type 140 · Date modified 130, default sort Name ascending (verify on 25H2), sortable and groupable by Original Location and Date Deleted. Original Location is shown `~`-abbreviated with the full path in the tooltip; unknown origins show "Unknown" / „Unbekannt“.
- Mac implementation: `originalLocation` = ledger → Finder `.DS_Store` of that trash (`ptbL` = parent path relative to the volume root, `ptbN` = original name; buddy-allocator B-tree parsed by `DSStoreReader`) → Unknown; `dateDeleted` = ledger → `addedToDirectoryDateKey` of the item inside the trash folder (nil on FAT/exFAT, then ledger or Unknown).
- Notes: Appendix C §C.1.19, §C.2.2.

**DEV-099 · Restore and Restore All Items** — `P0` · `full` · owner: ExplorerOperations(RestoreJob)
- Behaviour: `trash.restore` moves the selected items back to their original location, recreating missing parent folders; `trash.restoreAll` restores everything (confirmation "Restore all 42 items?" / „Alle 42 Objekte wiederherstellen?“ when more than 10); `trash.restoreTo` ("Restore To…") asks for a folder; Cut in the Trash + Paste elsewhere and dragging out restore to that folder. Conflicts use OPS-059. If the original volume isn't mounted: "The original location of “X” is on “Disk”, which isn't connected." / „Der ursprüngliche Ort von „X“ befindet sich auf „Disk“, das nicht verbunden ist.“ with [Restore To…] [Cancel]. Items with an unknown origin offer Restore To… only. Restore is undoable (moves back to the Trash).
- Mac implementation: `FileManager.moveItem` from the trash URL, `createDirectory(withIntermediateDirectories:)` for missing parents; ledger or `ptbL`/`ptbN` for the origin; Finder's "put back" through Apple Events only when neither source exists and Automation is granted (DEV-202). The record is removed on success. Finder preset: ⌘⌫ in the Trash = Restore (Appendix A).
- Notes: DEVICES-G8 covers volumes that disappear during a restore.

**DEV-100 · Empty Trash** — `P0` · `full` · owner: ExplorerOperations(EmptyTrashJob)
- Behaviour: `trash.empty` ("Empty Trash…" / „Papierkorb entleeren …“, ⇧⌘⌫; command bar, Trash node, app menu) always confirms (D-10): "Are you sure you want to permanently delete these 42 items?" / „Möchtest du diese 42 Objekte wirklich endgültig löschen?“ (one item: "…this item?"), informative "You can't undo this action." / „Du kannst diese Aktion nicht widerrufen.“, [Empty Trash] (destructive) [Cancel] (default). It empties the user's trash on every connected volume (DEVICES-G8 adds the disconnected-drives note). Locked items: one prompt "Some items are locked. Delete them anyway?" / „Einige Objekte sind geschützt. Trotzdem löschen?“; items owned by another user or root use the helper after authorization (DEV-161/DEV-204). Large trashes show progress in the File Operations window. "Empty Trash on This Volume" is offered in the Trash view's per-volume group header menu and in DEVICES-G7.
- Mac implementation: `removefile` with `REMOVEFILE_RECURSIVE` per top-level item and status callback; `chflags` to clear `uchg` after the prompt; the empty-trash sound follows `general.sounds.trash`; the ledger is pruned.
- Notes: Finder's ⌥⇧⌘⌫ (no confirmation) is not offered (D-10, Appendix A open issue 5).

**DEV-101 · Trash settings (Recycle Bin Properties)** — `P2` · `partial` · owner: ExplorerDialogsUI(SettingsWindow, Files › Delete and Trash) + ExplorerOperations(TrashPolicy)
- Behaviour: `trash.settings` ("Trash Settings…") opens Settings ▸ Files ▸ Delete and Trash (no separate sheet, Appendix B §B.1.2). It lists each connected volume with its space available and the effective policy: "Move items to the Trash" or "Don't move items to the Trash. Remove items immediately when deleted." (`files.trash.removeImmediately[volumeUUID]`; removable drives show "(default for removable drives)" from `files.trash.removableDrives`), plus "Display delete confirmation dialog" (`files.confirmTrash`), "Limit the Trash size to:" (`files.trash.maxSizeGB`, default no limit) and the read-only 30-day row (DEV-102). With remove-immediately, Delete behaves like permanent delete with its confirmation (OPS-076). When a size limit is set and exceeded, the oldest items (by Date Deleted) are removed after a notification "The Trash is larger than 20 GB. The oldest items will be deleted." / „Der Papierkorb ist größer als 20 GB. Die ältesten Objekte werden gelöscht.“ with [Delete Oldest Items] [Not Now].
- Mac implementation: `TrashPolicy.effectiveMode(for: volumeUUID)` (pure, in Core) combines the per-volume override, the removable-drive class (DEVICES-G6) and the volume's trash capability.
- Notes: partial: macOS itself has no Trash size limit; the cap is enforced by MacExplorer only.

**DEV-102 · Automatic removal after 30 days** — `P2` · `full` · owner: ExplorerDialogsUI(SettingsWindow)
- Behaviour: Files ▸ Delete and Trash shows the read-only row "Remove items from the Trash after 30 days: On (set in Finder)" / „Objekte nach 30 Tagen aus dem Papierkorb entfernen: Ein (im Finder festgelegt)“ with [Open Finder Settings]; MacExplorer does not purge items itself.
- Mac implementation: `com.apple.finder` `FXRemoveOldTrashItems` read with `CFPreferencesCopyAppValue`; [Open Finder Settings] activates Finder and opens its settings window.
- Notes: delegated to the system (Windows: Storage Sense).

**DEV-103 · Empty and full Trash icon** — `P2` · `full` · owner: ExplorerChromeUI(NavigationPaneViewController)
- Behaviour: the Trash node, Home/This Mac icons and the tab icon show the empty or full trash and update within 1 s of a change; with items on disconnected drives only, the icon shows empty. The node tooltip lists counts per volume ("3 items on KINGSTON" / „3 Objekte auf KINGSTON“).
- Mac implementation: `NSImage(named: NSImage.trashEmptyName / trashFullName)` (SF Symbols `trash` / `trash.fill` in menus); FSEvents on the trash folders (needs FDA; without FDA the icon falls back to empty).
- Notes: —

**DEV-104 · Undo delete** → specified in File operations: OPS-109

**DEV-105 · "Too big to recycle" and trash-unavailable cases** → specified in File operations: OPS-078

**DEV-106 · Full Disk Access dependency of the Trash** — `P0` · `full` · owner: ExplorerModel(TrashLocationProvider) + ExplorerBrowserUI(TrashView)
- Behaviour: moving items into the Trash works without Full Disk Access; listing, restoring and emptying need it. Without FDA the Trash view shows an onboarding card "MacExplorer needs Full Disk Access to show the Trash." / „MacExplorer benötigt vollen Festplattenzugriff, um den Papierkorb anzuzeigen.“ with [Open Privacy Settings] and [Empty Trash with Finder]; the card disappears as soon as access is granted (re-checked on app activation). Undo of a trash move still works (it only needs the resulting URL).
- Mac implementation: FDA probe DEV-199; "Empty Trash with Finder" sends Finder the `empty trash` Apple Event (Automation permission, DEV-202).
- Notes: —

#### 6.8.9 Eject, removable drives and the Trash

**DEVICES-G6 · Delete policy on removable drives** — `P1` · `full` · owner: ExplorerOperations(TrashPolicy) + ExplorerSystem(VolumeService)
- Behaviour: `files.trash.removableDrives` (moveToTrash (default, ≠ Win) · deleteImmediately "(like Windows)") decides what Delete does on removable drives. In deleteImmediately mode every Delete shows the permanent-delete confirmation (OPS-076) regardless of `files.confirmTrash` and registers no undo. The per-volume override `files.trash.removeImmediately` wins over the class default. The first delete on a removable drive in move mode shows a one-time status-bar tip "Items deleted from “KINGSTON” stay on the drive until you empty the Trash." / „Objekte, die du von „KINGSTON“ löschst, bleiben auf dem Laufwerk, bis du den Papierkorb entleerst.“ with [Settings…]; dismissal is stored in `ui.dismissedTips`.
- Mac implementation: removable = DA `kDADiskDescriptionMediaRemovableKey == true` (or `volumeIsRemovableKey`), `volumeIsLocal == true`, and not a disk image (DA protocol "Virtual Interface" + model "Disk Image"); SD cards in built-in readers ("Secure Digital") count as removable; external SSDs/HDDs ("Removable Media: Fixed") keep the Trash. Overrides keyed by `volumeUUIDString` (stable across remounts for FAT/exFAT). Finder puts `.Trashes/<uid>` on every writable local volume; trashed items keep using space until emptied.
- Notes: Windows has no Recycle Bin on removable drives; the macOS default is kept because it is undoable (decision point resolved by Appendix B).

**DEVICES-G7 · Eject when the drive's Trash has items** — `P1` · `full` · owner: ExplorerCommands(DriveCommands) + ExplorerSystem(VolumeService)
- Behaviour: ejects started inside MacExplorer (⌘E, ⏏, context menu, dragging the volume onto the Trash, Eject All, Disconnect) of removable and external physical volumes check the user's trash on that volume. With items and `files.trash.ejectWithItems` = ask (default), a sheet with the drive icon says "The Trash contains 3 items from “KINGSTON”." / „Der Papierkorb enthält 3 Objekte von „KINGSTON“.“ and "They still use 1.20 GB on the drive. If you eject now, they stay on the drive and appear in the Trash again the next time you connect it." / „Sie belegen weiterhin 1,20 GB auf dem Laufwerk. Wenn du jetzt auswirfst, bleiben sie auf dem Laufwerk und erscheinen beim nächsten Anschließen wieder im Papierkorb.“ with [Eject] (default, ↩) · [Empty and Eject] / [Leeren und auswerfen] (destructive, no key equivalent) · [Cancel] (⎋) and [ ] "Don't ask again" / „Nicht mehr fragen“ (sets `keep`, never `empty`). `keep` ejects silently; `empty` (selectable only in Settings) empties, then ejects. Eject All shows one aggregated alert: "The Trash contains items from 2 drives: “KINGSTON” (3 items, 1.20 GB), “SD CARD” (1 item, 20.0 MB)." with [Eject All] [Empty and Eject All] [Cancel]. Empty and Eject: (1) empty `.Trashes/<uid>` with the DEV-100 engine, (2) drop the ledger records and mark DEVICES-G9 undo entries "no longer in the Trash", (3) eject; if emptying fails partly, nothing is ejected and the errors show with [Eject Anyway] [Cancel].
- Mac implementation: count top-level entries of `/Volumes/X/.Trashes/<getuid()>` excluding `.DS_Store` and `._*`; size = sum of `totalFileAllocatedSize` within a 1 s budget (omitted from the message when exceeded); a missing trash (error 3328) = empty; any counting failure skips the check — the check never blocks an eject. Disk images and network volumes are excluded. Ejects started elsewhere (Finder, `diskutil`, pulling the cable) are not intercepted: MacExplorer never registers `DARegisterDiskUnmountApprovalCallback`/`DARegisterDiskEjectApprovalCallback`.
- Notes: Mac extra (Windows has no bin on removable drives).

**DEVICES-G8 · Trash view when a volume leaves or returns** — `P1` · `full` · owner: ExplorerModel(TrashLocationProvider) + ExplorerFileSystem(TrashInventory)
- Behaviour: when a volume unmounts, its trash items disappear from the Trash view at once, leave the selection, and the status-bar count, details-pane total, empty/full icon and Restore/Empty enablement update. A running Restore or Empty with items there reports "The drive “KINGSTON” was disconnected. 4 items weren't restored." / „Das Laufwerk „KINGSTON“ wurde getrennt. 4 Objekte wurden nicht wiederhergestellt.“ with [Show Details]. With `files.trash.showDisconnectedDriveNote` = true (default) a footer says "3 items on “KINGSTON” aren't shown because the drive isn't connected." / „3 Objekte auf „KINGSTON“ werden nicht angezeigt, da das Laufwerk nicht verbunden ist.“ with [Show], which opens a dimmed read-only list (name, original location, date deleted) from the ledger; Restore there is disabled with the tooltip "Connect “KINGSTON” to restore these items." Empty Trash counts connected items only and adds "Items on drives that aren't connected aren't affected." / „Objekte auf nicht verbundenen Laufwerken sind nicht betroffen.“. When the volume returns, its items reappear and are reconciled; an unreadable trash shows an inline row "The Trash items on “X” can't be read." / „Die Papierkorbobjekte auf „X“ können nicht gelesen werden.“ with [Properties]; MacExplorer never empties a trash automatically.
- Mac implementation: on `willUnmountNotification` cancel enumerations, size calculations, thumbnail and Quick Look requests under `/Volumes/X/.Trashes/<uid>`; on `didUnmountNotification` or `DARegisterDiskDisappearedCallback` remove the rows; ledger records stay (volume-relative paths + `trashVolumeUUID`, since the mount point may change to "/Volumes/KINGSTON 1"). On `didMountNotification` match `volumeUUIDString`, re-scan `<uid>`, re-attach records, drop records whose items are gone, fall back to `ptbL`/`ptbN` or Unknown for items without a record.
- Notes: Windows behaves the same for connected drives; the footer is a Mac extra.

**DEVICES-G9 · Undo entries that depend on a disconnected volume** — `P1` · `full` · owner: ExplorerModel(UndoCoordinator)
- Behaviour: a volume leaving never produces a message by itself. Edit ▸ Undo keeps its title (for example "Undo Move to Trash") and stays enabled; invoking it for an entry whose items are on a disconnected volume shows a sheet: "Can't undo “Move to Trash”." / „„In den Papierkorb legen“ kann nicht widerrufen werden.“ and "The items are on “KINGSTON”, which isn't connected. Connect the drive and try again, or skip this step to undo earlier actions." / „Die Objekte befinden sich auf „KINGSTON“, das nicht verbunden ist. Schließe das Laufwerk an und versuche es erneut, oder überspringe diesen Schritt, um frühere Aktionen zu widerrufen.“ with [OK] (default; the entry stays) and [Skip This Step] / [Diesen Schritt überspringen] (the entry is discarded, the next ⌘Z undoes the previous action, no redo entry is created). Mixed entries: "Some items are on “KINGSTON”, which isn't connected." [Undo Remaining] [Cancel]. Redo follows the same rules; the context-menu Undo item behaves identically.
- Mac implementation: each `UndoRecord` stores the set of volume UUIDs it touches (trash location for trash moves; destination for copy/new/rename/duplicate/alias/extract/compress; source and destination for moves); `didUnmount` marks records `.volumeUnavailable(name)`, `didMount` clears the mark; items are validated by volume-relative path + size + modification date, and by file ID only where `volumeSupportsPersistentIDsKey` is true (false on msdos). The window controller validates the top record in `validateMenuItem(_:)` and before `UndoManager.undo()`; Skip calls `undo()` in discard mode so the group registers nothing.
- Notes: extends OPS-106, OPS-110.

**DEVICES-G10 · Eject while MacExplorer uses the volume** — `P1` · `full` · owner: ExplorerCommands(DriveCommands) + ExplorerOperations(FileOperationEngine)
- Behaviour: before any eject or disconnect, MacExplorer checks its own operation queue: "“KINGSTON” is being used by MacExplorer (Copying 12 items to “KINGSTON”)." / „„KINGSTON“ wird von MacExplorer verwendet (12 Objekte werden nach „KINGSTON“ kopiert).“ [Stop and Eject] [Cancel]; Stop cancels the job (partial files removed), waits until its descriptors are closed, then ejects. Other in-app users are released without asking: tabs and history move to This Mac, the preview pane and Quick Look close, thumbnail work and searches scoped to the volume are cancelled, archive folders from the volume close, Git status processes there are terminated. External blockers are named as in DEV-014. Surprise removal during a job on a removable/external volume puts the job into "Waiting for “KINGSTON”…" / „Warten auf „KINGSTON“ …“ (⏏ symbol); it resumes when a volume with the same UUID returns (the current file restarts from zero); [Cancel] and [Skip Remaining] are available, and after 5 minutes [Stop]. A pending Cut from the volume stays on the pasteboard; Paste checks reachability and, when none is reachable, says "The items you cut are on “KINGSTON”, which isn't connected." / „Die ausgeschnittenen Objekte befinden sich auf „KINGSTON“, das nicht verbunden ist.“; after reconnecting Paste works again and the cut dimming resumes.
- Mac implementation: `FileOperationEngine.jobs(touching: volumeUUID)`; `VolumeMonitor` release protocol (6.8.20); `checkResourceIsReachable()` per URL at paste time; waiting state mirrors OPS-048.
- Notes: extends DEV-014, NAV-153, OPS-001, OPS-003.

**DEVICES-G11 · Trash items from other users, other Macs and Windows** — `P2` · `partial` · owner: ExplorerFileSystem(TrashInventory)
- Behaviour: with `files.trash.showOtherComputersItems` = true (default false), the Trash view adds a collapsible last group "Items deleted on other computers" / „Auf anderen Computern gelöschte Objekte“ for external FAT/exFAT/APFS/HFS+ drives: other uid folders ("Deleted on another Mac (user 501)" / „Auf einem anderen Mac gelöscht (Benutzer 501)“, origin from `ptbL`/`ptbN`) and Windows `$RECYCLE.BIN\S-1-5-…` folders ("Deleted on Windows" / „Unter Windows gelöscht“, origin path shown as written, e.g. `E:\Photos\x.jpg`). Actions: Empty (permanent, confirmed), Restore (to the origin relative to the volume root with the drive letter dropped; first time asks for confirmation because the items belong to another user; removes both `$R` and `$I` files), drag out/copy. NTFS drives: view and copy only. These items are not counted by DEVICES-G7; drive Properties show "Trash: 1.20 GB (800 MB from other computers)" / „Papierkorb: 1,20 GB (800 MB von anderen Computern)“.
- Mac implementation: `$I` parser (Core, pure): version 2 = int64 version, int64 size, int64 FILETIME (100-ns ticks since 1601-01-01 UTC), int32 path length (UTF-16 units incl. NUL), UTF-16LE path; version 1 = fixed 260-character path (verify against samples).
- Notes: partial (no writes on NTFS; `$I` layout needs verification).

**DEVICES-G12 · Eject for Windows** — `P2` · `full` · owner: ExplorerOperations(CleanVolumeJob)
- Behaviour: `drive.ejectForWindows` ("Eject for Windows" / „Für Windows auswerfen“, the ⌥ alternate of Eject in context menus; also automatic before every eject of a FAT/exFAT drive when `files.ejectRemovesMacHelperFiles` = true, default false) is available only for `msdos` and `exfat` volumes. It confirms "Finder tags and other Mac-only information on files on “KINGSTON” will be removed." / „Finder-Tags und andere nur für den Mac bestimmte Informationen zu Dateien auf „KINGSTON“ werden entfernt.“ [Clean and Eject] [Cancel], then (1) runs Empty and Eject's emptying step for the user's trash, (2) deletes `.Trashes` if every uid folder is empty, (3) deletes `.fseventsd`, `.Spotlight-V100`, `.TemporaryItems` and all `.DS_Store` files, (4) removes `._*` files, then ejects. Result notification: "“KINGSTON” was cleaned and can be removed safely." / „„KINGSTON“ wurde bereinigt und kann sicher entfernt werden.“. An optional check box "Don't index this drive" writes `.metadata_never_index` (verify on 26/27).
- Mac implementation: runs as the user, limited to the volume, never follows symlinks; `._*` removal with `dot_clean -m <mount>` (on FAT/exFAT there are no native xattrs to merge into, so the information is lost, as the warning says).
- Notes: Mac extra.

#### 6.8.10 Libraries

**DEV-107 · Libraries root and default libraries** — `P2` · `full` · owner: ExplorerStores(LibraryStore) + ExplorerModel(LibraryLocationProvider)
- Behaviour: `Location.libraries` (`go.libraries`; navigation pane section hidden by default, `navigation.pane.showLibraries` = false, Windows parity) lists the libraries in Large icons (Details: Name 250 · Type 140). Default libraries (Windows names, D-12): Documents / Dokumente → `~/Documents`, Music / Musik → `~/Music`, Pictures / Bilder → `~/Pictures`, Videos / Videos → `~/Movies`, Camera Roll / Eigene Aufnahmen → `~/Pictures/Camera Roll`, Saved Pictures / Gespeicherte Bilder → `~/Pictures/Saved Pictures`; each is created only if its folder exists (folders are never created automatically). `tools.restoreDefaultLibraries` recreates missing default libraries (asks for confirmation, D-10).
- Mac implementation: `LibraryStore` (`libraries.json`, versioned, atomic writes): `{id, name, icon, locations: [bookmarkData], defaultSaveLocation, optimizeFor (general|documents|pictures|music|videos), showInNavigationPane}`; plain (non-security-scoped) bookmarks from `URL.bookmarkData()` track moved folders. SF Symbol `books.vertical`.
- Notes: depends on PANE-011; no public save location (single-user Mac).

**DEV-108 · Library Properties** — `P2` · `full` · owner: ExplorerDialogsUI(LibraryPropertiesSheet)
- Behaviour: `tools.manageLibrary` and `file.properties` (⌘I) on a library open a sheet: Library locations table (Name, Path, Save location check mark) with +/− buttons, [Set Save Location], "Optimize this library for:" General items · Documents · Music · Pictures · Videos (selects the folder-type template of the merged view, Appendix B §B.4.2), "Size of files in library" (computed off the main actor, dataless files not materialized, DEV-067), [x] Shown in navigation pane, [Restore Defaults] (confirmation, D-10). Related commands: `tools.setSaveLocation` ▸, `tools.optimizeLibraryFor` ▸, `tools.libraryShowInNavigationPane`, `tools.changeLibraryIcon`, `tools.restoreLibrarySettings`.
- Mac implementation: edits `LibraryStore`; size via `FolderSizeCalculator`.
- Notes: Mac +/− buttons replace Windows' [Add…] [Remove].

**DEV-109 · Include in Library** — `P2` · `full` · owner: ExplorerCommands(LibraryCommands)
- Behaviour: `file.includeInLibrary` ▸ lists the libraries plus "New Library…" (`tools.newLibrary`) for a selected folder; choosing one adds the folder as a location (a folder already included is shown checked and disabled). Visible only while libraries are enabled (`navigation.pane.showLibraries`).
- Mac implementation: appends a bookmark to the library in `LibraryStore`.
- Notes: —

**DEV-110 · Merged library view and Arrange By** — `P2` · `full` · owner: ExplorerModel(LibraryLocationProvider)
- Behaviour: a library shows the union of the top-level contents of all its locations, grouped by `libraryLocation` ("Arrange by: Folder") by default, with live updates from every location. `view.arrangeBy` offers per Optimize-for type: General/Documents: Folder, Author, Date modified, Tag, Type, Name; Pictures: Folder, Month, Day, Rating, Tag; Music: Folder, Album, Artist, Song, Genre, Rating; Videos: Folder, Year, Type, Length (Appendix C §C.2.2). Metadata arrangements show items from all subfolders (a query over the locations).
- Mac implementation: FSEvents per location; metadata arrangements through `NSMetadataQuery` scoped to the locations (`kMDItemAuthors`, `kMDItemAlbum`, `kMDItemMusicalGenre`, `kMDItemStarRating`, `kMDItemDurationSeconds`, `kMDItemContentCreationDate`), crawler fallback on non-indexed volumes. The view record is keyed by library ID; Apply to Folders is disabled for libraries.
- Notes: —

**DEV-111 · New library, show/hide, restore default libraries** — `P2` · `full` · owner: ExplorerCommands(LibraryCommands) + ExplorerStores(LibraryStore)
- Behaviour: `tools.newLibrary` ("New Library…"; File ▸ New inside Libraries, Libraries root context menu) creates "New Library" / „Neue Bibliothek“ (unique-name rule) in rename mode; `tools.libraryShowInNavigationPane` toggles a library's node ("Don't show in navigation pane"); `tools.deleteLibrary` ("Delete Library…") removes the library definition after confirmation (its folders are untouched); `tools.restoreDefaultLibraries` as DEV-107.
- Mac implementation: CRUD on `LibraryStore`; undo for create/delete of definitions.
- Notes: —

**DEV-112 · Saving into a library** — `P2` · `partial` · owner: ExplorerModel(LibraryLocationProvider)
- Behaviour: pasting, dropping or creating new items in a library root writes into its default save location; the status bar shows "Saving to: ~/Documents" / „Speichern in: ~/Dokumente“. With no save location: "The library “X” has no default save location. Choose one in the library's properties." / „Die Bibliothek „X“ hat keinen Standardspeicherort. Wähle einen in den Eigenschaften der Bibliothek.“ [Library Properties…] [Cancel].
- Mac implementation: the location provider resolves the write destination before the copy engine runs.
- Notes: partial: other apps' open/save panels cannot show MacExplorer libraries (system panels cannot be extended).

#### 6.8.11 Special folders

**DEV-113 · Standard user folders** — `P0` · `full` · owner: ExplorerModel(SpecialFolders)
- Behaviour: Desktop, Downloads, Documents, Pictures, Music, Movies and the home folder are reachable via Go (`go.desktop` ⇧⌘D, `go.documents` ⇧⌘O, `go.downloads` ⌥⌘L, `go.homeFolder` ⇧⌘H, `go.pictures`, `go.music`, `go.movies`; unbound where Finder has none), pinned by default in Quick access (Desktop, Downloads, Documents, Pictures, Music, Movies; `QuickAccessStore`), and shown in the This Mac Folders group. Windows "Videos" maps to Movies. Symbols: `menubar.dock.rectangle` Desktop, `doc` Documents, `arrow.down.circle` Downloads, `photo` Pictures, `music.note` Music, `film` Movies, `house` Home. The first access to Desktop, Documents and Downloads triggers the TCC consent unless FDA is granted (DEV-200).
- Mac implementation: `FileManager.default.url(for: .desktopDirectory / .downloadsDirectory / .documentDirectory / .picturesDirectory / .musicDirectory / .moviesDirectory, in: .userDomainMask, appropriateFor: nil, create: false)`, `homeDirectoryForCurrentUser`.
- Notes: pin behaviour belongs to PANE-006.

**DEV-114 · Mac-only special locations** — `P0` · `full` · owner: ExplorerModel(SpecialFolders)
- Behaviour: Applications (`go.applications` ⇧⌘A) shows the union of `/Applications` and `/System/Applications` like Finder (new items and pastes go to `/Applications`); Utilities (`go.utilities` ⇧⌘U) the union of `/Applications/Utilities` and `/System/Applications/Utilities`; Library (`go.library` ⇧⌘L) `~/Library` although it is hidden; Public `~/Public` with its Drop Box; iCloud Drive (`go.iCloudDrive` ⇧⌘I, PANE-005); AirDrop (`go.airDrop` ⇧⌘R) opens the system AirDrop window. Finder's Recents and Shared are **not** separate locations (NAV-076, §4.3): Recents (`go.recents` ⇧⌘F, "Recents" / „Zuletzt benutzt“) navigates the active tab to Home with the Recent section (PANE-046) expanded, scrolled into view and focused, its first row selected; it is a normal push, and when Home is already shown no history entry is added (NAV-080). Typed "Recents" / „Zuletzt benutzt“ (NAV-045) and `shell:Recent` (NAV-043) resolve the same way. While the Recent section is not shown (`privacy.showRecentFiles` off, or the section hidden with Customize Home, PANE-040), `go.recents` is disabled (NAV-076: missing destinations are disabled). iCloud items shared with or by the user are listed in Home's Shared section (PANE-049). Priority: Applications and iCloud Drive are P0, the others P1.
- Mac implementation: union locations are a virtual folder whose items keep their real URLs; `go.recents` calls `TabModel.navigate(to: .home, …)` with a one-shot request to focus the `recent` section (view state only: not part of the location identity, the history entry or the session), and a collapsed section is expanded through `ui.home.expandedSections`; the list itself is PANE-046's (`NSMetadataQuery` over `kMDItemLastUsedDate` plus `RecentItemsStore`); AirDrop via `/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app`.
- Notes: Finder parity additions merged into the Windows-style navigation. The research's Recents view (files with `kMDItemLastUsedDate` within 30 days) and Shared view are superseded by the Home model of NAV-076 and PANE-046/PANE-049; no `recents` or `shared` `Location` case exists.

**DEV-115 · Localized folder names** — `P0` · `full` · owner: ExplorerFileSystem(FileItemFactory) + ExplorerCore(AddressResolver)
- Behaviour: items with localized names show them everywhere (list, breadcrumb, window title, tabs): German "Schreibtisch", "Dokumente", "Bilder", "Filme", "Musik", "Programme", "Öffentlich", "Benutzer", while the on-disk names stay English; `.localized` bundles are honoured. Typing either the localized or the real component in the address bar resolves to the same folder (case-insensitive, diacritic-sensitive). Copy as Path always copies the real POSIX path (`/Users/alex/Desktop`).
- Mac implementation: `URLResourceValues.localizedName` / `FileManager.displayName(atPath:)` → `FileItem.displayName`; the resolver compares typed components with each child's `localizedName` in that directory (NAV-045, NAV-161).
- Notes: —

**DEV-116 · Screenshots, Camera Roll, Saved Pictures** — `P2` · `partial` · owner: ExplorerModel(SpecialFolders)
- Behaviour: "Screenshots" / „Bildschirmfotos“ is a special location that opens the folder configured for screenshots (default Desktop); it can be pinned to Quick access. Camera Roll and Saved Pictures exist only as libraries when their folders exist (DEV-107). The Photos library (`~/Pictures/Photos Library.photoslibrary`) is shown as a package with "Open in Photos" as its default action; it is not browsed as a folder.
- Mac implementation: `com.apple.screencapture` `location` (CFPreferences), fallback `~/Desktop`; package detection via `isPackageKey`.
- Notes: partial: no Mac folders for Camera Roll/Saved Pictures; a PhotoKit-based Photos node (Photos TCC permission, `NSPhotoLibraryUsageDescription`) is not in 1.0.

**DEV-117 · Gallery** → specified in Navigation pane and Home: PANE-057

**DEV-118 · `shell:` monikers and environment variables** → specified in Navigation and address bar: NAV-043

**DEV-119 · Known-folder Location tab** — `P2` · `n/a` · owner: —
- Behaviour: not offered; the Location tab is omitted from Properties of Desktop, Documents etc. Reason: macOS has no supported relocation of the home special folders.
- Mac implementation: none.
- Notes: Mac alternative: iCloud "Desktop & Documents Folders" (DEV-075); Windows' [Find Target…] corresponds to `file.showInFinder`/reveal.

**DEV-120 · Send To folder customization** — `P2` · `full` · owner: ExplorerCommands(ShareCommands)
- Behaviour: every alias (to a folder or an app) in `~/Library/Application Support/MacExplorer/SendTo/` appears as an entry of Send To ▸ (`share.sendToCustom`, sorted by name, with the target's icon): folders receive a copy of the selection (always a copy, like Windows), apps open the selection with that app. `share.customizeSendTo` ("Customize Send To…") opens the folder in a new tab; Settings ▸ Files ▸ New items also has [Customize Send To…]. Changes appear the next time the menu opens.
- Mac implementation: folder listed with `DirectoryLister` when the menu is built; aliases resolved with `.withoutUI` + `.withoutMounting` (unreachable targets are shown disabled).
- Notes: Mac aliases replace `.lnk` files.

**DEV-121 · Hiding OS metadata files** → specified in Views: VIEW-110

#### 6.8.12 Developer integrations

**DEV-122 · Linux (WSL) node** → specified in Navigation pane: PANE-010

**DEV-123 · Git: enabling repositories** — `P2` · `full` · owner: ExplorerSystem(GitStatusService) + ExplorerDialogsUI(SettingsWindow)
- Behaviour: Settings ▸ Integrations ▸ Source control lists repository roots (`integrations.git.repositories`, +/− table like Windows' "Add folders") and the toggle "Detect Git repositories automatically" (`integrations.git.detectRepositories`, default false, Windows parity). Git data (DEV-124–DEV-126) appears only inside listed or detected repositories and while `integrations.git.showStatus` = true.
- Mac implementation: detection walks up from the current folder looking for `.git` (directory, or a `gitdir:` file for worktrees and submodules); repository roots on network volumes are skipped unless listed explicitly.
- Notes: only Git is supported (Windows parity).

**DEV-124 · Git: repository information in the details pane** — `P2` · `full` · owner: ExplorerSystem(GitStatusService) + ExplorerChromeUI(DetailsPaneView)
- Behaviour: with a repository folder (or nothing) selected inside a repository, the details pane shows a "Git" section: Branch, Upstream "↑2 ↓1", Last commit (message, author, relative date), Changes "+1 ~3 −0" (index) and "+2 ~5 −1" (working tree).
- Mac implementation: `git -C <root> status --porcelain=v2 --branch -z` (`# branch.head`, `# branch.upstream`, `# branch.ab +A -B`; records `1` changed, `2` renamed/copied, `u` unmerged, `?` untracked, `!` ignored) and `git -C <root> log -1 --format=%H%x00%an%x00%aI%x00%s`, run under DEV-127's rules. Property `gitBranch`.
- Notes: —

**DEV-125 · Git: per-file status and last-commit columns** — `P2` · `full` · owner: ExplorerSystem(GitStatusService)
- Behaviour: columns `gitStatus` ("Git status": Merge Conflict, Untracked, Added, Staged, Staged (renamed), Modified, Renamed / Zusammenführungskonflikt, Nicht nachverfolgt, Hinzugefügt, Bereitgestellt, Bereitgestellt (umbenannt), Geändert, Umbenannt), `gitLastCommitMessage`, `gitLastCommitAuthor`, `gitLastCommitDate`, available from the header menu inside repositories (`column.toggle`). A folder shows the highest-priority status of its contents in that order; clean files and folders are blank (D-29). Icon views show an optional letter badge (C, U, A, S, R, M) coloured like VS Code.
- Mac implementation: status from the cached porcelain result (keyed by HEAD + index mtime); last-commit data lazily for visible rows only: `git log -1 --format=%s%x00%an%x00%aI -- <path>` in a pool of ≤ 4 workers, cached by (HEAD, path).
- Notes: —

**DEV-126 · Git: status-bar summary** — `P2` · `full` · owner: ExplorerChromeUI(StatusBarView)
- Behaviour: inside a repository the right side of the status bar shows `arrow.triangle.branch` + "main ↑2 | +1 ~3 −0 | +2 ~5 −1" (branch and ahead count | index | working tree); clicking it selects the changed items in the current folder. When status is unavailable it reads "Git status unavailable (timeout)" / „Git-Status nicht verfügbar (Zeitüberschreitung)“.
- Mac implementation: same data as DEV-124.
- Notes: —

**DEV-127 · Git: safety, performance and tooling** — `P2` · `full` · owner: ExplorerSystem(GitStatusService)
- Behaviour: MacExplorer never triggers the Command Line Tools install dialog, never takes the repository's index lock, never runs hooks or `core.fsmonitor` commands, and never blocks the UI (2 s timeout per status call). Without a usable git, the Source control section says "Git isn't installed. Install the Command Line Tools to show Git status." / „Git ist nicht installiert. Installiere die Command Line Tools, um den Git-Status anzuzeigen.“.
- Mac implementation: git discovery: `xcode-select -p` exit code or `/Library/Developer/CommandLineTools/usr/bin/git`, Xcode's git, `/opt/homebrew/bin/git`, `/usr/local/bin/git` — `/usr/bin/git` (the shim) is only used when one of these exists. Environment `GIT_OPTIONAL_LOCKS=0`, `GIT_TERMINAL_PROMPT=0`; arguments `-c core.fsmonitor=false -c core.hooksPath=/dev/null`; `--untracked-files=normal`; `safe.directory` semantics respected (a refused repository shows no status). Refresh on FSEvents for `.git/HEAD`, `.git/index`, `.git/refs` with 500 ms debounce; processes are terminated when the volume unmounts (DEVICES-G10); dataless files stay unmaterialized (DEV-067).
- Notes: —

**DEV-128 · Open in Terminal** — `P1` · `full` · owner: ExplorerSystem(TerminalLauncher) + ExplorerCommands(ToolsCommands)
- Behaviour: `tools.openInTerminal` ("Open in Terminal" / „Im Terminal öffnen“; unbound, suggested ⌃⇧⌘T) opens a new window of the terminal app at the selected folder, or at the current folder when a file or nothing is selected (folder context menu, background menu, volume menus, File menu). `integrations.terminalApp` (default `com.apple.Terminal`) lists installed terminals: Terminal, iTerm2 (`com.googlecode.iterm2`), Ghostty (`com.mitchellh.ghostty`), Warp (`dev.warp.Warp-Stable`), WezTerm (`com.github.wez.wezterm`). The ⌥ alternate `tools.openInTerminalTab` opens a new tab (MAC-G091). Address-bar commands `terminal`, `cmd`, `sh`, `zsh` are NAV-047.
- Mac implementation: `NSWorkspace.shared.open([folderURL], withApplicationAt: terminalAppURL, configuration: .init())` (Terminal and iTerm2 accept folders; Ghostty, WezTerm and Warp conventions to verify); a missing configured app falls back to Terminal.
- Notes: depends on NAV-077.

**DEV-129 · Command-line launching** — `P1` · `full` · owner: App(URLSchemeHandler) + scripts
- Behaviour: the optional `mxopen` helper (installed by `make install-cli`, §7) forwards to the app: `mxopen [path]` (default `.`) opens a folder (a file opens with its default app), `mxopen -R|--select <file>` opens the parent and selects the file, `mxopen --new-window <path>`, `mxopen --tab <path>`, `mxopen --help`. `open -a MacExplorer <folder>` works as well (DEV-191).
- Mac implementation: `mxopen` is a shell script that URL-encodes absolute paths and calls `open -b de.macexplorer.MacExplorer 'macexplorer://open?path=…[&newWindow=1|&tab=1]'` or `'macexplorer://reveal?path=…'` (DEV-195).
- Notes: Windows `explorer.exe` switches `/select`, `/n`, `/e`, `/root` map to these options (NAV-123).

#### 6.8.13 AI actions

**DEV-130 · AI Actions submenu and settings** — `P2` · `full` · owner: ExplorerSystem(AIActions) + ExplorerCommands(ToolsCommands)
- Behaviour: `tools.intelligenceMenu` ("AI Actions" / „KI-Aktionen“, symbol `sparkles`) appears in the context menu of supported items and in the File menu when at least one action applies: images (JPEG, PNG, HEIC, TIFF, WebP): Remove Background, Blur Background, Visual Look Up (Appendix A §5.8); documents (PDF, RTF, DOC/DOCX, ODT, PPTX, XLSX, TXT, Markdown, HTML, source code): Summarize, Ask About This File…. Settings ▸ Integrations ▸ AI actions: "Show AI actions" (`integrations.ai.enabled`, default true) and per-action toggles (`integrations.ai.disabledActions`). The submenu is hidden entirely when the master toggle is off or no action applies; actions that need Apple Intelligence are hidden while it is unavailable (DEV-137).
- Mac implementation: on-device frameworks only: Vision (`GenerateForegroundInstanceMaskRequest`, `RecognizeDocumentsRequest`, `ClassifyImageRequest`), VisionKit (`ImageAnalyzer`), Core Image, FoundationModels (`SystemLanguageModel`, `LanguageModelSession`).
- Notes: Windows' Bing/Photos/Paint/Copilot services are replaced by Mac frameworks.

**DEV-131 · Visual Look Up** — `P2` · `partial` · owner: ExplorerSystem(AIActions)
- Behaviour: `image.visualLookUp` ("Visual Look Up" / „Visuelles Nachschlagen“) opens the image in MacExplorer's image viewer with the Look Up overlay active (subjects highlighted; clicking shows Apple's results). When nothing is recognized: "No results found for this image." / „Für dieses Bild wurden keine Ergebnisse gefunden.“. An optional "Search the Web…" fallback opens a reverse-image search in the browser only after the explicit consent "This uploads the image to the search engine." / „Dabei wird das Bild zur Suchmaschine hochgeladen.“.
- Mac implementation: `ImageAnalyzer().analyze(image, orientation:, configuration: .init([.visualLookUp, .text]))` + `ImageAnalysisOverlayView`; the privacy note says Visual Look Up uses Apple servers.
- Notes: partial: coverage differs from Bing; no product search.

**DEV-132 · Blur Background** — `P2` · `full` · owner: ExplorerSystem(ImageActions) + ExplorerDialogsUI(BlurBackgroundSheet)
- Behaviour: `image.blurBackground` ("Blur Background" / „Hintergrund weichzeichnen“) opens an editor sheet with a before/after toggle, an intensity slider (default 50 %), [Save as Copy] (default) → "Name - blurred.jpg" / „Name - weichgezeichnet.jpg“ next to the original (unique-name rule), and [Replace Original] (confirmation; undoable). No subject found: "No subject was found in this image." / „In diesem Bild wurde kein Motiv gefunden.“.
- Mac implementation: `GenerateForegroundInstanceMaskRequest` → mask → Core Image `CIMaskedVariableBlur` (or `CIGaussianBlur` + `CIBlendWithMask`); output in the source format with metadata copied (ImageIO).
- Notes: brush refinement is a later option.

**DEV-133 · Erase Objects** — `P2` · `partial` · owner: ExplorerCommands(ImageCommands)
- Behaviour: "Erase Objects in Photos…" / „Objekte in Fotos entfernen …“ imports the image into Photos and opens it there, after explaining "Photos will import the image so you can use Clean Up." / „Fotos importiert das Bild, damit du „Bereinigen“ verwenden kannst.“; hidden when Photos Clean Up (Apple Intelligence) is unavailable.
- Mac implementation: `NSWorkspace.open([url], withApplicationAt: Photos.app, configuration:)`.
- Notes: partial: macOS 26 has no public generative inpainting API; the command has no Command ID yet (open issue 3).

**DEV-134 · Remove Background** — `P2` · `full` · owner: ExplorerSystem(ImageActions)
- Behaviour: `image.removeBackground` ("Remove Background" / „Hintergrund entfernen“) runs directly with a progress HUD and creates "Name - no background.png" / „Name - ohne Hintergrund.png“ next to the original (PNG with alpha; unique-name rule), then selects it in rename mode; multiple images run as one job. Undo moves the new files to the Trash.
- Mac implementation: `GenerateForegroundInstanceMaskRequest` (all instances) → `generateMaskedImage` → PNG via ImageIO.
- Notes: matches Finder's Quick Action "Remove Background".

**DEV-135 · Summarize a document** — `P2` · `full` · owner: ExplorerSystem(AIActions) + ExplorerDialogsUI(SummaryPanel)
- Behaviour: `tools.summarize` ("Summarize" / „Zusammenfassen“) opens a panel that streams a summary of the selected document in the app language, with [Copy], [Save as Text…] and the note "Summary created on this Mac." / „Zusammenfassung auf diesem Mac erstellt.“; works for local and cloud files (cloud-only files ask to download first). Unsupported or empty content: "There's no text to summarize in “X”." / „„X“ enthält keinen Text zum Zusammenfassen.“.
- Mac implementation: text extraction: PDFKit `PDFDocument.string`; `NSAttributedString(url:options:documentAttributes:)` for RTF/RTFD/DOC/DOCX/ODT/HTML/web archives; plain text directly; PPTX/XLSX by reading `ppt/slides/*.xml` / `xl/sharedStrings.xml` through the ZIP reader (DEV-092) and `XMLParser`; images and scanned PDFs through Vision `RecognizeDocumentsRequest`/`RecognizeTextRequest`. Summary: `SystemLanguageModel.default` (check `availability`, `supportedLanguages`), map-reduce over chunks sized to the context window (`contextSize`/`tokenCount(for:)` behind `#available(macOS 26.4, *)`, a character estimate otherwise), `streamResponse(to:)`.
- Notes: hidden when Apple Intelligence is unavailable.

**DEV-136 · Ask About This File** — `P2` · `partial` · owner: ExplorerSystem(AIActions) + ExplorerDialogsUI(AskPanel)
- Behaviour: `tools.askAboutFile` ("Ask About This File…" / „Zu dieser Datei fragen …“) opens a side panel attached to the window with a chat about the selected document (one session per file, kept while the panel is open); answers cite the section they come from when possible.
- Mac implementation: `LanguageModelSession` whose instructions contain the chunked text; retrieval over chunks by keyword ranking for long documents; image questions only on macOS 27 (`Attachment` in prompts, `#available`).
- Notes: partial: small context window; image input needs macOS 27.

**DEV-137 · AI availability, privacy and localization** — `P2` · `full` · owner: ExplorerSystem(AIActions)
- Behaviour: when `SystemLanguageModel.default.availability != .available`, the Apple-Intelligence actions are hidden and Settings shows one line: "Turn on Apple Intelligence in System Settings to use AI actions." / „Aktiviere Apple Intelligence in den Systemeinstellungen, um KI-Aktionen zu verwenden.“ (with the reason for `.deviceNotEligible` and `.modelNotReady`). Responses use the app language (German instructions add "Antworte auf Deutsch."). No network use except Visual Look Up and the explicit web-search fallback.
- Mac implementation: availability observed at launch and on `NSApplication.didBecomeActiveNotification`.
- Notes: —

#### 6.8.14 Share, send, media and image actions

**DEV-138 · Share** — `P1` · `full` · owner: ExplorerCommands(ShareCommands) + ExplorerChromeUI(CommandBarView)
- Behaviour: `share.share` ("Share…" / „Teilen …“; command bar item 6, context-menu icon row) opens the system share picker anchored to the button or item with AirDrop, Mail, Messages, Notes, Reminders, Freeform, iCloud collaboration for iCloud Drive items and installed share extensions; `share.shareMenu` ▸ lists the same services in menus (File menu, context menus). Enabled for files and folders; disabled in the Trash and inside archives (except after extraction).
- Mac implementation: `NSSharingServicePicker(items: urls).show(relativeTo:of:preferredEdge:)`; `NSSharingServicePicker.standardShareMenuItem` for menus.
- Notes: Windows' "Share using" apps map to share extensions.

**DEV-139 · AirDrop (Nearby sharing)** — `P1` · `full` · owner: ExplorerCommands(ShareCommands)
- Behaviour: `share.airDrop` ("AirDrop") sends the selection via AirDrop directly (Send To ▸ AirDrop and context menu); `go.airDrop` (⇧⌘R) opens the AirDrop window. Receiving and discoverability (Contacts Only, Everyone for 10 Minutes, Receiving Off) stay system settings; received files land in `~/Downloads`.
- Mac implementation: `NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)`; settings link `x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension` (verify).
- Notes: DEV-143 is merged into this command.

**DEV-140 · Drop tray (share while dragging)** — `P2` · `partial` · owner: ExplorerBrowserUI(DropTrayView)
- Behaviour: with `files.drag.dropTray` = true (default false), dragging files inside a MacExplorer window near its top edge (within 40 pt of the command bar) reveals a tray with AirDrop, Mail and Messages targets; dropping on one shares the files with that service. The tray hides when the drag leaves or ends.
- Mac implementation: `NSSharingService(named:)` for `.sendViaAirDrop`, `.composeEmail`, `.composeMessage`; the tray is an overlay view registered as a drag destination.
- Notes: partial: macOS has no global drop targets, so it works only inside MacExplorer windows; OPS-040 defines the drag-side behaviour.

**DEV-141 · Mail Recipient with picture resizing** — `P2` · `full` · owner: ExplorerCommands(ShareCommands) + ExplorerDialogsUI(AttachFilesSheet)
- Behaviour: `share.email` ("Mail Recipient" / „E-Mail-Empfänger“) creates a new message with the selection attached. If the selection contains pictures, a sheet "Attach Files" / „Dateien anhängen“ offers Picture size: Smaller (640 × 480), Small (800 × 600), Medium (1024 × 768), Large (1280 × 1024), Original Size, with the estimated total size, then [Attach]; resized copies are written to a temp folder first.
- Mac implementation: `NSSharingService(named: .composeEmail)` (works with Mail; other clients depend on their share extension); resizing with ImageIO `CGImageSourceCreateThumbnailAtIndex` (`kCGImageSourceThumbnailMaxPixelSize` = longer edge 640/800/1024/1280, `kCGImageSourceCreateThumbnailWithTransform` = true).
- Notes: —

**DEV-142 · Send To submenu** — `P1` · `full` · owner: ExplorerCommands(ShareCommands)
- Behaviour: `share.sendToMenu` ("Send To" / „Senden an“) contains, grouped as in Windows: Compressed (zipped) Folder (`share.sendToCompressedFolder`, DEV-086), Desktop (Create Alias) (`share.sendToDesktop`), Documents (`share.sendToDocuments`, copy), Mail Recipient (`share.email`), AirDrop (`share.airDrop`; ⌥ alternate "Bluetooth Device" shown only when Bluetooth File Exchange exists), each mounted removable, ejectable and network volume (`share.sendToVolume`, copy), the Send To folder entries (`share.sendToCustom`, DEV-120; with ⌥ also the home subfolders), and Customize Send To…. Fax is not offered.
- Mac implementation: dynamic menu built on open; copies run as normal copy operations.
- Notes: Bluetooth File Exchange is absent from current macOS (verified locally), so AirDrop takes its place.

**DEV-143 · Send to My Phone** — `P2` · `partial` · owner: ExplorerCommands(ShareCommands)
- Behaviour: no separate item; `share.airDrop` covers it (the AirDrop picker lists the user's own devices first).
- Mac implementation: as DEV-139.
- Notes: partial: AirDrop only (no Phone Link).

**DEV-144 · Set as Desktop Picture** — `P2` · `partial` · owner: ExplorerSystem(ImageActions)
- Behaviour: `image.setDesktopPicture` ("Set as Desktop Picture" / „Als Schreibtischbild festlegen“; image context menu, command bar image group) sets the image on all displays of the current Space. With several images selected, a sheet asks "Set on: All displays · This display" and "Use: The first image · Rotate every 30 minutes while MacExplorer is running" (rotation stops when the app quits).
- Mac implementation: `NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])` per `NSScreen.screens`; rotation by a timer in `ImageActions`.
- Notes: partial: the API affects the current Space only and cannot create a system slide show.

**DEV-145 · Rotate Left and Rotate Right** — `P1` · `full` · owner: ExplorerSystem(ImageActions) + ExplorerOperations(PropertyWriter)
- Behaviour: `image.rotateLeft` / `image.rotateRight` (context menu, command bar image group, Image menu; no browser shortcut) rotate the selected images by 90° and rewrite the files; multiple images run as one job with progress; undoable (rotate back). JPEG, HEIC and TIFF rotate losslessly by changing only the orientation; PNG, GIF (all frames), BMP are re-encoded losslessly; unsupported formats disable the commands. In MacExplorer's image viewer ⌘L/⌘R rotate (Preview convention).
- Mac implementation: orientation change with `CGImageDestinationCopyImageSource(dest, source, [kCGImageDestinationMetadata: …, kCGImageDestinationOrientation: newValue], nil)` (no re-encode); other formats decode, rotate (Core Image/vImage) and re-encode with ImageIO; atomic replace.
- Notes: with `files.contextMenu.groupManageFile` the items move into Manage File ▸ (CMD-205).

**DEV-146 · Slide Show** — `P2` · `full` · owner: ExplorerPreview(SlideShowWindowController)
- Behaviour: `media.slideShow` ("Slide Show" / „Diashow“, ⌥⌘Y) shows the selected images (or all images of the folder when one or none is selected) full screen, starting at the selection, with crossfade; an auto-hiding HUD offers Play/Pause, Previous, Next, Shuffle, Loop and Speed (Slow 10 s, Medium 5 s (default), Fast 3 s; Windows timings unverified). Keys: ←/→, Space (play/pause), ⎋ (exit). The display does not sleep while playing.
- Mac implementation: a full-screen `NSWindow` with images downsampled to the screen size by ImageIO, preloading the next 2; `IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep)` while playing.
- Notes: Quick Look full screen (`file.quickLookFullScreen`, MAC-G006) remains available separately.

**DEV-147 · Print** — `P2` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: `file.print` ("Print…" / „Drucken …“, ⌘P) prints the selection: images, PDFs and plain text print in-process through the standard print panel; images add an accessory with layouts Full page photo, 4 × 6 in, 5 × 7 in, Wallet, Contact sheet, copies per picture and [x] Fit picture to frame; other documents are printed by their default app.
- Mac implementation: `PDFDocument.printOperation(for:scalingMode:autoRotate:)`; images with a custom paginated `NSView` + `NSPrintOperation` + `NSPrintPanelAccessorizing`; text via `NSTextView`; others via the `kAEPrintDocuments` ('pdoc') Apple Event to the default app (Automation permission per target app, DEV-202).
- Notes: —

**DEV-148 · Cast to Device (AirPlay)** — `P2` · `partial` · owner: ExplorerPreview(MediaPreviewProvider)
- Behaviour: audio and video in the preview pane and the media viewer show an AirPlay button that lists AirPlay receivers; choosing one plays the media there.
- Mac implementation: `AVPlayerView` with `AVRoutePickerView` (AVKit).
- Notes: partial: AirPlay only, no DLNA/Miracast; the research's context item "Play on AirPlay Device…" has no Command ID (open issue 3).

**DEV-149 · Play, Play All, Add to Music Playlist** — `P2` · `partial` · owner: ExplorerCommands(MediaCommands)
- Behaviour: `media.play` ("Play" / „Wiedergeben“) plays the selection in the built-in media viewer; `media.playAll` plays all media of the folder in order; `media.addToMusicPlaylist` ("Add to Music Playlist…") imports the files into Music and adds them to a chosen playlist; "Play with ▸" is `file.openWith`.
- Mac implementation: AVPlayer viewer; Music via AppleScript (`tell application "Music" to add … to playlist …`) with the Automation permission (DEV-202); plain import `NSWorkspace.open(urls, withApplicationAt: Music.app)`.
- Notes: partial: queueing in Music needs Apple Events.

**DEV-150 · Edit with …** — `P2` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: `file.edit` ("Edit with %@" / „Mit %@ bearbeiten“) appears in the Open group when an editor is configured for the type in `integrations.editors` (defaults: plain text → TextEdit, images → Preview, movies → QuickTime Player) and opens the item with it; the item is hidden when the app is missing.
- Mac implementation: `NSWorkspace.urlForApplication(withBundleIdentifier:)` + `NSWorkspace.open(_:withApplicationAt:configuration:)`; the most specific UTType in the map wins.
- Notes: Windows "Edit with Photos/Paint/Notepad/Clipchamp" map to these defaults.

**DEV-151 · Pin to Start** — `P2` · `n/a` · owner: —
- Behaviour: not offered under this name. Reason: macOS has no Start menu and no public API to add items to the Dock.
- Mac implementation: none for DEV-151.
- Notes: Mac alternatives: Pin to Quick access (`file.pinToQuickAccess`) and "Add to Dock" (`tools.addToDock`, specified by CMD-171; see open issue 7).

#### 6.8.15 Versions and backup

**DEV-152 · Previous Versions** — `P2` · `partial` · owner: ExplorerSystem(FileVersionService) + ExplorerDialogsUI(PropertiesWindow, Previous Versions tab)
- Behaviour: `file.restorePreviousVersions` ("Restore Previous Versions…") and Properties ▸ Previous Versions list the versions of a file or folder: Name, Date modified, Location ("Document version" / „Dokumentversion“, "Time Machine (Disk)" / „Time Machine (Disk)“, "Local snapshot" / „Lokaler Schnappschuss“), grouped Today / Yesterday / Earlier this week / … (DATE buckets). [Open ▾] (Open, Open in Time Machine) opens a read-only copy; [Restore ▾] (Restore, Restore To…): Restore asks "Replace the current version of “X” with the version from 24.09.2026 10:02?" / „Die aktuelle Version von „X“ durch die Version vom 24.09.2026 10:02 ersetzen?“ and the replaced current version goes to the Trash (undoable); Restore To… copies to a chosen folder with OPS-059 conflicts. Empty list: "No previous versions available." / „Keine Vorgängerversionen verfügbar.“.
- Mac implementation: merges DEV-153, DEV-154 and DEV-155; Open copies to the session temp folder read-only; restore from backups with `tmutil restore <src> <dst>` (preserves metadata) or a copy.
- Notes: partial: depends on Time Machine and FDA; local snapshots are pointed to Time Machine (DEV-155, D-55).

**DEV-153 · Document versions (NSFileVersion)** — `P2` · `full` · owner: ExplorerSystem(FileVersionService)
- Behaviour: versions saved by autosaving apps (and by iCloud providers that support versions) appear in DEV-152 as "Document version" with the saving app's date.
- Mac implementation: `NSFileVersion.otherVersionsOfItem(at:)` (stored in `/.DocumentRevisions-V100`), `version.url` for Open, `version.replaceItem(at:options:)` for Restore, under `NSFileCoordinator`.
- Notes: —

**DEV-154 · Time Machine backups** — `P2` · `partial` · owner: ExplorerSystem(FileVersionService)
- Behaviour: when a Time Machine destination is available, backups that contain a different version of the item (different modification date or size) appear in DEV-152. `file.browseTimeMachine` ("Browse Time Machine Backups…") opens the Time Machine app (it enters time travel at Finder's current location) and explains that first: an alert with the explanation (`FileVersionService.browseTimeMachineExplanation`), Continue, Cancel and "Don't show again" (`ui.dismissedTips` entry `versions.browseTimeMachine`).
- Mac implementation: `tmutil listbackups -m` (needs FDA), `tmutil machinedirectory`, `tmutil latestbackup`; APFS backups mounted under `/Volumes/.timemachine/<UUID>/<timestamp>.backup/<timestamp>.backup/<Volume>/…` (verify auto-mount on 26); path mapping current → backup; comparison with `contentModificationDate` + size (or `tmutil compare`); `/System/Applications/Time Machine.app`.
- Notes: partial: the time-travel UI stays with Finder.

**DEV-155 · Local snapshots** — `P2` · `partial` · owner: ExplorerSystem(FileVersionService)
- Behaviour: local APFS snapshots (`com.apple.TimeMachine.<date>.local`) appear as "Local snapshot" / „Lokaler Schnappschuss“ in DEV-152 only when a snapshot mounter is available. MacExplorer 1.0 has none (D-55: no privileged helper), so when the item's volume has local snapshots, Previous Versions lists none of them and shows the note "“%@” has local snapshots. To see versions from them, choose File ▸ Browse Time Machine Backups…" / „„%@“ hat lokale Schnappschüsse. Wähle „Ablage“ ▸ „Time Machine-Backups durchsuchen …“, um Versionen daraus anzuzeigen.“ with the volume name (without a name: "This volume has local snapshots. …" / „Dieses Volume hat lokale Schnappschüsse. …“); the Time Machine app browses local snapshots itself (DEV-154). No text offers a helper to install. Volumes without local snapshots show no note.
- Mac implementation: `tmutil listlocalsnapshots /` for the item's volume; `FileVersionList.localSnapshotsInTimeMachine` is true when the note is shown (the Previous Versions tab may then emphasize "Open in Time Machine"). The mounter is the injectable `SnapshotMounting` of `FileVersionService`: with one (tests inject a fake; a later helper could provide one), snapshots are mounted with `mount_apfs -s <snapshot> -o nobrowse,ro / <mountpoint>`, reused while mounted, unmounted after 5 idle minutes and before their volume goes away (DEVICES-G10).
- Notes: partial: mounting a snapshot and unmounting that root-owned mount both need root. Under D-55 that would mean two administrator prompts (on open and at the idle unmount), so 1.0 points to Time Machine instead.

**DEV-156 · File History settings → Time Machine** — `P2` · `partial` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: Properties ▸ General offers [ ] "Exclude from Time Machine backups" / „Von Time Machine-Backups ausschließen“ (Mac extra, undoable); Previous Versions links [Time Machine Settings…] (`x-apple.systempreferences:com.apple.Time-Machine-Settings.extension`, verify) for everything else.
- Mac implementation: `URLResourceValues.isExcludedFromBackup` (sticky exclusion) via `PropertyWriter`; attribute letter E (DEV-172).
- Notes: partial: backup settings stay in System Settings.

#### 6.8.16 Security, permissions and file attributes

**DEV-157 · Security tab: viewing permissions** — `P1` · `full` · owner: ExplorerFileSystem(ItemAttributes) + ExplorerDialogsUI(PropertiesWindow, Security tab)
- Behaviour: Properties ▸ Security shows "Object name" (full path), a "Group or user names" list (owner, group, everyone, and each ACL principal) and, for the selected principal, Finder's simplified privilege (Read & Write / Lesen & Schreiben, Read only / Nur lesen, Write only (Drop Box) / Nur schreiben (Briefkasten), No Access / Keine Rechte) plus a Windows-style Allow/Deny matrix (Full control, Modify, Read & execute, List folder contents (folders), Read, Write, Special permissions) derived from POSIX bits and ACEs; "To change permissions, click the lock." / „Klicke auf das Schloss, um Berechtigungen zu ändern.“; [Advanced…] (DEV-159). Columns `owner`, `group`, `permissions` ("rw-r--r--", "+" when an ACL exists).
- Mac implementation: owner/group/mode from `stat`/`FileManager.attributesOfItem`; ACL with `acl_get_link_np(path, ACL_TYPE_EXTENDED)`, `acl_get_entry`, `acl_get_tag_type`, `acl_get_qualifier` (UUID → `mbr_uuid_to_id` → `getpwuid`/`getgrgid`, or `CBIdentity(uniqueIdentifier:authority:)`), `acl_get_permset`/`acl_get_perm_np` (read_data, write_data, execute, delete, append, delete_child, readattr, writeattr, readextattr, writeextattr, readsecurity, writesecurity, chown), `acl_get_flagset_np` (file_inherit, directory_inherit, limit_inherit, only_inherit, inherited).
- Notes: the tab keeps the Windows name "Security" / „Sicherheit“ (Properties is the Windows dialog, D-12).

**DEV-158 · Editing permissions** — `P1` · `full` · owner: ExplorerOperations(PropertyWriter, PermissionsJob) + ExplorerDialogsUI(PropertiesWindow)
- Behaviour: after clicking the lock (authorization only when the item is not owned by the user), the principal list gets +/− and a gear menu: + opens the user/group picker, − removes an ACL principal, the privilege pop-up changes access; gear ▸ "Apply to enclosed items…" / „Auf alle Unterobjekte anwenden …“ applies the folder's permissions recursively with progress and one confirmation; "Revert changes" undoes the session's edits. Every change is undoable. Items owned by someone else are changed through the helper after authorization (DEV-161).
- Mac implementation: `chmod`/`FileManager.setAttributes([.posixPermissions:])`; ACLs with `acl_create_entry`, `acl_set_permset`, `acl_set_qualifier`, `acl_set_link_np`; picker `CBIdentityPicker` (Collaboration framework, the picker Finder uses); recursive application as a job; privileged path `PrivilegedExecutor` (DEV-204).
- Notes: Windows' [Edit…] dialog maps to the lock + inline editing (Finder model).

**DEV-159 · Advanced security settings** — `P2` · `partial` · owner: ExplorerDialogsUI(AdvancedSecuritySheet) + ExplorerOperations(PermissionsJob)
- Behaviour: [Advanced…] opens "Advanced Security Settings for “X”" / „Erweiterte Sicherheitseinstellungen für „X““: Owner with [Change…] (DEV-160); a raw ACE table (Type allow/deny, Principal, Access, Inherited from, Applies to); [Disable Inheritance] with the choice "Convert inherited permissions into explicit permissions" / "Remove all inherited permissions"; [ ] "Replace all child object permission entries with inheritable permission entries from this object" (recursive rewrite, confirmed); an "Effective Access" section: choose a user and see the resulting Read/Write/Execute/Delete, computed.
- Mac implementation: inheritance flags as in DEV-157; effective access for the current user via `access(2)`/`faccessat` and `FileManager.isReadableFile/isWritableFile/isDeletableFile`; for other users an in-app evaluation of POSIX + ACL rules (documented approximation).
- Notes: partial: per-file auditing is not applicable (macOS auditing is system-wide: OpenBSM, Endpoint Security); effective access for other users is computed, not queried.

**DEV-160 · Take Ownership** — `P2` · `full` · owner: ExplorerOperations(PermissionsJob)
- Behaviour: `file.takeOwnership` ("Take Ownership…" / „Besitz übernehmen …“; Tools menu; hidden in context menus by default) and Advanced ▸ Owner ▸ [Change…] make the current user (or a chosen principal) the owner, with [ ] "Replace owner on subfolders and items" / „Besitzer von Unterordnern und Objekten ersetzen“; requires administrator authorization.
- Mac implementation: the helper performs `lchown`/`fchownat` (recursive option) after `AuthorizationCopyRights` for MacExplorer's right (DEV-204).
- Notes: Finder equivalent: lock + owner row in Get Info.

**DEV-161 · Administrator permission prompts** — `P1` · `full` · owner: ExplorerOperations(ErrorResolver, PrivilegedExecutor) + ExplorerDialogsUI(ErrorDialogs)
- Behaviour: when an operation fails with `EACCES`/`EPERM` where an administrator could succeed (root-owned items in `/Applications`, `/Library`, other users' folders), a Windows-style sheet says "You'll need to provide administrator permission to copy to this folder." / „Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu kopieren.“ (variants for move, delete, rename, create) with [Continue…] (then the system authentication prompt, Touch ID capable) [Skip] [Cancel] and "Do this for all current items". SIP-protected paths (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`): "“X” is protected by macOS and can't be changed." / „„X“ ist durch macOS geschützt und kann nicht geändert werden.“ without Continue. TCC denials (the path is in a protected category and POSIX/ACL would allow access) route to DEV-200 guidance instead.
- Mac implementation: `AuthorizationCopyRights` with the app's right (DEV-204); operations run in the helper; SIP detection via `SF_RESTRICTED` in `st_flags` / `com.apple.rootless`; TCC classification by path category + permission evaluation.
- Notes: operations performed through the helper are undoable only through the helper (OPS-111).

**DEV-162 · "You don't currently have permission to access this folder"** — `P1` · `full` · owner: ExplorerBrowserUI(AccessDeniedView) + ExplorerOperations(PrivilegedExecutor)
- Behaviour: opening a folder that returns `EACCES` (for example another user's home folder, `drwx------`) shows an empty-state view: "You don't currently have permission to access this folder." / „Du hast zurzeit keine Berechtigung für den Zugriff auf diesen Ordner.“ with [Open as Administrator (Read-Only)] / [Als Administrator öffnen (schreibgeschützt)] (lists the contents through the helper; copying out uses elevated rights) and [Get Access Permanently…] / [Dauerhaft Zugriff erhalten …] (adds an ACL entry for the user after the warning "This changes the permissions of “X”." / „Dadurch werden die Berechtigungen von „X“ geändert.“). TCC-protected locations (Desktop, Documents, Downloads, Mail, Safari data) show the DEV-200 guidance instead.
- Mac implementation: helper XPC call `listDirectory(path)`; ACL `user:<name> allow list,search,readattr,readextattr,readsecurity` (+ file_inherit, directory_inherit).
- Notes: —

**DEV-163 · Read-only attribute ↔ Locked** — `P1` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: Properties ▸ General ▸ Attributes: [ ] "Read-only (Locked)" / „Schreibgeschützt (Geschützt)“ sets Finder's Locked flag; locked items show a lock badge; writes, renames and deletes of locked items follow OPS-081. For a multi-selection or folder the check box is tri-state; setting it on a folder asks "Apply to enclosed items too?" / „Auch auf enthaltene Objekte anwenden?“ [This Folder Only] [Apply to All] (reproducing Windows' "affects the files inside"). Undoable.
- Mac implementation: `URLResourceValues.isUserImmutable` (`UF_IMMUTABLE`/`uchg`, settable by the owner); attribute letter L (DEV-172).
- Notes: semantics differ slightly (Mac locks the folder itself); POSIX write bits are edited in Security (DEV-157).

**DEV-164 · Hidden attribute** — `P1` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: Properties ▸ General ▸ [ ] "Hidden" / „Ausgeblendet“ and `view.hideSelected` ("Hide Selected Items" ⇄ "Unhide Selected Items") set or clear the hidden flag; hidden items appear dimmed (50 %) while `view.hiddenItems` (⇧⌘.) shows them. Names starting with "." are always hidden: the check box is on and disabled with the tooltip "Names that begin with a period are always hidden." / „Namen, die mit einem Punkt beginnen, sind immer ausgeblendet.“. Undoable.
- Mac implementation: `URLResourceValues.isHidden` (`UF_HIDDEN`); attribute letter H.
- Notes: depends on VIEW-085, VIEW-086.

**DEV-165 · System and Archive attributes** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: macOS has no user-visible System or Archive attribute; `SF_*` flags are root-only and used by SIP, and DOS attributes of FAT/SMB files are not exposed by public API (smbfs maps Hidden to `UF_HIDDEN` only).
- Mac implementation: none.
- Notes: Mac alternative: Hidden (DEV-164) and Locked (DEV-163); SIP protection is reported by DEV-161.

**DEV-166 · Compressed attribute ↔ APFS/HFS+ compression** — `P2` · `full` · owner: ExplorerOperations(PropertyWriter)
- Behaviour: Properties ▸ General ▸ [Advanced…] ▸ [ ] "Compress contents to save disk space" / „Inhalt komprimieren, um Speicherplatz zu sparen“ compresses or decompresses the selected files (job with progress; folders apply to their files); the dialog shows the savings (Size vs Size on disk). Compressed files carry letter C and are drawn in blue when `view.colorCompressedEncrypted` = true (default false). Disabled on volumes without support.
- Mac implementation: state `UF_COMPRESSED` in `st_flags`; compress with `ditto --hfsCompression <src> <tmp>` + atomic replace, decompress with `ditto --nohfsCompression`; support `volumeSupportsCompressionKey`.
- Notes: macOS compresses transparently (decmpfs) like NTFS compression.

**DEV-167 · Encrypt attribute (EFS)** — `P2` · `n/a` · owner: —
- Behaviour: not offered. Reason: macOS encrypts whole volumes (FileVault/APFS), not single files.
- Mac implementation: none; `encryptionStatus` exists for volumes only.
- Notes: Mac alternatives: encrypted disk image (DEV-039), password-protected ZIP (DEV-085), volume encryption (DEV-024).

**DEV-168 · Content indexing ↔ Spotlight** — `P2` · `partial` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: the Advanced attributes dialog shows the read-only line "Indexed by Spotlight: Yes/No" / „Von Spotlight indiziert: Ja/Nein“ and [Spotlight Privacy Settings…]; volumes show their indexing state and, with the helper, can turn indexing on or off (DEV-018). Folders whose name ends in `.noindex` are reported as excluded.
- Mac implementation: files: `MDItemCreateWithURL` returns nil for non-indexed items; volumes: `mdutil -s`; `mdutil -i on|off` via the helper; Spotlight privacy link `x-apple.systempreferences:com.apple.Spotlight-Settings.extension` (verify).
- Notes: partial: no public per-folder exclusion API.

**DEV-169 · Unblock ↔ quarantine** — `P1` · `full` · owner: ExplorerFileSystem(ItemAttributes) + ExplorerOperations(PropertyWriter)
- Behaviour: Properties ▸ General shows "Downloaded from: <URL> by Safari on 24.09.2026 10:02" / „Geladen von: <URL> mit Safari am 24.09.2026 10:02“ and "This file came from another computer and might be blocked to help protect this Mac." / „Diese Datei stammt von einem anderen Computer und wurde möglicherweise zum Schutz dieses Macs blockiert.“ with [ ] Unblock; unblocking an app first warns "Removing the quarantine skips the macOS first-launch safety check." / „Durch das Entfernen der Quarantäne wird die Sicherheitsprüfung von macOS beim ersten Öffnen übersprungen.“. Properties `whereFrom`, `dateDownloaded`; attribute letter Q. Undoable (the quarantine value is restored).
- Mac implementation: `URLResourceValues.quarantineProperties` (`LSQuarantineAgentName`, `LSQuarantineDataURL`, `LSQuarantineOriginURL`, `LSQuarantineTimeStamp`, `LSQuarantineType`; set to nil to remove); "where from" from `kMDItemWhereFroms` or the `com.apple.metadata:kMDItemWhereFroms` xattr; files not owned by the user through the helper.
- Notes: Gatekeeper still assesses apps at launch.

**DEV-170 · Scan with Microsoft Defender → Check Security** — `P2` · `partial` · owner: ExplorerSystem(SecurityAssessment)
- Behaviour: `tools.checkSecurity` ("Check Security…" / „Sicherheit prüfen …“; More Options ▸, app context menu, Tools menu) shows a result sheet per item: "Signed by: Developer ID Application: … (TEAMID)", "Notarized: Yes/No", "Gatekeeper: Accepted/Rejected (reason)", the quarantine origin (DEV-169), and for unsigned items "This item isn't signed." / „Dieses Objekt ist nicht signiert.“. An optional configured scanner app (Settings ▸ Integrations ▸ Apps) gets a [Scan with %@] button that opens the selection with it.
- Mac implementation: `SecStaticCodeCreateWithPath` + `SecStaticCodeCheckValidity`, `SecCodeCopySigningInformation`; `spctl --assess --type execute|install|open -vv` through `ProcessRunner` ("source=Notarized Developer ID").
- Notes: partial: XProtect has no on-demand scan API; no malware scan is performed.

**DEV-171 · Ignore ownership on this volume** — `P2` · `full` · owner: ExplorerSystem(VolumeService)
- Behaviour: the volume's Security tab has [ ] "Ignore ownership on this volume" / „Eigentümer auf diesem Volume ignorieren“ (external APFS/HFS+ volumes only); changing it requires administrator authorization.
- Mac implementation: state from `statfs` `f_flags & MNT_IGNORE_OWNERSHIP`; change with `diskutil enableOwnership|disableOwnership <volume>` via the helper.
- Notes: Mac extra (Finder's placement).

**DEV-172 · Attributes column** — `P2` · `partial` · owner: ExplorerCore(PropertyCatalog)
- Behaviour: the optional `attributes` column (80 pt, off by default) shows Mac attribute letters in the fixed order L H C D A S, then Q X P E: L locked, H hidden (flag or dot name), C compressed, D dataless (cloud-only), A alias, S symbolic link, Q quarantined, X has extended attributes, P pinned cloud item, E excluded from backup; the header tooltip shows the legend in both languages. Sortable, groupable, filterable (DIST).
- Mac implementation: Appendix C §C.1.4 (`UF_IMMUTABLE`, `UF_HIDDEN`, `UF_COMPRESSED`, `SF_DATALESS`, `isAliasFileKey`, `isSymbolicLinkKey` at T0; quarantine, `mayHaveExtendedAttributes`, pin xattr, `isExcludedFromBackup` at T2).
- Notes: partial: Windows letters (R, S, A, N, T, O, I, U, L) differ; the legend documents the mapping.

#### 6.8.17 Aliases, symbolic links and shortcuts

**DEV-173 · Create alias** → specified in File operations: OPS-101

**DEV-174 · Drag modifiers and the right-drag menu** → specified in File operations: OPS-025 (modifier keys: OPS-023)

**DEV-175 · New ▸ Alias wizard** → specified in File operations: OPS-102

**DEV-176 · Opening aliases, symbolic links and their targets** — `P0` · `full` · owner: ExplorerFileSystem(LinkResolver) + ExplorerModel(TabModel)
- Behaviour: opening an alias to a folder navigates to the resolved target, and the address bar shows the target path (Windows `.lnk` and Finder semantics); an alias to a file opens the target file. A symbolic link to a folder keeps the link path in the address bar (Windows symlink semantics) and operations that need the physical path resolve it. An alias whose target is on an unmounted network volume first asks "Connect to “server” to open “X”?" / „Mit „server“ verbinden, um „X“ zu öffnen?“ [Connect] [Cancel], then mounts (DEV-044 path) and opens. `.url`, `.webloc` and `.inetloc` open their URL (DEV-180); Windows `.lnk` files resolve per DEV-181. Broken targets: DEV-178.
- Mac implementation: `URL(resolvingAliasFileAt:options: [.withoutUI, .withoutMounting])` for display and validation; on user open, a second resolution without `.withoutMounting` after the connect prompt; symlinks: `resolvingSymlinksInPath()` only where the physical path is needed (copy engine options follow OPS-056); stale bookmarks are refreshed with `bookmarkDataIsStale`.
- Notes: —

**DEV-177 · Alias properties and Show Original** — `P1` · `partial` · owner: ExplorerDialogsUI(PropertiesWindow, Alias tab)
- Behaviour: `file.openFileLocation` titled "Show Original" / „Original zeigen“ (⌥⌘R; Finder preset ⌘R) reveals and selects the target; for search results and recent items the same command is "Open File Location" / "Open Folder Location". Properties of an alias gain an Alias tab: Target type, "Original: /path" with [Select New Original…] (`NSOpenPanel`, then the bookmark is rewritten; undoable) and [Show Original]; [Change Icon…] sets a custom icon on the alias. Symbolic links show "Target: <readlink>" as an editable field (committing recreates the link) and [Show Original]. Windows fields Start in, Shortcut key, Run, Run as administrator and Comment (shortcut) are not shown.
- Mac implementation: bookmark rewrite with `URL.bookmarkData(options: .suitableForBookmarkFile)` + `URL.writeBookmarkData(_:to:)`; `NSWorkspace.setIcon`; symlink recreate with `FileManager.createSymbolicLink` under the same name (atomic via temp name + `rename`).
- Notes: partial: the Windows launch options have no alias equivalent (Appendix C §C.1.24).

**DEV-178 · Broken aliases and links** — `P1` · `full` · owner: ExplorerModel(LinkOpening) + ExplorerDialogsUI(Alerts)
- Behaviour: opening an alias whose original is missing shows "The operation can't be completed because the original item for “X” can't be found." / „Der Vorgang kann nicht abgeschlossen werden, da das Original von „X“ nicht gefunden wurde.“ with [Delete Alias] (moves it to the Trash), [Fix Alias…] (`file.fixAlias`, choose a new original) and [OK]. Broken aliases and symlinks are drawn dimmed with a warning badge while `view.icons.brokenAliasBadge` = true (default); the `linkStatus` column shows "Broken" / „Unterbrochen“ and Type shows "Alias (original missing)" / „Alias (Original fehlt)“.
- Mac implementation: resolution error `NSFileReadNoSuchFileError`; link status evaluated at T2 on local volumes only (VIEWS-G271 rule 5).
- Notes: Windows' "Missing Shortcut — searching…" is not reproduced (no target search).

**DEV-179 · Symbolic links and hard links** — `P1` · `full` · owner: ExplorerFileSystem(ItemAttributes, LinkResolver)
- Behaviour: symbolic links show the arrow badge (VIEW-160), Type "Symbolic Link" / „Symbolischer Link“, `linkTarget` and `linkStatus`; files with more than one hard link show `hardLinkCount` and Properties ▸ General "Links: 3". Creating links is `file.newSymbolicLink` and the `files.aliasKind` = symbolicLink mode of Create Alias (OPS-104).
- Mac implementation: `isSymbolicLinkKey`, `linkCountKey` (> 1 on files = hard links); `readlink` for the target.
- Notes: Windows hides hard links; macOS users see the count only in Properties and the optional column.

**DEV-180 · Internet shortcuts (.url, .webloc, .inetloc)** — `P2` · `full` · owner: ExplorerFileSystem(InternetShortcutReader) + ExplorerCommands(FileCommands)
- Behaviour: `.url` (INI `[InternetShortcut] URL=`, `IconFile=`), `.webloc` and `.inetloc` (plist key `URL`) open their URL with the default handler. Allowed without asking: `http`, `https`, `mailto`, `ftp`, `file`, `smb`, `afp`, `vnc`; any other scheme asks "“X” wants to open “scheme:…”. Do you want to open it?" / „„X“ möchte „scheme:…“ öffnen. Möchtest du fortfahren?“ [Open] [Cancel]. Type "Internet Shortcut" / „Internetverknüpfung“; `url` property and details pane show the address; icons from Quick Look thumbnails (system webloc icons) or a globe.
- Mac implementation: parsers in ExplorerFileSystem; `NSWorkspace.shared.open(url)`; creation format is `files.internetShortcutFormat` (OPS-103).
- Notes: —

**DEV-181 · Windows .lnk files** — `P2` · `partial` · owner: ExplorerCore(ShellLinkParser) + ExplorerFileSystem(LinkResolver)
- Behaviour: `.lnk` files (for example on shares from Windows users) show the alias arrow, Type "Windows Shortcut" / „Windows-Verknüpfung“ and their target in `linkTarget`; opening one opens or navigates to the target when it can be found: relative paths against the `.lnk` location, `\\server\share\…` against mounted SMB volumes (offering to connect otherwise), drive-letter paths against the volume that contains the `.lnk` (best effort, and `advanced.driveLetters` when set). Unresolvable targets show DEV-178's alert with the raw target path (without Fix Alias).
- Mac implementation: pure MS-SHLLINK parser on `Data`: ShellLinkHeader, LinkTargetIDList (skipped), LinkInfo (LocalBasePath, CommonNetworkRelativeLink NetName + CommonPathSuffix), StringData (RELATIVE_PATH, WORKING_DIR), Unicode flag.
- Notes: partial: drive-letter targets can only be guessed; `.lnk` files are never created (§1.2).

**DEV-182 · Alias and link overlay arrow** → specified in Views: VIEW-160 (Windows `.lnk` files, DEV-181, and `.url` internet shortcuts, DEV-180, carry the same badge, as in Windows)

**DEV-183 · Alias name suffix and "Create Aliases Here" in the drop menu** → specified in File operations: OPS-025

#### 6.8.18 File associations and default apps

**DEV-184 · Open with the default app** — `P0` · `full` · owner: ExplorerSystem(ApplicationService) + ExplorerCommands(FileCommands)
- Behaviour: `file.open` (⌘O, ⌘↓, ↩ in the Windows preset, double-click) opens files with their default apps; with several files each app receives its files in one call. Opening more than `files.confirmOpeningMoreThan` items (default 15) asks "Are you sure you want to open 23 items?" / „Möchtest du wirklich 23 Objekte öffnen?“ [Open] [Cancel]. Folders, volumes, archives (DEV-078) and disk images (DEV-033) open inside MacExplorer; `.app` bundles launch; other packages (`.bundle`, `.photoslibrary`, `.rtfd`) open with their app, and `file.showPackageContents` navigates inside.
- Mac implementation: group URLs by `NSWorkspace.shared.urlForApplication(toOpen:)`, then `NSWorkspace.shared.open(urls, withApplicationAt:configuration:)` with `activates = true`, `promptsUserIfNeeded = true`; Gatekeeper checks happen as usual.
- Notes: the Return-key semantics are Appendix A (preset).

**DEV-185 · Open With submenu** — `P0` · `full` · owner: ExplorerSystem(ApplicationService) + ExplorerCommands(FileCommands)
- Behaviour: `file.openWith` ▸ lists every capable app with name and icon in Finder's order: the default app marked "(default)" / „(Standard)“, separator, the other apps alphabetically (duplicates at different versions show the version), separator, "App Store…" (`file.findAppInAppStore`), "Choose Another App…" / „Andere App auswählen …“ (`file.chooseAnotherApp`, CMD-202). For multiple selections only apps that can open all items are listed. The ⌥ alternate `file.alwaysOpenWith` ("Always Open With") sets the chosen app as the per-file default. The list is built asynchronously; the menu shows "Loading…" for at most 200 ms.
- Mac implementation: `NSWorkspace.shared.urlsForApplications(toOpen: url)` (default first), intersected for multi-selection; App Store search `macappstore://apps.apple.com/search?term=<ext>` (CMD-201, verified on macOS 26).
- Notes: the command surface follows CMD-201.

**DEV-186 · Choose Another App (Just Once / Always)** → specified in Menus and commands: CMD-202 (sheet title, the two buttons [Just Once] (default) and [Always], and the per-file default through *Always Open With ▸*, CMD-201; 07-menus open issue 2). ApplicationService details kept here: [Always] calls `NSWorkspace.shared.setDefaultApplication(at:toOpen: UTType)` with async completion, failures reported per CMD-203; [Browse…] is an `NSOpenPanel` that starts in `/Applications` with `allowedContentTypes: [.application]`; per-file defaults always use the public `setDefaultApplication(at:toOpenFileAt:)`, never the undocumented `com.apple.LaunchServices.OpenWith` xattr.

**DEV-187 · Properties "Opens with"** — `P1` · `full` · owner: ExplorerDialogsUI(PropertiesWindow)
- Behaviour: Properties ▸ General shows "Opens with:" / „Öffnen mit:“ as a pop-up of capable apps (current default selected, "Other…" at the end) plus [Change All…]; choosing an app sets the per-file default; [Change All…] asks "Do you want to change all similar documents to open with “X”?" / „Möchtest du alle ähnlichen Dokumente mit „X“ öffnen?“ [Change All] [Cancel] and then sets the default for the file's UTType.
- Mac implementation: `ApplicationService` as in CMD-203: the pop-up calls `setDefaultApplication(at:toOpenFileAt:)`, [Change All…] `setDefaultApplication(at:toOpen: UTType)`; "Other…" opens the Choose Application sheet (CMD-202).
- Notes: Finder Get Info model.

**DEV-188 · Default apps management** — `P2` · `full` · owner: ExplorerDialogsUI(DefaultAppsSheet) + ExplorerSystem(ApplicationService)
- Behaviour: a searchable table "Type · Extensions · Default app" of common UTTypes plus types seen recently, each with a pop-up of capable apps; a second section for URL schemes (http, https, mailto, ftp, vnc, ssh). Changing a row takes effect immediately; http(s) changes trigger the system's own confirmation.
- Mac implementation: `NSWorkspace.urlForApplication(toOpen: UTType)`, `urlsForApplications(toOpen: UTType)`, `setDefaultApplication(at:toOpen:)`, `setDefaultApplication(at:toOpenURLsWithScheme:)`. The sheet is system-backed (no `AppSettings` key); its entry point is open issue 8.
- Notes: Windows Settings ▸ Apps ▸ Default apps counterpart.

**DEV-189 · No associated app** — `P1` · `full` · owner: ExplorerCommands(FileCommands)
- Behaviour: opening a file without a default app shows "There is no application set to open the document “X”." / „Es ist kein Programm zum Öffnen des Dokuments „X“ festgelegt.“ with [Choose Application…] (CMD-202), [App Store…] (`file.findAppInAppStore`), [Cancel].
- Mac implementation: `urlForApplication(toOpen:)` returns nil.
- Notes: Finder wording.

**DEV-190 · Executables, scripts, Uninstall** — `P2` · `partial` · owner: ExplorerCommands(ToolsCommands)
- Behaviour: `.app` bundles launch; `.command`, `.tool` and `.sh` files with the executable bit and plain Unix executables open in Terminal (`tools.runInTerminal`); `.pkg`/`.mpkg` open with Installer; Windows `.exe`/`.msi`/`.bat` show "Windows apps can't run on macOS." / „Windows-Apps können unter macOS nicht ausgeführt werden.“ with [Open With…] [OK]. `tools.uninstallApp` ("Uninstall “%@”…" / „„%@“ deinstallieren …“) replaces Move to Trash for apps in `/Applications` and `~/Applications`: "Move “App” to the Trash?" / „„App“ in den Papierkorb legen?“ [Move to Trash] [Cancel] (App Store apps uninstall the same way; running apps ask to quit first).
- Mac implementation: LaunchServices defaults; `tools.runInTerminalAsAdmin` (CMD-235) covers `sudo` in Terminal.
- Notes: partial: GUI apps cannot be elevated ("Run as administrator" not applicable).

#### 6.8.19 Finder replacement and macOS integration

**DEV-191 · Accept folder open requests** — `P0` · `full` · owner: App(AppleEventHandler, AppDelegate)
- Behaviour: folders and volumes opened from other apps, Spotlight, the Dock, Terminal (`open ~/Documents`, `open -a MacExplorer <folder>`) or the Services menu open in MacExplorer: in a new tab of the frontmost window while `general.openExternalFoldersInNewTab` = true (default), otherwise in a new window; an already open tab for that folder is not reused (Windows parity). Files passed to MacExplorer open with their default app, as `explorer.exe <file>` does. Multiple folders open one tab each in the order received.
- Mac implementation: Info.plist `CFBundleDocumentTypes`: `LSItemContentTypes = [public.folder, public.directory, com.apple.mount-point, public.volume]`, `CFBundleTypeRole = Viewer`, `LSHandlerRank = Alternate` (installing never steals the default silently, principle 5); `application(_:open:)` and the `kAEOpenDocuments` ('odoc') handler route through `AppModel.openExternal(urls:)`.
- Notes: depends on NAV-123.

**DEV-192 · Make MacExplorer the default folder handler** — `P0` · `full` · owner: ExplorerSystem(DefaultFileViewerService)
- Behaviour: `app.makeDefaultFileBrowser` ("Make MacExplorer the Default File Browser…" ⇄ "Restore Finder as Default…") and Settings ▸ Advanced ▸ Default file manager (`advanced.defaultFileManager`, [Make Default] / [Restore Finder], showing the current state) switch both mechanisms at once: the LaunchServices handler for folders and `NSFileViewer` (DEV-193). A sheet lists what changes ("Folders opened from the Dock, Spotlight, Terminal and other apps", "Show in Finder requests from apps that use the system API") and what stays with Finder (DEV-198). The state is re-read on app activation (another app may have changed it). Nothing changes without the user's click; onboarding (`help.setUp`) offers it.
- Mac implementation: `NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .folder) { error in … }` with `LSSetDefaultRoleHandlerForContentType` as fallback; current handler `NSWorkspace.shared.urlForApplication(toOpen: .folder)`; restore = `/System/Library/CoreServices/Finder.app` (`com.apple.finder`). `com.apple.launchservices.secure` LSHandlers are never written directly.
- Notes: double-clicks inside Finder windows stay in Finder; whether the system confirms the change for `public.folder` must be verified on 26.

**DEV-193 · `NSFileViewer` and reveal requests** — `P0` · `partial` · owner: ExplorerSystem(DefaultFileViewerService) + App(AppleEventHandler)
- Behaviour: with MacExplorer as default, "Show in Finder"/"Reveal" requests from apps that use the AppKit API open the item's parent folder in a new tab (same tab rules as DEV-191) and select the item(s); several items in one folder are selected together. Restoring Finder removes the setting.
- Mac implementation: `CFPreferencesSetValue("NSFileViewer", bundleID, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)` + `CFPreferencesSynchronize` (delete the key to restore). Handle `kAEOpenDocuments` and Finder's reveal event (`kAEMiscStandards` 'misc' / `kAEMakeObjectsVisible` 'mvis'); unknown Apple Events are logged during development to confirm which event AppKit sends to a non-Finder viewer (verify on 26, also `open -R`).
- Notes: partial: the Dock, AppleScript `tell application "Finder" to reveal` and apps that talk to Finder directly ignore `NSFileViewer`.

**DEV-194 · Services menu and Quick Actions** — `P1` · `full` · owner: App(ServicesProvider)
- Behaviour: other apps' Services menus and Finder's Quick Actions/Services offer "Open in MacExplorer" / „In MacExplorer öffnen“ (folders; files open their parent and select them), "New MacExplorer Tab Here" / „Neuer MacExplorer-Tab hier“ (folders) and "Reveal in MacExplorer" / „In MacExplorer zeigen“ (files and folders; also text containing a path). Users can assign shortcuts in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services.
- Mac implementation: Info.plist `NSServices` with `NSSendFileTypes = [public.item]` / `[public.folder]`, `NSSendTypes = [NSStringPboardType]` for text paths, `NSRequiredContext`; provider registered with `NSApp.servicesProvider`; `NSUpdateDynamicServices()` after install (`make install`); service titles localized through `ServicesMenu.strings`.
- Notes: `app.services` shows the system Services menu inside MacExplorer.

**DEV-195 · URL scheme, App Intents and AppleScript** — `P2` · `full` · owner: App(URLSchemeHandler, AppIntents)
- Behaviour: `macexplorer://open?path=<enc>[&newWindow=1|&tab=1]`, `macexplorer://reveal?path=<enc>` and `macexplorer://search?scope=<enc>&q=<enc>` (§7) open, reveal or search; invalid or missing paths show "The folder “X” can't be found." / „Der Ordner „X“ wurde nicht gefunden.“. App Intents `OpenFolderIntent`, `RevealFileIntent`, `NewWindowIntent` make the actions available in Shortcuts, Spotlight and Siri. An optional scripting dictionary exposes `open`, `reveal` and `selection`.
- Mac implementation: `CFBundleURLTypes`; `AppIntents` framework; sdef with Cocoa scripting (P2).
- Notes: used by `mxopen` (DEV-129).

**DEV-196 · Launch at login, keep running, Dock reopen** — `P1` · `full` · owner: App(AppDelegate)
- Behaviour: Settings ▸ General ▸ Startup and session: "Open MacExplorer at login" (`general.openAtLogin`, default off, D-09; onboarding offers it) and "Keep running when all windows are closed" (`general.keepRunningWithoutWindows`, default true). A login launch opens only the restored windows (B.6). Clicking the Dock icon with no windows opens a new window at the start location (`general.startLocation`).
- Mac implementation: `SMAppService.mainApp.register()` / `unregister()` with the status read back (System Settings ▸ General ▸ Login Items lists it; `.requiresApproval` shows a hint); `applicationShouldTerminateAfterLastWindowClosed` returns the setting's inverse; `applicationShouldHandleReopen(_:hasVisibleWindows:)`.
- Notes: needed for DEV-025 and DEV-045 to react after login.

**DEV-197 · Global hot key (Win+E)** → specified in Navigation and address bar: NAV-122

**DEV-198 · Coexisting with Finder** — `P1` · `partial` · owner: docs(USER_GUIDE "Using MacExplorer instead of Finder") + ExplorerCommands
- Behaviour: MacExplorer never quits Finder and never changes Finder's preferences (for example `CreateDesktop`). The user guide page "Using MacExplorer instead of Finder" has a table of what moves (folder windows, reveal requests via DEV-193, Services) and what stays with Finder (desktop icons, the Dock's Finder and Trash icons, the AirDrop window, Time Machine's time travel, iPhone management, File Provider action menus, other apps' open/save panels), with Show in Finder (DEV-203) as the bridge for the gaps.
- Mac implementation: documentation plus `file.showInFinder` in the relevant menus (Appendix A §5.1 [MORE-FILE]).
- Notes: partial by nature (§1.2).

**DEV-199 · Full Disk Access onboarding** — `P0` · `full` · owner: ExplorerSystem(PermissionsService) + ExplorerDialogsUI(Onboarding)
- Behaviour: the first-run assistant (`help.setUp`, "Set Up MacExplorer…") has a Full Disk Access step explaining what needs it (Trash listing, restore and empty; Time Machine browsing; other apps' data folders such as Mail, Messages, Safari; other users' files) with [Open Privacy Settings] and a live check mark that turns green when access is granted; skipping is allowed and the app works with per-folder prompts. Affected views (Trash, Library subfolders) show a banner while FDA is missing. Completed steps are stored in `ui.onboarding.completedSteps`.
- Mac implementation: probe by listing `~/.Trash` (and `~/Library/Safari`): `EPERM` = no FDA; re-checked on `NSApplication.didBecomeActiveNotification`; deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`.
- Notes: the app never tries to bypass TCC (§4.10).

**DEV-200 · TCC prompts and stable signing** — `P0` · `full` · owner: App(Info.plist) + build(scripts/create-signing-identity.sh)
- Behaviour: every protected category shows a localized usage explanation in the system prompt, and MacExplorer primes the first access with its own one-line explanation (for example before opening Downloads the first time); a denied category shows "MacExplorer doesn't have permission to access “Downloads”." / „MacExplorer hat keine Berechtigung für den Zugriff auf „Downloads“.“ with [Open Privacy Settings]. TCC denials are reported differently from POSIX permission errors (DEV-161). Grants survive rebuilds and reinstalls.
- Mac implementation: `InfoPlist.xcstrings` (en, de) for `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription`, `NSNetworkVolumesUsageDescription`, `NSFileProviderDomainUsageDescription` (verify the key), `NSLocalNetworkUsageDescription` + `NSBonjourServices`, `NSAppleEventsUsageDescription`, `NSSystemAdministrationUsageDescription` (verify whether needed); `NSPhotoLibraryUsageDescription` only if a Photos source is built. TCC grants are keyed to the code signature: `make install` and the DMG sign with the stable identity "MacExplorer Local Signing" when present (§3, `make signing-identity`); ad-hoc builds lose grants after every rebuild (documented in TROUBLESHOOTING).
- Notes: —

**DEV-201 · Local Network privacy** — `P1` · `full` · owner: ExplorerSystem(NetworkBrowser, NetworkMounter)
- Behaviour: the DEV-042 banner also appears when mounting a server on the local network fails because Local Network access is denied, and when WS-Discovery/SSDP/RDP probes are blocked; `network.settings` opens the pane.
- Mac implementation: policy-denied detection on `NWBrowser`, `NWConnection` (`.waiting` with `kDNSServiceErr_PolicyDenied` / `EHOSTUNREACH` for local addresses) and NetFS mount errors to RFC 1918/link-local/`.local` hosts.
- Notes: —

**DEV-202 · Automation (Apple Events) permission** — `P2` · `full` · owner: ExplorerSystem(AppleEventsClient)
- Behaviour: Apple Events are sent only for optional integrations and requested lazily at first use, never at launch: printing through the owning app (DEV-147), Music playlists (DEV-149), Finder fallbacks (put back DEV-099, empty trash without FDA DEV-106, reveal with selection DEV-203). The system asks once per target app ("“MacExplorer” wants access to control “Music”."). A denial shows "MacExplorer isn't allowed to control “Music”. You can allow it in System Settings ▸ Privacy & Security ▸ Automation." / „MacExplorer darf „Musik“ nicht steuern. Du kannst dies unter „Systemeinstellungen“ ▸ „Datenschutz & Sicherheit“ ▸ „Automation“ erlauben.“ with [Open Privacy Settings].
- Mac implementation: `NSAppleEventDescriptor` + `AESendMessage`; `errAEEventNotPermitted` (−1743) handling; deep link `…?Privacy_Automation`.
- Notes: —

**DEV-203 · Show in Finder** — `P1` · `full` · owner: ExplorerSystem(FinderBridge)
- Behaviour: `file.showInFinder` ("Show in Finder" / „Im Finder zeigen“; More Options ▸, File menu, cloud provider submenu, device menus) opens the item's folder in Finder with the item selected, even when MacExplorer is the default file viewer.
- Mac implementation: `NSWorkspace.activateFileViewerSelecting` would loop back to MacExplorer when `NSFileViewer` is set, so Finder is addressed explicitly: `NSWorkspace.shared.open([parentURL], withApplicationAt: finderURL, configuration:)` for the folder, plus Finder's `reveal` Apple Event for the selection when Automation is granted (DEV-202); without it only the folder opens.
- Notes: no default shortcut (⌥⌘R belongs to `file.openFileLocation`).

**DEV-204 · Privileged operations** — `P1` · `full` · owner: ExplorerOperations(PrivilegedExecutor)
- Behaviour: administrator operations run only after the user chooses *Continue as Administrator* (or the equivalent button of the feature) and approves the system authentication prompt; there is no privileged helper to install. This covers OPS-066 copy, move, delete, rename and new folder in a folder the user cannot write; owner, permission, ACL and flag changes in Properties ▸ Security; ignoring ownership on a volume; folder sharing; Spotlight indexing of a volume; a First Aid repair (DEV-019); and listing a folder as administrator (DEV-162). The prompt (Touch ID or password) names the reason, for example "MacExplorer wants to change the owner of “X”.", and the system keeps the grant for about five minutes per process. Declining the prompt skips the item and changes nothing.
- Mac implementation: `AppleScriptPrivilegedExecutor` runs one `do shell script … with administrator privileges` per request through `NSAppleScript`, on one process-wide serial queue (NSAppleScript is not safe for concurrent use) and never on the main thread. Only the vetted operations of `PrivilegedCommand` exist (cp, mv, rm, mkdir, chown, chgrp, chmod including ACL entries, chflags, xattr removal, an `ls` listing, the listed `diskutil` subcommands, `sharing -a/-r`, `mdutil`), each with an absolute system tool path. Arguments are single-quoted for the shell and the command string is escaped for AppleScript, so no file name can change the command; dangerous targets are rejected before anything runs; SIP-protected items never offer the administrator path. `PrivilegedConfirming` records the user's explicit choice and has deliberately no default. Elevated changes are not undoable (OPS-111).
- Notes: decision D-55. Wherever this specification says that an operation runs "through the helper" or "in the helper", it means this executor; there is no helper to install, approve, update or unregister (D-55 supersedes open issue 9).

**DEV-205 · Preferred external apps** — `P2` · `full` · owner: ExplorerStores(SettingsStore) + ExplorerSystem(ApplicationService)
- Behaviour: Settings ▸ Integrations ▸ Apps: Terminal app (`integrations.terminalApp`, DEV-128), Edit with per type (`integrations.editors`, DEV-150), Compare files with (`integrations.diffTool`, default none; used by the conflict dialog's compare action and Git), Share Screen opens (`integrations.screenSharingApp`, DEVICES-G2); archives use Archive Utility when `files.archives.open` = archiveUtility. Pop-ups list installed apps that fit; a missing app falls back to the system default with an inline note.
- Mac implementation: bundle identifiers resolved with `NSWorkspace.urlForApplication(withBundleIdentifier:)`.
- Notes: —

**DEV-206 · Disk space analysis** — `P2` · `full` · owner: ExplorerModel(StorageCenter) + ExplorerFileSystem(StorageAnalyzer) + ExplorerBrowserUI(StorageChartView)
- Behaviour: `tools.analyzeDiskSpace` ("Analyze Disk Space" / „Speicherplatz analysieren“; File menu, context menus of folders, drives and the folder background, command bar while one drive is selected) opens the page "Disk Space: <name>" in the current tab and starts the analysis. Nothing is ever analysed before the user asks: a page that a restored session, Back or a workspace opens without a result shows [Analyze]. The header names the space used, the number of items and the time of the analysis, switches between *Folders*, *Largest Files* and *Duplicates*, and offers [Analyze Again], or [Cancel] with live progress. *Folders* shows a ring chart (three levels) beside the list, or above it in a narrow window or half of a split tab. Rows and segments share their colour; pointing at one highlights the other. Double-clicking a folder or clicking a segment goes into it; the centre of the chart, the breadcrumbs, Up and Back lead out again. The list has the columns Name, Share (bar relative to the largest item) and Used, largest first, folders and files together. All normal commands work on the items: open, open file location, Quick Look, Properties, Move to Trash with undo. The numbers follow what MacExplorer itself moves, copies or deletes.
- Sizes: allocated size. A file with several hard links counts once. Other volumes mounted inside are left out and named in the note bar. Folders that cannot be read are counted and listed there; so are files that are only in the cloud (they use no space here and are never downloaded) and, when it matters, space that APFS clones share.
- Mac implementation: `StorageAnalyzer` reads with the bulk lister on the `IOScheduler` lane for background work; `StorageCenter` keeps the two latest results in memory and stops work that no tab shows. The location is `Location.storage(StorageView)`.
- Notes: changes by other apps appear after Refresh or Analyze Again; after more than 200 changed folders the page is marked as out of date. A hard link that was counted in a folder that disappears is attributed to its other folder by the next analysis. Without Full Disk Access macOS may ask for access to protected folders.

**DEV-207 · Largest files** — `P2` · `full` · owner: ExplorerModel(StorageAnalysis)
- Behaviour: *Largest Files* on the page of DEV-206 lists the largest files of the shown folder and everything inside it with Name, Used, Folder and Date modified, from the same analysis without another scan. Open file location (⌥⌘R) shows a file in its folder.
- Mac implementation: `StorageTree` keeps the largest files while it scans.
- Notes: —

**DEV-208 · Find duplicates** — `P2` · `full` · owner: ExplorerFileSystem(DuplicateFinder) + ExplorerModel(DuplicateSearch)
- Behaviour: *Duplicates* on the page of DEV-206 searches the folder for files with identical contents. The search starts when the list is opened from the page, shows its progress and can be cancelled. The groups are sorted by the space they could free; each header names the size of one file and what can be freed.
- Mac implementation: files of the same size are compared by a digest of three samples and then by the SHA-256 digest of the whole contents. Hard links to one file count as one file. Files that are only in the cloud are never opened.
- Notes: files below 100 KB, packages, hidden folders, system folders, applications and `~/Library` are not searched (unless the searched folder lies inside them). At most 1,000 groups with 5,000 files are shown, those with the most space first.

**DEV-209 · Remove duplicates safely** — `P2` · `full` · owner: ExplorerModel(DuplicateSearch, StorageCenter) + ExplorerBrowserUI(StoragePageBars)
- Behaviour: every group suggests one file to keep; the check boxes of the others are on. *Keep* chooses the rule: the original (recommended: not in Downloads, no "copy" or "(2)" in the name, the older one), the newest or the oldest file. The marks are independent of the selection; a click on the box and ⌥Space change them, and the last unmarked file of a group cannot be marked. [Move to Trash] moves the marked files to the Trash as one operation with undo; the footer says how much space that is and that it becomes free when the Trash is emptied. There is no way to delete permanently from the footer.
- Mac implementation: right before the operation, `DuplicateFinder.changedFiles(among:)` leaves out files that changed since they were compared.
- Notes: files that share their contents through APFS clones or hard links free less than their size; the numbers account for it.

**DEV-210 · Free up space after uploading** — `P1` · `partial` · owner: ExplorerModel(CloudSpaceCenter)
- Behaviour: Settings ▸ Files ▸ Cloud lists every cloud of this Mac with *Free up space after uploading*: Never (default), Right after the upload, After 1 day without opening, After 7 days without opening. It covers what the user copies, moves, duplicates, compresses, extracts or creates in the cloud with MacExplorer; files that other apps or other computers put there are not touched. Once a file is uploaded and the time has passed, its local copy is removed and it stays in the cloud. What waits survives a restart; turning the setting off forgets it. When a cloud refuses three times in a row, or never says whether files are uploaded, MacExplorer stops asking it, says so once in a notification with [Open <provider>], and shows the reason with [Try Again] in Settings.
- Mac implementation: `CloudSpaceQueue` (ExplorerCore, a value) in `cloud-space.json`, at most 5,000 entries. One timer set to the next entry that is worth a look: after 1, 2, 5, 15 and 30 minutes, then once an hour, given up after 30 days. Nothing is freed while MacExplorer copies, in Low Power Mode, or under thermal or memory pressure. The end of the uploads that `CloudUploadMonitor` watches only brings the look forward. Runs only in the production app, never in tests, snapshots or headless modes.
- Notes: partial: whether eviction works depends on the provider and is not verified with real OneDrive and Google Drive accounts, hence the default (D-135). A folder covers the files that were in it when the operation ended.

**DEV-211 · Conditions for freeing a cloud file** — `P0` · `full` · owner: ExplorerSystem(CloudSpaceReclaimer)
- Behaviour: DEV-210, DEV-212 and RULE-013 free a file only when macOS says that it is uploaded and nothing speaks against it: no upload running or failed, no download, no conflict, sync not paused, not excluded from sync, not pinned (itself or a folder around it), not open in an app, not changed a moment ago, and the same size and date before and after the check. What macOS does not say counts as "no". Packages are freed as a whole or not at all. Nothing is ever deleted. Afterwards the file has to be cloud-only; "done" without effect counts as a refusal.
- Mac implementation: `CloudSpaceFacts` reads the resource keys, the flags and the pin; `CloudSpaceObstacle` names what speaks against it; open files come from one look at the file descriptors of the user's processes (`proc_pidinfo`). The only call that frees is `FileManager.evictUbiquitousItem(at:)`.
- Notes: processes of other users cannot be looked at, and a file that is mapped into memory after it was closed is not seen as open. For those only a refusal of macOS (`EBUSY`) remains.

**DEV-212 · Free Up Space in a whole cloud** — `P1` · `full` · owner: ExplorerDialogsUI(FreeUpCloudSheet)
- Behaviour: `cloud.freeUpSpaceInCloud` ("Free Up Space in OneDrive – Personal…" / „Speicherplatz in OneDrive – Personal freigeben …“) in the context menu of a cloud root, in Tools ▸ Cloud Files and in Find Command or Folder…. A sheet counts first: how much of the cloud is on this Mac, how much can be freed, what stays and why. *Free up:* chooses all files or only files not opened for 30 or 90 days. [Free Up 11.7 GB] works through them, largest first, with progress; Cancel stops and keeps what is freed. At the end the sheet says what was freed, what stayed and why, and whether the cloud refused. `cloud.freeUpSpace` on the folder of a whole cloud opens the same sheet.
- Mac implementation: `CloudSpaceReclaimer.survey` walks the cloud with the policy "do not materialize" and does not enter folders that are only in the cloud. Every file passes the conditions of DEV-211 again right before it is freed.
- Notes: "opened" is the later of the date the file was last opened (without one: added) and the date it was modified.

**DEV-213 · Cloud-only items explained, known providers** — `P2` · `full` · owner: ExplorerSystem(CloudProviderDetector) + ExplorerChromeUI(DetailsPaneView)
- Behaviour: the details pane says below the name what a cloud-only item is: "Only in OneDrive – Personal. Takes up no space on this Mac. Opening it downloads it.", for folders "Opening the folder loads its list, but not the files in it." The preview pane and the tooltip name the cloud, too. Besides OneDrive, Dropbox, Google Drive and Box, MacExplorer knows Nextcloud, Proton Drive, Synology Drive and Egnyte by name and opens their apps.
- Mac implementation: `FileItem.isCloudOnly`, `AppModel.cloudName(of:)`, `CloudProviderKind`.
- Notes: only folder names and bundle identifiers that the providers or package managers publish are in the list. Every other cloud works the same way under the name of its folder, without *Open <provider>*.

#### 6.8.20 Cross-cutting implementation rules for this area

1. **Process runner.** `ProcessRunning` (protocol, ExplorerCore) with the implementation `ProcessRunner` (actor, ExplorerSystem), injected into ExplorerFileSystem and ExplorerOperations by `AppEnvironment`: absolute tool paths only, argument arrays (never a shell string), secrets only via stdin, `-plist` output where available, per-call timeouts, cancellation (`terminate()`, then SIGKILL after 2 s), UTF-8 decoding, structured errors. Tools used: `diskutil`, `hdiutil`, `drutil`, `smbutil`, `tmutil`, `mdutil`, `spctl`, `bsdtar`, `ditto`, `dot_clean`, `lsof`, `sharing`, `fdesetup`, `git` (DEV-127). `mount_afp` is absent on macOS 27.
2. **Dataless-file policy.** Every background worker thread sets `IOPOL_MATERIALIZE_DATALESS_FILES_OFF` (DEV-067).
3. **Volume change hygiene.** `VolumeMonitor` owns DiskArbitration and `NSWorkspace` volume notifications and, on `willUnmount` or before a MacExplorer-initiated eject, asks every registered `VolumeUser` (watchers, thumbnails, Quick Look, previews, archive readers, Git, searches, trash scans) to release the volume and waits up to 2 s (DEV-014, DEVICES-G8, DEVICES-G10).
4. **Unique names.** Compress (DEV-086), extract (DEV-083/DEV-084), aliases (OPS-101), AI outputs (DEV-132, DEV-134), disk images (DEV-039) and new libraries use `NameGenerator` with the duplicate naming style (`files.copyNaming`).
5. **Info.plist checklist.** Document types (DEV-191), `NSServices` (DEV-194), `CFBundleURLTypes` (DEV-195), usage strings (DEV-200), `NSBonjourServices` (DEV-041), `LSMinimumSystemVersion` 26.0, the helper daemon plist (DEV-204).
6. **Testing hooks.** Small FAT32, ExFAT, APFS and HFS+ images created with `hdiutil create` in the tests exercise capacity, rename limits, eject, format, read-only ISO and trash-on-removable behaviour without hardware; `bsdtar`, `ditto` and `/usr/bin/zip` are oracles for archive tests; a loopback SMB share (File Sharing to localhost, `kNetFSAllowLoopbackKey`) is used where available; trash tests use injected trash roots (the real Trash needs FDA and is never touched); network discovery, cloud status, ImageCaptureCore and FoundationModels are tested through fakes of their service protocols.

#### Open issues (area 8)

1. **Components not yet in §4.2.** This area needs, and specifies: `ProcessRunning` and `ArchiveReading` protocols plus `ZipFormat`, `ArchivePathSanitizer`, `NetworkPathParser`, `ShellLinkParser`, `VolumeFilter`, `TrashPolicy`, `FileSystemConstraints` and `withIOPolicy` in ExplorerCore; `ProcessRunner`, `VolumeMonitor`, `DeviceBrowser` (ImageCaptureCore), `RemoteAccessLauncher`, `BurnService` (DiscRecording), `FileSharingService`, `SecurityAssessment`, `AutoPlayService`, `FinderBridge` and `AppleEventsClient` in ExplorerSystem; `ArchiveWriter`, `ExtractJob`, `RestoreJob`, `EmptyTrashJob`, `ImportJob`, `CleanVolumeJob`, `PermissionsJob` in ExplorerOperations. §4.2 should list them. `withIOPolicy` calls `setiopolicy_np` from ExplorerCore; rule 2 ("no I/O besides pure helpers") should explicitly allow this thread-policy helper, or it moves into each service package.
2. **ZIP compression levels vs D-26.** D-26 names the Compression framework for the own ZIP writer, but `COMPRESSION_ZLIB` has a fixed level. The spec uses the system zlib (`import zlib`, `libz.tbd`, raw deflate) for levels 0–9 and CommonCrypto for ZIP encryption. Both are system libraries (D-31 compliant); the decision log should say so.
3. **Command IDs missing from Appendix A.** Specified behaviour without a Command ID (principle 2 requires menu-bar reachability): `drive.unlock` ("Unlock “%@”…", DEV-024), `drive.changePassword` ("Change Password…", DEV-024), `network.forgetPassword` ("Forget Password…", DEV-046), `trash.emptyVolume` ("Empty Trash on This Volume…", DEV-100), `image.eraseObjects` ("Erase Objects in Photos…", DEV-133), `archive.filenameEncoding` (dynamic list, DEV-089), `network.connectSSH` ("Connect with SSH…", DEVICES-G4, P2), `tools.defaultApps` ("Default Apps…", DEV-188) and optionally `media.playOnAirPlay` (DEV-148). Proposed German titles: „„%@“ entsperren …“, „Passwort ändern …“, „Passwort vergessen …“, „Papierkorb auf diesem Volume entleeren …“, „Objekte in Fotos entfernen …“, „Dateinamencodierung“, „Mit SSH verbinden …“, „Standard-Apps …“.
4. **`Location` cases.** Devices (DEV-028) need `Location.device(DeviceID)`, and the Applications/Utilities unions (DEV-114) need a virtual union location (or a `Location.special(SpecialFolderID)` case); the §4.3 sketch has neither.
5. **Archive engine.** §3 fixes `/usr/bin/bsdtar`; the research recommended vendored libarchive + zstd, which D-31 excludes. Consequences in this spec: no compressed sizes for non-ZIP formats, progress by counting entries, no in-process passphrases for non-ZIP formats (encrypted 7z/RAR are unsupported, as in Windows), and Zstandard only through an optional user-installed `zstd` executable (`bsdtar --use-compress-program`). Two alternatives need a decision: (a) drop Zstandard entirely (simpler, less parity), (b) link the SDK's `libarchive.tbd` (system dylib, no headers) through an own module map for in-process reading/writing with progress callbacks — system code, but an undocumented API surface.
6. **UI state key for Extract All.** "Show extracted files when complete" must be remembered (DEV-083); Appendix B has no key. Proposed: `ui.extractArchive.showWhenComplete` (Bool, default true) in §B.3.1.
7. **`tools.addToDock` (CMD-171) vs DEV-151.** CMD-171 writes `com.apple.dock` `persistent-apps`/`persistent-others` and restarts the Dock after a confirmation; DEV-151's research says MacExplorer must not modify the Dock's preferences (unsupported, restarts the Dock). Principle 5 allows user-initiated changes, but the mechanism is fragile. Decide: keep with the confirmation "The Dock will restart." or replace by a tip "Drag it to the Dock to keep it there".
8. **Settings without a home.** The default apps table (DEV-188) needs an entry point (proposed: Integrations › Apps ▸ [Default Apps…], system-backed, no key); the optional security scanner app of DEV-170 needs a key (proposed `integrations.securityScannerApp`, String?, default nil).
9. **Privileged helper target.** Resolved by decision D-55: 1.0 has no helper target; administrator operations run through the system authentication prompt (DEV-204).
10. **Cross-area alignment.** (a) NAV-122 research proposes ⌥⌘E and "off until onboarding"; D-05 and `general.globalShortcut.openWindow` now fix ⌥⌘E (changed by the owner from ⌃⇧⌘E), on by default (DEV-197 is cross-referenced to NAV-122, which must apply D-05). (b) OPS-075 research suggests an origin xattr on trashed items; this spec keeps origins only in `trash-ledger.json` (§4.8) plus Finder's put-back records. (c) PANE-010 declares the Linux node not applicable, while DEV-122's research proposed detecting OrbStack (`~/OrbStack/<machine>`), Lima (`~/.lima/<vm>`), UTM/Parallels shares and Apple's `container` tool; the PANE owner should decide whether to adopt that detection.
11. **Undocumented system details relied on (verify on macOS 26 before sign-off).** Pin xattr `com.apple.fileprovider.pinned#PX` on third-party providers (DEV-064), the Apple Event AppKit sends to an `NSFileViewer` app and `open -R` (DEV-193), `NSFileProviderDomainUsageDescription` key name (DEV-200), guest SMB remount URL form (DEVICES-G1), `.vncloc` keys (DEVICES-G5), `.metadata_never_index` (DEVICES-G12), fixed-VHD raw attach (DEV-034), multicast entitlement for WS-Discovery/SSDP (DEV-041), Time Machine snapshot auto-mount path (DEV-154), System Settings deep-link URLs, libarchive's (non-)support for encrypted 7z (DEV-085).
12. **Single owners after resolving duplicates, and remaining overlaps.** DEV-019, DEV-022, DEV-061, DEV-182 and DEV-186 are now cross-references. PANE-147, PANE-149, PANE-005, VIEW-160 and CMD-202 must stay the owners and must not point back here. Details from the former DEV entries that the owners should take over: (a) PANE-147: the result sentences "Errors were found and repaired." / „Fehler wurden gefunden und behoben.“ and "The volume couldn't be repaired. Back up your data." / „Das Volume konnte nicht repariert werden. Sichere deine Daten.“; (b) PANE-149: the rows Media name and Solid state; (c) PANE-005: the read-only domain-root rule kept in DEV-061, and a priority check (PANE-005 is P1 `partial`, while the research rated DEV-061 P0 `full`); (d) VIEW-160: the badge on `.lnk` and `.url` files and in the navigation and details panes, and the accessibility word "alias" / „Alias“. These overlaps still have contradictory details and were not resolved in this pass: DEV-018 ↔ PANE-144 (General tab); DEV-023 ↔ PANE-150…PANE-152; DEV-026 ↔ PANE-152; and DEV-187 ↔ PANE-110 ↔ CMD-202/CMD-203 (a pop-up with "Other…" plus [Change All…], versus [Change…] with an "Only for this file" check box; also two different Change All confirmation texts). DEV-021 ↔ PANE-145 is resolved: PANE-145's [Clean Up…] opens DEV-021's sheet, whose candidates are files of 1 GB or more and Downloads added more than 90 days ago.
