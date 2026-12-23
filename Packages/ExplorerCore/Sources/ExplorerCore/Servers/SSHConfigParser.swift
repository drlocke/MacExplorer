import Foundation

/// A host of an SSH client configuration (SRV-009).
public struct SSHConfigHost: Hashable, Sendable, Identifiable {
    /// The name after `Host`, as typed after `ssh`.
    public var alias: String
    /// `HostName`.
    public var hostName: String?
    /// `User`.
    public var user: String?
    /// `Port`.
    public var port: Int?

    /// A host.
    public init(alias: String, hostName: String? = nil, user: String? = nil, port: Int? = nil) {
        self.alias = alias
        self.hostName = hostName
        self.user = user
        self.port = port
    }

    public var id: String { alias }

    /// The entry of the server list: Terminal connects with the alias, so keys, jump hosts and
    /// every other setting of the file apply.
    public var server: ServerEntry {
        ServerEntry(name: alias, address: hostName ?? alias, system: .linux, ways: [ServerWay(kind: .ssh, userName: user, port: port, sshAlias: alias)])
    }
}

/// Reads the hosts of an SSH client configuration (`ssh_config(5)`) without running anything.
///
/// Hosts are the plain names after `Host`; patterns (`*`, `?`, `!`) name no host, but their
/// values count for the hosts they match. The first value found wins, like in `ssh`. `Match`
/// blocks are skipped: they can depend on commands.
public enum SSHConfigParser {
    /// A file of an `Include` line.
    public struct File: Hashable, Sendable {
        /// The identity that finds circles (the path).
        public var id: String
        public var text: String

        public init(id: String, text: String) {
            self.id = id
            self.text = text
        }
    }

    /// How deep files may include each other (the limit of `ssh`).
    public static let maximumDepth = 16
    /// The most hosts read.
    public static let maximumHosts = 2_000

    private struct Block {
        /// Every list must match; the lists of the including blocks come first.
        var conditions: [[String]]
        /// The names of the block's own `Host` line.
        var names: [String] = []
        var values: [String: String] = [:]
        /// `Match`: never applied.
        var isSkipped = false

        func matches(_ alias: String) -> Bool {
            !isSkipped && conditions.allSatisfy { SSHConfigParser.matches(alias, patterns: $0) }
        }
    }

    /// The hosts of `file` in the order of the file. `include` returns the files of the argument
    /// of an `Include` line.
    public static func hosts(in file: File, include: (String) -> [File]) -> [SSHConfigHost] {
        var blocks: [Block] = [Block(conditions: [])]
        read(file, outer: Block(conditions: []), open: [file.id], blocks: &blocks, include: include)
        var seen = Set<String>()
        var hosts: [SSHConfigHost] = []
        for block in blocks where !block.isSkipped {
            for alias in block.names where hosts.count < maximumHosts && ServerValidation.isValidHost(alias) && block.matches(alias) && seen.insert(alias).inserted {
                let matching = blocks.filter { $0.matches(alias) }
                func value(_ key: String) -> String? { matching.lazy.compactMap { $0.values[key] }.first }
                let hostName = value("hostname").map { $0.replacingOccurrences(of: "%h", with: alias).replacingOccurrences(of: "%%", with: "%") }
                hosts.append(SSHConfigHost(
                    alias: alias, hostName: hostName.flatMap { ServerValidation.isValidHost($0) && $0 != alias ? $0 : nil },
                    user: value("user").flatMap { ServerValidation.isValidUser($0, for: .ssh) ? $0 : nil },
                    port: value("port").flatMap { Int($0) }.flatMap { ServerValidation.isValidPort($0) && $0 != 22 ? $0 : nil }
                ))
            }
        }
        return hosts
    }

    private static func read(_ file: File, outer: Block, open: [String], blocks: inout [Block], include: (String) -> [File]) {
        // Values before the first Host line belong to the including block.
        blocks.append(Block(conditions: outer.conditions, isSkipped: outer.isSkipped))
        for line in file.text.split(whereSeparator: \.isNewline) {
            guard let (keyword, arguments) = words(of: line) else { continue }
            switch keyword {
            case "host":
                let names = arguments.filter { !$0.contains(where: { "*?!".contains($0) }) }
                blocks.append(Block(conditions: outer.conditions + [arguments], names: names, isSkipped: outer.isSkipped))
            case "match":
                blocks.append(Block(conditions: outer.conditions, isSkipped: true))
            case "include":
                guard open.count < maximumDepth, let current = blocks.last else { continue }
                for argument in arguments {
                    for included in include(argument) where !open.contains(included.id) {
                        read(included, outer: current, open: open + [included.id], blocks: &blocks, include: include)
                    }
                }
                // The lines after Include belong to the block that contains it.
                blocks.append(Block(conditions: current.conditions, isSkipped: current.isSkipped))
            default:
                if let value = arguments.first, blocks[blocks.count - 1].values[keyword] == nil { blocks[blocks.count - 1].values[keyword] = value }
            }
        }
    }

    /// The keyword in lower case and its arguments; `nil` for empty lines and comments.
    /// "Port 22", "Port=22" and quoted arguments are allowed.
    private static func words(of line: Substring) -> (keyword: String, arguments: [String])? {
        var words: [String] = []
        var word = ""
        var hasWord = false
        var isQuoted = false
        for character in line {
            if character == "\"" {
                isQuoted.toggle()
                hasWord = true
            } else if !isQuoted, character == "#", !hasWord {
                break
            } else if !isQuoted, character.isWhitespace || (character == "=" && words.count == (hasWord ? 0 : 1)) {
                if hasWord { words.append(word) }
                word = ""
                hasWord = false
            } else {
                word.append(character)
                hasWord = true
            }
        }
        if hasWord { words.append(word) }
        guard let keyword = words.first?.lowercased(), !keyword.isEmpty else { return nil }
        return (keyword, Array(words.dropFirst()))
    }

    /// Whether `alias` matches a pattern list: one pattern matches and no "!" pattern does.
    static func matches(_ alias: String, patterns: [String]) -> Bool {
        var isMatched = false
        for pattern in patterns {
            if pattern.hasPrefix("!") {
                if glob(Array(pattern.dropFirst().lowercased()), Array(alias.lowercased())) { return false }
            } else if glob(Array(pattern.lowercased()), Array(alias.lowercased())) {
                isMatched = true
            }
        }
        return isMatched
    }

    /// `*` and `?`, in linear space without backtracking over more than the last star.
    private static func glob(_ pattern: [Character], _ text: [Character]) -> Bool {
        var p = 0, t = 0, star = -1, mark = 0
        while t < text.count {
            if p < pattern.count, pattern[p] == "?" || (pattern[p] != "*" && pattern[p] == text[t]) {
                p += 1
                t += 1
            } else if p < pattern.count, pattern[p] == "*" {
                star = p
                mark = t
                p += 1
            } else if star >= 0 {
                p = star + 1
                mark += 1
                t = mark
            } else {
                return false
            }
        }
        while p < pattern.count, pattern[p] == "*" { p += 1 }
        return p == pattern.count
    }
}
