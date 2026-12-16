import ExplorerCore
import Foundation

/// Builds the Spotlight predicate of a tag view (SEARCH-G007, SEARCH-G013).
///
/// Golden form: the tag name as a format predicate `kMDItemUserTags ==[cd] "<name>"` (a literal
/// value, no escaping needed); for a colour-named tag the legacy clause
/// `(_kMDItemFinderLabel == n) && (kMDItemUserTags != "*")` for label-only files; and the
/// hygiene clause that excludes Mail messages, contacts and iChat transcripts. Hidden items have
/// no clause: the index cannot be asked for `kMDItemFSInvisible` (any comparison empties the
/// query on macOS 27, `SpotlightIntegrationTests`), so the result filter removes them.
public enum TagQueryBuilder {
    /// The hygiene clause (metadata query string).
    public static let hygieneClause =
        #"(kMDItemContentType != "com.apple.mail.emlx") && (kMDItemContentType != "com.apple.addressbook.person") && (kMDItemContentType != "com.apple.ichat.ichat")"#

    /// The membership predicate of a tag (name, plus the legacy label clause when it applies).
    public static func membership(for tag: TagRef) -> SpotlightPredicate {
        let byName = SpotlightPredicate.equalsIgnoringCaseAndDiacritics(attribute: "kMDItemUserTags", value: tag.name.precomposedStringWithCanonicalMapping)
        guard TagMatcher.usesLegacyLabelClause(tag) else { return byName }
        return .or([byName, .queryString("(_kMDItemFinderLabel == \(tag.color.rawValue)) && (kMDItemUserTags != \"*\")")])
    }

    /// The full predicate of a tag view, optionally refined by a compiled query string.
    public static func predicate(for tag: TagRef, refinement: String? = nil) -> SpotlightPredicate {
        var parts = [membership(for: tag), .queryString(hygieneClause)]
        if let refinement { parts.append(.queryString(refinement)) }
        return .and(parts)
    }

    /// The query scopes of a tag view: This Mac, plus servers with Spotlight server search when
    /// `search.tagViewsIncludeServers` is on.
    public static func scopes(includesServers: Bool) -> [SpotlightScope] {
        includesServers ? [.localComputer, .indexedNetwork] : [.localComputer]
    }
}

/// The live tag query of a tag view (SEARCH-G007) and of refined tag views (SEARCH-G010).
///
/// Membership is exact (case- and normalization-insensitive, diacritic-sensitive, SEARCH-G013):
/// Spotlight's candidates are checked with ExplorerCore's `TagMatcher`, including label-only
/// files through the legacy colour clause. Items in a Trash, inside packages (unless *System
/// Files* is on) and dot files (unless hidden items are shown) are dropped. The query is always
/// live; refinement terms are compiled with ``SpotlightQueryCompiler`` and post-filtered like
/// any Spotlight search.
public struct TagSearchBackend: SearchBackend {
    /// The Spotlight query runner.
    public let runner: any SpotlightQuerying
    /// Pauses the live query while its tab is hidden.
    public let control: SpotlightQueryControl?

    /// Creates a backend.
    public init(runner: any SpotlightQuerying = MetadataQueryRunner(), control: SpotlightQueryControl? = nil) {
        self.runner = runner
        self.control = control
    }

    /// The Spotlight request of a tag sub-plan.
    public static func request(for subPlan: SearchSubPlan, job: SearchJob) -> (request: SpotlightQueryRequest, compilation: SpotlightQueryCompiler.Compilation)? {
        guard let tag = subPlan.tag else { return nil }
        var options = SpotlightBackend.compilerOptions(for: subPlan, job: job)
        options.includesHiddenItems = true // The result filter applies the hidden-item rule.
        let compilation = SpotlightQueryCompiler(options: options).compile(job.query)
        guard let refinement = compilation.queryString else { return nil }
        let isRefined = job.query != .all
        let predicate = TagQueryBuilder.predicate(for: tag, refinement: isRefined ? refinement : nil)
        var attributes = SpotlightItemFactory.attributes(for: job.query)
        if !attributes.contains("_kMDItemFinderLabel") { attributes.append("_kMDItemFinderLabel") }
        let request = SpotlightQueryRequest(predicate: predicate, scopes: subPlan.spotlightScopes, attributes: attributes, isLive: true)
        return (request, compilation)
    }

    /// Runs the live tag query (see the type description).
    public func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: BackendEvent.self, throwing: (any Error).self)
        let runner = runner
        let control = control
        let task = Task {
            do {
                guard let tag = subPlan.tag, let (request, compilation) = Self.request(for: subPlan, job: job) else {
                    continuation.yield(.gathered)
                    continuation.finish()
                    return
                }
                let processor = CandidateProcessor(subPlan: subPlan, job: job, compilation: compilation)
                func members(_ results: [SpotlightResult]) async -> (hits: [SearchHit], rejected: [ItemID]) {
                    var accepted: [SpotlightResult] = []
                    var rejected: [ItemID] = []
                    for result in results {
                        let item = SpotlightItemFactory.item(from: result)
                        if TagMatcher.matches(item, tag: tag, legacyLabel: SpotlightItemFactory.legacyLabel(of: result)) {
                            accepted.append(result)
                        } else {
                            rejected.append(item.id)
                        }
                    }
                    return (await processor.hits(for: accepted), rejected)
                }
                for try await event in runner.run(request, control: control) {
                    switch event {
                    case .results(let results):
                        let found = await members(results)
                        if !found.hits.isEmpty { continuation.yield(.hits(found.hits)) }
                        continuation.yield(.scanned(folders: 0, items: results.count))
                    case .finishedGathering:
                        continuation.yield(.gathered)
                    case .changes(let added, let removed, let changed):
                        let addedHits = await members(added).hits
                        if !addedHits.isEmpty { continuation.yield(.hits(addedHits)) }
                        let changedResult = await members(changed)
                        if !changedResult.hits.isEmpty { continuation.yield(.updated(changedResult.hits)) }
                        let accepted = Set(changedResult.hits.map(\.id))
                        var removedIDs = removed.map { ItemID(url: SearchPaths.canonicalURL($0)) }
                        removedIDs += changed.map { ItemID(url: SearchPaths.canonicalURL($0.url)) }.filter { !accepted.contains($0) }
                        if !removedIDs.isEmpty { continuation.yield(.removed(removedIDs)) }
                    }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}
