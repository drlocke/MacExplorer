import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// Shared helpers for the ExplorerFileSystem tests.
enum TestFiles {
    /// Sets an extended attribute (without following links).
    static func setXattr(_ name: String, _ value: Data, at url: URL) throws {
        let result = value.withUnsafeBytes { raw in setxattr(url.path, name, raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW) }
        if result != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Sets BSD flags (`chflags`).
    static func setFlags(_ flags: UInt32, at url: URL) throws {
        if lchflags(url.path, flags) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Writes 32 bytes of FinderInfo.
    static func setFinderInfo(_ bytes: [UInt8], at url: URL) throws {
        var padded = bytes
        padded += [UInt8](repeating: 0, count: max(0, 32 - padded.count))
        try setXattr("com.apple.FinderInfo", Data(padded.prefix(32)), at: url)
    }

    /// Big-endian bytes of a four-character code.
    static func fourCC(_ text: String) -> [UInt8] { Array(text.utf8.prefix(4)) }

    /// `chmod`.
    static func chmod(_ url: URL, _ mode: mode_t) {
        _ = Darwin.chmod(url.path, mode)
    }

    /// A binary property list.
    static func plist(_ value: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }

    /// Creates `count` empty files named `prefix00001…` quickly (performance fixtures).
    static func createFiles(count: Int, in folder: URL, prefix: String = "file", size: Int = 0) {
        let base = folder.path
        let payload = [UInt8](repeating: 0x61, count: size)
        for index in 0..<count {
            let path = base + "/" + prefix + String(format: "%06d", index) + ".txt"
            let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            if descriptor >= 0 {
                if size > 0 { _ = payload.withUnsafeBytes { write(descriptor, $0.baseAddress, size) } }
                close(descriptor)
            }
        }
    }

    /// Whether the test process may run command-line tools (hdiutil, osascript).
    static func toolExists(_ path: String) -> Bool { FileManager.default.isExecutableFile(atPath: path) }

    /// The deviation factor for time budgets in Debug test builds.
    static var timeFactor: Double {
        let base = Double(ProcessInfo.processInfo.environment["MACEXPLORER_PERF_TOLERANCE"] ?? "") ?? 1.5
        return base * 4
    }
}

/// A disk image attached for the duration of a test (exFAT, case-sensitive APFS, FAT).
final class DiskImage: @unchecked Sendable {
    let mountPoint: URL
    private let directory: TemporaryDirectory
    private var isAttached = true

    /// Creates and attaches an image with `hdiutil` (no admin rights needed); `nil` when that
    /// is not possible in this environment (sandboxed CI), so tests skip gracefully.
    static func make(fileSystem: String, sizeMB: Int = 16, volumeName: String = "TESTVOL") -> DiskImage? {
        guard TestFiles.toolExists("/usr/bin/hdiutil"), let directory = try? TemporaryDirectory(prefix: "MacExplorerImages") else { return nil }
        let image = directory.url("image.dmg").path
        let mount = directory.url("mnt")
        do {
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            try Fixtures.run("/usr/bin/hdiutil", ["create", "-quiet", "-size", "\(sizeMB)m", "-fs", fileSystem, "-volname", volumeName,
                                                  "-layout", fileSystem.contains("APFS") ? "GPTSPUD" : "NONE", image])
            try Fixtures.run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mount.path, image])
        } catch {
            return nil
        }
        return DiskImage(mountPoint: mount.resolvingSymlinksInPath(), directory: directory)
    }

    private init(mountPoint: URL, directory: TemporaryDirectory) {
        self.mountPoint = mountPoint
        self.directory = directory
    }

    /// Detaches the image; returns whether `hdiutil detach` succeeded (no dissenter).
    @discardableResult
    func detach(force: Bool = false) -> Bool {
        guard isAttached else { return true }
        var arguments = ["detach", "-quiet", mountPoint.path]
        if force { arguments.append("-force") }
        let succeeded = (try? Fixtures.run("/usr/bin/hdiutil", arguments)) != nil
        if succeeded { isAttached = false }
        return succeeded
    }

    deinit {
        if isAttached, !detach() { detach(force: true) }
    }
}

/// A ``ProcessRunning`` that records every request (argument capture, DEV-085) and runs it with
/// Core's runner.
final class RecordingProcessRunner: ProcessRunning, Sendable {
    private let runner = ProcessRunner()
    private let requests = Mutex<[ProcessRequest]>([])

    var recorded: [ProcessRequest] { requests.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        requests.withLock { $0.append(request) }
        return try await runner.run(request)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        requests.withLock { $0.append(request) }
        return runner.stream(request)
    }
}

/// Collects values from `@Sendable` callbacks.
final class Collector<Value: Sendable>: Sendable {
    private let storage = Mutex<[Value]>([])

    func append(_ value: Value) { storage.withLock { $0.append(value) } }
    var values: [Value] { storage.withLock { $0 } }
    var count: Int { storage.withLock { $0.count } }
}

/// Builds ZIP archives byte by byte (stored or deflated entries, custom flags and raw names),
/// for fixtures the system tools cannot produce (legacy code-page names, DEV-089).
struct ZipFixtureBuilder {
    struct Entry {
        var rawName: Data
        var data: Data
        var flags: ZipFormat.GeneralPurposeFlags = []
        var isDirectory = false
        var unixMode: UInt16?
        var date = Date(timeIntervalSince1970: 1_700_000_000)
    }

    var entries: [Entry] = []

    mutating func add(name: String, data: Data = Data(), utf8Flag: Bool = true, isDirectory: Bool = false, unixMode: UInt16? = nil) {
        var flags: ZipFormat.GeneralPurposeFlags = []
        if utf8Flag { flags.insert(.utf8) }
        entries.append(Entry(rawName: Data((isDirectory && !name.hasSuffix("/") ? name + "/" : name).utf8), data: data, flags: flags,
                             isDirectory: isDirectory, unixMode: unixMode))
    }

    mutating func add(rawName: Data, data: Data) {
        entries.append(Entry(rawName: rawName, data: data))
    }

    func build() -> Data {
        var archive = Data()
        var central = Data()
        for entry in entries {
            let crc = ZipFormat.CRC32.checksum(entry.data)
            let (time, date) = ZipFormat.dosDateTime(from: entry.date, timeZone: TimeZone(identifier: "UTC") ?? .current)
            let offset = UInt64(archive.count)
            let local = ZipFormat.LocalFileHeader(
                versionNeeded: 20, flags: entry.flags, method: .stored, dosTime: time, dosDate: date, crc32: crc,
                compressedSize: UInt64(entry.data.count), uncompressedSize: UInt64(entry.data.count), rawName: entry.rawName, extraFields: []
            )
            archive.append(local.serialized())
            archive.append(entry.data)
            let mode: UInt16 = entry.unixMode ?? (entry.isDirectory ? 0o040755 : 0o100644)
            let header = ZipFormat.CentralDirectoryEntry(
                versionMadeBy: 0x031E, versionNeeded: 20, flags: entry.flags, method: .stored, dosTime: time, dosDate: date, crc32: crc,
                compressedSize: UInt64(entry.data.count), uncompressedSize: UInt64(entry.data.count), diskNumberStart: 0, internalAttributes: 0,
                externalAttributes: ZipFormat.externalAttributes(unixMode: mode, isDirectory: entry.isDirectory), localHeaderOffset: offset,
                rawName: entry.rawName, extraFields: [], rawComment: Data()
            )
            central.append(header.serialized())
        }
        let end = ZipFormat.EndOfCentralDirectory(
            diskNumber: 0, centralDirectoryDisk: 0, entriesOnDisk: UInt64(entries.count), totalEntries: UInt64(entries.count),
            centralDirectorySize: UInt64(central.count), centralDirectoryOffset: UInt64(archive.count), comment: Data(), recordOffset: 0
        )
        archive.append(central)
        archive.append(end.serialized())
        return archive
    }
}

/// Builds `.DS_Store` files in Finder's buddy-allocator format (DEV-098 fixtures).
struct DSStoreFixtureBuilder {
    enum Value {
        case ustr(String)
        case long(Int32)
        case bool(Bool)
        case blob(Data)
        case type(String)
    }

    var records: [(name: String, code: String, value: Value)] = []

    mutating func add(_ name: String, _ code: String, _ value: Value) {
        records.append((name, code, value))
    }

    /// Adds Finder's put-back records of a trashed item.
    mutating func addPutBack(name: String, parent: String, originalName: String? = nil) {
        add(name, "ptbL", .ustr(parent))
        add(name, "ptbN", .ustr(originalName ?? name))
    }

    private static func uint32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }

    private static func utf16(_ text: String) -> Data {
        var data = Data()
        for unit in text.utf16 { withUnsafeBytes(of: unit.bigEndian) { data.append(contentsOf: $0) } }
        return data
    }

    private static func encode(_ record: (name: String, code: String, value: Value)) -> Data {
        var data = uint32(UInt32(record.name.utf16.count)) + utf16(record.name) + Data(record.code.utf8.prefix(4))
        switch record.value {
        case .ustr(let text): data += Data("ustr".utf8) + uint32(UInt32(text.utf16.count)) + utf16(text)
        case .long(let value): data += Data("long".utf8) + uint32(UInt32(bitPattern: value))
        case .bool(let value): data += Data("bool".utf8) + Data([value ? 1 : 0])
        case .blob(let blob): data += Data("blob".utf8) + uint32(UInt32(blob.count)) + blob
        case .type(let code): data += Data("type".utf8) + Data(code.utf8.prefix(4))
        }
        return data
    }

    /// The file bytes. With `twoLevels`, records are split into two leaves under one internal
    /// node (exercises internal-node parsing).
    func build(twoLevels: Bool = false) -> Data {
        let sorted = records.sorted { ($0.name.lowercased(), $0.code) < ($1.name.lowercased(), $1.code) }
        // Blocks: 0 = DSDB header, then nodes. Each block is 4 KiB at offsets 0x1000 * (n + 1).
        var nodes: [Data] = []
        if twoLevels, sorted.count >= 3 {
            let middle = sorted.count / 2
            let left = Array(sorted[..<middle]), separator = sorted[middle], right = Array(sorted[(middle + 1)...])
            func leaf(_ items: [(name: String, code: String, value: Value)]) -> Data {
                items.reduce(Self.uint32(0) + Self.uint32(UInt32(items.count))) { $0 + Self.encode($1) }
            }
            // Block numbers: 1 = root (internal), 2 = left leaf, 3 = right leaf.
            let root = Self.uint32(3) + Self.uint32(1) + Self.uint32(2) + Self.encode(separator)
            nodes = [root, leaf(left), leaf(right)]
        } else {
            nodes = [sorted.reduce(Self.uint32(0) + Self.uint32(UInt32(sorted.count))) { $0 + Self.encode($1) }]
        }
        let blockSize = 0x1000
        let header = Self.uint32(1) + Self.uint32(UInt32(twoLevels ? 1 : 0)) + Self.uint32(UInt32(sorted.count)) + Self.uint32(UInt32(nodes.count))
            + Self.uint32(0x1000)
        let blocks = [header] + nodes
        // Addresses: offset | log2(size) (12 for 4 KiB); block i at 0x1000 * (i + 1).
        let addresses = blocks.indices.map { UInt32(blockSize * ($0 + 1)) | 12 }
        var root = Self.uint32(UInt32(addresses.count)) + Self.uint32(0)
        for address in addresses { root += Self.uint32(address) }
        let padded = (addresses.count + 255) / 256 * 256
        root += Data(count: (padded - addresses.count) * 4)
        root += Self.uint32(1) + Data([4]) + Data("DSDB".utf8) + Self.uint32(0)
        for _ in 0..<32 { root += Self.uint32(0) }
        let rootOffset = blockSize * (blocks.count + 1)
        var file = Data(count: 4 + rootOffset + root.count)
        func put(_ data: Data, at offset: Int) { file.replaceSubrange((4 + offset)..<(4 + offset + data.count), with: data) }
        put(Self.uint32(1), at: -4)
        put(Data("Bud1".utf8), at: 0)
        put(Self.uint32(UInt32(rootOffset)) + Self.uint32(UInt32(root.count)) + Self.uint32(UInt32(rootOffset)), at: 4)
        for (index, block) in blocks.enumerated() {
            if 4 + blockSize * (index + 1) + blockSize > file.count { file.append(Data(count: blockSize)) }
            put(block.prefix(blockSize), at: blockSize * (index + 1))
        }
        put(root, at: rootOffset)
        return file
    }
}

/// Publishes a `Progress` for a file from another process (osascript JXA), MAC-G050.
final class ExternalProgressPublisher: @unchecked Sendable {
    let process: Process
    let cancelMarker: URL

    static var isAvailable: Bool { TestFiles.toolExists("/usr/bin/osascript") }

    /// Starts publishing for `file` for `duration` seconds; the publisher writes `cancelMarker`
    /// when its cancellation handler runs.
    init(file: URL, cancelMarker: URL, duration: Double = 6, fraction: Int = 40) throws {
        let script = """
        ObjC.import('Foundation');
        function run(argv) {
          var url = $.NSURL.fileURLWithPath(argv[0]);
          var p = $.NSProgress.progressWithTotalUnitCount(100);
          p.kind = $.NSProgressKindFile;
          p.setUserInfoObjectForKey($.NSProgressFileOperationKindDownloading, $.NSProgressFileOperationKindKey);
          p.setUserInfoObjectForKey(url, $.NSProgressFileURLKey);
          p.cancellable = true;
          p.completedUnitCount = parseInt(argv[3]);
          p.publish;
          var until = $.NSDate.dateWithTimeIntervalSinceNow(parseFloat(argv[2]));
          while ($.NSDate.date.compare(until) < 0) {
            $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.05));
            if (p.cancelled) { $.NSFileManager.defaultManager.createFileAtPathContentsAttributes(argv[1], $(), $()); break; }
          }
          p.unpublish;
        }
        """
        let scriptURL = cancelMarker.deletingLastPathComponent().appendingPathComponent("publisher-\(UUID().uuidString).js")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", scriptURL.path, file.path, cancelMarker.path, String(duration), String(fraction)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        self.cancelMarker = cancelMarker
        try process.run()
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    deinit { stop() }
}
