import ExplorerCore
import Foundation
import Synchronization

/// The content of a store file (its body; the envelope adds `version`).
protocol StoreDocument: Codable, Sendable, Equatable {
    /// The version this build writes.
    static var currentVersion: Int { get }
    /// The top-level keys the body writes (besides `version`); other keys found in a file are
    /// preserved verbatim on every write (Appendix B §B.5.4, "unknown keys preserved").
    static var knownKeys: Set<String> { get }
}

/// A dynamic JSON object key.
struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// The file form of a store document: `version`, the preserved unknown keys and the body's keys
/// in one JSON object. The body is encoded last, so a body that writes its own `version` (view
/// settings records keep the version they were read with) wins.
private struct Envelope<Body: Encodable>: Encodable {
    let version: Int
    let preserved: [String: SettingValue]
    let body: Body

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(version, forKey: DynamicCodingKey("version"))
        for (key, value) in preserved { try container.encode(value, forKey: DynamicCodingKey(key)) }
        try body.encode(to: encoder)
    }
}

/// The shared engine of the JSON stores: the in-memory document guarded by a `Mutex`, its
/// ``DocumentFile``, the version envelope (never lowered) and the preserved unknown keys.
///
/// The public stores own one `DocumentStore` each, expose their own snapshot types and
/// broadcast changes; every mutation that changes the document schedules a coalesced write.
final class DocumentStore<Document: StoreDocument>: Sendable {
    private struct State: Sendable {
        var document: Document
        var preserved: [String: SettingValue]
        var storedVersion: Int
    }

    let file: DocumentFile
    let status: StoreLoadStatus
    private let state: Mutex<State>
    private let makeDefault: @Sendable () -> Document

    private init(file: DocumentFile, document: Document, preserved: [String: SettingValue], storedVersion: Int, status: StoreLoadStatus, makeDefault: @escaping @Sendable () -> Document) {
        self.file = file
        self.status = status
        self.makeDefault = makeDefault
        state = Mutex(State(document: document, preserved: preserved, storedVersion: storedVersion))
    }

    /// The file configuration of a store document.
    static func fileConfiguration(
        directory: StoreDirectory,
        fileName: String,
        coalescingInterval: Duration,
        clock: StoreClock,
        migrations: [Int: SettingsMigration.Step] = [:]
    ) -> DocumentFile.Configuration {
        DocumentFile.Configuration(
            url: directory.fileURL(fileName),
            backupsDirectory: directory.backupsURL,
            currentVersion: Document.currentVersion,
            coalescingInterval: coalescingInterval,
            migrations: migrations,
            clock: clock
        )
    }

    private static func decode(_ loaded: DocumentFile.Loaded) throws -> Document {
        try JSONCoding.decode(Document.self, from: loaded.data)
    }

    private static func make(file: DocumentFile, result: (document: Document?, loaded: DocumentFile.Loaded?, status: StoreLoadStatus), makeDefault: @escaping @Sendable () -> Document) -> DocumentStore {
        let preserved = (result.loaded?.object ?? [:]).filter { key, _ in key != "version" && !Document.knownKeys.contains(key) }
        return DocumentStore(
            file: file,
            document: result.document ?? makeDefault(),
            preserved: preserved,
            storedVersion: result.loaded?.storedVersion ?? Document.currentVersion,
            status: result.status,
            makeDefault: makeDefault
        )
    }

    /// Reads the file on its queue.
    static func open(_ configuration: DocumentFile.Configuration, makeDefault: @escaping @Sendable () -> Document) async -> DocumentStore {
        let file = DocumentFile(configuration)
        return await file.worker.run {
            make(file: file, result: file.loadNow { try decode($0) }, makeDefault: makeDefault)
        }
    }

    /// Reads the file, blocking the caller.
    static func openSynchronously(_ configuration: DocumentFile.Configuration, makeDefault: @escaping @Sendable () -> Document) -> DocumentStore {
        let file = DocumentFile(configuration)
        return file.worker.sync {
            make(file: file, result: file.loadNow { try decode($0) }, makeDefault: makeDefault)
        }
    }

    // MARK: Access

    /// The current document.
    var document: Document { state.withLock { $0.document } }

    /// Reads a value from the document under the lock.
    func read<T>(_ body: (Document) throws -> T) rethrows -> T {
        try state.withLock { try body($0.document) }
    }

    /// Mutates the document; a change schedules a write. Returns the body's result and whether
    /// the document changed.
    @discardableResult
    func mutate<T>(_ body: (inout Document) throws -> T) rethrows -> (result: T, changed: Bool) {
        let outcome = try state.withLock { state -> (T, Bool) in
            let before = state.document
            let result = try body(&state.document)
            return (result, state.document != before)
        }
        if outcome.1 { scheduleSave() }
        return outcome
    }

    /// Mutates the document in place; `body` reports whether it changed anything. Large
    /// documents (10,000 view records) use this instead of ``mutate(_:)``, which keeps a copy of
    /// the old document for the comparison and therefore copies the storage on every change.
    @discardableResult
    func update<T>(_ body: (inout Document) throws -> (result: T, changed: Bool)) rethrows -> T {
        let outcome = try state.withLock { state in try body(&state.document) }
        if outcome.changed { scheduleSave() }
        return outcome.result
    }

    /// Mutates the document and returns the result together with the new document.
    func mutateReturningDocument<T>(_ body: (inout Document) throws -> T) rethrows -> (result: T, changed: Bool, document: Document) {
        let outcome = try state.withLock { state -> (T, Bool, Document) in
            let before = state.document
            let result = try body(&state.document)
            return (result, state.document != before, state.document)
        }
        if outcome.1 { scheduleSave() }
        return outcome
    }

    /// Schedules a write of the current document.
    func scheduleSave() {
        file.scheduleWrite { [self] in encodedData() }
    }

    /// The bytes of the current document: the body plus preserved unknown keys and the version
    /// (the stored version when it is newer, so it is never lowered).
    func encodedData() -> Data? {
        let (document, preserved, storedVersion) = state.withLock { ($0.document, $0.preserved, $0.storedVersion) }
        do {
            return try JSONCoding.encode(Envelope(version: max(storedVersion, Document.currentVersion), preserved: preserved, body: document))
        } catch {
            Log.stores.error("Could not encode \(self.file.url.lastPathComponent, privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
    }

    /// Replaces the document with its defaults and deletes the file (Reset All Settings); nothing
    /// is written until the next change.
    func reset() {
        file.remove()
        let defaults = file.worker.sync { makeDefault() }
        state.withLock { state in
            state.document = defaults
            state.preserved = [:]
            state.storedVersion = Document.currentVersion
        }
    }

    /// Waits for a pending write.
    func flush() async { await file.flush() }

    /// Performs a pending write synchronously.
    func flushSynchronously() { file.flushSynchronously() }
}
