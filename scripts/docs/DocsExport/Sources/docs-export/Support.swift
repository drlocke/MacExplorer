import ExplorerCore
import Foundation

/// A failure with a message for the console.
struct ToolError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

/// Console output on standard error.
enum Console {
    static func error(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }

    static func warn(_ text: String) {
        error("! \(text)\n")
    }
}

/// The generated part of a document: everything below the marker line.
enum GeneratedSection {
    /// The marker line that separates the hand-written introduction from the generated part.
    static let marker = "<!-- BEGIN GENERATED CONTENT: `make docs` (scripts/render-docs.sh) replaces everything below this line. Edit the text above it. -->"

    /// Replaces the generated part of `file` with `body` (or, with `checkOnly`, fails when the
    /// file differs from what would be written).
    static func update(file: String, body: String, checkOnly: Bool) throws {
        let url = URL(fileURLWithPath: file)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw ToolError("\(file) is missing; it needs a hand-written introduction followed by the line\n  \(marker)")
        }
        guard let range = text.range(of: marker) else {
            throw ToolError("\(file) has no generated-content marker; add this line below the introduction:\n  \(marker)")
        }
        let updated = String(text[..<range.upperBound]) + "\n\n" + body.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        guard updated != text else { return }
        if checkOnly { throw ToolError("\(file) is out of date: run make docs") }
        try updated.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Documents that are generated completely: the area pages of docs/features/.
enum GeneratedPages {
    /// Writes `pages` (file name → content) into `directory` and removes generated pages that no
    /// longer exist (files whose first line starts with `marker`); with `checkOnly`, writes nothing
    /// and fails when a page is missing, different or stale.
    static func update(directory: String, pages: [(name: String, text: String)], marker: String, checkOnly: Bool) throws {
        let folder = URL(fileURLWithPath: directory)
        let manager = FileManager.default
        var problems: [String] = []
        if !checkOnly { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
        for page in pages {
            let url = folder.appendingPathComponent(page.name)
            let current = try? String(contentsOf: url, encoding: .utf8)
            guard current != page.text else { continue }
            if checkOnly {
                problems.append("\(directory)/\(page.name) is \(current == nil ? "missing" : "out of date")")
            } else {
                try page.text.write(to: url, atomically: true, encoding: .utf8)
            }
        }
        let names = Set(pages.map(\.name))
        let existing = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in existing.sorted() where name.hasSuffix(".md") && !names.contains(name) {
            let url = folder.appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.hasPrefix(marker) else { continue }
            if checkOnly {
                problems.append("\(directory)/\(name) is no longer generated")
            } else {
                try manager.removeItem(at: url)
            }
        }
        if !problems.isEmpty { throw ToolError(problems.joined(separator: "\n✗ ") + "\n  run make docs") }
    }
}

/// Markdown building blocks.
enum MD {
    /// Escapes `<` and `>` for HTML outside code spans, and `|` everywhere (table cells).
    static func cell(_ text: String) -> String {
        let characters = Array(text.replacingOccurrences(of: "\n", with: " "))
        var result = ""
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "`" {
                // A code span: the same number of backticks closes it.
                let run = characters[index...].prefix { $0 == "`" }.count
                var search = index + run
                var end: Int?
                while search < characters.count {
                    if characters[search] == "`" {
                        let closing = characters[search...].prefix { $0 == "`" }.count
                        if closing == run { end = search; break }
                        search += closing
                    } else {
                        search += 1
                    }
                }
                if let end {
                    result += String(characters[index..<(end + run)]).replacingOccurrences(of: "|", with: "\\|")
                    index = end + run
                    continue
                }
                result += String(repeating: "`", count: run)
                index += run
                continue
            }
            switch character {
            case "|": result += "\\|"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            default: result.append(character)
            }
            index += 1
        }
        return result
    }

    /// A key chord as `<kbd>`.
    static func kbd(_ chord: String) -> String {
        "<kbd>" + chord.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") + "</kbd>"
    }

    /// A table from a header row and rows of already escaped cells.
    static func table(_ header: [String], _ rows: [[String]]) -> String {
        var lines = ["| " + header.joined(separator: " | ") + " |", "|" + header.map { _ in "---|" }.joined()]
        for row in rows { lines.append("| " + row.joined(separator: " | ") + " |") }
        return lines.joined(separator: "\n")
    }

    /// The GitHub heading anchor of `text` (lowercase, punctuation removed, spaces → `-`).
    static func anchor(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if scalar == " " {
                result += "-"
            } else if scalar == "-" || scalar == "_" || CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

/// Command titles and menu paths in the documentation's form.
enum Commands {
    /// The separator of menu paths ("Edit ▸ Copy").
    static let separator = " ▸ "

    /// The English title of `id` (with `selection`), with a plain ellipsis.
    static func title(_ id: CommandID, _ selection: CommandDescriptor.TitleSelection? = nil) -> String {
        guard let descriptor = CommandCatalog.descriptor(for: id) else { return id.rawValue }
        let title = selection.map { descriptor.title(for: $0) } ?? descriptor.title
        return title.replacingOccurrences(of: "\u{00A0}…", with: "…")
    }

    /// One menu-bar command in menu order.
    struct MenuEntry {
        /// The menu.
        var menu: MenuLayout.MenuID
        /// The canonical command.
        var command: CommandID
        /// The path inside the menu ("Sort By ▸ Name").
        var pathInMenu: [String]
        /// "View ▸ Sort By ▸ Name".
        var fullPath: String
    }

    /// Every command of the visible menus in menu order, each at its first appearance (the same
    /// rule as the help's menu paths); Option alternates follow their base item.
    static let menuEntries: [MenuEntry] = {
        var result: [MenuEntry] = []
        var seen = Set<CommandID>()
        func add(_ command: CommandID, _ menu: MenuLayout.Menu, _ path: [String]) {
            let canonical = CommandCatalog.canonicalID(for: command)
            guard seen.insert(canonical).inserted else { return }
            result.append(MenuEntry(menu: menu.id, command: canonical, pathInMenu: path, fullPath: ([menu.title] + path).joined(separator: separator)))
        }
        func walk(_ elements: [MenuLayout.Element], _ menu: MenuLayout.Menu, _ prefix: [String]) {
            for element in elements {
                guard case .item(let item) = element else { continue }
                let path = prefix + [title(item.command, item.title)]
                add(item.command, menu, path)
                if let alternate = item.alternate { add(alternate.command, menu, prefix + [title(alternate.command)]) }
                walk(item.children, menu, path)
            }
        }
        for menu in MenuLayout.menuBar where !menu.isHiddenByDefault {
            walk(menu.elements, menu, [])
        }
        return result
    }()

    /// Command → "View ▸ Sort By ▸ Name".
    static let menuPaths: [CommandID: String] = Dictionary(menuEntries.map { ($0.command, $0.fullPath) }, uniquingKeysWith: { first, _ in first })

    /// The descriptors that MacExplorer 1.0 provides.
    static var provided: [CommandDescriptor] {
        CommandCatalog.descriptors.filter(\.isProvided)
    }

    /// True when the command is provided in this version.
    static func isProvided(_ id: CommandID) -> Bool {
        CommandCatalog.descriptor(for: id)?.isProvided ?? false
    }
}
