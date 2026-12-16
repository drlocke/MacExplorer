import AppIntents
import AppKit
import ExplorerCore
import ExplorerModel
import Foundation
import UniformTypeIdentifiers

// The App Intents of MacExplorer (DEV-195, SRCH-093, MAC-G061, MAC-G082, SEARCH-G007): actions for
// Shortcuts, Spotlight and Siri. Titles, descriptions and parameter titles are keys of the app's
// String Catalog (`Localizable.xcstrings`, English and German, ``AppIntentStrings``); the phrases
// of ``MacExplorerShortcuts`` live in `AppShortcuts.xcstrings`.
//
// The intents' work runs on the main actor through ``IntentRunner``, which waits for the app model
// when an intent launched MacExplorer.

/// Why an intent could not do its work (shown by Shortcuts).
nonisolated enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    /// MacExplorer has no app model (it is quitting, or runs as a test host).
    case notReady
    /// The front window does not show a folder.
    case noFolder
    /// The item does not exist.
    case itemNotFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "intent.error.notReady"
        case .noFolder: "intent.error.noFolder"
        case .itemNotFound: "intent.error.itemNotFound"
        }
    }
}

/// The catalog keys of the intents (declared for `make l10n-check`, resolved by the system from
/// the `LocalizedStringResource` literals of the intents). A key with a placeholder is written
/// with an interpolated format (`\("%@")`), which is how the check recognizes placeholders.
nonisolated enum AppIntentStrings {
    static let keys: [String] = [
        locKey("intent.openFolder.title"), locKey("intent.openFolder.description"), locKey("intent.openFolder.folder"),
        locKey("intent.revealFile.title"), locKey("intent.revealFile.description"), locKey("intent.revealFile.file"),
        locKey("intent.newWindow.title"), locKey("intent.newWindow.description"), locKey("intent.newWindow.folder"),
        locKey("intent.searchFiles.title"), locKey("intent.searchFiles.description"), locKey("intent.searchFiles.query"),
        locKey("intent.searchFiles.folder"),
        locKey("intent.showTag.title"), locKey("intent.showTag.description"), locKey("intent.showTag.tag"),
        locKey("intent.getSelectedItems.title"), locKey("intent.getSelectedItems.description"),
        locKey("intent.getCurrentFolder.title"), locKey("intent.getCurrentFolder.description"),
        locKey("intent.error.notReady"), locKey("intent.error.noFolder"), locKey("intent.error.itemNotFound"),
        locKey("intent.shortcut.newWindow"), locKey("intent.shortcut.openFolder"), locKey("intent.shortcut.search"),
        locKey("intent.shortcut.selection"), locKey("intent.shortcut.currentFolder"),
    ]
}

/// Runs the work of an intent on the app model: at once while the model exists, otherwise
/// queued until a launch the intent caused has built it (``ExternalRequests``).
enum IntentRunner {
    /// The app model the intents act on (`nil` = the app delegate's).
    static var appOverride: AppModel?

    /// Runs `work` with the app model.
    static func run<Value: Sendable>(_ work: @escaping @MainActor @Sendable (AppModel) async throws -> Value) async throws -> Value {
        if let app = appOverride { return try await work(app) }
        guard let delegate = NSApp.delegate as? AppDelegate, delegate.runMode == .normal || delegate.environment != nil else { throw IntentFailure.notReady }
        if let app = delegate.environment?.app { return try await work(app) }
        return try await withCheckedThrowingContinuation { continuation in
            delegate.externalRequests.enqueue { app in
                do {
                    continuation.resume(returning: try await work(app))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// A new window for an intent: the spare window when one is ready (VIEWS-G221).
    static func openWindow(in app: AppModel, at location: Location?) async -> WindowModel {
        if let requests = (NSApp.delegate as? AppDelegate)?.externalRequests, requests.app === app {
            return await requests.openWindow(in: app, at: location, origin: .external)
        }
        return await app.openWindow(at: location, origin: .external)
    }

    /// The window the intents act on: the frontmost browser window on the active Space, else the
    /// key window, else any.
    static func frontWindow(of app: AppModel) -> WindowModel? {
        app.openRouter.frontmostWindowOnActiveSpace() ?? app.keyWindow ?? app.windows.first
    }

    /// The URLs selected in the front window's active tab, in display order.
    static func selectedItems(in app: AppModel) -> [URL] {
        frontWindow(of: app)?.activeTab?.selection.selectedItems.map(\.url) ?? []
    }

    /// The folder of the front window's active tab (a search shows its first searched folder).
    static func currentFolder(in app: AppModel) -> URL? {
        guard let location = frontWindow(of: app)?.activeTab?.location else { return nil }
        if let folder = location.folderURL { return folder }
        if case .search(let request) = location { return request.searchedFolders.first }
        return nil
    }

    /// The file URL of an intent file (`nil` for data without a file).
    nonisolated static func url(of file: IntentFile?) -> URL? {
        file?.fileURL?.standardizedFileURL
    }
}

// MARK: Opening

/// "Open Folder in MacExplorer" (DEV-195): the folder opens per the external routing (a tab
/// that shows it, a new tab of the front window, or a new window).
struct OpenFolderIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.openFolder.title"
    static let description = IntentDescription("intent.openFolder.description")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "intent.openFolder.folder", supportedContentTypes: [.folder])
    var folder: IntentFile

    func perform() async throws -> some IntentResult {
        guard let url = IntentRunner.url(of: folder) else { throw IntentFailure.itemNotFound }
        guard FileManager.default.fileExists(atPath: url.path) else { throw IntentFailure.itemNotFound }
        try await IntentRunner.run { app in
            _ = await app.openRouter.route(.folders([url]))
        }
        return .result()
    }
}

/// "Reveal in MacExplorer" (DEV-195): the item's folder opens with the item selected.
struct RevealFileIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.revealFile.title"
    static let description = IntentDescription("intent.revealFile.description")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "intent.revealFile.file")
    var file: IntentFile

    func perform() async throws -> some IntentResult {
        guard let url = IntentRunner.url(of: file), FileManager.default.fileExists(atPath: url.path) else { throw IntentFailure.itemNotFound }
        try await IntentRunner.run { app in
            _ = await app.openRouter.route(.reveal([url]))
        }
        return .result()
    }
}

/// "New MacExplorer Window" (DEV-195): a new window at the start location or at a folder.
struct NewWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.newWindow.title"
    static let description = IntentDescription("intent.newWindow.description")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "intent.newWindow.folder", supportedContentTypes: [.folder])
    var folder: IntentFile?

    func perform() async throws -> some IntentResult {
        let url = IntentRunner.url(of: folder)
        if let url, !FileManager.default.fileExists(atPath: url.path) { throw IntentFailure.itemNotFound }
        try await IntentRunner.run { app in
            let window = await IntentRunner.openWindow(in: app, at: url.map(Location.appFolder))
            app.onWindowActivationRequested?(window)
        }
        return .result()
    }
}

// MARK: Searching

/// "Search Files in MacExplorer" (SRCH-093): a search for the query in a folder (default: the
/// default scope of the front window's location) in a new tab of the front window.
struct SearchFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.searchFiles.title"
    static let description = IntentDescription("intent.searchFiles.description")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "intent.searchFiles.query")
    var query: String

    @Parameter(title: "intent.searchFiles.folder", supportedContentTypes: [.folder])
    var folder: IntentFile?

    init() {}

    /// A search intent with its parameters (tests, the App Shortcut).
    init(query: String, folder: URL?) {
        self.query = query
        self.folder = folder.map { IntentFile(fileURL: $0, filename: $0.lastPathComponent, type: .folder) }
    }

    func perform() async throws -> some IntentResult {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = IntentRunner.url(of: folder)
        if let scope, !FileManager.default.fileExists(atPath: scope.path) { throw IntentFailure.itemNotFound }
        guard !text.isEmpty else { return .result() }
        try await IntentRunner.run { app in
            await Self.search(text, in: scope, app: app)
        }
        return .result()
    }

    /// Opens the search in a new tab of the front window (a new window when none is open).
    @MainActor
    static func search(_ query: String, in folder: URL?, app: AppModel) async {
        let window = IntentRunner.frontWindow(of: app)
        let location: Location
        if let folder {
            let scope = SearchScope(location: .appFolder(folder), includesSubfolders: true)
            location = SearchURLCodec.Decoded(query: query).location(defaultScope: scope, options: SearchOptions(snapshotOf: app.settings))
        } else {
            location = ExternalRequests.searchLocation(for: query, from: window?.activeTab, app: app)
        }
        if let window {
            window.openTab(at: location, activate: true, origin: .external)
            app.onWindowActivationRequested?(window)
        } else {
            let window = await app.openWindow(at: location, origin: .external)
            app.onWindowActivationRequested?(window)
        }
    }
}

/// "Show Items with Tag" (SEARCH-G007): the tag view of a tag name.
struct ShowItemsWithTagIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.showTag.title"
    static let description = IntentDescription("intent.showTag.description")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "intent.showTag.tag")
    var tag: String

    func perform() async throws -> some IntentResult {
        let name = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .result() }
        try await IntentRunner.run { app in
            _ = await app.openRouter.route(.locations([await Self.location(ofTag: name, app: app)]))
        }
        return .result()
    }

    /// The tag view of a tag name: the known tag (with its colour) like the address `tag:Name`.
    @MainActor
    static func location(ofTag name: String, app: AppModel) async -> Location {
        let resolver = AddressResolver(probe: app.services.addressProbe)
        let context = app.addressContext(for: IntentRunner.frontWindow(of: app)?.activeTab)
        if case .navigate(let location, _, _) = await resolver.resolve("tag:" + name, context: context), case .tag = location { return location }
        return .tag(TagRef(name: name))
    }
}

// MARK: Reading the front window (MAC-G061)

/// "Get Selected Items": the items selected in the front MacExplorer window as files.
struct GetSelectedItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.getSelectedItems.title"
    static let description = IntentDescription("intent.getSelectedItems.description")
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let urls = try await IntentRunner.run { app in IntentRunner.selectedItems(in: app) }
        return .result(value: urls.map { IntentFile(fileURL: $0, filename: $0.lastPathComponent, type: UTType(filenameExtension: $0.pathExtension)) })
    }
}

/// "Get Current Folder": the folder shown in the front MacExplorer window.
struct GetCurrentFolderIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.getCurrentFolder.title"
    static let description = IntentDescription("intent.getCurrentFolder.description")
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let url = try await IntentRunner.run({ app in IntentRunner.currentFolder(in: app) }) else { throw IntentFailure.noFolder }
        return .result(value: IntentFile(fileURL: url, filename: url.lastPathComponent, type: .folder))
    }
}

// MARK: App Shortcuts (MAC-G082)

/// The App Shortcuts Siri and Spotlight offer without setup; every phrase names the app.
struct MacExplorerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NewWindowIntent(), phrases: ["Open a new window in \(.applicationName)", "New \(.applicationName) window"],
                    shortTitle: "intent.shortcut.newWindow", systemImageName: "macwindow.badge.plus")
        AppShortcut(intent: OpenFolderIntent(), phrases: ["Open a folder in \(.applicationName)"],
                    shortTitle: "intent.shortcut.openFolder", systemImageName: "folder")
        AppShortcut(intent: SearchFilesIntent(), phrases: ["Search files in \(.applicationName)", "Find files with \(.applicationName)"],
                    shortTitle: "intent.shortcut.search", systemImageName: "magnifyingglass")
        AppShortcut(intent: GetSelectedItemsIntent(), phrases: ["Get the selected items in \(.applicationName)"],
                    shortTitle: "intent.shortcut.selection", systemImageName: "checklist")
        AppShortcut(intent: GetCurrentFolderIntent(), phrases: ["Get the current folder in \(.applicationName)"],
                    shortTitle: "intent.shortcut.currentFolder", systemImageName: "folder.badge.questionmark")
    }
}
