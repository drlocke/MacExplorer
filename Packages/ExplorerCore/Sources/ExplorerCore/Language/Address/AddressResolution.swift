import Foundation

/// What committing an address-bar input does (NAV-051). ExplorerCommands executes it.
public enum AddressResolution: Hashable, Sendable {
    /// Navigate the tab (with a push), optionally selecting items or focusing a Home section.
    case navigate(Location, selecting: [ItemID] = [], section: KnownFolderTable.HomeSection? = nil)
    /// `.`: re-navigate to the current folder like Refresh, without a history entry.
    case reload
    /// Open a file (or a package, or an archive with Archive Utility) with its default app.
    case openFile(URL)
    /// Launch an app, with command-line arguments.
    case launchApp(URL, arguments: [String])
    /// Open the terminal app at a folder (`cmd`, `terminal`, `zsh` … without arguments).
    case openTerminal(folder: URL)
    /// Run a command line in the terminal app at a folder.
    case runInTerminal(command: String, folder: URL)
    /// Hand a URL to its default handler (browser, mail, Screen Sharing, FTP …).
    case openURL(URL)
    /// Mount a share, then navigate to the mount point plus the inner path.
    case mount(URL, innerPath: String)
    /// Open System Settings (Control Panel, Printers, `x-apple.systempreferences:`).
    case openSystemSettings(URL)
    /// Open AirDrop.
    case openAirDrop
    /// Open a new MacExplorer window (`explorer [path]`).
    case newWindow(Location)
    /// The can't-find error (NAV-052).
    case notFound(NotFound)

    /// Details of a failed resolution.
    public struct NotFound: Hashable, Sendable {
        /// Why the input cannot be used, when known.
        public enum Reason: Hashable, Sendable {
            /// A Windows folder or program without Mac equivalent (`shell:Cookies`, `regedit`).
            case noWindowsEquivalent
            /// `\\?\` and `\\.\` device paths.
            case windowsDevicePath
            /// A remote-access address without a handler app (`vnc://…`, DEVICES-G5).
            case noHandler
        }

        /// A close match offered as "Go to “%@”".
        public struct Suggestion: Hashable, Sendable {
            /// The display name shown in the button.
            public var displayName: String
            /// What the button does.
            public var target: Location
            /// The URL of the suggested item.
            public var url: URL

            /// A suggestion.
            public init(displayName: String, target: Location, url: URL) {
                self.displayName = displayName
                self.target = target
                self.url = url
            }
        }

        /// The input as the user typed it (shown in "MacExplorer can't find “%@”.").
        public var input: String
        /// Why the input cannot be used, when known.
        public var reason: Reason?
        /// A close match to offer ("Did you mean …?"), when one exists.
        public var suggestion: Suggestion?

        /// A can't-find result.
        public init(input: String, reason: Reason? = nil, suggestion: Suggestion? = nil) {
            self.input = input
            self.reason = reason
            self.suggestion = suggestion
        }

        /// The informative hint for the reason, if any.
        public var localizedHint: String? {
            switch reason {
            case .noWindowsEquivalent: loc("address.error.noWindowsEquivalent")
            case .windowsDevicePath: loc("address.error.devicePath")
            case .noHandler: loc("address.remote.noHandler \(input)")
            case nil: nil
            }
        }
    }

    /// The first AutoSuggest row previews what ↩ does (NAV-051): "Open Folder", "Open with %@",
    /// "Run in Terminal", "Open in %@". `handlerName` is the app that opens files and URLs.
    public func actionTitle(handlerName: String? = nil) -> String? {
        switch self {
        case .navigate, .reload, .mount, .newWindow:
            return loc("address.action.openFolder")
        case .openFile, .launchApp:
            guard let handlerName else { return loc("address.action.open") }
            return loc("address.action.openWith \(handlerName)")
        case .openTerminal:
            return loc("address.action.runInTerminal")
        case .runInTerminal(let command, _):
            let name = command.split(separator: " ").first.map(String.init) ?? command
            return loc("address.action.runCommandInTerminal \(name)")
        case .openURL, .openSystemSettings, .openAirDrop:
            guard let handlerName else { return loc("address.action.open") }
            return loc("address.action.openIn \(handlerName)")
        case .notFound:
            return nil
        }
    }
}
