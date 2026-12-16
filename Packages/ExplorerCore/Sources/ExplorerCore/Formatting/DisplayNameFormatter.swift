import Foundation
import UniformTypeIdentifiers

/// Builds the name shown for an item: the display form of its name with the file name
/// extension hidden according to the Windows rule "Hide extensions for known file types"
/// (VIEW-108, D-08).
///
/// In show mode (`view.showFileNameExtensions` on, the default) every extension is shown and
/// Finder's per-file "Hide extension" flag is ignored. In hide mode, in precedence order:
/// 1. an item whose base name itself ends in a known extension ("invoice.pdf.app") always
///    shows its full name (spoofing protection);
/// 2. application bundles never show ".app";
/// 3. Finder's per-file "Hide extension" flag hides the extension;
/// 4. otherwise the extension is hidden when its type is known: it maps to a declared
///    (non-dynamic) UTType and an app is registered to open it (``isKnownExtension``).
///
/// The formatter is pure: the LaunchServices lookup and the `:`/`/` display codec are injected.
public struct DisplayNameFormatter: Sendable {
    /// `view.showFileNameExtensions`.
    public var showsExtensions: Bool
    /// Whether an extension belongs to a known type. The app injects a cached LaunchServices
    /// check ("a declared type with a registered app"); the default accepts declared types.
    public var isKnownExtension: @Sendable (String) -> Bool
    /// Converts an on-disk (POSIX) name component into its display form (NAV-G001). The app
    /// injects `FileNameCodec`; the default replaces every ":" by "/".
    public var displayComponent: @Sendable (String) -> String

    /// A formatter; extensions are shown by default (D-08).
    public init(
        showsExtensions: Bool = true,
        isKnownExtension: @escaping @Sendable (String) -> Bool = DisplayNameFormatter.isDeclaredTypeExtension,
        displayComponent: @escaping @Sendable (String) -> String = DisplayNameFormatter.defaultDisplayComponent
    ) {
        self.showsExtensions = showsExtensions
        self.isKnownExtension = isKnownExtension
        self.displayComponent = displayComponent
    }

    /// The default display codec: every ":" of a POSIX name is shown as "/" (NAV-G001).
    public static let defaultDisplayComponent: @Sendable (String) -> String = { name in
        name.replacingOccurrences(of: ":", with: "/")
    }

    /// The default known-type test: the extension maps to a declared (non-dynamic) UTType.
    public static let isDeclaredTypeExtension: @Sendable (String) -> Bool = { ext in
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return !type.isDynamic
    }

    /// The name shown for `item` (sorting and type-ahead use this string too).
    public func displayName(for item: FileItem) -> String {
        guard hidesExtension(of: item) else { return item.displayName }
        return Self.removingExtension(from: item.displayName)
    }

    /// The full display name with its extension (for VoiceOver with `accessibility.speakExtensions`).
    public func fullDisplayName(for item: FileItem) -> String { item.displayName }

    /// Whether the extension of `item` is hidden.
    public func hidesExtension(of item: FileItem) -> Bool {
        guard !showsExtensions else { return false }
        guard !item.isFolderLike, item.kind != .virtual else { return false }
        return hidesExtension(
            name: item.displayName,
            isApplication: Self.isApplication(item),
            hasHiddenExtensionFlag: item.flags.contains(.extensionHidden)
        )
    }

    /// The hide-mode rule for a display name.
    public func hidesExtension(name: String, isApplication: Bool, hasHiddenExtensionFlag: Bool) -> Bool {
        guard !showsExtensions else { return false }
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty else { return false }
        let base = (name as NSString).deletingPathExtension
        guard !base.isEmpty else { return false }
        let innerExtension = (base as NSString).pathExtension
        if !innerExtension.isEmpty, isKnownExtension(innerExtension.lowercased()) { return false }
        if isApplication, ext.lowercased() == "app" { return true }
        if hasHiddenExtensionFlag { return true }
        return isKnownExtension(ext.lowercased())
    }

    /// The part of a name the rename editor selects: the base name when the extension is
    /// shown or hidden (the extension is never selected), the whole name for folders.
    public func editableRange(for item: FileItem) -> Range<String.Index> {
        let name = displayName(for: item)
        if hidesExtension(of: item) || item.isFolderLike { return name.startIndex..<name.endIndex }
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, name.count > ext.count + 1 else { return name.startIndex..<name.endIndex }
        let end = name.index(name.endIndex, offsetBy: -(ext.count + 1))
        return name.startIndex..<end
    }

    static func removingExtension(from name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? name : base
    }

    static func isApplication(_ item: FileItem) -> Bool {
        if let type = item.contentType, type.conforms(to: .applicationBundle) { return true }
        return item.kind == .package && item.fileExtension.lowercased() == "app"
    }
}
