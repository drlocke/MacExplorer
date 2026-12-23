import ExplorerCore
import Foundation

/// How much of a cloud is on this Mac, and how much of it can be freed (DEV-212). Making it reads
/// entries only: nothing is downloaded, and folders that are only in the cloud are not opened.
public struct CloudSpaceSurvey: Hashable, Sendable {
    /// A number of files and the space they take on this Mac.
    public struct Tally: Hashable, Sendable {
        /// How many.
        public var count: Int
        /// The space on this Mac.
        public var bytes: Int64

        /// A tally.
        public init(count: Int = 0, bytes: Int64 = 0) {
            self.count = count
            self.bytes = bytes
        }

        /// Adds one file.
        public mutating func add(_ bytes: Int64) {
            count += 1
            self.bytes += bytes
        }
    }

    /// A file that can be freed.
    public struct File: Hashable, Sendable {
        /// Its path.
        public var path: String
        /// The space it takes on this Mac.
        public var bytes: Int64
        /// The last time somebody worked with it.
        public var lastUsed: Date
        /// When it came into its folder.
        public var dateAdded: Date?

        /// A file.
        public init(path: String, bytes: Int64, lastUsed: Date, dateAdded: Date? = nil) {
            self.path = path
            self.bytes = bytes
            self.lastUsed = lastUsed
            self.dateAdded = dateAdded
        }
    }

    /// The files that can be freed.
    public var freeable: [File]
    /// The files that stay, by reason.
    public var kept: [CloudSpaceObstacle: Tally]
    /// How many files and folders are only in the cloud already.
    public var cloudOnlyCount: Int
    /// How many folders could not be read.
    public var unreadableFolderCount: Int

    /// A result; empty by default.
    public init(freeable: [File] = [], kept: [CloudSpaceObstacle: Tally] = [:], cloudOnlyCount: Int = 0, unreadableFolderCount: Int = 0) {
        self.freeable = freeable
        self.kept = kept
        self.cloudOnlyCount = cloudOnlyCount
        self.unreadableFolderCount = unreadableFolderCount
    }

    /// Everything that is on this Mac.
    public var stored: Tally {
        kept.values.reduce(into: freeableTally(unopenedSince: nil)) { sum, tally in
            sum.count += tally.count
            sum.bytes += tally.bytes
        }
    }

    /// The files that can be freed and were not used since a date (`nil`: all of them).
    public func freeableFiles(unopenedSince date: Date?) -> [File] {
        guard let date else { return freeable }
        return freeable.filter { $0.lastUsed < date }
    }

    /// The same as a number.
    public func freeableTally(unopenedSince date: Date?) -> Tally {
        freeableFiles(unopenedSince: date).reduce(into: Tally()) { $0.add($1.bytes) }
    }
}
