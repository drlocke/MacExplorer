import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

// AppleScript (MAC-G060): Cocoa Scripting over `MacExplorer.sdef`, a subset of Finder's
// dictionary with Finder's four-character codes. The application's properties are answered by
// the app delegate (`application(_:delegateHandlesKey:)`, ``ScriptingKeys``); its window
// elements are ``ScriptableWindow`` objects over the browser windows, front to back; `reveal`,
// `select` and `make new Finder window` are command classes. `open` is AppKit's (the delegate's
// `application(_:open:)`, the same route as the Apple Event handler). Every value is a file URL
// (`«class furl»`), so `POSIX path of` works.

/// The application keys the app delegate answers for Cocoa Scripting.
enum ScriptingKeys {
    /// The keys of `MacExplorer.sdef`'s application class that the delegate implements.
    static let delegated: Set<String> = ["scriptSelection", "insertionLocation", "scriptHome", "scriptDesktop", "startupDisk", "explorerWindows"]
}

/// The Finder view enumeration (`ecvw`) and MacExplorer's eight layouts.
enum ScriptViewCode {
    /// Finder's icon view: medium icons.
    static let iconView = fourCharCode("icnv")
    /// Finder's list view: Details.
    static let listView = fourCharCode("lsvw")
    /// Finder's column view (no Columns layout, D-15): Details.
    static let columnView = fourCharCode("clvw")
    /// Finder's flow / gallery view: large icons.
    static let flowView = fourCharCode("flvw")

    /// The code of a layout.
    static func code(for layout: ViewLayout) -> FourCharCode {
        switch layout {
        case .extraLargeIcons: fourCharCode("xlic")
        case .largeIcons: fourCharCode("lgic")
        case .mediumIcons: iconView
        case .smallIcons: fourCharCode("smic")
        case .list: fourCharCode("mxls")
        case .details: listView
        case .tiles: fourCharCode("tile")
        case .content: fourCharCode("cntv")
        }
    }

    /// The layout of a code (`nil` for unknown codes).
    static func layout(for code: FourCharCode) -> ViewLayout? {
        if code == columnView { return .details }
        if code == flowView { return .largeIcons }
        return ViewLayout.allCases.first { self.code(for: $0) == code }
    }

    /// The four-character code of a four-letter ASCII string.
    nonisolated static func fourCharCode(_ text: String) -> FourCharCode {
        text.utf8.prefix(4).reduce(0) { ($0 << 8) | FourCharCode($1) }
    }
}

/// The script-facing values of the application, answered by the app delegate.
extension AppDelegate {
    func application(_ sender: NSApplication, delegateHandlesKey key: String) -> Bool {
        ScriptingKeys.delegated.contains(key)
    }

    /// The model the scripts act on.
    private var scriptedApp: AppModel? { environment?.app }

    /// The browser windows, front to back.
    @objc var explorerWindows: [ScriptableWindow] {
        guard let environment else { return [] }
        let factory = environment.windowFactory
        var ordered: [WindowAssembly] = []
        for window in NSApplication.shared.orderedWindows {
            if let assembly = factory.assembly(of: window), !ordered.contains(where: { $0 === assembly }) { ordered.append(assembly) }
        }
        for assembly in factory.assemblies.values where !ordered.contains(where: { $0 === assembly }) { ordered.append(assembly) }
        return ordered.enumerated().compactMap { index, assembly in
            assembly.window.map { ScriptableWindow(windowModel: assembly.windowModel, window: $0, index: index + 1) }
        }
    }

    /// The window the application-level properties refer to: the front browser window.
    private var scriptFrontWindow: WindowModel? { explorerWindows.first?.windowModel }

    /// `selection`: the selected items of the front window's active tab.
    @objc var scriptSelection: [URL] {
        get { scriptFrontWindow?.activeTab?.selection.selectedItems.map(\.url) ?? [] }
        set { ScriptActions.select(newValue, in: scriptFrontWindow) }
    }

    /// `insertion location`: the front window's folder, the Desktop without one.
    @objc var insertionLocation: URL? {
        if let window = scriptFrontWindow { return window.activeTab?.location.folderURL ?? scriptDesktop }
        return scriptDesktop
    }

    /// `home`.
    @objc var scriptHome: URL? { scriptedApp?.homeDirectory }

    /// `desktop`.
    @objc var scriptDesktop: URL? {
        scriptedApp.map { $0.homeDirectory.appending(component: "Desktop", directoryHint: .isDirectory) }
    }

    /// `startup disk`.
    @objc var startupDisk: URL { URL(fileURLWithPath: "/", isDirectory: true) }

    /// Unique-ID lookup of a window element (`window id "…"`).
    @objc func valueInExplorerWindowsWithUniqueID(_ uniqueID: String) -> ScriptableWindow? {
        explorerWindows.first { $0.uniqueID == uniqueID }
    }
}

/// The base class of the scripting `window` (`cwin`).
@objc(ScriptableWindowBase)
class ScriptableWindowBase: NSObject {}

/// A browser window as the scripting `Finder window` (`brow`, synonym `explorer window`): its
/// identity, title, front-to-back index, bounds, the folder it shows (`target`, settable) and
/// its layout (`current view`, settable).
@objc(ScriptableWindow)
final class ScriptableWindow: ScriptableWindowBase {
    /// The window's model.
    let windowModel: WindowModel
    private weak var window: NSWindow?
    /// The 1-based position front to back.
    @objc let index: Int

    /// `id`: the window model's identity.
    @objc nonisolated let uniqueID: String

    init(windowModel: WindowModel, window: NSWindow, index: Int) {
        self.windowModel = windowModel
        self.window = window
        self.index = index
        uniqueID = windowModel.id.uuidString
    }

    /// `name`: the window title.
    @objc var name: String { window?.title ?? windowModel.activeTab?.titleInfo.baseTitle ?? "" }

    /// `target`: the folder of the active tab; setting a folder navigates there, a file shows its
    /// folder with the file selected.
    @objc var target: URL? {
        get { windowModel.activeTab?.location.folderURL }
        set {
            guard let url = newValue?.standardizedFileURL, let tab = windowModel.activeTab else { return }
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) // lint:allow scripting value check, not a listing
            guard exists else { return }
            if isDirectory.boolValue {
                Task { _ = await tab.navigate(to: .appFolder(url)) }
            } else {
                ScriptActions.select([url], in: windowModel)
            }
        }
    }

    /// `current view`: the layout of the active tab as a Finder view code.
    @objc var currentView: FourCharCode {
        get { ScriptViewCode.code(for: windowModel.activeTab?.viewSettings.layout ?? .details) }
        set {
            guard let layout = ScriptViewCode.layout(for: newValue), let tab = windowModel.activeTab else { return }
            tab.updateView { $0.layout = layout }
        }
    }

    /// `bounds`: the frame as a QuickDraw rectangle (top-left origin on the primary display).
    @objc var boundsAsQDRect: Data {
        get {
            guard let frame = window?.frame else { return Data() }
            let height = NSScreen.screens.first?.frame.height ?? frame.maxY
            let top = height - frame.maxY
            let rect = QuickDrawRect(top: Int16(clamping: Int(top.rounded())), left: Int16(clamping: Int(frame.minX.rounded())),
                                     bottom: Int16(clamping: Int((top + frame.height).rounded())), right: Int16(clamping: Int(frame.maxX.rounded())))
            return rect.data
        }
        set {
            guard let rect = QuickDrawRect(data: newValue), let window else { return }
            let height = NSScreen.screens.first?.frame.height ?? 0
            let frame = NSRect(x: CGFloat(rect.left), y: height - CGFloat(rect.bottom), width: CGFloat(rect.right - rect.left),
                               height: CGFloat(rect.bottom - rect.top))
            guard frame.width > 0, frame.height > 0 else { return }
            window.setFrame(frame, display: true)
        }
    }

    nonisolated override var objectSpecifier: NSScriptObjectSpecifier? {
        guard let application = NSScriptClassDescription(for: ExplorerApplication.self) else { return nil }
        return NSUniqueIDSpecifier(containerClassDescription: application, containerSpecifier: nil, key: "explorerWindows", uniqueID: uniqueID)
    }
}

/// A QuickDraw rectangle (`typeQDRectangle`, the AppleScript `rectangle`): top, left, bottom,
/// right in points, origin at the top left of the primary display.
nonisolated struct QuickDrawRect: Hashable, Sendable {
    var top: Int16
    var left: Int16
    var bottom: Int16
    var right: Int16

    init(top: Int16, left: Int16, bottom: Int16, right: Int16) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    /// The rectangle of an 8-byte value in host byte order.
    init?(data: Data) {
        guard data.count == 8 else { return nil }
        let values = data.withUnsafeBytes { raw in (0..<4).map { raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self) } }
        self.init(top: values[0], left: values[1], bottom: values[2], right: values[3])
    }

    /// The 8-byte value in host byte order.
    var data: Data {
        var bytes = Data()
        for value in [top, left, bottom, right] { withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) } }
        return bytes
    }
}

/// What the script commands do.
enum ScriptActions {
    /// The file URLs of a command's direct parameter: files, lists of files, or specifiers of
    /// windows (their folders).
    static func fileURLs(in value: Any?) -> [URL] {
        switch value {
        case let url as URL: [url]
        case let urls as [URL]: urls
        case let list as [Any]: list.flatMap { fileURLs(in: $0) }
        case let specifier as NSScriptObjectSpecifier: fileURLs(in: specifier.objectsByEvaluatingSpecifier)
        case let window as ScriptableWindow: window.target.map { [$0] } ?? []
        case let text as String where text.hasPrefix("/"): [URL(fileURLWithPath: text)]
        default: []
        }
    }

    /// Selects items: in the front window's tab when they are in its folder, otherwise their
    /// folder opens with them selected (`reveal`).
    static func select(_ urls: [URL], in window: WindowModel?) {
        guard !urls.isEmpty else {
            window?.activeTab?.selection.setSelection([])
            return
        }
        if let tab = window?.activeTab, let folder = tab.location.folderURL.map(canonicalPath),
           urls.allSatisfy({ canonicalPath($0.deletingLastPathComponent()) == folder }) {
            // The tab's items are identified by its own path form (`/var` or `/private/var`).
            let ids = urls.map { ItemID(url: folderURL(tab).appending(component: $0.lastPathComponent)) } // posix-name: lastPathComponent of an item URL
            Task {
                // The items may still be arriving (a file created just now).
                for _ in 0..<40 {
                    let snapshot = tab.contents.snapshot
                    if ids.allSatisfy(snapshot.contains) { break }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                tab.selection.setSelection(ids)
            }
            return
        }
        reveal(urls, fallback: window?.app)
    }

    /// The path of a file URL with symbolic links resolved (`/var` and `/private/var` compare equal).
    static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false).replacingOccurrences(of: "(?<=.)/$", with: "", options: .regularExpression)
    }

    /// The folder URL of a tab (its own path form).
    private static func folderURL(_ tab: TabModel) -> URL {
        tab.location.folderURL ?? URL(fileURLWithPath: "/", isDirectory: true)
    }

    /// Reveals items: the items' folders open with the items selected.
    static func reveal(_ urls: [URL], fallback: AppModel? = nil) {
        guard !urls.isEmpty else { return }
        perform(fallback: fallback) { app in _ = await app.openRouter.route(.reveal(urls)) }
    }

    /// Runs work on the app model: through the launch queue of external requests (a script that
    /// launched MacExplorer waits for the session restore), directly where there is no launch
    /// queue (hosted tests, snapshots).
    static func perform(fallback: AppModel? = nil, _ work: @escaping (AppModel) async -> Void) {
        guard let delegate = NSApp.delegate as? AppDelegate else {
            if let fallback { Task { await work(fallback) } }
            return
        }
        if delegate.runMode != .normal, let app = delegate.environment?.app ?? fallback {
            Task { await work(app) }
            return
        }
        delegate.externalRequests.enqueue(work)
    }

    /// The delegate's front window.
    static var frontWindow: WindowModel? { (NSApp.delegate as? AppDelegate)?.explorerWindows.first?.windowModel }
}

/// `reveal` (`miscmvis`): the items' folders open with the items selected, as for the Apple
/// Event handler and Show in Finder.
@objc(ScriptRevealCommand)
nonisolated final class ScriptRevealCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        nonisolated(unsafe) let value = directParameter
        MainActor.assumeIsolated {
            ScriptActions.reveal(ScriptActions.fileURLs(in: value))
        }
        return nil
    }
}

/// `select` (`miscslct`): selects the items in the front window.
@objc(ScriptSelectCommand)
nonisolated final class ScriptSelectCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        nonisolated(unsafe) let value = directParameter
        MainActor.assumeIsolated {
            let urls = ScriptActions.fileURLs(in: value)
            ScriptActions.select(urls, in: ScriptActions.frontWindow)
        }
        return nil
    }
}

/// `make new Finder window [to <folder>]` (`corecrel`): a new window at the folder (or the start
/// location); the result is the new window.
@objc(ScriptMakeCommand)
nonisolated final class ScriptMakeCommand: NSScriptCommand {
    /// The classes `make` creates: `Finder window` and `window`.
    static let windowClasses: Set<FourCharCode> = [ScriptViewCode.fourCharCode("brow"), ScriptViewCode.fourCharCode("cwin")]

    override func performDefaultImplementation() -> Any? {
        let arguments = evaluatedArguments ?? [:]
        let objectClass = (arguments["ObjectClass"] as? NSNumber).map { FourCharCode(truncatingIfNeeded: $0.uint32Value) }
        guard let objectClass, Self.windowClasses.contains(objectClass) else {
            scriptErrorNumber = errAEEventNotHandled
            scriptErrorString = "MacExplorer can only make new Finder windows."
            return nil
        }
        nonisolated(unsafe) let target = arguments["Target"]
        nonisolated(unsafe) let command = self
        // A script running inside MacExplorer itself waits on the main thread for the reply, so
        // the window cannot be awaited there: it opens right after the reply (no result).
        let fromThisProcess = Self.isSentByThisProcess(appleEvent)
        let started: Bool = MainActor.assumeIsolated {
            guard let delegate = NSApp.delegate as? AppDelegate, let app = delegate.environment?.app else { return false }
            let folder = ScriptActions.fileURLs(in: target).first
            if !fromThisProcess { command.suspendExecution() }
            Task { @MainActor in
                // VIEWS-G221: the spare window when one is ready.
                let window = await delegate.externalRequests.openWindow(in: app, at: folder.map(Location.appFolder), origin: .external)
                app.onWindowActivationRequested?(window)
                guard !fromThisProcess else { return }
                let created = delegate.explorerWindows.first { $0.windowModel === window }
                command.resumeExecution(withResult: created?.objectSpecifier)
            }
            return true
        }
        if !started { scriptErrorNumber = errAEEventFailed }
        return nil
    }

    /// Whether an Apple Event comes from this process (an in-process `NSAppleScript`).
    static func isSentByThisProcess(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let sender = event?.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) else { return false }
        return sender.int32Value == getpid()
    }
}
