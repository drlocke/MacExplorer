import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The core properties of Office Open XML documents (`.docx`, `.xlsx`, `.pptx` and their macro
/// and template variants; D-26, P2): title, subject, authors, keywords and categories in
/// `docProps/core.xml`.
///
/// The package is rewritten with MacExplorer's own ZIP writer: every other part is copied with
/// its compressed bytes unchanged, `core.xml` is replaced (and created with its relationship and
/// content type when the package has none).
enum OOXMLCorePropertiesWriter {
    static let fields: Set<PropertyField> = [.title, .subject, .authors, .keywords, .categories]

    static let packageExtensions: Set<String> = ["docx", "docm", "dotx", "dotm", "xlsx", "xlsm", "xltx", "xltm", "pptx", "pptm", "potx", "potm", "ppsx", "ppsm"]

    static let coreRelationshipType = "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties"
    static let coreContentType = "application/vnd.openxmlformats-package.core-properties+xml"
    static let coreNamespace = "http://schemas.openxmlformats.org/package/2006/metadata/core-properties"
    static let dcNamespace = "http://purl.org/dc/elements/1.1/"
    static let relationshipsNamespace = "http://schemas.openxmlformats.org/package/2006/relationships"
    static let contentTypesNamespace = "http://schemas.openxmlformats.org/package/2006/content-types"

    static func supports(_ url: URL) -> Bool {
        packageExtensions.contains(url.pathExtension.lowercased())
    }

    /// The element of each field (namespace URI, prefix, local name).
    static func element(for field: PropertyField) -> (uri: String, prefix: String, name: String)? {
        switch field {
        case .title: (dcNamespace, "dc", "title")
        case .subject: (dcNamespace, "dc", "subject")
        case .authors: (dcNamespace, "dc", "creator")
        case .keywords: (coreNamespace, "cp", "keywords")
        case .categories: (coreNamespace, "cp", "category")
        default: nil
        }
    }

    // MARK: Package parts

    struct Package {
        let file: ZipArchiveFile
        /// The part name of the core properties ("docProps/core.xml"), `nil` when missing.
        let corePart: String?
        let core: XMLDocument?
    }

    static func open(_ url: URL) throws(ExplorerError) -> Package {
        let file: ZipArchiveFile
        do {
            file = try ZipArchiveFile(url: url)
        } catch {
            throw ArchiveFailureText.error(error, archive: url, entry: nil)
        }
        let rels = try part("_rels/.rels", in: file).flatMap { try? XMLDocument(data: $0) }
        var corePart: String?
        if let relationships = rels?.rootElement()?.elements(forLocalName: "Relationship", uri: relationshipsNamespace) {
            for relationship in relationships where relationship.attribute(forName: "Type")?.stringValue == coreRelationshipType {
                if let target = relationship.attribute(forName: "Target")?.stringValue {
                    corePart = target.hasPrefix("/") ? String(target.dropFirst()) : target
                }
            }
        }
        let core: XMLDocument?
        if let corePart, let data = try part(corePart, in: file) {
            do {
                core = try XMLDocument(data: data, options: [.nodePreserveAll])
            } catch {
                throw ExplorerError(.corrupt, url: url, itemName: corePart, underlyingDescription: String(describing: error))
            }
        } else {
            core = nil
        }
        return Package(file: file, corePart: corePart, core: core)
    }

    static func part(_ name: String, in file: ZipArchiveFile) throws(ExplorerError) -> Data? {
        guard let entry = file.entries.first(where: { $0.name() == name }) else { return nil }
        do {
            return try file.data(of: entry, limit: 16 * 1_024 * 1_024)
        } catch {
            throw ExplorerError(error, url: file.url)
        }
    }

    // MARK: Reading

    static func current(_ fields: Set<PropertyField>, of url: URL) throws(ExplorerError) -> [PropertyChange] {
        let package = try open(url)
        func text(_ field: PropertyField) -> String? {
            guard let element = element(for: field), let root = package.core?.rootElement() else { return nil }
            return root.elements(forLocalName: element.name, uri: element.uri).first?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        }
        func list(_ field: PropertyField, separators: CharacterSet) -> [String] {
            (text(field) ?? "").components(separatedBy: separators).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        var changes: [PropertyChange] = []
        for field in fields.sorted(by: { $0.rawValue < $1.rawValue }) {
            switch field {
            case .title: changes.append(.title(text(.title)))
            case .subject: changes.append(.subject(text(.subject)))
            case .authors: changes.append(.authors(list(.authors, separators: CharacterSet(charactersIn: ";"))))
            case .keywords: changes.append(.keywords(list(.keywords, separators: CharacterSet(charactersIn: ";,"))))
            case .categories: changes.append(.categories(list(.categories, separators: CharacterSet(charactersIn: ";"))))
            default: throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
            }
        }
        return changes
    }

    // MARK: Writing

    /// Writes the package with the changed core properties to `temporary`.
    static func write(_ changes: [PropertyChange], of url: URL, to temporary: URL) throws(ExplorerError) {
        let package = try open(url)
        let core = package.core ?? newCoreDocument()
        guard let root = core.rootElement() else { throw ExplorerError(.corrupt, url: url, itemName: "docProps/core.xml") }
        for change in changes {
            guard let element = element(for: change.field) else { throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue) }
            let value: String?
            switch change {
            case .title(let text), .subject(let text): value = text
            case .authors(let list), .categories(let list), .keywords(let list): value = list.isEmpty ? nil : list.joined(separator: "; ")
            default: throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue)
            }
            let existing = root.elements(forLocalName: element.name, uri: element.uri)
            if let value, !value.isEmpty {
                if let node = existing.first {
                    node.stringValue = value
                } else {
                    let node = XMLElement(name: "\(element.prefix):\(element.name)", uri: element.uri)
                    node.stringValue = value
                    root.addChild(node)
                }
            } else {
                for node in existing { node.detach() }
            }
        }
        let corePart = package.corePart ?? "docProps/core.xml"
        var replacements: [String: Data] = [corePart: core.xmlData(options: [.nodeCompactEmptyElement])]
        if package.corePart == nil {
            replacements.merge(try relationshipParts(for: package, corePart: corePart, url: url)) { _, new in new }
        }
        try rewrite(package.file, replacing: replacements, to: temporary)
    }

    /// Writes the package with empty core properties (PANE-129).
    static func writeStripped(_ url: URL, to temporary: URL) throws(ExplorerError) {
        let removable: [PropertyChange] = [.title(nil), .subject(nil), .authors([]), .keywords([]), .categories([])]
        try write(removable, of: url, to: temporary)
    }

    static func newCoreDocument() -> XMLDocument {
        let root = XMLElement(name: "cp:coreProperties", uri: coreNamespace)
        root.addNamespace(namespaceNode("cp", coreNamespace))
        root.addNamespace(namespaceNode("dc", dcNamespace))
        root.addNamespace(namespaceNode("dcterms", "http://purl.org/dc/terms/"))
        root.addNamespace(namespaceNode("xsi", "http://www.w3.org/2001/XMLSchema-instance"))
        let document = XMLDocument(rootElement: root)
        document.version = "1.0"
        document.characterEncoding = "UTF-8"
        document.isStandalone = true
        return document
    }

    /// The package relationship and content type of a new core part.
    private static func relationshipParts(for package: Package, corePart: String, url: URL) throws(ExplorerError) -> [String: Data] {
        var parts: [String: Data] = [:]
        let rels: XMLDocument
        if let data = try part("_rels/.rels", in: package.file), let document = try? XMLDocument(data: data, options: [.nodePreserveAll]) {
            rels = document
        } else {
            let root = XMLElement(name: "Relationships", uri: relationshipsNamespace)
            root.addNamespace(namespaceNode("", relationshipsNamespace))
            rels = XMLDocument(rootElement: root)
            rels.version = "1.0"
            rels.characterEncoding = "UTF-8"
            rels.isStandalone = true
        }
        guard let relsRoot = rels.rootElement() else { throw ExplorerError(.corrupt, url: url, itemName: "_rels/.rels") }
        let existingIDs = Set(relsRoot.elements(forLocalName: "Relationship", uri: relationshipsNamespace).compactMap { $0.attribute(forName: "Id")?.stringValue })
        var index = existingIDs.count + 1
        while existingIDs.contains("rId\(index)") { index += 1 }
        let relationship = XMLElement(name: "Relationship", uri: relationshipsNamespace)
        relationship.addAttribute(attributeNode("Id", "rId\(index)"))
        relationship.addAttribute(attributeNode("Type", coreRelationshipType))
        relationship.addAttribute(attributeNode("Target", corePart))
        relsRoot.addChild(relationship)
        parts["_rels/.rels"] = rels.xmlData(options: [.nodeCompactEmptyElement])
        if let data = try part("[Content_Types].xml", in: package.file), let types = try? XMLDocument(data: data, options: [.nodePreserveAll]),
           let typesRoot = types.rootElement() {
            let override = XMLElement(name: "Override", uri: contentTypesNamespace)
            override.addAttribute(attributeNode("PartName", "/" + corePart))
            override.addAttribute(attributeNode("ContentType", coreContentType))
            typesRoot.addChild(override)
            parts["[Content_Types].xml"] = types.xmlData(options: [.nodeCompactEmptyElement])
        }
        return parts
    }

    private static func namespaceNode(_ name: String, _ value: String) -> XMLNode {
        let node = XMLNode(kind: .namespace)
        node.name = name
        node.stringValue = value
        return node
    }

    private static func attributeNode(_ name: String, _ value: String) -> XMLNode {
        let node = XMLNode(kind: .attribute)
        node.name = name
        node.stringValue = value
        return node
    }

    /// Copies every entry with its stored bytes, except the replaced parts, which are deflated anew.
    private static func rewrite(_ file: ZipArchiveFile, replacing parts: [String: Data], to temporary: URL) throws(ExplorerError) {
        do {
            let writer = try ZipStreamWriter(creating: temporary)
            var written = Set<String>()
            do {
                for entry in file.entries {
                    let name = entry.name()
                    if let data = parts[name] {
                        try writer.add(ZipEntrySpec(path: name, kind: .file, modificationDate: Date(), method: .deflated(level: 6)), data: data)
                        written.insert(name)
                        continue
                    }
                    try writer.beginRawCopy(entry, from: file)
                    while try writer.copyRawChunk() > 0 {}
                }
                for (name, data) in parts.sorted(by: { $0.key < $1.key }) where !written.contains(name) {
                    try writer.add(ZipEntrySpec(path: name, kind: .file, modificationDate: Date(), method: .deflated(level: 6)), data: data)
                }
                try writer.finish()
            } catch {
                writer.discard()
                throw error
            }
        } catch {
            throw ExplorerError(error, url: file.url)
        }
    }
}
