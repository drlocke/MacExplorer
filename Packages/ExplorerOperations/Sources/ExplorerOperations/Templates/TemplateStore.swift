import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The New ▸ templates (OPS-096, OPS-097, OPS-098, D-44): the built-in document types, the
/// Office documents of the installed Office apps, the Pages, Numbers and Keynote documents of
/// the installed iWork apps (``ApplicationDocumentTemplate``), and every file or folder in the
/// Templates folder, merged alphabetically like Windows' ShellNew list.
///
/// The Templates folder is injected (production: `~/Library/Application Support/MacExplorer/Templates`,
/// plan §4.8), so tests never touch the user's folder. It is created on first use
/// (``ensureFolderExists()``, `file.openTemplatesFolder`). Command-type templates do not exist
/// (security, OPS-096).
public final class TemplateStore: Sendable {
    /// The Templates folder.
    public let folder: URL
    /// The built-in types offered (D-44 order is irrelevant: the menu is sorted by title). Types
    /// with a ``NewItemTemplate/BuiltIn/requiredApplication`` appear only while it is installed.
    public let builtIns: [NewItemTemplate.BuiltIn]
    private let applications: any ApplicationLookup
    private let io = WriterIOQueue(label: "templates", policy: .doNotMaterialize)
    private let blanks = BlankTemplateCache()

    /// The Templates folder below an Application Support folder
    /// (`<applicationSupport>/MacExplorer/Templates`).
    public static func defaultFolder(applicationSupport: URL) -> URL {
        applicationSupport.appending(component: "MacExplorer", directoryHint: .isDirectory)
            .appending(component: "Templates", directoryHint: .isDirectory)
    }

    public init(folder: URL, builtIns: [NewItemTemplate.BuiltIn] = NewItemTemplate.BuiltIn.allCases,
                applications: any ApplicationLookup = WorkspaceApplicationLookup()) {
        self.folder = folder
        self.builtIns = builtIns
        self.applications = applications
    }

    /// The built-in types offered now (Office documents only with their app installed).
    public func availableBuiltIns() -> [NewItemTemplate.BuiltIn] {
        builtIns.filter { type in type.requiredApplication.map(applications.isInstalled(bundleIdentifier:)) ?? true }
    }

    /// The Pages, Numbers and Keynote entries offered now: those whose app is installed and has
    /// a blank template (OPS-096). Blocking (reads the app bundles once per app version).
    func availableApplicationDocuments() -> [NewItemTemplate] {
        ApplicationDocumentTemplate.allCases.compactMap { type in
            guard let application = applications.applicationURL(bundleIdentifier: type.bundleIdentifier),
                  let blank = blanks.blankTemplate(type, inApplication: application) else { return nil }
            return type.template(copying: blank)
        }
    }

    /// Creates the Templates folder if it is missing and returns it (`file.openTemplatesFolder`,
    /// *Settings ▸ Files ▸ New items ▸ Customize Templates…*).
    public func ensureFolderExists() async throws -> URL {
        let folder = folder
        return try await io.run {
            try WriterPOSIX.makeDirectories(folder)
            return folder
        }
    }

    /// The templates in menu order: built-ins, the documents of installed iWork apps and user
    /// templates merged by title with the natural order (Windows ShellNew order, OPS-096). A
    /// missing Templates folder yields the others.
    public func templates() async throws -> [NewItemTemplate] {
        let folder = folder
        let builtIns = availableBuiltIns().map(NewItemTemplate.builtIn)
        let applicationDocuments = try await io.run { [self] in availableApplicationDocuments() }
        let user = try await io.run { try Self.userTemplates(in: folder) }
        return (builtIns + applicationDocuments + user).sorted { lhs, rhs in
            let order = NaturalCompare(locale: LocalizationOverride.formattingLocale).compare(lhs.menuTitle, rhs.menuTitle)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    /// The user templates in `folder`: visible files and folders (symbolic links to them are
    /// followed); hidden items, `.DS_Store` and temporary items are ignored.
    static func userTemplates(in folder: URL) throws -> [NewItemTemplate] {
        guard WriterPOSIX.exists(folder) else { return [] }
        let names: [String]
        do {
            names = try FileManager().contentsOfDirectory(atPath: folder.path)
        } catch {
            throw ExplorerError(error, url: folder)
        }
        var templates: [NewItemTemplate] = []
        for name in names where !name.hasPrefix(".") && !name.hasPrefix("Icon\r") {
            let url = folder.appending(component: name) // posix-name: readdir name
            guard let link = try? WriterPOSIX.linkStatus(url), link.st_flags & UInt32(UF_HIDDEN) == 0,
                  let info = try? WriterPOSIX.status(url) else { continue }
            if WriterPOSIX.isDirectory(info) {
                let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
                templates.append(.user(url, isFolder: !isPackage))
            } else if WriterPOSIX.isRegularFile(info) {
                templates.append(.user(url, isFolder: false))
            }
        }
        return templates
    }

    /// The job that creates a new item from `template` in `folder` (OPS-096, OPS-098).
    public func makeJob(
        _ template: NewItemTemplate,
        in folder: URL,
        namingStyle: NameGenerator.Style = .windows,
        now: @escaping @Sendable () -> Date = Date.init
    ) -> NewItemJob {
        NewItemJob(template: template, destination: folder, namingStyle: namingStyle, now: now)
    }

    /// Emits a value whenever the Templates folder or its entries change, also when the folder is
    /// created or removed (the New ▸ menu updates, OPS-098). The stream ends when the consumer
    /// cancels.
    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let watcher = TemplateFolderWatcher(folder: folder) { continuation.yield() }
        continuation.onTermination = { @Sendable _ in watcher.stop() }
        watcher.start()
        return stream
    }
}

/// Watches a folder and its parent with kqueue vnode sources (the parent catches the folder's
/// creation, removal and renaming). The handlers are built here, in a nonisolated context, with
/// explicit `@Sendable` (INSIGHTS: system callbacks).
final class TemplateFolderWatcher: Sendable {
    private struct State {
        var folderSource: (any DispatchSourceFileSystemObject)?
        var parentSource: (any DispatchSourceFileSystemObject)?
        var folderExists = false
        var stopped = false
    }

    private let folder: URL
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "de.macexplorer.operations.templates.watch")
    private let state = Mutex(State())

    init(folder: URL, onChange: @escaping @Sendable () -> Void) {
        self.folder = folder
        self.onChange = onChange
    }

    func start() {
        queue.async { [self] in
            armParent()
            armFolder()
        }
    }

    func stop() {
        let sources = state.withLock { state -> [any DispatchSourceFileSystemObject] in
            state.stopped = true
            let sources = [state.folderSource, state.parentSource].compactMap { $0 }
            state.folderSource = nil
            state.parentSource = nil
            return sources
        }
        for source in sources { source.cancel() }
    }

    private func makeSource(for url: URL, handler: @escaping @Sendable () -> Void) -> (any DispatchSourceFileSystemObject)? {
        let descriptor = open(url.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .link, .attrib, .extend, .revoke], queue: queue
        )
        source.setEventHandler(handler: handler)
        source.setCancelHandler { @Sendable in close(descriptor) }
        source.resume()
        return source
    }

    private func armParent() {
        let parent = folder.deletingLastPathComponent()
        let source = makeSource(for: parent) { @Sendable [self] in parentChanged() }
        let keep = state.withLock { state -> Bool in
            guard !state.stopped else { return false }
            state.parentSource = source
            return true
        }
        if !keep { source?.cancel() }
    }

    private func armFolder() {
        let exists = WriterPOSIX.exists(folder)
        let source = exists ? makeSource(for: folder) { @Sendable [self] in folderChanged() } : nil
        let obsolete = state.withLock { state -> (any DispatchSourceFileSystemObject)? in
            guard !state.stopped else { return source }
            let old = state.folderSource
            state.folderSource = source
            state.folderExists = source != nil
            return old
        }
        obsolete?.cancel()
    }

    private func parentChanged() {
        let existsNow = WriterPOSIX.exists(folder)
        let existed = state.withLock { $0.folderExists }
        if existsNow != existed {
            armFolder()
            onChange()
        }
    }

    private func folderChanged() {
        if !WriterPOSIX.exists(folder) { armFolder() }
        onChange()
    }
}
