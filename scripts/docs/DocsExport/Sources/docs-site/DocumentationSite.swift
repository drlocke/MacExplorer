import Foundation

/// The documentation set: README.md, CHANGELOG.md and docs/**/*.md, rendered and checked. The
/// internal specification (docs/plan, docs/research) is not rendered; its links are checked, and
/// links to it point at the repository files.
final class DocumentationSite {
    /// One Markdown document.
    struct Page {
        /// The source file.
        var source: URL
        /// The path relative to the repository root ("docs/USER_GUIDE.md").
        var relativePath: String
        /// The source lines (for line numbers).
        var lines: [String]
        /// The rendered document.
        var rendered: RenderedMarkdown
        /// False for the internal specification: links are checked, no HTML is written.
        var isRendered: Bool
    }

    /// Folders under docs/ that are internal specification, not product documentation: they are
    /// not rendered or copied into the HTML set.
    static let internalDirectories = ["docs/plan", "docs/research"]

    /// True when `relativePath` lies in one of the ``internalDirectories``.
    static func isInternal(_ relativePath: String) -> Bool {
        internalDirectories.contains { relativePath == $0 || relativePath.hasPrefix($0 + "/") }
    }

    /// The number of rendered pages.
    var renderedPageCount: Int { pages.filter(\.isRendered).count }

    /// The navigation links of every page (relative paths of the Markdown files and their labels).
    static let navigation: [(path: String, label: String)] = [
        ("README.md", "Overview"),
        ("docs/USER_GUIDE.md", "User Guide"),
        ("docs/KEYBOARD_SHORTCUTS.md", "Keyboard Shortcuts"),
        ("docs/FEATURES.md", "Features"),
        ("docs/TROUBLESHOOTING.md", "Troubleshooting"),
        ("docs/DEVELOPMENT.md", "Development"),
    ]

    let root: URL
    private(set) var pages: [Page] = []
    private var renderedPaths = Set<String>()
    private var listingCache: [String: [String]] = [:]
    private var anchorCache: [String: Set<String>] = [:]
    private(set) var linkCount = 0

    /// Reads and renders the documentation of the repository at `root`.
    init(root: URL) throws {
        self.root = root
        var files: [URL] = []
        for name in ["README.md", "CHANGELOG.md"] {
            let url = root.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { files.append(url) }
        }
        files += Self.files(under: root.appendingPathComponent("docs")).filter { $0.pathExtension == "md" }
        guard !files.isEmpty else { throw SiteError("no documentation found in \(root.path)") }
        renderedPaths = Set(files.map { Self.relativePath(of: $0, from: root) }.filter { !Self.isInternal($0) })
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let relative = Self.relativePath(of: file, from: root)
            let rendered = MarkdownRenderer.render(text) { [unowned self] destination in
                self.rewrite(destination, from: relative)
            }
            pages.append(Page(source: file, relativePath: relative, lines: text.components(separatedBy: "\n"), rendered: rendered, isRendered: renderedPaths.contains(relative)))
        }
        for page in pages { anchorCache[page.source.path] = page.rendered.anchors }
    }

    // MARK: Link rewriting

    /// The output form of a link: Markdown pages become .html pages, folders with a README their
    /// README page; files copied next to the pages (images, examples) keep their link; everything
    /// else (the specification, other folders, source files) points at the repository file.
    private var outputRoot: URL?

    private func rewrite(_ destination: String, from sourceRelative: String) -> String {
        guard let outputRoot, !Self.isExternal(destination), !destination.hasPrefix("#"), !destination.hasPrefix("/") else { return destination }
        let (path, fragment) = Self.split(destination)
        guard !path.isEmpty else { return destination }
        let sourceDirectory = root.appendingPathComponent(sourceRelative).deletingLastPathComponent()
        let target = sourceDirectory.appendingPathComponent(path.removingPercentEncoding ?? path).standardizedFileURL
        let targetRelative = Self.relativePath(of: target, from: root)
        let suffix = fragment.map { "#" + $0 } ?? ""
        if renderedPaths.contains(targetRelative) {
            return String(path.dropLast(3)) + ".html" + suffix
        }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory)
        if exists, isDirectory.boolValue, renderedPaths.contains(targetRelative + "/README.md") {
            return (path.hasSuffix("/") ? path : path + "/") + "README.html" + suffix
        }
        if exists, !isDirectory.boolValue, Self.isCopied(targetRelative) { return destination } // copied next to the pages
        // Another repository file: point at the file itself.
        let outputDirectory = outputRoot.appendingPathComponent(sourceRelative).deletingLastPathComponent()
        return Self.relativePath(of: target, from: outputDirectory) + suffix
    }

    /// True for the files under docs/ that are copied into the HTML set (images, examples).
    static func isCopied(_ relativePath: String) -> Bool {
        relativePath.hasPrefix("docs/") && !isInternal(relativePath) && !relativePath.hasSuffix(".md")
    }

    // MARK: Validation

    /// Every broken relative link or anchor, and every image without alternative text
    /// (A11Y-G141), as "file:line: message".
    func validateLinks() -> [String] {
        var problems: [String] = []
        linkCount = 0
        for page in pages {
            for line in page.rendered.imagesWithoutAltText {
                problems.append("\(page.relativePath):\(line): image without alternative text (A11Y-G141: describe what the picture shows)")
            }
            for link in page.rendered.links {
                linkCount += 1
                if let message = check(link.destination, in: page) {
                    let line = lineNumber(of: link.destination, in: page, from: link.line)
                    problems.append("\(page.relativePath):\(line): \(message)")
                }
            }
        }
        return problems
    }

    private func check(_ destination: String, in page: Page) -> String? {
        if destination.trimmingCharacters(in: .whitespaces).isEmpty { return "empty link" }
        if Self.isExternal(destination) { return nil }
        if destination.hasPrefix("/") { return "\"\(destination)\" is an absolute path; use a relative link" }
        let (path, fragment) = Self.split(destination)
        let target: URL
        if path.isEmpty {
            target = page.source
        } else {
            guard let decoded = path.removingPercentEncoding else { return "\"\(destination)\" has invalid percent-encoding" }
            target = page.source.deletingLastPathComponent().appendingPathComponent(decoded).standardizedFileURL
        }
        guard target.path == root.path || target.path.hasPrefix(root.path + "/") else {
            return "\"\(destination)\" points outside the repository"
        }
        switch existence(of: target) {
        case .missing:
            return "\"\(destination)\": \(Self.relativePath(of: target, from: root)) does not exist"
        case .differentCase(let actual):
            return "\"\(destination)\": the file is named \(actual) (links are case-sensitive on GitHub)"
        case .exists:
            break
        }
        var isDirectory: ObjCBool = false
        if page.isRendered, target.path != root.path, FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue,
           !renderedPaths.contains(Self.relativePath(of: target, from: root) + "/README.md") {
            return "\"\(destination)\" links to a folder; the HTML pages cannot show folders, so link to a file in it (or give the folder a README.md)"
        }
        guard let fragment, !fragment.isEmpty else { return nil }
        let anchor = fragment.removingPercentEncoding ?? fragment
        let anchors: Set<String>
        switch target.pathExtension.lowercased() {
        case "md":
            anchors = markdownAnchors(target)
        case "html", "htm":
            anchors = htmlAnchors(target)
        default:
            return nil // line anchors of source files (#L10) are not checked
        }
        if anchors.contains(anchor) || anchors.contains(anchor.lowercased()) { return nil }
        let file = path.isEmpty ? "this file" : Self.relativePath(of: target, from: root)
        let suggestion = anchors.filter { $0.hasPrefix(String(anchor.lowercased().prefix(6))) }.sorted().prefix(3)
        return "\"\(destination)\": no heading or anchor #\(anchor) in \(file)" + (suggestion.isEmpty ? "" : " (similar: \(suggestion.map { "#" + $0 }.joined(separator: ", ")))")
    }

    private enum Existence {
        case exists, missing, differentCase(String)
    }

    /// Whether `url` exists with exactly this spelling (GitHub is case-sensitive, APFS is not).
    private func existence(of url: URL) -> Existence {
        let relative = Self.relativePath(of: url, from: root)
        guard !relative.isEmpty, relative != "." else { return .exists }
        var current = root
        var actualComponents: [String] = []
        for component in relative.split(separator: "/").map(String.init) {
            let names = listing(of: current)
            if names.contains(component) {
                actualComponents.append(component)
            } else if let actual = names.first(where: { $0.lowercased() == component.lowercased() }) {
                actualComponents.append(actual)
                return .differentCase((actualComponents).joined(separator: "/"))
            } else {
                return .missing
            }
            current.appendPathComponent(component)
        }
        return .exists
    }

    private func listing(of directory: URL) -> [String] {
        if let cached = listingCache[directory.path] { return cached }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        listingCache[directory.path] = names
        return names
    }

    private func markdownAnchors(_ url: URL) -> Set<String> {
        if let cached = anchorCache[url.path] { return cached }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let anchors = MarkdownRenderer.render(text).anchors
        anchorCache[url.path] = anchors
        return anchors
    }

    private static let htmlID = try! NSRegularExpression(pattern: "\\b(?:id|name)\\s*=\\s*\"([^\"]+)\"")

    private func htmlAnchors(_ url: URL) -> Set<String> {
        if let cached = anchorCache[url.path] { return cached }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let anchors = Set(Self.htmlID.matchGroups(text).map { $0[1] })
        anchorCache[url.path] = anchors
        return anchors
    }

    private func lineNumber(of destination: String, in page: Page, from line: Int) -> Int {
        let start = max(0, line - 1)
        guard start < page.lines.count else { return line }
        for index in start..<page.lines.count where page.lines[index].contains(destination) {
            return index + 1
        }
        return line
    }

    // MARK: Output

    /// Writes the HTML pages, the stylesheet and the files under docs/ into `directory` (which is
    /// replaced).
    func write(to directory: URL) throws {
        outputRoot = directory
        // Render again with the output root known, so that links to repository files resolve.
        for index in pages.indices {
            let page = pages[index]
            let text = page.lines.joined(separator: "\n")
            pages[index].rendered = MarkdownRenderer.render(text) { [unowned self] destination in
                self.rewrite(destination, from: page.relativePath)
            }
        }
        let manager = FileManager.default
        if manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try stylesheet().write(to: directory.appendingPathComponent("style.css"), atomically: true, encoding: .utf8)
        for page in pages where page.isRendered {
            let target = directory.appendingPathComponent(String(page.relativePath.dropLast(3)) + ".html")
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try html(for: page).write(to: target, atomically: true, encoding: .utf8)
        }
        if renderedPaths.contains("README.md") {
            let index = "<!doctype html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><meta http-equiv=\"refresh\" content=\"0; url=README.html\"><title>MacExplorer documentation</title></head><body><p><a href=\"README.html\">MacExplorer documentation</a></p></body></html>\n"
            try index.write(to: directory.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        }
        for file in Self.files(under: root.appendingPathComponent("docs")) where Self.isCopied(Self.relativePath(of: file, from: root)) {
            let target = directory.appendingPathComponent(Self.relativePath(of: file, from: root))
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: file, to: target)
        }
    }

    private func html(for page: Page) -> String {
        let depth = page.relativePath.split(separator: "/").count - 1
        let prefix = String(repeating: "../", count: depth)
        let title = page.rendered.title ?? page.source.deletingPathExtension().lastPathComponent
        let navigation = Self.navigation.filter { renderedPaths.contains($0.path) }.map { item -> String in
            let href = prefix + String(item.path.dropLast(3)) + ".html"
            let current = item.path == page.relativePath ? " aria-current=\"page\"" : ""
            return "<a href=\"\(href)\"\(current)>\(item.label)</a>"
        }.joined(separator: "\n")
        let pageTitle = title == "MacExplorer" ? "MacExplorer" : "\(title) – MacExplorer"
        return """
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta name="color-scheme" content="light dark">
            <title>\(MarkdownRenderer.escapeHTML(pageTitle))</title>
            <link rel="stylesheet" href="\(prefix)style.css">
            </head>
            <body>
            <nav class="site" aria-label="Documentation">
            \(navigation)
            </nav>
            <main>
            \(page.rendered.html)
            </main>
            <footer>Rendered from <code>\(MarkdownRenderer.escapeHTML(page.relativePath))</code> by <code>make docs</code>.</footer>
            </body>
            </html>

            """
    }

    /// App/Help/style.css (the in-app help's look) plus the rules for longer documents.
    private func stylesheet() -> String {
        let help = (try? String(contentsOf: root.appendingPathComponent("App/Help/style.css"), encoding: .utf8)) ?? ":root { color-scheme: light dark; }\n"
        return help + """

            /* Documentation pages (scripts/docs/DocsExport, docs-site) */
            body { max-width: 980px; margin: 24px auto; padding: 0 32px; }
            h3 { font-size: 1.05em; margin-top: 1.5em; }
            h4 { font-size: 1em; margin-top: 1.3em; }
            img { max-width: 100%; height: auto; }
            code { background: color-mix(in srgb, CanvasText 7%, transparent); border-radius: 4px; padding: 0 3px; }
            pre { background: color-mix(in srgb, CanvasText 7%, transparent); border-radius: 6px; padding: 10px 12px; overflow-x: auto; line-height: 1.4; }
            pre code { background: none; padding: 0; }
            table { margin: 1em 0; display: block; overflow-x: auto; }
            th { border-bottom: 1px solid color-mix(in srgb, CanvasText 25%, transparent); }
            td { border-bottom: 1px solid color-mix(in srgb, CanvasText 8%, transparent); }
            blockquote { margin: 1em 0; padding: 0 1em; border-left: 3px solid color-mix(in srgb, CanvasText 20%, transparent); color: color-mix(in srgb, CanvasText 75%, transparent); }
            .alert { margin: 1em 0; padding: 0.2em 1em; border-left: 3px solid LinkText; background: color-mix(in srgb, LinkText 6%, transparent); border-radius: 0 6px 6px 0; }
            .alert-warning, .alert-caution { border-left-color: #c9822b; background: color-mix(in srgb, #c9822b 8%, transparent); }
            .alert-title { font-weight: 600; margin-bottom: 0.2em; }
            details.diagram { margin: 1em 0; }
            details.diagram summary { cursor: pointer; color: color-mix(in srgb, CanvasText 70%, transparent); }
            nav.site { display: flex; flex-wrap: wrap; gap: 4px 18px; font-size: 0.92em; padding-bottom: 10px; margin-bottom: 18px; border-bottom: 1px solid color-mix(in srgb, CanvasText 15%, transparent); }
            nav.site a[aria-current] { font-weight: 600; text-decoration: none; color: CanvasText; }
            footer { margin-top: 3em; padding-top: 10px; font-size: 0.85em; color: color-mix(in srgb, CanvasText 60%, transparent); border-top: 1px solid color-mix(in srgb, CanvasText 15%, transparent); }
            @media print { nav.site, footer { display: none; } body { max-width: none; } }

            """
    }

    // MARK: Helpers

    /// Regular files below `directory` (hidden files and folders excluded), sorted.
    static func files(under directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            result.append(url.standardizedFileURL)
        }
        return result.sorted { $0.path < $1.path }
    }

    /// `url` relative to `base` ("docs/USER_GUIDE.md", "../Makefile").
    static func relativePath(of url: URL, from base: URL) -> String {
        let target = url.standardizedFileURL.pathComponents
        let origin = base.standardizedFileURL.pathComponents
        var common = 0
        while common < min(target.count, origin.count), target[common] == origin[common] { common += 1 }
        let ups = Array(repeating: "..", count: origin.count - common)
        let rest = Array(target[common...])
        let path = (ups + rest).joined(separator: "/")
        return path.isEmpty ? "." : path
    }

    private static let scheme = try! NSRegularExpression(pattern: "^[A-Za-z][A-Za-z0-9+.-]*:")

    /// True for links with a scheme (https:, mailto:, x-apple…:) or protocol-relative links.
    static func isExternal(_ destination: String) -> Bool {
        destination.hasPrefix("//") || scheme.groups(destination) != nil
    }

    /// Path and fragment of a destination (the query is dropped).
    static func split(_ destination: String) -> (path: String, fragment: String?) {
        var path = destination
        var fragment: String?
        if let hash = path.firstIndex(of: "#") {
            fragment = String(path[path.index(after: hash)...])
            path = String(path[..<hash])
        }
        if let question = path.firstIndex(of: "?") { path = String(path[..<question]) }
        return (path, fragment)
    }
}

struct SiteError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}
