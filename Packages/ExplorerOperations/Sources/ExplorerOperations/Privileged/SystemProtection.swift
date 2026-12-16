import Darwin
import Foundation

/// Detects items that macOS System Integrity Protection guards (OPS-066, DEV-161): no
/// "Continue as Administrator" is offered for them, because not even root may change them.
public enum SystemProtection {
    /// Path prefixes protected by SIP (`/usr/local` is the exception below `/usr`).
    public static let protectedPrefixes = ["/System", "/usr", "/bin", "/sbin"]

    /// Paths inside the protected prefixes that stay writable for administrators.
    public static let writableExceptions = ["/usr/local"]

    /// Whether `path` lies in a SIP-protected location (pure path check).
    public static func isProtectedPath(_ path: String) -> Bool {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        func isInside(_ prefix: String) -> Bool { standardized == prefix || standardized.hasPrefix(prefix + "/") }
        if writableExceptions.contains(where: isInside) { return false }
        // The data volume's firmlinked /System/Volumes/Data is the user's data, not the system.
        if isInside("/System/Volumes/Data") {
            let remainder = String(standardized.dropFirst("/System/Volumes/Data".count))
            return remainder.isEmpty ? false : isProtectedPath(remainder)
        }
        return protectedPrefixes.contains(where: isInside)
    }

    /// Whether an item is protected: its path is in a SIP location or the item carries the
    /// `SF_RESTRICTED` flag.
    public static func isProtected(_ url: URL) -> Bool {
        if isProtectedPath(url.path) { return true }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_RESTRICTED) != 0
    }
}
