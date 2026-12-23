import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// A ``CloudSpaceServicing`` that frees nothing for real: it knows the files a test names and
/// remembers what was asked for (DEV-210 … DEV-212, RULE-013).
public nonisolated final class FakeCloudSpace: CloudSpaceServicing, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var providers: [CloudProvider]
    private var files: [String: CloudSpaceSurvey.File] = [:]
    private var obstacles: [String: CloudSpaceObstacle] = [:]
    private var refusals: [String: CloudSpaceOutcome] = [:]
    private var everythingRefuses: CloudSpaceOutcome?
    private var freedPaths: [String] = []
    private var surveyedPaths: [[String]] = []
    private var openedClouds: [String] = []
    private var canceledSurveys = false

    /// A fake with these clouds.
    public init(clouds: [CloudProvider] = []) { providers = clouds }

    /// Replaces the clouds.
    public func setClouds(_ clouds: [CloudProvider]) { lock.withLock { providers = clouds } }

    /// A OneDrive below a home folder.
    public static func oneDrive(home: URL) -> CloudProvider {
        CloudProvider(id: "OneDrive-Personal", kind: .oneDrive, providerName: "OneDrive", accountName: "Personal",
                      rootURL: home.appending(path: "Library/CloudStorage/OneDrive-Personal", directoryHint: .isDirectory))
    }

    /// Puts a file with a local copy into a cloud; an `obstacle` keeps it on this Mac.
    public func addFile(_ path: String, bytes: Int64 = 1_000, lastUsed: Date = .distantPast, dateAdded: Date? = .distantPast, obstacle: CloudSpaceObstacle? = nil) {
        lock.withLock {
            files[path] = CloudSpaceSurvey.File(path: path, bytes: bytes, lastUsed: lastUsed, dateAdded: dateAdded)
            obstacles[path] = obstacle
        }
    }

    /// Changes or removes (`nil`) what keeps a file on this Mac.
    public func setObstacle(_ obstacle: CloudSpaceObstacle?, for path: String) { lock.withLock { obstacles[path] = obstacle } }

    /// What the provider answers instead of freeing a file; without a path for every file.
    public func refuse(_ outcome: CloudSpaceOutcome?, at path: String? = nil) {
        lock.withLock { if let path { refusals[path] = outcome } else { everythingRefuses = outcome } }
    }

    /// Makes every survey end as canceled.
    public func cancelSurveys(_ isOn: Bool = true) { lock.withLock { canceledSurveys = isOn } }

    /// The files that were asked to be freed, also those the provider refused.
    public var freed: [String] { lock.withLock { freedPaths } }
    /// The folders and files that were looked at.
    public var surveyed: [[String]] { lock.withLock { surveyedPaths } }
    /// The clouds whose app was opened.
    public var opened: [String] { lock.withLock { openedClouds } }

    public func clouds() async -> [CloudProvider] { lock.withLock { providers } }

    public func roots(of cloud: CloudProvider) async -> [URL] { [cloud.rootURL] }

    public func obstacle(for url: URL) async -> CloudSpaceObstacle? { lock.withLock { obstacles[Location.normalizedPath(url.path)] } }

    public func free(_ url: URL) async -> CloudSpaceOutcome {
        lock.withLock {
            let path = Location.normalizedPath(url.path)
            guard let file = files[path] else { return .alreadyCloudOnly }
            if let obstacle = obstacles[path] { return .skipped(obstacle) }
            freedPaths.append(path)
            if let refusal = refusals[path] ?? everythingRefuses { return refusal }
            files[path] = nil
            return .freed(file.bytes)
        }
    }

    public func survey(_ urls: [URL], progress: (@Sendable (CloudSpaceSurvey.Tally) -> Void)?) async throws(CancellationError) -> CloudSpaceSurvey {
        let survey: CloudSpaceSurvey? = lock.withLock {
            let paths = urls.map { Location.normalizedPath($0.path) }
            surveyedPaths.append(paths)
            if canceledSurveys { return nil }
            var survey = CloudSpaceSurvey()
            for file in files.values.sorted(by: { $0.path < $1.path }) where paths.contains(where: { Location.path(file.path, isInside: $0) }) {
                if let obstacle = obstacles[file.path] {
                    survey.kept[obstacle, default: .init()].add(file.bytes)
                } else {
                    survey.freeable.append(file)
                }
            }
            return survey
        }
        guard let survey else { throw CancellationError() }
        progress?(survey.stored)
        return survey
    }

    public func openApp(of cloud: CloudProvider) async -> Bool {
        lock.withLock { openedClouds.append(cloud.id) }
        return true
    }
}
