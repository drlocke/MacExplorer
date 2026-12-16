import Darwin
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// The Type column text of an item (VIEW-027, Appendix C `type`), shared by every package that
/// builds `FileItem`s (listings, archives, search results, the name index).
///
/// A file of a declared type shows the system's kind text, the same text Finder shows as
/// "Kind" (`URLResourceValues.localizedTypeDescription`): "Plain Text Document",
/// "Rich Text Document", „Reines Textdokument“. The kind comes from Launch Services per file
/// name extension, so no file is touched (T1, VIEWS-G271); it follows the process language
/// like Finder and is cached per extension. `UTType.localizedDescription` ("text",
/// "rich text (RTF)") is only the fallback when Launch Services has no kind.
///
/// The Windows rules come on top: folders "Folder" / „Ordner“; unknown or dynamic types
/// "<EXT> File" / „<EXT>-Datei“; no extension "File" / „Datei“; symbolic links, aliases,
/// volumes, Internet shortcuts (`.url`, `.webloc`, `.inetloc`), Windows shortcuts (`.lnk`) and
/// ZIP archives ("Compressed (zipped) Folder") have fixed names (DEV-078, DEV-179, DEV-180,
/// DEV-181). Texts are cached per language, kind, extension and type; the cache is cleared
/// when the locale changes.
public final class TypeDescriptionResolver: Sendable {
    /// Looks up the system kind text of a file name extension (`nil` when there is none).
    public typealias KindLookup = @Sendable (_ fileExtension: String) -> String?

    /// The shared resolver over Launch Services.
    public static let shared = TypeDescriptionResolver()

    private struct State {
        var kinds: [String: String?] = [:]
        var texts: [String: String] = [:]
    }

    private let state = Mutex(State())
    private let kindLookup: KindLookup
    private let observation: LocaleObservation

    /// A resolver. `kindLookup` defaults to Launch Services (tests inject fixed kinds);
    /// `notificationCenter` delivers `NSLocale.currentLocaleDidChangeNotification`.
    public init(kindLookup: @escaping KindLookup = TypeDescriptionResolver.launchServicesKind,
                notificationCenter: NotificationCenter = .default) {
        self.kindLookup = kindLookup
        observation = LocaleObservation(center: notificationCenter)
        observation.start { [weak self] in self?.invalidate() }
    }

    /// Clears the cached kinds and texts (after a locale or language change).
    public func invalidate() {
        state.withLock { state in
            state.kinds.removeAll()
            state.texts.removeAll()
        }
    }

    /// The system kind text of a file type ("Plain Text Document"), `nil` for dynamic or
    /// unknown types. The file name extension decides; without one, the type's preferred
    /// extension is used, and `UTType.localizedDescription` when Launch Services has no kind.
    public func systemKind(fileExtension: String, contentType: UTType?) -> String? {
        let lowered = fileExtension.lowercased()
        let lookupExtension = lowered.isEmpty ? (contentType?.preferredFilenameExtension ?? "") : lowered
        let cacheKey = lookupExtension + "|" + (contentType?.identifier ?? "")
        if let cached = state.withLock({ $0.kinds[cacheKey] }) { return cached }
        var kind: String?
        if contentType.map({ !$0.isDynamic }) ?? !lookupExtension.isEmpty {
            if !lookupExtension.isEmpty, let system = kindLookup(lookupExtension), !system.isEmpty {
                kind = system
            } else if let description = contentType?.localizedDescription, !description.isEmpty {
                kind = description
            }
        }
        state.withLock { $0.kinds[cacheKey] = .some(kind) }
        return kind
    }

    /// The Type column text of an item (see the type description).
    public func typeDescription(kind: ItemKind, name: String, contentType: UTType?) -> String {
        let fileExtension = kind == .folder || kind == .volume || kind == .archiveFolder ? "" : (name as NSString).pathExtension
        let language = LocalizationOverride.effectiveLanguage ?? ""
        let cacheKey = "\(language)|\(kind.rawValue)|\(fileExtension.lowercased())|\(contentType?.identifier ?? "")"
        if let cached = state.withLock({ $0.texts[cacheKey] }) { return cached }
        let text = computeTypeDescription(kind: kind, fileExtension: fileExtension, contentType: contentType)
        state.withLock { $0.texts[cacheKey] = text }
        return text
    }

    private func computeTypeDescription(kind: ItemKind, fileExtension: String, contentType: UTType?) -> String {
        switch kind {
        case .folder, .archiveFolder:
            return ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: true, contentType: nil)
        case .symlink:
            return loc("format.type.symbolicLink")
        case .alias:
            return loc("format.type.alias")
        case .volume:
            return loc("format.type.volume")
        case .package, .file, .archiveEntry, .virtual:
            break
        }
        switch fileExtension.lowercased() {
        case "url", "webloc", "inetloc": return loc("format.type.internetShortcut")
        case "lnk": return loc("format.type.windowsShortcut")
        case "zip": return loc("format.type.zipArchive")
        case "" where kind != .package:
            // Windows: a file without an extension is a "File", whatever its content type.
            return ValueFormatter.typeDescription(systemDescription: nil, fileExtension: "", isFolder: false, contentType: nil)
        default: break
        }
        let system = systemKind(fileExtension: fileExtension, contentType: contentType)
        return ValueFormatter.typeDescription(systemDescription: system, fileExtension: fileExtension, isFolder: false, contentType: contentType)
    }

    // MARK: - Launch Services

    private typealias CopyKindString = @convention(c) (UInt32, UInt32, CFString?, UnsafeMutablePointer<Unmanaged<CFString>?>?) -> OSStatus

    /// `LSCopyKindStringForTypeInfo`, resolved at run time: the function is deprecated since
    /// macOS 10.10 but still the only public way to get Finder's kind text without a file, and
    /// resolving it keeps the build free of deprecation warnings. `nil` when it disappears.
    private static let copyKindString: CopyKindString? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY),
              let symbol = dlsym(handle, "LSCopyKindStringForTypeInfo") else { return nil }
        return unsafeBitCast(symbol, to: CopyKindString.self)
    }()

    /// The Launch Services kind text of an extension in the process language, the text Finder
    /// shows as Kind for a file with that extension (`kLSUnknownType`, `kLSUnknownCreator`).
    public static func launchServicesKind(forExtension fileExtension: String) -> String? {
        guard !fileExtension.isEmpty, let copyKindString else { return nil }
        var kind: Unmanaged<CFString>?
        guard copyKindString(0, 0, fileExtension as CFString, &kind) == noErr, let text = kind?.takeRetainedValue() as String?,
              !text.isEmpty else { return nil }
        return text
    }
}

/// Observes `NSLocale.currentLocaleDidChangeNotification` for a resolver and removes the
/// observer when the resolver goes away.
private final class LocaleObservation: Sendable {
    private let center: NotificationCenter
    private let token = Mutex<ObserverToken?>(nil)

    init(center: NotificationCenter) {
        self.center = center
    }

    func start(_ handler: @escaping @Sendable () -> Void) {
        let observer = center.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { _ in handler() }
        token.withLock { $0 = ObserverToken(observer) }
    }

    deinit {
        if let token = token.withLock({ $0 }) { center.removeObserver(token.base) }
    }
}

/// A notification observer token; the center only uses it to identify the observer.
private final class ObserverToken: @unchecked Sendable {
    let base: any NSObjectProtocol

    init(_ base: any NSObjectProtocol) {
        self.base = base
    }
}
