import Foundation

extension AddressResolver {
    /// The result of ``normalize(_:)`` (NAV-033).
    public struct NormalizedInput: Hashable, Sendable {
        /// The input after trimming, unquoting, `file://` decoding, collapsing `/` and resolving
        /// `.` and `..` of absolute paths.
        public var text: String
        /// A trailing `/` was removed (the package rule of NAV-006).
        public var hadTrailingSlash: Bool
        /// `./` forces a relative path (`./shell:old`, NAV-G004).
        public var isForcedRelative: Bool
    }

    /// The pure normalization steps of NAV-033: trim whitespace and newlines; strip one pair of
    /// surrounding quotes (`"…"`, `'…'`, `“…”`, `„…“`); decode `file://` URLs (a server
    /// `file://server/share` becomes `smb://server/share`); collapse repeated `/` except after a
    /// scheme; remove a trailing `/`; resolve `.` and `..` of absolute paths logically. `\` is
    /// left alone (it separates only in UNC and drive-letter input); `~` and shell escapes are
    /// handled during resolution.
    public static func normalize(_ input: String) -> NormalizedInput {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        text = unquoted(text)
        text = text.trimmingCharacters(in: .whitespaces)

        if text.lowercased().hasPrefix("file://"), let url = URL(string: text) ?? URL(string: text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? text) {
            if let host = url.host(percentEncoded: false), !host.isEmpty, host.lowercased() != "localhost" {
                let path = url.path(percentEncoded: false)
                text = "smb://" + host + path
            } else {
                text = url.path(percentEncoded: false)
            }
        }

        var isForcedRelative = false
        if text.hasPrefix("./") {
            isForcedRelative = true
        }
        if NetworkPathParser.isUNC(text) {
            return NormalizedInput(text: text, hadTrailingSlash: false, isForcedRelative: false)
        }
        if let scheme = scheme(of: text), isKnownScheme(scheme) || text.dropFirst(scheme.count + 1).hasPrefix("//") {
            let rest = text.dropFirst(scheme.count + 1)
            if rest.hasPrefix("//") {
                let body = rest.dropFirst(2)
                text = scheme + "://" + collapsedSlashes(String(body))
            }
            return NormalizedInput(text: text, hadTrailingSlash: false, isForcedRelative: false)
        }

        text = collapsedSlashes(text)
        var trailing = false
        if text.count > 1, text.hasSuffix("/") {
            trailing = true
            while text.count > 1, text.hasSuffix("/") { text.removeLast() }
        }
        if text.hasPrefix("/") {
            text = logicallyStandardized(text)
        }
        return NormalizedInput(text: text, hadTrailingSlash: trailing, isForcedRelative: isForcedRelative)
    }

    /// Strips one pair of surrounding quotes.
    static func unquoted(_ text: String) -> String {
        let pairs: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("“", "”"), ("„", "“"), ("„", "”"), ("‘", "’")]
        guard text.count >= 2, let first = text.first, let last = text.last else { return text }
        for (open, close) in pairs where first == open && last == close {
            return String(text.dropFirst().dropLast())
        }
        return text
    }

    /// The scheme of `scheme:rest` input (letters, digits, `+`, `-`, `.`; a letter first), if
    /// any. A single letter is never a scheme (drive letters).
    static func scheme(of text: String) -> String? {
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let candidate = text[..<colon]
        guard candidate.count >= 2, let first = candidate.first, first.isASCII, first.isLetter,
              candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == ".") }) else { return nil }
        return String(candidate)
    }

    /// The schemes that are recognized before path resolution (NAV-G004); other `word:` input
    /// resolves as a path first.
    public static let knownSchemes: Set<String> = [
        "smb", "afp", "nfs", "cifs", "ftp", "sftp", "http", "https", "file", "vnc", "rdp", "ssh", "shell",
        "search-ms", "macexplorer", "mailto", "x-apple.systempreferences", "tag",
    ]

    /// Whether a scheme is on the known list (`x-apple-…` schemes included).
    public static func isKnownScheme(_ scheme: String) -> Bool {
        let lower = scheme.lowercased()
        return knownSchemes.contains(lower) || lower.hasPrefix("x-apple-")
    }

    static func collapsedSlashes(_ text: String) -> String {
        var result = ""
        var previousWasSlash = false
        for character in text {
            if character == "/" {
                if previousWasSlash { continue }
                previousWasSlash = true
            } else {
                previousWasSlash = false
            }
            result.append(character)
        }
        return result
    }

    /// Resolves `.` and `..` without touching the file system (symbolic links are not resolved).
    static func logicallyStandardized(_ path: String) -> String {
        var components: [Substring] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(component)
            }
        }
        return "/" + components.joined(separator: "/")
    }

    /// Removes shell escapes (`\ ` → space, `\(` → `(`, `\\` → `\`), as in paths copied from
    /// Terminal.
    public static func shellUnescaped(_ text: String) -> String {
        var result = ""
        var escaping = false
        for character in text {
            if escaping {
                result.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        if escaping { result.append("\\") }
        return result
    }

    // MARK: - Environment variables (NAV-042)

    /// The result of ``expandVariables(in:context:)``.
    public struct Expansion: Hashable, Sendable {
        /// The text with the variables expanded.
        public var text: String
        /// At least one variable was expanded.
        public var didExpand: Bool
        /// A Windows `%VAR%` was expanded (then `\` counts as a separator in the rest).
        public var usedWindowsSyntax: Bool
    }

    /// Expands `%VAR%` (case-insensitive), `$VAR` and `${VAR}` (case-sensitive). Real
    /// environment values win; Windows names the environment lacks map to their Mac
    /// equivalents; unknown variables stay literal.
    public static func expandVariables(in text: String, context: Context) -> Expansion {
        var result = ""
        var didExpand = false
        var usedWindows = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "%", let close = text[text.index(after: index)...].firstIndex(of: "%") {
                let name = String(text[text.index(after: index)..<close])
                if !name.isEmpty, !name.contains(" ") || name.uppercased() == "PROGRAMFILES(X86)", let value = windowsValue(name, context: context) {
                    result += value
                    didExpand = true
                    usedWindows = true
                    index = text.index(after: close)
                    continue
                }
            }
            if character == "$" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] == "{", let close = text[next...].firstIndex(of: "}") {
                    let name = String(text[text.index(after: next)..<close])
                    if let value = context.environment[name] {
                        result += value
                        didExpand = true
                        index = text.index(after: close)
                        continue
                    }
                } else {
                    var end = next
                    while end < text.endIndex, text[end].isASCII, text[end].isLetter || text[end].isNumber || text[end] == "_" {
                        end = text.index(after: end)
                    }
                    let name = String(text[next..<end])
                    if let first = name.first, !first.isNumber, let value = context.environment[name] {
                        result += value
                        didExpand = true
                        index = end
                        continue
                    }
                }
            }
            result.append(character)
            index = text.index(after: index)
        }
        if usedWindows { result = result.replacingOccurrences(of: "\\", with: "/") }
        return Expansion(text: result, didExpand: didExpand, usedWindowsSyntax: usedWindows)
    }

    static func windowsValue(_ name: String, context: Context) -> String? {
        let upper = name.uppercased()
        if let real = context.environment.first(where: { $0.key.uppercased() == upper })?.value {
            return real
        }
        guard let target = KnownFolderTable.windowsVariables[upper] else { return nil }
        switch target {
        case .home(let relative):
            return context.homeDirectory.appending(path: relative).path(percentEncoded: false).droppingTrailingSlash
        case .absolute(let path): return path
        case .temporaryDirectory: return context.temporaryDirectory.path(percentEncoded: false).droppingTrailingSlash
        case .userName: return context.userName
        case .computerName: return context.computerName
        case .provided(let folder): return context.providedFolders[folder]?.path(percentEncoded: false).droppingTrailingSlash
        }
    }

    /// The names of the variables AutoSuggest offers after `%` or `$` (environment names plus the
    /// Windows table), sorted.
    public static func variableNames(context: Context) -> [String] {
        Array(Set(context.environment.keys).union(KnownFolderTable.windowsVariables.keys)).sorted()
    }

    /// The shell-style tokens of a command line (quotes and backslash escapes), for program
    /// names and their arguments (NAV-047).
    public static func commandTokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false
        var hasToken = false
        for character in text {
            if escaping {
                current.append(character)
                escaping = false
                continue
            }
            if character == "\\", quote != "'" {
                escaping = true
                hasToken = true
                continue
            }
            if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                hasToken = true
                continue
            }
            if character.isWhitespace {
                if hasToken || !current.isEmpty { tokens.append(current) }
                current = ""
                hasToken = false
                continue
            }
            current.append(character)
            hasToken = true
        }
        if hasToken || !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

private extension String {
    var droppingTrailingSlash: String {
        var text = self
        while text.count > 1, text.hasSuffix("/") { text.removeLast() }
        return text
    }
}
