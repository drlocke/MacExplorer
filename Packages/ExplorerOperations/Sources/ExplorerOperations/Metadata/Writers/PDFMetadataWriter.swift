import ExplorerCore
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// PDF document information through PDFKit (D-26, PANE-075, PANE-129): title, subject, authors
/// and keywords. The document is written to a temporary file that replaces the original.
/// Encrypted (locked) PDFs are read-only.
enum PDFMetadataWriter {
    static let fields: Set<PropertyField> = [.title, .subject, .authors, .keywords]

    static func supports(_ type: UTType?) -> Bool {
        type?.conforms(to: .pdf) == true
    }

    private static func document(_ url: URL) throws(ExplorerError) -> PDFDocument {
        guard let document = PDFDocument(url: url) else { throw ExplorerError(.corrupt, url: url) }
        guard !document.isEncrypted, !document.isLocked else { throw ExplorerError(.unsupported, url: url, underlyingDescription: "encrypted PDF") }
        return document
    }

    /// The authors of the Author entry ("A; B" → ["A", "B"]).
    static func splitAuthors(_ text: String?) -> [String] {
        (text ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func current(_ fields: Set<PropertyField>, of url: URL) throws(ExplorerError) -> [PropertyChange] {
        let attributes = try document(url).documentAttributes ?? [:]
        func string(_ key: PDFDocumentAttribute) -> String? {
            (attributes[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        var changes: [PropertyChange] = []
        for field in fields.sorted(by: { $0.rawValue < $1.rawValue }) {
            switch field {
            case .title: changes.append(.title(string(.titleAttribute)))
            case .subject: changes.append(.subject(string(.subjectAttribute)))
            case .authors: changes.append(.authors(splitAuthors(string(.authorAttribute))))
            case .keywords:
                let value = attributes[PDFDocumentAttribute.keywordsAttribute]
                if let array = value as? [String] {
                    changes.append(.keywords(array))
                } else {
                    changes.append(.keywords((value as? String).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } } ?? []))
                }
            default: throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
            }
        }
        return changes
    }

    /// Writes the document with the changed attributes to `temporary`.
    static func write(_ changes: [PropertyChange], of url: URL, to temporary: URL) throws(ExplorerError) {
        let document = try document(url)
        var attributes = document.documentAttributes ?? [:]
        func assign(_ key: PDFDocumentAttribute, _ value: Any?) {
            if let value { attributes[key] = value } else { attributes.removeValue(forKey: key) }
        }
        for change in changes {
            switch change {
            case .title(let title): assign(.titleAttribute, title.flatMap { $0.isEmpty ? nil : $0 })
            case .subject(let subject): assign(.subjectAttribute, subject.flatMap { $0.isEmpty ? nil : $0 })
            case .authors(let authors): assign(.authorAttribute, authors.isEmpty ? nil : authors.joined(separator: "; "))
            case .keywords(let keywords): assign(.keywordsAttribute, keywords.isEmpty ? nil : keywords)
            default: throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue)
            }
        }
        document.documentAttributes = attributes
        guard document.write(to: temporary) else { throw ExplorerError(.writeFailed, url: url) }
    }

    /// Writes a copy without document information (PANE-129).
    static func writeStripped(_ url: URL, to temporary: URL) throws(ExplorerError) {
        let document = try document(url)
        document.documentAttributes = [:]
        guard document.write(to: temporary) else { throw ExplorerError(.writeFailed, url: url) }
    }
}
