import ExplorerCore
import ExplorerModel
import Foundation
import Observation

/// The background work of one window that the chrome itself runs and the status bar shows next
/// to file operations and searches (PANE-104): folder size calculations of the details pane and
/// the status bar, recursive tree expansion of the navigation pane (PANE-023).
@Observable
public final class ChromeActivityCenter {
    /// What a piece of work is.
    public enum Kind: String, Hashable, Sendable {
        /// A folder or package size calculation.
        case folderSize
        /// Recursive expansion of the navigation tree.
        case treeExpansion
    }

    /// One running piece of work.
    public struct Activity: Hashable, Sendable, Identifiable {
        /// The identity (the token).
        public var id: UUID
        /// What it is.
        public var kind: Kind
        /// The fraction done, `nil` while indeterminate.
        public var fraction: Double?
    }

    /// The running work, oldest first.
    public private(set) var activities: [Activity] = []

    /// An empty center.
    public init() {}

    /// Registers work; returns its token.
    @discardableResult
    public func begin(_ kind: Kind, fraction: Double? = nil) -> UUID {
        let id = UUID()
        activities.append(Activity(id: id, kind: kind, fraction: fraction))
        return id
    }

    /// Updates the progress of work.
    public func update(_ id: UUID, fraction: Double?) {
        guard let index = activities.firstIndex(where: { $0.id == id }), activities[index].fraction != fraction else { return }
        activities[index].fraction = fraction
    }

    /// Ends work.
    public func end(_ id: UUID?) {
        guard let id else { return }
        activities.removeAll { $0.id == id }
    }

    /// Whether work of a kind runs.
    public func isRunning(_ kind: Kind) -> Bool { activities.contains { $0.kind == kind } }
}
