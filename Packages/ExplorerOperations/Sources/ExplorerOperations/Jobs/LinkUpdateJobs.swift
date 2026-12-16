import Darwin
import ExplorerCore
import Foundation

// Jobs that point an existing link at something else under the same name: Fix Alias and
// Select New Original… for aliases (DEV-177, DEV-178, PANE-154), the editable Target field of a
// symbolic link (PANE-154) and the editable URL of an Internet shortcut (PANE-158). Each keeps
// the item's name, tags, comments and creation date, replaces it atomically, and can be undone:
// the undo record stores the previous contents, which ``WriterUndo`` writes back.

/// Fix Alias / Select New Original… (DEV-177, DEV-178, PANE-154): the alias file gets the
/// bookmark of a new original. The alias is rewritten through a hidden temporary file that
/// replaces it atomically, keeping its extended attributes (tags, comment, custom icon), ACL,
/// flags and creation date. Undo writes the previous bookmark back.
public struct ReplaceAliasJob: OperationJob {
    /// The undo value key: the alias file's bookmark data (Base64).
    public static let undoKey = "link.aliasBookmark"

    /// What the alias gets.
    enum Source: Sendable {
        /// The bookmark of a new original, made when the job runs.
        case target(URL)
        /// Stored bookmark data (undo and redo).
        case bookmark(Data)
    }

    /// The alias file.
    public let alias: URL
    let source: Source
    private let now: @Sendable () -> Date

    /// Points `alias` at `newTarget`.
    public init(alias: URL, newTarget: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.alias = alias
        source = .target(newTarget)
        self.now = now
    }

    /// Writes stored bookmark data into `alias` (the undo and redo of the job).
    public init(alias: URL, bookmarkData: Data, now: @escaping @Sendable () -> Date = Date.init) {
        self.alias = alias
        source = .bookmark(bookmarkData)
        self.now = now
    }

    /// The new original, `nil` for a job that restores stored bookmark data.
    public var newTarget: URL? {
        if case .target(let url) = source { return url }
        return nil
    }

    public var kind: FileOperationKind { .writeProperties }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .writeProperties, phase: .running, sourceName: FileNameCodec.displayName(of: alias), totalItems: 1,
                          totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [alias] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let alias = alias
        let source = source
        let names = WriterTemporaryNames(jobID: context.jobID)
        return try await LinkUpdate.run(item: alias, undoKey: Self.undoKey, label: "alias", initial: initialProgress, context: context, now: now) {
            let previous = try Self.bookmarkData(ofAlias: alias)
            let new: Data
            switch source {
            case .target(let target):
                do {
                    new = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
                } catch {
                    throw ExplorerError(error, url: target)
                }
            case .bookmark(let data):
                new = data
            }
            let temporary = names.url(in: alias.deletingLastPathComponent())
            do {
                try URL.writeBookmarkData(new, to: temporary)
            } catch {
                WriterPOSIX.removeTree(temporary)
                throw ExplorerError(error, url: alias)
            }
            WriterPublishing.hide(temporary)
            try WriterPublishing.replace(alias, with: temporary)
            WriterPublishing.unhide(alias)
            return (previous, new)
        }
    }

    /// The bookmark data of an alias file; other items are refused.
    static func bookmarkData(ofAlias alias: URL) throws(ExplorerError) -> Data {
        let info = try WriterPOSIX.linkStatus(alias)
        guard WriterPOSIX.isRegularFile(info), (try? alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true else {
            throw ExplorerError(.unsupported, url: alias)
        }
        do {
            return try URL.bookmarkData(withContentsOf: alias)
        } catch {
            throw ExplorerError(error, url: alias)
        }
    }
}

/// The editable Target of a symbolic link (PANE-154, DEV-177): the link is re-created under the
/// same name pointing at the new target. A relative link stays relative (the path from the link's
/// folder to the target), an absolute link stays absolute. The new link replaces the old one
/// with `rename(2)`, which swaps the link itself even when its old target is gone; the link's
/// flags and extended attributes are kept. Undo restores the previous link text.
public struct SymbolicLinkRetargetJob: OperationJob {
    /// The undo value key: the previous link text.
    public static let undoKey = "link.symbolicLinkTarget"

    enum Source: Sendable {
        case target(URL)
        case linkText(String)
    }

    /// The symbolic link.
    public let link: URL
    let source: Source
    private let now: @Sendable () -> Date

    /// Points `link` at `newTarget` (relative when the current link text is relative).
    public init(link: URL, newTarget: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.link = link
        source = .target(newTarget)
        self.now = now
    }

    /// Writes a stored link text (the undo and redo of the job).
    public init(link: URL, linkText: String, now: @escaping @Sendable () -> Date = Date.init) {
        self.link = link
        source = .linkText(linkText)
        self.now = now
    }

    public var kind: FileOperationKind { .writeProperties }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .writeProperties, phase: .running, sourceName: FileNameCodec.displayName(of: link), totalItems: 1,
                          totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [link] }

    /// The link text for `newTarget`: relative to the link's folder when `previousText` is
    /// relative ("../Docs/a.txt"), the absolute path otherwise.
    public static func linkText(for newTarget: URL, link: URL, previousText: String) -> String {
        let target = newTarget.standardizedFileURL.path
        guard !previousText.hasPrefix("/") else { return target }
        return relativePath(from: link.deletingLastPathComponent().standardizedFileURL.path, to: target)
    }

    /// The relative path from folder `base` to `target` (both absolute): "b/c", "../x", ".".
    static func relativePath(from base: String, to target: String) -> String {
        let baseParts = base.split(separator: "/").map(String.init)
        let targetParts = target.split(separator: "/").map(String.init)
        var common = 0
        while common < baseParts.count, common < targetParts.count, baseParts[common] == targetParts[common] { common += 1 }
        let parts = Array(repeating: "..", count: baseParts.count - common) + targetParts[common...]
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let link = link
        let source = source
        let names = WriterTemporaryNames(jobID: context.jobID)
        return try await LinkUpdate.run(item: link, undoKey: Self.undoKey, label: "symlink", initial: initialProgress, context: context, now: now) {
            let info = try WriterPOSIX.linkStatus(link)
            guard WriterPOSIX.isSymbolicLink(info) else { throw ExplorerError(.unsupported, url: link) }
            guard info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) == 0 else { throw ExplorerError(.itemLocked, url: link) }
            let previous = try WriterPOSIX.readLink(link)
            let text: String = switch source {
            case .target(let target): Self.linkText(for: target, link: link, previousText: previous)
            case .linkText(let stored): stored
            }
            let temporary = names.url(in: link.deletingLastPathComponent())
            guard symlink(text, temporary.path) == 0 else { throw ExplorerError.posix(errno, url: link) }
            let attributes = (try? WriterXattr.names(of: link, followLinks: false)) ?? []
            for name in attributes {
                if let value = try? WriterXattr.get(name, of: link, followLinks: false) {
                    try? WriterXattr.set(name, value, on: temporary, followLinks: false)
                }
            }
            if info.st_flags != 0 { _ = lchflags(temporary.path, info.st_flags) }
            guard rename(temporary.path, link.path) == 0 else {
                let code = errno
                WriterPOSIX.removeTree(temporary)
                throw ExplorerError.posix(code, url: link)
            }
            return (Data(previous.utf8), Data(text.utf8))
        }
    }
}

/// The editable URL of an Internet shortcut (PANE-158): `.webloc`, `.inetloc`, `.ftploc` and
/// `.mailloc` keep their property-list format (binary or XML) and every other key, `.url` files keep their other
/// lines, sections, line endings and text encoding; only the `URL=` line of `[InternetShortcut]`
/// changes. The file is replaced atomically, keeping its extended attributes and creation date.
/// Undo writes the previous contents back.
public struct InternetShortcutUpdateJob: OperationJob {
    /// The undo value key: the previous file contents (Base64).
    public static let undoKey = "link.internetShortcutData"

    enum Source: Sendable {
        case url(URL)
        case contents(Data)
    }

    /// The shortcut file.
    public let file: URL
    let source: Source
    private let now: @Sendable () -> Date

    /// Makes `file` open `url`.
    public init(file: URL, url: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.file = file
        source = .url(url)
        self.now = now
    }

    /// Writes stored contents (the undo and redo of the job).
    public init(file: URL, contents: Data, now: @escaping @Sendable () -> Date = Date.init) {
        self.file = file
        source = .contents(contents)
        self.now = now
    }

    public var kind: FileOperationKind { .writeProperties }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .writeProperties, phase: .running, sourceName: FileNameCodec.displayName(of: file), totalItems: 1,
                          totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [file] }

    /// A typed address as a shortcut URL: an absolute URL with a scheme and, for web and file
    /// transfer schemes, a host (`https://example.com`, `mailto:alex@example.com`,
    /// `file:///Users/alex`). `nil` for anything else (the Link tab disables Apply, PANE-158).
    public static func validatedURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return nil }
        switch scheme {
        case "http", "https", "ftp", "ftps", "smb", "afp", "nfs", "vnc", "ssh":
            return (url.host() ?? "").isEmpty ? nil : url
        case "file":
            return url.path().isEmpty ? nil : url
        default:
            return url.absoluteString.count > scheme.count + 1 ? url : nil
        }
    }

    /// The contents of a shortcut with `url` in place of its address (see the type description).
    public static func updatedContents(_ data: Data, fileExtension: String, url: URL) throws(ExplorerError) -> Data {
        switch fileExtension.lowercased() {
        case "webloc", "inetloc", "ftploc", "mailloc":
            var format = PropertyListSerialization.PropertyListFormat.xml
            let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)) as? [String: Any]
            var values = plist ?? [:]
            values["URL"] = url.absoluteString
            let output: PropertyListSerialization.PropertyListFormat = format == .binary ? .binary : .xml
            do {
                return try PropertyListSerialization.data(fromPropertyList: values, format: output, options: 0)
            } catch {
                throw ExplorerError(error)
            }
        case "url":
            return updatedWindowsShortcut(data, url: url)
        default:
            throw ExplorerError(.unsupported)
        }
    }

    /// A `.url` file with the `URL=` line of its `[InternetShortcut]` section replaced (added
    /// when missing; a missing section is appended).
    static func updatedWindowsShortcut(_ data: Data, url: URL) -> Data {
        let encoding: String.Encoding
        let text: String
        if let utf8 = String(data: data, encoding: .utf8) {
            (encoding, text) = (.utf8, utf8)
        } else {
            (encoding, text) = (.windowsCP1252, String(data: data, encoding: .windowsCP1252) ?? "")
        }
        let newline = text.contains("\r\n") || text.isEmpty ? "\r\n" : "\n"
        var lines = text.components(separatedBy: newline)
        let endsWithNewline = lines.last == ""
        if endsWithNewline { lines.removeLast() }
        let entry = "URL=" + url.absoluteString
        func isShortcutSection(_ line: String) -> Bool {
            line.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("[InternetShortcut]") == .orderedSame
        }
        var inShortcutSection = false
        var replaced = false
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
                inShortcutSection = isShortcutSection(trimmed)
                continue
            }
            if inShortcutSection, trimmed.uppercased().hasPrefix("URL=") {
                lines[index] = entry
                replaced = true
                break
            }
        }
        if !replaced {
            if let headerIndex = lines.firstIndex(where: isShortcutSection) {
                lines.insert(entry, at: headerIndex + 1)
            } else {
                lines += ["[InternetShortcut]", entry]
            }
        }
        let output = lines.joined(separator: newline) + (endsWithNewline || !replaced ? newline : "")
        return output.data(using: encoding) ?? Data(output.utf8)
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let file = file
        let source = source
        let names = WriterTemporaryNames(jobID: context.jobID)
        return try await LinkUpdate.run(item: file, undoKey: Self.undoKey, label: "internet-shortcut", initial: initialProgress, context: context, now: now) {
            let info = try WriterPOSIX.linkStatus(file)
            guard WriterPOSIX.isRegularFile(info) else { throw ExplorerError(.unsupported, url: file) }
            let previous = try WriterPOSIX.readFile(file, limit: 1_024 * 1_024)
            let new: Data
            switch source {
            case .url(let url):
                do throws(ExplorerError) {
                    new = try Self.updatedContents(previous, fileExtension: file.pathExtension, url: url)
                } catch {
                    var located = error
                    located.url = file
                    throw located
                }
            case .contents(let data):
                new = data
            }
            let temporary = names.url(in: file.deletingLastPathComponent())
            try WriterPOSIX.writeNewFile(temporary, data: new, mode: info.st_mode & 0o7777)
            WriterPublishing.hide(temporary)
            try WriterPublishing.replace(file, with: temporary)
            WriterPublishing.unhide(file)
            return (previous, new)
        }
    }
}

/// The shared run of the link update jobs: the Try Again / Skip / Cancel loop, progress and
/// the undo record with the previous and new contents under the job's undo key.
enum LinkUpdate {
    static func run(
        item: URL, undoKey: String, label: String, initial: OperationProgress, context: any OperationContext,
        now: @escaping @Sendable () -> Date, body: @escaping @Sendable () throws -> (previous: Data, new: Data)
    ) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initial, context: context, now: now)
        let io = WriterIOQueue(label: label, policy: .doNotMaterialize)
        let result = try await WriterRecovery.perform(context: context, item: item) { try await io.run(body) }
        switch result {
        case .done(let contents):
            progress.advance(items: 1, current: item.lastPathComponent)
            progress.finish(cancelled: false)
            let state = WriterItemState.capture(item)
            let undo = UndoRecord(action: .changeProperties, kind: .writeProperties, items: [UndoRecord.Item(
                before: .path(state), after: .path(state),
                metadataBefore: [undoKey: value(contents.previous, key: undoKey)],
                metadataAfter: [undoKey: value(contents.new, key: undoKey)]
            )], date: now())
            return OperationOutcome(affectedItems: [item], undo: undo)
        case .skipped(let failure):
            progress.finish(cancelled: false)
            return OperationOutcome(skippedItems: [item], failures: [failure])
        case .cancelled:
            progress.finish(cancelled: true)
            return OperationOutcome(wasCancelled: true)
        }
    }

    /// The stored form of contents: the link text itself for symbolic links, Base64 otherwise.
    static func value(_ data: Data, key: String) -> SettingValue {
        key == SymbolicLinkRetargetJob.undoKey ? .string(String(decoding: data, as: UTF8.self)) : .string(data.base64EncodedString())
    }

    /// Whether an undo value key belongs to the link update jobs.
    static func handles(_ key: String) -> Bool {
        key == ReplaceAliasJob.undoKey || key == SymbolicLinkRetargetJob.undoKey || key == InternetShortcutUpdateJob.undoKey
    }

    /// The job that writes stored contents back, `nil` when no value belongs to these jobs.
    static func restorationJob(values: [String: SettingValue], at item: URL, now: @escaping @Sendable () -> Date) -> (any OperationJob)? {
        if let text = values[SymbolicLinkRetargetJob.undoKey]?.stringValue {
            return SymbolicLinkRetargetJob(link: item, linkText: text, now: now)
        }
        if let data = values[ReplaceAliasJob.undoKey]?.stringValue.flatMap({ Data(base64Encoded: $0) }) {
            return ReplaceAliasJob(alias: item, bookmarkData: data, now: now)
        }
        if let data = values[InternetShortcutUpdateJob.undoKey]?.stringValue.flatMap({ Data(base64Encoded: $0) }) {
            return InternetShortcutUpdateJob(file: item, contents: data, now: now)
        }
        return nil
    }
}
