import Darwin
import ExplorerCore
import Foundation

/// AppleDouble packing and unpacking of macOS metadata (extended attributes, Finder info and
/// tags, ACL, resource fork) with `copyfile(3)` (DEV-091): the `__MACOSX/…/._name` entries of
/// ZIP archives written the way Finder's Compress (`ditto -c -k --sequesterRsrc`) writes them.
enum AppleDouble {
    /// Attributes that describe the storage or the system's own bookkeeping; they alone do not
    /// make an item worth an AppleDouble entry.
    static let ignoredAttributes: Set<String> = ["com.apple.provenance", "com.apple.rootless", "com.apple.decmpfs"]

    /// The folder of AppleDouble entries in ZIP archives.
    static let sequesterFolder = "__MACOSX"

    /// Whether an item carries metadata that an AppleDouble entry would preserve.
    static func hasMetadata(_ url: URL) -> Bool {
        let names = (try? WriterXattr.names(of: url, followLinks: false)) ?? []
        if names.contains(where: { !ignoredAttributes.contains($0) }) { return true }
        guard let acl = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return false }
        acl_free(UnsafeMutableRawPointer(acl))
        return true
    }

    /// The AppleDouble bytes of an item's metadata (`COPYFILE_PACK`), `nil` when it has none.
    static func pack(_ url: URL, temporaryFolder: URL, names: WriterTemporaryNames) throws(ExplorerError) -> Data? {
        guard hasMetadata(url) else { return nil }
        let packed = names.url(in: temporaryFolder)
        defer { unlink(packed.path) }
        guard copyfile(url.path, packed.path, nil, copyfile_flags_t(COPYFILE_PACK | COPYFILE_METADATA | COPYFILE_NOFOLLOW_SRC)) == 0 else {
            throw ExplorerError.posix(errno, url: url)
        }
        return try WriterPOSIX.readFile(packed, limit: 64 * 1_024 * 1_024)
    }

    /// Applies AppleDouble bytes to an extracted item (`COPYFILE_UNPACK | COPYFILE_METADATA`):
    /// its tags, extended attributes and Finder info come back (DEV-091).
    static func unpack(_ data: Data, onto url: URL, temporaryFolder: URL, names: WriterTemporaryNames) throws(ExplorerError) {
        let packed = names.url(in: temporaryFolder)
        try WriterPOSIX.writeNewFile(packed, data: data, mode: 0o600)
        defer { unlink(packed.path) }
        guard copyfile(packed.path, url.path, nil, copyfile_flags_t(COPYFILE_UNPACK | COPYFILE_METADATA | COPYFILE_NOFOLLOW_DST)) == 0 else {
            throw ExplorerError.posix(errno, url: url)
        }
    }

    /// The archive path of the AppleDouble entry of `archivePath` ("a/b.txt" → "__MACOSX/a/._b.txt").
    static func sequesteredPath(for archivePath: String) -> String {
        var components = archivePath.split(separator: "/").map(String.init)
        guard let last = components.popLast() else { return sequesterFolder }
        return ([sequesterFolder] + components + ["._" + last]).joined(separator: "/")
    }

    /// The item an AppleDouble entry describes: "__MACOSX/a/._b.txt" and "a/._b.txt" → "a/b.txt";
    /// `nil` for other paths.
    static func describedPath(of entryPath: String) -> String? {
        var components = entryPath.split(separator: "/").map(String.init)
        if components.first == sequesterFolder { components.removeFirst() }
        guard let last = components.popLast(), last.hasPrefix("._"), last.count > 2 else { return nil }
        return (components + [String(last.dropFirst(2))]).joined(separator: "/")
    }

    /// Whether an entry is macOS metadata that browsing hides and extraction merges
    /// (`__MACOSX/…` and `._*`, DEV-091).
    static func isMetadataEntry(_ entryPath: String) -> Bool {
        let components = entryPath.split(separator: "/")
        if components.first.map(String.init) == sequesterFolder { return true }
        return components.last.map { $0.hasPrefix("._") } ?? false
    }
}
