import Foundation
import os

public extension LocalizationAudit {
    /// The binding vocabulary per language (OPS-G036) with the forbidden variants that the
    /// resolutions of OPS-G039, PANE-168 and D-12/D-39/D-40 rule out, and the verification state
    /// of every quoted message of the OPS area (OPS-G038), loaded from
    /// `Localization/Glossary.json` (``builtIn``).
    struct Glossary: Codable, Sendable, Hashable {
        /// Verification state of a term (OPS-G041).
        public enum Status: String, Codable, Sendable, Hashable {
            /// Checked against the Windows or macOS UI.
            case verified
            /// Not yet checked.
            case unverified
        }

        /// A forbidden spelling: a regular expression over values of one language, optionally
        /// limited to (or exempting) keys that match patterns.
        public struct ForbiddenVariant: Codable, Sendable, Hashable {
            /// The regular expression of the forbidden spelling.
            public var pattern: String
            /// The language whose values are checked.
            public var language: String
            /// Only keys matching one of these patterns are checked (empty = every key).
            public var onlyKeysMatching: [String]
            /// Keys matching one of these patterns are exempt.
            public var exceptKeysMatching: [String]

            /// A forbidden variant.
            public init(_ pattern: String, language: String, onlyKeysMatching: [String] = [], exceptKeysMatching: [String] = []) {
                self.pattern = pattern
                self.language = language
                self.onlyKeysMatching = onlyKeysMatching
                self.exceptKeysMatching = exceptKeysMatching
            }
        }

        /// One concept of the glossary.
        public struct Concept: Codable, Sendable, Hashable {
            /// A stable identifier of the concept.
            public var id: String
            /// The binding English term.
            public var english: String
            /// The binding German term.
            public var german: String
            /// Spellings that must not appear.
            public var forbidden: [ForbiddenVariant]
            /// Whether the term is verified.
            public var status: Status
            /// The term quotes Windows verbatim; a release fails while it is unverified (OPS-G041).
            public var isWindowsVerbatim: Bool

            /// A concept.
            public init(id: String, english: String, german: String, forbidden: [ForbiddenVariant] = [],
                        status: Status = .verified, isWindowsVerbatim: Bool = false) {
                self.id = id
                self.english = english
                self.german = german
                self.forbidden = forbidden
                self.status = status
                self.isWindowsVerbatim = isWindowsVerbatim
            }
        }

        /// The verification state of a quoted catalog message (OPS-G038).
        public enum MessageStatus: String, Codable, Sendable, Hashable, CaseIterable {
            /// English and German were checked against the Windows UI or its resource tables.
            case windowsVerified = "windows-verified"
            /// English and German were checked against the string tables of Finder or macOS.
            case finderVerified = "finder-verified"
            /// MacExplorer's own wording (or a Windows quotation not checked yet).
            case proposal
        }

        /// The verification record of one catalog message.
        public struct MessageRecord: Codable, Sendable, Hashable {
            /// The state.
            public var status: MessageStatus
            /// Where the wording was checked (system version, bundle, table and key), `nil` for
            /// proposals.
            public var source: String?

            /// A record.
            public init(_ status: MessageStatus, source: String? = nil) {
                self.status = status
                self.source = source
            }
        }

        /// Every concept.
        public var concepts: [Concept]
        /// Catalog name ("ExplorerDialogsUI") → key → verification record of every message key
        /// that ``needsMessageStatus(_:)`` (OPS-G038).
        public var messages: [String: [String: MessageRecord]]

        /// A glossary.
        public init(concepts: [Concept], messages: [String: [String: MessageRecord]] = [:]) {
            self.concepts = concepts
            self.messages = messages
        }

        private enum CodingKeys: String, CodingKey {
            case concepts, messages
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            concepts = try container.decode([Concept].self, forKey: .concepts)
            messages = try container.decodeIfPresent([String: [String: MessageRecord]].self, forKey: .messages) ?? [:]
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(concepts, forKey: .concepts)
            if !messages.isEmpty { try container.encode(messages, forKey: .messages) }
        }

        /// Whether a catalog key needs a verification status: the messages of the OPS area live
        /// under `ops.`, the New ▸ template titles and default names it quotes from Windows
        /// under `template.` (OPS-G038, OPS-097).
        public static func needsMessageStatus(_ key: String) -> Bool {
            key.hasPrefix("ops.") || key.hasPrefix("template.")
        }

        /// The verification record of a message, `nil` when none is recorded.
        public func messageRecord(catalog: String, key: String) -> MessageRecord? {
            messages[catalog]?[key]
        }

        /// Findings for the keys of `catalog` that need a verification status but have none
        /// (OPS-G038: "none is left without a status").
        public func missingMessageStatusFindings(in catalog: LocalizationAudit.Catalog) -> [Finding] {
            catalog.keys.filter { Self.needsMessageStatus($0) && messageRecord(catalog: catalog.name, key: $0) == nil }.map {
                Finding(rule: .missingVerificationStatus, key: $0,
                        message: "\(catalog.name): no verification status (windows-verified, finder-verified or proposal) in Glossary.json")
            }
        }

        /// Findings for recorded statuses whose catalog or key no longer exists, so the records
        /// describe the catalogs as they are (OPS-G038). `catalogs` are all catalogs of the
        /// repository.
        public func staleMessageRecordFindings(in catalogs: [LocalizationAudit.Catalog]) -> [Finding] {
            var keys: [String: Set<String>] = [:]
            for catalog in catalogs { keys[catalog.name, default: []].formUnion(catalog.keys) }
            var findings: [Finding] = []
            for (catalog, records) in messages.sorted(by: { $0.key < $1.key }) {
                for key in records.keys.sorted() where keys[catalog]?.contains(key) != true {
                    findings.append(Finding(rule: .staleVerificationStatus, key: key,
                                            message: "\(catalog): Glossary.json records a verification status for a key the catalog does not have"))
                }
            }
            return findings
        }

        /// Loads a glossary from JSON.
        public init(jsonData: Data) throws(ExplorerError) {
            do {
                self = try JSONDecoder().decode(Glossary.self, from: jsonData)
            } catch {
                throw ExplorerError(error)
            }
        }

        /// The glossary as pretty-printed JSON (for `Localization/Glossary.json`).
        public func jsonData() throws(ExplorerError) -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            do {
                return try encoder.encode(self)
            } catch {
                throw ExplorerError(error)
            }
        }

        /// The findings for one value; each names the concept.
        public func check(_ text: String, language: String, key: String) -> [Finding] {
            // Words the user may type in the command finder: Windows and older names on purpose (PAL-002).
            if key.hasPrefix("commandFinder.keywords.") { return [] }
            var findings: [Finding] = []
            for concept in concepts {
                for variant in concept.forbidden where variant.language == language {
                    if !variant.onlyKeysMatching.isEmpty, !variant.onlyKeysMatching.contains(where: { LocalizationAudit.matches($0, key) }) {
                        continue
                    }
                    if variant.exceptKeysMatching.contains(where: { LocalizationAudit.matches($0, key) }) { continue }
                    if LocalizationAudit.matches(variant.pattern, text) {
                        let preferred = language == "de" ? concept.german : concept.english
                        findings.append(Finding(rule: .forbiddenTerm, key: key, language: language,
                                                message: "concept “\(concept.id)”: use “\(preferred)” instead of /\(variant.pattern)/"))
                    }
                }
            }
            return findings
        }

        /// Findings for Windows-verbatim concepts that are still unverified (release gate, OPS-G041).
        public func unverifiedWindowsVerbatimFindings() -> [Finding] {
            concepts.filter { $0.isWindowsVerbatim && $0.status == .unverified }.map {
                Finding(rule: .unverifiedWindowsVerbatim, key: $0.id, message: "“\($0.english)” / „\($0.german)“ is not verified against Windows")
            }
        }

        /// A concept by identifier.
        public func concept(_ id: String) -> Concept? { concepts.first { $0.id == id } }

        /// The glossary of OPS-G036 with the resolutions of OPS-G039, PANE-168 and D-12/D-39/D-40:
        /// `Resources/Localization/Glossary.json` of this package, the single source of the
        /// concepts, their forbidden variants and verification states (OPS-G041 updates the
        /// states there). Empty, with an error in the log, when the resource cannot be read;
        /// `LocalizationAuditTests` guards that it loads.
        public static let builtIn: Glossary = {
            do {
                return try bundled()
            } catch {
                Log.app.error("The terminology glossary could not be loaded: \(ExplorerError.logDescription(of: error), privacy: .public)")
                return Glossary(concepts: [])
            }
        }()

        /// The URL of the bundled `Glossary.json`.
        public static var bundledURL: URL? {
            let bundle = ExplorerCoreResources.bundle
            return bundle.url(forResource: "Glossary", withExtension: "json")
                ?? bundle.url(forResource: "Glossary", withExtension: "json", subdirectory: "Localization")
        }

        /// Reads the bundled `Glossary.json`.
        public static func bundled() throws(ExplorerError) -> Glossary {
            guard let url = bundledURL else { throw ExplorerError(.notFound, itemName: "Glossary.json") }
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                throw ExplorerError(error, url: url)
            }
            return try Glossary(jsonData: data)
        }
    }
}
