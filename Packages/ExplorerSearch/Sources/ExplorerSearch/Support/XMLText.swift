import Foundation

/// Small `XMLParser` helpers for the OOXML/ODF metadata and text readers.
enum XMLText {
    /// The text content of every element, concatenated in document order. With `elements`, only
    /// the text inside elements with one of those qualified or local names is collected
    /// (`w:t`, `a:t`, `t`); paragraphs (`w:p`, `a:p`, `text:p`, `text:h`, table cells) end with a
    /// line break so words of adjacent paragraphs never merge.
    static func text(of data: Data, elements: Set<String>? = nil) -> String {
        let delegate = TextCollector(elements: elements)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.text
    }

    /// The text of the direct children of the root element keyed by qualified name
    /// (`docProps/core.xml`, `docProps/app.xml`, ODF `meta.xml` below `office:meta`). Repeated
    /// elements (`meta:keyword`) keep every value in order.
    static func simpleFields(of data: Data, below container: String? = nil) -> [String: [String]] {
        let delegate = FieldCollector(container: container)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.fields
    }

    /// The elements with their attributes and text (`docProps/custom.xml` properties, ODF
    /// document statistics).
    static func elements(of data: Data, named names: Set<String>) -> [(name: String, attributes: [String: String], text: String)] {
        let delegate = ElementCollector(names: names)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.elements
    }

    static func localName(_ qualifiedName: String) -> String {
        guard let colon = qualifiedName.lastIndex(of: ":") else { return qualifiedName }
        return String(qualifiedName[qualifiedName.index(after: colon)...])
    }

    static let paragraphElements: Set<String> = ["w:p", "a:p", "text:p", "text:h", "table:table-cell", "row", "c", "si", "w:tab", "w:br"]

    private final class TextCollector: NSObject, XMLParserDelegate {
        let elements: Set<String>?
        var text = ""
        var depth = 0

        init(elements: Set<String>?) {
            self.elements = elements
        }

        func matches(_ name: String) -> Bool {
            guard let elements else { return true }
            return elements.contains(name) || elements.contains(XMLText.localName(name))
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if matches(elementName) { depth += 1 }
            if elementName == "text:s" || elementName == "text:tab" || elementName == "w:tab" { text.append(" ") }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            if matches(elementName) { depth = max(0, depth - 1) }
            if XMLText.paragraphElements.contains(elementName), !text.hasSuffix("\n") { text.append("\n") }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if elements == nil || depth > 0 { text.append(string) }
        }
    }

    private final class FieldCollector: NSObject, XMLParserDelegate {
        let container: String?
        var fields: [String: [String]] = [:]
        var stack: [String] = []
        var current = ""

        init(container: String?) {
            self.container = container
        }

        var fieldDepth: Int {
            guard let container else { return 2 }
            guard let index = stack.firstIndex(where: { $0 == container || XMLText.localName($0) == XMLText.localName(container) }) else { return -1 }
            return index + 2
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            stack.append(elementName)
            if stack.count == fieldDepth { current = "" }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            if stack.count == fieldDepth {
                let value = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { fields[elementName, default: []].append(value) }
            }
            if !stack.isEmpty { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if stack.count >= fieldDepth, fieldDepth > 0 { current.append(string) }
        }
    }

    private final class ElementCollector: NSObject, XMLParserDelegate {
        let names: Set<String>
        var elements: [(name: String, attributes: [String: String], text: String)] = []
        var open: [(name: String, attributes: [String: String], text: String)] = []

        init(names: Set<String>) {
            self.names = names
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if names.contains(elementName) || names.contains(XMLText.localName(elementName)) {
                open.append((elementName, attributes, ""))
            } else if !open.isEmpty {
                // Remember the value element of a custom property (`vt:lpwstr`, `vt:i4` …).
                open[open.count - 1].attributes["__valueType"] = XMLText.localName(elementName)
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            guard names.contains(elementName) || names.contains(XMLText.localName(elementName)), let last = open.popLast() else { return }
            elements.append((last.name, last.attributes, last.text.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard !open.isEmpty else { return }
            open[open.count - 1].text.append(string)
        }
    }
}
