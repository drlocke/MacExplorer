import Foundation
import Testing
@testable import ExplorerCore

/// An in-memory file system for the address resolver: case-insensitive like APFS, with
/// localized folder names, other users, apps, tools and URL handlers.
struct AddressResolverFakeProbe: AddressResolver.FileSystemProbe {
    enum Entry: Sendable {
        case folder(localized: String? = nil)
        case package
        case file
        case alias(target: String, isFolder: Bool)
    }

    var entries: [String: Entry]
    var users: [String: String] = ["bob": "/Users/bob"]
    var apps: [String: String] = [
        "textedit": "/System/Applications/TextEdit.app", "calculator": "/System/Applications/Calculator.app",
        "activity monitor": "/System/Applications/Utilities/Activity Monitor.app", "preview": "/System/Applications/Preview.app",
        "safari": "/Applications/Safari.app",
    ]
    var tools: Set<String> = ["ls", "git"]
    var schemes: Set<String> = ["vnc", "ssh", "slack", "mailto", "http", "https"]

    static let standard = AddressResolverFakeProbe(entries: [
        "/": .folder(), "/Users": .folder(localized: "Benutzer"), "/Users/alex": .folder(), "/Users/bob": .folder(),
        "/Users/Shared": .folder(),
        "/Users/alex/Desktop": .folder(localized: "Schreibtisch"), "/Users/alex/Documents": .folder(localized: "Dokumente"),
        "/Users/alex/Downloads": .folder(), "/Users/alex/Downloads/sub": .folder(), "/Users/alex/Music": .folder(localized: "Musik"),
        "/Users/alex/Movies": .folder(localized: "Filme"), "/Users/alex/Pictures": .folder(localized: "Bilder"),
        "/Users/alex/Library": .folder(), "/Users/alex/Library/Application Support": .folder(), "/Users/alex/Library/Caches": .folder(),
        "/Users/alex/Library/Fonts": .folder(), "/Users/alex/Library/LaunchAgents": .folder(), "/Users/alex/Applications": .folder(),
        "/Users/alex/Documents/report.txt": .file, "/Users/alex/Documents/a.zip": .file, "/Users/alex/Documents/Q1:Q2 Folder": .folder(),
        "/Users/alex/Documents/AC:DC": .folder(), "/Users/alex/Documents/12:30 Notes": .folder(), "/Users/alex/Documents/a\\ b": .file,
        "/Users/alex/Documents/Reports": .folder(), "/Users/alex/Documents/~$draft.docx": .file, "/Users/alex/Documents/Reports/2024": .folder(),
        "/Users/alex/Documents/App.app": .package,
        "/Users/alex/Documents/Alias": .alias(target: "/Users/alex/Downloads", isFolder: true),
        "/Users/alex/Documents/FileAlias": .alias(target: "/Users/alex/Documents/report.txt", isFolder: false),
        "/Users/alex/Clash": .folder(), "/Users/alex/Clash/Network": .folder(), "/Users/alex/Clash/Trash": .folder(),
        "/Users/alex/Clash/shell:x": .folder(), "/Users/alex/Clash/notepad": .folder(),
        "/Applications": .folder(localized: "Programme"), "/Applications/Utilities": .folder(localized: "Dienstprogramme"),
        "/Applications/Safari.app": .package, "/System": .folder(), "/System/Library": .folder(), "/Library": .folder(),
        "/Library/Fonts": .folder(), "/Library/Application Support": .folder(), "/Library/LaunchAgents": .folder(),
        "/tmp": .folder(), "/tmp/x": .folder(), "/tmp/a b": .folder(), "/tmp/b": .folder(),
        "/Volumes": .folder(), "/Volumes/USB": .folder(), "/Volumes/share": .folder(), "/Volumes/share/sub": .folder(),
        "/Volumes/share/sub/dir": .folder(), "/var": .folder(), "/var/folders": .folder(), "/var/folders/xx": .folder(),
        "/var/folders/xx/T": .folder(), "/Users/alex/SendTo": .folder(), "/Users/alex/iCloud": .folder(),
    ])

    static func key(_ url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    func canonicalKey(_ url: URL) -> String? {
        let wanted = Self.key(url)
        if entries[wanted] != nil { return wanted }
        return entries.keys.first { $0.lowercased() == wanted.lowercased() }
    }

    func item(at url: URL) async -> AddressResolver.ProbedItem? {
        guard let key = canonicalKey(url), let entry = entries[key] else { return nil }
        let canonical = URL(fileURLWithPath: key)
        switch entry {
        case .folder: return .init(kind: .folder, canonicalURL: canonical)
        case .package: return .init(kind: .package, canonicalURL: canonical)
        case .file: return .init(kind: .file, canonicalURL: canonical)
        case .alias(let target, let isFolder): return .init(kind: .alias(target: URL(fileURLWithPath: target), targetIsFolder: isFolder), canonicalURL: canonical)
        }
    }

    func children(of folder: URL) async -> [AddressResolver.ProbedChild] {
        guard let parent = canonicalKey(folder) else { return [] }
        return entries.compactMap { path, entry in
            let url = URL(fileURLWithPath: path)
            guard path != "/", Self.key(url.deletingLastPathComponent()) == parent else { return nil }
            if case .folder(let localized) = entry {
                return .init(name: url.lastPathComponent, localizedName: localized, isFolder: true)
            }
            return .init(name: url.lastPathComponent, isFolder: false)
        }.sorted { $0.name < $1.name }
    }

    func homeDirectory(forUser name: String) async -> URL? { users[name].map { URL(fileURLWithPath: $0, isDirectory: true) } }
    func applicationURL(named name: String) async -> URL? { apps[name.lowercased()].map { URL(fileURLWithPath: $0) } }
    func executableURL(named name: String) async -> URL? { tools.contains(name) ? URL(fileURLWithPath: "/usr/bin/" + name) : nil }
    func canOpenURLs(withScheme scheme: String) async -> Bool { schemes.contains(scheme) }
}

@Suite("Address resolver", .timeLimit(.minutes(3)))
struct AddressResolverTests {
    typealias R = AddressResolver

    static let documents = URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)
    static let resolver = AddressResolver(probe: AddressResolverFakeProbe.standard)

    static func context(_ location: Location = .folder(documents), language: String = "en", driveLetters: Bool = false) -> R.Context {
        R.Context(
            currentLocation: location,
            homeDirectory: URL(fileURLWithPath: "/Users/alex", isDirectory: true),
            temporaryDirectory: URL(fileURLWithPath: "/var/folders/xx/T/", isDirectory: true),
            userName: "alex",
            computerName: "Office Mac",
            environment: ["HOME": "/Users/alex", "TMPDIR": "/var/folders/xx/T/", "PROJECT": "/Users/alex/Documents"],
            language: language,
            interpretsDriveLetters: driveLetters,
            driveLetters: ["C": URL(fileURLWithPath: "/", isDirectory: true), "E": URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)],
            mountedShares: [],
            volumes: ["USB": URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)],
            providedFolders: [.sendTo: URL(fileURLWithPath: "/Users/alex/SendTo", isDirectory: true), .iCloudDrive: URL(fileURLWithPath: "/Users/alex/iCloud", isDirectory: true)],
            knownTags: [TagRef(name: "Red", color: .red)]
        )
    }

    static func path(_ url: URL) -> String { AddressResolverFakeProbe.key(url) }

    static func describe(_ location: Location) -> String {
        switch location {
        case .folder(let url): return "folder " + path(url)
        case .home: return "home"
        case .thisMac: return "thisMac"
        case .network: return "network"
        case .networkHost(let host): return "host " + host.name
        case .trash: return "trash"
        case .libraries: return "libraries"
        case .library(let id): return "library " + id.rawValue
        case .gallery: return "gallery"
        case .search(let request): return "search '\(request.query)' in \(describe(request.scope))\(request.options.includesSubfolders ? "" : " only")"
        case .archive(let url, let inner): return "archive " + path(url) + "|" + inner
        case .tag(let tag): return "tag " + tag.name
        case .allTags: return "allTags"
        case .special(let id): return "special " + id.rawValue
        case .device(let id, let inner): return "device \(id.rawValue)|\(inner)"
        case .storage(let view): return "storage \(view.mode.rawValue) " + path(view.folder)
        case .comparison(let request): return "comparison \(path(request.left))|\(path(request.right))|\(request.innerPath)"
        case .servers(let group): return "servers " + (group?.uuidString ?? "all")
        }
    }

    static func describe(_ resolution: AddressResolution) -> String {
        switch resolution {
        case .navigate(let location, let selecting, let section):
            var text = describe(location)
            if !selecting.isEmpty { text += " select " + selecting.map(\.rawValue).joined(separator: ",") }
            if let section { text += " section " + section.rawValue }
            return text
        case .reload: return "reload"
        case .openFile(let url): return "open " + path(url)
        case .launchApp(let url, let arguments): return (["launch " + url.lastPathComponent] + arguments).joined(separator: " ")
        case .openTerminal(let folder): return "terminal " + path(folder)
        case .runInTerminal(let command, let folder): return "run \(command) @ " + path(folder)
        case .openURL(let url): return "url " + url.absoluteString
        case .mount(let url, let inner): return "mount " + url.absoluteString + " + " + inner
        case .openSystemSettings(let url): return "settings " + url.absoluteString
        case .openAirDrop: return "airdrop"
        case .newWindow(let location): return "window " + describe(location)
        case .notFound(let notFound):
            var text = "notfound"
            switch notFound.reason {
            case .noWindowsEquivalent?: text += " noEquivalent"
            case .windowsDevicePath?: text += " devicePath"
            case .noHandler?: text += " noHandler"
            case nil: break
            }
            if let suggestion = notFound.suggestion { text += " suggest " + path(suggestion.url) }
            return text
        }
    }

    // MARK: Normalization (NAV-033)

    static let normalizationTable: [(String, String, Bool, Bool)] = [
        ("  /tmp/x\n", "/tmp/x", false, false),
        ("\"/tmp/x\"", "/tmp/x", false, false),
        ("'/tmp/x'", "/tmp/x", false, false),
        ("“/tmp/x”", "/tmp/x", false, false),
        ("„/tmp/x“", "/tmp/x", false, false),
        ("file:///tmp/a%20b", "/tmp/a b", false, false),
        ("file://localhost/tmp/x", "/tmp/x", false, false),
        ("file://server/share", "smb://server/share", false, false),
        ("/tmp//x", "/tmp/x", false, false),
        ("/tmp/x/", "/tmp/x", true, false),
        ("/tmp/x///", "/tmp/x", true, false),
        ("/tmp/a/../b", "/tmp/b", false, false),
        ("/tmp/./x", "/tmp/x", false, false),
        ("/..", "/", false, false),
        ("/", "/", false, false),
        ("smb://server//share", "smb://server/share", false, false),
        ("smb://server/share//sub", "smb://server/share/sub", false, false),
        ("./shell:old", "./shell:old", false, true),
        ("\\\\server\\share", "\\\\server\\share", false, false),
        ("sub//deeper/", "sub/deeper", true, false),
        ("AC:DC", "AC:DC", false, false),
        ("Q1:Q2 Folder/", "Q1:Q2 Folder", true, false),
        ("\"unbalanced", "\"unbalanced", false, false),
    ]

    @Test(arguments: normalizationTable)
    func normalization(_ input: String, _ text: String, _ trailing: Bool, _ forcedRelative: Bool) {
        let normalized = R.normalize(input)
        #expect(normalized.text == text, "\(input)")
        #expect(normalized.hadTrailingSlash == trailing, "\(input)")
        #expect(normalized.isForcedRelative == forcedRelative, "\(input)")
    }

    // MARK: Resolution table (NAV-051)

    static let table: [(String, String)] = [
        // Absolute paths (NAV-040)
        ("/", "folder /"),
        ("~", "folder /Users/alex"),
        ("~/", "folder /Users/alex"),
        ("~/Documents", "folder /Users/alex/Documents"),
        ("~bob", "folder /Users/bob"),
        ("~bob/", "folder /Users/bob"),
        ("~nobody", "notfound"),
        ("~$draft.docx", "open /Users/alex/Documents/~$draft.docx"),
        ("/Users/alex/Documents/report.txt", "open /Users/alex/Documents/report.txt"),
        ("/users/alex/documents", "folder /Users/alex/Documents"),
        ("/Applications/Safari.app", "open /Applications/Safari.app"),
        ("/Applications/Safari.app/", "folder /Applications/Safari.app"),
        ("/Users/alex/Documents/a.zip", "archive /Users/alex/Documents/a.zip|"),
        ("/Users/alex/Documents/a.zip/inner/deep", "archive /Users/alex/Documents/a.zip|inner/deep"),
        ("/Users/alex/Documents/Alias", "folder /Users/alex/Downloads"),
        ("/Users/alex/Documents/Alias/sub", "folder /Users/alex/Downloads/sub"),
        ("/Users/alex/Documents/FileAlias", "open /Users/alex/Documents/FileAlias"),
        ("/Users/alex/Documents/report.txt/x", "notfound"),
        ("/tmp/a\\ b", "folder /tmp/a b"),
        ("/Users/alex/Documents/a\\ b", "open /Users/alex/Documents/a\\ b"),
        ("/Users/alex/Schreibtisch", "folder /Users/alex/Desktop"),
        ("~/Schreibtisch", "folder /Users/alex/Desktop"),
        ("~/schreibtisch", "folder /Users/alex/Desktop"),
        ("/Benutzer/alex/Dokumente/Reports", "folder /Users/alex/Documents/Reports"),
        ("/Users/alex/Documnets", "notfound suggest /Users/alex/Documents"),
        ("/nothing/here", "notfound"),
        ("\\\\?\\C:\\x", "notfound devicePath"),
        ("\\\\.\\PhysicalDrive0", "notfound devicePath"),
        ("\"/Users/alex/Documents\"", "folder /Users/alex/Documents"),
        ("file:///Users/alex/Documents/report.txt", "open /Users/alex/Documents/report.txt"),
        // Relative paths (NAV-041, NAV-G004)
        ("Reports", "folder /Users/alex/Documents/Reports"),
        ("Reports/2024", "folder /Users/alex/Documents/Reports/2024"),
        ("./Reports", "folder /Users/alex/Documents/Reports"),
        ("..", "folder /Users/alex"),
        ("../..", "folder /Users"),
        (".", "reload"),
        ("report.txt", "open /Users/alex/Documents/report.txt"),
        ("Q1:Q2 Folder", "folder /Users/alex/Documents/Q1:Q2 Folder"),
        ("AC:DC", "folder /Users/alex/Documents/AC:DC"),
        ("12:30 Notes", "folder /Users/alex/Documents/12:30 Notes"),
        ("Q1/Q2 Folder", "notfound suggest /Users/alex/Documents/Q1:Q2 Folder"),
        ("./Q1/Q2 Folder", "notfound suggest /Users/alex/Documents/Q1:Q2 Folder"),
        ("/Users/alex/Documents/Q1/Q2 Folder", "notfound suggest /Users/alex/Documents/Q1:Q2 Folder"),
        ("~/Documents/AC/DC", "notfound suggest /Users/alex/Documents/AC:DC"),
        ("/Users/alex/Documents/12/30 Notes", "notfound suggest /Users/alex/Documents/12:30 Notes"),
        ("Reprots", "notfound suggest /Users/alex/Documents/Reports"),
        ("C:", "notfound"),
        ("C:\\Users", "notfound"),
        // Variables (NAV-042)
        ("%APPDATA%", "folder /Users/alex/Library/Application Support"),
        ("%appdata%", "folder /Users/alex/Library/Application Support"),
        ("%LOCALAPPDATA%", "folder /Users/alex/Library/Application Support"),
        ("%TEMP%", "folder /var/folders/xx/T"),
        ("%PROGRAMFILES%", "folder /Applications"),
        ("%PROGRAMFILES(X86)%", "folder /Applications"),
        ("%PUBLIC%", "folder /Users/Shared"),
        ("%PROGRAMDATA%", "folder /Library/Application Support"),
        ("%WINDIR%", "folder /System"),
        ("%USERPROFILE%\\Desktop", "folder /Users/alex/Desktop"),
        ("%HOMEPATH%", "folder /Users/alex"),
        ("$HOME/Documents", "folder /Users/alex/Documents"),
        ("${HOME}/Documents", "folder /Users/alex/Documents"),
        ("%PROJECT%/Reports", "folder /Users/alex/Documents/Reports"),
        ("$home/x", "notfound"),
        ("%UNKNOWN%", "notfound"),
        ("%ONEDRIVE%", "notfound"),
        // shell: (NAV-043)
        ("shell:Downloads", "folder /Users/alex/Downloads"),
        ("shell:downloads", "folder /Users/alex/Downloads"),
        ("shell:Downloads/sub", "folder /Users/alex/Downloads/sub"),
        ("shell:Downloads\\sub", "folder /Users/alex/Downloads/sub"),
        ("shell:My Music", "folder /Users/alex/Music"),
        ("shell:Profile", "folder /Users/alex"),
        ("shell:Common Fonts", "folder /Library/Fonts"),
        ("shell:Recent", "home section recent"),
        ("shell:Favorites", "home section quickAccess"),
        ("shell:RecycleBinFolder", "trash"),
        ("shell:MyComputerFolder", "thisMac"),
        ("shell:ControlPanelFolder", "settings x-apple.systempreferences:"),
        ("shell:PrintersFolder", "settings x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"),
        ("shell:SendTo", "folder /Users/alex/SendTo"),
        ("shell:iCloudDrive", "folder /Users/alex/iCloud"),
        ("shell:Screenshots", "folder /Users/alex/Desktop"),
        ("shell:OneDrive", "notfound noEquivalent"),
        ("shell:Cookies", "notfound noEquivalent"),
        ("shell:NoSuchName", "notfound noEquivalent"),
        ("shell:::{645FF040-5081-101B-9F08-00AA002F954E}", "trash"),
        // CLSID (NAV-044)
        ("::{20D04FE0-3AEA-1069-A2D8-08002B30309D}", "thisMac"),
        ("::{20d04fe0-3aea-1069-a2d8-08002b30309d}", "thisMac"),
        ("::{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}", "network"),
        ("::{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}", "gallery"),
        ("::{ED7BA470-8E54-465E-825C-99712043E01C}", "notfound"),
        // Namespace names (NAV-045)
        ("this pc", "thisMac"),
        ("This Mac", "thisMac"),
        ("computer", "thisMac"),
        ("Recycle Bin", "trash"),
        ("trash", "trash"),
        ("Recents", "home section recent"),
        ("Home", "home"),
        ("Quick access", "home"),
        ("Gallery", "gallery"),
        ("Network", "network"),
        ("Libraries", "libraries"),
        ("Tags", "allTags"),
        ("Applications", "special applications"),
        ("Utilities", "special utilities"),
        ("Desktop", "folder /Users/alex/Desktop"),
        ("Videos", "folder /Users/alex/Movies"),
        ("Library", "folder /Users/alex/Library"),
        ("iCloud Drive", "folder /Users/alex/iCloud"),
        ("AirDrop", "airdrop"),
        ("Control Panel", "settings x-apple.systempreferences:"),
        // Windows-only Control Panel folders (NAV-170)
        ("Printers", "settings x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"),
        ("printers", "settings x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"),
        ("Programs and Features", "special applications"),
        ("PROGRAMS AND FEATURES", "special applications"),
        ("USB", "folder /Volumes/USB"),
        ("alex", "folder /Users/alex"),
        ("Papierkorb", "notfound"),
        // UNC and servers (NAV-049)
        ("\\\\server\\share\\sub\\dir", "mount smb://server/share + sub/dir"),
        ("\\\\server\\share", "mount smb://server/share + "),
        ("\\\\server", "host server"),
        ("\\\\192.168.1.10", "host 192.168.1.10"),
        ("\\\\", "network"),
        ("smb://server", "host server"),
        ("smb://server/share/x", "mount smb://server/share + x"),
        ("cifs://server/share", "mount smb://server/share + "),
        ("afp://mac/Public", "mount afp://mac/Public + "),
        ("nfs://server/export/home", "mount nfs://server/export + home"),
        ("file://server/share", "mount smb://server/share + "),
        ("\\\\host@SSL@443\\DavWWWRoot\\p", "mount https://host:443/ + p"),
        // URLs and handlers (NAV-048, DEVICES-G5)
        ("https://example.com", "url https://example.com"),
        ("http://example.com/a", "url http://example.com/a"),
        ("www.example.com", "url https://www.example.com"),
        ("example.com", "url https://example.com"),
        ("example.de/path", "url https://example.de/path"),
        ("readme.md", "notfound"),
        ("ftp://host/pub", "url ftp://host/pub"),
        ("mailto:a@b.c", "url mailto:a@b.c"),
        ("vnc://host", "url vnc://host"),
        ("ssh://alex@host", "url ssh://alex@host"),
        ("rdp://host", "notfound noHandler"),
        ("x-apple.systempreferences:com.apple.Network-Settings.extension", "settings x-apple.systempreferences:com.apple.Network-Settings.extension"),
        ("slack://open", "url slack://open"),
        ("unknown://x", "notfound"),
        // App URLs (NAV-050, plan §7)
        ("macexplorer://search?q=report&scope=%2Ftmp", "search 'report' in folder /tmp"),
        ("macexplorer://search?query=report&scope=%2Ftmp", "search 'report' in folder /tmp"),
        ("macexplorer://search?q=report", "search 'report' in folder /Users/alex/Documents"),
        ("macexplorer://search?q=x&scope=%2Ftmp&recursive=0", "search 'x' in folder /tmp only"),
        ("macexplorer://search?tag=Red", "tag Red"),
        ("search-ms:query=report", "search 'report' in folder /Users/alex/Documents"),
        ("search-ms:query=report&crumb=location:C%3A%5CUsers", "search 'report' in folder /Users/alex/Documents"),
        ("macexplorer://open?path=/tmp", "folder /tmp"),
        ("macexplorer://open?path=/Users/alex/Documents/report.txt", "open /Users/alex/Documents/report.txt"),
        ("macexplorer://reveal?path=/Users/alex/Documents/report.txt", "folder /Users/alex/Documents select /Users/alex/Documents/report.txt"),
        ("macexplorer://reveal?path=/nope", "notfound"),
        // Tags (SEARCH-G011)
        ("tag:red", "tag Red"),
        ("tag:\"Project X\"", "tag Project X"),
        ("TAG:Red", "tag Red"),
        ("tag:", "notfound"),
        // Programs (NAV-047)
        ("cmd", "terminal /Users/alex/Documents"),
        ("wt", "terminal /Users/alex/Documents"),
        ("terminal", "terminal /Users/alex/Documents"),
        ("zsh -c ls", "run zsh -c ls @ /Users/alex/Documents"),
        ("notepad", "launch TextEdit.app"),
        ("notepad notes.txt", "launch TextEdit.app notes.txt"),
        ("calc", "launch Calculator.app"),
        ("taskmgr", "launch Activity Monitor.app"),
        ("mspaint", "launch Preview.app"),
        ("control", "settings x-apple.systempreferences:"),
        ("control printers", "settings x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"),
        ("regedit", "notfound noEquivalent"),
        ("explorer", "window folder /Users/alex/Documents"),
        ("explorer /tmp", "window folder /tmp"),
        ("Safari", "launch Safari.app"),
        ("safari", "launch Safari.app"),
        ("Activity Monitor", "launch Activity Monitor.app"),
        ("ls -la", "run ls -la @ /Users/alex/Documents"),
        ("git status", "run git status @ /Users/alex/Documents"),
        ("nosuchtool", "notfound"),
        ("", "notfound"),
        ("   ", "notfound"),
    ]

    @Test(arguments: table)
    func resolution(_ input: String, _ expected: String) async {
        let resolution = await Self.resolver.resolve(input, context: Self.context())
        #expect(Self.describe(resolution) == expected, "\(input)")
    }

    @Test func tableIsLargeEnough() {
        #expect(Self.table.count >= 60)
    }

    // MARK: Precedence

    @Test func childrenBeatLocationNamesAndSpecialFormsBeatChildren() async {
        let clash = Self.context(.folder(URL(fileURLWithPath: "/Users/alex/Clash", isDirectory: true)))
        #expect(Self.describe(await Self.resolver.resolve("Network", context: clash)) == "folder /Users/alex/Clash/Network")
        #expect(Self.describe(await Self.resolver.resolve("Trash", context: clash)) == "folder /Users/alex/Clash/Trash")
        #expect(Self.describe(await Self.resolver.resolve("shell:x", context: clash)) == "notfound noEquivalent")
        #expect(Self.describe(await Self.resolver.resolve("./shell:x", context: clash)) == "folder /Users/alex/Clash/shell:x")
        #expect(Self.describe(await Self.resolver.resolve("notepad", context: clash)) == "folder /Users/alex/Clash/notepad")
        #expect(Self.describe(await Self.resolver.resolve("/tmp", context: clash)) == "folder /tmp")
    }

    @Test func virtualLocationsResolveRelativeInputAgainstHome() async {
        let thisMac = Self.context(.thisMac)
        #expect(Self.describe(await Self.resolver.resolve("Documents", context: thisMac)) == "folder /Users/alex/Documents")
        #expect(Self.describe(await Self.resolver.resolve("cmd", context: thisMac)) == "terminal /Users/alex")
        let search = Self.context(.search(SearchRequest(query: "x", scope: .folder(URL(fileURLWithPath: "/tmp", isDirectory: true)))))
        #expect(Self.describe(await Self.resolver.resolve("x", context: search)) == "folder /tmp/x")
        let archive = Self.context(.archive(archiveURL: URL(fileURLWithPath: "/Users/alex/Documents/a.zip"), innerPath: "inner"))
        #expect(Self.describe(await Self.resolver.resolve("Reports", context: archive)) == "folder /Users/alex/Documents/Reports")
        let applications = Self.context(.special(.applications))
        #expect(Self.describe(await Self.resolver.resolve("Utilities", context: applications)) == "folder /Applications/Utilities")
    }

    @Test func germanUINames() async {
        let root = Self.context(.folder(URL(fileURLWithPath: "/", isDirectory: true)), language: "de")
        #expect(Self.describe(await Self.resolver.resolve("Programme", context: root)) == "folder /Applications")
        let german = Self.context(language: "de")
        #expect(Self.describe(await Self.resolver.resolve("Papierkorb", context: german)) == "trash")
        #expect(Self.describe(await Self.resolver.resolve("Dieser Mac", context: german)) == "thisMac")
        #expect(Self.describe(await Self.resolver.resolve("Schreibtisch", context: german)) == "folder /Users/alex/Desktop")
        #expect(Self.describe(await Self.resolver.resolve("Bibliotheken", context: german)) == "libraries")
        #expect(Self.describe(await Self.resolver.resolve("zuletzt benutzt", context: german)) == "home section recent")
        #expect(Self.describe(await Self.resolver.resolve("Programme", context: german)) == "special applications")
        #expect(Self.describe(await Self.resolver.resolve("This Mac", context: german)) == "thisMac")
        let englishRoot = Self.context(.folder(URL(fileURLWithPath: "/", isDirectory: true)))
        #expect(Self.describe(await Self.resolver.resolve("Programme", context: englishRoot)) == "folder /Applications")
    }

    // MARK: Drive letters (NAV-053)

    @Test func driveLetters() async {
        let on = Self.context(driveLetters: true)
        #expect(Self.describe(await Self.resolver.resolve("C:\\Users", context: on)) == "folder /Users")
        #expect(Self.describe(await Self.resolver.resolve("c:/Users", context: on)) == "folder /Users")
        #expect(Self.describe(await Self.resolver.resolve("C:", context: on)) == "folder /")
        #expect(Self.describe(await Self.resolver.resolve("C:\\", context: on)) == "folder /")
        #expect(Self.describe(await Self.resolver.resolve("E:\\", context: on)) == "folder /Volumes/USB")
        #expect(Self.describe(await Self.resolver.resolve("F:\\", context: on)) == "notfound")
        #expect(Self.describe(await Self.resolver.resolve("C:\\Users\\alex\\Documnets", context: on)) == "notfound suggest /Users/alex/Documents")
        #expect(Self.describe(await Self.resolver.resolve("search-ms:query=report&crumb=location:C%3A%5CUsers", context: on)) == "search 'report' in folder /Users")
        #expect(R.isDriveLetterInput("C:\\x"))
        #expect(R.isDriveLetterInput("d:"))
        #expect(!R.isDriveLetterInput("CD:"))
        #expect(!R.isDriveLetterInput("C:x"))
    }

    // MARK: Mounted shares (NAV-049)

    @Test func mountedSharesNavigateAtOnce() async {
        var context = Self.context()
        context.mountedShares = [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/share", isDirectory: true), remountURL: URL(string: "smb://server/share")!)]
        #expect(Self.describe(await Self.resolver.resolve("\\\\server\\share\\sub\\dir", context: context)) == "folder /Volumes/share/sub/dir")
        #expect(Self.describe(await Self.resolver.resolve("smb://SERVER/Share/sub", context: context)) == "folder /Volumes/share/sub")
        #expect(Self.describe(await Self.resolver.resolve("search-ms:query=x&crumb=location:%5C%5Cserver%5Cshare", context: context)) == "search 'x' in folder /Volumes/share")
    }

    // MARK: Archive Utility mode (NAV-007)

    @Test func archiveUtilityMode() async {
        var context = Self.context()
        context.archiveOpenMode = .archiveUtility
        #expect(Self.describe(await Self.resolver.resolve("/Users/alex/Documents/a.zip", context: context)) == "open /Users/alex/Documents/a.zip")
        #expect(Self.describe(await Self.resolver.resolve("/Users/alex/Documents/a.zip/inner", context: context)) == "archive /Users/alex/Documents/a.zip|inner")
        #expect(R.isArchive(URL(fileURLWithPath: "/x/a.tar.gz")))
        #expect(R.isArchive(URL(fileURLWithPath: "/x/a.7z")))
        #expect(R.isArchive(URL(fileURLWithPath: "/x/a.ZIP")))
        #expect(!R.isArchive(URL(fileURLWithPath: "/x/a.dmg")))
        #expect(!R.isArchive(URL(fileURLWithPath: "/x/a.txt")))
    }

    // MARK: Variables and helpers

    @Test func variableExpansion() {
        let context = Self.context()
        let windows = R.expandVariables(in: "%USERPROFILE%\\Desktop", context: context)
        #expect(windows.text == "/Users/alex/Desktop")
        #expect(windows.didExpand)
        #expect(windows.usedWindowsSyntax)
        let unix = R.expandVariables(in: "$HOME/a\\b", context: context)
        #expect(unix.text == "/Users/alex/a\\b")
        #expect(!unix.usedWindowsSyntax)
        #expect(!R.expandVariables(in: "Invoice $5 and 100%", context: context).didExpand)
        #expect(R.expandVariables(in: "%USERNAME%@%COMPUTERNAME%", context: context).text == "alex@Office Mac")
        #expect(R.expandVariables(in: "${NOPE}", context: context).text == "${NOPE}")
        var real = context
        real.environment["APPDATA"] = "/custom"
        #expect(R.expandVariables(in: "%AppData%", context: real).text == "/custom")
        #expect(R.variableNames(context: context).contains("APPDATA"))
        #expect(R.variableNames(context: context).contains("PROJECT"))
    }

    @Test func commandTokens() {
        #expect(R.commandTokens("ls -la") == ["ls", "-la"])
        #expect(R.commandTokens("open \"a b\" 'c d' e\\ f") == ["open", "a b", "c d", "e f"])
        #expect(R.commandTokens("  x  ") == ["x"])
        #expect(R.commandTokens("echo \"\"") == ["echo", ""])
        #expect(R.shellUnescaped("a\\ b\\(1\\)") == "a b(1)")
        #expect(R.shellUnescaped("trailing\\") == "trailing\\")
        #expect(R.levenshtein("kitten", "sitting") == 3)
        #expect(R.levenshtein("", "abc") == 3)
    }

    @Test func actionTitles() {
        LocalizationOverride.withLanguage("en") {
            #expect(AddressResolution.navigate(.home).actionTitle() == "Open Folder")
            #expect(AddressResolution.openFile(URL(fileURLWithPath: "/a.txt")).actionTitle(handlerName: "TextEdit") == "Open with TextEdit")
            #expect(AddressResolution.openTerminal(folder: URL(fileURLWithPath: "/")).actionTitle() == "Run in Terminal")
            #expect(AddressResolution.runInTerminal(command: "ls -la", folder: URL(fileURLWithPath: "/")).actionTitle() == "Run “ls” in Terminal")
            #expect(AddressResolution.openURL(URL(string: "https://x.com")!).actionTitle(handlerName: "Safari") == "Open in Safari")
            #expect(AddressResolution.notFound(.init(input: "x")).actionTitle() == nil)
            #expect(AddressResolution.NotFound(input: "shell:Cookies", reason: .noWindowsEquivalent).localizedHint == "This Windows folder has no equivalent on the Mac.")
            #expect(AddressResolution.NotFound(input: "vnc://host", reason: .noHandler).localizedHint == "There’s no app on this Mac to open “vnc://host”.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AddressResolution.navigate(.home).actionTitle() == "Ordner öffnen")
            #expect(AddressResolution.openFile(URL(fileURLWithPath: "/a.txt")).actionTitle(handlerName: "TextEdit") == "Mit TextEdit öffnen")
            #expect(AddressResolution.runInTerminal(command: "ls", folder: URL(fileURLWithPath: "/")).actionTitle() == "„ls“ im Terminal ausführen")
            #expect(AddressResolution.openURL(URL(string: "https://x.com")!).actionTitle(handlerName: "Safari") == "In Safari öffnen")
            #expect(AddressResolution.NotFound(input: "x", reason: .windowsDevicePath).localizedHint == "Windows-Gerätepfade werden unter macOS nicht unterstützt.")
            #expect(AddressResolution.NotFound(input: "shell:Cookies", reason: .noWindowsEquivalent).localizedHint == "Dieser Windows-Ordner hat auf dem Mac keine Entsprechung.")
        }
    }

    @Test func colonSuggestionCarriesTheDisplayName() async {
        let resolution = await Self.resolver.resolve("Q1/Q2 Folder", context: Self.context())
        guard case .notFound(let notFound) = resolution, let suggestion = notFound.suggestion else {
            Issue.record("expected a suggestion")
            return
        }
        #expect(suggestion.displayName == "Q1/Q2 Folder")
        #expect(notFound.input == "Q1/Q2 Folder")
        #expect(Self.describe(suggestion.target) == "folder /Users/alex/Documents/Q1:Q2 Folder")
    }

    /// NAV-G004 criterion 2: the absolute display form gets the same "Go to “Q1/Q2 Folder”".
    @Test func absoluteColonSuggestionCarriesTheDisplayName() async {
        let resolution = await Self.resolver.resolve("/Users/alex/Documents/Q1/Q2 Folder", context: Self.context(.folder(URL(fileURLWithPath: "/tmp", isDirectory: true))))
        guard case .notFound(let notFound) = resolution, let suggestion = notFound.suggestion else {
            Issue.record("expected a suggestion")
            return
        }
        #expect(suggestion.displayName == "Q1/Q2 Folder")
        #expect(notFound.input == "/Users/alex/Documents/Q1/Q2 Folder")
        #expect(Self.describe(suggestion.target) == "folder /Users/alex/Documents/Q1:Q2 Folder")
    }
}
