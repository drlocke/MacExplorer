import Darwin
import Dispatch
import ExplorerTestSupport
import Foundation

/// A disk image created by a test and attached at a private mount point inside its temporary
/// folder (`-nobrowse`: it never appears in Finder, on the Desktop or in MacExplorer's This Mac
/// of the user's own session). `hdiutil` runs on a private serial queue: waiting for it never
/// blocks the main thread (DiskArbitration asks running apps before an unmount) or the
/// cooperative pool.
nonisolated final class DiskImageFixture: Sendable {
    /// The file systems the tests use.
    enum Format: String, Sendable {
        case apfs = "APFS"
        case fat32 = "MS-DOS FAT32"
    }

    /// Where the image is mounted.
    let mountPoint: URL
    /// The image file.
    let imageURL: URL
    /// The format.
    let format: Format

    private static let queue = DispatchQueue(label: "de.macexplorer.tests.diskImages")

    private init(mountPoint: URL, imageURL: URL, format: Format) {
        self.mountPoint = mountPoint
        self.imageURL = imageURL
        self.format = format
    }

    /// Creates an image of `megabytes` in `folder` and attaches it at `folder/<name>`.
    static func make(_ format: Format, name: String, megabytes: Int, in folder: URL) async throws -> DiskImageFixture {
        let image = DiskImageFixture(mountPoint: folder.appending(component: name, directoryHint: .isDirectory),
                                     imageURL: folder.appending(component: "\(name).dmg"), format: format)
        try FileManager.default.createDirectory(at: image.mountPoint, withIntermediateDirectories: true)
        var create = ["create", "-quiet", "-size", "\(megabytes)m", "-fs", format.rawValue, "-volname", name]
        if format == .fat32 { create += ["-layout", "MBRSPUD"] }
        create.append(image.imageURL.path)
        let attach = ["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", image.mountPoint.path, image.imageURL.path]
        let status = await run(create, retries: 3)
        guard status == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "hdiutil create failed (\(status))"]) }
        let attached = await run(attach, retries: 3)
        guard attached == 0 else { throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "hdiutil attach failed (\(attached))"]) }
        return image
    }

    /// Whether the image is mounted now.
    var isMounted: Bool {
        var info = statfs()
        guard statfs(mountPoint.path, &info) == 0 else { return false }
        let mounted = withUnsafeBytes(of: info.f_mntonname) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
        return URL(fileURLWithPath: mounted).resolvingSymlinksInPath().path == mountPoint.resolvingSymlinksInPath().path
    }

    /// Detaches the image; without `force` it fails while anything keeps a file of it open.
    /// Returns `hdiutil`'s exit status.
    @discardableResult
    func detach(force: Bool) async -> Int32 {
        guard isMounted else { return 0 }
        var arguments = ["detach", "-quiet"]
        if force { arguments.append("-force") }
        arguments.append(mountPoint.path)
        return await Self.run(arguments, retries: force ? 2 : 0)
    }

    /// Runs `hdiutil` on the private queue (with retries: it fails now and then when many images
    /// are attached at once) and returns its exit status.
    private static func run(_ arguments: [String], retries: Int) async -> Int32 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            queue.async {
                var status: Int32 = -1
                for attempt in 0...retries {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    process.arguments = arguments
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    do {
                        try process.run()
                        process.waitUntilExit()
                        status = process.terminationStatus
                    } catch {
                        status = -1
                    }
                    if status == 0 { break }
                    if attempt < retries { Thread.sleep(forTimeInterval: 0.5 * Double(attempt + 1)) }
                }
                continuation.resume(returning: status)
            }
        }
    }
}
