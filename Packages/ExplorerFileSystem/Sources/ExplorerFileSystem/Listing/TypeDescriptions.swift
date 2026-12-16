import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// T1 type information computed in memory from the name (VIEWS-G271): the UTType of an
/// extension, whether a folder extension denotes a package, and the localized Type column text
/// (VIEW-027, Appendix C `type`). The text comes from Core's ``TypeDescriptionResolver``: the
/// system's kind text like Finder's Kind ("Plain Text Document"), with the Windows rules for
/// folders, unknown types and shortcuts. Results are cached per extension and per UTType; the
/// caches are cleared when the locale changes (NAV-003 "Names refresh on
/// NSLocale.currentLocaleDidChange").
public final class TypeDescriptions: Sendable {
    /// The shared cache.
    public static let shared = TypeDescriptions()

    private struct State {
        var fileTypes: [String: UTType?] = [:]
        var folderTypes: [String: UTType?] = [:]
    }

    private let state = Mutex(State())
    /// The resolver of the Type column texts and system kinds.
    public let resolver: TypeDescriptionResolver

    /// Type information. `resolver` defaults to Core's shared resolver, or to one of its own
    /// that observes a custom `notificationCenter` for locale changes.
    public init(notificationCenter: NotificationCenter = .default, resolver: TypeDescriptionResolver? = nil) {
        // The default center shares Core's resolver (and its cache) with the other packages.
        self.resolver = resolver ?? (notificationCenter === NotificationCenter.default
            ? TypeDescriptionResolver.shared : TypeDescriptionResolver(notificationCenter: notificationCenter))
    }

    /// Clears the cached descriptions (after a locale or language change).
    public func invalidate() {
        resolver.invalidate()
    }

    /// The UTType of a regular file's extension (`nil` without extension).
    public func fileType(forExtension fileExtension: String) -> UTType? {
        guard !fileExtension.isEmpty else { return nil }
        let key = fileExtension.lowercased()
        if let cached = state.withLock({ $0.fileTypes[key] }) { return cached }
        let type = UTType(filenameExtension: key)
        state.withLock { $0.fileTypes[key] = .some(type) }
        return type
    }

    /// The UTType of a folder's extension, conforming to `public.directory` (`nil` without extension).
    public func folderType(forExtension fileExtension: String) -> UTType? {
        guard !fileExtension.isEmpty else { return nil }
        let key = fileExtension.lowercased()
        if let cached = state.withLock({ $0.folderTypes[key] }) { return cached }
        let type = UTType(filenameExtension: key, conformingTo: .directory)
        state.withLock { $0.folderTypes[key] = .some(type) }
        return type
    }

    /// Whether a folder with this extension is a package according to LaunchServices
    /// (`com.apple.package` conformance of the declared type).
    public func isPackageExtension(_ fileExtension: String) -> Bool {
        guard let type = folderType(forExtension: fileExtension), !type.isDynamic else { return false }
        return type.conforms(to: .package) || type.conforms(to: .bundle) && type.conforms(to: .application)
    }

    /// The system kind text of a type ("PNG image", "Plain Text Document"), cached per type;
    /// `nil` for dynamic types.
    public func systemDescription(of type: UTType) -> String? {
        resolver.systemKind(fileExtension: "", contentType: type)
    }

    /// The Type column text of an item (VIEW-027, DEV-078, DEV-179, DEV-180, DEV-181).
    public func typeDescription(kind: ItemKind, name: String, contentType: UTType?) -> String {
        resolver.typeDescription(kind: kind, name: name, contentType: contentType)
    }
}

/// Keeps notification observers alive and removes them when deallocated.
final class NotificationObserver: @unchecked Sendable {
    // Written once during initialization of the owner, read only in deinit.
    private var tokens: [(NotificationCenter, any NSObjectProtocol)] = []
    private let lock = NSLock()

    func observe(_ name: Notification.Name, in center: NotificationCenter, _ handler: @escaping @Sendable () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: nil) { _ in handler() }
        lock.withLock { tokens.append((center, token)) }
    }

    /// Observes a notification whose volume URL (`NSWorkspace.volumeURLUserInfoKey` or
    /// `NSDevicePath`) is handed to `handler` on the posting thread.
    func observeVolumeNotification(_ name: Notification.Name, in center: NotificationCenter, _ handler: @escaping @Sendable (URL) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: nil) { notification in
            if let url = notification.userInfo?["NSWorkspaceVolumeURLKey"] as? URL {
                handler(url)
            } else if let path = notification.userInfo?["NSDevicePath"] as? String {
                handler(URL(filePath: path, directoryHint: .isDirectory))
            }
        }
        lock.withLock { tokens.append((center, token)) }
    }

    deinit {
        for (center, token) in tokens { center.removeObserver(token) }
    }
}
