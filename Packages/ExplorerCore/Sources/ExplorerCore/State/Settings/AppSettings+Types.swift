import Foundation

// The value types of the settings catalog (Appendix B §B.2, §B.3.1). Enum case names are the
// stored raw values: renaming a case needs a migration (§B.5.3). Where a Core type with the same
// raw values exists (formatters, the search resolver and evaluator, the name generator, the
// address resolver, context menus, key binding presets), the setting uses that type through a
// typealias, so settings feed the Core APIs without mapping; the stored JSON is unchanged.

extension AppSettings {
    // MARK: General

    /// `general.startLocation` — "Open MacExplorer to:" (NAV-120, TAB-035).
    public enum StartLocation: String, SettingEnum {
        case home, thisMac, homeFolder, desktop, documents, downloads, iCloudDrive, custom
    }

    /// `general.newWindowOpens` — what ⌘N shows (NAV-121, TAB-030).
    public enum NewWindowOpens: String, SettingEnum {
        case currentFolder, startLocation
    }

    /// `general.newTabOpens` — what ⌘T shows (NAV-121, TAB-002).
    public enum NewTabOpens: String, SettingEnum {
        case startLocation, currentFolder
    }

    /// `general.browseFolders` — Folder Options "Browse folders" (TAB-033).
    public enum BrowseFolders: String, SettingEnum {
        case sameWindow, newWindow, newTab
    }

    /// `general.clickItems` — "Click items as follows" (VIEW-092).
    public enum ClickItems: String, SettingEnum {
        case doubleClick, singleClick
    }

    /// `general.singleClickUnderline` — underline style in single-click mode (VIEW-092).
    public enum SingleClickUnderline: String, SettingEnum {
        case always, onHover
    }

    /// `general.tabs.newTabPosition` (TAB-003).
    public enum NewTabPosition: String, SettingEnum {
        case end, afterCurrent
    }

    /// `general.reopenWindows` — "Reopen windows and tabs:" (TAB-070).
    public enum ReopenWindows: String, SettingEnum {
        case whenLoggingIn, always, never
    }

    /// `general.globalShortcut.opens` — what the global shortcut opens (TAB-031).
    public enum GlobalShortcutAction: String, SettingEnum {
        case newWindow, newTabInFrontWindow, frontWindow
    }

    /// A system-wide shortcut, stored by **physical** key code plus modifiers (Appendix A §1.3
    /// rule 13), for `general.globalShortcut.*`.
    public struct GlobalShortcut: Hashable, Codable, Sendable, SettingRecord {
        /// The modifier keys, in the fixed order of the chord grammar (Appendix A §1.1).
        public enum Modifier: String, SettingEnum, Comparable {
            case control = "ctrl", option = "opt", shift = "shift", command = "cmd"

            var order: Int {
                switch self {
                case .control: 0
                case .option: 1
                case .shift: 2
                case .command: 3
                }
            }

            public static func < (lhs: Modifier, rhs: Modifier) -> Bool { lhs.order < rhs.order }

            /// The menu glyph (⌃ ⌥ ⇧ ⌘).
            public var glyph: String {
                switch self {
                case .control: "⌃"
                case .option: "⌥"
                case .shift: "⇧"
                case .command: "⌘"
                }
            }
        }

        /// The virtual key code (`kVK_*`, for example 14 = `kVK_ANSI_E`).
        public var keyCode: Int
        /// The modifier keys.
        public var modifiers: Set<Modifier>
        /// The key as a lowercase US character or named key of the chord grammar ("e", "space").
        public var key: String

        /// A shortcut; `key` is stored lowercased.
        public init(keyCode: Int, modifiers: Set<Modifier>, key: String) {
            self.keyCode = keyCode
            self.modifiers = modifiers
            self.key = key.lowercased()
        }

        /// ⌥⌘E, the default "Win+E" shortcut (D-05): one hand can press it, ⌘E stays Eject
        /// and Use Selection for Find in other apps, and `⌃⌥` combinations belong to VoiceOver.
        /// Only absent values resolve to it; a chord the user stored is kept.
        public static let defaultOpenWindow = GlobalShortcut(keyCode: 14, modifiers: [.option, .command], key: "e")
        /// ⌃⇧⌘F, the value the recorder suggests for `general.globalShortcut.search`.
        public static let suggestedSearch = GlobalShortcut(keyCode: 3, modifiers: [.control, .shift, .command], key: "f")

        /// The modifiers in chord order.
        public var orderedModifiers: [Modifier] { modifiers.sorted() }

        /// The chord in the grammar of `KeyBindings.json` ("opt+cmd+e").
        public var chord: String { (orderedModifiers.map(\.rawValue) + [key]).joined(separator: "+") }

        /// The menu form ("⌥⌘E").
        public var displayString: String {
            orderedModifiers.map(\.glyph).joined() + (key.count == 1 ? key.uppercased() : key.capitalized)
        }

        /// Global hot keys must contain ⌘ or ⌃ (Appendix A §1.3 rule 13) and use a real key code.
        public var isValidGlobalShortcut: Bool {
            (0...127).contains(keyCode) && !key.isEmpty && (modifiers.contains(.command) || modifiers.contains(.control))
        }

        private enum CodingKeys: String, CodingKey { case keyCode, modifiers, key }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            keyCode = try container.decode(Int.self, forKey: .keyCode)
            let raw = try container.decode([String].self, forKey: .modifiers)
            var set: Set<Modifier> = []
            for value in raw {
                guard let modifier = Modifier(rawValue: value) else {
                    throw DecodingError.dataCorruptedError(forKey: .modifiers, in: container, debugDescription: "Unknown modifier \(value)")
                }
                set.insert(modifier)
            }
            modifiers = set
            key = try container.decode(String.self, forKey: .key).lowercased()
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(keyCode, forKey: .keyCode)
            try container.encode(orderedModifiers.map(\.rawValue), forKey: .modifiers)
            try container.encode(key, forKey: .key)
        }
    }

    // MARK: View

    /// `view.typingInList` — "When typing into list view" (VIEW-121).
    public enum TypingInList: String, SettingEnum {
        case selectTypedItem, typeIntoSearchBox
    }

    /// `view.sizeUnits` — binary (1 KB = 1,024 B, D-02) or decimal units: the formatter's own
    /// type, so the setting feeds `SizeFormatter(units:)` directly.
    public typealias SizeUnits = SizeFormatter.Units

    /// `view.sizeColumnFormat` — adaptive units or always KB (D-02): the formatter's own type.
    public typealias SizeColumnFormat = SizeFormatter.ColumnFormat

    /// `view.dateFormat` — the single date model (D-22, D-66): the formatter style itself.
    public typealias DateFormat = DateFormatterStyle

    /// `view.preview.multipleSelection` (PANE-097).
    public enum PreviewMultipleSelection: String, SettingEnum {
        case summary, focusedItem
    }

    /// `view.quickLook.scope` (MAC-G002).
    public enum QuickLookScope: String, SettingEnum {
        case selection, folder
    }

    /// The layout families of `view.textSizePerLayout` (VIEWS-G241).
    public enum LayoutFamily: String, SettingEnum {
        case icons, list, details, tiles, content

        /// The family of a layout (the four icon sizes share one text size).
        public init(layout: ViewLayout) {
            switch layout {
            case .extraLargeIcons, .largeIcons, .mediumIcons, .smallIcons: self = .icons
            case .list: self = .list
            case .details: self = .details
            case .tiles: self = .tiles
            case .content: self = .content
            }
        }

        /// The built-in text size in points (icons 12, all others 13).
        public var defaultTextSize: Int { self == .icons ? 12 : 13 }
    }

    // MARK: Search

    /// `search.defaultScope` — "When performing a search" (SEARCH-G001): the scope resolver's
    /// setting type.
    public typealias SearchDefaultScope = SearchScopeResolver.Setting

    /// `search.nameMatching` (SRCH-034): the AQS evaluator's matching mode.
    public typealias NameMatching = AQSEvaluator.NameMatching

    /// The built-in content extractors of the crawler (`search.contentTypes`, SRCH-072).
    public enum ContentExtractor: String, SettingEnum {
        case plainText, sourceCode, csv, json, xml, html, markdown
        case pdf, rtf, rtfd, doc, docx, odt, webArchive
        case xlsx, pptx, ods, odp
        /// Text recognition in images (Vision); slow, off by default.
        case imageText

        /// Every built-in extractor except image text recognition (the default).
        public static var defaultSelection: [ContentExtractor] { allCases.filter { $0 != .imageText } }
    }

    /// `ui.search.previousScope` — a remembered scope *kind*, never a path (SEARCH-G002): the
    /// scope resolver's kind type.
    public typealias PreviousSearchScope = SearchScopeResolver.ScopeKind

    // MARK: Navigation

    /// `navigation.pane.layout` (PANE-015).
    public enum NavigationPaneLayout: String, SettingEnum {
        case windows11, windows10
    }

    /// `navigation.pane.sectionStyle` (PANE-002).
    public enum NavigationPaneSectionStyle: String, SettingEnum {
        case separators, headings
    }

    /// `navigation.pane.iconStyle` (PANE-016).
    public enum NavigationPaneIconStyle: String, SettingEnum {
        case symbols, fullColor
    }

    /// `navigation.pane.disclosureTriangles` (PANE-019).
    public enum DisclosureTriangleVisibility: String, SettingEnum {
        case always, onHover
    }

    /// `navigation.pane.thisMacLabel` (PANE-007).
    public enum ThisMacLabel: String, SettingEnum {
        case thisMac, computerName
    }

    /// `navigation.addressBar.style` (NAV-036).
    public enum AddressBarStyle: String, SettingEnum {
        case breadcrumbs, text
    }

    /// `navigation.addressBar.networkPathStyle` (NAV-031, DEV-050): the network path parser's
    /// style type.
    public typealias NetworkPathStyle = NetworkPathParser.PathStyle

    /// The sections of the navigation pane below Home and Gallery, in their default order (PANE-169).
    public enum NavigationPaneSection: String, SettingEnum {
        case cloud, quickAccess, locations, tags, workspaces, servers

        /// Workspaces and servers start folded; the other sections start unfolded.
        public var isExpandedByDefault: Bool { self != .workspaces && self != .servers }
    }

    /// The sections of Home (PANE-040).
    public enum HomeSectionID: String, SettingEnum {
        case recommended, quickAccess, tags, favorites, recent, shared
    }

    /// One entry of `navigation.home.sections`: a section and whether it is shown.
    public struct HomeSection: Hashable, Codable, Sendable, SettingRecord {
        /// The section.
        public var id: HomeSectionID
        /// Whether the section is shown.
        public var visible: Bool

        /// An entry.
        public init(id: HomeSectionID, visible: Bool = true) {
            self.id = id
            self.visible = visible
        }

        /// The default order, all visible (PANE-040).
        public static let defaultOrder: [HomeSection] = HomeSectionID.allCases.map { HomeSection(id: $0) }
    }

    // MARK: Files

    /// `files.windowsInvalidCharacters` (DEV-055).
    public enum WindowsInvalidCharacters: String, SettingEnum {
        case ask, replace, keep
    }

    /// `files.trash.removableDrives` (DEVICES-G6).
    public enum RemovableDriveDeletion: String, SettingEnum {
        case moveToTrash, deleteImmediately
    }

    /// `files.trash.ejectWithItems` (DEVICES-G7).
    public enum EjectWithTrashItems: String, SettingEnum {
        case ask, keep, empty
    }

    /// `files.cloud.freeAfterUpload` of one cloud (DEV-210): when the local copy of a file that
    /// came into the cloud through MacExplorer is freed. The file itself stays in the cloud.
    public enum CloudFreePolicy: String, SettingEnum {
        /// Keep the local copy.
        case never
        /// As soon as the provider reports the file as uploaded.
        case afterUpload
        /// Uploaded, and not opened for a day.
        case afterOneDay
        /// Uploaded, and not opened for seven days.
        case afterSevenDays

        /// The policy of a cloud the user set nothing for: the only place that decides the
        /// default. Off until freeing is checked with real accounts of other providers (D-135).
        public static let standard: CloudFreePolicy = .never

        /// How long a file must not have been opened; `nil` for ``never``.
        public var unopenedInterval: TimeInterval? {
            switch self {
            case .never: nil
            case .afterUpload: 0
            case .afterOneDay: 86_400
            case .afterSevenDays: 604_800
            }
        }
    }

    /// `files.trash.doubleClick` (CMD-284).
    public enum TrashDoubleClick: String, SettingEnum {
        case properties, quickLook
    }

    /// `files.copyNaming` — duplicate and alias naming style (D-11): the name generator's style.
    public typealias CopyNaming = NameGenerator.Style

    /// `files.aliasKind` (OPS-104).
    public enum AliasKind: String, SettingEnum {
        case alias, symbolicLink
    }

    /// `files.internetShortcutFormat` (DEV-180).
    public enum InternetShortcutFormat: String, SettingEnum {
        case automatic, webloc, url
    }

    /// `files.copyAsPath.format` (OPS-014).
    public enum CopyAsPathFormat: String, SettingEnum {
        case quoted, plain, shellEscaped, fileURL
    }

    /// `files.archives.open` (DEV-078): the address resolver's archive mode.
    public typealias ArchiveOpenMode = AddressResolver.ArchiveOpenMode

    /// `files.diskImages.open` (DEV-033).
    public enum DiskImageOpenMode: String, SettingEnum {
        case mountAndOpen, defaultApp
    }

    /// `files.contextMenu.style` (CMD-190): the context menu builder's style.
    public typealias ContextMenuStyle = ContextMenuLayout.Options.Style

    /// `files.contextMenu.clipboardCommands` (CMD-190): the context menu builder's type.
    public typealias ClipboardCommandsStyle = ContextMenuLayout.Options.ClipboardCommands

    /// `files.contextMenu.quickActions` (CMD-195): the context menu builder's type.
    public typealias QuickActionsPlacement = ContextMenuLayout.Options.QuickActionsPlacement

    // MARK: Keyboard

    /// `keyboard.preset` (Appendix A §1.2): the key binding preset itself.
    public typealias KeyboardPreset = KeyBindingPreset

    /// `keyboard.deleteKeyAction` — plain ⌫ in the item list (D-07; Move to Trash is not offered).
    public typealias DeleteKeyAction = KeyBindingPreset.DeleteKeyAction

    /// `keyboard.commandYAction` (CMD-346).
    public typealias CommandYAction = KeyBindingPreset.CommandYAction

    /// `keyboard.optionDoubleClick` (CMD-372).
    public typealias OptionDoubleClick = KeyBindingPreset.OptionDoubleClickAction

    // MARK: Accessibility

    /// `accessibility.increaseTextContrast` (A11Y-G093).
    public enum IncreaseTextContrast: String, SettingEnum {
        case automatic, always, never
    }

    /// `accessibility.itemDescriptions` (A11Y-G003).
    public enum ItemDescriptions: String, SettingEnum {
        case brief, standard, full
    }

    /// `accessibility.springLoading` (A11Y-G064, NAV-G014).
    public enum SpringLoading: String, SettingEnum {
        case followSystem, off, spaceBarOnly
    }

    /// `accessibility.dragLabelSize` (A11Y-G110).
    public enum DragLabelSize: String, SettingEnum {
        case followPointerSize, large
    }

    /// `accessibility.reduceMotion` (A11Y-G100).
    public enum ReduceMotion: String, SettingEnum {
        case followSystem, always
    }

    // MARK: Integrations

    /// `integrations.screenSharingApp` (DEVICES-G2).
    public enum ScreenSharingApp: String, SettingEnum {
        case systemDefault, screenSharing
    }

    /// The AI actions that can be switched off individually (`integrations.ai.disabledActions`,
    /// DEV-131…DEV-136; Erase Objects is not applicable).
    public enum AIActionID: String, SettingEnum {
        case visualLookUp, blurBackground, removeBackground, summarize, askAboutFile
    }

    /// `integrations.autoPlay.removableDrive` (DEV-025).
    public enum AutoPlayRemovableDrive: String, SettingEnum {
        case ask, openFolder, takeNoAction
    }

    /// `integrations.autoPlay.memoryCard` (DEV-025).
    public enum AutoPlayMemoryCard: String, SettingEnum {
        case ask, importPhotos, openFolder, takeNoAction
    }

    // MARK: UI state

    /// `ui.rightPane` — the mutually exclusive right pane (PANE-069, PANE-081).
    public enum RightPane: String, SettingEnum {
        case none, details, preview
    }

    /// `ui.gallery.sort` (PANE-062).
    public enum GallerySort: String, SettingEnum {
        case dateTakenNewest, dateTakenOldest, dateModified, name
    }

    /// `ui.createArchive.lastOptions` — the remembered Create Archive options, never the password
    /// (DEV-088).
    public struct CreateArchiveOptions: Hashable, Codable, Sendable, SettingRecord {
        /// The archive formats of the Create Archive sheet, in sheet order.
        public enum Format: String, SettingEnum {
            case sevenZip, tarGNU, tarPax, tarPaxRestricted, tarUstar, zip

            /// Whether the format is one of the tar variants.
            public var isTar: Bool { self != .sevenZip && self != .zip }

            /// The compression methods valid for the format, in sheet order.
            public var methods: [Method] {
                switch self {
                case .zip: [.store, .deflate]
                case .sevenZip: [.store, .deflate, .bzip2, .lzma1, .lzma2, .ppmd]
                case .tarGNU, .tarPax, .tarPaxRestricted, .tarUstar: [.none, .bzip2, .gzip, .xz, .zstandard]
                }
            }

            /// The method preselected for the format.
            public var defaultMethod: Method {
                switch self {
                case .zip: .deflate
                case .sevenZip: .lzma2
                case .tarGNU, .tarPax, .tarPaxRestricted, .tarUstar: .none
                }
            }
        }

        /// Compression methods (bsdtar filter or 7-Zip/ZIP method).
        public enum Method: String, SettingEnum {
            case store, deflate, bzip2, lzma1, lzma2, ppmd, none, gzip, xz, zstandard

            /// Whether the method takes a compression level.
            public var hasLevel: Bool { self != .store && self != .none }
        }

        /// ZIP encryption methods (ZIP only).
        public enum Encryption: String, SettingEnum {
            case aes256, zipCrypto
        }

        /// The archive format.
        public var format: Format
        /// The compression method (valid for the format after `normalized()`).
        public var method: Method
        /// Compression level 0–9 (0 for methods without levels).
        public var level: Int
        /// The ZIP encryption method used when a password is entered.
        public var encryption: Encryption
        /// Store symbolic links as links.
        public var retainSymbolicLinks: Bool
        /// Tar formats only.
        public var retainHardLinks: Bool
        /// Leave `.DS_Store` files out.
        public var excludeDSStoreFiles: Bool

        /// Options; `method` defaults to the format's default method.
        public init(
            format: Format = .zip,
            method: Method? = nil,
            level: Int = 6,
            encryption: Encryption = .aes256,
            retainSymbolicLinks: Bool = true,
            retainHardLinks: Bool = true,
            excludeDSStoreFiles: Bool = true
        ) {
            self.format = format
            self.method = method ?? format.defaultMethod
            self.level = level
            self.encryption = encryption
            self.retainSymbolicLinks = retainSymbolicLinks
            self.retainHardLinks = retainHardLinks
            self.excludeDSStoreFiles = excludeDSStoreFiles
        }

        /// ZIP, Deflate, level 6 (the default of §B.3.1).
        public static let `default` = CreateArchiveOptions()

        /// The options with an invalid method replaced by the format's default method and the level
        /// clamped to the method's range.
        public func normalized() -> CreateArchiveOptions {
            var copy = self
            if !format.methods.contains(method) { copy.method = format.defaultMethod }
            copy.level = copy.method.hasLevel ? min(max(level, 0), 9) : 0
            return copy
        }
    }
}

// MARK: - Core types used as setting values

// Each conformance only adds the `SettingValue` conversion (the raw value is the stored value).
extension SizeFormatter.Units: SettingEnum {}
extension SizeFormatter.ColumnFormat: SettingEnum {}
extension DateFormatterStyle: SettingEnum {}
extension SearchScopeResolver.Setting: SettingEnum {}
extension SearchScopeResolver.ScopeKind: SettingEnum {}
extension AQSEvaluator.NameMatching: SettingEnum {}
extension NetworkPathParser.PathStyle: SettingEnum {}
extension NameGenerator.Style: SettingEnum {}
extension AddressResolver.ArchiveOpenMode: SettingEnum {}
extension ContextMenuLayout.Options.Style: SettingEnum {}
extension ContextMenuLayout.Options.ClipboardCommands: SettingEnum {}
extension ContextMenuLayout.Options.QuickActionsPlacement: SettingEnum {}
extension KeyBindingPreset: SettingEnum {}
extension KeyBindingPreset.DeleteKeyAction: SettingEnum {}
extension KeyBindingPreset.CommandYAction: SettingEnum {}
extension KeyBindingPreset.OptionDoubleClickAction: SettingEnum {}
/// The command bar label mode is the supplementary row `view.commandBarLabels`
/// (``AppSettings/Keys/viewCommandBarLabels``).
extension CommandBarLayout.LabelMode: SettingEnum {}
