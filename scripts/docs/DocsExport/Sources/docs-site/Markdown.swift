import Foundation

/// A link or image reference found in a Markdown document (outside code).
struct MarkdownLink {
    /// The destination as written.
    var destination: String
    /// The 1-based source line.
    var line: Int
}

/// A rendered Markdown document.
struct RenderedMarkdown {
    /// The HTML body.
    var html: String
    /// The text of the first level-1 heading.
    var title: String?
    /// Every anchor the document defines: heading IDs (GitHub style) and `id`/`name` attributes.
    var anchors: Set<String>
    /// Every link and image destination.
    var links: [MarkdownLink]
    /// The 1-based source lines of images without alternative text: Markdown `![](…)` with an
    /// empty label and HTML `<img>` without a non-empty `alt` attribute (A11Y-G141).
    var imagesWithoutAltText: [Int] = []
}

/// A small GitHub-flavoured Markdown renderer: ATX headings with GitHub anchors, paragraphs,
/// nested ordered and unordered lists (task items), block quotes (GitHub alerts), fenced and
/// indented code, tables, thematic breaks, raw HTML blocks and inline HTML, code spans,
/// emphasis, strikethrough, inline and reference links, images and autolinks.
///
/// Destinations of links, images and HTML `href`/`src`/`srcset` attributes go through `rewrite`
/// and are recorded (with their line) for link validation.
struct MarkdownRenderer {
    /// One source line.
    struct Line {
        var text: String
        var number: Int
    }

    private let sourceLines: [String]
    private let rewrite: (String) -> String
    private var references: [String: (url: String, title: String?)] = [:]
    private var slugCounts: [String: Int] = [:]
    private var anchors = Set<String>()
    private var links: [MarkdownLink] = []
    private var imagesWithoutAltText: [Int] = []
    private var title: String?

    /// Renders `text`; `rewrite` maps link destinations to their output form.
    static func render(_ text: String, rewrite: @escaping (String) -> String = { $0 }) -> RenderedMarkdown {
        var renderer = MarkdownRenderer(text: text, rewrite: rewrite)
        let lines = renderer.sourceLines.enumerated().map { Line(text: $0.element, number: $0.offset + 1) }
        let body = renderer.collectReferences(lines)
        let html = renderer.blocks(body, tight: false)
        return RenderedMarkdown(html: html, title: renderer.title, anchors: renderer.anchors, links: renderer.links,
                                imagesWithoutAltText: renderer.imagesWithoutAltText)
    }

    private init(text: String, rewrite: @escaping (String) -> String) {
        sourceLines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\t", with: "    ").components(separatedBy: "\n")
        self.rewrite = rewrite
    }

    // MARK: Reference definitions

    private static let referenceDefinition = try! NSRegularExpression(pattern: "^ {0,3}\\[([^\\]]+)\\]:\\s*<?([^\\s>]+)>?(?:\\s+[\"'(](.*)[\"')])?\\s*$")

    /// Removes reference definitions (outside fenced code) and records them.
    private mutating func collectReferences(_ lines: [Line]) -> [Line] {
        var result: [Line] = []
        var fence: String?
        for line in lines {
            if let open = fence {
                if Self.isFenceClose(line.text, open) { fence = nil }
                result.append(line)
                continue
            }
            if let open = Self.fenceOpen(line.text) {
                fence = open.marker
                result.append(line)
                continue
            }
            if let match = Self.referenceDefinition.groups(line.text) {
                let key = Self.normalizeLabel(match[1])
                if references[key] == nil { references[key] = (match[2], match[3].isEmpty ? nil : match[3]) }
                links.append(MarkdownLink(destination: match[2], line: line.number))
                continue
            }
            result.append(line)
        }
        return result
    }

    private static func normalizeLabel(_ label: String) -> String {
        label.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Blocks

    private static let heading = try! NSRegularExpression(pattern: "^ {0,3}(#{1,6})(?:[ ]+(.*?))?(?:[ ]+#+)?[ ]*$")
    private static let thematicBreak = try! NSRegularExpression(pattern: "^ {0,3}([-*_])(?:[ ]*\\1){2,}[ ]*$")
    private static let listMarker = try! NSRegularExpression(pattern: "^( {0,3})([-*+]|\\d{1,9}[.)])( +|$)(.*)$")
    private static let tableDelimiter = try! NSRegularExpression(pattern: "^ {0,3}\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")
    private static let htmlBlockTag = try! NSRegularExpression(pattern: "^ {0,3}</?(address|article|aside|blockquote|body|caption|center|col|colgroup|dd|details|dialog|div|dl|dt|figcaption|figure|footer|h[1-6]|header|hr|html|li|main|nav|ol|p|pre|section|summary|table|tbody|td|tfoot|th|thead|tr|ul)(?:\\s|/?>|$)", options: [.caseInsensitive])
    private static let htmlTagsOnly = try! NSRegularExpression(pattern: "^ {0,3}(?:<[A-Za-z/][^<>]*>\\s*)+$")

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    private static func fenceOpen(_ text: String) -> (marker: String, info: String)? {
        let trimmed = text.drop { $0 == " " }
        guard text.count - trimmed.count <= 3, let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let marker = String(trimmed.prefix { $0 == first })
        guard marker.count >= 3 else { return nil }
        let info = trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        if first == "`", info.contains("`") { return nil }
        return (marker, info)
    }

    private static func isFenceClose(_ text: String, _ marker: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let first = marker.first, trimmed.count >= marker.count else { return false }
        return trimmed.allSatisfy { $0 == first }
    }

    private static func indentation(_ text: String) -> Int {
        text.prefix { $0 == " " }.count
    }

    /// True when `text` starts a block that interrupts a paragraph.
    private static func interruptsParagraph(_ text: String) -> Bool {
        if fenceOpen(text) != nil || heading.groups(text) != nil || thematicBreak.groups(text) != nil { return true }
        let trimmed = text.drop { $0 == " " }
        if trimmed.hasPrefix(">") || trimmed.hasPrefix("<!--") || htmlBlockTag.groups(text) != nil { return true }
        if let marker = listMarker.groups(text), !marker[4].isEmpty {
            // Only bullets and lists starting at 1 interrupt a paragraph.
            let symbol = marker[2]
            return symbol.count == 1 || symbol.hasPrefix("1") && symbol.count == 2
        }
        return false
    }

    /// Renders a sequence of lines as blocks. In a tight list item paragraphs have no `<p>`.
    private mutating func blocks(_ lines: [Line], tight: Bool) -> String {
        var out: [String] = []
        var index = 0
        while index < lines.count {
            let text = lines[index].text
            if Self.isBlank(text) {
                index += 1
                continue
            }
            // Fenced code
            if let fence = Self.fenceOpen(text) {
                let indent = Self.indentation(text)
                var code: [String] = []
                index += 1
                while index < lines.count, !Self.isFenceClose(lines[index].text, fence.marker) {
                    var line = lines[index].text
                    var removed = 0
                    while removed < indent, line.hasPrefix(" ") {
                        line.removeFirst()
                        removed += 1
                    }
                    code.append(line)
                    index += 1
                }
                index += 1
                let info = fence.info.split(separator: " ").first.map(String.init)
                let language = info.map { " class=\"language-\(Self.escapeAttribute($0))\"" } ?? ""
                let block = "<pre><code\(language)>" + Self.escapeHTML(code.joined(separator: "\n")) + (code.isEmpty ? "" : "\n") + "</code></pre>"
                if info?.lowercased() == "mermaid" {
                    // Offline pages have no Mermaid renderer: keep the source out of the way.
                    out.append("<details class=\"diagram\"><summary>Diagram source (Mermaid; shown as a diagram on GitHub)</summary>\n\(block)\n</details>")
                } else {
                    out.append(block)
                }
                continue
            }
            // Heading
            if let match = Self.heading.groups(text) {
                let level = match[1].count
                let content = inline(match[2], line: lines[index].number)
                let plain = Self.plainText(content)
                let id = uniqueSlug(Self.slug(plain))
                if level == 1, title == nil { title = plain }
                out.append("<h\(level) id=\"\(Self.escapeAttribute(id))\">\(content)</h\(level)>")
                index += 1
                continue
            }
            // Thematic break
            if Self.thematicBreak.groups(text) != nil {
                out.append("<hr>")
                index += 1
                continue
            }
            // HTML block
            let trimmed = text.drop { $0 == " " }
            if trimmed.hasPrefix("<!--") || Self.htmlBlockTag.groups(text) != nil || Self.htmlTagsOnly.groups(text) != nil {
                var raw: [Line] = []
                if trimmed.hasPrefix("<!--") {
                    while index < lines.count {
                        raw.append(lines[index])
                        index += 1
                        if raw.last?.text.contains("-->") == true { break }
                    }
                } else {
                    while index < lines.count, !Self.isBlank(lines[index].text) {
                        raw.append(lines[index])
                        index += 1
                    }
                }
                out.append(raw.map { html($0.text, line: $0.number) }.joined(separator: "\n"))
                continue
            }
            // Block quote
            if trimmed.hasPrefix(">") {
                var quoted: [Line] = []
                while index < lines.count {
                    let line = lines[index].text.drop { $0 == " " }
                    if line.hasPrefix(">") {
                        var content = String(line.dropFirst())
                        if content.hasPrefix(" ") { content.removeFirst() }
                        quoted.append(Line(text: content, number: lines[index].number))
                    } else if !Self.isBlank(lines[index].text), let last = quoted.last, !Self.isBlank(last.text), !Self.interruptsParagraph(lines[index].text) {
                        quoted.append(lines[index]) // lazy continuation
                    } else {
                        break
                    }
                    index += 1
                }
                out.append(blockQuote(quoted))
                continue
            }
            // Table
            if text.contains("|"), index + 1 < lines.count, Self.tableDelimiter.groups(lines[index + 1].text) != nil,
               lines[index + 1].text.contains("-") {
                var rows: [Line] = [lines[index]]
                let delimiter = lines[index + 1].text
                index += 2
                while index < lines.count, !Self.isBlank(lines[index].text), lines[index].text.contains("|") {
                    rows.append(lines[index])
                    index += 1
                }
                out.append(table(header: rows[0], delimiter: delimiter, rows: Array(rows.dropFirst())))
                continue
            }
            // List
            if Self.listMarker.groups(text) != nil {
                let (html, next) = list(lines, from: index)
                out.append(html)
                index = next
                continue
            }
            // Indented code
            if Self.indentation(text) >= 4 {
                var code: [String] = []
                while index < lines.count, Self.indentation(lines[index].text) >= 4 || Self.isBlank(lines[index].text) {
                    code.append(String(lines[index].text.dropFirst(min(4, Self.indentation(lines[index].text)))))
                    index += 1
                }
                while let last = code.last, Self.isBlank(last) { code.removeLast() }
                out.append("<pre><code>" + Self.escapeHTML(code.joined(separator: "\n")) + "\n</code></pre>")
                continue
            }
            // Paragraph
            var paragraph: [Line] = [lines[index]]
            index += 1
            while index < lines.count, !Self.isBlank(lines[index].text), !Self.interruptsParagraph(lines[index].text) {
                if lines[index].text.contains("|"), index + 1 < lines.count, Self.tableDelimiter.groups(lines[index + 1].text) != nil { break }
                paragraph.append(lines[index])
                index += 1
            }
            let joined = paragraph.map { String($0.text.drop { $0 == " " }) }.joined(separator: "\n")
            let content = inline(joined.trimmingCharacters(in: .whitespaces), line: paragraph[0].number)
            out.append(tight ? content : "<p>\(content)</p>")
        }
        return out.joined(separator: "\n")
    }

    private mutating func blockQuote(_ lines: [Line]) -> String {
        // GitHub alerts: "> [!NOTE]" … "> [!CAUTION]".
        if let first = lines.first?.text.trimmingCharacters(in: .whitespaces),
           let kind = ["NOTE", "TIP", "IMPORTANT", "WARNING", "CAUTION"].first(where: { first.uppercased() == "[!\($0)]" }) {
            let body = blocks(Array(lines.dropFirst()), tight: false)
            let label = kind.prefix(1) + kind.dropFirst().lowercased()
            return "<div class=\"alert alert-\(kind.lowercased())\"><p class=\"alert-title\">\(label)</p>\n\(body)\n</div>"
        }
        return "<blockquote>\n" + blocks(lines, tight: false) + "\n</blockquote>"
    }

    private mutating func list(_ lines: [Line], from start: Int) -> (String, Int) {
        guard let first = Self.listMarker.groups(lines[start].text) else { return ("", start + 1) }
        let ordered = first[2].last == "." || first[2].last == ")"
        let bulletCharacter = ordered ? first[2].last! : first[2].first!
        var items: [[Line]] = []
        var loose = false
        var index = start
        var contentIndent = 0
        var previousBlank = false
        while index < lines.count {
            let text = lines[index].text
            if let marker = Self.listMarker.groups(text), Self.indentation(text) < max(contentIndent, 1) || items.isEmpty {
                let isOrdered = marker[2].last == "." || marker[2].last == ")"
                let character = isOrdered ? marker[2].last! : marker[2].first!
                guard isOrdered == ordered, character == bulletCharacter else { break }
                if previousBlank, !items.isEmpty { loose = true }
                let spaces = marker[3].count
                contentIndent = marker[1].count + marker[2].count + (spaces > 4 || spaces == 0 ? 1 : spaces)
                items.append([Line(text: marker[4], number: lines[index].number)])
                previousBlank = false
                index += 1
                continue
            }
            if Self.isBlank(text) {
                // The list continues only when an indented line or the next item follows.
                var next = index + 1
                while next < lines.count, Self.isBlank(lines[next].text) { next += 1 }
                guard next < lines.count else { index = next; break }
                let nextText = lines[next].text
                let continues = Self.indentation(nextText) >= contentIndent
                    || (Self.listMarker.groups(nextText) != nil && Self.indentation(nextText) < contentIndent && sameListType(nextText, ordered: ordered, character: bulletCharacter))
                guard continues else { index = next; break }
                items[items.count - 1].append(Line(text: "", number: lines[index].number))
                previousBlank = true
                index += 1
                continue
            }
            if Self.indentation(text) >= contentIndent {
                if previousBlank, let item = items.last, item.contains(where: { !Self.isBlank($0.text) }) {
                    // A blank line between two blocks of one item makes the list loose (unless the
                    // block is a nested list).
                    if Self.listMarker.groups(String(text.dropFirst(contentIndent))) == nil { loose = true }
                }
                items[items.count - 1].append(Line(text: String(text.dropFirst(contentIndent)), number: lines[index].number))
                previousBlank = false
                index += 1
                continue
            }
            // Lazy paragraph continuation.
            if !previousBlank, !Self.interruptsParagraph(text), let last = items.last?.last, !Self.isBlank(last.text) {
                items[items.count - 1].append(Line(text: text.trimmingCharacters(in: .whitespaces), number: lines[index].number))
                index += 1
                continue
            }
            break
        }
        let tag = ordered ? "ol" : "ul"
        let startNumber = ordered ? Int(first[2].dropLast()) ?? 1 : 1
        var html = ordered && startNumber != 1 ? "<\(tag) start=\"\(startNumber)\">" : "<\(tag)>"
        for var item in items {
            while let last = item.last, Self.isBlank(last.text) { item.removeLast() }
            var checkbox = ""
            if let firstLine = item.first?.text {
                for (prefix, checked) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where firstLine.hasPrefix(prefix) {
                    checkbox = "<input type=\"checkbox\" disabled\(checked ? " checked" : "")> "
                    item[0].text = String(firstLine.dropFirst(prefix.count))
                }
            }
            html += "\n<li>" + checkbox + blocks(item, tight: !loose) + "</li>"
        }
        html += "\n</\(tag)>"
        return (html, index)
    }

    private func sameListType(_ text: String, ordered: Bool, character: Character) -> Bool {
        guard let marker = Self.listMarker.groups(text) else { return false }
        let isOrdered = marker[2].last == "." || marker[2].last == ")"
        guard isOrdered == ordered else { return false }
        return (isOrdered ? marker[2].last : marker[2].first) == character
    }

    private mutating func table(header: Line, delimiter: String, rows: [Line]) -> String {
        let alignments = Self.splitRow(delimiter).map { cell -> String in
            let value = cell.trimmingCharacters(in: .whitespaces)
            switch (value.hasPrefix(":"), value.hasSuffix(":")) {
            case (true, true): return " style=\"text-align:center\""
            case (false, true): return " style=\"text-align:right\""
            default: return ""
            }
        }
        var html = "<table>\n<thead>\n<tr>"
        for (column, cell) in Self.splitRow(header.text).enumerated() {
            html += "<th\(column < alignments.count ? alignments[column] : "")>\(inline(cell, line: header.number))</th>"
        }
        html += "</tr>\n</thead>\n<tbody>"
        let columns = Self.splitRow(header.text).count
        for row in rows {
            var cells = Self.splitRow(row.text)
            if cells.count < columns { cells += Array(repeating: "", count: columns - cells.count) }
            html += "\n<tr>"
            for (column, cell) in cells.prefix(columns).enumerated() {
                html += "<td\(column < alignments.count ? alignments[column] : "")>\(inline(cell, line: row.number))</td>"
            }
            html += "</tr>"
        }
        return html + "\n</tbody>\n</table>"
    }

    /// The cells of a table row: split at `|` outside code spans; `\|` is a literal pipe.
    private static func splitRow(_ text: String) -> [String] {
        var line = text.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("|") { line.removeFirst() }
        if line.hasSuffix("|"), !line.hasSuffix("\\|") { line.removeLast() }
        var cells: [String] = []
        var current = ""
        var inCode = false
        var previous: Character = " "
        for character in line {
            if character == "`" { inCode.toggle() }
            if character == "|", previous == "\\" {
                current.removeLast()
                current.append("|")
            } else if character == "|", !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
            previous = character
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    // MARK: Raw HTML

    private static let urlAttribute = try! NSRegularExpression(pattern: "\\b(href|src|srcset)\\s*=\\s*(\"([^\"]*)\"|'([^']*)')", options: [.caseInsensitive])
    private static let idAttribute = try! NSRegularExpression(pattern: "\\b(?:id|name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: [.caseInsensitive])
    private static let imageTag = try! NSRegularExpression(pattern: "<img\\b[^>]*>", options: [.caseInsensitive])
    private static let altAttribute = try! NSRegularExpression(pattern: "\\balt\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: [.caseInsensitive])

    /// Raw HTML with its URL attributes recorded and rewritten and its IDs recorded.
    private mutating func html(_ text: String, line: Int) -> String {
        for tag in Self.imageTag.matchGroups(text) {
            let alt = Self.altAttribute.groups(tag[0]).map { $0[1].isEmpty ? $0[2] : $0[1] } ?? ""
            if alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { imagesWithoutAltText.append(line) }
        }
        for match in Self.idAttribute.matchGroups(text) {
            let value = match[1].isEmpty ? match[2] : match[1]
            if !value.isEmpty { anchors.insert(value) }
        }
        var result = text
        for match in Self.urlAttribute.matchRanges(text).reversed() {
            let attribute = match.groups[1].lowercased()
            let value = match.groups[3].isEmpty ? match.groups[4] : match.groups[3]
            let rewritten: String
            if attribute == "srcset" {
                rewritten = value.split(separator: ",").map { candidate -> String in
                    let parts = candidate.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init)
                    guard let url = parts.first else { return String(candidate) }
                    links.append(MarkdownLink(destination: url, line: line))
                    return ([rewrite(url)] + parts.dropFirst()).joined(separator: " ")
                }.joined(separator: ", ")
            } else {
                links.append(MarkdownLink(destination: value, line: line))
                rewritten = rewrite(value)
            }
            result.replaceSubrange(match.range, with: "\(match.groups[1])=\"\(Self.escapeAttribute(rewritten))\"")
        }
        return result
    }

    // MARK: Inline

    private static let inlineTag = try! NSRegularExpression(pattern: "^(?:<!--[\\s\\S]*?-->|</?[A-Za-z][A-Za-z0-9-]*(?:\\s+[A-Za-z_:][A-Za-z0-9_.:-]*(?:\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s\"'=<>`]+))?)*\\s*/?>)")
    private static let kbdSpan = try! NSRegularExpression(pattern: "^<kbd>[^<]*</kbd>", options: [.caseInsensitive])
    private static let autolink = try! NSRegularExpression(pattern: "^<([A-Za-z][A-Za-z0-9+.-]{1,31}:[^\\s<>]*|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,})>")
    private static let bareURL = try! NSRegularExpression(pattern: "(?<![\\w/\"'=>])https?://[^\\s<\u{E000}\u{E001}]*[^\\s<.,:;\"'!?)\\]\u{E000}\u{E001}]")
    private static let strong = try! NSRegularExpression(pattern: "\\*\\*(?!\\s)(.+?)(?<!\\s)\\*\\*|(?<![\\p{L}\\p{N}_])__(?!\\s)(.+?)(?<!\\s)__(?![\\p{L}\\p{N}_])", options: [.dotMatchesLineSeparators])
    private static let emphasis = try! NSRegularExpression(pattern: "(?<!\\*)\\*(?![\\s*])(.+?)(?<![\\s*])\\*(?!\\*)|(?<![\\p{L}\\p{N}_])_(?![\\s_])(.+?)(?<![\\s_])_(?![\\p{L}\\p{N}_])", options: [.dotMatchesLineSeparators])
    private static let strikethrough = try! NSRegularExpression(pattern: "~~(?!\\s)(.+?)(?<!\\s)~~", options: [.dotMatchesLineSeparators])
    private static let hardBreak = try! NSRegularExpression(pattern: " {2,}\\n")
    private static let placeholder = try! NSRegularExpression(pattern: "\u{E000}(\\d+)\u{E001}")

    /// Renders inline Markdown.
    private mutating func inline(_ text: String, line: Int) -> String {
        var tokens: [String] = []
        func stash(_ html: String) -> String {
            tokens.append(html)
            return "\u{E000}\(tokens.count - 1)\u{E001}"
        }
        let characters = Array(text)
        var output = ""
        var index = 0
        while index < characters.count {
            let character = characters[index]
            switch character {
            case "\\" where index + 1 < characters.count:
                let next = characters[index + 1]
                if next == "\n" {
                    output += stash("<br>") + "\n"
                    index += 2
                    continue
                }
                if next.isASCII, next.isPunctuation || next.isSymbol {
                    output += stash(Self.escapeHTML(String(next)))
                    index += 2
                    continue
                }
            case "`":
                let run = characters[index...].prefix { $0 == "`" }.count
                var search = index + run
                var found: Int?
                while search < characters.count {
                    if characters[search] == "`" {
                        let closing = characters[search...].prefix { $0 == "`" }.count
                        if closing == run { found = search; break }
                        search += closing
                    } else {
                        search += 1
                    }
                }
                if let end = found {
                    var code = String(characters[(index + run)..<end]).replacingOccurrences(of: "\n", with: " ")
                    if code.hasPrefix(" "), code.hasSuffix(" "), code.count > 2, !code.allSatisfy({ $0 == " " }) {
                        code = String(code.dropFirst().dropLast())
                    }
                    output += stash("<code>" + Self.escapeHTML(code) + "</code>")
                    index = end + run
                    continue
                }
                output += String(repeating: "`", count: run)
                index += run
                continue
            case "<":
                let rest = String(characters[index..<min(characters.count, index + 2_000)])
                if let match = Self.kbdSpan.groups(rest) {
                    output += stash(match[0])
                    index += match[0].count
                    continue
                }
                if let match = Self.autolink.groups(rest) {
                    let target = match[1].contains("@") && !match[1].contains(":") ? "mailto:" + match[1] : match[1]
                    links.append(MarkdownLink(destination: target, line: line))
                    output += stash("<a href=\"\(Self.escapeAttribute(target))\">\(Self.escapeHTML(match[1]))</a>")
                    index += match[0].count
                    continue
                }
                if let match = Self.inlineTag.groups(rest) {
                    output += stash(html(match[0], line: line))
                    index += match[0].count
                    continue
                }
            case "!" where index + 1 < characters.count && characters[index + 1] == "[":
                if let (label, destination, linkTitle, length) = parseLink(characters, from: index + 1) {
                    let altText = Self.plainText(inlineCopy(label, line: line))
                    if altText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { imagesWithoutAltText.append(line) }
                    let alt = Self.escapeAttribute(altText)
                    links.append(MarkdownLink(destination: destination, line: line))
                    let titleAttribute = linkTitle.map { " title=\"\(Self.escapeAttribute($0))\"" } ?? ""
                    output += stash("<img src=\"\(Self.escapeAttribute(rewrite(destination)))\" alt=\"\(alt)\"\(titleAttribute)>")
                    index += 1 + length
                    continue
                }
            case "[":
                if let (label, destination, linkTitle, length) = parseLink(characters, from: index) {
                    links.append(MarkdownLink(destination: destination, line: line))
                    let titleAttribute = linkTitle.map { " title=\"\(Self.escapeAttribute($0))\"" } ?? ""
                    let content = inline(label, line: line)
                    output += stash("<a href=\"\(Self.escapeAttribute(rewrite(destination)))\"\(titleAttribute)>\(content)</a>")
                    index += length
                    continue
                }
            default:
                break
            }
            output.append(character)
            index += 1
        }
        // Bare URLs, before emphasis can take their underscores.
        for match in Self.bareURL.matchRanges(output).reversed() {
            let url = match.groups[0]
            links.append(MarkdownLink(destination: url, line: line))
            output.replaceSubrange(match.range, with: stash("<a href=\"\(Self.escapeAttribute(url))\">\(Self.escapeHTML(url))</a>"))
        }
        var result = Self.escapeText(output)
        result = Self.strong.replace(in: result, with: "<strong>$1$2</strong>")
        result = Self.emphasis.replace(in: result, with: "<em>$1$2</em>")
        result = Self.strikethrough.replace(in: result, with: "<del>$1</del>")
        result = Self.hardBreak.replace(in: result, with: "<br>\n")
        // Restore the stashed HTML (stashes never contain placeholders of this call).
        for match in Self.placeholder.matchRanges(result).reversed() {
            if let number = Int(match.groups[1]), number < tokens.count {
                result.replaceSubrange(match.range, with: tokens[number])
            }
        }
        return result
    }

    /// Renders inline Markdown without recording links (image alt text).
    private mutating func inlineCopy(_ text: String, line: Int) -> String {
        let saved = links
        let result = inline(text, line: line)
        links = saved
        return result
    }

    /// Parses `[label](destination "title")`, `[label][reference]`, `[label][]` or `[label]`
    /// (a defined reference) at `start` (the `[`); returns the parts and the length consumed.
    private func parseLink(_ characters: [Character], from start: Int) -> (String, String, String?, Int)? {
        guard characters[start] == "[" else { return nil }
        // The label, with balanced brackets and code spans skipped.
        var depth = 0
        var index = start
        var labelEnd: Int?
        while index < characters.count {
            let character = characters[index]
            if character == "\\" { index += 2; continue }
            if character == "`" {
                let run = characters[index...].prefix { $0 == "`" }.count
                var search = index + run
                while search < characters.count {
                    if characters[search] == "`" {
                        let closing = characters[search...].prefix { $0 == "`" }.count
                        if closing == run { break }
                        search += closing
                    } else {
                        search += 1
                    }
                }
                index = search + run
                continue
            }
            if character == "[" { depth += 1 }
            if character == "]" {
                depth -= 1
                if depth == 0 { labelEnd = index; break }
            }
            index += 1
        }
        guard let end = labelEnd else { return nil }
        let label = String(characters[(start + 1)..<end])
        var position = end + 1
        if position < characters.count, characters[position] == "(" {
            position += 1
            while position < characters.count, characters[position] == " " || characters[position] == "\n" { position += 1 }
            var destination = ""
            if position < characters.count, characters[position] == "<" {
                position += 1
                while position < characters.count, characters[position] != ">" {
                    destination.append(characters[position])
                    position += 1
                }
                position += 1
            } else {
                var parentheses = 0
                while position < characters.count {
                    let character = characters[position]
                    if character == " " || character == "\n" { break }
                    if character == "(" { parentheses += 1 }
                    if character == ")" {
                        if parentheses == 0 { break }
                        parentheses -= 1
                    }
                    if character == "\\", position + 1 < characters.count {
                        destination.append(characters[position + 1])
                        position += 2
                        continue
                    }
                    destination.append(character)
                    position += 1
                }
            }
            while position < characters.count, characters[position] == " " || characters[position] == "\n" { position += 1 }
            var linkTitle: String?
            if position < characters.count, let close: Character = ["\"": "\"", "'": "'", "(": ")"][characters[position]] {
                position += 1
                var value = ""
                while position < characters.count, characters[position] != close {
                    value.append(characters[position])
                    position += 1
                }
                position += 1
                linkTitle = value
                while position < characters.count, characters[position] == " " || characters[position] == "\n" { position += 1 }
            }
            guard position < characters.count, characters[position] == ")" else { return nil }
            return (label, destination, linkTitle, position + 1 - start)
        }
        // Reference links.
        if position + 1 < characters.count, characters[position] == "[" {
            if let close = characters[(position + 1)...].firstIndex(of: "]") {
                let reference = String(characters[(position + 1)..<close])
                let key = Self.normalizeLabel(reference.isEmpty ? label : reference)
                if let definition = references[key] {
                    return (label, definition.url, definition.title, close + 1 - start)
                }
            }
            return nil
        }
        if let definition = references[Self.normalizeLabel(label)] {
            return (label, definition.url, definition.title, end + 1 - start)
        }
        return nil
    }

    // MARK: Anchors and escaping

    /// The GitHub anchor of a heading text: lowercase; letters, digits, marks, `-` and `_`
    /// kept; spaces become `-`; everything else is removed.
    static func slug(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if scalar == " " {
                result += "-"
            } else if scalar == "-" || scalar == "_" || CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private mutating func uniqueSlug(_ base: String) -> String {
        let count = slugCounts[base, default: 0]
        slugCounts[base] = count + 1
        let id = count == 0 ? base : "\(base)-\(count)"
        anchors.insert(id)
        return id
    }

    private static let tag = try! NSRegularExpression(pattern: "<[^>]+>")

    /// The text content of rendered HTML.
    static func plainText(_ html: String) -> String {
        tag.replace(in: html, with: "")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespaces)
    }

    static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    static func escapeAttribute(_ text: String) -> String {
        escapeHTML(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let entity = try! NSRegularExpression(pattern: "&(?!#?[A-Za-z0-9]+;)")

    /// Escapes text outside stashed HTML; existing entities stay.
    private static func escapeText(_ text: String) -> String {
        entity.replace(in: text, with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

// MARK: - Regular expressions

struct RegexMatch {
    var range: Range<String.Index>
    var groups: [String]
}

extension NSRegularExpression {
    /// The groups of the first match anchored anywhere (`[0]` = whole match, missing = "").
    func groups(_ text: String) -> [String]? {
        guard let match = firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Self.strings(match, in: text)
    }

    /// The groups of every match.
    func matchGroups(_ text: String) -> [[String]] {
        matches(in: text, range: NSRange(text.startIndex..., in: text)).map { Self.strings($0, in: text) }
    }

    /// Every match with its range.
    func matchRanges(_ text: String) -> [RegexMatch] {
        matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            return RegexMatch(range: range, groups: Self.strings(match, in: text))
        }
    }

    /// `text` with every match replaced by the template.
    func replace(in text: String, with template: String) -> String {
        stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func strings(_ match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
