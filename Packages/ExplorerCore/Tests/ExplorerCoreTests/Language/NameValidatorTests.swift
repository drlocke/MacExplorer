import Foundation
import Testing
@testable import ExplorerCore

/// Name rules for Mac and Windows destinations (NAV-G005, OPS-073, OPS-086, OPS-087, OPS-088,
/// OPS-093, DEV-055, OPS-G027).
@Suite("Name validator")
struct NameValidatorTests {
    typealias V = NameValidator
    typealias Rules = NameValidator.NameRules

    // MARK: Rules per file system

    @Test(arguments: ["apfs", "hfs", "afpfs", "APFS"])
    func macFileSystems(_ type: String) {
        let rules = Rules.forFileSystem(type)
        #expect(rules.family == .mac)
        #expect(rules.forbiddenCharacters == [":"])
        #expect(!rules.reservesDeviceNames)
        #expect(!rules.stripsTrailingDotsAndSpaces)
    }

    @Test(arguments: ["msdos", "exfat", "ntfs", "smbfs", "webdav", "nfs", "cd9660", "somethingelse"])
    func windowsFileSystems(_ type: String) {
        let rules = Rules.forFileSystem(type)
        #expect(rules.family == .windows)
        #expect(rules.forbiddenCharacters == ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"])
        #expect(rules.reservesDeviceNames)
        #expect(rules.stripsTrailingDotsAndSpaces)
    }

    @Test func windowsRulesEverywhere() {
        let rules = Rules.forFileSystem("apfs", windowsRulesEverywhere: true)
        #expect(rules.family == .windows)
        #expect(Rules.apfs.applyingWindowsRules() == rules)
    }

    @Test func limitsAndCapabilities() {
        #expect(Rules.apfs.maximumLength == .utf8Bytes(255))
        #expect(Rules.hfs.maximumLength == .utf16Units(255))
        #expect(Rules.msdos.maximumFileSize == 4_294_967_295)
        #expect(Rules.exfat.maximumFileSize == nil)
        #expect(!Rules.msdos.supportsSymbolicLinks)
        #expect(!Rules.exfat.supportsHardLinks)
        #expect(Rules.apfs.supportsSymbolicLinks)
        #expect(Rules.forFileSystem("apfs", isCaseSensitive: true).isCaseSensitive)
        #expect(Rules.forFileSystem("apfs", maximumNameLength: 100).maximumLength == .utf8Bytes(100))
        #expect(Rules.smbfs.withProvider(.oneDrive).provider == .oneDrive)
    }

    // MARK: Colons and slashes (NAV-G005)

    @Test func macVolumes() {
        #expect(V.validate("AC/DC Live.txt", rules: .apfs, isFolder: false).isValid)
        #expect(V.validate("AC:DC.txt", rules: .apfs, isFolder: false).errors == [.containsColon])
        #expect(V.validate("AC/DC.txt", rules: .hfs, isFolder: false).isValid)
        #expect(V.validate("AC/DC.txt", rules: Rules.apfs.applyingWindowsRules(), isFolder: false).errors == [.invalidCharacters(["/"])])
    }

    @Test func windowsVolumesListOnlyTheInvalidCharacters() {
        for character in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"] {
            let validation = V.validate("a\(character)b.txt", rules: .exfat, isFolder: false)
            #expect(validation.errors == [.invalidCharacters([Character(character)])], "\(character)")
        }
        let many = V.validate("a?b*c?.txt", rules: .exfat, isFolder: false)
        #expect(many.errors == [.invalidCharacters(["*", "?"])])
    }

    @Test func generatedNamesWithColonsAreRefused() {
        let validation = V.validate("Meeting 12:30.txt", rules: .apfs, isFolder: false, isGenerated: true)
        #expect(validation.errors == [.generatedNameContainsColon("Meeting 12:30.txt")])
        #expect(!validation.isValid)
        let windows = V.validate("12:30?.txt", rules: .exfat, isFolder: false, isGenerated: true)
        #expect(windows.errors == [.generatedNameContainsColon("12:30?.txt"), .invalidCharacters(["?"])])
        LocalizationOverride.withLanguage("en") {
            #expect(V.Issue.generatedNameContainsColon("12:30").localizedDescription == "The name “12:30” can’t be used.")
            #expect(V.Issue.generatedNameContainsColon("12:30").localizedDetail == "Try using a name with fewer characters, or with no punctuation marks.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(V.Issue.generatedNameContainsColon("12:30").localizedDescription == "Der Name „12:30“ kann nicht verwendet werden.")
            #expect(V.Issue.generatedNameContainsColon("12:30").localizedDetail == "Versuche einen Namen mit weniger Zeichen oder ohne Satzzeichen.")
        }
    }

    @Test func messages() {
        LocalizationOverride.withLanguage("en") {
            #expect(V.rejectionMessage(for: .apfs) == "A file name can’t contain a colon (:).")
            #expect(V.rejectionMessage(for: .exfat) == "A file name can’t contain any of the following characters: \\ / : * ? \" < > |")
            #expect(V.Issue.invalidCharacters(["?"]).localizedDescription == "A file name can’t contain any of the following characters: ?")
            #expect(V.Issue.tooLong.localizedDescription == "The name is too long.")
            #expect(V.Issue.reservedDeviceName("CON").localizedDescription == "The specified device name is invalid.")
            #expect(V.windowsIncompatibilityMessage(for: "a:b.txt") == "“a:b.txt” contains characters that Windows doesn’t allow.")
            #expect(V.Issue.invalidCharacters(["\u{0}"]).localizedDescription.hasSuffix("NUL"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(V.rejectionMessage(for: .apfs) == "Ein Dateiname darf keinen Doppelpunkt (:) enthalten.")
            #expect(V.rejectionMessage(for: .exfat) == "Ein Dateiname darf keines der folgenden Zeichen enthalten: \\ / : * ? \" < > |")
            #expect(V.Issue.tooLong.localizedDescription == "Der Name ist zu lang.")
            #expect(V.Issue.reservedDeviceName("NUL").localizedDescription == "Der angegebene Gerätename ist ungültig.")
            #expect(V.windowsIncompatibilityMessage(for: "a:b.txt") == "„a:b.txt“ enthält Zeichen, die Windows nicht erlaubt.")
            #expect(V.Issue.beginsWithDot.localizedDescription.hasPrefix("Möchtest du wirklich einen Namen verwenden"))
            #expect(V.Issue.beginsWithDot.localizedDetail?.hasPrefix("Das Objekt wird ausgeblendet") == true)
            #expect(V.Issue.extensionChange(from: "txt", to: "md").localizedDescription.contains("Dateinamenerweiterung"))
        }
    }

    // MARK: Typing and pasting (OPS-086)

    @Test func filteringTypedText() {
        let mac = V.filterTyped("a:b?c", rules: .apfs)
        #expect(mac.accepted == "ab?c")
        #expect(mac.rejected == [":"])
        let windows = V.filterTyped("a:b?c/d", rules: .exfat)
        #expect(windows.accepted == "abcd")
        #expect(windows.rejected == [":", "?", "/"])
        let control = V.filterTyped("a\u{0}b\tc", rules: .apfs)
        #expect(control.accepted == "abc")
        #expect(control.rejected == ["\u{0}", "\t"])
        #expect(V.filterTyped("AC/DC", rules: .apfs).accepted == "AC/DC")
    }

    @Test func length() {
        #expect(V.validate(String(repeating: "a", count: 255), rules: .apfs, isFolder: false).isValid)
        #expect(V.validate(String(repeating: "a", count: 256), rules: .apfs, isFolder: false).errors == [.tooLong])
        let multibyte = String(repeating: "é", count: 128)
        #expect(V.validate(multibyte, rules: .apfs, isFolder: false).errors == [.tooLong])
        #expect(V.validate(multibyte, rules: .hfs, isFolder: false).isValid)
        #expect(V.validate(String(repeating: "/", count: 255), rules: .apfs, isFolder: false).isValid)
    }

    // MARK: Normalization (OPS-087)

    @Test func normalization() {
        #expect(V.normalize("  a.txt \n", rules: .apfs) == "a.txt")
        #expect(V.normalize("name.", rules: .apfs) == "name.")
        #expect(V.normalize("name.", rules: .msdos) == "name")
        #expect(V.normalize("name. . ", rules: .exfat) == "name")
        #expect(V.normalize("   ", rules: .apfs) == nil)
        #expect(V.normalize("...", rules: .smbfs) == nil)
        #expect(V.validate("   ", rules: .apfs, isFolder: false).errors == [.empty])
        #expect(V.validate("name.", rules: .msdos, isFolder: false).name == "name")
    }

    @Test func reservedNames() {
        for name in ["CON", "PRN", "AUX", "NUL", "COM0", "COM9", "LPT1", "con.txt", "NUL.txt", "com1.tar.gz", "CON .txt"] {
            #expect(V.validate(name, rules: .msdos, isFolder: false).errors.contains { if case .reservedDeviceName = $0 { true } else { false } }, "\(name)")
            #expect(V.validate(name, rules: .apfs, isFolder: false).isValid, "\(name) on APFS")
        }
        for name in ["CONSOLE.txt", "COM10", "nul-file.txt", "LPT"] {
            #expect(V.reservedDeviceName(in: name) == nil, "\(name)")
        }
        #expect(V.reservedDeviceName(in: "nul.txt") == "NUL")
    }

    @Test func unchangedAndCaseChanges() {
        let nfd = "Cafe\u{0301}.txt"
        let nfc = "Café.txt"
        #expect(V.validate(nfd, rules: .apfs, isFolder: false, originalName: nfc).isUnchanged)
        #expect(!V.validate("report.txt", rules: .apfs, isFolder: false, originalName: "Report.txt").isUnchanged)
        #expect(V.isSameName(nfd, nfc))
        #expect(!V.isSameName("a", "A"))
        #expect(V.namesCollide("a.txt", "A.txt", isCaseSensitive: false))
        #expect(!V.namesCollide("a.txt", "A.txt", isCaseSensitive: true))
        #expect(V.namesCollide(nfd, nfc, isCaseSensitive: true))
    }

    // MARK: Warnings (OPS-088, OPS-093)

    @Test func extensionChanges() {
        #expect(V.extensionChange(from: "a.txt", to: "a.md", isFolder: false)! == ("txt", "md"))
        #expect(V.extensionChange(from: "a.txt", to: "b.TXT", isFolder: false) == nil)
        #expect(V.extensionChange(from: "README", to: "README.md", isFolder: false)! == (nil, "md"))
        #expect(V.extensionChange(from: "a.txt", to: "a", isFolder: false)! == ("txt", nil))
        #expect(V.extensionChange(from: "Folder", to: "Folder.v2", isFolder: true) == nil)
        #expect(V.extensionChange(from: "App.app", to: "App.zip", isFolder: false) != nil)
        let validation = V.validate("a.md", rules: .apfs, isFolder: false, originalName: "a.txt")
        #expect(validation.isValid)
        #expect(validation.warnings == [.extensionChange(from: "txt", to: "md")])
    }

    @Test func leadingDots() {
        #expect(V.validate(".hidden", rules: .apfs, isFolder: false, originalName: "visible").warnings == [.beginsWithDot])
        #expect(V.validate(".hidden2", rules: .apfs, isFolder: true, originalName: ".hidden").warnings == [])
        #expect(V.validate(".htaccess", rules: .apfs, isFolder: false).warnings == [.beginsWithDot])
        #expect(V.validate(".htaccess", rules: .apfs, isFolder: false).isValid)
        #expect(V.Issue.beginsWithDot.isWarning)
        #expect(!V.Issue.tooLong.isWarning)
    }

    // MARK: Rename automatically (OPS-073, DEV-055)

    @Test func sanitizing() {
        #expect(V.sanitized("a?b.txt") == "a_b.txt")
        #expect(V.sanitized("CON.txt") == "CON_.txt")
        #expect(V.sanitized("CON") == "CON_")
        #expect(V.sanitized("name.") == "name")
        #expect(V.sanitized("a:b.txt") == "a_b.txt")
        #expect(V.sanitized("trailing space ") == "trailing space")
        #expect(V.sanitized("Cafe\u{0301}.txt") == "Café.txt")
        #expect(V.sanitized("Cafe\u{0301}.txt").unicodeScalars.count == 8)
        #expect(V.sanitized("...") == "_")
        #expect(V.sanitized("a|b", rules: .apfs) == "a_b")
        #expect(V.isWindowsCompatible("report.txt"))
        #expect(!V.isWindowsCompatible("a:b.txt"))
        #expect(!V.isWindowsCompatible("name."))
        #expect(!V.isWindowsCompatible("PRN.doc"))
    }

    // MARK: Providers (OPS-G027)

    @Test func oneDriveRules() {
        #expect(V.providerReasons(for: "a:b.txt", fileSize: nil, provider: .oneDrive) == [.invalidCharacters([":"])])
        #expect(V.providerReasons(for: "desktop.ini", fileSize: nil, provider: .oneDrive) == [.desktopIni])
        #expect(V.providerReasons(for: "~$x.docx", fileSize: nil, provider: .oneDrive) == [.officeTemporaryFile])
        #expect(V.providerReasons(for: " lead.txt", fileSize: nil, provider: .oneDrive) == [.leadingOrTrailingSpace])
        #expect(V.providerReasons(for: ".lock", fileSize: nil, provider: .oneDrive) == [.lockFile])
        #expect(V.providerReasons(for: "a_vti_b", fileSize: nil, provider: .oneDrive) == [.containsVTI])
        #expect(V.providerReasons(for: "AUX.txt", fileSize: nil, provider: .oneDrive) == [.reservedName("AUX")])
        #expect(V.providerReasons(for: "big.iso", fileSize: 300 * 1_073_741_824, provider: .oneDrive) == [.fileTooLarge])
        #expect(V.providerReasons(for: "fine.txt", fileSize: 10, provider: .oneDrive) == [])
        let rules = Rules.smbfs.withProvider(.oneDrive)
        #expect(V.validate("desktop.ini", rules: rules, isFolder: false).errors == [.providerRestriction(.desktopIni)])
        LocalizationOverride.withLanguage("de") {
            #expect(V.ProviderReason.desktopIni.localizedDescription == "Dateien mit dem Namen „desktop.ini“ können nicht synchronisiert werden.")
            #expect(V.ProviderReason.invalidCharacters([":", "?"]).localizedDescription == "Der Name enthält Zeichen, die OneDrive nicht erlaubt: : ?")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(V.ProviderReason.fileTooLarge.localizedDescription == "The file is larger than 250 GB.")
        }
    }
}
