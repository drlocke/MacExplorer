import Foundation
import Testing
@testable import ExplorerCore

/// Volume names (DEV-016) and pre-copy file-system constraints (DEV-013).
@Suite("Volume name validator")
struct VolumeNameValidatorTests {
    typealias V = NameValidator

    @Test func fatNamesAreUpperCaseAndShort() {
        #expect(V.validateVolumeName("usbstick", fileSystem: "msdos") == .valid("USBSTICK"))
        #expect(V.validateVolumeName("abcdefghijk", fileSystem: "msdos") == .valid("ABCDEFGHIJK"))
        #expect(V.validateVolumeName("abcdefghijkl", fileSystem: "msdos") == .tooLong)
        #expect(V.validateVolumeName("a.b", fileSystem: "msdos") == .invalidCharacters(["."]))
        #expect(V.validateVolumeName("  ", fileSystem: "msdos") == .empty)
    }

    @Test func exfatNames() {
        #expect(V.validateVolumeName("My Stick", fileSystem: "exfat") == .valid("My Stick"))
        #expect(V.validateVolumeName("abcdefghijkl", fileSystem: "exfat") == .tooLong)
        #expect(V.validateVolumeName("a:b", fileSystem: "exfat") == .invalidCharacters([":"]))
    }

    @Test func macNames() {
        let long = String(repeating: "é", count: 127)
        #expect(V.validateVolumeName(long, fileSystem: "apfs") == .valid(long))
        #expect(V.validateVolumeName(String(repeating: "é", count: 128), fileSystem: "apfs") == .tooLong)
        #expect(V.validateVolumeName("a:b", fileSystem: "hfs") == .invalidCharacters([":"]))
        #expect(V.validateVolumeName(String(repeating: "é", count: 200), fileSystem: "hfs") == .valid(String(repeating: "é", count: 200)))
    }

    @Test func networkAndReadOnlyVolumesCannotBeRenamed() {
        #expect(V.validateVolumeName("x", fileSystem: "smbfs") == .cannotRename)
        #expect(V.validateVolumeName("x", fileSystem: "apfs", isNetworkVolume: true) == .cannotRename)
        #expect(V.validateVolumeName("x", fileSystem: "apfs", isReadOnly: true) == .cannotRename)
        #expect(V.validateVolumeName("x", fileSystem: "ntfs") == .cannotRename)
    }

    @Test func messages() {
        LocalizationOverride.withLanguage("en") {
            #expect(V.VolumeNameValidation.tooLong.localizedDescription == "The name is too long for this volume.")
            #expect(V.VolumeNameValidation.cannotRename.localizedDescription == "The volume can’t be renamed.")
            #expect(V.VolumeNameValidation.valid("X").localizedDescription == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(V.VolumeNameValidation.tooLong.localizedDescription == "Der Name ist zu lang für dieses Volume.")
            #expect(V.VolumeNameValidation.cannotRename.localizedDescription == "Das Volume kann nicht umbenannt werden.")
            #expect(V.VolumeNameValidation.invalidCharacters([":"]).localizedDescription == "Ein Volumename darf diese Zeichen nicht enthalten: :")
        }
    }
}

@Suite("File system constraints")
struct FileSystemConstraintsTests {
    typealias V = NameValidator
    typealias Rules = NameValidator.NameRules

    @Test func largeFilesOnFAT32() {
        #expect(V.constraintViolations(name: "big.iso", fileSize: 4_294_967_296, isFolder: false, rules: .msdos) == [.fileTooLarge])
        #expect(V.constraintViolations(name: "ok.iso", fileSize: 4_294_967_295, isFolder: false, rules: .msdos) == [])
        #expect(V.constraintViolations(name: "big.iso", fileSize: 10_000_000_000, isFolder: false, rules: .exfat) == [])
        LocalizationOverride.withLanguage("en") {
            #expect(V.fileTooLargeMessage(for: "X") == "The file “X” is too large for the destination file system.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(V.fileTooLargeMessage(for: "X") == "Die Datei „X“ ist zu groß für das Zieldateisystem.")
        }
    }

    @Test func invalidNamesOnWindowsFileSystems() {
        for name in ["a:b.txt", "q?.txt", "dot.", "space ", "CON"] {
            let violations = V.constraintViolations(name: name, fileSize: 1, isFolder: false, rules: .exfat)
            #expect(violations.count == 1, "\(name)")
            if case .invalidName? = violations.first {} else { Issue.record("\(name) should be an invalid name") }
        }
        #expect(V.constraintViolations(name: "a:b.txt", fileSize: 1, isFolder: false, rules: .apfs) == [.invalidName([.containsColon])])
        #expect(V.constraintViolations(name: "dot.", fileSize: 1, isFolder: false, rules: .apfs) == [])
    }

    @Test func linksAndCaseRules() {
        #expect(V.constraintViolations(name: "link", fileSize: nil, isFolder: false, isSymbolicLink: true, rules: .msdos) == [.symbolicLinksUnsupported])
        #expect(V.constraintViolations(name: "hard", fileSize: 1, isFolder: false, hasHardLinks: true, rules: .exfat) == [.hardLinksUnsupported])
        #expect(V.constraintViolations(name: "link", fileSize: nil, isFolder: false, isSymbolicLink: true, rules: .apfs) == [])
        let sensitive = Rules.forFileSystem("apfs", isCaseSensitive: true)
        #expect(!V.namesCollide("a.txt", "A.txt", isCaseSensitive: sensitive.isCaseSensitive))
        #expect(V.namesCollide("a.txt", "A.txt", isCaseSensitive: Rules.apfs.isCaseSensitive))
    }

    @Test func foldersHaveNoSizeLimit() {
        #expect(V.constraintViolations(name: "Folder", fileSize: 10_000_000_000, isFolder: true, rules: .msdos) == [])
    }
}
