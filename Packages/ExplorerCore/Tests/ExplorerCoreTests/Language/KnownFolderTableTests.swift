import Foundation
import Testing
@testable import ExplorerCore

/// Known-folder data (NAV-042 … NAV-045, SRCH-091).
@Suite("Known folder table")
struct KnownFolderTableTests {
    typealias K = KnownFolderTable

    @Test func shellNamesAreCaseInsensitiveAndUnique() {
        var seen: Set<String> = []
        for entry in K.shellEntries {
            for name in entry.names {
                #expect(seen.insert(name.lowercased()).inserted, "\(name) is listed twice")
                #expect(K.shellEntry(named: name.uppercased()) == entry)
                #expect(K.shellEntry(named: " \(name.lowercased()) ") == entry)
            }
        }
        #expect(K.shellEntry(named: "NoSuchFolder") == nil)
        #expect(K.shellNames.contains("Downloads"))
        #expect(!K.shellNames.contains("Cookies"))
        #expect(K.shellEntry(named: "Startup")?.offersLoginItemsSettings == true)
        #expect(K.shellEntry(named: "Common Startup")?.offersLoginItemsSettings == true)
        #expect(K.shellEntry(named: "Desktop")?.offersLoginItemsSettings == false)
        LocalizationOverride.withLanguage("en") { #expect(K.loginItemsSettingsTitle == "Open Login Items Settings") }
        LocalizationOverride.withLanguage("de") { #expect(K.loginItemsSettingsTitle == "Einstellungen für Anmeldeobjekte öffnen") }
    }

    static let shellTable: [(String, K.Target)] = [
        ("Desktop", .home("Desktop")), ("ThisPCDesktopFolder", .home("Desktop")), ("Downloads", .home("Downloads")),
        ("Personal", .home("Documents")), ("Documents", .home("Documents")), ("DocumentsLibrary", .home("Documents")),
        ("My Music", .home("Music")), ("MusicLibrary", .home("Music")), ("My Pictures", .home("Pictures")),
        ("PicturesLibrary", .home("Pictures")), ("Camera Roll", .home("Pictures")), ("SavedPictures", .home("Pictures")),
        ("My Video", .home("Movies")), ("VideosLibrary", .home("Movies")), ("Profile", .home("")), ("UsersFilesFolder", .home("")),
        ("UserProfiles", .absolute("/Users")), ("Public", .absolute("/Users/Shared")), ("Common Documents", .absolute("/Users/Shared")),
        ("AppData", .home("Library/Application Support")), ("Local AppData", .home("Library/Application Support")),
        ("Cache", .home("Library/Caches")), ("InternetCache", .home("Library/Caches")), ("Fonts", .home("Library/Fonts")),
        ("Common Fonts", .absolute("/Library/Fonts")), ("ProgramFiles", .absolute("/Applications")), ("ProgramFilesX86", .absolute("/Applications")),
        ("AppsFolder", .absolute("/Applications")), ("Common Programs", .absolute("/Applications")), ("UserProgramFiles", .home("Applications")),
        ("Windows", .absolute("/System")), ("System", .absolute("/System/Library")), ("SystemX86", .absolute("/System/Library")),
        ("Startup", .home("Library/LaunchAgents")), ("Common Startup", .absolute("/Library/LaunchAgents")),
        ("SendTo", .provided(.sendTo)), ("Templates", .provided(.templates)), ("Recent", .homeSection(.recent)),
        ("Favorites", .homeSection(.quickAccess)), ("Links", .homeSection(.quickAccess)), ("RecycleBinFolder", .location(.trash)),
        ("MyComputerFolder", .location(.thisMac)), ("NetworkPlacesFolder", .location(.network)), ("Libraries", .location(.libraries)),
        ("Searches", .provided(.savedSearches)), ("Screenshots", .provided(.screenshots)), ("OneDrive", .provided(.oneDrive)),
        ("iCloudDrive", .provided(.iCloudDrive)), ("Utilities", .absolute("/Applications/Utilities")), ("Library", .home("Library")),
        ("ControlPanelFolder", .systemSettings("x-apple.systempreferences:")),
        ("PrintersFolder", .systemSettings("x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")),
        ("History", .noEquivalent), ("Cookies", .noEquivalent), ("Quick Launch", .noEquivalent),
        ("ConnectionsFolder", .noEquivalent), ("ChangeRemoveProgramsFolder", .noEquivalent),
    ]

    @Test(arguments: shellTable)
    func shellTargets(_ name: String, _ target: K.Target) {
        #expect(K.shellEntry(named: name)?.target == target)
    }

    @Test func clsids() {
        #expect(K.clsidLocation("{20D04FE0-3AEA-1069-A2D8-08002B30309D}") == .thisMac)
        #expect(K.clsidLocation("{20d04fe0-3aea-1069-a2d8-08002b30309d}") == .thisMac)
        #expect(K.clsidLocation("{645FF040-5081-101B-9F08-00AA002F954E}") == .trash)
        #expect(K.clsidLocation("{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}") == .network)
        #expect(K.clsidLocation("{f874310e-b6b7-47dc-bc84-b9e6b38f5903}") == .home)
        #expect(K.clsidLocation("{679f85cb-0220-4080-b29b-5540cc05aab6}") == .home)
        #expect(K.clsidLocation("{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}") == .gallery)
        #expect(K.clsidLocation("{ED7BA470-8E54-465E-825C-99712043E01C}") == nil)
        #expect(K.clsidLocation("20D04FE0-3AEA-1069-A2D8-08002B30309D") == nil)
    }

    @Test func knownFolderGUIDs() {
        #expect(K.knownFolder("{FDD39AD0-238F-46AF-ADB4-6C85480369C7}") == .home("Documents"))
        #expect(K.knownFolder("374de290-123f-4565-9164-39c4925e467b") == .home("Downloads"))
        #expect(K.knownFolder("{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}") == .home("Desktop"))
        #expect(K.knownFolder("{33E28130-4E1E-4676-835A-98395C3BC3BB}") == .home("Pictures"))
        #expect(K.knownFolder("{4BD8D571-6D19-48D3-BE97-422220080E43}") == .home("Music"))
        #expect(K.knownFolder("{18989B1D-99B5-455B-841C-AB7C74E4DDFC}") == .home("Movies"))
        #expect(K.knownFolder("{5E6C858F-0E22-4760-9AFE-EA3317B67173}") == .home(""))
        #expect(K.knownFolder("{00000000-0000-0000-0000-000000000000}") == nil)
    }

    @Test func windowsVariables() {
        #expect(K.windowsVariables["APPDATA"] == .home("Library/Application Support"))
        #expect(K.windowsVariables["TEMP"] == .temporaryDirectory)
        #expect(K.windowsVariables["PROGRAMFILES(X86)"] == .absolute("/Applications"))
        #expect(K.windowsVariables["ONEDRIVE"] == .provided(.oneDrive))
        #expect(K.windowsVariables.count == 17)
    }

    @Test func namespaceNames() {
        #expect(K.namespaceEntry(named: "this pc", language: "en")?.target == .location(.thisMac))
        #expect(K.namespaceEntry(named: "Recycle Bin", language: "en")?.target == .location(.trash))
        #expect(K.namespaceEntry(named: "TRASH", language: "en")?.target == .location(.trash))
        #expect(K.namespaceEntry(named: "Recents", language: "en")?.target == .homeSection(.recent))
        #expect(K.namespaceEntry(named: "Papierkorb", language: "de")?.target == .location(.trash))
        #expect(K.namespaceEntry(named: "Dieser Mac", language: "de")?.target == .location(.thisMac))
        #expect(K.namespaceEntry(named: "dieser pc", language: "de")?.target == .location(.thisMac))
        #expect(K.namespaceEntry(named: "Schreibtisch", language: "de")?.target == .home("Desktop"))
        #expect(K.namespaceEntry(named: "Zuletzt benutzt", language: "de")?.target == .homeSection(.recent))
        #expect(K.namespaceEntry(named: "This Mac", language: "de")?.target == .location(.thisMac))
        #expect(K.namespaceEntry(named: "Papierkorb", language: "en") == nil)
        #expect(K.namespaceEntry(named: "Katalog", language: "de")?.target == .location(.gallery))
        #expect(K.namespaceEntry(named: "Videos", language: "en")?.target == .home("Movies"))
        #expect(K.namespaceEntry(named: "Filme", language: "de")?.target == .home("Movies"))
        #expect(K.namespaceEntry(named: "Programme", language: "de")?.target == .location(.special(.applications)))
        #expect(K.namespaceEntry(named: "Dienstprogramme", language: "de")?.target == .location(.special(.utilities)))
        #expect(K.namespaceEntry(named: "Systemsteuerung", language: "de")?.target == .systemSettings(K.systemSettingsURL))
        // NAV-170: the Windows names of Printers and Programs and Features, in English and in the
        // UI language, ignoring case.
        #expect(K.namespaceEntry(named: "Printers", language: "en")?.target == .systemSettings(K.printersSettingsURL))
        #expect(K.namespaceEntry(named: "PRINTERS", language: "de")?.target == .systemSettings(K.printersSettingsURL))
        #expect(K.namespaceEntry(named: "Drucker", language: "de")?.target == .systemSettings(K.printersSettingsURL))
        #expect(K.namespaceEntry(named: "drucker", language: "de")?.target == .systemSettings(K.printersSettingsURL))
        #expect(K.namespaceEntry(named: "programs and features", language: "en")?.target == .location(.special(.applications)))
        #expect(K.namespaceEntry(named: "Programme und Features", language: "de")?.target == .location(.special(.applications)))
        #expect(K.namespaceEntry(named: "programme und features", language: "de")?.target == .location(.special(.applications)))
        #expect(K.namespaceEntry(named: "Programs and Features", language: "de")?.target == .location(.special(.applications)))
        #expect(K.printersSettingsURL == "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")
        #expect(K.namespaceEntry(named: "Schnellzugriff", language: "de")?.target == .location(.home))
        #expect(K.namespaceEntry(named: "Start", language: "de")?.target == .location(.home))
        #expect(K.namespaceEntry(named: "", language: "en") == nil)
        #expect(K.names(of: K.namespaceEntries[0], language: "de") == ["Home", "Start", "Quick access", "Schnellzugriff"])
    }
}
