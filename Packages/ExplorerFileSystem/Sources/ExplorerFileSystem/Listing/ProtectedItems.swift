import ExplorerCore
import Foundation

/// "Hide protected operating system files (Recommended)" (VIEW-110): which items are protected.
///
/// Protected are items with the `SF_RESTRICTED` flag (SIP), items on the sealed system volume
/// (`/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`), the file-system metadata files
/// (`.DS_Store`, `.localized`, `.fseventsd`, `.Spotlight-V100`, `.DocumentRevisions-V100`,
/// `.TemporaryItems`, `.Trashes`, `.VolumeIcon.icns`, `Icon\r`, AppleDouble `._*`,
/// `.com.apple.timemachine.donotpresent`) and, as a T2 probe on local volumes, items carrying
/// the `com.apple.rootless` extended attribute. The classification from names, paths and flags
/// is T0 and costs no I/O.
public enum ProtectedItems {
    /// The metadata file names that are always protected.
    public static let metadataNames: Set<String> = [
        ".DS_Store", ".localized", ".fseventsd", ".Spotlight-V100", ".DocumentRevisions-V100", ".TemporaryItems",
        ".Trashes", ".VolumeIcon.icns", "Icon\r", ".com.apple.timemachine.donotpresent",
    ]

    /// The paths of the sealed system volume (the whole subtree is protected).
    public static let sealedSystemRoots: [String] = ["/System", "/usr", "/bin", "/sbin"]

    /// Subtrees of the sealed roots that are not protected (writable data locations and
    /// firmlinked paths that live on the Data volume).
    public static let sealedSystemExceptions: [String] = [
        "/usr/local", "/System/Volumes/Data", "/System/Library/Caches", "/System/Library/Assets",
        "/System/Library/AssetsV2", "/System/Library/PreinstalledAssets", "/System/Library/PreinstalledAssetsV2",
        "/System/Library/Speech", "/usr/libexec/cups", "/usr/share/snmp",
    ]

    /// Whether a name is one of the protected metadata files (including AppleDouble `._*`).
    public static func isMetadataName(_ name: String) -> Bool {
        metadataNames.contains(name) || (name.hasPrefix("._") && name.count > 2)
    }

    /// Whether a POSIX path lies on the sealed system volume.
    public static func isOnSealedSystemVolume(_ path: String) -> Bool {
        let path = Location.normalizedPath(path)
        guard sealedSystemRoots.contains(where: { Location.path(path, isInside: $0) }) else { return false }
        return !sealedSystemExceptions.contains(where: { Location.path(path, isInside: $0) })
    }

    /// The T0 classification: name, path and BSD flags.
    public static func isProtected(name: String, path: String, bsdFlags: UInt32) -> Bool {
        if bsdFlags & FileFlags.systemRestricted != 0 { return true }
        if isMetadataName(name) { return true }
        return isOnSealedSystemVolume(path)
    }

    /// The T2 probe: the `com.apple.rootless` extended attribute (local volumes only).
    static func hasRootlessAttribute(atPath path: String) -> Bool {
        ExtendedAttributes.exists("com.apple.rootless", atPath: path)
    }

    /// Whether an item counts as hidden: the hidden flag, a dot name, or a metadata file name
    /// (`Icon\r` has no dot but is never shown by Finder either).
    public static func isHidden(_ item: FileItem) -> Bool {
        item.isHiddenByFlagOrName || isMetadataName(item.name)
    }

    /// Whether an item is visible under the Show hidden items / Hide protected files settings
    /// (VIEW-110): hidden items need `showHiddenItems`; hidden items that are also protected
    /// (``ItemFlags/system``) additionally need `hideProtectedSystemFiles` off.
    ///
    /// Like Windows, where only items with both the Hidden and the System attribute are
    /// "protected operating system files", the protected class applies on top of hidden: a
    /// visible SIP item such as `/System/Applications/Calculator.app` (restricted, not hidden)
    /// stays visible, while `/usr`, `/bin` (restricted and hidden) and the metadata files need
    /// both settings.
    public static func isVisible(_ item: FileItem, showHiddenItems: Bool, hideProtectedSystemFiles: Bool) -> Bool {
        guard isHidden(item) else { return true }
        if item.flags.contains(.system) { return showHiddenItems && !hideProtectedSystemFiles }
        return showHiddenItems
    }
}
