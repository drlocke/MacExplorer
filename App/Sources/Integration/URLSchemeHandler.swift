import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The `macexplorer://` URL scheme (plan §7, DEV-195, DEV-129, SRCH-092):
///
/// - `macexplorer://open?path=<enc>[&newWindow=1|&tab=1]` opens a folder (external routing,
///   TAB-034; `newWindow=1` a new window, `tab=1` a new tab of the frontmost window); a file
///   opens with its default app (`mxopen <file>`).
/// - `macexplorer://reveal?path=<enc>` opens the parent folder with the item selected.
/// - `macexplorer://search?q=<AQS>&scope=<…>&recursive=<0|1>` (and `tag=`, and Windows
///   `search-ms:` URIs) opens a search; without `scope` the default scope of the frontmost tab.
///
/// Addresses are resolved by Core's `AddressResolver` against the frontmost tab (the same
/// grammar as the address bar, NAV-050). A path that does not exist shows "The folder “X” can't
/// be found." (alert, or the status message while no dialog presenter exists).
final class URLSchemeHandler {
    private let requests: ExternalRequests
    /// Called with every handled URL and its outcome (tests await it).
    var onHandled: ((URL?, Outcome) -> Void)?

    /// What a URL did.
    enum Outcome: Hashable {
        /// A folder or search was routed.
        case opened
        /// An item was revealed.
        case revealed
        /// A file was opened with its default app.
        case openedFile
        /// The path does not exist or the URL is malformed.
        case notFound(String)
        /// Not a MacExplorer URL.
        case ignored
    }

    /// A handler over the external request router.
    init(requests: ExternalRequests) {
        self.requests = requests
    }

    /// Handles a URL string (`GURL` event, `application(_:open:)` with URLs, tests).
    @discardableResult
    func handle(_ text: String) -> Task<Void, Never>? {
        let url = URL(string: text)
        guard Self.isHandled(text) else {
            onHandled?(url, .ignored)
            return nil
        }
        let requests = requests
        return requests.enqueue { [weak self] app in
            let outcome = await Self.perform(text, app: app) { location, selecting in
                await requests.openWindow(in: app, at: location, selecting: selecting, origin: .external)
            }
            if case .notFound(let input) = outcome { Self.reportNotFound(input, app: app) }
            self?.onHandled?(url, outcome)
        }
    }

    /// Whether the text is a URL of this handler.
    static func isHandled(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasPrefix("macexplorer:") || lower.hasPrefix("search-ms:")
    }

    /// Resolves and performs a URL; `openWindow` opens the new window of `newWindow=1` (the
    /// handler shows the spare window when one is ready, VIEWS-G221).
    static func perform(_ text: String, app: AppModel,
                        openWindow: ((Location, [ItemID]) async -> WindowModel)? = nil) async -> Outcome {
        let frontTab = (app.openRouter.frontmostWindowOnActiveSpace() ?? app.windows.first)?.activeTab
        let resolver = AddressResolver(probe: app.services.addressProbe)
        let resolution = await resolver.resolve(text, context: app.addressContext(for: frontTab))
        let parameters = URLComponents(string: text)?.queryItems ?? []
        let wantsNewWindow = parameters.contains { $0.name == "newWindow" && $0.value != "0" }
        let wantsTab = parameters.contains { $0.name == "tab" && $0.value != "0" }
        let host = URLComponents(string: text)?.host?.lowercased()
        switch resolution {
        case .navigate(let location, let selecting, _):
            if !selecting.isEmpty, host == "reveal" {
                let urls = selecting.compactMap(\.url)
                _ = await app.openRouter.route(.reveal(urls))
                return .revealed
            }
            if wantsNewWindow {
                let window: WindowModel
                if let openWindow {
                    window = await openWindow(location, selecting)
                } else {
                    window = await app.openWindow(at: location, selecting: selecting, origin: .external)
                }
                app.onWindowActivationRequested?(window)
            } else if wantsTab, let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.windows.first {
                window.openTab(at: location, activate: true, selecting: selecting, origin: .external)
                app.onWindowActivationRequested?(window)
            } else {
                _ = await app.openRouter.route(.locations([location]))
            }
            return .opened
        case .openFile(let url):
            await app.openIntents.openFiles([url], window: nil)
            return .openedFile
        case .notFound(let notFound):
            return .notFound(displayName(of: text) ?? notFound.input)
        default:
            return .notFound(displayName(of: text) ?? text)
        }
    }

    /// The folder name shown in the not-found message: the last component of the `path` value.
    static func displayName(of text: String) -> String? {
        guard let path = URLComponents(string: text)?.queryItems?.first(where: { $0.name == "path" })?.value, !path.isEmpty else { return nil }
        return (path as NSString).lastPathComponent
    }

    /// "The folder “X” can't be found." (DEV-195).
    static func reportNotFound(_ name: String, app: AppModel) {
        let message = loc("url.folderNotFound \(name)")
        Log.app.notice("macexplorer URL for a missing folder")
        if let dialogs = app.dialogs {
            Task { _ = await dialogs.showAlert(AlertRequest(message: message, buttons: [.ok], style: .warning), anchor: .window(app.keyWindowID)) }
        } else {
            app.feedback.report(message, category: .feedback, kind: .error, windowID: app.keyWindowID, beep: true)
        }
    }
}

private extension ItemID {
    /// The URL of an item identity made from a URL.
    var url: URL? {
        rawValue.hasPrefix("/") ? URL(fileURLWithPath: rawValue) : nil
    }
}
