import ExplorerCore
import Foundation

/// A file that Home's Recommended and Shared sections may show (PANE-048, PANE-049), with the
/// Spotlight facts that decide its reason line.
public struct HomeActivityItem: Sendable, Hashable {
    /// The file.
    public var url: URL
    /// The date the section sorts by: last used (often opened), downloaded or added (recent
    /// downloads), received (shared with you) or modified (iCloud candidates).
    public var date: Date?
    /// `kMDItemUseCount`: how often the file was opened.
    public var useCount: Int?
    /// `kMDItemWhereFroms`: where a download came from (page and file URLs).
    public var sources: [String]
    /// `kMDItemUserSharedReceivedSender`: who shared the file with the user (Messages, Mail …).
    public var sharedBy: String?

    public init(url: URL, date: Date? = nil, useCount: Int? = nil, sources: [String] = [], sharedBy: String? = nil) {
        self.url = url
        self.date = date
        self.useCount = useCount
        self.sources = sources
        self.sharedBy = sharedBy
    }
}

/// The Spotlight queries behind Home's Recommended section (PANE-048: "You opened this often",
/// "Recently downloaded", "Shared with you") and the candidates of its Shared section
/// (PANE-049, iCloud Drive). Each call is one gathering query on the indexed local volumes,
/// sorted newest first and limited; folders, applications and packages are left out. The model
/// checks the iCloud sharing state of the Shared candidates with ExplorerSystem's
/// `CloudStatusService`, which Spotlight does not index.
public struct HomeActivityQueries: Sendable {
    /// The query runner (`MetadataQueryRunner` in production).
    public let runner: any SpotlightQuerying

    public init(runner: any SpotlightQuerying = MetadataQueryRunner()) {
        self.runner = runner
    }

    /// Files opened at least `minimumUseCount` times and last used since `date` (PANE-048: use
    /// count ≥ 3 within 14 days), most recently used first.
    public func frequentlyOpenedFiles(minimumUseCount: Int = 3, since date: Date, limit: Int = 50) async -> [HomeActivityItem] {
        let query = "(kMDItemUseCount >= \(max(1, minimumUseCount))) && (kMDItemLastUsedDate >= \(Self.time(date)))"
        let results = await run(query, scopes: [.indexedLocalComputer], attributes: ["kMDItemUseCount", "kMDItemLastUsedDate"],
                                sortAttribute: "kMDItemLastUsedDate", limit: limit)
        return results.compactMap { result in
            guard let used = result.attributes["kMDItemLastUsedDate"]?.date, used >= date,
                  let count = result.attributes["kMDItemUseCount"]?.number, Int(count) >= minimumUseCount else { return nil }
            return HomeActivityItem(url: result.url, date: used, useCount: Int(count))
        }
    }

    /// Files downloaded into `folder` (usually `~/Downloads`) since `date` (PANE-048: within 7
    /// days), newest first: `kMDItemDownloadedDate`, or the date added for files without it.
    public func recentDownloads(in folder: URL, since date: Date, limit: Int = 50) async -> [HomeActivityItem] {
        let time = Self.time(date)
        let query = "((kMDItemDownloadedDate >= \(time)) || (kMDItemDateAdded >= \(time)))"
        let results = await run(query, scopes: [.folder(folder)], attributes: ["kMDItemDownloadedDate", "kMDItemDateAdded", "kMDItemWhereFroms"],
                                sortAttribute: "kMDItemDateAdded", limit: limit)
        let items = results.compactMap { result -> HomeActivityItem? in
            let downloaded = result.attributes["kMDItemDownloadedDate"]?.date ?? result.attributes["kMDItemDateAdded"]?.date
            guard let downloaded, downloaded >= date else { return nil }
            return HomeActivityItem(url: result.url, date: downloaded, sources: result.attributes["kMDItemWhereFroms"]?.strings ?? [])
        }
        return Array(items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(limit))
    }

    /// Files others shared with the user since `date` (Messages, Mail: "Shared with You",
    /// `kMDItemUserSharedReceivedDate`), newest first.
    public func sharedWithYou(since date: Date, limit: Int = 50) async -> [HomeActivityItem] {
        let query = "(kMDItemUserSharedReceivedDate >= \(Self.time(date)))"
        let results = await run(query, scopes: [.indexedLocalComputer], attributes: ["kMDItemUserSharedReceivedDate", "kMDItemUserSharedReceivedSender"],
                                sortAttribute: "kMDItemUserSharedReceivedDate", limit: limit)
        return results.compactMap { result in
            guard let received = result.attributes["kMDItemUserSharedReceivedDate"]?.date, received >= date else { return nil }
            return HomeActivityItem(url: result.url, date: received, sharedBy: result.attributes["kMDItemUserSharedReceivedSender"]?.string)
        }
    }

    /// The most recently modified files of iCloud Drive at `root` (PANE-049): the candidates
    /// whose sharing state the model reads (`ubiquitousItemIsShared`).
    public func cloudDocuments(in root: URL, limit: Int = 200) async -> [HomeActivityItem] {
        let results = await run(SpotlightQueryCompiler.matchAllClause, scopes: [.folder(root)], attributes: ["kMDItemContentModificationDate"],
                                sortAttribute: "kMDItemContentModificationDate", limit: limit)
        return results.map { HomeActivityItem(url: $0.url, date: $0.attributes["kMDItemContentModificationDate"]?.date) }
    }

    /// `$time.iso(…)` of a date (UTC, the metadata query syntax).
    static func time(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.formatOptions = [.withInternetDateTime]
        return "$time.iso(\(formatter.string(from: date)))"
    }

    /// Runs one gathering query; folders, applications and packages are dropped.
    private func run(_ query: String, scopes: [SpotlightScope], attributes: [String], sortAttribute: String, limit: Int) async -> [SpotlightResult] {
        let request = SpotlightQueryRequest(
            predicate: .queryString(query), scopes: scopes,
            attributes: [NSMetadataItemPathKey, "kMDItemContentTypeTree"] + attributes, sortAttribute: sortAttribute,
            sortAscending: false, limit: max(1, limit)
        )
        var results: [SpotlightResult] = []
        do {
            for try await event in runner.run(request, control: nil) {
                switch event {
                case .results(let batch): results += batch
                case .finishedGathering: return Array(Self.files(results).prefix(max(1, limit)))
                case .changes: break
                }
            }
        } catch {
            Log.search.info("Home activity query failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        return Array(Self.files(results).prefix(max(1, limit)))
    }

    /// The results that are documents: no folders, applications, packages or executables.
    static func files(_ results: [SpotlightResult]) -> [SpotlightResult] {
        results.filter { result in
            let tree = result.attributes["kMDItemContentTypeTree"]?.strings ?? []
            return !tree.contains("public.folder") && !tree.contains("com.apple.application") && !tree.contains("com.apple.package")
                && !tree.contains("public.unix-executable")
        }
    }
}
