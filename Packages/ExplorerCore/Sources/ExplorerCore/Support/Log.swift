import Foundation
import os

/// The loggers of MacExplorer (plan §4.7, D-38): subsystem `de.macexplorer` with one
/// category per area. File paths are logged with `privacy: .private`; `print` and `NSLog`
/// are not used in production code.
///
/// ```swift
/// Log.fs.error("Listing failed for \(url.path, privacy: .private): \(error)")
/// ```
public enum Log {
    /// The unified logging subsystem.
    public static let subsystem = "de.macexplorer"

    /// The logging categories of D-38.
    public enum Category: String, Sendable, CaseIterable {
        /// Application lifecycle, launch and session.
        case app
        /// Windows, views and UI state.
        case ui
        /// Navigation, address resolution and history.
        case nav
        /// File-system reads, listing and watching.
        case fs
        /// File operations.
        case ops
        /// Search.
        case search
        /// Thumbnails, icons and previews.
        case preview
        /// Volumes, network, cloud and system services.
        case system
        /// Persistence.
        case stores
    }

    /// Application lifecycle, launch, session, descriptor limits.
    public static let app = Logger(subsystem: subsystem, category: Category.app.rawValue)
    /// Windows, views and UI state.
    public static let ui = Logger(subsystem: subsystem, category: Category.ui.rawValue)
    /// Navigation, address resolution and history.
    public static let nav = Logger(subsystem: subsystem, category: Category.nav.rawValue)
    /// File-system reads, listing and watching.
    public static let fs = Logger(subsystem: subsystem, category: Category.fs.rawValue)
    /// File operations.
    public static let ops = Logger(subsystem: subsystem, category: Category.ops.rawValue)
    /// Search.
    public static let search = Logger(subsystem: subsystem, category: Category.search.rawValue)
    /// Thumbnails, icons and previews.
    public static let preview = Logger(subsystem: subsystem, category: Category.preview.rawValue)
    /// Volumes, network, cloud and system services.
    public static let system = Logger(subsystem: subsystem, category: Category.system.rawValue)
    /// Persistence.
    public static let stores = Logger(subsystem: subsystem, category: Category.stores.rawValue)

    /// The logger of a category.
    public static func logger(_ category: Category) -> Logger {
        switch category {
        case .app: app
        case .ui: ui
        case .nav: nav
        case .fs: fs
        case .ops: ops
        case .search: search
        case .preview: preview
        case .system: system
        case .stores: stores
        }
    }

    /// Logs an ``ExplorerError`` at error level with its class and its English technical
    /// details (``ExplorerError/logDescription``, never localized text); the item path is private.
    public static func error(_ error: ExplorerError, category: Category, context: String = "Operation failed") {
        let path = error.url?.path ?? "-"
        logger(category).error("\(context, privacy: .public): \(error.kind.classID, privacy: .public) \(error.logDescription, privacy: .public) [\(path, privacy: .private)]")
    }
}
