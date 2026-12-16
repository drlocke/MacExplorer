import ExplorerCore
import Foundation

/// One vetted operation that may run with administrator rights (D-55, the allow-list of DEV-204):
/// copy, move, delete, rename, create folder, owner/group, permission bits, ACL entries, BSD
/// flags, extended-attribute removal, directory listing and a closed set of `diskutil`,
/// `sharing` and `mdutil` subcommands. There is no generic command execution.
///
/// Every operation maps to an absolute tool path and an argument array
/// (``executable``/``arguments``); ``validate()`` rejects relative paths, NUL characters, the
/// file-system root and SIP-protected items before anything runs.
public struct PrivilegedCommand: Hashable, Sendable, CustomStringConvertible {
    /// The operations of the allow-list.
    public enum Operation: Hashable, Sendable {
        /// `cp -pPR`: copies an item with its metadata; never replaces (`-n`).
        case copy(source: URL, destination: URL)
        /// `mv -n`: moves an item; never replaces.
        case move(source: URL, destination: URL)
        /// `rm -Rf`: deletes an item permanently (only after the delete confirmation).
        case delete(URL)
        /// `mv -n` inside the same folder.
        case rename(URL, newName: String)
        /// `mkdir`.
        case makeDirectory(URL)
        /// `chown -h [-R] owner[:group]` (PANE-122, DEV-160).
        case changeOwner(URL, owner: String, group: String?, recursive: Bool)
        /// `chgrp -h [-R] group`.
        case changeGroup(URL, group: String, recursive: Bool)
        /// `chmod -h [-R] <octal>` (DEV-158).
        case changeMode(URL, mode: UInt16, recursive: Bool)
        /// `chmod -h +a "<entry>"`: adds an ACL entry in `chmod`'s text form (DEV-162).
        case addACLEntry(URL, entry: String)
        /// `chmod -h -N`: removes the whole ACL.
        case removeACL(URL)
        /// `chflags -h <flags>`: for example `nouchg` in protected locations (DEV-204).
        case setFlags(URL, flags: [String], recursive: Bool)
        /// `chflags -h <octal>`: sets the item's BSD flags to exactly these bits (the engine's
        /// "set flags" primitive); only ``PrivilegedCommand/settableFlagBits`` are accepted.
        case setFlagBits(URL, flags: UInt32)
        /// `xattr -d`: removes one extended attribute (quarantine of items the user does not own, DEV-169).
        case removeExtendedAttribute(URL, name: String)
        /// `ls -1Abp`: lists a folder the user cannot read (DEV-162).
        case listDirectory(URL)
        /// `diskutil <subcommand>` for the listed subcommands only.
        case diskutil(DiskutilSubcommand, arguments: [String])
        /// `sharing -a <path> -S <name> -s 001` (SMB share, DEV-056).
        case shareFolder(URL, name: String)
        /// `sharing -r <name>`.
        case stopSharing(name: String)
        /// `mdutil -i on|off <volume>` (DEV-168).
        case setIndexing(volume: URL, enabled: Bool)
        /// `mdutil -E <volume>` (rebuild the index).
        case eraseIndex(volume: URL)
    }

    /// The `diskutil` subcommands of the allow-list (DEV-016, DEV-019, DEV-022, DEV-171).
    public enum DiskutilSubcommand: String, Hashable, Sendable, CaseIterable {
        case verifyVolume, repairVolume, verifyDisk, repairDisk, rename, enableOwnership, disableOwnership
        case eraseVolume, mount, unmount
    }

    public var operation: Operation

    public init(_ operation: Operation) {
        self.operation = operation
    }

    // MARK: Tool and arguments

    /// The absolute path of the tool.
    public var executable: String {
        switch operation {
        case .copy: "/bin/cp"
        case .move, .rename: "/bin/mv"
        case .delete: "/bin/rm"
        case .makeDirectory: "/bin/mkdir"
        case .changeOwner: "/usr/sbin/chown"
        case .changeGroup: "/usr/bin/chgrp"
        case .changeMode, .addACLEntry, .removeACL: "/bin/chmod"
        case .setFlags, .setFlagBits: "/usr/bin/chflags"
        case .removeExtendedAttribute: "/usr/bin/xattr"
        case .listDirectory: "/bin/ls"
        case .diskutil: "/usr/sbin/diskutil"
        case .shareFolder, .stopSharing: "/usr/sbin/sharing"
        case .setIndexing, .eraseIndex: "/usr/bin/mdutil"
        }
    }

    /// The argument array (options first, `--` before paths where the tool supports it).
    public var arguments: [String] {
        switch operation {
        case .copy(let source, let destination):
            return ["-pPRn", "--", source.path, destination.path]
        case .move(let source, let destination):
            return ["-n", "--", source.path, destination.path]
        case .delete(let url):
            return ["-Rf", "--", url.path]
        case .rename(let url, let newName):
            return ["-n", "--", url.path, url.deletingLastPathComponent().appending(component: FileNameCodec.posix(fromDisplay: newName)).path]
        case .makeDirectory(let url):
            return ["--", url.path]
        case .changeOwner(let url, let owner, let group, let recursive):
            return ["-h"] + (recursive ? ["-R"] : []) + ["--", group.map { "\(owner):\($0)" } ?? owner, url.path]
        case .changeGroup(let url, let group, let recursive):
            return ["-h"] + (recursive ? ["-R"] : []) + ["--", group, url.path]
        case .changeMode(let url, let mode, let recursive):
            return ["-h"] + (recursive ? ["-R"] : []) + [String(mode & 0o7777, radix: 8), url.path]
        case .addACLEntry(let url, let entry):
            return ["-h", "+a", entry, url.path]
        case .removeACL(let url):
            return ["-h", "-N", url.path]
        case .setFlags(let url, let flags, let recursive):
            return ["-h"] + (recursive ? ["-R"] : []) + [flags.joined(separator: ","), url.path]
        case .setFlagBits(let url, let flags):
            return ["-h", String(flags, radix: 8), url.path]
        case .removeExtendedAttribute(let url, let name):
            return ["-d", name, url.path]
        case .listDirectory(let url):
            return ["-1Abp", "--", url.path]
        case .diskutil(let subcommand, let arguments):
            return [subcommand.rawValue] + arguments
        case .shareFolder(let url, let name):
            return ["-a", url.path, "-S", name, "-s", "001"]
        case .stopSharing(let name):
            return ["-r", name]
        case .setIndexing(let volume, let enabled):
            return ["-i", enabled ? "on" : "off", volume.path]
        case .eraseIndex(let volume):
            return ["-E", volume.path]
        }
    }

    /// The items the command changes (for the SIP check and the log).
    public var affectedItems: [URL] {
        switch operation {
        case .copy(_, let destination): [destination]
        case .move(let source, let destination): [source, destination]
        case .delete(let url), .makeDirectory(let url), .removeACL(let url), .listDirectory(let url): [url]
        case .rename(let url, let newName): [url, url.deletingLastPathComponent().appending(component: FileNameCodec.posix(fromDisplay: newName))]
        case .changeOwner(let url, _, _, _), .changeGroup(let url, _, _), .changeMode(let url, _, _), .addACLEntry(let url, _),
             .setFlags(let url, _, _), .setFlagBits(let url, _), .removeExtendedAttribute(let url, _), .shareFolder(let url, _):
            [url]
        case .setIndexing(let volume, _), .eraseIndex(let volume): [volume]
        case .diskutil, .stopSharing: []
        }
    }

    /// Whether the command only reads.
    public var isReadOnly: Bool {
        if case .listDirectory = operation { return true }
        if case .diskutil(let subcommand, _) = operation { return subcommand == .verifyVolume || subcommand == .verifyDisk }
        return false
    }

    public var description: String {
        ([executable] + arguments).joined(separator: " ")
    }

    // MARK: Validation

    /// Checks the command before it runs: absolute paths only, no NUL characters, no empty or
    /// path-separator names, never the root folder as a target of a change, never an item
    /// protected by System Integrity Protection (OPS-066, DEV-161).
    public func validate() throws(ExplorerError) {
        func checkPath(_ url: URL) throws(ExplorerError) {
            let path = url.path
            guard url.isFileURL, path.hasPrefix("/"), !path.contains("\u{0}") else {
                throw ExplorerError(.invalidName, url: url, underlyingDescription: "privileged commands need absolute paths")
            }
        }
        func checkChangeable(_ url: URL) throws(ExplorerError) {
            try checkPath(url)
            let standardized = url.standardizedFileURL.path
            guard standardized != "/", !Self.volumeRootsNeverChanged.contains(standardized) else {
                throw ExplorerError(.protectedBySystem, url: url)
            }
            if SystemProtection.isProtected(url) { throw ExplorerError(.protectedBySystem, url: url) }
        }
        func checkName(_ name: String) throws(ExplorerError) {
            guard !name.isEmpty, !name.contains("/"), !name.contains("\u{0}"), name != ".", name != ".." else {
                throw ExplorerError(.invalidName, itemName: name)
            }
        }
        func checkToken(_ token: String) throws(ExplorerError) {
            // Principal names, flag names, attribute names and ACL entries are single arguments.
            guard !token.isEmpty, !token.contains("\u{0}"), !token.hasPrefix("-") else {
                throw ExplorerError(.invalidName, itemName: token)
            }
        }
        switch operation {
        case .copy(let source, let destination):
            try checkPath(source)
            try checkChangeable(destination)
        case .move(let source, let destination):
            try checkChangeable(source)
            try checkChangeable(destination)
        case .delete(let url), .makeDirectory(let url), .removeACL(let url):
            try checkChangeable(url)
        case .rename(let url, let newName):
            try checkChangeable(url)
            try checkName(newName)
        case .changeOwner(let url, let owner, let group, _):
            try checkChangeable(url)
            try checkToken(owner)
            if let group { try checkToken(group) }
            guard !owner.contains(":") else { throw ExplorerError(.invalidName, itemName: owner) }
        case .changeGroup(let url, let group, _):
            try checkChangeable(url)
            try checkToken(group)
        case .changeMode(let url, _, _):
            try checkChangeable(url)
        case .addACLEntry(let url, let entry):
            try checkChangeable(url)
            try checkToken(entry)
        case .setFlags(let url, let flags, _):
            try checkChangeable(url)
            guard !flags.isEmpty else { throw ExplorerError(.invalidName, url: url) }
            for flag in flags {
                guard Self.allowedFlags.contains(flag) else { throw ExplorerError(.unsupported, itemName: flag) }
            }
        case .setFlagBits(let url, let flags):
            try checkChangeable(url)
            guard flags & ~Self.settableFlagBits == 0 else { throw ExplorerError(.unsupported, itemName: String(flags, radix: 8)) }
        case .removeExtendedAttribute(let url, let name):
            try checkChangeable(url)
            try checkToken(name)
        case .listDirectory(let url):
            try checkPath(url)
        case .diskutil(_, let arguments):
            for argument in arguments { guard !argument.contains("\u{0}") else { throw ExplorerError(.invalidName, itemName: argument) } }
        case .shareFolder(let url, let name):
            try checkChangeable(url)
            try checkToken(name)
        case .stopSharing(let name):
            try checkToken(name)
        case .setIndexing(let volume, _), .eraseIndex(let volume):
            try checkPath(volume)
        }
    }

    /// The BSD flag bits ``Operation/setFlagBits(_:flags:)`` may set: the user-settable flags
    /// (`UF_SETTABLE`: nodump, uchg, uappnd, opaque, hidden …) plus the system immutable, append
    /// and archived flags; never `SF_RESTRICTED` (SIP) or the kernel-managed `UF_COMPRESSED`
    /// and `SF_DATALESS`.
    public static let settableFlagBits: UInt32 = (UInt32(UF_SETTABLE) & ~UInt32(UF_COMPRESSED))
        | UInt32(SF_IMMUTABLE) | UInt32(SF_APPEND) | UInt32(SF_ARCHIVED)

    /// The BSD flags a privileged command may set or clear.
    public static let allowedFlags: Set<String> = [
        "uchg", "nouchg", "uappnd", "nouappnd", "hidden", "nohidden", "nodump", "dump", "schg", "noschg",
    ]

    /// Folders that no privileged command may delete, move or change as a whole.
    static let volumeRootsNeverChanged: Set<String> = [
        "/Applications", "/Library", "/Users", "/Volumes", "/private", "/private/var", "/private/etc", "/private/tmp",
        "/System/Volumes/Data", "/cores", "/opt",
    ]
}

/// One entry of a folder listed with administrator rights (DEV-162).
public struct PrivilegedDirectoryEntry: Hashable, Sendable {
    /// The on-disk (POSIX) name.
    public var name: String
    public var isDirectory: Bool

    public init(name: String, isDirectory: Bool) {
        self.name = name
        self.isDirectory = isDirectory
    }

    /// Parses `ls -1Abp` output: one entry per line, folders with a trailing `/`, non-printable
    /// bytes as C escapes (`\n`, `\\`, `\"`, octal `\303\274`).
    public static func parse(lsOutput: String) -> [PrivilegedDirectoryEntry] {
        lsOutput.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            var text = String(line)
            if text.hasSuffix("\r") { text.removeLast() }
            let isDirectory = text.hasSuffix("/")
            if isDirectory { text.removeLast() }
            let name = unescape(text)
            guard !name.isEmpty, name != ".", name != ".." else { return nil }
            return PrivilegedDirectoryEntry(name: name, isDirectory: isDirectory)
        }
    }

    /// Decodes the escapes of `ls -b` into the original bytes (UTF-8).
    static func unescape(_ text: String) -> String {
        var bytes: [UInt8] = []
        let input = Array(text.utf8)
        var index = 0
        while index < input.count {
            let byte = input[index]
            guard byte == UInt8(ascii: "\\"), index + 1 < input.count else {
                bytes.append(byte)
                index += 1
                continue
            }
            let next = input[index + 1]
            let simple: [UInt8: UInt8] = [
                UInt8(ascii: "n"): 0x0A, UInt8(ascii: "t"): 0x09, UInt8(ascii: "r"): 0x0D, UInt8(ascii: "a"): 0x07,
                UInt8(ascii: "b"): 0x08, UInt8(ascii: "f"): 0x0C, UInt8(ascii: "v"): 0x0B, UInt8(ascii: "\\"): 0x5C,
                UInt8(ascii: "\""): 0x22, UInt8(ascii: "'"): 0x27, UInt8(ascii: "?"): 0x3F,
            ]
            if let value = simple[next] {
                bytes.append(value)
                index += 2
                continue
            }
            var value = 0
            var digits = 0
            while digits < 3, index + 1 + digits < input.count,
                  (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(input[index + 1 + digits]) {
                value = value * 8 + Int(input[index + 1 + digits] - UInt8(ascii: "0"))
                digits += 1
            }
            if digits > 0 {
                bytes.append(UInt8(truncatingIfNeeded: value))
                index += 1 + digits
            } else {
                bytes.append(byte)
                index += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
