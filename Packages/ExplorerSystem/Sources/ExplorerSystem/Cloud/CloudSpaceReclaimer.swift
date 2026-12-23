import ExplorerCore
import Foundation
import Synchronization

/// What happened to one file (DEV-211).
public enum CloudSpaceOutcome: Hashable, Sendable {
    /// The local copy is gone and the system says so; the space that is free now.
    case freed(Int64)
    /// There was no local copy.
    case alreadyCloudOnly
    /// The file stays, for this reason.
    case skipped(CloudSpaceObstacle)
    /// The provider refused, with the system's words.
    case refused(String)
    /// The system reported success, but the file is still on this Mac.
    case noEffect

    /// Whether the provider did not do what it was asked for.
    public var isRefusal: Bool {
        switch self {
        case .refused, .noEffect: true
        case .freed, .alreadyCloudOnly, .skipped: false
        }
    }
}

/// Frees the local copies of files that are safe in the cloud (DEV-210 … DEV-212, RULE-013).
///
/// It works file by file, never on a whole folder at once, and the only thing it does to a file
/// is the system's own eviction. Before that it reads what the system says about the file, checks
/// every condition of ``CloudSpaceGuard``, reads everything once more and stops when anything is
/// different. Afterwards it looks whether the file really is only in the cloud.
public final class CloudSpaceReclaimer: Sendable {
    /// The waits for the eviction to show up, about three seconds in all.
    static let verificationDelays: [Duration] = [.milliseconds(50), .milliseconds(100), .milliseconds(200), .milliseconds(400), .milliseconds(800), .milliseconds(1_600)]
    /// How long the list of open files is used.
    static let openFilesAge: Duration = .seconds(1)
    /// How many files are looked at in one piece, so that Cancel works soon.
    static let batchSize = 200
    /// Files of the system that providers do not sync; they are not worth a mention.
    static let ignoredNames: Set<String> = [".DS_Store", ".localized", "Icon\r"]

    private let status: CloudStatusService
    private let access: any CloudSpaceAccessing
    private let clock: any MonitoringClock
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.cloudSpace")
    private let openFiles = Mutex<(files: Set<CloudFileID>?, readAt: Duration)?>(nil)

    /// - Parameters:
    ///   - status: finds the cloud of an item.
    ///   - access: the system (tests inject fakes).
    ///   - clock: the time (tests inject their own).
    public init(status: CloudStatusService, access: any CloudSpaceAccessing = SystemCloudSpaceAccess(), clock: any MonitoringClock = SystemMonitoringClock()) {
        self.status = status
        self.access = access
        self.clock = clock
    }

    // MARK: One file

    /// Whether a file or package could be freed now: `nil` when it could, else the reason. A file
    /// that is only in the cloud already has no reason either.
    public func obstacle(for url: URL) async -> CloudSpaceObstacle? {
        guard let location = await status.location(of: url) else { return .notInCloud }
        let facts = await queue.perform { [access] in try? access.facts(of: url, domainRoot: location.root) }
        guard let facts else { return .missing }
        if facts.isCloudOnly { return nil }
        if facts.kind == .package { return Self.obstacle(in: try? await survey([url])) }
        return await queue.perform { [self] in CloudSpaceGuard.obstacle(for: facts, openFiles: currentOpenFiles(), now: clock.wallNow) }
    }

    /// Why a package stays: the reason of the files that keep the others.
    private static func obstacle(in survey: CloudSpaceSurvey?) -> CloudSpaceObstacle? {
        guard let survey, survey.unreadableFolderCount == 0 else { return .unknownStatus }
        return CloudSpaceObstacle.allCases.first { survey.kept[$0] != nil }
    }

    /// Frees one file, or a package when all of its files can be freed.
    public func free(_ url: URL) async -> CloudSpaceOutcome {
        guard let location = await status.location(of: url) else { return .skipped(.notInCloud) }
        let kind = await queue.perform { [access] in try? access.facts(of: url, domainRoot: location.root).kind }
        guard kind == .package else { return await freeFile(url, root: location.root) }
        let survey = try? await survey([url])
        if let obstacle = Self.obstacle(in: survey) { return .skipped(obstacle) }
        var bytes: Int64 = 0
        for file in survey?.freeable ?? [] {
            switch await freeFile(URL(filePath: file.path), root: location.root) {
            case .freed(let freed): bytes += freed
            case .alreadyCloudOnly: break
            case let outcome: return outcome
            }
        }
        return bytes == 0 ? .alreadyCloudOnly : .freed(bytes)
    }

    private func freeFile(_ url: URL, root: URL) async -> CloudSpaceOutcome {
        let start = await queue.perform { [self] in evict(url, root: root) }
        guard case .evicted(let before) = start else { return start.outcome }
        for delay in Self.verificationDelays {
            let after = await queue.perform { [access] in try? access.facts(of: url, domainRoot: root) }
            if let after, after.isCloudOnly { return .freed(max(before - after.allocatedBytes, 0)) }
            // A cancelled task still finds out what happened to this file, just without waiting.
            guard (try? await clock.sleep(for: delay)) != nil else { break }
        }
        let after = await queue.perform { [access] in try? access.facts(of: url, domainRoot: root) }
        if let after, after.isCloudOnly { return .freed(max(before - after.allocatedBytes, 0)) }
        return .noEffect
    }

    private enum Start {
        case evicted(allocatedBytes: Int64)
        case ended(CloudSpaceOutcome)

        var outcome: CloudSpaceOutcome {
            switch self {
            case .evicted: .noEffect
            case .ended(let outcome): outcome
            }
        }
    }

    /// The checks and the eviction in one go, so that as little time as possible passes between.
    private func evict(_ url: URL, root: URL) -> Start {
        guard let first = try? access.facts(of: url, domainRoot: root) else { return .ended(.skipped(.missing)) }
        if first.isCloudOnly { return .ended(.alreadyCloudOnly) }
        if let obstacle = CloudSpaceGuard.obstacle(for: first, openFiles: currentOpenFiles(), now: clock.wallNow) { return .ended(.skipped(obstacle)) }
        guard let second = try? access.facts(of: url, domainRoot: root) else { return .ended(.skipped(.missing)) }
        guard second.isUnchanged(since: first) else { return .ended(.skipped(.justChanged)) }
        // The status can change, too: an upload that starts, a pin that was set just now.
        if let obstacle = CloudSpaceGuard.obstacle(for: second, openFiles: currentOpenFiles(), now: clock.wallNow) { return .ended(.skipped(obstacle)) }
        do {
            try access.evict(url)
            return .evicted(allocatedBytes: second.allocatedBytes)
        } catch {
            return .ended(Self.outcome(of: error))
        }
    }

    /// What an error of the eviction means. The system checks the most important conditions again
    /// itself; its "not now" is a reason to wait, everything else is a refusal.
    static func outcome(of error: any Error) -> CloudSpaceOutcome {
        let mapped = (error as? ExplorerError) ?? ExplorerError(error)
        switch mapped.kind {
        case .fileInUse: return .skipped(.open)
        case .notFound: return .skipped(.missing)
        case .cloudProvider(let code) where code == -2_007: return .skipped(.notUploaded) // NSFileProviderErrorUnsyncedEdits
        default: break
        }
        if mapped.posixCode == EMLINK { return .skipped(.notAPlainFile) }
        return .refused(mapped.underlyingDescription ?? mapped.message)
    }

    private func currentOpenFiles() -> Set<CloudFileID>? {
        openFiles.withLock { cached in
            if let cached, clock.now - cached.readAt < Self.openFilesAge { return cached.files }
            let files = access.openFiles()
            cached = (files, clock.now)
            return files
        }
    }

    // MARK: A folder or a whole cloud

    /// The roots of a cloud: its folder, and for iCloud Drive the Desktop and Documents folders
    /// it stores.
    public func roots(of provider: CloudProvider) async -> [URL] {
        guard provider.kind == .iCloudDrive else { return [provider.rootURL] }
        return await [provider.rootURL] + status.syncedHomeFolderURLs()
    }

    /// Looks at everything below some folders (or at single files). `progress` hears about the
    /// files on this Mac that were found so far.
    public func survey(_ urls: [URL], progress: (@Sendable (CloudSpaceSurvey.Tally) -> Void)? = nil) async throws(CancellationError) -> CloudSpaceSurvey {
        var survey = CloudSpaceSurvey()
        var found = CloudSpaceSurvey.Tally()
        for url in urls {
            guard let location = await status.location(of: url) else { continue }
            var folders: [URL] = []
            let start = await queue.perform { [access] in try? access.facts(of: url, domainRoot: location.root) }
            guard let start else { continue }
            let entry = CloudSpaceEntry(url: url, kind: start.kind, isDataless: start.isDataless)
            try await look(at: [entry], root: location.root, survey: &survey, found: &found, folders: &folders)
            progress?(found)
            while let folder = folders.popLast() {
                if Task.isCancelled { throw CancellationError() }
                let entries = await queue.perform { [access] in try? access.entries(of: folder) }
                guard let entries else {
                    survey.unreadableFolderCount += 1
                    continue
                }
                try await look(at: entries, root: location.root, survey: &survey, found: &found, folders: &folders)
                progress?(found)
            }
        }
        return survey
    }

    private func look(at entries: [CloudSpaceEntry], root: URL, survey: inout CloudSpaceSurvey, found: inout CloudSpaceSurvey.Tally,
                      folders: inout [URL]) async throws(CancellationError) {
        var files: [URL] = []
        for entry in entries where !Self.ignoredNames.contains(entry.url.lastPathComponent) {
            if entry.isDataless {
                survey.cloudOnlyCount += 1
                continue
            }
            switch entry.kind {
            case .file: files.append(entry.url)
            case .folder: folders.append(entry.url)
            case .package: try await lookAtPackage(entry.url, root: root, survey: &survey, found: &found)
            case .other: continue
            }
        }
        for start in stride(from: 0, to: files.count, by: Self.batchSize) {
            if Task.isCancelled { throw CancellationError() }
            let batch = Array(files[start..<min(start + Self.batchSize, files.count)])
            for (url, verdict) in zip(batch, await verdicts(on: batch, root: root)) { Self.record(verdict, of: url, in: &survey, found: &found) }
        }
    }

    /// A package is one document for the user: its files are freed only when all of them can be.
    private func lookAtPackage(_ package: URL, root: URL, survey: inout CloudSpaceSurvey, found: inout CloudSpaceSurvey.Tally) async throws(CancellationError) {
        var folders = [package]
        var files: [(URL, Verdict)] = []
        var isComplete = true
        while let folder = folders.popLast() {
            if Task.isCancelled { throw CancellationError() }
            guard let entries = await queue.perform({ [access] in try? access.entries(of: folder) }) else {
                isComplete = false
                survey.unreadableFolderCount += 1
                continue
            }
            survey.cloudOnlyCount += entries.count(where: \.isDataless)
            folders += entries.filter { !$0.isDataless && ($0.kind == .folder || $0.kind == .package) }.map(\.url)
            let local = entries.filter { !$0.isDataless && $0.kind == .file }.map(\.url)
            files += zip(local, await verdicts(on: local, root: root))
        }
        isComplete = isComplete && files.allSatisfy { if case .kept = $0.1 { false } else { true } }
        for (url, verdict) in files {
            if !isComplete, case .freeable(let file) = verdict {
                Self.record(.kept(.partOfPackage, file.bytes), of: url, in: &survey, found: &found)
            } else {
                Self.record(verdict, of: url, in: &survey, found: &found)
            }
        }
    }

    private enum Verdict: Sendable {
        case freeable(CloudSpaceSurvey.File)
        case kept(CloudSpaceObstacle, Int64)
        case cloudOnly
        case gone
    }

    private func verdicts(on urls: [URL], root: URL) async -> [Verdict] {
        guard !urls.isEmpty else { return [] }
        return await queue.perform { [self] in
            urls.map { url in
                guard let facts = try? access.facts(of: url, domainRoot: root) else { return .gone }
                if facts.isCloudOnly { return .cloudOnly }
                if let obstacle = CloudSpaceGuard.obstacle(for: facts, openFiles: currentOpenFiles(), now: clock.wallNow) {
                    return .kept(obstacle, facts.allocatedBytes)
                }
                return .freeable(.init(path: url.path, bytes: facts.allocatedBytes, lastUsed: facts.lastUsed, dateAdded: facts.dateAdded))
            }
        }
    }

    private static func record(_ verdict: Verdict, of url: URL, in survey: inout CloudSpaceSurvey, found: inout CloudSpaceSurvey.Tally) {
        switch verdict {
        case .freeable(let file):
            survey.freeable.append(file)
            found.add(file.bytes)
        case .kept(let obstacle, let bytes):
            survey.kept[obstacle, default: .init()].add(bytes)
            found.add(bytes)
        case .cloudOnly: survey.cloudOnlyCount += 1
        case .gone: break
        }
    }
}
