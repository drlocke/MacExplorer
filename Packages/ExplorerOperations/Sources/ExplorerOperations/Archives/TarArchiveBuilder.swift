import Darwin
import ExplorerCore
import Foundation

/// Writes 7z and tar archives with the system bsdtar through `ProcessRunning` (DEV-087, DEV-088,
/// D-53): an explicit entry list (`-n -T`), so skipped and excluded items stay out; progress by
/// counting bsdtar's `-v` lines; compression filters and 7-Zip methods from the options.
enum TarArchiveBuilder {
    /// The entries of one bsdtar run: the paths with the folder each is relative to.
    struct ListedEntry: Sendable, Hashable {
        var baseFolder: URL
        var archivePath: String
    }

    /// The `-T` list: NUL-separated when every entry shares one base folder (names may contain
    /// line breaks), otherwise line-separated with `-C` lines between the base folders.
    struct EntryList: Sendable {
        var data: Data
        var isNullSeparated: Bool
        /// The base folder passed with `-C` on the command line (NUL-separated lists).
        var commandLineBase: URL?
    }

    /// Builds the list; throws `invalidName` for a path with a line break in a line-separated list.
    static func entryList(_ entries: [ListedEntry]) throws(ExplorerError) -> EntryList {
        let bases = Set(entries.map(\.baseFolder.path))
        if bases.count <= 1 {
            var data = Data()
            for entry in entries {
                data.append(contentsOf: Array(entry.archivePath.utf8))
                data.append(0)
            }
            return EntryList(data: data, isNullSeparated: true, commandLineBase: entries.first?.baseFolder)
        }
        var lines: [String] = []
        var currentBase: String?
        for entry in entries {
            guard !entry.archivePath.contains("\n"), !entry.baseFolder.path.contains("\n") else {
                throw ExplorerError(.invalidName, itemName: entry.archivePath)
            }
            if currentBase != entry.baseFolder.path {
                lines.append("-C")
                lines.append(entry.baseFolder.path)
                currentBase = entry.baseFolder.path
            }
            // A name that reads like the -C directive is passed through "./".
            lines.append(entry.archivePath == "-C" ? "./-C" : entry.archivePath)
        }
        return EntryList(data: Data((lines.joined(separator: "\n") + "\n").utf8), isNullSeparated: false, commandLineBase: nil)
    }

    /// The bsdtar arguments (`-c -v --format … -n -f <archive> -T <list>`).
    static func arguments(options: ArchiveCreationOptions, tools: ArchiveToolLocator, archive: URL, list: EntryList, listFile: URL) throws(ExplorerError) -> [String] {
        var arguments = ["-c", "-v", "--format", options.format.bsdtarFormat]
        var moduleOptions: [String] = []
        let level = options.effectiveLevel
        switch options.format {
        case .sevenZip:
            if let compression = options.method.sevenZipCompression {
                moduleOptions.append("7zip:compression=\(compression)")
                if options.method.levelRange.upperBound > 0 { moduleOptions.append("7zip:compression-level=\(level)") }
            }
        case .tarGNU, .tarPax, .tarPaxRestricted, .tarUstar:
            switch options.method {
            case .gzip:
                arguments.append("-z")
                moduleOptions.append("gzip:compression-level=\(level)")
            case .bzip2:
                arguments.append("-j")
                moduleOptions.append("bzip2:compression-level=\(level)")
            case .xz:
                arguments.append("-J")
                moduleOptions.append("xz:compression-level=\(level)")
            case .zstandard:
                guard let zstd = tools.zstandardPath else {
                    throw ExplorerError(.unsupported, itemName: options.method.localizedTitle,
                                        underlyingDescription: ArchiveCompressionMethod.zstandardUnavailableToolTip)
                }
                arguments += ["--use-compress-program", "\(zstd) -\(level)"]
            default:
                break
            }
        case .zip:
            throw ExplorerError(.unsupported, underlyingDescription: "ZIP archives are written by MacExplorer's own writer")
        }
        if !moduleOptions.isEmpty { arguments += ["--options", moduleOptions.joined(separator: ",")] }
        if options.includesMacMetadata, options.format.isTar {
            arguments.append("--mac-metadata")
        } else {
            arguments += ["--no-mac-metadata", "--no-xattrs", "--no-acls", "--no-fflags"]
        }
        if !options.retainsSymbolicLinks { arguments.append("-L") }
        arguments += ["-n", "-f", archive.path]
        if let base = list.commandLineBase { arguments += ["-C", base.path] }
        if list.isNullSeparated { arguments.append("--null") }
        arguments += ["-T", listFile.path]
        return arguments
    }

    /// The archive path of a `-v` line ("a src/a.txt" → "src/a.txt"), `nil` for other lines.
    static func addedPath(inVerboseLine line: Substring) -> String? {
        guard line.hasPrefix("a ") else { return nil }
        return String(line.dropFirst(2))
    }

    /// Maps bsdtar's failure to an error naming the item of its first message line.
    static func error(exitStatus: Int32, standardError: String, archive: URL) -> ExplorerError {
        let lines = standardError.split(separator: "\n").map(String.init).filter { $0.hasPrefix("tar: ") && !$0.contains("Error exit delayed") }
        let first = lines.first.map { String($0.dropFirst(5)) } ?? standardError
        let lower = first.lowercased()
        var itemName: String?
        if let open = first.firstIndex(of: "`"),
           let close = first[first.index(after: open)...].firstIndex(of: "'") {
            itemName = String(first[first.index(after: open)..<close])
        } else if let colon = first.range(of: ": ") {
            itemName = String(first[..<colon.lowerBound])
        }
        let kind: ExplorerError.Kind
        var posix: Int32?
        if lower.contains("no space left") {
            kind = .diskFull
            posix = ENOSPC
        } else if lower.contains("permission denied") {
            kind = .accessDenied
            posix = EACCES
        } else if lower.contains("operation not permitted") {
            kind = .accessDenied
            posix = EPERM
        } else if lower.contains("no such file") || lower.contains("cannot stat") {
            kind = .notFound
            posix = ENOENT
        } else if lower.contains("read-only file system") {
            kind = .readOnlyVolume
            posix = EROFS
        } else {
            kind = .processFailed(exitStatus: exitStatus)
        }
        return ExplorerError(kind, url: archive, itemName: itemName, domain: "de.macexplorer.Process", code: Int(exitStatus),
                             posixCode: posix, underlyingDescription: first)
    }
}
