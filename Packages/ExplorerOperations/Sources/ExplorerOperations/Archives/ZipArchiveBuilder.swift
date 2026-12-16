import Darwin
import ExplorerCore
import Foundation

/// Writes the entries of a new ZIP with ``ZipStreamWriter`` (DEV-086, DEV-088, DEV-091): files
/// streamed in chunks from disk, folders, symbolic links as links (through ``ZipEntryAppender``),
/// and the AppleDouble entries of `__MACOSX/` when macOS metadata is included. Used only on the
/// job's serial I/O queue, which is what makes the unchecked conformance sound.
final class ZipArchiveBuilder: @unchecked Sendable {
    let writer: ZipStreamWriter
    let options: ArchiveCreationOptions
    private let appender: ZipEntryAppender
    private var sequesteredFolders = Set<String>()
    private let temporaryFolder: URL
    private let names: WriterTemporaryNames

    init(creating url: URL, options: ArchiveCreationOptions, names: WriterTemporaryNames) throws {
        writer = try ZipStreamWriter(creating: url)
        self.options = options
        self.names = names
        appender = ZipEntryAppender(writer: writer, options: options)
        temporaryFolder = url.deletingLastPathComponent()
    }

    func addDirectory(_ entry: ArchiveSourceEntry) throws { try appender.addDirectory(entry) }

    func addSymbolicLink(_ entry: ArchiveSourceEntry, target: String) throws { try appender.addSymbolicLink(entry, target: target) }

    func beginFile(_ entry: ArchiveSourceEntry, zip64: Bool) throws { try appender.beginFile(entry, zip64: zip64) }

    func copyChunk(url: URL) throws -> Int { try appender.copyChunk(url: url) }

    func finishFile() throws { try appender.finishFile() }

    func abandonEntry() throws { try appender.abandonEntry() }

    /// Adds the AppleDouble entry of `entry` when it carries macOS metadata (DEV-091): the
    /// `__MACOSX/` folder entries first, then `__MACOSX/<folder>/._<name>`, like ditto.
    func addMetadata(for entry: ArchiveSourceEntry) throws {
        guard let data = try AppleDouble.pack(entry.url, temporaryFolder: temporaryFolder, names: names) else { return }
        let path = AppleDouble.sequesteredPath(for: entry.archivePath)
        var folders: [String] = []
        var components = path.split(separator: "/").dropLast().map(String.init)
        while !components.isEmpty {
            folders.insert(components.joined(separator: "/"), at: 0)
            components.removeLast()
        }
        for folder in folders where !sequesteredFolders.contains(folder) {
            sequesteredFolders.insert(folder)
            try writer.begin(ZipEntrySpec(path: folder, kind: .directory, modificationDate: entry.modificationDate, permissions: 0o755))
            try writer.finishEntry()
        }
        let method: ZipEntryMethod = options.effectiveLevel > 0 && options.method == .deflate ? .deflated(level: options.effectiveLevel) : .stored
        let metadataSpec = ZipEntrySpec(
            path: path, kind: .file, modificationDate: entry.modificationDate, permissions: 0o644, method: method,
            expectedSize: UInt64(data.count), password: options.password, encryption: options.encryption
        )
        try writer.add(metadataSpec, data: data)
    }

    /// Writes the central directory and closes the archive.
    func finish() throws {
        try writer.finish()
    }

    /// Closes and removes the unfinished archive.
    func discard() {
        try? appender.abandonEntry()
        writer.discard()
    }
}
