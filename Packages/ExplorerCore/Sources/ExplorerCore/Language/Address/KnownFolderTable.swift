import Foundation

/// The Windows known-folder names MacExplorer maps to Mac locations: `shell:` names (NAV-043),
/// CLSID locations (NAV-044), Windows environment variables (NAV-042), known-folder GUIDs of
/// `search-ms:` and `.search-ms` files (SRCH-091) and the namespace display names typed into the
/// address bar (NAV-045).
///
/// The table is pure data. Home-relative targets are resolved against the injected home folder;
/// folders that only a service knows (SendTo, Templates, Saved Searches, Screenshots, OneDrive,
/// iCloud Drive) come from ``AddressResolver/Context/providedFolders``.
public enum KnownFolderTable {
    /// Where a known name leads.
    public enum Target: Hashable, Sendable {
        /// A path relative to the home folder (`""` = the home folder itself).
        case home(String)
        /// An absolute path.
        case absolute(String)
        /// A virtual location.
        case location(Location)
        /// Home with a section focused (Recents is not a location, D-33).
        case homeSection(HomeSection)
        /// A System Settings pane (Control Panel, Printers).
        case systemSettings(String)
        /// A folder a service provides.
        case provided(ProvidedFolder)
        /// AirDrop (DEV-139).
        case airDrop
        /// A Windows folder without Mac equivalent (can't-find error with the NAV-043 hint).
        case noEquivalent
    }

    /// The Home sections a navigation can focus.
    public enum HomeSection: String, Hashable, Codable, Sendable {
        /// The Recent section (Recents is not a location, D-33).
        case recent
        /// The Quick access section.
        case quickAccess
    }

    /// Folders whose location is known only at run time.
    public enum ProvidedFolder: String, Hashable, Codable, Sendable, CaseIterable {
        /// `~/Library/Application Support/MacExplorer/SendTo` (DEV-120).
        case sendTo
        /// `~/Library/Application Support/MacExplorer/Templates` (§4.8).
        case templates
        /// The saved-search folder of `SavedSearchStore` (SRCH-089).
        case savedSearches
        /// The `com.apple.screencapture` location, else the Desktop.
        case screenshots
        /// The first `~/Library/CloudStorage/OneDrive-*` root.
        case oneDrive
        /// The iCloud Drive root.
        case iCloudDrive
    }

    /// One `shell:` entry.
    public struct ShellEntry: Hashable, Sendable {
        /// The names after `shell:` (compared case-insensitively).
        public var names: [String]
        /// What the entry opens.
        public var target: Target
        /// The Startup entries add the AutoSuggest row "Open Login Items Settings".
        public var offersLoginItemsSettings: Bool
    }

    /// The System Settings root (Control Panel, `control`).
    public static let systemSettingsURL = "x-apple.systempreferences:"
    /// Printers & Scanners (the settings extension `com.apple.Print-Scan-Settings.extension`,
    /// which accepts `x-apple.systempreferences:` links).
    public static let printersSettingsURL = "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"

    /// "Open Login Items Settings" / „Einstellungen für Anmeldeobjekte öffnen“.
    public static var loginItemsSettingsTitle: String { loc("address.action.loginItems") }

    /// The authoritative `shell:` table (NAV-043).
    public static let shellEntries: [ShellEntry] = [
        ShellEntry(names: ["Desktop", "ThisPCDesktopFolder"], target: .home("Desktop"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Downloads"], target: .home("Downloads"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Personal", "Documents", "DocumentsLibrary"], target: .home("Documents"), offersLoginItemsSettings: false),
        ShellEntry(names: ["My Music", "MusicLibrary"], target: .home("Music"), offersLoginItemsSettings: false),
        ShellEntry(names: ["My Pictures", "PicturesLibrary", "Camera Roll", "SavedPictures"], target: .home("Pictures"), offersLoginItemsSettings: false),
        ShellEntry(names: ["My Video", "VideosLibrary"], target: .home("Movies"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Profile", "UsersFilesFolder"], target: .home(""), offersLoginItemsSettings: false),
        ShellEntry(names: ["UserProfiles"], target: .absolute("/Users"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Public", "Common Documents"], target: .absolute("/Users/Shared"), offersLoginItemsSettings: false),
        ShellEntry(names: ["AppData", "Local AppData"], target: .home("Library/Application Support"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Cache", "InternetCache"], target: .home("Library/Caches"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Fonts"], target: .home("Library/Fonts"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Common Fonts"], target: .absolute("/Library/Fonts"), offersLoginItemsSettings: false),
        ShellEntry(names: ["ProgramFiles", "ProgramFilesX86", "AppsFolder", "Common Programs"], target: .absolute("/Applications"), offersLoginItemsSettings: false),
        ShellEntry(names: ["UserProgramFiles"], target: .home("Applications"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Windows"], target: .absolute("/System"), offersLoginItemsSettings: false),
        ShellEntry(names: ["System", "SystemX86"], target: .absolute("/System/Library"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Startup"], target: .home("Library/LaunchAgents"), offersLoginItemsSettings: true),
        ShellEntry(names: ["Common Startup"], target: .absolute("/Library/LaunchAgents"), offersLoginItemsSettings: true),
        ShellEntry(names: ["SendTo"], target: .provided(.sendTo), offersLoginItemsSettings: false),
        ShellEntry(names: ["Templates"], target: .provided(.templates), offersLoginItemsSettings: false),
        ShellEntry(names: ["Recent"], target: .homeSection(.recent), offersLoginItemsSettings: false),
        ShellEntry(names: ["Favorites", "Links"], target: .homeSection(.quickAccess), offersLoginItemsSettings: false),
        ShellEntry(names: ["RecycleBinFolder"], target: .location(.trash), offersLoginItemsSettings: false),
        ShellEntry(names: ["MyComputerFolder"], target: .location(.thisMac), offersLoginItemsSettings: false),
        ShellEntry(names: ["NetworkPlacesFolder"], target: .location(.network), offersLoginItemsSettings: false),
        ShellEntry(names: ["Libraries"], target: .location(.libraries), offersLoginItemsSettings: false),
        ShellEntry(names: ["Searches"], target: .provided(.savedSearches), offersLoginItemsSettings: false),
        ShellEntry(names: ["Screenshots"], target: .provided(.screenshots), offersLoginItemsSettings: false),
        ShellEntry(names: ["OneDrive"], target: .provided(.oneDrive), offersLoginItemsSettings: false),
        ShellEntry(names: ["iCloudDrive"], target: .provided(.iCloudDrive), offersLoginItemsSettings: false),
        ShellEntry(names: ["Utilities"], target: .absolute("/Applications/Utilities"), offersLoginItemsSettings: false),
        ShellEntry(names: ["Library"], target: .home("Library"), offersLoginItemsSettings: false),
        ShellEntry(names: ["ControlPanelFolder"], target: .systemSettings(systemSettingsURL), offersLoginItemsSettings: false),
        ShellEntry(names: ["PrintersFolder"], target: .systemSettings(printersSettingsURL), offersLoginItemsSettings: false),
        ShellEntry(names: ["History", "Cookies", "Quick Launch", "ConnectionsFolder", "ChangeRemoveProgramsFolder"], target: .noEquivalent, offersLoginItemsSettings: false),
    ]

    /// Every `shell:` name for AutoSuggest, in table order (the Windows-only names without Mac
    /// equivalent are left out).
    public static var shellNames: [String] {
        shellEntries.filter { $0.target != .noEquivalent }.flatMap(\.names)
    }

    /// The entry for a `shell:` name (case-insensitive; `nil` = unknown name).
    public static func shellEntry(named name: String) -> ShellEntry? {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        return shellEntries.first { entry in
            entry.names.contains { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        }
    }

    /// The CLSID locations (NAV-044), keyed by the upper-case GUID in braces.
    public static let clsidLocations: [String: Location] = [
        "{20D04FE0-3AEA-1069-A2D8-08002B30309D}": .thisMac,
        "{645FF040-5081-101B-9F08-00AA002F954E}": .trash,
        "{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}": .network,
        "{F874310E-B6B7-47DC-BC84-B9E6B38F5903}": .home,
        "{679F85CB-0220-4080-B29B-5540CC05AAB6}": .home,
        "{E88865EA-0E1C-4E20-9AA6-EDCD0212C87C}": .gallery,
    ]

    /// The location of a `::{GUID}` (braces required, case-insensitive).
    public static func clsidLocation(_ guid: String) -> Location? {
        let trimmed = guid.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}") else { return nil }
        return clsidLocations[trimmed.uppercased()]
    }

    /// Windows known-folder GUIDs of `.search-ms` scopes and `search-ms:` crumbs (SRCH-091).
    public static let knownFolderGUIDs: [String: Target] = [
        "{FDD39AD0-238F-46AF-ADB4-6C85480369C7}": .home("Documents"),
        "{374DE290-123F-4565-9164-39C4925E467B}": .home("Downloads"),
        "{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}": .home("Desktop"),
        "{33E28130-4E1E-4676-835A-98395C3BC3BB}": .home("Pictures"),
        "{4BD8D571-6D19-48D3-BE97-422220080E43}": .home("Music"),
        "{18989B1D-99B5-455B-841C-AB7C74E4DDFC}": .home("Movies"),
        "{5E6C858F-0E22-4760-9AFE-EA3317B67173}": .home(""),
    ]

    /// The target of a known-folder GUID (braces optional, case-insensitive).
    public static func knownFolder(_ guid: String) -> Target? {
        var trimmed = guid.trimmingCharacters(in: .whitespaces).uppercased()
        if !trimmed.hasPrefix("{") { trimmed = "{" + trimmed + "}" }
        return knownFolderGUIDs[trimmed]
    }

    // MARK: - Windows environment variables (NAV-042)

    /// The Mac equivalent of a Windows variable the environment does not define.
    public enum VariableTarget: Hashable, Sendable {
        /// A path relative to the home folder.
        case home(String)
        /// An absolute path.
        case absolute(String)
        /// The temporary folder.
        case temporaryDirectory
        /// The account name.
        case userName
        /// The computer name.
        case computerName
        /// A folder a service provides at run time.
        case provided(ProvidedFolder)
    }

    /// Windows variable names (upper case) and their Mac expansions.
    public static let windowsVariables: [String: VariableTarget] = [
        "USERPROFILE": .home(""),
        "HOMEPATH": .home(""),
        "HOME": .home(""),
        "APPDATA": .home("Library/Application Support"),
        "LOCALAPPDATA": .home("Library/Application Support"),
        "TEMP": .temporaryDirectory,
        "TMP": .temporaryDirectory,
        "WINDIR": .absolute("/System"),
        "SYSTEMROOT": .absolute("/System"),
        "PROGRAMFILES": .absolute("/Applications"),
        "PROGRAMFILES(X86)": .absolute("/Applications"),
        "PROGRAMDATA": .absolute("/Library/Application Support"),
        "ALLUSERSPROFILE": .absolute("/Library/Application Support"),
        "PUBLIC": .absolute("/Users/Shared"),
        "ONEDRIVE": .provided(.oneDrive),
        "USERNAME": .userName,
        "COMPUTERNAME": .computerName,
    ]

    // MARK: - Namespace names (NAV-045)

    /// A top-level location name typed into the address bar.
    public struct NamespaceEntry: Hashable, Sendable {
        /// String Catalog keys of the names (English and the UI language are compared).
        public var nameKeys: [String]
        /// What the name opens.
        public var target: Target
    }

    /// The namespace names; the order decides nothing (names are unique).
    public static let namespaceEntries: [NamespaceEntry] = [
        NamespaceEntry(nameKeys: [locKey("address.name.home"), locKey("address.name.quickAccess")], target: .location(.home)),
        NamespaceEntry(nameKeys: [locKey("address.name.recents")], target: .homeSection(.recent)),
        NamespaceEntry(nameKeys: [locKey("address.name.gallery")], target: .location(.gallery)),
        NamespaceEntry(nameKeys: [locKey("address.name.thisMac"), locKey("address.name.thisPC"), locKey("address.name.computer")], target: .location(.thisMac)),
        NamespaceEntry(nameKeys: [locKey("address.name.network")], target: .location(.network)),
        NamespaceEntry(nameKeys: [locKey("address.name.trash"), locKey("address.name.recycleBin")], target: .location(.trash)),
        NamespaceEntry(nameKeys: [locKey("address.name.iCloudDrive")], target: .provided(.iCloudDrive)),
        NamespaceEntry(nameKeys: [locKey("address.name.airDrop")], target: .airDrop),
        NamespaceEntry(nameKeys: [locKey("address.name.libraries")], target: .location(.libraries)),
        NamespaceEntry(nameKeys: [locKey("address.name.tags")], target: .location(.allTags)),
        NamespaceEntry(nameKeys: [locKey("address.name.applications")], target: .location(.special(.applications))),
        NamespaceEntry(nameKeys: [locKey("address.name.utilities")], target: .location(.special(.utilities))),
        NamespaceEntry(nameKeys: [locKey("address.name.desktop")], target: .home("Desktop")),
        NamespaceEntry(nameKeys: [locKey("address.name.documents")], target: .home("Documents")),
        NamespaceEntry(nameKeys: [locKey("address.name.downloads")], target: .home("Downloads")),
        NamespaceEntry(nameKeys: [locKey("address.name.movies"), locKey("address.name.videos")], target: .home("Movies")),
        NamespaceEntry(nameKeys: [locKey("address.name.music")], target: .home("Music")),
        NamespaceEntry(nameKeys: [locKey("address.name.pictures")], target: .home("Pictures")),
        NamespaceEntry(nameKeys: [locKey("address.name.library")], target: .home("Library")),
        // Windows-only Control Panel folders open their closest Mac alternative (NAV-170).
        NamespaceEntry(nameKeys: [locKey("address.name.controlPanel")], target: .systemSettings(systemSettingsURL)),
        NamespaceEntry(nameKeys: [locKey("address.name.printers")], target: .systemSettings(printersSettingsURL)),
        NamespaceEntry(nameKeys: [locKey("address.name.programsAndFeatures")], target: .location(.special(.applications))),
    ]

    /// The names of an entry in English and in `language` (duplicates removed).
    public static func names(of entry: NamespaceEntry, language: String) -> [String] {
        var names: [String] = []
        for key in entry.nameKeys {
            let english = LocalizationOverride.withLanguage("en") { locDynamic(key) }
            if !names.contains(english) { names.append(english) }
            let localized = LocalizationOverride.withLanguage(language) { locDynamic(key) }
            if !names.contains(localized) { names.append(localized) }
        }
        return names
    }

    /// The namespace entry whose English or UI-language name equals `input`, ignoring case and
    /// diacritics.
    public static func namespaceEntry(named input: String, language: String) -> NamespaceEntry? {
        let wanted = input.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
        guard !wanted.isEmpty else { return nil }
        return namespaceEntries.first { entry in
            names(of: entry, language: language).contains { name in
                name.precomposedStringWithCanonicalMapping.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
    }
}
