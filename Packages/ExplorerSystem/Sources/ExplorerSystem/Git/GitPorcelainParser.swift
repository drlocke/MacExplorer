import Foundation

/// Parses `git status --porcelain=v2 --branch -z` (DEV-124, DEV-125).
///
/// Records are NUL-terminated; paths are raw (no quoting with `-z`) and may contain spaces.
/// Formats: `# branch.oid|head|upstream|ab …` headers, `1 XY sub mH mI mW hH hI path`,
/// `2 XY sub mH mI mW hH hI Xscore path␀origPath`, `u XY sub m1 m2 m3 mW h1 h2 h3 path`,
/// `? path`, `! path`. Unknown records are skipped.
public enum GitPorcelainParser {
    /// Parses the output into branch information and entries.
    public static func parse(_ data: Data) -> (branch: GitBranchInfo, entries: [GitStatusEntry]) {
        let records = data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        var branch = GitBranchInfo()
        var entries: [GitStatusEntry] = []
        var index = 0
        while index < records.count {
            let record = records[index]
            index += 1
            guard let type = record.first else { continue }
            switch type {
            case "#":
                parseHeader(record, into: &branch)
            case "1":
                let fields = split(record, fieldCount: 8)
                guard fields.count == 9, let (x, y) = statusLetters(fields[1]) else { continue }
                entries.append(GitStatusEntry(kind: .changed, indexStatus: x, worktreeStatus: y, path: fields[8]))
            case "2":
                let fields = split(record, fieldCount: 9)
                guard fields.count == 10, let (x, y) = statusLetters(fields[1]) else { continue }
                let original = index < records.count ? records[index] : nil
                index += 1
                entries.append(GitStatusEntry(kind: .renamedOrCopied, indexStatus: x, worktreeStatus: y, path: fields[9], originalPath: original))
            case "u":
                let fields = split(record, fieldCount: 10)
                guard fields.count == 11, let (x, y) = statusLetters(fields[1]) else { continue }
                entries.append(GitStatusEntry(kind: .unmerged, indexStatus: x, worktreeStatus: y, path: fields[10]))
            case "?":
                guard record.count > 2 else { continue }
                entries.append(GitStatusEntry(kind: .untracked, indexStatus: "?", worktreeStatus: "?", path: String(record.dropFirst(2))))
            case "!":
                guard record.count > 2 else { continue }
                entries.append(GitStatusEntry(kind: .ignored, indexStatus: "!", worktreeStatus: "!", path: String(record.dropFirst(2))))
            default:
                continue
            }
        }
        return (branch, entries)
    }

    /// Splits off the first `fieldCount` space-separated fields; the rest (the path) stays whole.
    static func split(_ record: String, fieldCount: Int) -> [String] {
        record.split(separator: " ", maxSplits: fieldCount, omittingEmptySubsequences: false).map(String.init)
    }

    static func statusLetters(_ field: String) -> (Character, Character)? {
        let characters = Array(field)
        guard characters.count == 2 else { return nil }
        return (characters[0], characters[1])
    }

    static func parseHeader(_ record: String, into branch: inout GitBranchInfo) {
        let parts = record.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else { return }
        let value = parts[2]
        switch parts[1] {
        case "branch.oid": branch.commit = value == "(initial)" ? nil : value
        case "branch.head": branch.head = value == "(detached)" ? nil : value
        case "branch.upstream": branch.upstream = value
        case "branch.ab":
            for token in value.split(separator: " ") {
                if token.hasPrefix("+") { branch.ahead = Int(token.dropFirst()) ?? 0 }
                if token.hasPrefix("-") { branch.behind = Int(token.dropFirst()) ?? 0 }
            }
        default: break
        }
    }

    /// Parses `git log -1 --format=%H%x00%an%x00%aI%x00%s` (hash, author, ISO date, subject) or
    /// `--format=%s%x00%an%x00%aI` (subject, author, date) output.
    public static func parseCommit(_ text: String, includesHash: Bool) -> GitCommitInfo? {
        let trimmed = text.hasSuffix("\n") ? String(text.dropLast()) : text
        let fields = trimmed.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        let formatter = ISO8601DateFormatter()
        if includesHash {
            guard fields.count >= 4, !fields[0].isEmpty else { return nil }
            return GitCommitInfo(hash: fields[0], message: fields[3...].joined(separator: "\0"), author: fields[1], date: formatter.date(from: fields[2]))
        }
        guard fields.count >= 3, !(fields[0].isEmpty && fields[1].isEmpty) else { return nil }
        return GitCommitInfo(message: fields[0], author: fields[1], date: formatter.date(from: fields[2]))
    }
}
