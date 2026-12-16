import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSearch

/// A folder that the real Spotlight index covers, for the integration suites (CHECK §6:
/// "fixtures in an indexed temporary folder under the home directory, `mdimport`, skipped when
/// `mdutil -s /` reports indexing disabled").
///
/// Spotlight never indexes the temporary directory (INSIGHTS) nor dot folders, so each fixture
/// is a uniquely named folder in `~/Library/Application Support/MacExplorerTests`; it holds
/// nothing but generated files and is removed (with the parent, once empty) when the fixture is
/// released. No other part of the home folder is read or written.
final class SpotlightFixture: @unchecked Sendable {
    /// The parent of every fixture folder.
    static var parent: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/MacExplorerTests", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
    }

    /// The fixture folder.
    let url: URL
    /// Its canonical path (the form search results carry).
    let path: String

    init() throws {
        let folder = Self.parent.appending(path: "Spotlight-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder
        path = SearchPaths.path(of: folder)
    }

    deinit {
        // Spotlight's importer registers fixture bundles (Tool.app) with Launch Services; deleting
        // the folder alone leaves stale registrations behind.
        LaunchServicesCleanup.unregisterApplications(in: url)
        try? FileManager.default.removeItem(at: url)
        // The parent goes too once no other fixture uses it (rmdir fails while it has entries).
        _ = Self.parent.withUnsafeFileSystemRepresentation { $0.map { rmdir($0) } }
    }

    /// The URL of a relative path inside the fixture (nothing is created).
    func url(_ relative: String) -> URL {
        url.appending(path: relative, directoryHint: .notDirectory)
    }

    // MARK: - Writing fixtures

    /// Writes a file byte-exactly at `relative`: the name keeps the Unicode form it is written
    /// in (NFC or NFD; APFS preserves it, Foundation's path APIs might not). Finder tags
    /// ("Name" or "Name\n<colour>") and a legacy Finder label are written as extended attributes.
    @discardableResult
    func write(_ relative: String, _ contents: String = "x\n", tags: [String] = [], label: Int? = nil) throws -> URL {
        try write(relative, data: Data(contents.utf8), tags: tags, label: label)
    }

    @discardableResult
    func write(_ relative: String, data: Data, tags: [String] = [], label: Int? = nil) throws -> URL {
        let filePath = path + "/" + relative
        try FileManager.default.createDirectory(atPath: (filePath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let descriptor = filePath.withCString { open($0, O_CREAT | O_WRONLY | O_TRUNC, 0o644) }
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, itemName: relative) }
        defer { close(descriptor) }
        let written = data.withUnsafeBytes { buffer in Darwin.write(descriptor, buffer.baseAddress, buffer.count) }
        guard written == data.count else { throw ExplorerError.posix(errno, itemName: relative) }
        let file = URL(fileURLWithPath: filePath)
        if !tags.isEmpty { try TagFixtures.setTags(tags, on: file) }
        if let label { try TagFixtures.setLabel(label, on: file) }
        return file
    }

    /// Renames a file to a name given byte-exactly (for NFD names of generated documents).
    func rename(_ relative: String, to newRelative: String) throws {
        let result = (path + "/" + relative).withCString { from in (path + "/" + newRelative).withCString { to in Darwin.rename(from, to) } }
        guard result == 0 else { throw ExplorerError.posix(errno, itemName: relative) }
    }

    /// Writes a JPEG with IPTC keywords (`kMDItemKeywords`).
    @discardableResult
    func writeJPEG(_ relative: String, keywords: [String]) throws -> URL {
        let file = url(relative)
        try Fixtures.writeImage(to: file, width: 32, height: 24, type: .jpeg)
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ExplorerError(.unsupported, url: file)
        }
        let properties: [CFString: Any] = [kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCKeywords: keywords]]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ExplorerError(.writeFailed, url: file) }
        return file
    }

    // MARK: - Spotlight

    /// The relative path of a result URL inside the fixture (NFC), `nil` outside it.
    func relativePath(of url: URL) -> String? {
        let resultPath = SearchPaths.path(of: url).precomposedStringWithCanonicalMapping
        let root = path.precomposedStringWithCanonicalMapping
        guard resultPath.hasPrefix(root + "/") else { return nil }
        return String(resultPath.dropFirst(root.count + 1))
    }

    /// The relative paths of hits inside the fixture (NFC).
    func relativePaths(_ hits: [SearchHit]) -> Set<String> {
        Set(hits.compactMap { relativePath(of: $0.item.url) })
    }

    /// Asks the Spotlight server to import the fixture (or some of its files) now (`mdimport`).
    func importIntoSpotlight(_ urls: [URL]? = nil) async throws {
        let paths = (urls ?? [url]).map { $0.path(percentEncoded: false) }
        let result = try await ProcessRunner().run(ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdimport"), arguments: paths, timeout: .seconds(60)))
        guard result.exitStatus == 0 else {
            throw ExplorerError(.unsupported, itemName: "mdimport: " + String(decoding: result.standardError, as: UTF8.self))
        }
    }

    /// The relative paths Spotlight returns for a raw metadata query string in the fixture
    /// (an independent check of what the index holds, without MacExplorer's compiler).
    func spotlightPaths(_ queryString: String = SpotlightQueryCompiler.matchAllClause) async throws -> Set<String> {
        let request = SpotlightQueryRequest(predicate: .queryString(queryString), scopes: [.folder(url)], attributes: [NSMetadataItemPathKey], isLive: false)
        var found = Set<String>()
        for try await event in MetadataQueryRunner(gatheringStallTimeout: .seconds(20)).run(request, control: nil) {
            switch event {
            case .results(let results): found.formUnion(results.compactMap { relativePath(of: $0.url) })
            case .finishedGathering: return found
            case .changes: break
            }
        }
        return found
    }

    /// Imports the fixture and waits until Spotlight returns every path of `expected` for
    /// `queryString` (indexing is asynchronous: seconds when idle, ~35 s under heavy load).
    func index(_ expected: Set<String>, queryString: String = SpotlightQueryCompiler.matchAllClause, timeout: Duration = .seconds(150)) async throws {
        try await importIntoSpotlight()
        try await waitForSpotlight(queryString, toInclude: expected, timeout: timeout)
    }

    /// Waits until the raw query returns every path of `expected`.
    func waitForSpotlight(_ queryString: String, toInclude expected: Set<String>, timeout: Duration = .seconds(150)) async throws {
        var last = Set<String>()
        do {
            try await eventually(timeout: timeout, interval: .milliseconds(250)) {
                last = try await spotlightPaths(queryString)
                return last.isSuperset(of: expected)
            }
        } catch {
            Issue.record("Spotlight did not index \(expected.subtracting(last).sorted()) within \(timeout) (query \(queryString))")
            throw error
        }
    }

    /// Waits until the raw query no longer returns `path`.
    func waitForSpotlight(_ queryString: String, toExclude path: String, timeout: Duration = .seconds(150)) async throws {
        try await eventually(timeout: timeout, interval: .milliseconds(250), "Spotlight drops \(path)") {
            try await spotlightPaths(queryString).contains(path) == false
        }
    }

    // MARK: - Availability

    /// Whether the integration suites run: Spotlight indexing is on for the boot volume
    /// (`mdutil -s /`) and a probe file in the fixture parent is indexed within 90 s (a home
    /// folder excluded in Spotlight's privacy settings counts as not indexed). Evaluated once.
    static func isAvailable() async -> Bool {
        await availability.value
    }

    private static let availability = Task<Bool, Never> {
        do {
            let status = try await ProcessRunner().run(ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdutil"), arguments: ["-s", "/"], timeout: .seconds(30)))
            let output = String(decoding: status.standardOutput + status.standardError, as: UTF8.self)
            guard output.contains("Indexing enabled") else { return false }
            let probe = try SpotlightFixture()
            let name = "probe-\(UUID().uuidString.prefix(8)).txt"
            try probe.write(name, "probe\n")
            try await probe.importIntoSpotlight()
            // No issue is recorded here: a folder that is never indexed skips the suites.
            try await eventually(timeout: .seconds(90), interval: .milliseconds(500)) {
                try await probe.spotlightPaths().contains(name)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Running backends

    /// A Spotlight sub-plan over the fixture (System Files on, hidden items off).
    func spotlightSubPlan(recursive: Bool = true) -> SearchSubPlan {
        SearchSubPlan(
            backend: .spotlight, roots: [url], spotlightScopes: [.folder(url)], isRecursive: recursive, volumeRoot: URL(fileURLWithPath: "/"),
            matchesContentsForTerms: true, includesSystemFiles: true, parallelism: 1
        )
    }

    /// A crawler sub-plan over the same folder.
    func crawlerSubPlan(recursive: Bool = true, contents: Bool = false) -> SearchSubPlan {
        SearchSubPlan(backend: .crawler, roots: [url], isRecursive: recursive, matchesContentsForTerms: contents, includesSystemFiles: true, parallelism: 4)
    }

    /// A tag view over the fixture instead of This Mac.
    func tagSubPlan(_ tag: TagRef, systemFiles: Bool = false) -> SearchSubPlan {
        SearchSubPlan(backend: .tag, spotlightScopes: [.folder(url)], matchesContentsForTerms: true, includesSystemFiles: systemFiles, tag: tag, parallelism: 1)
    }

    /// Runs one search to its end of gathering and returns the relative paths of its hits.
    func search(_ query: String, _ subPlan: SearchSubPlan, settings: SearchSettings = SearchSettings()) async throws -> Set<String> {
        let backend: any SearchBackend = switch subPlan.backend {
        case .crawler: CrawlerBackend()
        case .tag: TagSearchBackend(runner: MetadataQueryRunner())
        default: SpotlightBackend(runner: MetadataQueryRunner())
        }
        let scope: Location = subPlan.tag.map { .tag($0) } ?? .folder(url)
        let job = TestSupport.job(query, scope: scope, settings: settings, home: url, isLive: subPlan.backend == .tag)
        let events = try await TestSupport.collect(backend.run(subPlan, job: job))
        return relativePaths(TestSupport.hits(in: events))
    }

    /// Repeats a Spotlight search until it returns `expected` (attributes such as contents and
    /// pixel sizes can be imported a little after the names) and returns the last answer.
    func settledSearch(_ query: String, _ subPlan: SearchSubPlan, expecting expected: Set<String>, settings: SearchSettings = SearchSettings(),
                       timeout: Duration = .seconds(60)) async throws -> Set<String> {
        var last = Set<String>()
        try? await eventually(timeout: timeout, interval: .milliseconds(500)) {
            last = try await search(query, subPlan, settings: settings)
            return last == expected
        }
        return last
    }
}
