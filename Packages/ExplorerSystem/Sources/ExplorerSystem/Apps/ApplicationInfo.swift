import Foundation

/// The facts about an installed app that menus, sheets and Properties show.
public struct ApplicationInfo: Sendable, Hashable, Identifiable {
    /// The bundle URL (`/Applications/TextEdit.app`).
    public var url: URL
    /// `CFBundleIdentifier`, when the bundle declares one.
    public var bundleIdentifier: String?
    /// The localized display name without the `.app` extension ("TextEdit", „Rechner“).
    public var name: String
    /// `CFBundleShortVersionString` (or `CFBundleVersion`), when declared.
    public var version: String?

    public init(url: URL, bundleIdentifier: String? = nil, name: String, version: String? = nil) {
        self.url = url
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.version = version
    }

    /// The identity of the app: its standardized bundle path.
    public var id: String { url.standardizedFileURL.path }

    /// Whether two infos denote the same bundle on disk.
    public func isSameBundle(as other: ApplicationInfo) -> Bool { id == other.id }
}

/// Reads ``ApplicationInfo`` from app bundles (Info.plist and the localized name).
public struct ApplicationMetadataReader: Sendable {
    public init() {}

    /// The metadata of the app at `url`. Bundles without a readable Info.plist still get a name
    /// derived from the file name.
    public func info(for url: URL) -> ApplicationInfo {
        let infoPlist = Self.infoDictionary(of: url)
        let identifier = infoPlist?["CFBundleIdentifier"] as? String
        let version = (infoPlist?["CFBundleShortVersionString"] as? String) ?? (infoPlist?["CFBundleVersion"] as? String)
        return ApplicationInfo(url: url, bundleIdentifier: identifier, name: Self.displayName(of: url, infoPlist: infoPlist),
                               version: version.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// The bundle identifier of the app at `url`.
    public func bundleIdentifier(of url: URL) -> String? {
        Self.infoDictionary(of: url)?["CFBundleIdentifier"] as? String
    }

    /// The Info.plist of a bundle, read directly (no `Bundle` cache, so a replaced bundle is re-read).
    static func infoDictionary(of url: URL) -> [String: Any]? {
        let candidates = [
            url.appendingPathComponent("Contents/Info.plist"),
            url.appendingPathComponent("Info.plist"),
        ]
        for candidate in candidates {
            guard let data = try? Data(contentsOf: candidate),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { continue }
            return plist
        }
        return nil
    }

    /// The localized display name: Launch Services' localized name, then the bundle's display
    /// name keys, then the file name, always without the `.app` extension.
    static func displayName(of url: URL, infoPlist: [String: Any]?) -> String {
        if let localized = try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName, !localized.isEmpty {
            return strippingAppExtension(localized)
        }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let name = infoPlist?[key] as? String, !name.isEmpty { return name }
        }
        return strippingAppExtension(url.lastPathComponent)
    }

    static func strippingAppExtension(_ name: String) -> String {
        name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
