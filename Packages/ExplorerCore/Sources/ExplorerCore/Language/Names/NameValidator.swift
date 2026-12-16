import Foundation

/// Validates and normalizes item names for a destination volume (NAV-G005, OPS-073, OPS-086,
/// OPS-087, OPS-088, OPS-093, DEV-013, DEV-016, DEV-055, OPS-G027).
///
/// All functions work on **display names** (the form the user sees and types, `/` allowed on
/// Mac volumes). Convert a valid result with ``FileNameCodec/posix(fromDisplay:)`` before it
/// reaches the file system. The 255-byte limit is checked on the POSIX UTF-8 form, which has the
/// same length because `:` and `/` are one byte each.
public enum NameValidator {
    /// A problem or warning found in a proposed name.
    public enum Issue: Hashable, Sendable {
        /// Nothing is left after trimming; the editor reverts to the old name silently.
        case empty
        /// A `:` in a display name on a Mac volume (OPS-086).
        case containsColon
        /// Characters the destination does not allow (only those that occur, in Windows order).
        case invalidCharacters([Character])
        /// A reserved Windows device name such as `CON` or `NUL.txt` (OPS-087).
        case reservedDeviceName(String)
        /// The name is longer than the destination allows.
        case tooLong
        /// A generated name (batch rename, templates, dates such as `12:30`) that contains `:`;
        /// it is refused, never converted silently (NAV-G005 rule 4).
        case generatedNameContainsColon(String)
        /// Warning: the name begins with a dot and hides the item (OPS-093).
        case beginsWithDot
        /// Warning: the extension changes (OPS-088); `nil` = no extension.
        case extensionChange(from: String?, to: String?)
        /// A rule of a cloud provider (OPS-G027).
        case providerRestriction(ProviderReason)

        /// Warnings ask for confirmation; everything else refuses the name.
        public var isWarning: Bool {
            switch self {
            case .beginsWithDot, .extensionChange: true
            default: false
            }
        }

        /// The localized explanation shown in the rename popover or alert.
        public var localizedDescription: String {
            switch self {
            case .empty:
                return loc("validation.empty")
            case .containsColon:
                return loc("validation.colon")
            case .invalidCharacters(let characters):
                return NameValidator.invalidCharactersMessage(characters)
            case .reservedDeviceName:
                return loc("validation.reservedName")
            case .tooLong:
                return loc("validation.tooLong")
            case .generatedNameContainsColon(let name):
                return loc("validation.generatedName \(name)")
            case .beginsWithDot:
                return loc("validation.leadingDot")
            case .extensionChange:
                return loc("validation.extensionChange")
            case .providerRestriction(let reason):
                return reason.localizedDescription
            }
        }

        /// The informative (second) text of the alert, where one exists.
        public var localizedDetail: String? {
            switch self {
            case .generatedNameContainsColon: loc("validation.generatedName.detail")
            case .beginsWithDot: loc("validation.leadingDot.detail")
            default: nil
            }
        }
    }

    /// Why a cloud provider rejects a name or file (OPS-G027).
    public enum ProviderReason: Hashable, Sendable {
        /// Characters the provider rejects.
        case invalidCharacters([Character])
        /// The name starts or ends with a space.
        case leadingOrTrailingSpace
        /// A name the provider reserves (`CON`, `.lock` …).
        case reservedName(String)
        /// The name contains `_vti_` (SharePoint/OneDrive).
        case containsVTI
        /// `desktop.ini` is not synced.
        case desktopIni
        /// Office temporary files (`~$…`) are not synced.
        case officeTemporaryFile
        /// Lock files are not synced.
        case lockFile
        /// The file exceeds the provider's size limit.
        case fileTooLarge

        public var localizedDescription: String {
            switch self {
            case .invalidCharacters(let characters):
                let list = NameValidator.characterList(characters)
                return loc("validation.provider.characters \(list)")
            case .leadingOrTrailingSpace: return loc("validation.provider.spaces")
            case .reservedName(let name): return loc("validation.provider.reservedName \(name)")
            case .containsVTI: return loc("validation.provider.vti")
            case .desktopIni: return loc("validation.provider.desktopIni")
            case .officeTemporaryFile: return loc("validation.provider.officeTemporary")
            case .lockFile: return loc("validation.provider.lockFile")
            case .fileTooLarge: return loc("validation.provider.tooLarge")
            }
        }
    }

    /// The result of ``validate(_:rules:isFolder:originalName:isGenerated:)``.
    public struct Validation: Hashable, Sendable {
        /// The normalized name (trimmed, trailing dots and spaces removed on Windows file
        /// systems), or `nil` when nothing is left.
        public var name: String?
        /// Errors and warnings in display order (errors first).
        public var issues: [Issue]
        /// The normalized name equals the original name up to Unicode normalization: no rename
        /// job is needed (OPS-087, NAV-G005 rule 5).
        public var isUnchanged: Bool

        /// No error (warnings may still ask for confirmation).
        public var isValid: Bool { name != nil && !issues.contains { !$0.isWarning } }
        /// The errors only.
        public var errors: [Issue] { issues.filter { !$0.isWarning } }
        /// The warnings only.
        public var warnings: [Issue] { issues.filter(\.isWarning) }
    }

    /// The Windows reserved device names (with or without extension).
    public static let reservedDeviceNames: Set<String> = {
        var names: Set<String> = ["CON", "PRN", "AUX", "NUL"]
        for digit in 0...9 {
            names.insert("COM\(digit)")
            names.insert("LPT\(digit)")
        }
        return names
    }()

    /// OneDrive's largest file: 250 GB.
    public static let oneDriveMaximumFileSize: Int64 = 250 * 1_073_741_824

    // MARK: - Normalization (OPS-087)

    /// Trims whitespace and newlines; on Windows file systems also removes trailing dots and
    /// spaces, as Windows does. Returns `nil` when nothing is left (revert to the old name).
    public static func normalize(_ name: String, rules: NameRules) -> String? {
        var result = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if rules.stripsTrailingDotsAndSpaces {
            while let last = result.last, last == "." || last == " " {
                result.removeLast()
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Whether two names are the same name up to Unicode normalization (NFC ↔ NFD). A change of
    /// case is a change (OPS-090).
    public static func isSameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.precomposedStringWithCanonicalMapping == rhs.precomposedStringWithCanonicalMapping
    }

    /// Whether two names collide in one folder of a volume with the given case sensitivity
    /// (DEV-013): normalization never distinguishes names; case does only on case-sensitive
    /// volumes.
    public static func namesCollide(_ lhs: String, _ rhs: String, isCaseSensitive: Bool) -> Bool {
        if isCaseSensitive { return isSameName(lhs, rhs) }
        return lhs.precomposedStringWithCanonicalMapping.compare(
            rhs.precomposedStringWithCanonicalMapping,
            options: [.caseInsensitive]
        ) == .orderedSame
    }

    // MARK: - Validation

    /// Validates a proposed display name for a destination.
    ///
    /// - Parameters:
    ///   - proposed: the typed or generated display name.
    ///   - rules: the destination volume's rules.
    ///   - isFolder: folders are exempt from the extension warning (packages are not).
    ///   - originalName: the current name when renaming (enables the unchanged, extension and
    ///     leading-dot checks).
    ///   - isGenerated: the name was produced by MacExplorer (batch rename, templates, "New
    ///     folder (2)", "- Copy"); a `:` in it is refused with the "can't be used" alert.
    public static func validate(
        _ proposed: String,
        rules: NameRules,
        isFolder: Bool,
        originalName: String? = nil,
        isGenerated: Bool = false
    ) -> Validation {
        guard let name = normalize(proposed, rules: rules) else {
            return Validation(name: nil, issues: [.empty], isUnchanged: false)
        }
        let unchanged = originalName.map { isSameName($0, name) } ?? false
        var issues: [Issue] = []

        var invalid = invalidCharacters(in: name, rules: rules)
        var controls: [Character] = []
        for character in name where character.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .control }) {
            if !controls.contains(character) { controls.append(character) }
        }
        if isGenerated, name.contains(":") {
            issues.append(.generatedNameContainsColon(name))
            invalid.removeAll { $0 == ":" }
        }
        if rules.family == .mac, invalid == [":"], controls.isEmpty {
            issues.append(.containsColon)
        } else if !invalid.isEmpty || !controls.isEmpty {
            issues.append(.invalidCharacters(invalid + controls))
        }
        if rules.reservesDeviceNames, let reserved = reservedDeviceName(in: name) {
            issues.append(.reservedDeviceName(reserved))
        }
        if rules.maximumLength.isExceeded(by: FileNameCodec.posix(fromDisplay: name)) {
            issues.append(.tooLong)
        }
        if let provider = rules.provider {
            issues.append(contentsOf: providerReasons(for: name, fileSize: nil, provider: provider).map { .providerRestriction($0) })
        }
        if !unchanged, let originalName {
            if name.hasPrefix("."), !originalName.hasPrefix(".") {
                issues.append(.beginsWithDot)
            }
            if let change = extensionChange(from: originalName, to: name, isFolder: isFolder) {
                issues.append(.extensionChange(from: change.from, to: change.to))
            }
        } else if originalName == nil, name.hasPrefix(".") {
            issues.append(.beginsWithDot)
        }
        let ordered = issues.filter { !$0.isWarning } + issues.filter(\.isWarning)
        return Validation(name: name, issues: ordered, isUnchanged: unchanged)
    }

    /// The characters of `name` that `rules` forbid, without duplicates, in the rules' order.
    public static func invalidCharacters(in name: String, rules: NameRules) -> [Character] {
        let present = Set(name)
        return rules.forbiddenCharacters.filter { present.contains($0) }
    }

    /// The reserved device name `name` denotes (`CON`, `NUL.txt`, `com1.tar.gz` …), if any. The
    /// part before the first dot is compared case-insensitively, trailing spaces ignored.
    public static func reservedDeviceName(in name: String) -> String? {
        let base = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? name
        let trimmed = base.trimmingCharacters(in: .whitespaces).uppercased()
        return reservedDeviceNames.contains(trimmed) ? trimmed : nil
    }

    /// The extension change of a rename (OPS-088), compared case-insensitively; adding or
    /// removing an extension counts. Folders are exempt. Returns `nil` when unchanged.
    public static func extensionChange(from oldName: String, to newName: String, isFolder: Bool) -> (from: String?, to: String?)? {
        guard !isFolder else { return nil }
        let old = NameGenerator.split(oldName, isFolder: false).pathExtension
        let new = NameGenerator.split(newName, isFolder: false).pathExtension
        switch (old, new) {
        case (nil, nil): return nil
        case (let old?, let new?) where old.caseInsensitiveCompare(new) == .orderedSame: return nil
        default: return (old, new)
        }
    }

    // MARK: - Typing and pasting (OPS-086)

    /// Removes the characters the destination rejects from typed or pasted text. `NUL` and other
    /// control characters are always removed. Returns the accepted text and the rejected
    /// characters (for the beep and the popover).
    public static func filterTyped(_ text: String, rules: NameRules) -> (accepted: String, rejected: [Character]) {
        var accepted = ""
        var rejected: [Character] = []
        let forbidden = Set(rules.forbiddenCharacters)
        for character in text {
            let isControl = character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control }
            if forbidden.contains(character) || isControl {
                if !rejected.contains(character) { rejected.append(character) }
            } else {
                accepted.append(character)
            }
        }
        return (accepted, rejected)
    }

    /// The popover text for rejected characters: the colon message on Mac volumes, otherwise
    /// the Windows message listing only the characters invalid on that volume.
    public static func rejectionMessage(for rules: NameRules) -> String {
        rules.family == .mac ? loc("validation.colon") : invalidCharactersMessage(rules.forbiddenCharacters)
    }

    static func invalidCharactersMessage(_ characters: [Character]) -> String {
        let list = characterList(characters)
        return loc("validation.invalidCharacters \(list)")
    }

    /// Characters separated by spaces (`\ / : * ? " < > |`); NUL is written as "NUL".
    static func characterList(_ characters: [Character]) -> String {
        characters.map { $0 == "\u{0}" ? "NUL" : String($0) }.joined(separator: " ")
    }

    // MARK: - Windows destinations (OPS-073, DEV-055)

    /// Whether a name needs attention on a Windows destination: it contains Windows-invalid
    /// characters, is a reserved device name or ends in a dot or a space.
    public static func isWindowsCompatible(_ name: String) -> Bool {
        let windows = NameRules.smbfs
        if !invalidCharacters(in: name, rules: windows).isEmpty { return false }
        if reservedDeviceName(in: name) != nil { return false }
        if let last = name.last, last == "." || last == " " { return false }
        return true
    }

    /// The warning "“a:b.txt” contains characters that Windows doesn’t allow." (DEV-055).
    public static func windowsIncompatibilityMessage(for name: String) -> String {
        loc("validation.windowsCharacters \(name)")
    }

    /// The name *Rename Automatically* writes (OPS-073): invalid characters become `_`, trailing
    /// dots and spaces are removed, a reserved base name gets `_` appended (`CON.txt` →
    /// `CON_.txt`), and the result is NFC-normalized (DEV-055).
    public static func sanitized(_ name: String, rules: NameRules = .smbfs) -> String {
        let forbidden = Set(rules.family == .mac ? NameRules.windowsForbiddenCharacters : rules.forbiddenCharacters)
        var result = String(name.precomposedStringWithCanonicalMapping.map { character -> Character in
            let isControl = character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control }
            return forbidden.contains(character) || isControl ? "_" : character
        })
        while let last = result.last, last == "." || last == " " {
            result.removeLast()
        }
        if reservedDeviceName(in: result) != nil {
            if let dot = result.firstIndex(of: ".") {
                result.insert("_", at: dot)
            } else {
                result.append("_")
            }
        }
        if result.isEmpty { result = "_" }
        return result
    }

    // MARK: - Cloud providers (OPS-G027)

    /// The reasons a provider rejects an item.
    public static func providerReasons(for name: String, fileSize: Int64?, provider: NameRules.CloudProvider) -> [ProviderReason] {
        switch provider {
        case .oneDrive:
            var reasons: [ProviderReason] = []
            let forbidden: [Character] = ["\"", "*", ":", "<", ">", "?", "/", "\\", "|"]
            let present = Set(name)
            let invalid = forbidden.filter { present.contains($0) }
            if !invalid.isEmpty { reasons.append(.invalidCharacters(invalid)) }
            if name.first == " " || name.last == " " { reasons.append(.leadingOrTrailingSpace) }
            let lower = name.lowercased()
            if lower == ".lock" { reasons.append(.lockFile) }
            if let reserved = reservedDeviceName(in: name) { reasons.append(.reservedName(reserved)) }
            if lower.contains("_vti_") { reasons.append(.containsVTI) }
            if lower == "desktop.ini" { reasons.append(.desktopIni) }
            if name.hasPrefix("~$") { reasons.append(.officeTemporaryFile) }
            if let fileSize, fileSize > oneDriveMaximumFileSize { reasons.append(.fileTooLarge) }
            return reasons
        }
    }

    // MARK: - File system constraints (DEV-013)

    /// A reason why an item cannot exist on the destination, found before a copy starts.
    public enum ConstraintViolation: Hashable, Sendable {
        /// The file is larger than the file system allows (FAT32: 4 GiB − 1).
        case fileTooLarge
        /// The name is invalid on the destination.
        case invalidName([Issue])
        /// The destination cannot store symbolic links.
        case symbolicLinksUnsupported
        /// The destination cannot store hard links.
        case hardLinksUnsupported
    }

    /// One item checked by ``constraintViolations(name:fileSize:isFolder:isSymbolicLink:hasHardLinks:rules:)``.
    public static func constraintViolations(
        name: String,
        fileSize: Int64?,
        isFolder: Bool,
        isSymbolicLink: Bool = false,
        hasHardLinks: Bool = false,
        rules: NameRules
    ) -> [ConstraintViolation] {
        var violations: [ConstraintViolation] = []
        if !isFolder, let fileSize, let maximum = rules.maximumFileSize, fileSize > maximum {
            violations.append(.fileTooLarge)
        }
        var errors: [Issue] = []
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = invalidCharacters(in: trimmed, rules: rules)
        if !invalid.isEmpty {
            errors.append(rules.family == .mac && invalid == [":"] ? .containsColon : .invalidCharacters(invalid))
        }
        if rules.reservesDeviceNames, let reserved = reservedDeviceName(in: trimmed) {
            errors.append(.reservedDeviceName(reserved))
        }
        if rules.stripsTrailingDotsAndSpaces, let last = name.last, last == "." || last == " " {
            errors.append(.invalidCharacters([last]))
        }
        if rules.maximumLength.isExceeded(by: FileNameCodec.posix(fromDisplay: name)) {
            errors.append(.tooLong)
        }
        if !errors.isEmpty { violations.append(.invalidName(errors)) }
        if isSymbolicLink, !rules.supportsSymbolicLinks { violations.append(.symbolicLinksUnsupported) }
        if hasHardLinks, !rules.supportsHardLinks { violations.append(.hardLinksUnsupported) }
        return violations
    }

    /// "The file “X” is too large for the destination file system." (DEV-013).
    public static func fileTooLargeMessage(for name: String) -> String {
        loc("validation.fileTooLarge \(name)")
    }

    // MARK: - Volume names (DEV-016)

    /// The outcome of ``validateVolumeName(_:fileSystem:isNetworkVolume:isReadOnly:)``.
    public enum VolumeNameValidation: Hashable, Sendable {
        /// The name to write; FAT names are shown and stored in upper case.
        case valid(String)
        /// Nothing left after trimming; the editor reverts.
        case empty
        /// "The name is too long for this volume."
        case tooLong
        /// Characters the volume format does not allow in its label.
        case invalidCharacters([Character])
        /// Network and read-only volumes: "The volume can't be renamed."
        case cannotRename

        /// The message shown in the rename balloon, if any.
        public var localizedDescription: String? {
            switch self {
            case .valid, .empty: return nil
            case .tooLong: return loc("validation.volume.tooLong")
            case .invalidCharacters(let characters):
                let list = NameValidator.characterList(characters)
                return loc("validation.volume.invalidCharacters \(list)")
            case .cannotRename: return loc("validation.volume.cannotRename")
            }
        }
    }

    /// Validates a new volume name (the pure part of DEV-016, keyed by `volumeTypeName`):
    /// FAT (msdos) 11 characters stored in upper case, exFAT 11 characters, APFS 255 UTF-8
    /// bytes, HFS+ 255 UTF-16 units without `:`; network and read-only volumes cannot be renamed.
    public static func validateVolumeName(
        _ proposed: String,
        fileSystem: String,
        isNetworkVolume: Bool = false,
        isReadOnly: Bool = false
    ) -> VolumeNameValidation {
        let type = fileSystem.lowercased()
        if isNetworkVolume || isReadOnly || type == "ntfs" || type == "smbfs" || type == "webdav" || type == "nfs" || type == "afpfs" {
            return .cannotRename
        }
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .empty }
        switch type {
        case "msdos", "fat", "fat32":
            let forbidden: [Character] = ["\"", "*", "+", ",", ".", "/", ":", ";", "<", "=", ">", "?", "[", "\\", "]", "|"]
            let present = Set(name)
            let invalid = forbidden.filter { present.contains($0) }
            if !invalid.isEmpty { return .invalidCharacters(invalid) }
            let upper = name.uppercased()
            return upper.utf16.count > 11 ? .tooLong : .valid(upper)
        case "exfat":
            let forbidden: [Character] = ["\"", "*", "/", ":", "<", ">", "?", "\\", "|"]
            let present = Set(name)
            let invalid = forbidden.filter { present.contains($0) }
            if !invalid.isEmpty { return .invalidCharacters(invalid) }
            return name.utf16.count > 11 ? .tooLong : .valid(name)
        case "hfs":
            if name.contains(":") { return .invalidCharacters([":"]) }
            return name.utf16.count > 255 ? .tooLong : .valid(name)
        default:
            if name.contains(":") { return .invalidCharacters([":"]) }
            return name.utf8.count > 255 ? .tooLong : .valid(name)
        }
    }
}
