import AppKit
import Darwin
import ExplorerCore
import Foundation

/// The volume icon that Windows shows for drives with an `autorun.inf` (DEV-026): a FAT, exFAT
/// or NTFS volume without its own `.VolumeIcon.icns` shows the image named by `icon=` in the
/// `[autorun]` section. Only image files are used (`.ico`, `.bmp`, `.png`, `.jpg`, `.gif`,
/// `.icns`); icons inside programs (`icon=setup.exe,0`) are not read, and nothing is ever run.
enum AutorunIcon {
    /// The file systems whose drives Windows reads `autorun.inf` on.
    static let windowsFileSystems: Set<String> = ["msdos", "exfat", "ntfs", "ufsd_ntfs", "tuxera_ntfs", "fusefs_ntfs"]
    /// The image formats that are shown.
    static let imageExtensions: Set<String> = ["ico", "bmp", "png", "jpg", "jpeg", "gif", "icns"]
    /// The largest `autorun.inf` and icon file read.
    static let maximumFileSize = 1_024 * 1_024

    /// The icon of the volume mounted at `root`, `nil` when the volume has its own icon, is not a
    /// Windows file system or names no usable image. Blocking (reads two small files); the icon
    /// service calls it on its own queue.
    static func image(forVolumeAt root: URL, fileSystemType: String? = nil) -> NSImage? {
        let type = (fileSystemType ?? Self.fileSystemType(of: root))?.lowercased()
        guard let type, windowsFileSystems.contains(type) else { return nil }
        guard !FileManager.default.fileExists(atPath: root.appendingPathComponent(".VolumeIcon.icns").path),
              let icon = iconURL(forVolumeAt: root),
              let size = (try? icon.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0, size <= maximumFileSize,
              let image = NSImage(contentsOf: icon), image.isValid else { return nil }
        return image
    }

    /// The image file named by the volume's `autorun.inf` (any capitalisation of the name).
    static func iconURL(forVolumeAt root: URL) -> URL? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path),
              let infName = names.first(where: { $0.caseInsensitiveCompare("autorun.inf") == .orderedSame }) else { return nil }
        let inf = root.appendingPathComponent(infName) // posix-name: name read from the volume listing
        guard let size = (try? inf.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maximumFileSize,
              let data = try? Data(contentsOf: inf), let value = iconValue(inAutorunINF: data) else { return nil }
        let components = value.split(separator: "\\").map(String.init).filter { !$0.isEmpty && $0 != "." }
        guard !components.isEmpty, !components.contains("..") else { return nil }
        var url = root
        for component in components {
            // FAT and exFAT are case-insensitive, NTFS drivers usually too; match the listing.
            let listed = (try? FileManager.default.contentsOfDirectory(atPath: url.path))?
                .first { $0.caseInsensitiveCompare(component) == .orderedSame } ?? component
            url.append(component: listed) // posix-name: names read from the volume listing
        }
        guard imageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }

    /// The `icon=` value of the `[autorun]` section: quotes and an `,index` suffix removed,
    /// forward slashes read as backslashes. `nil` without one.
    static func iconValue(inAutorunINF data: Data) -> String? {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
        var inAutorun = false
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(";") || line.isEmpty { continue }
            if line.hasPrefix("[") {
                inAutorun = line.lowercased().hasPrefix("[autorun]")
                continue
            }
            guard inAutorun, let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "icon" else { continue }
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\""), let closing = value.dropFirst().firstIndex(of: "\"") {
                value = String(value[value.index(after: value.startIndex)..<closing])
            } else if let comma = value.lastIndex(of: ","), value[value.index(after: comma)...].allSatisfy({ $0.isNumber || $0 == "-" }) {
                value = String(value[..<comma])
            }
            value = value.replacingOccurrences(of: "/", with: "\\").trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
        return nil
    }

    /// `f_fstypename` of the file system mounted at `root`.
    static func fileSystemType(of root: URL) -> String? {
        var info = statfs()
        guard statfs(root.path, &info) == 0 else { return nil }
        return withUnsafePointer(to: &info.f_fstypename) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
        }
    }
}
