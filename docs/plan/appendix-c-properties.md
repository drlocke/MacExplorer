[← PLAN.md](../../PLAN.md)

> **Precedence:** the decision log (PLAN.md §5.9) overrides this catalog where they conflict.

# Appendix C — Property catalog (columns, properties, metadata fields)

Aligned with decision log D-01…D-31.

This appendix is the single source of truth for every property MacExplorer can show, sort, group, filter, search or edit. It is binding for:

- `ExplorerCore`: `PropertyKey` (raw values = the **Key** column below, persisted in view settings, never renamed) and `PropertyCatalog` (one `PropertyDescriptor` per row, §C.6).
- `ExplorerSearch`: `MetadataProvider` (the **Source** column gives the provider order) and the AQS `PropertyRegistry` (the **AQS** column).
- `ExplorerFileSystem`, `ExplorerSystem`, `ExplorerStores`: the T0/T2 and virtual-location sources named in the **Source** column; ExplorerStores also owns the tag registry (`TagRegistryStore`, D-30) that supplies tag colors and catalog spelling.
- `ExplorerBrowserUI`: Details view columns, header menu, header filter popovers, group headers, Tiles and Content lines, info tips.
- `ExplorerDialogsUI`: the *Choose Details* sheet and the Properties ▸ Details tab.
- `ExplorerChromeUI`: the details pane.
- `ExplorerOperations`: the `PropertyWriter` job kind (D-26) that runs the writers named in the **Edit** column.

Contents: C.0 conventions · C.1 property table · C.1.24 properties not available on macOS · C.2 default columns per folder type and virtual location, per-type property lists · C.3 bucket definitions · C.4 formatting and comparison rules · C.5 AQS naming rules · C.6 descriptor shape · Open issues.

---

## C.0 Conventions

### C.0.1 Columns of the property table

| Column | Meaning |
|---|---|
| **Key** | `PropertyKey` raw value (camelCase). Keys named in plan §4.3 (`extension`, `artist`, `track`, `composer`, …) are used exactly as named there. |
| **English / German** | Column title. English = Windows File Explorer English caption. German = German Windows caption for Windows concepts, macOS German term for Mac concepts (terminology rule), with the fixed choices of D-12 taking precedence (Teilen, Aktivieren, Auswerfen, Eigenschaften, Objekt/Objekte, informal „du“, "…" preceded by a space). `*` = German wording not verified against a German Windows 11 25H2 *Choose Details* list (open issue 9). "(Mac)" after the English title marks a MacExplorer extra that Windows does not have. Titles live in `ExplorerCore.xcstrings` under `property.<key>.title`. |
| **Type** | Value type: `string`, `number` (with unit), `size` (Int64 bytes), `date`, `duration` (seconds), `rating` (0–5), `enum` (closed set, localized labels), `list` (multi-valued strings), `bool`. |
| **Source** | Where the value comes from, **in precedence order** (first non-empty value wins), prefixed with its cost tier (C.0.3). Abbreviations in C.0.2. |
| **W·Al** | Default column width in points and alignment: `L` leading, `R` trailing, `C` centered. Choose Details accepts 20–2000 pt (VIEW-022). |
| **S·G·F** | `↑` sortable, first header click ascending · `↓` sortable, first click descending · `G` groupable · `F` filterable in the header dropdown · `–` not supported. |
| **Buckets** | Group and filter bucket kind (C.3): `ALPHA` name ranges, `DATE` relative date buckets (+ calendar in the filter), `SIZE` size buckets, `DUR` duration buckets, `STAR` rating buckets, `KIND` primary kind, `TYPE` distinct type names, `DIST` distinct values, `MULTI` distinct values of a multi-valued property (item appears in each group), `BOOL` Yes/No, `MONTH`/`DAY` calendar months/days, `—` none. |
| **AQS** | Explicit search keywords `english` / `deutsch`, then the Windows canonical name (`System.*`). "(derived)" = no explicit alias; the keyword is derived from the title (C.5.1). German keywords are MacExplorer proposals that follow the German Windows pattern (SRCH-047). "ext." = MacExplorer extension keyword (no Windows equivalent). |
| **Edit** | How the value can be changed where macOS allows it. Writers are jobs of the ExplorerOperations `PropertyWriter` job kind (D-26); writers without a system API (own implementations) are marked P2; every write is atomic, undoable and batchable for multiple selection (PANE-075, PANE-076, PANE-128, PANE-143). `—` = read-only. |
| **DP · PD** | Section in the **details pane** (DP) and in **Properties ▸ Details** (PD); `PG` = Properties ▸ General, `PS` = Properties ▸ Security. Codes in C.0.4. Whether a property actually appears for a given item type is decided by the per-type lists in C.2.4. |
| **IDs** | Research feature IDs this row implements or depends on. |

### C.0.2 Source abbreviations and owning package

| Prefix | Meaning | Owning package / type |
|---|---|---|
| `URL:` / `attr:` | `URLResourceKey` / `getattrlistbulk` attribute (T0 values come from the bulk enumeration; URL keys are named for readability) | ExplorerFileSystem `DirectoryLister`, `FileItemFactory`, `ItemAttributes`, `TagReader`, `LinkResolver`, `FolderSizeCalculator` |
| `xattr:` | Extended attribute read with `getxattr` | ExplorerFileSystem `ItemAttributes` |
| `MD:` | Spotlight attribute via `MDItemCopyAttributes` (indexed volumes only; always `nil` on non-indexed and network volumes, then the next source is used) | ExplorerSearch `MetadataProvider` |
| `IIO:` | ImageIO `CGImageSourceCopyPropertiesAtIndex(…, [kCGImageSourceShouldCache: false])` dictionaries (EXIF, TIFF, GPS, IPTC) and `CGImageMetadata` (XMP) | ExplorerSearch `MetadataProvider` |
| `AV:` | AVFoundation `AVURLAsset.load(.duration, .tracks, .metadata, .commonMetadata, .creationDate)`; ID3, iTunes and QuickTime metadata through `AVMetadataItem` | ExplorerSearch `MetadataProvider` |
| `PDF:` | PDFKit `PDFDocument.documentAttributes`, `pageCount` | ExplorerSearch `MetadataProvider` |
| `OOXML:` | `docProps/core.xml` and `docProps/app.xml` read from the ZIP central directory of .docx/.xlsx/.pptx (no extraction to disk) | ExplorerSearch `MetadataProvider` |
| `MAIL:` | RFC 822 header parse of .eml/.emlx (first 64 KB) | ExplorerSearch `MetadataProvider` |
| `BNDL:` | `Info.plist` / Mach-O header of a bundle | ExplorerSearch `MetadataProvider` |
| `CLOUD:` | ubiquitous `URLResourceKey`s and File Provider state | ExplorerSystem `CloudStatusService` |
| `GIT:` | `git status --porcelain=v2 -z`, `git log -1` (DEV-127 safety rules) | ExplorerSystem `GitStatusService` |
| `VOL:` | volume resource keys, DiskArbitration, capacity cache (VIEWS-G261) | ExplorerSystem `VolumeService` |
| `NET:` | Bonjour, WS-Discovery, SSDP, `smbutil` | ExplorerSystem `NetworkBrowser` |
| `TRASH:` | MacExplorer `TrashLedger`, then Finder `.DS_Store` put-back records | ExplorerFileSystem `TrashInventory` (+ ExplorerOperations `TrashLedger`) |
| `ARC:` | archive entry from the central directory / libarchive header | ExplorerFileSystem `ArchiveReader` |
| `REC:` | recent/favorite records + Spotlight recents query | ExplorerStores `RecentItemsStore`, `FavoritesStore` |
| `SRCH:` | search engine result metadata | ExplorerSearch `SearchEngine` |
| `LIB:` | library definition | ExplorerStores `LibraryStore` |
| `CMP:` | computed from other properties (pure) | ExplorerCore |
| `VL(x):` | source that applies only in virtual location *x*; it overrides the generic source there | the location provider in ExplorerModel |

### C.0.3 Cost tiers and loading policy (VIEWS-G271, VIEWS-G272, VIEWS-G273, VIEWS-G274)

| Tier | Meaning | Loading |
|---|---|---|
| **T0** | Part of the bulk enumeration batch (name, type, sizes, dates, flags, ids, mode, uid/gid, link count) | eager, every item |
| **T1** | Computed in memory from T0 (UTType, type description, kind, extension) | eager, every item |
| **T2** | One cheap per-item read (xattr, readlink, bundle `Info.plist`, ubiquitous keys) | visible rows (+1 screen prefetch on local volumes); on network volumes visible rows only and only while the column or badge is shown |
| **T3** | Content-derived (ImageIO, AVFoundation, PDFKit, OOXML, Spotlight, Git, folder walks) | visible rows only; on network volumes after a 150 ms scroll pause, concurrency 2 per volume; never on dataless (cloud-only) files except through provider thumbnails |

Sorting, grouping or filtering by a T2/T3 property loads it for **all** items first, with "Reading details for N items…" in the status bar; on network volumes with more than 1,000 items the app asks first (VIEWS-G272). Filter popovers show "Computing filters…" while values load (VIEW-060). Values are cached per (volume, file id or path, modification date, size) and invalidated by change events.

### C.0.4 Pane section codes

| Code | Details pane section (PANE-071) | Code | Properties ▸ Details heading (PANE-127) |
|---|---|---|---|
| `Hdr` | Header: thumbnail, name, subtitle "type · size" | `Desc` | Description / Beschreibung |
| `Gen` | General / Allgemein | `Orig` | Origin / Ursprung |
| `Cnt` | Content / Inhalt | `Cont` | Content / Inhalt |
| `Org` | Origin / Ursprung | `Img` | Image / Bild |
| `Cam` | Camera / Kamera | `Cam` | Camera / Kamera |
| `Med` | Media / Medien | `AdvP` | Advanced photo / Erweitertes Foto |
| `Shr` | Sharing and sync / Teilen und Synchronisierung | `GPS` | GPS / GPS |
| `Act` | Activity / Aktivität (PANE-072) | `Med` | Media / Medien |
| `Git` | Git (DEV-124) | `Aud` | Audio / Audio |
| `Vol` | Volume / Volume (PANE-078) | `Vid` | Video / Video |
| `Trs` | Trash item / Papierkorbobjekt (PANE-079) | `File` | File / Datei |
| `Net` | Network / Netzwerk (PANE-079, DEVICES-G1) | `Mac` | macOS (MacExplorer extra heading) |
| | | `Spot` | More (Spotlight) / Weitere (Spotlight): every other `kMDItem*` attribute present, raw (PANE-127) |

### C.0.5 Scope of a property

Each group heading in C.1 names the locations whose items can carry the group's properties. *Choose Details* (VIEW-022, CMD-286) lists every descriptor with `inChooseDetails == true` whose scope includes the current location, sorted alphabetically by localized title, checked columns on top in their current order, Name checked and disabled, with a search field and "Width of selected column (in points):". The header context menu (VIEW-021, CMD-285) lists the template's common columns (C.2.3), then "More…".

---

## C.1 Property table

### C.1.1 Name, type and identity — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `name` | Name | Name | string | T0 `attr:` name through the display codec (`:` shown as `/`, NAV-G002); extension hidden only when `view.showFileNameExtensions` is off (default on, D-08; VIEW-084/VIEW-108); `URL:localizedNameKey` only for localized system folders, `.localized` bundles and apps (never on network volumes); VL(Trash): original name (`TRASH:` ledger → `ptbN`); VL(This Mac): volume name; VL(Network): host/share name; VL(archive): entry name; VL(libraries): library name | 250 L | ↑GF | ALPHA | `name` / `name` · System.ItemNameDisplay | Rename (F2, OPS rename rules); volumes: rename the volume label (DEV-016); archive entries: ZIP only (DEV-082) | Hdr · File | VIEW-021, VIEW-024, VIEW-028, VIEW-043, VIEW-053, VIEW-061, SRCH-049, NAV-G002 |
| `fileName` | Filename | Dateiname | string | T0 on-disk name with extension (display codec, extension never hidden) | 250 L | ↑GF | ALPHA | `filename`, `file` / `dateiname` · System.FileName | — (use `name`) | — · File | VIEW-023, SRCH-049 |
| `extension` | File extension | Dateierweiterung | string | T1 `pathExtension`, shown with the leading dot (".pdf"); blank for folders; packages show theirs (".app") | 90 L | ↑GF | DIST | `ext`, `fileext` / `erweiterung`, `ext` · System.FileExtension | — | — · File | VIEW-023, SRCH-050 |
| `type` | Type (title variant "Item type" in Trash and in PD File) | Typ (Variante „Objekttyp“, D-12; Windows: „Elementtyp“) | string | T1 `URL:localizedTypeDescriptionKey`, cached per UTType; folders: the system string ("Folder" / "Ordner"); dynamic or unknown UTType: "<EXT> File" / "<EXT>-Datei"; no extension: "File" / "Datei"; VL(This Mac): "Internal Disk", "External Disk", "Disk Image", "Network Volume", "Optical Disc" (PANE-144); VL(network host): "Shared Folder" / "Freigegebener Ordner", "Printer" / "Drucker" | 140 L | ↑GF | TYPE | `type` / `typ` · System.ItemTypeText | — | Hdr, Gen · File | VIEW-027, VIEW-056, VIEW-064, SRCH-050, PANE-109 |
| `kind` | Kind | Art | enum (multi) | T1 KindMap over UTType conformance (SRCH-051 table 16.2): Calendar, Communication, Contact, Document, E-mail, Feed, Folder, Game, Instant Message, Journal, Link, Movie, Music, Note, Picture, Playlist, Program, Recorded TV, Saved Search, Task, Video, Web History, Unknown | 100 L | ↑GF | KIND | `kind` / `art` · System.Kind | — | — · File | SRCH-051, SRCH-076 |
| `perceivedType` | Perceived type | Wahrgenommener Typ* | enum | T1 UTType conformance: Image, Audio, Video, Text, Compressed, Document, Application, Unspecified | 100 L | ↑GF | DIST | (derived) · System.PerceivedType | — | — | VIEW-023 |
| `contentType` | Content type | Inhaltstyp* | string | T1 `UTType.preferredMIMEType` ("image/jpeg") | 120 L | ↑GF | DIST | (derived) · System.ContentType | — | — · Cont | PANE-127 |
| `uti` | Uniform Type Identifier (Mac) | Uniform Type Identifier | string | T1 UTType identifier from the extension; extensionless files T2 `URL:contentTypeKey` | 180 L | ↑GF | DIST | `uti` / `uti` (ext.) | — | — · Mac | VIEW-023 |

### C.1.2 Size, dates and counts — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `size` | Size | Größe | size | T0 logical total size (`attr:ATTR_FILE_TOTALSIZE` ≙ `URL:totalFileSizeKey`, data + resource fork, like Finder, D-03); packages: recursive sum, T3 async (VIEW-029); folders: `nil` (blank) unless *Calculate folder sizes* is on (VIEWS-G252), then recursive via `FolderSizeCalculator`; dataless cloud files: their logical size; VL(Trash): ledger size recorded at deletion (folders included, like the Windows Recycle Bin) → computed; VL(archive): uncompressed entry size | 90 R | ↓GF | SIZE | `size` / `größe`, `groesse` · System.Size (Spotlight backend: `kMDItemFSSize`, which can differ for files with resource forks; documented) | — | Hdr, Gen · File; PG Size | VIEW-027, VIEW-029, VIEW-055, VIEW-063, SRCH-052, SRCH-077, PANE-102, PANE-112 |
| `sizeOnDisk` | Size on disk (Mac column; Windows shows it only in Properties) | Größe auf Datenträger | size | T0 `attr:ATTR_FILE_ALLOCSIZE` ≙ `URL:totalFileAllocatedSizeKey` (D-03); packages and calculated folders recursive; dataless files ≈ 0 | 90 R | ↓GF | SIZE | (derived) | — | — · File; PG Size on disk | PANE-112, VIEW-023 |
| `dateModified` | Date modified | Änderungsdatum | date | T0 `attr:ATTR_CMN_MODTIME` ≙ `URL:contentModificationDateKey`; VL(archive): entry mtime | 130 L | ↓GF | DATE | `datemodified`, `modified` / `änderungsdatum`, `geändert` · System.DateModified | P2 Mac extra: Properties ▸ General (`contentModificationDate` is settable) | Gen · File; PG Modified | VIEW-027, VIEW-054, VIEW-058, VIEW-062, SRCH-053, SRCH-075, PANE-113 |
| `dateCreated` | Date created | Erstelldatum | date | T0 `attr:ATTR_CMN_CRTIME` ≙ `URL:creationDateKey` | 130 L | ↓GF | DATE | `datecreated`, `created` / `erstelldatum`, `erstellt` · System.DateCreated | P2 Mac extra: Properties ▸ General | Gen · File; PG Created | PANE-113, SRCH-053, VIEW-171 |
| `dateAccessed` | Date accessed | Zugriffsdatum (as Appendix A `sort.byDateAccessed` / `group.byDateAccessed`; Windows: „Letzter Zugriff“) | date | T0 `attr:ATTR_CMN_ACCTIME` ≙ `URL:contentAccessDateKey` (APFS updates it lazily); VL(Home Recent, Favorites): the recent-use date = newer of `MD:kMDItemLastUsedDate` and MacExplorer's own open record (`REC:`) | 130 L | ↓GF | DATE | `dateaccessed`, `accessed` / `zugriffsdatum`, `letzterzugriff` · System.DateAccessed (D-23: crawled scopes match the file access time, Spotlight scopes compile to `kMDItemLastUsedDate`, SRCH-053; documented difference) | — | — · File; PG Accessed | PANE-046, PANE-113, SRCH-053 |
| `dateAdded` | Date added (Mac) | Hinzugefügt am | date | T0 `attr:ATTR_CMN_ADDEDTIME` ≙ `URL:addedToDirectoryDateKey`; `MD:kMDItemDateAdded` for the Spotlight backend | 130 L | ↓GF | DATE | `dateadded` / `hinzugefügt` (ext.) | — | — · Mac; PG More dates | VIEW-023, VIEW-058, VIEW-211, SRCH-053 |
| `dateLastOpened` | Date last opened (Mac) | Zuletzt geöffnet | date | T3 `MD:kMDItemLastUsedDate` (blank on non-indexed and network volumes, VIEWS-G273); VL(Home Recent): same value as `dateAccessed` | 130 L | ↓GF | DATE | `lastopened` / `zuletztgeöffnet` (ext.) | — | Act · Mac; PG More dates | VIEW-023, PANE-046, PANE-072, PANE-113 |
| `dateAttributesChanged` | Date attributes changed (Mac) | Attribute geändert am* | date | T0 `attr:ATTR_CMN_CHGTIME` ≙ `URL:attributeModificationDateKey` | 130 L | ↓GF | DATE | (derived) | — | — · Mac; PG More dates | PANE-113 |
| `date` | Date | Datum | date | CMP: images → `dateTaken`; videos → `mediaCreated`; mail files → `dateSent`; everything else → `dateModified`. Missing primary: images and videos fall back to `dateCreated`, others to `dateModified` (PANE-062, SRCH-053) | 130 L | ↓GF | DATE, MONTH, DAY | `date` / `datum` · System.ItemDate | — (edit the underlying property) | — | VIEW-020, SRCH-053, PANE-062, DEV-110 |
| `itemCount` | Items (Mac) | Objekte | number | T3 folders only: `attr:ATTR_DIR_ENTRYCOUNT` on APFS when hidden items are shown, otherwise names counted with `getattrlistbulk` within 200 ms ("More than N"); "—" inside dataless folders; off on network volumes (VIEWS-G273) | 70 R | ↓GF | DIST | (derived) | — | Gen · —; PG Contains | VIEWS-G242, VIEWS-G274, PANE-077, PANE-135 |

### C.1.3 Location and path — scope: all item locations (`location` only on Home)

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `folder` | Folder | Ordner | string | CMP parent display name + " (" + grandparent path abbreviated with `~` + ")" — "Invoices (~/Documents)", "Downloads (~)"; tooltip: full POSIX path; VL(archive search): path inside the archive | 220 L | ↑GF | DIST | — (the keyword `folder:` targets `folderPath`) · System.ItemFolderPathDisplayNarrow | — | — | SRCH-023, SEARCH-G008 |
| `folderName` | Folder name | Ordnername | string | CMP parent display name | 150 L | ↑GF | DIST | `foldername` / `ordnername` · System.ItemFolderNameDisplay | — | — | VIEW-023, SRCH-063 |
| `folderPath` | Folder path (title variant "Location" in the details pane and PG) | Ordnerpfad (Variante „Ort“) | string | CMP parent POSIX path (NAV-G003; colon form, no `~`) | 250 L | ↑GF | DIST | `folder`, `under`, `in`, `folderpath` / `ordner`, `ordnerpfad` · System.ItemFolderPathDisplay (name-contains semantics, SRCH-063) | — | Gen (clickable path) · File; PG Location | SRCH-063, NAV-G003, PANE-071, PANE-111 |
| `path` | Path | Pfad | string | CMP full POSIX path (NAV-G003) | 300 L | ↑–– | — | `path` / `pfad` (an absolute path compiles to a scope restriction) · System.ItemPathDisplay | — | — | SRCH-023, SRCH-063, NAV-G003 |
| `location` | Location | Speicherort | string | VL(Home Recent, Favorites, Shared, Quick access tiles): parent folder path abbreviated with `~`; tooltip: full POSIX path | 250 L | ↑GF | DIST | — | — | — | PANE-045, PANE-046, SRCH-023 |
| `computer` | Computer | Computer | string | CMP local volumes: computer name (`SCDynamicStoreCopyComputerName`) + " (this Mac)" / " (dieser Mac)"; network volumes: server host from `URL:volumeURLForRemountingKey` | 150 L | ↑GF | DIST | (derived) · System.ComputerName | — | — · File | PANE-127 |

### C.1.4 Attributes, ownership, links and origin — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `attributes` | Attributes | Attribute | string | T0 flag letters in the fixed order L H C D A S (L locked `UF_IMMUTABLE`, H hidden `UF_HIDDEN` or dot name, C compressed `UF_COMPRESSED`, D dataless `SF_DATALESS`, A alias, S symlink), then T2 Q X P E (Q quarantined, X has extended attributes, P pinned File Provider item, E excluded from backup); legend in the header tooltip | 80 L | ↑GF | DIST | `attributes` / `attribute` · System.FileAttributes (letters differ, DEV-172) | Through Properties ▸ General (Read-only (Locked), Hidden) and Advanced Attributes (Compressed) | — · File | DEV-163, DEV-164, DEV-166, DEV-172, PANE-114 |
| `owner` | Owner | Besitzer | string | T0 uid → account name (`getpwuid`, cached); unknown uid shown as the number | 120 L | ↑GF | DIST | `owner` / `besitzer` · System.FileOwner | Properties ▸ Security (change owner; administrator) | — · File; PS | SRCH-060, VIEW-023, PANE-122 |
| `group` | Group (Mac) | Gruppe | string | T0 gid → group name (`getgrgid`, cached) | 100 L | ↑GF | DIST | (derived) | Properties ▸ Security | — ; PS | DEV-157 |
| `permissions` | Permissions (Mac) | Berechtigungen | string | T0 mode as "rw-r--r--"; "+" appended when an ACL exists (T2 probe) | 100 L | ↑GF | DIST | (derived) | Properties ▸ Security | — ; PS | DEV-157, PANE-120 |
| `linkTarget` | Link target | Linkziel | string | T2 symlink `readlink` (POSIX form); alias: bookmark resolution with `.withoutUI` and `.withoutMounting`, local volumes only by default (VIEWS-G271 rule 5) | 250 L | ↑–– | — | (derived) · System.Link.TargetParsingPath | Properties ▸ Alias ("Change Target…", PANE-154) | Gen · File | DEV-176, DEV-177, DEV-179, PANE-154 |
| `linkStatus` | Link status | Linkstatus | enum | T2 aliases and symlinks: blank when the target resolves, "Broken" / "Unterbrochen*" otherwise; local volumes only by default | 90 L | ↑GF | DIST | (derived) · System.Link.Status | — | Gen · File | VIEW-164, DEV-178 |
| `hardLinkCount` | Hard links (Mac) | Harte Links* | number | T0 link count; blank when 1 | 70 R | ↓GF | DIST | (derived) | — | — ; PG Links | DEV-179 |
| `url` | URL | URL | string | T2 `.url` (INI `URL=`), `.webloc` / `.inetloc` (plist key `URL`) | 250 L | ↑GF | DIST | `url` / `url` · System.Link.TargetUrl | — | Gen · File | DEV-180, PANE-158 |
| `whereFrom` | Where from (Mac) | Woher* | list | T3 `MD:kMDItemWhereFroms` → `xattr:com.apple.metadata:kMDItemWhereFroms` (binary plist; works on non-indexed volumes) | 250 L | ↑GF | DIST (host of the first URL) | `wherefrom` / `woher` (ext.) | Remove only (Remove Properties, PANE-129) | Org · Mac; PG Downloaded from | VIEW-023, VIEW-164, DEV-169, PANE-119 |
| `dateDownloaded` | Date downloaded (Mac) | Downloaddatum* | date | T3 `MD:kMDItemDownloadedDate` → quarantine timestamp (`URL:quarantinePropertiesKey` `LSQuarantineTimeStamp`) | 130 L | ↓GF | DATE | (derived) | Remove only (PANE-129) | Act · Mac | PANE-072, DEV-169 |
| `useCount` | Times opened (Mac) | Anzahl Öffnungen* | number | T3 `MD:kMDItemUseCount` | 70 R | ↓GF | DIST | (derived) | — | Act · Mac | PANE-046 |

### C.1.5 Description — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `title` | Title | Titel | string | T3 `MD:kMDItemTitle` → `PDF:` `.titleAttribute` → `OOXML:` `dc:title` → `AV:` common title (ID3 TIT2, iTunes ©nam) → `IIO:` XMP `dc:title` / IPTC ObjectName | 180 L | ↑GF | DIST | `title` / `titel` · System.Title | PDF (PDFKit `documentAttributes`), images (ImageIO XMP, lossless for JPEG), M4A (AVFoundation passthrough export); P2: OOXML (`core.xml`, own ZIP rewriter), MP3 (own ID3v2.4 writer), FLAC (own Vorbis comment writer) (D-26) | Cnt · Desc | VIEW-021, VIEW-023, SRCH-060, PANE-075, PANE-127, PANE-128 |
| `subject` | Subject | Betreff | string | T3 `MD:kMDItemSubject` → `MD:kMDItemHeadline` → `PDF:` `.subjectAttribute` → `OOXML:` `dc:subject`; mail files: message subject (`MAIL:`) | 180 L | ↑GF | DIST | `subject`, `about` / `betreff` · System.Subject | PDF (PDFKit, with the `title` writer); P2: OOXML (D-26) | Cnt · Desc | SRCH-060, PANE-075 |
| `rating` | Rating | Bewertung | rating | T3 `MD:kMDItemStarRating` → `IIO:` XMP `xmp:Rating` → XMP `MicrosoftPhoto:Rating` (1–99, mapped per C.3.4) → `xattr:com.apple.metadata:kMDItemStarRating` → `AV:` ID3 POPM (1–31 → 1, 32–95 → 2, 96–159 → 3, 160–223 → 4, 224–255 → 5) | 90 L | ↓GF | STAR | `rating` / `bewertung` · System.Rating (0–5 stars and the Windows 1–99 scale accepted, SRCH-058) | Images: ImageIO XMP `xmp:Rating` + `MicrosoftPhoto:Rating` (metadata rewrite, lossless for JPEG); other files: xattr (binary plist Int) (D-26) | Gen (5-star control) · Desc | VIEW-023, VIEW-027, VIEW-056, SRCH-058, PANE-075 |
| `tags` | Tags | Tags | list | T2 Finder tags `URL:tagNamesKey` (xattr `com.apple.metadata:_kMDItemUserTags`; label-only files synthesize the color name, SEARCH-G013); colors and catalog spelling from the tag registry (`TagRegistryStore` in ExplorerStores, D-30; MAC-G022). The Windows "Tags" column maps here in all default column sets; embedded document keywords are the separate `keywords` property (D-24) | 140 L | ↑GF | MULTI | `tag`, `tags` / `tag`, `tags`, `markierung`, `markierungen` · System.Keywords → matches `tags` ∪ `keywords` (SRCH-057) | `NSURL.setResourceValue(_:forKey: .tagNamesKey)` with autocomplete from the Spotlight value list (D-26) | Gen (token field) · Desc; PG Tags | VIEW-210, SRCH-057, SEARCH-G013, SEARCH-G017, MAC-G022, PANE-075 |
| `keywords` | Keywords | Schlüsselwörter | list | T3 `MD:kMDItemKeywords` → `IIO:` IPTC Keywords / XMP `dc:subject` → `PDF:` `.keywordsAttribute` → `OOXML:` `cp:keywords` | 140 L | ↑GF | MULTI | `keywords` / `schlüsselwörter` (same union as `tags:`, SRCH-057, D-24) · System.Keywords | PDF (PDFKit), images (ImageIO IPTC + XMP, lossless for JPEG); P2: OOXML (D-26) | — · Desc | VIEW-023, SRCH-057, PANE-075 |
| `categories` | Categories | Kategorien | list | T3 `OOXML:` `cp:category` (split on ";" and ",") | 140 L | ↑GF | MULTI | `category` / `kategorie` · System.Category (Spotlight backend compiles to `kMDItemKeywords`, SRCH-060) | P2: OOXML (D-26) | — · Desc | VIEW-021, VIEW-023, SRCH-060 |
| `comments` | Comments | Kommentare | string | T2 Finder comment (`xattr:com.apple.metadata:kMDItemFinderComment`, `MD:kMDItemFinderComment`) → read-only embedded comment (`MD:kMDItemComment`, `OOXML:` `dc:description`, `IIO:` EXIF UserComment / XMP `exif:UserComment`, `AV:` ID3 COMM / iTunes ©cmt); VL(network host): share comment from `smbutil view` | 200 L | ↑GF | DIST | `comment`, `comments` / `kommentar`, `kommentare` · System.Comment | Writes the Finder comment (D-25, D-26): xattr + optional Finder Apple Event so Finder's Get Info shows it (Automation consent); the embedded comment stays read-only | Gen · Desc; PG Comments | VIEW-023, SRCH-060, PANE-075, PANE-119 |

### C.1.6 Origin (documents) — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `authors` | Authors | Autoren | list | T3 `MD:kMDItemAuthors` → `PDF:` `.authorAttribute` → `OOXML:` `dc:creator` → `NSAttributedString` document attribute `.author` (RTF, DOC, ODT) → `IIO:` XMP `dc:creator`; audio uses `artist` | 150 L | ↑GF | MULTI | `author`, `authors`, `by` / `autor`, `autoren`, `von` · System.Author (`by:` also matches `artist`, open issue 18) | PDF (PDFKit), images (ImageIO XMP `dc:creator`, lossless for JPEG); P2: OOXML (D-26) | Org · Orig | VIEW-021, VIEW-023, SRCH-056, PANE-075 |
| `lastSavedBy` | Last saved by | Zuletzt gespeichert von | string | T3 `OOXML:` `cp:lastModifiedBy` → first of `MD:kMDItemEditors` | 150 L | ↑GF | DIST | `lastsavedby` / (derived) · System.Document.LastAuthor | — | Org · Orig | SRCH-060, PANE-127 |
| `revisionNumber` | Revision number | Revisionsnummer | string | T3 `OOXML:` `cp:revision` | 80 R | ↓GF | DIST | `revisionnumber` / (derived) · System.Document.RevisionNumber | — | — · Orig | SRCH-060, PANE-127 |
| `version` | Version (title variant "Version number" in PD Orig) | Version (Variante „Versionsnummer“) | string | T2 bundles: `BNDL:` `CFBundleShortVersionString`; T3 documents: `MD:kMDItemVersion` → `OOXML:` `cp:version` | 90 L | ↓GF | DIST | `version` / `version` · System.Document.Version | — | Gen (apps) · Orig | VIEW-023, PANE-119, PANE-127 |
| `programName` | Program name | Programmname | string | T3 `MD:kMDItemCreator` → `PDF:` Creator → `OOXML:` app.xml `Application` → first of `MD:kMDItemEncodingApplications` | 150 L | ↑GF | DIST | (derived) · System.ApplicationName | — | Org · Orig | VIEW-023, PANE-127 |
| `company` | Company | Firma | string | T3 `MD:kMDItemOrganizations` → `OOXML:` app.xml `Company` | 150 L | ↑GF | DIST | `company` / `firma` · System.Company | — | — · Orig | SRCH-060, VIEW-023 |
| `manager` | Manager | Manager | string | T3 `OOXML:` app.xml `Manager` | 150 L | ↑GF | DIST | `documentmanager`, `manager` / `manager` · System.Document.Manager | — | — · Orig | SRCH-060, PANE-127 |
| `contentCreated` | Content created | Inhalt erstellt | date | T3 `PDF:` CreationDate → `OOXML:` `dcterms:created` → `MD:kMDItemContentCreationDate` (non-media documents only) | 130 L | ↓GF | DATE | (derived) · System.Document.DateCreated | — | Org · Orig | PANE-127 |
| `dateLastSaved` | Date last saved | Letzte Speicherung | date | T3 `PDF:` ModDate → `OOXML:` `dcterms:modified` → `MD:kMDItemContentModificationDate` | 130 L | ↓GF | DATE | (derived) · System.Document.DateSaved | — | Org · Orig | PANE-127 |
| `lastPrinted` | Last printed | Zuletzt gedruckt | date | T3 `OOXML:` `cp:lastPrinted` | 130 L | ↓GF | DATE | `datelastprinted` / (derived) · System.Document.DatePrinted | — | — · Orig | PANE-127, SRCH-053 |
| `totalEditingTime` | Total editing time | Gesamtbearbeitungszeit | duration | T3 `OOXML:` app.xml `TotalTime` (minutes × 60) | 90 R | ↓GF | DUR | (derived) · System.Document.TotalEditingTime | — | — · Orig | PANE-127 |
| `copyright` | Copyright | Copyright | string | T2 bundles: `BNDL:` `NSHumanReadableCopyright`; T3 `MD:kMDItemCopyright` → `IIO:` TIFF/EXIF Copyright, XMP `dc:rights` → `AV:` ID3 TCOP / iTunes cprt | 180 L | ↑GF | DIST | `copyright` / `copyright` · System.Copyright | — | Gen (apps) · Orig (documents, images), Med (audio) | VIEW-023, PANE-119, PANE-127 |

### C.1.7 Content (documents) — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `contentStatus` | Content status | Inhaltsstatus | string | T3 `OOXML:` `cp:contentStatus` | 100 L | ↑GF | DIST | (derived) · System.ContentStatus | — | — · Cont | PANE-127 |
| `language` | Language | Sprache | list | T3 `MD:kMDItemLanguages` → `OOXML:` `dc:language` → `AV:` ID3 TLAN; values shown as `Locale.current.localizedString(forIdentifier:)` | 100 L | ↑GF | MULTI | (derived) · System.Language | — | — · Cont | VIEW-023 |
| `pages` | Pages | Seiten | number | T3 `MD:kMDItemNumberOfPages` → `PDF:` `pageCount` → `OOXML:` app.xml `Pages` | 70 R | ↓GF | DIST | `pages` / `seiten` · System.Document.PageCount | — | Cnt · Cont | VIEW-023, SRCH-060, PANE-071 |
| `wordCount` | Word count | Wortanzahl | number | T3 `OOXML:` app.xml `Words` (Word documents only; no macOS source for other formats) | 80 R | ↓GF | DIST | `wordcount` / `wortanzahl` · System.Document.WordCount | — | Cnt · Cont | VIEW-023, SRCH-060 |
| `characterCount` | Character count | Zeichenanzahl | number | T3 `OOXML:` app.xml `Characters` | 80 R | ↓GF | DIST | (derived) · System.Document.CharacterCount | — | — · Cont | PANE-127 |
| `lineCount` | Line count | Zeilenanzahl | number | T3 `OOXML:` app.xml `Lines` | 80 R | ↓GF | DIST | (derived) · System.Document.LineCount | — | — · Cont | PANE-127 |
| `paragraphCount` | Paragraph count | Absatzanzahl | number | T3 `OOXML:` app.xml `Paragraphs` | 80 R | ↓GF | DIST | (derived) · System.Document.ParagraphCount | — | — · Cont | PANE-127 |
| `template` | Template | Vorlage | string | T3 `OOXML:` app.xml `Template` | 150 L | ↑GF | DIST | (derived) · System.Document.Template | — | — · Cont | PANE-127 |
| `slideCount` | Slide count | Folienanzahl | number | T3 `OOXML:` app.xml `Slides` → `MD:kMDItemNumberOfPages` (presentations) | 70 R | ↓GF | DIST | `slidecount` / `folienanzahl` · System.Presentation.SlideCount | — | Cnt · Cont | SRCH-060 |
| `hiddenSlideCount` | Hidden slide count | Anzahl ausgeblendeter Folien* | number | T3 `OOXML:` app.xml `HiddenSlides` | 70 R | ↓GF | DIST | (derived) · System.Presentation.HiddenSlideCount | — | — · Cont | PANE-127 |
| `noteCount` | Note count | Anzahl Notizen* | number | T3 `OOXML:` app.xml `Notes` | 70 R | ↓GF | DIST | (derived) · System.Presentation.NoteCount | — | — · Cont | PANE-127 |
| `multimediaClipCount` | Multimedia clip count | Anzahl Multimediaclips* | number | T3 `OOXML:` app.xml `MMClips` | 70 R | ↓GF | DIST | (derived) · System.Presentation.MMClipCount | — | — · Cont | PANE-127 |
| `presentationFormat` | Presentation format | Präsentationsformat* | string | T3 `OOXML:` app.xml `PresentationFormat` | 110 L | ↑GF | DIST | (derived) · System.Document.PresentationFormat | — | — · Cont | PANE-127 |
| `scale` | Scale | Skalieren* | bool | T3 `OOXML:` app.xml `ScaleCrop` | 60 L | ↑GF | BOOL | (derived) · System.Document.Scale (verify) | — | — · Cont | PANE-127 |
| `linksDirty` | Links dirty | Verknüpfungen geändert* | bool | T3 `OOXML:` app.xml `LinksUpToDate`, inverted | 60 L | ↑GF | BOOL | (derived) · System.Document.LinksDirty | — | — · Cont | PANE-127 |
| `encoding` | Encoding (Mac) | Codierung | string | T2 `xattr:com.apple.TextEncoding` → T3 `TextEncodingDetector` over the first 64 KB of `public.text` files (pure ExplorerCore helper shared with the text preview, PANE-083) | 110 L | ↑GF | DIST | `encoding` / `codierung` (ext.) | — | Cnt · Mac | PANE-083 |

### C.1.8 Image — scope: all item locations

All image values are read with `kCGImageSourceShouldCache: false` and never from dataless files (VIEWS-G274).

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `dimensions` | Dimensions | Abmessungen | string (width × height) | T3 `MD:kMDItemPixelWidth`/`kMDItemPixelHeight` → `IIO:` `PixelWidth`/`PixelHeight` (swapped for EXIF orientations 5–8); videos: `AV:` natural size after `preferredTransform` | 100 L | ↓GF | DIST | `dimensions` / `abmessungen` (values "1920x1080", "8X10") · System.Image.Dimensions | — | Hdr, Cnt · Img | VIEW-023, VIEWS-G242, SRCH-061, PANE-127 |
| `width` | Width | Breite | number (px) | T3 same sources, horizontal | 80 R | ↓GF | DIST | `width` / `breite` · System.Image.HorizontalSize | — | — · Img | VIEW-023, SRCH-061 |
| `height` | Height | Höhe | number (px) | T3 same sources, vertical | 80 R | ↓GF | DIST | `height` / `höhe` · System.Image.VerticalSize | — | — · Img | VIEW-023, SRCH-061 |
| `horizontalResolution` | Horizontal resolution | Horizontale Auflösung | number (dpi) | T3 `MD:kMDItemResolutionWidthDPI` → `IIO:` `DPIWidth` | 80 R | ↓GF | DIST | (derived) · System.Image.HorizontalResolution | — | — · Img | VIEW-023, PANE-127 |
| `verticalResolution` | Vertical resolution | Vertikale Auflösung | number (dpi) | T3 `MD:kMDItemResolutionHeightDPI` → `IIO:` `DPIHeight` | 80 R | ↓GF | DIST | (derived) · System.Image.VerticalResolution | — | — · Img | VIEW-023, PANE-127 |
| `bitDepth` | Bit depth | Farbtiefe* | number | T3 `IIO:` `Depth` × samples per pixel (color model components + alpha) → `MD:kMDItemBitsPerSample` | 70 R | ↓GF | DIST | (derived) · System.Image.BitDepth | — | — · Img | VIEW-023, PANE-127 |
| `colorRepresentation` | Color representation | Farbdarstellung | string | T3 `IIO:` `ProfileName` → `MD:kMDItemProfileName` → EXIF ColorSpace (1 "sRGB", 0xFFFF "Uncalibrated" / "Nicht kalibriert") → `IIO:` `ColorModel` | 120 L | ↑GF | DIST | (derived) · System.Image.ColorSpace | — | — · Img | PANE-127 |
| `compression` | Compression | Komprimierung | enum | T3 `IIO:` TIFF `Compression`; otherwise the codec implied by the UTType ("JPEG", "HEIC", "PNG (Deflate)", "LZW", "Uncompressed" / "Unkomprimiert") | 100 L | ↑GF | DIST | (derived) · System.Image.Compression | — | — · Img | PANE-127 |
| `resolutionUnit` | Resolution unit | Auflösungseinheit | enum | T3 `IIO:` TIFF `ResolutionUnit` (2 "Inch" / "Zoll", 3 "Centimeter" / "Zentimeter") | 80 L | ↑GF | DIST | (derived) · System.Image.ResolutionUnit | — | — · Img | PANE-127 |
| `compressedBitsPerPixel` | Compressed bits/pixel | Komprimierte Bits/Pixel | number | T3 `IIO:` EXIF `CompressedBitsPerPixel` | 80 R | ↓GF | DIST | (derived) · System.Image.CompressedBitsPerPixel | — | — · Img | PANE-127 |
| `orientation` | Orientation | Ausrichtung | enum | T3 `IIO:` `Orientation` 1–8: Normal, Flip horizontal, Rotate 180°, Flip vertical, Transpose, Rotate 90°, Transverse, Rotate 270° (German: Normal, Horizontal gespiegelt, Um 180° gedreht, Vertikal gespiegelt, Transponiert, Um 90° gedreht, Transversal, Um 270° gedreht)* | 110 L | ↑GF | DIST | `orientation` / `ausrichtung`; values `landscape` / `querformat` and `portrait` / `hochformat` compare displayed width and height (Spotlight `kMDItemOrientation` 0/1, SRCH-061) · System.Photo.Orientation | Rotate Left / Rotate Right commands (lossless, DEV-145), not a field edit | — · Img | SRCH-061, DEV-145 |
| `imageID` | Image ID | Bild-ID | string | T3 `IIO:` EXIF `ImageUniqueID` | 150 L | ↑–– | — | (derived) · System.Image.ImageID | — | — · Img | PANE-127 |

### C.1.9 Camera — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `dateTaken` | Date taken | Aufnahmedatum | date | T3 `IIO:` EXIF `DateTimeOriginal` + `OffsetTimeOriginal` (no offset: local time) → XMP `photoshop:DateCreated`. `MD:kMDItemContentCreationDate` is used only by the Spotlight search backend, because Spotlight falls back to file dates when an image has no EXIF date | 130 L | ↓GF | DATE, MONTH, DAY | `datetaken` / `aufnahmedatum` · System.Photo.DateTaken | EXIF `DateTimeOriginal` + `OffsetTimeOriginal` (ImageIO metadata rewrite, lossless for JPEG, D-26) | Cam · Orig | VIEW-023, SRCH-053, PANE-062, PANE-075, PANE-127 |
| `cameraMaker` | Camera maker | Kamerahersteller | string | T3 `IIO:` TIFF `Make` → `MD:kMDItemAcquisitionMake` | 120 L | ↑GF | DIST | `cameramake`, `cameramaker` / `kamerahersteller` · System.Photo.CameraManufacturer | — | Cam · Cam | VIEW-023, SRCH-061 |
| `cameraModel` | Camera model | Kameramodell | string | T3 `IIO:` TIFF `Model` → `MD:kMDItemAcquisitionModel` | 140 L | ↑GF | DIST | `cameramodel` / `kameramodell` · System.Photo.CameraModel | — | Cam · Cam | VIEW-023, SRCH-061 |
| `fStop` | F-stop | Blendenzahl | number | T3 `IIO:` EXIF `FNumber` → `MD:kMDItemFNumber` | 70 R | ↓GF | DIST | `fstop` / `blendenzahl` · System.Photo.FNumber | — | Cam · Cam | VIEW-023, SRCH-061 |
| `exposureTime` | Exposure time | Belichtungszeit | number (s) | T3 `IIO:` EXIF `ExposureTime` → `MD:kMDItemExposureTimeSeconds` | 90 R | ↓GF | DIST | (derived) · System.Photo.ExposureTime | — | Cam · Cam | VIEW-023 |
| `isoSpeed` | ISO speed | ISO-Filmempfindlichkeit | number | T3 `IIO:` EXIF `ISOSpeedRatings` (first) → `MD:kMDItemISOSpeed` | 80 R | ↓GF | DIST | `iso` / `iso` · System.Photo.ISOSpeed | — | Cam · Cam | VIEW-023, SRCH-061 |
| `exposureBias` | Exposure bias | Belichtungskorrektur | number (EV) | T3 `IIO:` EXIF `ExposureBiasValue` | 80 R | ↓GF | DIST | (derived) · System.Photo.ExposureBias | — | — · Cam | PANE-127 |
| `focalLength` | Focal length | Brennweite | number (mm) | T3 `IIO:` EXIF `FocalLength` → `MD:kMDItemFocalLength` | 80 R | ↓GF | DIST | (derived) · System.Photo.FocalLength | — | Cam · Cam | VIEW-023 |
| `focalLength35mm` | 35mm focal length | 35mm-Brennweite | number (mm) | T3 `IIO:` EXIF `FocalLenIn35mmFilm` → `MD:kMDItemFocalLength35mm` | 80 R | ↓GF | DIST | (derived) · System.Photo.FocalLengthInFilm | — | — · Cam | PANE-127 |
| `maxAperture` | Max aperture | Max. Blende | number | T3 `IIO:` EXIF `MaxApertureValue` (APEX v → f-number 2^(v/2)) → `MD:kMDItemMaxAperture` | 80 R | ↓GF | DIST | (derived) · System.Photo.MaxAperture | — | — · Cam | PANE-127 |
| `meteringMode` | Metering mode | Messmodus | enum | T3 `IIO:` EXIF `MeteringMode`: Unknown, Average, Center Weighted Average, Spot, Multi Spot, Pattern, Partial, Other → `MD:kMDItemMeteringMode` | 130 L | ↑GF | DIST | (derived) · System.Photo.MeteringMode | — | — · Cam | PANE-127 |
| `subjectDistance` | Subject distance | Objektabstand | number (m) | T3 `IIO:` EXIF `SubjectDistance` | 80 R | ↓GF | DIST | (derived) · System.Photo.SubjectDistance | — | — · Cam | PANE-127 |
| `flashMode` | Flash mode | Blitzmodus | enum | T3 `IIO:` EXIF `Flash` bit field decoded to the Windows texts ("No flash", "Flash", "No flash, compulsory", "Flash, auto, red-eye", …) → `MD:kMDItemFlashOnOff` | 150 L | ↑GF | DIST | `flash` / `blitz` (`flash:on`/`off`) · System.Photo.Flash | — | — · Cam | SRCH-061, PANE-127 |
| `flashEnergy` | Flash energy | Blitzenergie | number (BCPS) | T3 `IIO:` EXIF `FlashEnergy` | 80 R | ↓GF | DIST | (derived) · System.Photo.FlashEnergy | — | — · Cam | PANE-127 |

### C.1.10 Advanced photo — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `lensMaker` | Lens maker | Objektivhersteller | string | T3 `IIO:` EXIF `LensMake` | 120 L | ↑GF | DIST | (derived) · System.Photo.LensManufacturer | — | — · AdvP | PANE-127 |
| `lensModel` | Lens model | Objektivmodell | string | T3 `IIO:` EXIF `LensModel` → `MD:kMDItemLensModel` | 160 L | ↑GF | DIST | (derived) · System.Photo.LensModel | — | Cam · AdvP | PANE-127 |
| `cameraSerialNumber` | Camera serial number | Seriennummer der Kamera | string | T3 `IIO:` EXIF `BodySerialNumber` → ExifAux `SerialNumber` | 120 L | ↑GF | DIST | (derived) · System.Photo.CameraSerialNumber | Remove only (PANE-129) | — · AdvP | PANE-127, PANE-129 |
| `contrast` | Contrast | Kontrast | enum | T3 `IIO:` EXIF `Contrast`: Normal, Soft, Hard (Normal, Weich, Hart) | 80 L | ↑GF | DIST | (derived) · System.Photo.Contrast | — | — · AdvP | PANE-127 |
| `brightness` | Brightness | Helligkeit | number (APEX) | T3 `IIO:` EXIF `BrightnessValue` | 80 R | ↓GF | DIST | (derived) · System.Photo.Brightness | — | — · AdvP | PANE-127 |
| `lightSource` | Light source | Lichtquelle | enum | T3 `IIO:` EXIF `LightSource` (Unknown, Daylight, Fluorescent, Tungsten, Flash, Fine weather, Cloudy weather, Shade, …) | 110 L | ↑GF | DIST | (derived) · System.Photo.LightSource | — | — · AdvP | PANE-127 |
| `exposureProgram` | Exposure program | Belichtungsprogramm | enum | T3 `IIO:` EXIF `ExposureProgram` (Manual, Normal, Aperture priority, Shutter priority, Creative, Action, Portrait, Landscape) → `MD:kMDItemExposureProgram` | 120 L | ↑GF | DIST | (derived) · System.Photo.ExposureProgram | — | — · AdvP | PANE-127 |
| `saturation` | Saturation | Sättigung | enum | T3 `IIO:` EXIF `Saturation`: Normal, Low, High (Normal, Niedrig, Hoch) | 80 L | ↑GF | DIST | (derived) · System.Photo.Saturation | — | — · AdvP | PANE-127 |
| `sharpness` | Sharpness | Schärfe | enum | T3 `IIO:` EXIF `Sharpness`: Normal, Soft, Hard | 80 L | ↑GF | DIST | (derived) · System.Photo.Sharpness | — | — · AdvP | PANE-127 |
| `whiteBalance` | White balance | Weißabgleich | enum | T3 `IIO:` EXIF `WhiteBalance`: Auto, Manual (Automatisch, Manuell) → `MD:kMDItemWhiteBalance` | 90 L | ↑GF | DIST | (derived) · System.Photo.WhiteBalance | — | — · AdvP | PANE-127 |
| `photometricInterpretation` | Photometric interpretation | Photometrische Interpretation | enum | T3 `IIO:` TIFF `PhotometricInterpretation` (RGB, YCbCr, …) | 110 L | ↑GF | DIST | (derived) · System.Photo.PhotometricInterpretation | — | — · AdvP | PANE-127 |
| `digitalZoom` | Digital zoom | Digitalzoom | number | T3 `IIO:` EXIF `DigitalZoomRatio` | 70 R | ↓GF | DIST | (derived) · System.Photo.DigitalZoom | — | — · AdvP | PANE-127 |
| `exifVersion` | EXIF version | EXIF-Version | string | T3 `IIO:` EXIF `ExifVersion` ("0232") | 70 L | ↑GF | DIST | (derived) · System.Photo.EXIFVersion | — | — · AdvP | PANE-127 |

### C.1.11 GPS — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `latitude` | Latitude | Breitengrad | number (signed degrees) | T3 `IIO:` GPS `Latitude` + `LatitudeRef` → `MD:kMDItemLatitude`; videos: `AV:` QuickTime `location.ISO6709` | 120 L | ↑–– | — | (derived) · System.GPS.Latitude | Clear or set through ImageIO (PANE-128, D-26); removed by "Remove location" (PANE-129) | Cam (with "Show in Maps") · GPS | PANE-127, PANE-128, PANE-129 |
| `longitude` | Longitude | Längengrad | number (signed degrees) | T3 `IIO:` GPS `Longitude` + `LongitudeRef` → `MD:kMDItemLongitude`; videos: as above | 120 L | ↑–– | — | (derived) · System.GPS.Longitude | as `latitude` | Cam · GPS | PANE-127, PANE-128 |
| `altitude` | Altitude | Höhe (GPS)* | number (m) | T3 `IIO:` GPS `Altitude` + `AltitudeRef` → `MD:kMDItemAltitude` | 80 R | ↓–– | — | (derived: `altitude` / `gpshöhe`) · System.GPS.Altitude | as `latitude` | — · GPS | PANE-127 |

### C.1.12 Music and audio — scope: all item locations

Audio writers (`PropertyWriter`, D-26): M4A through AVFoundation (`AVAssetExportSession` passthrough with new `metadata`). P2, because no system API exists: MP3 through MacExplorer's own minimal ID3v2.4 writer and FLAC through an own Vorbis comment block writer (PANE-075). No third-party libraries such as TagLib (D-31).

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `artist` | Contributing artists | Mitwirkende Interpreten | list | T3 `MD:kMDItemAuthors` (audio) → `AV:` common artist (ID3 TPE1, iTunes ©ART, Vorbis ARTIST), split on "/" and ";" | 150 L | ↑GF | MULTI | `artist`, `by` / `interpret`, `künstler`, `von` · System.Music.Artist | Audio writers | Med · Med | VIEW-020, VIEW-023, SRCH-061, PANE-075 |
| `albumArtist` | Album artist | Albuminterpret | list | T3 `AV:` iTunes aART, ID3 TPE2, Vorbis ALBUMARTIST | 150 L | ↑GF | MULTI | `albumartist` / `albuminterpret` · System.Music.AlbumArtist | Audio writers | Med · Med | SRCH-061, PANE-127 |
| `album` | Album | Album | string | T3 `MD:kMDItemAlbum` → `AV:` common album name (ID3 TALB, iTunes ©alb) | 150 L | ↑GF | DIST | `album` / `album` · System.Music.AlbumTitle | Audio writers | Med · Med | VIEW-020, SRCH-061 |
| `year` | Year | Jahr | number | T3 `MD:kMDItemRecordingYear` → `AV:` ID3 TDRC/TYER, iTunes ©day (year part) | 60 R | ↓GF | DIST | `year` / `jahr` · System.Media.Year | Audio writers (4-digit year, validated) | Med · Med | SRCH-061, PANE-128 |
| `track` | # | Nr. | number | T3 `MD:kMDItemAudioTrackNumber` → `AV:` ID3 TRCK, iTunes trkn (the "n" of "n/m") | 40 R | ↑GF | DIST | `track` / `titelnummer` · System.Music.TrackNumber | Audio writers ("n" or "n/m", PANE-128) | Med · Med | VIEW-020, SRCH-061 |
| `genre` | Genre | Genre | list | T3 `MD:kMDItemMusicalGenre` → `AV:` ID3 TCON (numeric "(17)" mapped to ID3v1 genre names), iTunes ©gen/gnre | 110 L | ↑GF | MULTI | `genre` / `genre` · System.Music.Genre | Audio writers | Med · Med | SRCH-061 |
| `composer` | Composers | Komponisten | list | T3 `MD:kMDItemComposer` → `AV:` ID3 TCOM, iTunes ©wrt | 150 L | ↑GF | MULTI | `composer` / `komponist` · System.Music.Composer | Audio writers | — · Med | VIEW-023, SRCH-061 |
| `conductors` | Conductors | Dirigenten | list | T3 `AV:` ID3 TPE3, Vorbis CONDUCTOR | 150 L | ↑GF | MULTI | (derived) · System.Music.Conductor | Audio writers | — · Med | VIEW-023 |
| `duration` | Length | Länge | duration | T3 `MD:kMDItemDurationSeconds` → `AV:` `load(.duration)` | 80 R | ↓GF | DUR | `length`, `duration` / `länge`, `dauer` · System.Media.Duration | — | Med · Med (audio), Vid (video) | VIEW-020, VIEW-023, VIEW-027, VIEWS-G242, SRCH-061 |
| `bitRate` | Bit rate | Bitrate | number (bit/s) | T3 `MD:kMDItemAudioBitRate` → `AV:` audio track `estimatedDataRate` | 80 R | ↓GF | DIST | `bitrate`, `rate` / `bitrate` · System.Audio.EncodingBitrate | — | Med · Med (audio), Aud (video) | VIEW-023, SRCH-061 |
| `sampleRate` | Audio sample rate | Audioabtastrate | number (Hz) | T3 `MD:kMDItemAudioSampleRate` → `AV:` stream description `mSampleRate` | 90 R | ↓GF | DIST | (derived) · System.Audio.SampleRate | — | — · Aud | PANE-127 |
| `channels` | Channels | Kanäle | number | T3 `MD:kMDItemAudioChannelCount` → `AV:` `mChannelsPerFrame` | 80 L | ↓GF | DIST | (derived) · System.Audio.ChannelCount | — | — · Aud | PANE-127 |
| `audioSampleSize` | Audio sample size | Audio-Samplegröße* | number (bit) | T3 `AV:` `mBitsPerChannel` → `MD:kMDItemBitsPerSample` | 80 R | ↓GF | DIST | (derived) · System.Audio.SampleSize | — | — · Aud | PANE-127 |
| `audioFormat` | Audio format | Audioformat | string | T3 `AV:` format ID → name (AAC, MP3, ALAC, FLAC, PCM, Opus, AC-3) → `MD:kMDItemCodecs` | 100 L | ↑GF | DIST | (derived) · System.Audio.Format | — | — · Aud | PANE-127 |
| `encodedBy` | Encoded by | Codiert von | string | T3 `AV:` ID3 TENC, iTunes ©too → first of `MD:kMDItemEncodingApplications` | 140 L | ↑GF | DIST | (derived) · System.Media.EncodedBy | — | — · Med | VIEW-023, PANE-127 |
| `publisher` | Publisher | Herausgeber* | string | T3 `MD:kMDItemPublishers` → `AV:` ID3 TPUB | 140 L | ↑GF | DIST | (derived) · System.Media.Publisher | — | — · Med | VIEW-023, PANE-127 |
| `authorURL` | Author URL | Autor-URL* | string | T3 `AV:` ID3 WOAR | 200 L | ↑–– | — | (derived) · System.Media.AuthorUrl | — | — · Med | PANE-127 |
| `mood` | Mood | Stimmung | string | T3 `AV:` ID3 TMOO | 100 L | ↑GF | DIST | (derived) · System.Music.Mood | — | — · Med | PANE-127 |
| `beatsPerMinute` | Beats-per-minute | Beats pro Minute* | number | T3 `AV:` ID3 TBPM, iTunes tmpo → `MD:kMDItemTempo` | 70 R | ↓GF | DIST | (derived) · System.Music.BeatsPerMinute | — | — · Med | PANE-127 |
| `initialKey` | Initial key | Anfangstonart* | string | T3 `AV:` ID3 TKEY → `MD:kMDItemKeySignature` | 70 L | ↑GF | DIST | (derived) · System.Music.InitialKey | — | — · Med | PANE-127 |
| `partOfSet` | Part of set | Teil des Satzes* | string ("1/2") | T3 `AV:` ID3 TPOS, iTunes disk | 60 L | ↑GF | DIST | (derived) · System.Music.PartOfSet | — | — · Med | PANE-127 |
| `partOfCompilation` | Part of a compilation | Teil einer Kompilation* | bool | T3 `AV:` iTunes cpil, ID3 TCMP | 60 L | ↑GF | BOOL | (derived) · System.Music.IsCompilation | — | — · Med | PANE-127 |
| `isProtected` | Protected | Geschützt | bool | T3 `AV:` `hasProtectedContent` | 60 L | ↑GF | BOOL | (derived) · System.DRM.IsProtected | — | — · Med | PANE-127 |
| `groupDescription` | Group description | Gruppenbeschreibung* | string | T3 `AV:` ID3 TIT1, iTunes ©grp | 140 L | ↑GF | DIST | (derived) · System.Music.ContentGroupDescription | — | — · Med | PANE-127 |
| `subtitle` | Subtitle | Untertitel | string | T3 `AV:` ID3 TIT3 | 140 L | ↑GF | DIST | (derived) · System.Media.SubTitle | — | — · Med | VIEW-023 |
| `dateReleased` | Date released | Veröffentlichungsdatum* | date | T3 `AV:` ID3 TDRL, iTunes ©day (full date) | 130 L | ↓GF | DATE | (derived) · System.Media.DateReleased | — | — · Med | VIEW-023 |
| `lyrics` | Lyrics | Liedtext* | string | T3 `AV:` ID3 USLT, iTunes ©lyr | 200 L | ↑–– | — | (derived) · System.Music.Lyrics | — | — · Med | PANE-127 |
| `parentalRating` | Parental rating | Altersfreigabe | string | T3 `AV:` iTunes content rating (`iTunEXTC`, e.g. "PG-13") | 90 L | ↑GF | DIST | (derived) · System.ParentalRating | — | — · Vid | VIEW-023 |

### C.1.13 Video — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `frameWidth` | Frame width | Framebreite* | number (px) | T3 `AV:` video track natural size after `preferredTransform` → `MD:kMDItemPixelWidth` (movies) | 80 R | ↓GF | DIST | `framewidth` / (derived) · System.Video.FrameWidth | — | — · Vid | VIEW-023, SRCH-061 |
| `frameHeight` | Frame height | Framehöhe* | number (px) | T3 as `frameWidth`, vertical | 80 R | ↓GF | DIST | `frameheight` / (derived) · System.Video.FrameHeight | — | — · Vid | VIEW-023, SRCH-061 |
| `frameRate` | Frame rate | Bildfrequenz* | number (fps) | T3 `AV:` `nominalFrameRate` | 90 R | ↓GF | DIST | `framerate` / (derived) · System.Video.FrameRate | — | Med · Vid | VIEW-023, SRCH-061 |
| `dataRate` | Data rate | Datenrate | number (bit/s) | T3 `AV:` video track `estimatedDataRate` → `MD:kMDItemVideoBitRate` | 90 R | ↓GF | DIST | (derived) · System.Video.EncodingBitrate | — | — · Vid | VIEW-023, PANE-127 |
| `totalBitrate` | Total bitrate | Gesamtbitrate | number (bit/s) | T3 `MD:kMDItemTotalBitRate` → sum of the tracks' `estimatedDataRate` → size × 8 ÷ duration | 90 R | ↓GF | DIST | (derived) · System.Video.TotalBitrate | — | Med · Vid | VIEW-023, PANE-127 |
| `videoCompression` | Video compression | Videokomprimierung | string | T3 `AV:` media subtype FourCC → name ("H.264", "HEVC", "ProRes 422", "AV1", "MPEG-4") → `MD:kMDItemCodecs` | 110 L | ↑GF | DIST | (derived) · System.Video.Compression | — | — · Vid | VIEW-023 |
| `videoOrientation` | Video orientation | Videoausrichtung* | enum | T3 `AV:` `preferredTransform` rotation: 0°, 90°, 180°, 270° | 80 L | ↑GF | DIST | (derived) · System.Video.Orientation | — | — · Vid | VIEW-023 |
| `director` | Director | Regisseur | list | T3 `MD:kMDItemDirector` → `AV:` QuickTime/iTunes director | 150 L | ↑GF | MULTI | `director` / `regisseur` · System.Video.Director | — | — · Vid | SRCH-061 |
| `producers` | Producers | Produzenten | list | T3 `MD:kMDItemProducer` | 150 L | ↑GF | MULTI | (derived) · System.Media.Producer | — | — · Vid | VIEW-023 |
| `mediaCreated` | Media created | Medium erstellt* | date | T3 `AV:` `load(.creationDate)` (QuickTime `creationdate` / movie header) → `MD:kMDItemContentCreationDate` (movies) | 130 L | ↓GF | DATE, MONTH, DAY | (derived) · System.Media.DateEncoded | — | Med · Orig | PANE-062, PANE-127 |
| `codecs` | Codecs (Mac) | Codecs | list | T3 `MD:kMDItemCodecs` → `AV:` track format descriptions | 150 L | ↑GF | MULTI | `codecs` / `codecs` (ext.) | — | — · Mac | PANE-071, CMD-286 |

### C.1.14 Applications and bundles — scope: all item locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `fileVersion` | File version | Dateiversion | string | T2 `BNDL:` `CFBundleVersion` | 90 L | ↓GF | DIST | (derived) · System.FileVersion | — | — · File | VIEW-023 |
| `productVersion` | Product version | Produktversion | string | T2 `BNDL:` `CFBundleShortVersionString` | 90 L | ↓GF | DIST | (derived) · System.Software.ProductVersion | — | — · File | VIEW-023 |
| `productName` | Product name | Produktname | string | T2 `BNDL:` `CFBundleDisplayName` → `CFBundleName` | 150 L | ↑GF | DIST | (derived) · System.Software.ProductName | — | — · File | VIEW-023 |
| `fileDescription` | File description | Dateibeschreibung | string | T3 `MD:kMDItemDescription` → `BNDL:` `CFBundleGetInfoString` | 180 L | ↑GF | DIST | (derived) · System.FileDescription | — | — · File | VIEW-023 |
| `architecture` | Architecture (Mac) | Architektur | enum | T2 `BNDL:` `Bundle.executableArchitectures`: Apple silicon, Intel, Universal | 110 L | ↑GF | DIST | (derived) | — | Gen (apps) · Mac; PG Kind | PANE-119 |

### C.1.15 Mail files (.eml, .emlx) — scope: all item locations

Only what the file itself carries. Outlook and Mail-database state (read, flagged, importance, follow-up) is in C.1.24.

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `from` | From | Von | list | T3 `MD:kMDItemAuthors` + `kMDItemAuthorEmailAddresses` → `MAIL:` `From:` | 180 L | ↑GF | MULTI | `from` / `von` · System.Message.FromName | — | Cnt · Cont | SRCH-062 |
| `to` | To | An | list | T3 `MD:kMDItemRecipients` + `kMDItemRecipientEmailAddresses` → `MAIL:` `To:` | 180 L | ↑GF | MULTI | `to` / `an` · System.Message.ToName | — | Cnt · Cont | SRCH-062 |
| `cc` | CC | Cc | list | T3 `MAIL:` `Cc:` | 180 L | ↑GF | MULTI | `cc` / `cc` · System.Message.CcName | — | — · Cont | SRCH-062 |
| `dateSent` | Date sent | Sendedatum* | date | T3 `MAIL:` `Date:` → `MD:kMDItemContentCreationDate` | 130 L | ↓GF | DATE | `sent` / `gesendet` · System.Message.DateSent | — | Cnt · Cont | SRCH-053, SRCH-062 |
| `dateReceived` | Date received | Empfangsdatum* | date | T3 `MAIL:` date of the first `Received:` header; .emlx: trailing plist `date-received` | 130 L | ↓GF | DATE | `received` / `empfangen` · System.Message.DateReceived | — | — · Cont | SRCH-053, SRCH-062 |
| `hasAttachments` | Has attachments | Enthält Anlagen* | bool | T3 `MAIL:` MIME structure (`Content-Disposition: attachment`) | 60 L | ↑GF | BOOL | `hasattachment`, `hasattachments` / (derived) · System.Message.HasAttachments | — | Cnt · Cont | SRCH-062 |

### C.1.16 Cloud and sharing — scope: iCloud Drive, File Provider domains, shared iCloud items; `sharingStatus` also local File Sharing share points

Status enum (declared order, used for sorting and as the group/filter order): `pinned` · `available` (downloaded or current) · `cloudOnly` · `syncing` (downloading or uploading, with percent) · `paused` · `error` · `conflict` · `excluded` · none (not a cloud item, blank).

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `cloudStatus` | Status | Status | enum (icon + accessibility text) | T2 `CLOUD:` `ubiquitousItemDownloadingStatusKey` (`.notDownloaded` → cloudOnly, `.downloaded`/`.current` → available), `ubiquitousItemIsDownloadingKey`/`IsUploadingKey` (+ percent keys) → syncing, `ubiquitousItemIsSyncPausedKey` → paused, `DownloadingErrorKey`/`UploadingErrorKey` → error, `HasUnresolvedConflictsKey` → conflict, `IsExcludedFromSyncKey` → excluded; pin xattr `com.apple.fileprovider.pinned#PX` on the item or an ancestor → pinned; `ubiquitousItemIsSharedKey` adds the people overlay; foreign `Progress` publishers draw a bar (MAC-G051) | 56 C | ↑GF | DIST (enum order) | — · System.StorageProviderUIStatus (verify) | Through commands (D-13): Always Keep on This Device / Immer auf diesem Gerät beibehalten, Free Up Space / Speicherplatz freigeben, Download Now / Jetzt laden (DEV-064…DEV-066) | Shr · File (Availability) | VIEW-161, DEV-062, DEV-064, MAC-G051 |
| `availabilityStatus` | Availability status | Verfügbarkeitsstatus | enum (text) | same as `cloudStatus`, rendered as text: pinned "Always available on this device" / "Immer auf diesem Gerät verfügbar*"; available "Available on this device" / "Auf diesem Gerät verfügbar"; cloudOnly "Available when online" / "Verfügbar, wenn online*"; syncing "Sync pending" / "Synchronisierung ausstehend*" (+ " (45 %)"); paused "Sync paused" / "Synchronisierung angehalten*"; error "Sync error" / "Synchronisierungsfehler*"; conflict "Conflict" / "Konflikt"; excluded "Excluded from sync" / "Von der Synchronisierung ausgeschlossen*" | 200 L | ↑GF | DIST (enum order) | (derived) · System.StorageProviderState (verify) | as `cloudStatus` | Shr · File (Availability) | DEV-063 |
| `sharingStatus` | Sharing status (Windows "Shared" is the same property) | Teilen-Status* (D-12; Windows: „Freigabestatus“) | enum | T2 `CLOUD:` `ubiquitousItemIsSharedKey` + `ubiquitousSharedItemCurrentUserRoleKey` ("Shared" / "Geteilt", "Shared with you" / "Mit dir geteilt*", blank); local File Sharing share points from `sharing -l` (cached) → "Shared" / "Geteilt" | 110 L | ↑GF | DIST | (derived) · System.SharingStatus | Share command (not a field) | Shr · File (Shared) | VIEW-162, DEV-070, PANE-074 |
| `sharedBy` | Shared by (Mac) | Geteilt von* | string | T2 `CLOUD:` `ubiquitousSharedItemOwnerNameComponentsKey` (formatted with `PersonNameComponents.FormatStyle`); owner role → "You" / "Ich*" | 150 L | ↑GF | DIST | (derived) | — | Shr · Mac | DEV-070, PANE-049 |
| `lastEditedBy` | Last edited by (Mac) | Zuletzt bearbeitet von* | string | T2 `CLOUD:` `ubiquitousSharedItemMostRecentEditorNameComponentsKey` | 150 L | ↑GF | DIST | (derived) | — | Act · Mac | PANE-072 |

### C.1.17 Git — scope: items inside repositories enabled in Settings ▸ Integrations ▸ Source control (`integrations.git.*`, Appendix B, D-06; DEV-123)

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `gitStatus` | Git status | Git-Status | enum | T3 `GIT:` porcelain v2 per repository, cached by (HEAD, index mtime): Merge Conflict, Untracked, Added, Staged, Staged (renamed), Modified, Renamed (German: Zusammenführungskonflikt, Nicht nachverfolgt, Hinzugefügt, Bereitgestellt, Bereitgestellt (umbenannt), Geändert, Umbenannt)*; clean files and clean folders blank; a folder shows the highest-priority status of its contents in that order, like VS Code (D-29) | 110 L | ↑GF | DIST (enum order) | (derived: `gitstatus` / `gitstatus`, ext.) | — | Git · Mac | DEV-125, DEV-127 |
| `gitLastCommitMessage` | Last commit message | Letzte Commitnachricht* | string | T3 `GIT:` `git log -1 --format=%s -- <path>`, visible rows only, bounded worker pool, cached by (HEAD, path) | 250 L | ↑–– | — | (derived) | — | Git · Mac | DEV-125 |
| `gitLastCommitAuthor` | Last commit author | Autor des letzten Commits* | string | T3 `GIT:` `%an` (same call) | 130 L | ↑GF | DIST | (derived) | — | Git · Mac | DEV-125 |
| `gitLastCommitDate` | Last commit date | Datum des letzten Commits* | date | T3 `GIT:` `%aI` (same call) | 130 L | ↓GF | DATE | (derived) | — | Git · Mac | DEV-125 |
| `gitBranch` | Branch (Mac) | Branch | string | T3 `GIT:` `# branch.head`, repository root folders only (upstream ↑A ↓B shown in the details pane) | 120 L | ↑GF | DIST | (derived) | — | Git · Mac | DEV-124, DEV-126 |

### C.1.18 Volumes — scope: This Mac and volume items anywhere (sidebar, Details pane)

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `totalSize` | Total Size | Gesamtgröße | size | `VOL:` `volumeTotalCapacityKey` (persisted capacity cache, VIEWS-G261) | 90 R | ↓–– | — | (derived) · System.Capacity | — | Vol · —; PG Volume | VIEW-017, DEV-004, PANE-144 |
| `freeSpace` | Free Space | Freier Speicherplatz | size | `VOL:` local: `volumeAvailableCapacityForImportantUsageKey` (≤ 1 query per 60 s while visible, never on the main thread); network: `volumeAvailableCapacityKey`; tooltip always shows the strict available value | 90 R | ↓–– | — | (derived) · System.FreeSpace | — | Vol · —; PG Volume | VIEW-017, DEV-002, DEV-004, VIEWS-G261, PANE-104 |
| `percentFull` | % Full | Belegt (%)* | number (%) | CMP (total − free) ÷ total | 70 R | ↓–– | — | (derived) · System.PercentFull | — | Vol · — | VIEW-017, DEV-004 |
| `fileSystem` | File system | Dateisystem | string | `VOL:` `volumeLocalizedFormatDescriptionKey` ("APFS (Encrypted)") → `volumeTypeNameKey` | 120 L | ↑GF | DIST | (derived) · System.Volume.FileSystem | — | Vol · —; PG Volume | DEV-004, PANE-144 |
| `encryptionStatus` | Encryption status | Verschlüsselungsstatus | enum | `VOL:` `volumeIsEncryptedKey` → `diskutil apfs list -plist` (FileVault): "Encrypted" / "Verschlüsselt", "Not encrypted" / "Nicht verschlüsselt" (volume level only, C.1.24) | 110 L | ↑GF | DIST | (derived) · System.Volume.BitLockerProtection (verify) | — (FileVault settings link, DEV-024) | Vol · —; PG Volume | DEV-004, DEV-024, PANE-078 |
| `isReadOnly` | Read-only (Mac) | Schreibgeschützt | bool | `VOL:` `volumeIsReadOnlyKey` | 80 L | ↑GF | BOOL | (derived) | — | Vol · — | DEV-004, DEV-012 |
| `mountPoint` | Mount point (Mac) | Aktivierungspunkt* (D-12: Mount = Aktivieren) | string | `VOL:` volume URL path ("/Volumes/USB") | 150 L | ↑–– | — | (derived) | — | — ; PG Volume | DEV-004, PANE-144 |
| `device` | Device (Mac) | Gerät | string | `VOL:` DiskArbitration BSD name ("disk3s1") | 80 L | ↑–– | — | (derived) | — | Vol · — | DEV-004 |
| `protocol` | Protocol (Mac) | Protokoll | string | `VOL:` `kDADiskDescriptionDeviceProtocolKey` (USB, Thunderbolt, PCI-Express, SATA, Disk Image); network volumes: URL scheme ("SMB", "NFS", "WebDAV") | 100 L | ↑GF | DIST | (derived) | — | Vol · — | DEV-003, DEV-004, PANE-078 |
| `volumeUUID` | Volume UUID (Mac) | Volume-UUID | string | `VOL:` `volumeUUIDStringKey` | 250 L | ↑–– | — | (derived) | — | — ; PG Volume | DEV-004 |
| `purgeableSpace` | Purgeable (Mac) | Löschbar* | size | CMP local volumes: important-usage capacity − `volumeAvailableCapacityKey` | 90 R | ↓–– | — | (derived) | — | Vol · —; PG Volume | DEV-002, PANE-144 |
| `thisMacGroup` | (group key, not a column) | — | enum | VL(This Mac): Folders / Ordner, Devices and drives / Geräte und Laufwerke, Network locations / Netzwerkadressen (fixed order) | — | –G– | DIST (fixed order) | — | — | — | DEV-001, VIEW-077, PANE-007 |

### C.1.19 Trash — scope: Trash

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `originalLocation` | Original Location | Ursprünglicher Ort | string (path) | `TRASH:` MacExplorer ledger record → Finder `.DS_Store` `ptbL` (+ `ptbN` for the name) → "Unknown" / "Unbekannt"; shown `~`-abbreviated, tooltip: full POSIX path | 250 L | ↑GF | DIST | (derived) · System.Recycle.DeletedFrom | — (Restore / Put Back, DEV-099) | Trs · —; PG Origin | DEV-098, DEV-099, PANE-012, PANE-079, PANE-161, CMD-284 |
| `dateDeleted` | Date Deleted | Löschdatum | date | `TRASH:` ledger `dateDeleted` → `URL:addedToDirectoryDateKey` of the item inside the trash folder | 130 L | ↓GF | DATE | (derived) · System.Recycle.DateDeleted | — | Trs · —; PG Deleted | DEV-098, PANE-079, PANE-161 |

### C.1.20 Search — scope: search results and tag views

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `searchRank` | Search ranking | Suchrang* | number (0–1000) | `SRCH:` local relevance score (exact full-name match 1000, name prefix, word prefix, substring, property match, content match, term-order bonus), blended with `NSMetadataQueryResultContentRelevanceAttribute` for content queries | 80 R | ↓–– | — | (derived) · System.Search.Rank | — | — | SRCH-025 |

### C.1.21 Archive entries — scope: inside archives (DEV-078, DEV-079)

Inside archives the generic properties `name`, `type`, `size`, `dateModified`, `path`, `folder` and `permissions` come from `ARC:`; content-derived properties (T3) are available only after an entry has been extracted to the session temp folder for a preview.

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `compressedSize` | Compressed size | Komprimierte Größe | size | `ARC:` compressed entry size | 90 R | ↓GF | SIZE | (derived) | — | Gen · File | DEV-078 |
| `compressionRatio` | Ratio | Verhältnis | number (%) | CMP 1 − compressed ÷ size, whole percent; stored entries 0 % | 60 R | ↓–– | — | (derived) | — | Gen · File | DEV-078 |
| `passwordProtected` | Password protected | Kennwortgeschützt | bool | `ARC:` entry encryption flag | 80 L | ↑GF | BOOL | (derived) | — | Gen · File | DEV-078, DEV-085 |
| `compressionMethod` | Method | Methode | string | `ARC:` ZIP method (Stored, Deflate, Deflate64, BZip2, LZMA, Zstandard, AES) or the libarchive filter name | 90 L | ↑GF | DIST | (derived) | — | Gen · File | DEV-078, DEV-079 |

### C.1.22 Network — scope: Network location and network hosts

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `networkCategory` | Category | Kategorie | enum | `NET:` derived from the advertised services: Computer (smb, afp, nfs, ssh, sftp, rfb, device-info), Media Devices (airplay, raop, UPnP MediaRenderer/MediaServer), Network Infrastructure (UPnP InternetGatewayDevice), Printers (ipp, ipps, printer), Scanners (uscan, scanner), Other Devices. German: Computer, Mediengeräte, Netzwerkinfrastruktur, Drucker, Scanner, Andere Geräte* | 130 L | ↑GF | DIST (this order) | — | — | Net · — | DEV-041, VIEW-020, VIEW-077 |
| `workgroup` | Workgroup | Arbeitsgruppe | string | `NET:` WS-Discovery metadata of Windows computers; blank for Bonjour-only hosts | 120 L | ↑GF | DIST | — | — | Net · — | VIEW-020, DEV-041 |
| `networkLocation` | Network location | Netzwerkadresse* | string (URL) | `NET:` primary service URL ("smb://nas.local"); share items: the share URL | 200 L | ↑GF | DIST | — | — | Net · — | VIEW-020, DEV-043 |
| `discoveryMethod` | Discovery method | Ermittlungsmethode* | list | `NET:` Bonjour, WS-Discovery, SSDP, NetBIOS, Saved (mapped server) | 120 L | ↑GF | MULTI | — | — | Net · — | DEV-041 |
| `ipAddress` | IP address (Mac) | IP-Adresse | list | `NET:` resolved addresses (IPv4 first) | 150 L | ↑–– | — | — | — | Net · — | PANE-079 |
| `model` | Model (Mac) | Modell | string | `NET:` `_device-info._tcp` TXT `model=` → marketing name; SSDP `modelName` | 150 L | ↑GF | DIST | — | — | Net · — | DEV-041, PANE-079 |
| `services` | Services (Mac) | Dienste | list | `NET:` File Sharing, Screen Sharing, Remote Login, AirPlay, Printer, Scanner, Time Machine, WebDAV, NFS, FTP (from Bonjour types) | 180 L | ↑GF | MULTI | — | — | Net · — | DEV-041, DEVICES-G1 |

### C.1.23 Libraries — scope: library locations

| Key | English | German | Type | Source | W·Al | S·G·F | Buckets | AQS | Edit | DP · PD | IDs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `libraryLocation` | Library location | Bibliotheksort* | string | `LIB:` the included location the item belongs to (display name + `~` path) | 200 L | ↑GF | DIST | — | — | — | DEV-110, VIEW-059 |

### C.1.24 Windows properties not available on macOS

These Windows *Choose Details* entries are not offered. Where a partial or related Mac property exists it is named. They are listed in `docs/FEATURES.md` with the reason.

| Windows properties (family) | Reason | Mac alternative |
|---|---|---|
| Contact fields: Anniversary, Assistant's name, Assistant's phone, Birthday, Business address/city/country or region/home page/P.O. box/phone/postal code/state or province/street, Callback number, Car phone, Children, Company main phone, Department, E-mail address, E-mail2, E-mail3, E-mail display name, E-mail list, Fax, First name, Full name, Gender, Hobbies, Home address/city/country or region/fax/phone/P.O. box/postal code/state or province/street, IM addresses, Initials, Job title, Last name, Manager's name, Middle name, Mobile phone, Nickname, Office location, Pager, Personal title, Primary e-mail, Primary phone, Profession, Spouse/Partner, Suffix, TTY/TDD phone, Telex, Web page | Windows Contacts (`.contact`) store; macOS contacts live in the Contacts database, not in files | `.vcf` files: whatever Spotlight exposes (`kMDItemEmailAddresses`, `kMDItemPhoneNumbers`) appears under PD `Spot` |
| Message state: BCC, BCC addresses, Attachments (names), Flag color, Flag status, Follow-up flag, Importance/Priority, Is read, Is flagged, Is deleted, Is online, Sensitivity, Conversation ID | Outlook/PIM state; Mail keeps it in its private database, not in .eml/.emlx | `from`, `to`, `cc`, `dateSent`, `dateReceived`, `hasAttachments` (C.1.15) |
| Calendar, meeting, task and journal items: Start, End, Duration (meeting), Location (meeting), Organizer, Attendees, Resources, Is recurring, Reminder time, Date completed, Due date, Task owner, Task status, Percent complete, Project, Billing information, Mileage, Journal entry type | Outlook items, no file equivalent (SRCH-053, SRCH-062) | — |
| Recorded TV: Broadcast date, Channel number, Closed captioning, Episode name, Episode number, Is DTV content, Is HDTV content, Network affiliation, Original broadcast date, Program description, Recording time, Rerun, Station call sign, Station name | `.wtv`/`.dvr-ms` formats have no macOS parser (SRCH-051) | Generic video properties |
| Games: Game rating, Game rating descriptors, Developer, Game ID | Windows Games Explorer data | — |
| Offline Files and Sync Center: Offline availability, Offline status, Sync partnership, Transfer order | Windows Offline Files (CSC) has no macOS equivalent (DEV-058) | `cloudStatus`, `availabilityStatus` for cloud folders |
| Per-file encryption (EFS "Encryption status" on files), NTFS compression as its own column | macOS has volume-level encryption only; decmpfs compression is a flag (DEV-166, DEV-167) | `encryptionStatus` (volumes), `attributes` letter C |
| File ownership (Windows Information Protection), Sensitivity labels (Microsoft Purview) | No macOS concept | — |
| Shared with (list of people) | No public API for the participant list of an iCloud share | `sharingStatus`, `sharedBy`, `lastEditedBy` |
| Shortcut (.lnk) fields: Link arguments, Start in, Shortcut key, Run, Comment (shortcut) | Windows `.lnk` properties; aliases have none (DEV-181) | `linkTarget`, `linkStatus` |
| Date visited (internet shortcuts) | Not stored on macOS | `url` |
| Microsoft 365 / Graph: Activity (Home), Recommended reason, Related people and files | Microsoft Graph (PANE-049, PANE-072, PANE-073) | `sharedBy`, `lastEditedBy`, `dateLastOpened` |
| Photo: Flash maker, Flash model | No standard EXIF tag (maker notes only) | — |
| Photo: People names, Event, Date acquired, Date imported | Written by Windows Photo Gallery / import wizard (XMP MP regions, Windows-only fields); not read in v1 | `keywords`, `tags` |
| Office legacy binary formats (.doc/.xls/.ppt) OLE summary properties: Word count, Character count, Line count, Paragraph count, Template, Last printed, Total editing time, Revision number | OLE property sets are not parsed in v1; Spotlight exposes only title, authors and pages for them | OOXML equivalents (C.1.6, C.1.7) |
| Document status and SharePoint fields: Status (document), Priority, Document ID, Client ID, Division | SharePoint/Outlook columns, not stored in files macOS reads | `contentStatus` (OOXML) |
| Windows executables (PE version resource): Original filename, Internal name, Legal trademarks, Private build, Special build, Language (executable), Company (executable) | Windows PE resources are not parsed | `fileVersion`, `productVersion`, `productName`, `copyright` for Mac bundles |
| Windows Media library data: Period, Album ID, Content distributor, Provider rating, Provider style, Share user rating, Writers, Promotion URL, User web URL | Stored in the Windows Media Player library or without a standard tag | ID3/iTunes-backed music properties (C.1.12) |
| Drive letters, "Space used" as a separate column | No drive letters on macOS (PANE-007) | `name`, `totalSize`, `freeSpace`, `percentFull` |

---

## C.2 Default columns

Widths are in points. The first column is always `name` (it can't be hidden or moved, VIEW-021, VIEW-024). These defaults are the built-in template state; "Apply to Folders" stores a user template default on top of it and "Reset Folders" returns to this table (VIEW-074, VIEW-075).

### C.2.1 Folder type templates (VIEW-020, VIEW-071, VIEW-072, VIEW-077)

| Template | Applies to | Layout | Columns (key width) | Sort | Group |
|---|---|---|---|---|---|
| `generalItems` | Everything not matched below (VIEW-072 majority rule) | Details | `name` 250 · `dateModified` 130 · `type` 140 · `size` 90 | `name` ↑ | none |
| `documents` | `~/Documents`; folders with > 50 % documents | Details | `name` 250 · `dateModified` 130 · `type` 140 · `size` 90 | `name` ↑ | none |
| `pictures` | `~/Pictures`; folders with > 50 % images | Large icons | `name` 250 · `date` 130 · `tags` 140 · `size` 90 · `rating` 90 (open issue 14) | `name` ↑ | none |
| `music` | `~/Music`; folders with > 50 % audio | Details | `name` 250 · `track` 40 · `title` 180 · `artist` 150 · `album` 150 | `name` ↑ | none |
| `videos` | `~/Movies`; folders with > 50 % video | Large icons | `name` 250 · `date` 130 · `type` 140 · `size` 90 · `duration` 80 | `name` ↑ | none |
| `downloads` | `~/Downloads` | Details | `name` 250 · `dateModified` 130 · `type` 140 · `size` 90 | `dateModified` ↓ | `dateModified` ↓ (VIEW-058) |
| cloud overlay | Any template inside iCloud Drive or a File Provider domain | as the detected template | the template's columns with `cloudStatus` 56 inserted after `name` (Windows OneDrive order, DEV-062) | as template | as template |

Automatic detection is off on network volumes (VIEWS-G273), where folders use `generalItems` unless the user picked a template. Git columns are never added automatically; inside enabled repositories they are offered in the header menu (C.2.3).

### C.2.2 Virtual locations

| Location | Layout | Columns (key width) | Sort | Group | Notes |
|---|---|---|---|---|---|
| Home ▸ Quick access | Tiles (fixed) | — (tile lines: `name`, `location`) | pin order, then frequency | none | PANE-041; not sortable |
| Home ▸ Favorites | Details list (fixed) | `name` 300 · `dateAccessed` 130 · `location` 250 | `dateAccessed` ↓ | none | PANE-045; `dateAccessed` = recent-use date (VL source) |
| Home ▸ Recent | Details list (fixed) | `name` 300 · `dateAccessed` 130 · `location` 250 | `dateAccessed` ↓ | none | Plan §5.5, D-28 (Name, Date accessed = recent-use date, Location); PANE-046, PANE-054. Header click sorts (Mac extra). Header menu adds `dateModified`, `type`, `size`, `tags`, `useCount` |
| Home ▸ Shared (P2) | Details list | `name` 300 · `sharedBy` 150 · `dateModified` 130 · `location` 250 | `dateModified` ↓ | none | PANE-049 |
| This Mac | Tiles | Details: `name` 200 · `type` 140 · `totalSize` 90 · `freeSpace` 90 | Folders: fixed order Desktop, Documents, Downloads, Music, Pictures, Movies; volumes: `name` ↑ with the startup volume first | `thisMacGroup` (Folders · Devices and drives · Network locations) | Plan §5.5; DEV-001, DEV-004. Header menu adds `fileSystem`, `percentFull`, `encryptionStatus`, `protocol`, `isReadOnly`, `mountPoint`, `device`, `volumeUUID`, `purgeableSpace` |
| Network | Large icons | Details: `name` 200 · `networkCategory` 130 · `workgroup` 120 · `networkLocation` 200 | `name` ↑ | `networkCategory` ↑ (fixed order) | Plan §5.5 "grouped by service" = category derived from the services; VIEW-020, VIEW-077, DEV-041. Header menu adds `discoveryMethod`, `ipAddress`, `model`, `services` |
| Network host (share list) | Large icons | Details: `name` 200 · `type` 140 · `comments` 250 | `name` ↑ | none | DEV-043; `comments` = share comment |
| Trash | Details | `name` 250 · `originalLocation` 250 · `dateDeleted` 130 · `size` 90 · `type` 140 (title "Item type") · `dateModified` 130 | `name` ↑ (DEV-098, verify) | none | Plan §5.5; PANE-012, CMD-284 |
| Search results (template `searchResults`) | Details | `name` 250 · `dateModified` 130 · `type` 140 · `size` 90 · `folder` 220 | relevance: `searchRank` ↓, then `dateModified` ↓; no header indicator until the user clicks a header | none | Plan §5.5; SRCH-023, SRCH-025. Header menu adds `path`, `folderPath`, `searchRank`. Content view adds a match snippet line (SRCH-024) |
| Tag view (template `tagResults`) | Details | `name` 250 · `dateModified` 130 · `type` 140 · `size` 90 · `folder` 220 · `tags` 140 | `dateModified` ↓ | none | SEARCH-G008; shared by all tag views |
| Archive (inside) | Details | `name` 250 · `type` 140 · `compressedSize` 90 · `passwordProtected` 80 · `size` 90 · `compressionRatio` 60 · `dateModified` 130 | `name` ↑ | none | Plan §5.5; DEV-078. Header menu adds `compressionMethod`, `path` |
| Search inside an archive | Details | as Search results; `folder` shows the path inside the archive | as Search results | none | SRCH-017 |
| Gallery | Justified grid (no Details layout) | — (hover tooltip: `name` · `date` · `dimensions`) | `date` ↓ (Date taken, newest first); Sort menu: Date taken newest first / oldest first, `dateModified`, `name` | `date` MONTH ↓, sticky headers | Plan §5.5; VIEW-016, PANE-057, PANE-062 |
| Libraries (root) | Large icons | Details: `name` 250 · `type` 140 | `name` ↑ | none | DEV-107 |
| Library | the library's *Optimize for* template (C.2.1) | that template's columns | as template | `libraryLocation` ("Arrange by: Folder") | DEV-110. Arrange by: General/Documents: Folder, Author (`authors`), Date modified, Tag (`tags`), Type, Name · Pictures: Folder, Month (`date` MONTH), Day (`date` DAY), Rating, Tag · Music: Folder, Album, Artist (`artist`), Song (`title`), Genre, Rating · Videos: Folder, Year (`year`, else the year of `date`), Type, Length (`duration`) |
| Limited-access folder | as template | as template; every column except `name` shows "—" | `name` ↑ | none | NAV-G026 |
| Disk space: folders | Details | `name` 240 · `storageShare` 150 · `storageSize` 100 | `storageSize` ↓ | none | DEV-206. Folders and files together, largest first; hidden items are listed too |
| Disk space: largest files | Details | `name` 280 · `storageSize` 100 · `folder` 240 · `dateModified` 130 | `storageSize` ↓ | none | DEV-207 |
| Disk space: duplicates | Details | `name` 280 · `folder` 260 · `dateModified` 130 · `duplicateStatus` 130 | `name` ↑ | `duplicateGroup` ↑ | DEV-208. Groups by the space they can free |

### C.2.3 Header menu, Sort By and Group By lists (VIEW-021, VIEW-041, VIEW-050, CMD-009, CMD-124, CMD-125, CMD-126, CMD-285)

- **Header context menu**: Size Column to Fit · Size All Columns to Fit | checkable common columns | More… | Reset Columns to Default. Common columns = the current columns, then `dateModified`, `type`, `size`, `dateCreated`, `authors`, `categories`, `tags`, `title` (Windows list, VIEW-021), then per template: pictures `dateTaken`, `dimensions`, `rating`, `cameraModel`; music `duration`, `genre`, `year`, `albumArtist`; videos `duration`, `dimensions`, `frameRate`; downloads `dateAdded`, `whereFrom`; cloud folders `cloudStatus`, `availabilityStatus`; inside repositories `gitStatus`, `gitLastCommitMessage`, `gitLastCommitDate`; plus the location extras listed in C.2.2.
- **Sort By** (Appendix A §4, VIEW-041): first the fixed keys `name`, `dateModified`, `type`, `size`, `dateCreated`, `tags`, `dateAdded`, `dateAccessed` (always listed, whether or not they are visible columns), then the other visible columns in column order (`sort.byColumn`; a column that is already a fixed key is not repeated) · Ascending / Descending · More…. In layouts without headers the dynamic part lists the template's other default columns in template order.
- **Group By** (Appendix A §4, VIEW-050): (None) · the same fixed keys in the same order · the other visible groupable columns in column order (`group.byColumn`; no repeats of fixed keys) · Ascending / Descending · More…. In layouts without headers the dynamic part lists the template's other groupable default columns. Group order is independent of the item sort (VIEW-050).

### C.2.4 Per-type property lists (details pane, info tips, Tiles, Content)

The details pane shows, in section order, the properties listed for the item's family; empty values are omitted, except editable ones, which show placeholders ("Add a tag", "Add comments", "Add an author", localized). The first matching family wins: volume → network host → trash item → archive entry → folder → application → alias/symlink → internet shortcut → image → video → audio → PDF → office document → mail → text → other file. Info tips (VIEW-170, PANE-105) use "Title: value" lines with the column titles (images use the title variant "Item type"). Tiles show up to two lines under the name (VIEW-008); Content shows left lines under the name and labelled right-hand lines (VIEW-009).

| Family | Details pane | Info tip | Tiles lines | Content (left / right) |
|---|---|---|---|---|
| Any file | Hdr; Gen: `type`, `size`, `folderPath` (as "Location"), `dateModified`, `dateCreated`, `tags`, `comments`; Shr (cloud items): `availabilityStatus`, `sharingStatus`, `sharedBy`; Org: `whereFrom` | `type`, `size`, `dateModified` | `type`, `size` | `type` / `dateModified`, `size` |
| Folder | Gen: `type`, `folderPath`, `dateModified`, `dateCreated`, `size` (lazy with "Calculate" on network volumes, PANE-077), `itemCount`, `tags`, `comments`; Git (repository roots): `gitBranch` + change summary | `dateCreated`, `size` (VIEW-104, time budget), "Folders: …", "Files: …" or "Empty folder" (VIEW-171) | `type` (+ `itemCount` with *Show item info*) | `type` / `dateModified` |
| Application | Gen: `type`, `version`, `architecture`, `size`, `copyright`, `dateLastOpened` | `type`, `version`, `size` | `type`, `version` | `type`, `version` / `dateModified`, `size` |
| Alias, symlink | Gen: `type`, `linkTarget`, `linkStatus`, `dateModified` | `type`, `linkTarget` | `type`, `linkTarget` | `type` / `linkTarget` |
| Internet shortcut | Gen: `type`, `url`, `dateModified` | `url` | `type`, `url` | `url` / `dateModified` |
| Image | Any file + Cnt: `dimensions`; Cam: `dateTaken`, `cameraMaker`, `cameraModel`, `fStop`, `exposureTime`, `isoSpeed`, `focalLength`, `lensModel`, `latitude`/`longitude` ("Show in Maps"); Desc fields: `title`, `authors`, `rating` | `type` ("Item type"), `dimensions`, `size` | `dimensions`, `size` | `type`, `dimensions` / `dateTaken`, `size` |
| Video | Any file + Med: `duration`, `dimensions`, `frameRate`, `totalBitrate`, `mediaCreated` | `duration`, `dimensions`, `size` | `duration`, `dimensions` | `type` / `duration`, `size` |
| Audio | Any file + Med: `title`, `artist`, `album`, `albumArtist`, `year`, `genre`, `track`, `duration`, `bitRate`; `rating` | `artist`, `album`, `duration` | `artist`, `album` | `artist`, `album` / `duration`, `size` |
| PDF | Any file + Cnt: `title`, `subject`, `pages`; Org: `authors`, `programName`, `contentCreated` | `type`, `authors`, `size`, `dateModified` | `type`, `size` | `type`, `authors` / `dateModified`, `size` |
| Office document (OOXML, iWork, RTF, ODF) | Any file + Cnt: `title`, `pages` or `slideCount`, `wordCount`; Org: `authors`, `lastSavedBy`, `dateLastSaved`, `programName` | `type`, `authors`, `size`, `dateModified` | `type`, `size` | `type`, `authors` / `dateModified`, `size` |
| Mail file | Any file + Cnt: `subject`, `from`, `to`, `dateSent`, `hasAttachments` | `from`, `subject`, `dateSent` | `from`, `subject` | `from`, `subject` / `dateSent`, `size` |
| Text, source code | Any file + Cnt: `encoding` | `type`, `size`, `dateModified` | `type`, `size` | `type` / `dateModified`, `size` |
| Archive entry | Gen: `type`, `size`, `compressedSize`, `compressionRatio`, `passwordProtected`, `compressionMethod`, `dateModified` | `type`, `size`, `compressedSize` | `type`, `size` | `type` / `dateModified`, `size` |
| Trash item | Trs: `originalLocation`, `dateDeleted`, `size`, `type` + [Restore] (`trash.restore`; German [Wiederherstellen]; PANE-079, PANE-161) | `originalLocation`, `dateDeleted`, `size` | `originalLocation`, `dateDeleted` | `type`, `originalLocation` / `dateDeleted`, `size` |
| Volume | Vol: `type`, `fileSystem`, capacity bar (`totalSize`, `freeSpace`), `encryptionStatus`, `protocol`, `mountPoint` + [Eject] [Properties…] (German [Auswerfen] [Eigenschaften …], D-12; PANE-078) | "Space free" (`freeSpace`), "Total size" (`totalSize`) (VIEW-172) | capacity bar + "X GB free of Y GB" (VIEW-017) | `type`, `fileSystem` / `freeSpace`, `totalSize` |
| Network host | Net: `networkCategory`, `services`, `ipAddress`, `model`, `networkLocation` + connection header (DEVICES-G1) | `networkCategory`, `networkLocation` | `networkCategory`, `model` | `networkCategory` / `networkLocation` |
| Nothing selected | The current folder: item count of the view, `freeSpace` of its volume (PANE-077) | — | — | — |
| Multiple selection | "N items selected", total `size` of files (folders counted in the background), `dateModified` range, common values of the family's editable properties, "Multiple values" / "Mehrere Werte" where they differ (PANE-076, PANE-143) | — | — | — |

Properties ▸ Details (PANE-127) shows every property of the item's family in PD section order (`Desc`, `Orig`, `Cont`, `Img`, `Cam`, `AdvP`, `GPS`, `Med`, `Aud`, `Vid`, `File`, `Mac`, `Spot`), including empty editable fields, and the link "Remove Properties and Personal Information" (PANE-129).

---

## C.3 Bucket definitions

Bucket functions live in ExplorerCore (`ItemGrouper`, `ColumnFilter`) and are shared by Group By, the header filter popovers, the command bar's Filter ▾ menu (every location, D-14) and the AQS evaluator. Labels are in `ExplorerCore.xcstrings` under `bucket.<kind>.<id>`. Group headers read "Label (count)" with a collapse chevron (VIEW-051). Only non-empty groups appear. The group order follows the Group By direction, except that **Unspecified** is always last. `*` = German label not verified against German Windows.

### C.3.1 Relative date buckets (`DATE`) — VIEW-054, VIEW-062, SRCH-096

Calendar: `Calendar.autoupdatingCurrent` with the user's first weekday (Monday for de_DE, Sunday for en_US) and the current time zone. All offsets use `Calendar.date(byAdding:)`, never multiples of 86,400 s, so daylight-saving days are correct. With `now` and:

- `D0` = start of today, `D1` = D0 + 1 day
- `W0` = start of the week containing `now`
- `M0` = start of the month, `Y0` = start of the year

**Past buckets.** Each bucket has a nominal start `s`. Walk the list from top to bottom with `e₀ = D1` and `eₖ = min(eₖ₋₁, sₖ)`; bucket *k* is the half-open interval `[eₖ, eₖ₋₁)` and is empty when `eₖ == eₖ₋₁`. An item goes into the first bucket that contains its date.

| Id | Nominal start `s` | English | German* |
|---|---|---|---|
| `today` | D0 | Today | Heute |
| `yesterday` | D0 − 1 day | Yesterday | Gestern |
| `earlierThisWeek` | W0 | Earlier this week | Anfang dieser Woche |
| `lastWeek` | W0 − 7 days | Last week | Letzte Woche |
| `earlierThisMonth` | M0 | Earlier this month | Anfang dieses Monats |
| `lastMonth` | M0 − 1 month | Last month | Letzter Monat |
| `earlierThisYear` | Y0 | Earlier this year | Anfang dieses Jahres |
| `longTimeAgo` | −∞ (everything before the last effective start) | A long time ago | Vor langer Zeit |

**Future buckets** mirror the past ones. With `g₀ = D1` and `gₖ = max(gₖ₋₁, tₖ)`, bucket *k* is `[gₖ₋₁, gₖ)`:

| Id | Nominal end `t` | English | German* |
|---|---|---|---|
| `tomorrow` | D0 + 2 days | Tomorrow | Morgen |
| `laterThisWeek` | W0 + 7 days | Later this week | Später in dieser Woche |
| `nextWeek` | W0 + 14 days | Next week | Nächste Woche |
| `laterThisMonth` | M0 + 1 month | Later this month | Später in diesem Monat |
| `nextMonth` | M0 + 2 months | Next month | Nächster Monat |
| `laterThisYear` | Y0 + 1 year | Later this year | Später in diesem Jahr |
| `future` | +∞ | In the future | In der Zukunft |
| `unspecified` | no date | Unspecified | Nicht angegeben |

The future labels are proposals (open issue 13). Default group order for dates is descending: In the future … Tomorrow, Today, Yesterday … A long time ago, Unspecified. Buckets are recomputed on `NSCalendarDayChanged`, `NSSystemClockDidChange` and `NSSystemTimeZoneDidChange`.

**Worked examples** (these are unit-test fixtures):

| `now` (locale) | Today | Yesterday | Earlier this week | Last week | Earlier this month | Last month | Earlier this year | A long time ago |
|---|---|---|---|---|---|---|---|---|
| Wed 2026-09-23 10:00 (de_DE, Monday) | 23.09 | 22.09 | 21.09 | 14.09 – 20.09 | 01.09 – 13.09 | August 2026 | 01.01 – 31.07.2026 | before 2026 |
| Wed 2026-09-23 10:00 (en_US, Sunday) | 9/23 | 9/22 | 9/20 – 9/21 | 9/13 – 9/19 | 9/1 – 9/12 | August 2026 | 1/1 – 7/31/2026 | before 2026 |
| Mon 2026-09-21 (de_DE) | 21.09 | 20.09 | (empty) | 14.09 – 19.09 | 01.09 – 13.09 | August 2026 | 01.01 – 31.07.2026 | before 2026 |
| Fri 2026-10-02 (de_DE) | 02.10 | 01.10 | 28.09 – 30.09 | 21.09 – 27.09 | (empty) | 01.09 – 20.09 | 01.01 – 31.08.2026 | before 2026 |
| Thu 2026-01-01 (de_DE) | 01.01 | 31.12.2025 | 29.12 – 30.12.2025 | 22.12 – 28.12.2025 | (empty) | 01.12 – 21.12.2025 | (empty) | before 01.12.2025 |

In the last row the week started in the previous year (`W0` = Mon 29.12.2025), so *Last week* and *Last month* reach back into 2025 and *Earlier this month* and *Earlier this year* are empty. Future example (Wed 2026-09-23, de_DE): Tomorrow 24.09; Later this week 25.09 – 27.09; Next week 28.09 – 04.10; Later this month empty; Next month 05.10 – 31.10; Later this year 01.11 – 31.12.2026; In the future from 2027.

**Filter popover** (VIEW-062, SRCH-096): a calendar (single day or range, month/year zoom) above check boxes for the buckets present, listed oldest first as Windows does (A long time ago … Today, then the future buckets; order to verify). A calendar range and bucket check boxes combine with OR.

**AQS relation**: AQS relative keywords (`today`, `this week`, `last month`, …) are *calendar periods* that may overlap (SRCH-054, table 16.4: `this week` = [W0, W0 + 7 days) and includes today). The bucket ids and labels above are also accepted as AQS values (`datemodified:"earlier this week"`) and then mean exactly the bucket interval.

### C.3.2 Size buckets (`SIZE`) — VIEW-055, VIEW-063, SRCH-052, SRCH-077

Exact byte limits from the Windows 10 1809+ `System.Size` schema (verified on Microsoft Learn: range minimums 0, 1, 16,383, 1,048,577, 134,217,729, 1,073,741,825, 4,294,967,297). The 16,383 boundary looks like an off-by-one in Microsoft's schema but is reproduced exactly. This table is authoritative for grouping, column filters and AQS size keywords (D-04); tests use its exact boundary values (16,382/16,383, 1,048,576/1,048,577, …), not search.md table 16.3 (Tiny up to 16,384, Small from 16,385).

| Id | AQS value (en / de) | English label | German label* | Bytes (inclusive) |
|---|---|---|---|---|
| `empty` | `empty` / `leer` | Empty (0 KB) | Leer (0 KB) | 0 |
| `tiny` | `tiny` / `sehrklein` | Tiny (0 - 16 KB) | Sehr klein (0 - 16 KB) | 1 … 16,382 |
| `small` | `small` / `klein` | Small (16 KB - 1 MB) | Klein (16 KB - 1 MB) | 16,383 … 1,048,576 |
| `medium` | `medium` / `mittel` | Medium (1 - 128 MB) | Mittel (1 - 128 MB) | 1,048,577 … 134,217,728 |
| `large` | `large` / `groß`, `gross` | Large (128 MB - 1 GB) | Groß (128 MB - 1 GB) | 134,217,729 … 1,073,741,824 |
| `huge` | `huge` / `sehrgroß`, `sehrgross` | Huge (1 - 4 GB) | Sehr groß (1 - 4 GB) | 1,073,741,825 … 4,294,967,296 |
| `gigantic` | `gigantic` / `riesig` | Gigantic (> 4 GB) | Riesig (> 4 GB) | ≥ 4,294,967,297 |
| `unspecified` | `[]` | Unspecified | Nicht angegeben | no value |

Rules:
- **Folders** have no size and fall into *Unspecified*, unless *Calculate folder sizes* is on; then they are bucketed by the computed size once it is known and stay in *Unspecified* while pending. Packages are files and are bucketed by their computed size (pending: *Unspecified*). `size:` restrictions never match items without a size (SRCH-052).
- The same table applies to `sizeOnDisk` and `compressedSize`.
- Boundaries are always binary, also with `view.sizeUnits = decimal` (D-02, D-04). Labels are names: with decimal units only the unit symbols follow the formatter ("kB"), the numbers stay.
- The Windows 7 – 10 1803 table (Tiny ≤ 10,240; Small ≤ 102,400; Medium ≤ 1,048,576; Large ≤ 16,777,216; Huge ≤ 134,217,728) is reference only and not implemented.

### C.3.3 Name ranges (`ALPHA`) — VIEW-053, VIEW-061

The first grapheme of the display name is folded with `folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .autoupdatingCurrent)`; letters without a decomposition use the map ß→S, Æ→A, Œ→O, Ø→O, Đ/Ð→D, Ł→L, Þ→T, Ħ→H, Ŋ→N, ı→I. Then:

| Order | Bucket | English label | German label | Members |
|---|---|---|---|---|
| 1 | `digits` | 0 - 9 | 0 - 9 | any Unicode decimal digit (after width folding) |
| 2 | `aToH` | A - H | A - H | folded Latin A…H |
| 3 | `iToP` | I - P | I - P | folded Latin I…P |
| 4 | `qToZ` | Q - Z | Q - Z | folded Latin Q…Z |
| 5 | one per script | `Locale.current.localizedString(forScriptCode:)` ("Cyrillic" / "Kyrillisch", "Greek" / "Griechisch") | same API | letters of another script, from a static range table in Core: Grek (U+0370–03FF, 1F00–1FFF), Cyrl (0400–052F, 2DE0–2DFF, A640–A69F), Armn (0530–058F), Hebr (0590–05FF), Arab (0600–06FF, 0750–077F, 08A0–08FF), Deva (0900–097F), Beng (0980–09FF), Thai (0E00–0E7F), Geor (10A0–10FF), Hang (1100–11FF, 3130–318F, AC00–D7AF), Hrkt (3040–30FF, 31F0–31FF), Hani (3400–4DBF, 4E00–9FFF, F900–FAFF, 20000–3134F); buckets in this order |
| 6 | `other` | Other | Andere | letters of scripts not in the table, punctuation, symbols, emoji, empty names |

The ranges use the ASCII hyphen with spaces ("A - H"), as Windows does. VIEW-053 put every non-Latin name into *Other*; D-27 replaces that with the per-script buckets above (localized script names), so *Other* keeps only what no bucket covers. The "0 - 9" and "Other" label texts are still unverified (open issue 4).

### C.3.4 Rating buckets (`STAR`) — VIEW-056, SRCH-058

Internal value 0–5. Windows `System.Rating` (1–99) is read and written with the verified Microsoft mapping:

| Bucket | English | German* | Windows value read | Windows value written | `xmp:Rating` |
|---|---|---|---|---|---|
| `unrated` | Unrated | Nicht bewertet | 0 or missing | (removed) | 0 or missing |
| `1` | 1 Star | 1 Stern | 1–12 | 1 | 1 |
| `2` | 2 Stars | 2 Sterne | 13–37 | 25 | 2 |
| `3` | 3 Stars | 3 Sterne | 38–62 | 50 | 3 |
| `4` | 4 Stars | 4 Sterne | 63–87 | 75 | 4 |
| `5` | 5 Stars | 5 Sterne | 88–99 | 99 | 5 |

*Unrated* behaves as a missing value for sorting (C.4.9) and is the last group (it plays the role of *Unspecified*). AQS: `rating:4 stars`, `rating:>=4 stars`, `rating:unrated` / `bewertung:4 sterne`, `bewertung:nicht bewertet`, plain 0–5, and values above 5 converted with the "read" column (SRCH-058).

### C.3.5 Duration buckets (`DUR`)

Exact ranges from the Windows `System.Media.Duration` schema (verified on Microsoft Learn; the schema stores 100 ns units, minimums 0, 600,000,000, 3,000,000,000, 18,000,000,000, 36,000,000,000):

| Id | AQS value (en / de) | English label | German label* | Seconds |
|---|---|---|---|---|
| `veryShort` | `very short` / `sehr kurz` | Very Short (under 1 min) | Sehr kurz (unter 1 Min.) | [0, 60) |
| `short` | `short` / `kurz` | Short (1 - 5 mins) | Kurz (1 - 5 Min.) | [60, 300) |
| `medium` | `medium` / `mittel` | Medium (5 - 30 mins) | Mittel (5 - 30 Min.) | [300, 1,800) |
| `long` | `long` / `lang` | Long (30 - 60 mins) | Lang (30 - 60 Min.) | [1,800, 3,600) |
| `veryLong` | `very long` / `sehr lang` | Very Long (over 60 mins) | Sehr lang (über 60 Min.) | ≥ 3,600 |
| `unspecified` | `[]` | Unspecified | Nicht angegeben | no value |

Used by `duration` and `totalEditingTime`.

### C.3.6 Type and kind buckets (`TYPE`, `KIND`) — VIEW-056, VIEW-064, SRCH-051, SRCH-076

- `TYPE`: one group per distinct type string of `type` (exact localized text, e.g. "PNG image", "Folder"), ordered with the natural string compare. The folder group is ordered like any other label; folders-first applies to items inside groups, not to group order.
- `KIND`: `kind` is multi-valued for AQS (`kind:movie` and `kind:video` both match an .mp4), but grouping, the filter popover and the command bar's Filter ▾ menu (which filters folders by kind, D-14) use the **primary kind**, the first match in this priority: Folder, Program, Link, Saved Search, Picture, Video, Music, Playlist, E-mail, Contact, Calendar, Document, Unknown. Groups are ordered in the Windows Kind menu order (SRCH-051).

### C.3.7 Distinct values (`DIST`, `MULTI`, `BOOL`) — VIEW-056, VIEW-064, VIEW-065

- `DIST`: one group per distinct value. Strings are merged NFC-normalized, case- and width-insensitively; the label is the most frequent spelling (Finder tags: the catalog spelling from `TagRegistryStore`, D-30, SEARCH-G013). Numbers and dates are compared by value, enums by declared order. Missing values go to *Unspecified*.
- `MULTI`: like `DIST`, but an item appears in the group of **each** of its values; the duplicates share the item id, so selection stays consistent. Items without values go to *Unspecified*.
- `BOOL`: Yes / No (Ja / Nein), then *Unspecified*.
- Filter popovers list only values present in the unfiltered item set, sorted like the groups, with counts: "Text Document (12)". Several values in one column combine with OR; filters on several columns combine with AND; *Unspecified* matches missing values; a `MULTI` item matches when any of its values is checked (VIEW-060, VIEW-064). Filters live in the tab's history entry, not in the folder's view settings (VIEW-065).

### C.3.8 Calendar buckets (`MONTH`, `DAY`) — Gallery and library arrangements

- `MONTH`: one group per calendar month of the date, label `Date.FormatStyle().month(.wide).year()` ("September 2026" / "September 2026"). Gallery default, descending, sticky headers (PANE-057).
- `DAY`: one group per day, label `Date.FormatStyle().weekday(.wide).day().month(.wide).year()` ("Friday, September 25, 2026" / "Freitag, 25. September 2026").

### C.3.9 Fixed-order enums

`thisMacGroup` (Folders, Devices and drives, Network locations), `networkCategory` (Computer, Media Devices, Network Infrastructure, Printers, Scanners, Other Devices), `cloudStatus`/`availabilityStatus` (C.1.16 order) and `gitStatus` (C.1.17 order) group and sort in their declared order, not alphabetically.

---

## C.4 Formatting and comparison rules

All formatting uses `Locale.autoupdatingCurrent` (UI language + region, MAC-G087) and re-renders on `NSLocale.currentLocaleDidChangeNotification`. Numeric columns use `monospacedDigitSystemFont` (VIEW-027). Formatters are ExplorerCore `SizeFormatter` and `DateFormatterStyle` (plan §4.2) plus small per-type formatters; every rule below has unit tests in both locales.

### C.4.1 Styles and settings

| Setting (plan §5.8; Appendix B key, Settings ▸ View ▸ Sorting and formats) | Values | Default | Affects |
|---|---|---|---|
| *Size units* (`view.sizeUnits`) | `binary` (1 KB = 1,024 bytes, Windows) · `decimal` (1 KB = 1,000 bytes, Finder) | `binary` (D-02) | every size string in the app: columns, status bar, details pane, info tips, Properties, dialogs, capacity texts, tooltips |
| *Size column format* (`view.sizeColumnFormat`) | `adaptive` (KB, MB, GB …; newest Windows 11 behaviour, KB5101684, July 2026) · `alwaysKB` (classic Windows "always in KB") | `adaptive` (D-02) | the `size`, `sizeOnDisk`, `compressedSize` columns only; every other size string is always adaptive. Independent of `view.sizeUnits` |
| *Date format* | Windows (short date + time, D-22) · macOS (Finder) | Windows | every date |
| *Use relative dates* (VIEWS-G247) | on · off | off | the date part of dates in both styles |

The Windows and macOS value styles change only dates, durations, the dimension separator and the GPS form (which setting selects the style for durations, dimensions and GPS: open issue 24); sizes depend only on the two size settings. All other value formats are the same in every combination.

### C.4.2 Sizes

**Adaptive, binary (default for every size string, including the Size column, D-02).** Used by the status bar, details pane, info tips, Properties, dialogs, capacity texts and tooltips, and by the Size column while `view.sizeColumnFormat = adaptive` ("12.3 MB"). Reproduces `StrFormatByteSize`, which **truncates** to three significant digits (verified with Microsoft's examples: 1,340 → "1.30 KB", 23,506 → "22.9 KB", 2,400,016 → "2.28 MB", 2,400,000,000 → "2.23 GB", and 2,147,483,647 → "1.99 GB" with the truncating flag):

1. Below 1,024 bytes: "N bytes" through a plural variation ("1 byte", "532 bytes"; German "1 Byte", "532 Bytes"), with grouping.
2. Otherwise divide by 1,024 until the value is below 1,024 (units KB, MB, GB, TB, PB, EB).
3. Fraction digits from the integer part: < 10 → 2, < 100 → 1, otherwise 0. Truncate (never round) using `UInt128` integer arithmetic, then format with exactly that many fraction digits in the locale ("1,30 KB" in German).

**Size column, always in KB** (`view.sizeColumnFormat = alwaysKB`, classic Windows). `ceil(bytes ÷ 1024)` with the locale's grouping separator and " KB". 0 bytes → "0 KB". Folders are blank. With `view.sizeUnits = decimal` the divisor is 1,000 and the unit symbol is the formatter's kilobyte symbol.

**Properties ▸ General** (PANE-112): adaptive value + exact bytes: "1.50 MB (1,573,376 bytes)" / "1,50 MB (1.573.376 Bytes)".

**Capacity** (DEV-002): "123 GB free of 465 GB" / "123 GB frei von 465 GB", both numbers adaptive in the current `view.sizeUnits`.

**Decimal units** (`view.sizeUnits = decimal`): every adaptive size string uses `ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true)` (Finder, decimal) instead of the binary algorithm above; this includes the Size column while it is adaptive. Tests assert against the formatter's output, not literals.

| Bytes | Size column `alwaysKB`, binary (en / de) | Adaptive, binary — default everywhere (en / de) |
|---|---|---|
| 0 | 0 KB / 0 KB | 0 bytes / 0 Bytes |
| 15 | 1 KB / 1 KB | 15 bytes / 15 Bytes |
| 1,025 | 2 KB / 2 KB | 1.00 KB / 1,00 KB |
| 1,340 | 2 KB / 2 KB | 1.30 KB / 1,30 KB |
| 19,465 | 20 KB / 20 KB | 19.0 KB / 19,0 KB |
| 1,048,575 | 1,024 KB / 1.024 KB | 1,023 KB / 1.023 KB |
| 1,573,376 | 1,537 KB / 1.537 KB | 1.50 MB / 1,50 MB |
| 2,147,483,647 | 2,097,152 KB / 2.097.152 KB | 1.99 GB / 1,99 GB |

Cell states: pending computation → "Calculating…" / "Wird berechnet …" in `secondaryLabelColor`; unreadable → "—"; folders without a calculated size → blank (VIEW-029, VIEWS-G252).

### C.4.3 Dates

**Windows style** (default, D-22; "9/25/2026 2:03 PM" en_US, "25.09.2026 14:03" de_DE): take the locale's short date pattern (`DateFormatter` with `dateStyle = .short`, which honours custom formats from System Settings); if its year field is two digits, widen it to four; take the locale's short time pattern (`timeStyle = .short`); join the two with one space, without the locale's comma. No seconds, no relative words. The patterns are derived from the locale, never hard-coded (MAC-G087); widening the year and dropping the comma is the accepted transformation of the locale data (D-22).

**macOS style**: `Date.FormatStyle(date: .abbreviated, time: .shortened)` ("Sep 25, 2026 at 2:03 PM" / "25. Sept. 2026 um 14:03").

**Use relative dates**: Windows style replaces the date part with the relative word for today, yesterday and tomorrow ("Today 14:03" / "Heute 14:03"; German also "Vorgestern"), using `DateFormatter.doesRelativeDateFormatting` for the date part only; macOS style uses `dateStyle = .medium`, `timeStyle = .short`, `doesRelativeDateFormatting = true` ("Today at 2:03 PM").

**Properties ▸ General** (PANE-113): `Date.FormatStyle(date: .complete, time: .standard)` with seconds.

Sorting, grouping and filtering always use the raw `Date`. Missing dates are blank.

### C.4.4 Durations

- **Windows style**: "HH:MM:SS", each field zero-padded to two digits, hours grow beyond 99 ("123:04:05"), seconds truncated: 205 s → "00:03:25". Used for `duration` and `totalEditingTime`.
- **macOS style**: `Duration.TimeFormatStyle` with `.minuteSecond` below one hour ("3:25") and `.hourMinuteSecond` from one hour ("1:02:03"); the same positional form is used for *Show item info* in both styles (VIEWS-G242).

### C.4.5 Dimensions and pixels

- `dimensions`: "1920 x 1080" (Windows style, Latin x with spaces, no grouping separators); macOS style "1920 × 1080". The value is after EXIF orientation. `width`/`height`: "1920 pixels" / "1920 Pixel". `frameWidth`/`frameHeight`: the number only ("1920").
- Resolution: "72 dpi". Bit depth: "24".

### C.4.6 Rating

The cell draws five SF Symbols (`star.fill` in `labelColor` for the rating, `star` in `quaternaryLabelColor` for the rest); unrated shows five empty stars. Text form (copy, export, info tips, VoiceOver value): "3 stars" / "3 Sterne", "Unrated" / "Nicht bewertet"; the details-pane control is an `NSLevelIndicator` rating style exposed as a slider (PANE-075, PANE-167).

### C.4.7 Other value formats

| Value | English | German | Rule |
|---|---|---|---|
| Plain counts (`pages`, `wordCount`, `itemCount`, …) | 1,234 | 1.234 | locale integer with grouping |
| `year`, `track`, `revisionNumber` | 2026 · 3 | 2026 · 3 | no grouping |
| Percent (`percentFull`, `compressionRatio`) | 58% | 58 % | locale percent, whole numbers |
| Bool | Yes / No | Ja / Nein | |
| Lists | Anna; Ben | Anna; Ben | joined with "; " (Windows multi-value style) |
| `tags` | ● ● Work; Home | ● ● Arbeit; Privat | up to three overlapping color dots, then names joined with "; " (VIEW-210) |
| `bitRate`, `dataRate`, `totalBitrate` | 320kbps | 320 kBit/s* | bit/s ÷ 1000, rounded |
| `sampleRate` | 44.100 kHz | 44,100 kHz | Hz ÷ 1000 with three fraction digits (Windows form, verify) |
| `channels` | 2 (stereo) · 1 (mono) · 6 | 2 (Stereo) · 1 (Mono) · 6 | |
| `audioSampleSize` | 16 bit | 16 Bit | |
| `frameRate` | 29.97 frames/second | 29,97 Bilder/Sekunde* | two fraction digits |
| `fStop` | f/2.8 | f/2,8 | one fraction digit (two when needed) |
| `exposureTime` | 1/250 sec. · 2 sec. | 1/250 Sek. · 2 Sek. | below 1 s: "1/" + round(1 ÷ t) |
| `isoSpeed` | ISO-200 | ISO-200 | |
| `exposureBias` | +0.7 step · 0 step | +0,7 Schritt · 0 Schritt | one fraction digit, sign shown |
| `focalLength`, `focalLength35mm` | 50 mm | 50 mm | |
| `subjectDistance`, `altitude` | 2.5 m | 2,5 m | |
| `maxAperture`, `digitalZoom`, `brightness` | 1.69 | 1,69 | up to two fraction digits |
| `latitude`, `longitude` | 48; 8; 12.35 N | 48; 8; 12,35 N | Windows degrees; minutes; seconds (seconds two fraction digits) plus the hemisphere letter (N/S, E/W; German N/S, O/W) that Windows keeps in a separate field; macOS style "48° 8′ 12.35″ N" |
| Paths | as in C.1.3 | | `folderPath`/`path` POSIX form (NAV-G003); `folder`, `location`, `originalLocation` `~`-abbreviated with the full POSIX path as tooltip |
| Enum values | declared labels | declared labels | from `bucket.`/`value.` catalog keys |
| `attributes` | LHC | LHC | letters without separators, legend in the tooltip |

### C.4.8 Empty, pending and unreadable cells

- Missing value → empty cell (Windows); the details pane omits it unless the property is editable.
- T2/T3 value not loaded yet → empty cell that fades in without re-layout (VIEWS-G272); sizes being computed → "Calculating…".
- Attribute unreadable (limited-access folders, NAV-G026; dataless folder counts, VIEWS-G274) → "—".

### C.4.9 Comparison rules (sorting) — VIEW-040…VIEW-047

1. **Folders-first block** (VIEW-044): folders (not packages; symlinks to folders count as folders, aliases as files) form a block before files. `view.keepFoldersOnTop` (*Keep folders on top*, plan §5.8, D-01) defaults to on: the block stays above the files in both sort directions. Off reproduces the exact Windows order: folders first when ascending, **last** when descending (VIEW-044).
2. **Primary key** by value type:
   - strings: natural compare `compare(_:options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering], locale: .autoupdatingCurrent)` on precomputed sort keys; without `.numeric` when *Sort numbers in names by value* is off (VIEW-043, VIEW-047). `name` compares the display string (NAV-G002); in the Trash it compares the original name.
   - numbers, sizes, durations: by value. Dates: by absolute instant.
   - `rating`: 1–5; unrated counts as missing.
   - enums: declared order.
   - lists: each list sorted naturally, then compared element by element.
   - `dimensions`: pixel area, then width.
   - version strings (`version`, `fileVersion`, `productVersion`): `.numeric` compare ("10.2" after "9.8").
   - paths: component-wise natural compare.
   - bool: No before Yes.
3. **Missing values** sort after all present values when ascending and before them when descending (VIEW-046).
4. **Secondary keys** from ⇧-click (up to three levels, VIEW-042), then natural `name` ascending, then `path` (search results). The sort is stable.
5. Search results before the first header click: `searchRank` descending, then `dateModified` descending (SRCH-025).

---

## C.5 AQS naming rules (ExplorerSearch `PropertyRegistry`)

### C.5.1 Keyword resolution

1. Canonical names (`System.Size`, …) always resolve, in every language (SRCH-046). Raw `kMDItem*` names pass through to Spotlight (Mac extension).
2. Explicit English aliases (the AQS column) always resolve; explicit German aliases resolve when the UI language is German (SRCH-047). German Boolean operators `UND`/`ODER`/`NICHT` follow SRCH-047.
3. **Derived keywords** exist for every catalog property: the column title in English and in the UI language, lowercased, with spaces and punctuation removed and diacritics kept ("änderungsdatum", "35mmfocallength"), plus an ASCII transliteration (ä → ae, ö → oe, ü → ue, ß → ss: "aenderungsdatum", "groesse").
4. Collisions: explicit aliases beat derived ones; between derived keywords the earlier row in C.1 wins, and the later property keeps only its explicit alias (for example `altitude` → `gpshöhe`, because "höhe" is `height`).
5. Unknown keywords are plain search text (SRCH-041).

### C.5.2 Default operator and values per type

| Type | Default operator (`prop:value`) | Accepted values |
|---|---|---|
| string, list | word starts with (`$<`); lists match when any value matches | text, phrases, wildcards, string operators (SRCH-043) |
| number | `=` | numbers with either decimal separator; ranges `a..b` |
| size | `=` | bytes, units B/KB/MB/GB/TB (binary), `size:` bucket values (C.3.2) |
| date | interval match | relative keywords (SRCH-054), bucket ids/labels (C.3.1), absolute dates, ranges, ISO 8601 (SRCH-055) |
| duration | interval match | bucket values (C.3.5), "hh:mm:ss", "mm:ss", seconds |
| rating | `=` | C.3.4 |
| enum | `=` | English id or the label in the UI language, case-insensitive |
| bool | `=` | `true`/`false`, `yes`/`no`, `ja`/`nein` |
| dimensions | `=` | "WxH" (SRCH-061) |

Pseudo-properties that are not catalog columns: `content:`/`contents:`/`inhalt:` (full text, SRCH-059), `store:` (SRCH-048) and the Kind value `everything` (SRCH-051).

In Spotlight scopes a property is compiled to its `spotlightAttributes` (the `MD:` attributes of its Source cell). A restriction on a property **without** a Spotlight attribute (for example `wordcount:>1000`) runs Spotlight for the remaining terms and filters the streamed candidates with the evaluator, reading the property per candidate at T3 cost.

---

## C.6 Descriptor shape (ExplorerCore)

```swift
public struct PropertyDescriptor: Sendable, Hashable {
    public let key: PropertyKey                     // raw value = Key column, persisted
    public let titleKey: String                     // "property.<key>.title" in ExplorerCore.xcstrings
    public let titleVariants: [PropertyTitleContext: String] // .trash / .propertiesFile → "Item type", …
    public let valueType: PropertyValueType         // .string, .number(PropertyUnit), .size, .date, .duration,
                                                    // .rating, .enumeration(PropertyEnumID), .list, .bool
    public let tier: MetadataTier                   // .t0 … .t3
    public let sources: [PropertySource]            // precedence order (Source column)
    public let scope: PropertyScope                 // option set: .fileItems, .volumes, .trash, .search, .archive, .network, .library, .home
    public let defaultWidth: Double                 // points
    public let alignment: PropertyAlignment         // .leading, .trailing, .center
    public let defaultSortAscending: Bool           // ↑ / ↓
    public let isSortable: Bool
    public let isGroupable: Bool
    public let isFilterable: Bool
    public let bucketKind: BucketKind?              // .alphabetic, .relativeDate, .size, .duration, .rating, .kind,
                                                    // .type, .distinct, .multiValue, .bool, .month, .day, .fixedOrder
    public let canonicalName: String?               // "System.Size"
    public let aqsAliases: [String]                 // explicit English aliases
    public let aqsAliasesKey: String?               // catalog key for the localized alias list
    public let spotlightAttributes: [String]        // for the Spotlight query compiler
    public let writer: PropertyWriterID?            // nil = read-only; runs as an ExplorerOperations PropertyWriter job (D-26)
    public let detailsPaneSection: DetailsPaneSection?
    public let propertiesSection: PropertiesDetailsSection?
    public let inChooseDetails: Bool                // false only for group keys such as thisMacGroup
    public let featureIDs: [String]
}
```

`PropertyCatalog` exposes `descriptor(for:)`, `descriptors(in scope:)`, `chooseDetailsList(for location:)` and the per-template defaults of C.2 as data. Catalog integrity tests (plan §9) check: unique keys; every key has English and German titles; every `bucketKind` has label keys; every AQS alias is unique per language; every template column exists; every source prefix maps to a provider.

---

## Open issues

Numbers are stable identifiers that other documents cite. The issues resolved by the decision log were removed: 1 (size source, D-03), 2 (size format defaults, D-02), 3 (size bucket boundaries, D-04), 5 (`dateAccessed` in AQS, D-23), 6 (Home Recent columns, D-28), 7 (tags vs keywords, D-24), 8 (comments, D-25), 10 (property writers, D-26), 11 (third-party code, D-26/D-31), 12 (name ranges for other scripts, D-27; the label question moved to 4), 15 (folders first, D-01), 17 (date pattern, D-22) and 20 (Git folder status, D-29).

- **4. Bucket label text.** The schema text reads "Small (16 - 1 MB)" and "Gigantic (>4 GB)"; the research and C.3.2 use "Small (16 KB - 1 MB)" and "Gigantic (> 4 GB)". Check which strings Windows 11 25H2 shows in group headers and the filter. The name range labels "0 - 9" and "Other" (C.3.3) are unverified as well (views.md question 3).
- **9. German titles.** Most German column titles come from memory of German Windows; those marked `*` are the least certain. All must be checked against a German Windows 11 25H2 *Choose Details* list before the l10n sign-off. "Höhe" is both Height and GPS Altitude in German Windows; the catalog uses "Höhe (GPS)" for `altitude`. Titles that deliberately differ from German Windows because of D-12: `type` variant „Objekttyp“ (Windows „Elementtyp“), `itemCount` „Objekte“, details-pane section `Trs` „Papierkorbobjekt“, `sharingStatus` „Teilen-Status“ (Windows „Freigabestatus“) with the values „Geteilt“ / „Mit dir geteilt“, `sharedBy` „Geteilt von“, `Shr` „Teilen und Synchronisierung“, `mountPoint` „Aktivierungspunkt“. `dateAccessed` uses „Zugriffsdatum“, the term of the Appendix A Sort By / Group By commands, although German Windows titles the column „Letzter Zugriff“ (kept as the AQS alias `letzterzugriff`); column title and menu item must stay identical if the check changes the term. Network file shares (SMB) keep „Freigabe“ / „Freigegebener Ordner“ (`type` in network hosts), the term both Windows and macOS German use for a file share; the glossary should confirm that Share = Teilen covers sharing items, not network shares.
- **13. Future date buckets and "Unspecified".** The future labels and the German date labels are proposals (views.md question 2). The order of the bucket check boxes in the date filter is also unverified.
- **14. Pictures template columns.** views.md has two conflicting sources (Name, Date, Tags, Size, Rating vs Name, Date, Type, Size, Tags). C.2.1 uses the first, which menus.md CMD-009 also lists.
- **16. Trash default sort.** DEV-098 assumes Name ascending; verify on Windows 11 25H2.
- **18. `by:` keyword.** SRCH-056 maps `by:` to authors and SRCH-061 to artist. The catalog matches both (`authors` ∪ `artist`).
- **19. Windows canonical names marked "(verify)".** `System.StorageProviderUIStatus`, `System.StorageProviderState`, `System.Volume.BitLockerProtection` and `System.Document.Scale` need confirming before search-ms import relies on them.
- **21. Windows plural "1 bytes".** Windows prints "1 bytes"; C.4.2 uses the correct singular through a plural variation. Grouping in "1,023 bytes" / "1,023 KB" is also unverified against `StrFormatByteSize`.
- **22. Media display formats.** The sample rate ("44.100 kHz"), frame rate ("29.97 frames/second"), German bit rate ("kBit/s") and GPS display forms are from memory. Verify them on Windows 11.
- **23. `ubiquitousItemIsSyncPausedKey`.** DEV-062 names this key for macOS 26. Verify its exact Swift name in the macOS 26 SDK.
- **24. Date format setting model.** Appendix B defines `view.dateFormat` = short · relative · medium, while C.4.1 describes two value styles (Windows, macOS) plus *Use relative dates*, and lets the style also select the duration, dimension and GPS forms. Both appendices need one model. Proposed mapping: short = Windows style (D-22), relative = Windows style with relative dates, medium = macOS style; durations, dimensions and GPS follow the Windows forms unless `medium` is chosen.
- **25. Reading of D-26 "Everything without a system API is P2".** This catalog reads it as: writers on system APIs (xattr and URL resource values, PDFKit, ImageIO, AVFoundation) are in the base scope; own implementations (MP3 ID3v2.4 writer, OOXML ZIP rewriter, FLAC Vorbis comment writer) are P2. PDF `subject` is written by the PDFKit writer although D-26 names only title, authors and keywords for PDF. Confirm both.
