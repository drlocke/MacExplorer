import Foundation

/// An own Markdown renderer (CommonMark core plus the GitHub extensions tables, task lists,
/// strikethrough and autolinks) that produces HTML for the sandboxed web view (PANE-091).
/// `AttributedString(markdown:)` cannot render tables, and D-31 excludes third-party parsers.
public enum MarkdownRenderer {
    /// Renders a complete HTML document with GitHub-like styles for light and dark appearance.
    public static func document(_ markdown: String, title: String) -> String {
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <title>\(escape(title))</title><style>\(stylesheet)</style></head>
        <body><article class="markdown-body">
        \(html(markdown))
        </article></body></html>
        """
    }

    /// Renders the body HTML of a Markdown text.
    public static func html(_ markdown: String) -> String {
        var parser = BlockParser(text: markdown)
        return parser.render()
    }

    /// Escapes text for HTML.
    public static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            default: result.append(character)
            }
        }
        return result
    }

    static let stylesheet = """
    :root { color-scheme: light dark; }
    body { font: 13px -apple-system, "SF Pro Text", "Helvetica Neue", sans-serif; line-height: 1.5; margin: 0; padding: 16px 20px;
           color: #1f2328; background: #ffffff; word-wrap: break-word; }
    @media (prefers-color-scheme: dark) { body { color: #e6edf3; background: #1e1e1e; } a { color: #4493f8; }
      code, pre { background: #2d2d2d !important; } table tr:nth-child(2n) { background: #262626; } th, td { border-color: #3d444d !important; }
      blockquote { color: #9198a1 !important; border-color: #3d444d !important; } hr { background: #3d444d !important; } }
    h1, h2 { border-bottom: 1px solid rgba(128,128,128,.3); padding-bottom: .3em; }
    h1 { font-size: 2em; } h2 { font-size: 1.5em; } h3 { font-size: 1.25em; }
    h1, h2, h3, h4, h5, h6 { margin: 24px 0 16px; font-weight: 600; line-height: 1.25; }
    p, blockquote, ul, ol, table, pre { margin: 0 0 16px; }
    a { color: #0969da; text-decoration: none; }
    code { font: 12px "SF Mono", Menlo, monospace; background: #f6f8fa; padding: .2em .4em; border-radius: 6px; }
    pre { background: #f6f8fa; padding: 12px; border-radius: 6px; overflow: auto; }
    pre code { padding: 0; background: transparent; }
    blockquote { color: #59636e; border-left: .25em solid #d1d9e0; padding: 0 1em; margin-left: 0; }
    table { border-collapse: collapse; display: block; overflow: auto; }
    th, td { border: 1px solid #d1d9e0; padding: 6px 13px; }
    th { font-weight: 600; }
    table tr:nth-child(2n) { background: #f6f8fa; }
    hr { height: .25em; padding: 0; margin: 24px 0; background: #d1d9e0; border: 0; }
    img { max-width: 100%; }
    ul.contains-task-list { list-style: none; padding-left: 1.2em; }
    .task-list-item input { margin: 0 .3em 0 -1.2em; vertical-align: middle; }
    """

    // MARK: - Blocks

    private struct BlockParser {
        var lines: [String]
        var references: [String: (url: String, title: String?)] = [:]

        init(text: String) {
            lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                .replacingOccurrences(of: "\t", with: "    ").components(separatedBy: "\n")
        }

        mutating func render() -> String {
            // Reference definitions are collected first: [label]: url "title"
            var kept: [String] = []
            var inFence = false
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inFence.toggle() }
                if !inFence, let definition = Self.referenceDefinition(trimmed) {
                    references[definition.label.lowercased()] = (definition.url, definition.title)
                    continue
                }
                kept.append(line)
            }
            let inline = InlineRenderer(references: references)
            return Self.blocks(kept[...], inline: inline)
        }

        static func referenceDefinition(_ line: String) -> (label: String, url: String, title: String?)? {
            guard line.hasPrefix("["), let close = line.range(of: "]:") else { return nil }
            let label = String(line[line.index(after: line.startIndex)..<close.lowerBound])
            guard !label.isEmpty, !label.hasPrefix("^") else { return nil }
            let rest = line[close.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty else { return nil }
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            var url = parts[0]
            if url.hasPrefix("<"), url.hasSuffix(">") { url = String(url.dropFirst().dropLast()) }
            var title: String?
            if parts.count > 1 {
                let candidate = parts[1].trimmingCharacters(in: .whitespaces)
                if candidate.count >= 2, let first = candidate.first, ["\"", "'", "("].contains(first) { title = String(candidate.dropFirst().dropLast()) }
            }
            return (label, url, title)
        }

        static func indentation(_ line: String) -> Int { line.prefix { $0 == " " }.count }

        static func isBlank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).isEmpty }

        static func isThematicBreak(_ line: String) -> Bool {
            let compact = line.replacingOccurrences(of: " ", with: "")
            guard compact.count >= 3, indentation(line) < 4, let first = compact.first, "-*_".contains(first) else { return false }
            return compact.allSatisfy { $0 == first }
        }

        static func heading(_ line: String) -> (Int, String)? {
            guard indentation(line) < 4 else { return nil }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let hashes = trimmed.prefix { $0 == "#" }.count
            guard (1...6).contains(hashes) else { return nil }
            let rest = trimmed.dropFirst(hashes)
            guard rest.isEmpty || rest.first == " " else { return nil }
            var text = rest.trimmingCharacters(in: .whitespaces)
            while text.hasSuffix("#") { text.removeLast() }
            return (hashes, text.trimmingCharacters(in: .whitespaces))
        }

        static func listMarker(_ line: String) -> (ordered: Bool, start: Int, contentOffset: Int)? {
            let indent = indentation(line)
            let body = line.dropFirst(indent)
            if let first = body.first, "-*+".contains(first), body.dropFirst().first == " " || body.count == 1 {
                if isThematicBreak(line) { return nil }
                return (false, 1, indent + 2)
            }
            let digits = body.prefix { $0.isNumber }
            guard !digits.isEmpty, digits.count <= 9 else { return nil }
            let afterDigits = body.dropFirst(digits.count)
            guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")", afterDigits.dropFirst().first == " " || afterDigits.count == 1 else { return nil }
            return (true, Int(digits) ?? 1, indent + digits.count + 2)
        }

        static func tableCells(_ line: String) -> [String] {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") { trimmed.removeFirst() }
            if trimmed.hasSuffix("|"), !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
            var cells: [String] = []
            var current = ""
            var escaped = false
            var inCode = false
            for character in trimmed {
                if escaped {
                    current.append(character == "|" ? "|" : "\\\(character)")
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "`" {
                    inCode.toggle()
                    current.append(character)
                } else if character == "|", !inCode {
                    cells.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                } else {
                    current.append(character)
                }
            }
            cells.append(current.trimmingCharacters(in: .whitespaces))
            return cells
        }

        static func tableAlignments(_ line: String) -> [String?]? {
            let cells = tableCells(line)
            guard !cells.isEmpty else { return nil }
            var result: [String?] = []
            for cell in cells {
                let compact = cell.replacingOccurrences(of: " ", with: "")
                guard !compact.isEmpty, compact.allSatisfy({ $0 == "-" || $0 == ":" }), compact.contains("-") else { return nil }
                let left = compact.hasPrefix(":"), right = compact.hasSuffix(":")
                result.append(left && right ? "center" : right ? "right" : left ? "left" : nil)
            }
            return result
        }

        static func blocks(_ lines: ArraySlice<String>, inline: InlineRenderer) -> String {
            var output = ""
            var index = lines.startIndex
            var paragraph: [String] = []

            func flushParagraph() {
                guard !paragraph.isEmpty else { return }
                let text = paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
                output += "<p>\(inline.render(text))</p>\n"
                paragraph.removeAll()
            }

            while index < lines.endIndex {
                let line = lines[index]
                if isBlank(line) {
                    flushParagraph()
                    index += 1
                    continue
                }
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                // Setext headings.
                if !paragraph.isEmpty, indentation(line) < 4, !trimmed.isEmpty, trimmed.allSatisfy({ $0 == "=" }) || (trimmed.allSatisfy({ $0 == "-" }) && trimmed.count >= 2) {
                    let level = trimmed.first == "=" ? 1 : 2
                    let text = paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                    paragraph.removeAll()
                    output += "<h\(level)>\(inline.render(text))</h\(level)>\n"
                    index += 1
                    continue
                }
                if isThematicBreak(line) {
                    flushParagraph()
                    output += "<hr>\n"
                    index += 1
                    continue
                }
                if let (level, text) = heading(line) {
                    flushParagraph()
                    let anchor = text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }.replacingOccurrences(of: " ", with: "-")
                    output += "<h\(level) id=\"\(escape(anchor))\">\(inline.render(text))</h\(level)>\n"
                    index += 1
                    continue
                }
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~"), indentation(line) < 4 {
                    flushParagraph()
                    let fence = String(trimmed.prefix { $0 == trimmed.first })
                    let info = trimmed.dropFirst(fence.count).trimmingCharacters(in: .whitespaces)
                    let language = info.split(separator: " ").first.map(String.init) ?? ""
                    var code: [String] = []
                    index += 1
                    while index < lines.endIndex, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        code.append(lines[index])
                        index += 1
                    }
                    index += 1
                    let classAttribute = language.isEmpty ? "" : " class=\"language-\(escape(language))\""
                    output += "<pre><code\(classAttribute)>\(escape(code.joined(separator: "\n")))</code></pre>\n"
                    continue
                }
                if indentation(line) >= 4, paragraph.isEmpty {
                    var code: [String] = []
                    while index < lines.endIndex, indentation(lines[index]) >= 4 || isBlank(lines[index]) {
                        code.append(String(lines[index].dropFirst(min(4, indentation(lines[index])))))
                        index += 1
                    }
                    while code.last.map(isBlank) == true { code.removeLast() }
                    output += "<pre><code>\(escape(code.joined(separator: "\n")))</code></pre>\n"
                    continue
                }
                if trimmed.hasPrefix(">") {
                    flushParagraph()
                    var quoted: [String] = []
                    while index < lines.endIndex {
                        let current = lines[index].trimmingCharacters(in: .whitespaces)
                        if current.hasPrefix(">") {
                            var body = current.dropFirst()
                            if body.first == " " { body = body.dropFirst() }
                            quoted.append(String(body))
                        } else if !isBlank(lines[index]), !quoted.isEmpty, !(quoted.last.map(isBlank) ?? true) {
                            quoted.append(lines[index]) // lazy continuation
                        } else {
                            break
                        }
                        index += 1
                    }
                    output += "<blockquote>\n\(blocks(quoted[...], inline: inline))</blockquote>\n"
                    continue
                }
                if let marker = listMarker(line), paragraph.isEmpty || !marker.ordered || marker.start == 1 {
                    flushParagraph()
                    output += list(lines, index: &index, inline: inline)
                    continue
                }
                if trimmed.contains("|"), index + 1 < lines.endIndex, let alignments = tableAlignments(lines[index + 1]),
                   tableCells(line).count == alignments.count {
                    flushParagraph()
                    let header = tableCells(line)
                    index += 2
                    var body: [[String]] = []
                    while index < lines.endIndex, !isBlank(lines[index]), lines[index].contains("|") {
                        body.append(tableCells(lines[index]))
                        index += 1
                    }
                    output += "<table>\n<thead><tr>"
                    for (column, cell) in header.enumerated() {
                        output += "<th\(alignments[column].map { " style=\"text-align:\($0)\"" } ?? "")>\(inline.render(cell))</th>"
                    }
                    output += "</tr></thead>\n<tbody>\n"
                    for row in body {
                        output += "<tr>"
                        for column in 0..<header.count {
                            let cell = column < row.count ? row[column] : ""
                            output += "<td\(alignments[column].map { " style=\"text-align:\($0)\"" } ?? "")>\(inline.render(cell))</td>"
                        }
                        output += "</tr>\n"
                    }
                    output += "</tbody></table>\n"
                    continue
                }
                if paragraph.isEmpty, trimmed.hasPrefix("<"), htmlBlockTag(trimmed) != nil {
                    // Raw HTML blocks pass through (scripts are disabled in the web view).
                    var block: [String] = []
                    while index < lines.endIndex, !isBlank(lines[index]) {
                        block.append(lines[index])
                        index += 1
                    }
                    output += block.joined(separator: "\n") + "\n"
                    continue
                }
                paragraph.append(line)
                index += 1
            }
            flushParagraph()
            return output
        }

        static let blockTags: Set<String> = ["div", "details", "summary", "table", "p", "pre", "section", "article", "aside", "figure",
                                             "picture", "img", "center", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "dl", "blockquote",
                                             "hr", "br", "!--", "video", "audio", "kbd", "sup", "sub", "a"]

        static func htmlBlockTag(_ line: String) -> String? {
            var name = line.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "!" || $0 == "-" }
            if name.hasPrefix("/") { name = name.dropFirst() }
            let tag = name.lowercased()
            return blockTags.contains(tag) || line.hasPrefix("</") && blockTags.contains(String(line.dropFirst(2).prefix { $0.isLetter }).lowercased()) ? tag : nil
        }

        static func list(_ lines: ArraySlice<String>, index: inout Int, inline: InlineRenderer) -> String {
            guard let first = listMarker(lines[index]) else { return "" }
            let baseIndent = indentation(lines[index])
            var items: [[String]] = []
            var loose = false
            var sawBlank = false
            while index < lines.endIndex {
                let line = lines[index]
                if isBlank(line) {
                    sawBlank = true
                    items[items.count - 1].append("")
                    index += 1
                    continue
                }
                let indent = indentation(line)
                if let marker = listMarker(line), indent <= baseIndent + 1, marker.ordered == first.ordered {
                    if sawBlank, !items.isEmpty { loose = true }
                    sawBlank = false
                    items.append([String(line.dropFirst(min(line.count, marker.contentOffset)))])
                    index += 1
                    continue
                }
                if items.isEmpty { break }
                if indent > baseIndent || (!sawBlank && listMarker(line) == nil) {
                    if sawBlank, indent <= baseIndent { break }
                    let strip = min(indent, first.contentOffset)
                    items[items.count - 1].append(String(line.dropFirst(strip)))
                    sawBlank = false
                    index += 1
                    continue
                }
                break
            }
            let isTaskList = items.contains { $0.first.flatMap(taskState) != nil }
            let tag = first.ordered ? "ol" : "ul"
            let startAttribute = first.ordered && first.start != 1 ? " start=\"\(first.start)\"" : ""
            let classAttribute = isTaskList ? " class=\"contains-task-list\"" : ""
            var output = "<\(tag)\(startAttribute)\(classAttribute)>\n"
            for var item in items {
                while item.last.map(isBlank) == true { item.removeLast() }
                var prefix = ""
                if let state = item.first.flatMap(taskState) {
                    prefix = "<input type=\"checkbox\" disabled\(state ? " checked" : "")> "
                    item[0] = String(item[0].trimmingCharacters(in: .whitespaces).dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                let body = blocks(item[...], inline: inline)
                let rendered: String
                if !loose, body.hasPrefix("<p>"), let end = body.range(of: "</p>\n") {
                    rendered = String(body[body.index(body.startIndex, offsetBy: 3)..<end.lowerBound]) + "\n" + body[end.upperBound...]
                } else {
                    rendered = body
                }
                output += "<li\(prefix.isEmpty ? "" : " class=\"task-list-item\"")>\(prefix)\(rendered.trimmingCharacters(in: .newlines))</li>\n"
            }
            output += "</\(tag)>\n"
            return output
        }

        static func taskState(_ line: String) -> Bool? {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[ ] ") || trimmed == "[ ]" { return false }
            if trimmed.lowercased().hasPrefix("[x] ") || trimmed.lowercased() == "[x]" { return true }
            return nil
        }
    }

    // MARK: - Inlines

    struct InlineRenderer {
        let references: [String: (url: String, title: String?)]

        func render(_ text: String) -> String {
            let characters = Array(text)
            var output = ""
            var index = 0
            while index < characters.count {
                let character = characters[index]
                switch character {
                case "\\" where index + 1 < characters.count && "\\`*_{}[]()#+-.!|~<>\"'".contains(characters[index + 1]):
                    output += MarkdownRenderer.escape(String(characters[index + 1]))
                    index += 2
                case "\\" where index + 1 < characters.count && characters[index + 1] == "\n":
                    output += "<br>\n"
                    index += 2
                case "`":
                    let run = characters[index...].prefix { $0 == "`" }.count
                    if let close = findRun(characters, from: index + run, run: run) {
                        var code = String(characters[(index + run)..<close]).replacingOccurrences(of: "\n", with: " ")
                        if code.hasPrefix(" "), code.hasSuffix(" "), code.count > 2 { code = String(code.dropFirst().dropLast()) }
                        output += "<code>\(MarkdownRenderer.escape(code))</code>"
                        index = close + run
                    } else {
                        output += String(repeating: "`", count: run)
                        index += run
                    }
                case "!" where index + 1 < characters.count && characters[index + 1] == "[":
                    if let (html, next) = link(characters, at: index + 1, isImage: true) {
                        output += html
                        index = next
                    } else {
                        output += "!"
                        index += 1
                    }
                case "[":
                    if let (html, next) = link(characters, at: index, isImage: false) {
                        output += html
                        index = next
                    } else {
                        output += "["
                        index += 1
                    }
                case "<":
                    if let close = characters[index...].firstIndex(of: ">") {
                        let inner = String(characters[(index + 1)..<close])
                        if inner.hasPrefix("http://") || inner.hasPrefix("https://") || inner.hasPrefix("mailto:"), !inner.contains(" ") {
                            output += "<a href=\"\(MarkdownRenderer.escape(inner))\">\(MarkdownRenderer.escape(inner))</a>"
                            index = close + 1
                            continue
                        }
                        if let first = inner.first, first.isLetter || first == "/" || first == "!" {
                            output += "<" + inner + ">" // inline HTML passes through
                            index = close + 1
                            continue
                        }
                    }
                    output += "&lt;"
                    index += 1
                case "*", "_", "~":
                    let run = characters[index...].prefix { $0 == character }.count
                    if character == "~", run != 2 {
                        output += String(repeating: "~", count: run)
                        index += run
                        continue
                    }
                    let length = min(run, character == "~" ? 2 : 3)
                    let before = index > 0 ? characters[index - 1] : " "
                    if character == "_", before.isLetter || before.isNumber {
                        output += String(repeating: "_", count: run)
                        index += run
                        continue
                    }
                    if let close = findDelimiter(characters, from: index + length, character: character, length: length) {
                        let inner = render(String(characters[(index + length)..<close]))
                        switch (character, length) {
                        case ("~", _): output += "<del>\(inner)</del>"
                        case (_, 1): output += "<em>\(inner)</em>"
                        case (_, 2): output += "<strong>\(inner)</strong>"
                        default: output += "<strong><em>\(inner)</em></strong>"
                        }
                        index = close + length
                    } else {
                        output += String(repeating: String(character), count: run)
                        index += run
                    }
                case "\n":
                    output += output.hasSuffix("  ") ? "<br>\n" : "\n"
                    index += 1
                case "&":
                    let entity = characters[index...].prefix(10)
                    if let semicolon = entity.firstIndex(of: ";"), characters[(index + 1)..<semicolon].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "#" }), semicolon > index + 1 {
                        output += String(characters[index...semicolon])
                        index = semicolon + 1
                    } else {
                        output += "&amp;"
                        index += 1
                    }
                case "h" where startsWithURL(characters, at: index) && (index == 0 || !characters[index - 1].isLetter):
                    var end = index
                    while end < characters.count, !characters[end].isWhitespace, characters[end] != "<" { end += 1 }
                    while end > index, ".,;:!?)".contains(characters[end - 1]) { end -= 1 }
                    let url = String(characters[index..<end])
                    output += "<a href=\"\(MarkdownRenderer.escape(url))\">\(MarkdownRenderer.escape(url))</a>"
                    index = end
                default:
                    output += MarkdownRenderer.escape(String(character))
                    index += 1
                }
            }
            return output
        }

        func startsWithURL(_ characters: [Character], at index: Int) -> Bool {
            let rest = String(characters[index..<min(characters.count, index + 8)])
            return rest.hasPrefix("https://") || rest.hasPrefix("http://")
        }

        func findRun(_ characters: [Character], from start: Int, run: Int) -> Int? {
            var index = start
            while index < characters.count {
                if characters[index] == "`" {
                    let length = characters[index...].prefix { $0 == "`" }.count
                    if length == run { return index }
                    index += length
                } else {
                    index += 1
                }
            }
            return nil
        }

        func findDelimiter(_ characters: [Character], from start: Int, character: Character, length: Int) -> Int? {
            guard start < characters.count, !characters[start].isWhitespace else { return nil }
            var index = start
            while index + length <= characters.count {
                if characters[index] == "`", let close = findRun(characters, from: index + 1, run: 1) {
                    index = close + 1
                    continue
                }
                if characters[index] == character {
                    let run = characters[index...].prefix { $0 == character }.count
                    if run >= length, index > start, !characters[index - 1].isWhitespace {
                        let after = index + length < characters.count ? characters[index + length] : " "
                        if character != "_" || !(after.isLetter || after.isNumber) { return index }
                    }
                    index += run
                    continue
                }
                index += 1
            }
            return nil
        }

        /// `[text](url "title")`, `[text][ref]`, `[ref]` and images.
        func link(_ characters: [Character], at open: Int, isImage: Bool) -> (String, Int)? {
            var depth = 0
            var close: Int?
            var index = open
            while index < characters.count {
                if characters[index] == "\\" { index += 2; continue }
                if characters[index] == "[" { depth += 1 }
                if characters[index] == "]" {
                    depth -= 1
                    if depth == 0 { close = index; break }
                }
                index += 1
            }
            guard let close else { return nil }
            let label = String(characters[(open + 1)..<close])
            var url: String?
            var title: String?
            var next = close + 1
            if next < characters.count, characters[next] == "(" {
                var end = next + 1
                var parens = 1
                while end < characters.count {
                    if characters[end] == "(" { parens += 1 }
                    if characters[end] == ")" { parens -= 1; if parens == 0 { break } }
                    end += 1
                }
                guard end < characters.count else { return nil }
                let inside = String(characters[(next + 1)..<end]).trimmingCharacters(in: .whitespaces)
                var parts = inside.split(separator: " ", maxSplits: 1).map(String.init)
                if parts.isEmpty { parts = [""] }
                var target = parts[0]
                if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
                url = target
                if parts.count > 1 {
                    let raw = parts[1].trimmingCharacters(in: .whitespaces)
                    if raw.count >= 2 { title = String(raw.dropFirst().dropLast()) }
                }
                next = end + 1
            } else if next < characters.count, characters[next] == "[", let refClose = characters[next...].firstIndex(of: "]") {
                let reference = String(characters[(next + 1)..<refClose])
                let key = (reference.isEmpty ? label : reference).lowercased()
                guard let definition = references[key] else { return nil }
                url = definition.url
                title = definition.title
                next = refClose + 1
            } else if let definition = references[label.lowercased()] {
                url = definition.url
                title = definition.title
            } else {
                return nil
            }
            guard let url else { return nil }
            let titleAttribute = title.map { " title=\"\(MarkdownRenderer.escape($0))\"" } ?? ""
            if isImage {
                return ("<img src=\"\(MarkdownRenderer.escape(url))\" alt=\"\(MarkdownRenderer.escape(label))\"\(titleAttribute)>", next)
            }
            return ("<a href=\"\(MarkdownRenderer.escape(url))\"\(titleAttribute)>\(render(label))</a>", next)
        }
    }
}
