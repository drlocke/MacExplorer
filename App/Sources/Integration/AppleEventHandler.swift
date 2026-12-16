import AppKit
import ExplorerChromeUI
import ExplorerCore
import Foundation

/// The Apple Event handlers of the Finder replacement (plan §7; DEV-191, DEV-193, MAC-G062):
///
/// - `aevt/odoc` (open documents): folders open (the default folder handler case), files are
///   revealed: their folder opens in a new tab of the frontmost window and they are selected;
///   files with the same parent share one tab. This is also what `NSWorkspace.selectFile(_:
///   inFileViewerRootedAtPath:)`, `activateFileViewerSelecting(_:)` and `open -a` send while
///   MacExplorer is the `NSFileViewer`.
/// - `misc/mvis` (make objects visible, AppleScript `reveal`): reveals like `odoc` with files.
/// - `aevt/rapp` (reopen): with `aapd = false` a new window at the start location; otherwise the
///   Dock-click rule of TAB-059.
/// - `GURL/GURL` (get URL): `macexplorer://` URLs (DEV-195, SRCH-092).
///
/// The handlers are installed in `applicationWillFinishLaunching`, so the events of the launch
/// itself are received; they are queued in ``ExternalRequests`` until the model exists.
final class AppleEventHandler: NSObject {
    /// The `aapd` parameter of `rapp` (false: open a window at the start location).
    static let activatesWithoutWindowKeyword = AEKeyword(0x6161_7064) // 'aapd'
    /// `misc`.
    static let miscellaneousClass = AEEventClass(kAEMiscStandards)
    /// `mvis`.
    static let makeObjectsVisible = AEEventID(kAEMakeObjectsVisible)

    private let requests: ExternalRequests
    private let urls: URLSchemeHandler
    private let reopen: (Bool) -> Void

    /// - Parameters:
    ///   - requests: performs the requests.
    ///   - urls: the `macexplorer://` handler.
    ///   - reopen: the Dock-click rule (TAB-059); the argument says whether windows are visible.
    init(requests: ExternalRequests, urls: URLSchemeHandler, reopen: @escaping (Bool) -> Void) {
        self.requests = requests
        self.urls = urls
        self.reopen = reopen
    }

    /// Installs the handlers.
    func install(in manager: NSAppleEventManager = .shared()) {
        manager.setEventHandler(self, andSelector: #selector(handleOpenDocuments(_:withReplyEvent:)),
                                forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments))
        manager.setEventHandler(self, andSelector: #selector(handleReveal(_:withReplyEvent:)),
                                forEventClass: Self.miscellaneousClass, andEventID: Self.makeObjectsVisible)
        manager.setEventHandler(self, andSelector: #selector(handleReopen(_:withReplyEvent:)),
                                forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEReopenApplication))
        manager.setEventHandler(self, andSelector: #selector(handleGetURL(_:withReplyEvent:)),
                                forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    /// Removes the handlers (tests restore AppKit's).
    func uninstall(from manager: NSAppleEventManager = .shared()) {
        manager.removeEventHandler(forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments))
        manager.removeEventHandler(forEventClass: Self.miscellaneousClass, andEventID: Self.makeObjectsVisible)
        manager.removeEventHandler(forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEReopenApplication))
        manager.removeEventHandler(forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    // MARK: Handlers

    @objc func handleOpenDocuments(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        let items = Self.fileURLs(in: event.paramDescriptor(forKeyword: keyDirectObject))
        Log.app.info("odoc with \(items.count, privacy: .public) item(s)")
        requests.open(items)
    }

    @objc func handleReveal(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        let items = Self.fileURLs(in: event.paramDescriptor(forKeyword: keyDirectObject))
        Log.app.info("mvis with \(items.count, privacy: .public) item(s)")
        requests.reveal(items)
    }

    @objc func handleReopen(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        let opensWindow = event.paramDescriptor(forKeyword: Self.activatesWithoutWindowKeyword).map { !$0.booleanValue } ?? false
        Log.app.info("rapp (new window: \(opensWindow, privacy: .public))")
        let reopen = reopen
        requests.reopen(opensNewWindow: opensWindow) { _ in
            let hasVisibleWindows = NSApplication.shared.windows.contains { $0 is ExplorerWindow && $0.isVisible && !$0.isMiniaturized }
            reopen(hasVisibleWindows)
        }
    }

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        urls.handle(text)
    }

    // MARK: Descriptors

    /// The file URLs of a direct object: a list of file, alias or bookmark descriptors, or one.
    static func fileURLs(in descriptor: NSAppleEventDescriptor?) -> [URL] {
        guard let descriptor else { return [] }
        if descriptor.descriptorType == typeAEList {
            guard descriptor.numberOfItems > 0 else { return [] }
            return (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0).flatMap(fileURL(of:)) }
        }
        return fileURL(of: descriptor).map { [$0] } ?? []
    }

    /// The file URL of one descriptor (file URL, alias, bookmark or a POSIX path string).
    static func fileURL(of descriptor: NSAppleEventDescriptor) -> URL? {
        let textTypes: Set<DescType> = [typeUnicodeText, typeUTF8Text, typeChar]
        if textTypes.contains(descriptor.descriptorType) {
            guard let text = descriptor.stringValue else { return nil }
            if text.lowercased().hasPrefix("file://") { return URL(string: text) }
            return text.hasPrefix("/") ? URL(fileURLWithPath: text) : nil
        }
        if let url = descriptor.fileURLValue { return url }
        if let coerced = descriptor.coerce(toDescriptorType: typeFileURL), let url = coerced.fileURLValue { return url }
        return nil
    }

    /// An `odoc` event for files (tests and the Services provider build events the same way).
    static func openDocumentsEvent(for urls: [URL]) -> NSAppleEventDescriptor {
        eventWithFiles(urls, eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments))
    }

    /// A `misc/mvis` event for files.
    static func revealEvent(for urls: [URL]) -> NSAppleEventDescriptor {
        eventWithFiles(urls, eventClass: miscellaneousClass, eventID: makeObjectsVisible)
    }

    private static func eventWithFiles(_ urls: [URL], eventClass: AEEventClass, eventID: AEEventID) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let list = NSAppleEventDescriptor.list()
        for (index, url) in urls.enumerated() {
            list.insert(NSAppleEventDescriptor(fileURL: url), at: index + 1)
        }
        event.setParam(list, forKeyword: keyDirectObject)
        return event
    }
}
