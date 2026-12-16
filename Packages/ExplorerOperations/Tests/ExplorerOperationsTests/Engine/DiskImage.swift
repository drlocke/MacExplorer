import Darwin
import Dispatch
import ExplorerTestSupport
import Foundation
import Synchronization

/// A small disk image created and attached by a test (`hdiutil`, never browsed by Finder),
/// detached and deleted when released (CHECK OPS-053: volume behaviour is tested on images of
/// APFS, case-sensitive APFS, HFS+, exFAT and FAT32).
///
/// `hdiutil` runs one at a time on a private serial queue: it fails now and then when many
/// images are created at once, and waiting for it must never block the cooperative thread pool
/// that the engine's jobs and the other tests need.
final class DiskImage: @unchecked Sendable {
    enum FileSystem: String, CaseIterable, Sendable {
        case apfs = "APFS"
        case caseSensitiveAPFS = "Case-sensitive APFS"
        case hfs = "HFS+"
        case exfat = "ExFAT"
        case fat32 = "MS-DOS FAT32"

        var volumeName: String {
            switch self {
            case .apfs: "APFSIMG"
            case .caseSensitiveAPFS: "CSIMG"
            case .hfs: "HFSIMG"
            case .exfat: "EXFATIMG"
            case .fat32: "FATIMG"
            }
        }

        /// The `statfs` type name.
        var typeName: String {
            switch self {
            case .apfs, .caseSensitiveAPFS: "apfs"
            case .hfs: "hfs"
            case .exfat: "exfat"
            case .fat32: "msdos"
            }
        }
    }

    /// Whether the machine can create and attach images (skipped otherwise, and with
    /// `MACEXPLORER_SKIP_DISK_IMAGES=1`).
    static var isSupported: Bool {
        ProcessInfo.processInfo.environment["MACEXPLORER_SKIP_DISK_IMAGES"] == nil
            && FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil")
    }

    private static let queue = DispatchQueue(label: "de.macexplorer.tests.disk-images")

    let fileSystem: FileSystem
    private let folder: TemporaryDirectory
    private let imageURL: URL
    /// The current mount point (``attach(atMountPointNamed:)`` moves it).
    private let currentMountPoint: Mutex<URL>

    private init(fileSystem: FileSystem, folder: TemporaryDirectory) {
        self.fileSystem = fileSystem
        self.folder = folder
        imageURL = folder.url.appending(component: "image.dmg")
        currentMountPoint = Mutex(folder.url.appending(component: fileSystem.volumeName, directoryHint: .isDirectory))
    }

    /// Where the image is mounted.
    var mountPoint: URL { currentMountPoint.withLock { $0 } }

    /// Creates and attaches an image.
    static func make(_ fileSystem: FileSystem, sizeMB: Int = 64) async throws -> DiskImage {
        let image = DiskImage(fileSystem: fileSystem, folder: try TemporaryDirectory(prefix: "ExplorerOperationsImages"))
        try FileManager.default.createDirectory(at: image.mountPoint, withIntermediateDirectories: true)
        var arguments = ["create", "-quiet", "-size", "\(sizeMB)m", "-fs", fileSystem.rawValue, "-volname", fileSystem.volumeName]
        if fileSystem == .exfat || fileSystem == .fat32 { arguments += ["-layout", "MBRSPUD"] }
        arguments.append(image.imageURL.path)
        let create = arguments
        let attach = image.attachArguments
        try await run {
            try retrying { _ = try Fixtures.run("/usr/bin/hdiutil", create) }
            try retrying { _ = try Fixtures.run("/usr/bin/hdiutil", attach) }
        }
        return image
    }

    private var attachArguments: [String] {
        ["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mountPoint.path, imageURL.path]
    }

    /// The URL of a path on the image.
    func url(_ path: String) -> URL { mountPoint.appending(path: path) }

    /// Creates a file on the image.
    @discardableResult
    func file(_ path: String, _ contents: String = "") throws -> URL {
        let url = url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// Detaches the image (it can be attached again with ``attach()``).
    func detach() async throws {
        let path = mountPoint.path
        try await Self.run { _ = try Fixtures.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", path]) }
    }

    /// Attaches the detached image at another mount point in the image's folder, as a volume
    /// that comes back elsewhere (`/Volumes/USB 1`); ``mountPoint`` follows.
    func attach(atMountPointNamed name: String) async throws {
        let point = folder.url.appending(component: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: point, withIntermediateDirectories: true)
        currentMountPoint.withLock { $0 = point }
        try await attach()
    }

    /// Attaches the image again at the same mount point.
    func attach() async throws {
        try? FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let arguments = attachArguments
        try await Self.run { try Self.retrying { _ = try Fixtures.run("/usr/bin/hdiutil", arguments) } }
    }

    deinit {
        // Detach before the folder with the image goes; never block the releasing thread.
        let path = mountPoint.path
        let folder = folder
        Self.queue.async {
            _ = try? Fixtures.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", path])
            withExtendedLifetime(folder) {}
        }
    }

    private static func run(_ body: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    try body()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func retrying(_ body: () throws -> Void) throws {
        var attempt = 0
        while true {
            do {
                try body()
                return
            } catch {
                attempt += 1
                if attempt >= 4 { throw error }
                Thread.sleep(forTimeInterval: 0.5 * Double(attempt))
            }
        }
    }
}
