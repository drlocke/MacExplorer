import Foundation

/// A file or folder that came into a cloud folder through MacExplorer and whose local copy is
/// freed later, once it is uploaded (DEV-210, RULE-013).
///
/// A ticket for a folder covers the files that were in it at ``date``; files that others add
/// later are theirs.
public struct CloudSpaceTicket: Hashable, Codable, Sendable, Identifiable {
    /// Why the space is freed.
    public enum Origin: String, Hashable, Codable, Sendable {
        /// The setting of the cloud (`files.cloud.freeAfterUpload`).
        case setting
        /// An automatic rule: as soon as the file is uploaded, whatever the setting says.
        case rule
    }

    /// The POSIX path.
    public var path: String
    /// The cloud: a folder name of `~/Library/CloudStorage` or "iCloudDrive".
    public var cloudID: String
    /// When the item came into the cloud.
    public var date: Date
    /// Why.
    public var origin: Origin
    /// When to look at the item next.
    public var nextLook: Date
    /// How often in a row the item could not be freed yet.
    public var rounds = 0
    /// Since when it could not be freed.
    public var blockedSince: Date?

    public var id: String { path }

    /// A ticket.
    public init(path: String, cloudID: String, date: Date, origin: Origin, nextLook: Date) {
        self.path = path
        self.cloudID = cloudID
        self.date = date
        self.origin = origin
        self.nextLook = nextLook
    }
}

/// How freeing goes in one cloud: after a few refusals in a row MacExplorer stops asking and says
/// so once (DEV-210).
public struct CloudSpaceStanding: Hashable, Codable, Sendable {
    /// Why MacExplorer stopped.
    public enum Problem: String, Hashable, Codable, Sendable {
        /// The provider refused, or answered "done" and nothing happened.
        case refused
        /// The provider does not say whether files are uploaded.
        case unknownStatus
    }

    /// Refusals in a row, without a success in between.
    public var refusals = 0
    /// Why MacExplorer does not free anything in this cloud any more, until the user tries again.
    public var problem: Problem?

    /// Nothing happened yet.
    public init() {}
}

/// What is still to be freed, kept between launches (DEV-210). A plain value: the time comes from
/// outside, and nothing here touches a file.
public struct CloudSpaceQueue: Hashable, Codable, Sendable {
    /// The most tickets; the oldest are dropped first.
    public static let limit = 5_000
    /// An item that cannot be freed for this long is given up.
    public static let patience: TimeInterval = 30 * 86_400
    /// Refusals in a row after which a cloud is left alone.
    public static let refusalLimit = 3
    /// The delays between looks at an item that is not ready: soon at first, then once an hour.
    public static let delays: [TimeInterval] = [60, 120, 300, 900, 1_800, 3_600]

    /// The tickets, oldest first.
    public private(set) var tickets: [CloudSpaceTicket] = []
    /// How freeing goes, per cloud.
    public private(set) var standings: [String: CloudSpaceStanding] = [:]

    /// An empty queue.
    public init() {}

    // MARK: Tickets

    /// Adds items that just came into a cloud. An item that is already waiting starts again.
    public mutating func add(_ paths: [String], cloudID: String, origin: CloudSpaceTicket.Origin, at date: Date) {
        guard !paths.isEmpty else { return }
        let new = Set(paths)
        tickets.removeAll { new.contains($0.path) }
        var seen: Set<String> = []
        tickets += paths.filter { seen.insert($0).inserted }.map {
            CloudSpaceTicket(path: $0, cloudID: cloudID, date: date, origin: origin, nextLook: date.addingTimeInterval(Self.delays[0]))
        }
        if tickets.count > Self.limit { tickets.removeFirst(tickets.count - Self.limit) }
    }

    /// The tickets to look at now, oldest first. Clouds that refuse are left out.
    public func due(at date: Date) -> [CloudSpaceTicket] {
        tickets.filter { $0.nextLook <= date && !isSuspended($0.cloudID) }
    }

    /// When the next ticket is due; `nil` when nothing waits.
    public var nextLook: Date? {
        tickets.lazy.filter { !isSuspended($0.cloudID) }.map(\.nextLook).min()
    }

    /// The item was freed, is gone, or is none of MacExplorer's business any more.
    public mutating func remove(_ path: String) {
        tickets.removeAll { $0.path == path }
    }

    /// The item is not ready (still uploading, open …): look again later, less and less often.
    /// Gives up after ``patience``.
    public mutating func postpone(_ path: String, at date: Date) {
        guard let index = tickets.firstIndex(where: { $0.path == path }) else { return }
        let since = tickets[index].blockedSince ?? date
        guard date.timeIntervalSince(since) < Self.patience else {
            tickets.remove(at: index)
            return
        }
        tickets[index].blockedSince = since
        tickets[index].nextLook = date.addingTimeInterval(Self.delays[min(tickets[index].rounds, Self.delays.count - 1)])
        tickets[index].rounds += 1
    }

    /// The item is ready, but was opened too recently: look again at `date`.
    public mutating func wait(_ path: String, until date: Date) {
        guard let index = tickets.firstIndex(where: { $0.path == path }) else { return }
        tickets[index].nextLook = date
        tickets[index].rounds = 0
        tickets[index].blockedSince = nil
    }

    /// Follows waiting items that were moved or renamed within their cloud.
    public mutating func follow(from old: String, to new: String) {
        for index in tickets.indices where Location.path(tickets[index].path, isInside: old) {
            tickets[index].path = new + tickets[index].path.dropFirst(old.count)
        }
    }

    /// The uploads of a cloud ended: its tickets that wait for an upload are due now.
    public mutating func uploadsEnded(in cloudID: String, at date: Date) {
        for index in tickets.indices where tickets[index].cloudID == cloudID && tickets[index].blockedSince != nil {
            tickets[index].nextLook = min(tickets[index].nextLook, date)
        }
    }

    /// Drops the tickets a cloud's setting asked for (the user turned it off).
    public mutating func removeTickets(of origin: CloudSpaceTicket.Origin, cloudID: String) {
        tickets.removeAll { $0.origin == origin && $0.cloudID == cloudID }
    }

    /// Keeps only the tickets of clouds that still exist.
    public mutating func keep(clouds: Set<String>) {
        tickets.removeAll { !clouds.contains($0.cloudID) }
        standings = standings.filter { clouds.contains($0.key) }
    }

    // MARK: Clouds that refuse

    /// Whether MacExplorer stopped freeing files in a cloud.
    public func isSuspended(_ cloudID: String) -> Bool { standings[cloudID]?.problem != nil }

    /// Records a file that was freed.
    public mutating func recordSuccess(in cloudID: String) {
        standings[cloudID] = nil
    }

    /// Records a refusal; returns `true` when it was one too many and MacExplorer stops now. The
    /// caller tells the user then, once.
    public mutating func recordRefusal(in cloudID: String, problem: CloudSpaceStanding.Problem) -> Bool {
        var standing = standings[cloudID] ?? CloudSpaceStanding()
        guard standing.problem == nil else { return false }
        standing.refusals += 1
        if standing.refusals >= Self.refusalLimit { standing.problem = problem }
        standings[cloudID] = standing
        return standing.problem != nil
    }

    /// The user wants to try again.
    public mutating func resume(_ cloudID: String, at date: Date) {
        standings[cloudID] = nil
        for index in tickets.indices where tickets[index].cloudID == cloudID {
            tickets[index].nextLook = min(tickets[index].nextLook, date)
            tickets[index].rounds = 0
            tickets[index].blockedSince = nil
        }
    }
}
