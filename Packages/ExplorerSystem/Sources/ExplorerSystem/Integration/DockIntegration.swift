import ExplorerCore
import Foundation

/// `tools.addToDock` (CMD-171, D-54): adds an app, folder or file to the Dock.
///
/// macOS has no public API for this; the Dock's persistent tiles (`persistent-apps` for apps,
/// `persistent-others` for folders and documents in `com.apple.dock`) are extended and the Dock
/// is restarted. The command runs only after the confirmation "The Dock will restart."
/// (``confirmationMessage``). Tests inject a preference store and a process runner, so the real
/// Dock is never changed.
public final class DockIntegration: Sendable {
    /// Where an item goes in the Dock.
    public enum Section: String, Sendable, Hashable {
        /// The app side (`persistent-apps`).
        case apps = "persistent-apps"
        /// The document side next to the Trash (`persistent-others`).
        case others = "persistent-others"
    }

    /// The outcome of an addition.
    public enum Outcome: Sendable, Hashable {
        /// The tile was added and the Dock restarted.
        case added
        /// The item already has a tile; nothing changed.
        case alreadyInDock
    }

    public static let killallURL = URL(fileURLWithPath: "/usr/bin/killall")

    private let preferences: any SystemPreferencesStore
    private let processRunner: any ProcessRunning
    private let queue = IntegrationSupport.makeQueue("dock")

    public init(preferences: any SystemPreferencesStore = CFPreferencesStore(), processRunner: any ProcessRunning = ProcessRunner()) {
        self.preferences = preferences
        self.processRunner = processRunner
    }

    /// "The Dock will restart." / „Das Dock wird neu gestartet.“ (confirmation of D-54).
    public static var confirmationMessage: String { loc("dock.addConfirmation") }

    /// The section of an item: app bundles go to the app side, everything else next to the Trash.
    public static func section(for url: URL) -> Section {
        url.pathExtension.lowercased() == "app" ? .apps : .others
    }

    /// Whether the Dock already has a tile for `url`.
    public func contains(_ url: URL) async -> Bool {
        let preferences = preferences
        return await IntegrationSupport.run(on: queue) {
            let tiles = PreferenceValue.array(preferences.value(forKey: Self.section(for: url).rawValue, in: .dock)) ?? []
            return tiles.contains { Self.tileURL($0).map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(url) }
        }
    }

    /// Adds a tile for `url` (after the user confirmed) and restarts the Dock.
    @discardableResult
    public func add(_ url: URL) async throws(ExplorerError) -> Outcome {
        let preferences = preferences
        let section = Self.section(for: url)
        let outcome: Outcome = await IntegrationSupport.run(on: queue) {
            var tiles = PreferenceValue.array(preferences.value(forKey: section.rawValue, in: .dock)) ?? []
            if tiles.contains(where: { Self.tileURL($0).map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(url) }) {
                return .alreadyInDock
            }
            tiles.append(Self.tile(for: url, section: section))
            preferences.setValue(tiles, forKey: section.rawValue, in: .dock)
            preferences.synchronize(.dock)
            return .added
        }
        guard outcome == .added else { return outcome }
        do {
            // killall exits with 1 when no Dock process runs; the tile is saved either way.
            _ = try await processRunner.run(ProcessRequest(executable: Self.killallURL, arguments: ["Dock"], timeout: .seconds(10)))
        } catch {
            throw ExplorerError(error, url: url)
        }
        Log.system.info("Added a Dock tile for \(url.path, privacy: .private)")
        return .added
    }

    /// A Dock tile dictionary (`tile-data` with `file-data`, `file-label`; `file-tile` for apps
    /// and documents, `directory-tile` for folders shown as a stack).
    static func tile(for url: URL, section: Section) -> [String: Any] {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let label = url.deletingPathExtension().lastPathComponent
        var tileData: [String: Any] = [
            "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15],
            "file-label": label,
        ]
        let isFolderStack = section == .others && isDirectory && url.pathExtension.lowercased() != "app"
        if isFolderStack {
            tileData["arrangement"] = 1
            tileData["displayas"] = 1
            tileData["showas"] = 0
            tileData["file-type"] = 2
        }
        return ["tile-data": tileData, "tile-type": isFolderStack ? "directory-tile" : "file-tile"]
    }

    /// The file URL of a tile (`_CFURLString` as URL string or path).
    static func tileURL(_ tile: Any) -> URL? {
        guard let dictionary = PreferenceValue.dictionary(tile),
              let data = PreferenceValue.dictionary(dictionary["tile-data"]),
              let fileData = PreferenceValue.dictionary(data["file-data"]),
              let string = PreferenceValue.string(fileData["_CFURLString"])
        else { return nil }
        if string.hasPrefix("/") { return URL(fileURLWithPath: string) }
        return URL(string: string)
    }
}
