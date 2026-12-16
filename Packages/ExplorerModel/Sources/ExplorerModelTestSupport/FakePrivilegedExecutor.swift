import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// A scripted administrator helper for tests (DEV-162): it records every request and answers
/// `ls` listings with the entries set per folder; nothing is elevated and nothing runs.
public nonisolated final class FakePrivilegedExecutor: PrivilegedExecuting, @unchecked Sendable {
    // @unchecked: every access to the mutable state goes through `lock`.
    private let lock = NSLock()
    private var listings: [String: [PrivilegedDirectoryEntry]] = [:]
    private var requests: [PrivilegedRequest] = []
    private var failure: ExplorerError?

    /// A helper that knows no folders yet.
    public init() {}

    /// The requests in the order they arrived.
    public var recordedRequests: [PrivilegedRequest] { lock.withLock { requests } }

    /// The entries `ls` reports for a folder.
    public func setListing(_ entries: [PrivilegedDirectoryEntry], for folder: URL) {
        lock.withLock { listings[folder.supportPath] = entries }
    }

    /// Makes every following request fail (`cancelled`: the user declined the password prompt);
    /// `nil` answers again.
    public func setFailure(_ error: ExplorerError?) {
        lock.withLock { failure = error }
    }

    public func execute(_ request: PrivilegedRequest) async throws -> String {
        let (error, known) = lock.withLock { () -> (ExplorerError?, [String: [PrivilegedDirectoryEntry]]) in
            requests.append(request)
            return (failure, listings)
        }
        if let error { throw error }
        var output = ""
        for command in request.commands {
            guard case .listDirectory(let folder) = command.operation else { continue }
            guard let entries = known[folder.supportPath] else { throw ExplorerError(.notFound, url: folder) }
            output += entries.map { Self.lsLine(for: $0) }.joined()
        }
        return output
    }

    /// One line of `ls -1Abp`: the name with C escapes for line breaks and backslashes, folders
    /// with a trailing slash.
    static func lsLine(for entry: PrivilegedDirectoryEntry) -> String {
        let escaped = entry.name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\n", with: "\\n")
        return escaped + (entry.isDirectory ? "/" : "") + "\n"
    }
}
