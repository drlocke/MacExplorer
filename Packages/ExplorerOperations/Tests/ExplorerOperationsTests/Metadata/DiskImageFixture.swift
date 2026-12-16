import Foundation
import Testing

/// A small disk image attached at a private mount point (`-nobrowse`, not in Finder): a
/// non-startup volume with another file system for the tests of volume-dependent attributes
/// (PANE-115 Spotlight marker, PANE-116/DEV-166 compression support, DEV-026 volume icons).
/// `attach` returns `nil` when `hdiutil` cannot create or attach images here, or when the attached
/// volume is not writable for this user (GitHub's hosted runners mount it read-only for the test
/// process), so the tests skip.
final class DiskImageFixture {
    let image: URL
    let mountPoint: URL
    private var attached = true

    private init(image: URL, mountPoint: URL) {
        self.image = image
        self.mountPoint = mountPoint
    }

    /// Creates and attaches a FAT image of `megabytes` in `folder`.
    static func attachFAT(in folder: URL, name: String = "FATTEST", megabytes: Int = 8) -> DiskImageFixture? {
        let image = folder.appending(component: "\(name).dmg")
        let mountPoint = folder.appending(component: "mnt-\(name)", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)) != nil else { return nil }
        guard let created = try? runTool("/usr/bin/hdiutil", ["create", "-quiet", "-size", "\(megabytes)m", "-fs", "MS-DOS FAT16", "-volname", name,
                                                            "-layout", "NONE", image.path]),
              created.status == 0 else { return nil }
        guard let attached = try? runTool("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautoopen", "-owners", "on",
                                                             "-mountpoint", mountPoint.path, image.path]),
              attached.status == 0 else { return nil }
        let fixture = DiskImageFixture(image: image, mountPoint: mountPoint)
        let probe = mountPoint.appending(component: ".write-probe")
        guard FileManager.default.createFile(atPath: probe.path, contents: Data()) else { return nil }
        try? FileManager.default.removeItem(at: probe)
        return fixture
    }

    /// Detaches the image (also done on deinit).
    func detach() {
        guard attached else { return }
        attached = false
        if (try? runTool("/usr/bin/hdiutil", ["detach", "-quiet", mountPoint.path]))?.status != 0 {
            _ = try? runTool("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mountPoint.path])
        }
    }

    deinit { detach() }
}
