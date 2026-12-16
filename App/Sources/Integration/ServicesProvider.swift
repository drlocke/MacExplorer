import AppKit
import ExplorerCore
import Foundation

/// The services MacExplorer offers in other apps' Services menus and Finder's Quick Actions
/// (plan §7; DEV-194, MAC-G081, SRCH-093): "Open in MacExplorer" (folders open, files are
/// revealed), "New MacExplorer Tab Here" (folders), "Reveal in MacExplorer" (items) and "Search
/// in MacExplorer" (text). The first three also accept text that contains paths (one per line,
/// `~` expanded, `file://` URLs).
///
/// The titles are `NSServices` entries of Info.plist, localized through `ServicesMenu.strings`
/// (MAC-G081); `NSApp.servicesProvider` is this object.
final class ServicesProvider: NSObject {
    private let requests: ExternalRequests

    /// A provider over the external request router.
    init(requests: ExternalRequests) {
        self.requests = requests
    }

    /// Makes this object the application's services provider.
    func install(in application: NSApplication = .shared) {
        application.servicesProvider = self
    }

    // MARK: Services (NSMessage names of Info.plist)

    @objc func openInMacExplorer(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(on: pasteboard)
        guard !urls.isEmpty else { return report(error) }
        requests.open(urls)
    }

    @objc func newTabHere(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(on: pasteboard)
        guard !urls.isEmpty else { return report(error) }
        requests.openInNewTabs(urls)
    }

    @objc func revealInMacExplorer(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(on: pasteboard)
        guard !urls.isEmpty else { return report(error) }
        requests.reveal(urls)
    }

    @objc func searchInMacExplorer(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return report(error)
        }
        requests.search(text)
    }

    private func report(_ error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        error.pointee = loc("services.error.noItems") as NSString
    }

    // MARK: Pasteboard

    /// The file URLs on a services pasteboard: file URLs, else paths in the text.
    static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return urls
        }
        guard let text = pasteboard.string(forType: .string) else { return [] }
        return paths(in: text)
    }

    /// The absolute paths of a text: one per line, `~` expanded, `file://` URLs accepted;
    /// surrounding quotes and whitespace are removed; other lines are ignored.
    static func paths(in text: String) -> [URL] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> URL? in
            var value = line.trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, let last = value.last, (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                value = String(value.dropFirst().dropLast())
            }
            if value.lowercased().hasPrefix("file://"), let url = URL(string: value), url.isFileURL { return url }
            let expanded = (value as NSString).expandingTildeInPath
            guard expanded.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: expanded)
        }
    }
}
