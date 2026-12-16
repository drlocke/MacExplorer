import Foundation

extension NameValidator {
    /// The naming and size rules of one destination volume (NAV-G005, OPS-073, OPS-086,
    /// DEV-013, DEV-055, OPS-G027).
    ///
    /// Build the rules from the destination's file system type (`volumeTypeName` /
    /// `statfs.f_fstypename`) with ``forFileSystem(_:windowsRulesEverywhere:isCaseSensitive:maximumNameLength:)``.
    /// Mac file systems (APFS, HFS+, AFP) allow `/` in display names (stored as `:`) and reject
    /// `:`; FAT, exFAT, NTFS, SMB, WebDAV and every other non-Mac file system reject the full
    /// Windows set `\ / : * ? " < > |`, reserved device names and trailing dots and spaces. The
    /// macOS exFAT driver accepts these characters, so MacExplorer validates them itself.
    public struct NameRules: Hashable, Sendable {
        /// Which character rules apply.
        public enum Family: String, Hashable, Codable, Sendable {
            /// APFS, HFS+, AFP: only `:` (in display form) is rejected.
            case mac
            /// Windows rules: `\ / : * ? " < > |`, reserved names, trailing dots and spaces.
            case windows
        }

        /// How the name length limit is measured.
        public enum LengthLimit: Hashable, Codable, Sendable {
            /// UTF-8 bytes of the POSIX form (APFS `NAME_MAX`).
            case utf8Bytes(Int)
            /// UTF-16 code units (HFS+, FAT, exFAT, NTFS, SMB).
            case utf16Units(Int)

            /// The numeric limit.
            public var value: Int {
                switch self {
                case .utf8Bytes(let value), .utf16Units(let value): value
                }
            }

            /// Whether `name` exceeds the limit.
            public func isExceeded(by name: String) -> Bool {
                switch self {
                case .utf8Bytes(let value): name.utf8.count > value
                case .utf16Units(let value): name.utf16.count > value
                }
            }
        }

        /// A cloud provider with its own name rules (OPS-G027).
        public enum CloudProvider: String, Hashable, Codable, Sendable {
            /// OneDrive and SharePoint (the only provider whose rules are verified).
            case oneDrive
        }

        /// The file system type name in lower case (`apfs`, `hfs`, `msdos`, `exfat`, `ntfs`,
        /// `smbfs`, `webdav`, …).
        public var fileSystem: String
        /// The rule family of the file system.
        public var family: Family
        /// The characters rejected in display names, in the order of the Windows message.
        public var forbiddenCharacters: [Character]
        /// Whether CON, PRN, AUX, NUL, COM0–9 and LPT0–9 are refused.
        public var reservesDeviceNames: Bool
        /// Whether trailing dots and spaces are removed (Windows does this silently).
        public var stripsTrailingDotsAndSpaces: Bool
        /// The longest name the file system accepts.
        public var maximumLength: LengthLimit
        /// The largest file the file system can store (FAT32: 4 GiB − 1), `nil` = no limit.
        public var maximumFileSize: Int64?
        /// Whether `a.txt` and `A.txt` can coexist.
        public var isCaseSensitive: Bool
        /// Whether symbolic links can be created.
        public var supportsSymbolicLinks: Bool
        /// Whether hard links can be created.
        public var supportsHardLinks: Bool
        /// Provider rules applied on top (OneDrive domains).
        public var provider: CloudProvider?

        /// Rules for one file system.
        public init(
            fileSystem: String,
            family: Family,
            forbiddenCharacters: [Character],
            reservesDeviceNames: Bool,
            stripsTrailingDotsAndSpaces: Bool,
            maximumLength: LengthLimit,
            maximumFileSize: Int64? = nil,
            isCaseSensitive: Bool = false,
            supportsSymbolicLinks: Bool = true,
            supportsHardLinks: Bool = true,
            provider: CloudProvider? = nil
        ) {
            self.fileSystem = fileSystem
            self.family = family
            self.forbiddenCharacters = forbiddenCharacters
            self.reservesDeviceNames = reservesDeviceNames
            self.stripsTrailingDotsAndSpaces = stripsTrailingDotsAndSpaces
            self.maximumLength = maximumLength
            self.maximumFileSize = maximumFileSize
            self.isCaseSensitive = isCaseSensitive
            self.supportsSymbolicLinks = supportsSymbolicLinks
            self.supportsHardLinks = supportsHardLinks
            self.provider = provider
        }

        /// The Windows character set in the order Windows lists it.
        public static let windowsForbiddenCharacters: [Character] = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]

        /// The largest file on FAT32 (4 GiB − 1 byte).
        public static let fat32MaximumFileSize: Int64 = 4_294_967_295

        /// Mac file systems that allow `/` in display names.
        public static let macFileSystems: Set<String> = ["apfs", "hfs", "afpfs"]

        /// APFS (the default Mac rules).
        public static let apfs = forFileSystem("apfs")
        /// HFS+ (Mac OS Extended).
        public static let hfs = forFileSystem("hfs")
        /// FAT (MS-DOS) volumes.
        public static let msdos = forFileSystem("msdos")
        /// exFAT volumes.
        public static let exfat = forFileSystem("exfat")
        /// NTFS volumes (read-only on macOS).
        public static let ntfs = forFileSystem("ntfs")
        /// SMB shares.
        public static let smbfs = forFileSystem("smbfs")
        /// WebDAV shares.
        public static let webdav = forFileSystem("webdav")

        /// The rules for a destination file system.
        ///
        /// - Parameters:
        ///   - typeName: `volumeTypeName` or `statfs.f_fstypename` (case-insensitive).
        ///   - windowsRulesEverywhere: `files.windowsNameRulesEverywhere` (NAV-G005 rule 3).
        ///   - isCaseSensitive: `volumeSupportsCaseSensitiveNames`, when known.
        ///   - maximumNameLength: `pathconf(_PC_NAME_MAX)`, when known; replaces the default limit.
        public static func forFileSystem(
            _ typeName: String,
            windowsRulesEverywhere: Bool = false,
            isCaseSensitive: Bool? = nil,
            maximumNameLength: Int? = nil
        ) -> NameRules {
            let fileSystem = typeName.lowercased()
            let isMac = macFileSystems.contains(fileSystem)
            let family: Family = (isMac && !windowsRulesEverywhere) ? .mac : .windows
            let length: LengthLimit
            switch fileSystem {
            case "apfs": length = .utf8Bytes(maximumNameLength ?? 255)
            default: length = .utf16Units(maximumNameLength ?? 255)
            }
            let isFAT = fileSystem == "msdos" || fileSystem == "fat" || fileSystem == "fat32"
            let isExFAT = fileSystem == "exfat"
            return NameRules(
                fileSystem: fileSystem,
                family: family,
                forbiddenCharacters: family == .mac ? [":"] : windowsForbiddenCharacters,
                reservesDeviceNames: family == .windows,
                stripsTrailingDotsAndSpaces: family == .windows,
                maximumLength: length,
                maximumFileSize: isFAT ? fat32MaximumFileSize : nil,
                isCaseSensitive: isCaseSensitive ?? false,
                supportsSymbolicLinks: !(isFAT || isExFAT),
                supportsHardLinks: !(isFAT || isExFAT || fileSystem == "smbfs" || fileSystem == "webdav"),
                provider: nil
            )
        }

        /// The same rules with the Windows character rules applied (`files.windowsNameRulesEverywhere`).
        public func applyingWindowsRules() -> NameRules {
            var copy = self
            copy.family = .windows
            copy.forbiddenCharacters = Self.windowsForbiddenCharacters
            copy.reservesDeviceNames = true
            copy.stripsTrailingDotsAndSpaces = true
            return copy
        }

        /// The same rules with a cloud provider's rules on top (OPS-G027).
        public func withProvider(_ provider: CloudProvider?) -> NameRules {
            var copy = self
            copy.provider = provider
            return copy
        }
    }
}
