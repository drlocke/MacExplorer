import ExplorerCore
import Foundation

extension URL {
    /// The standardized POSIX path without a trailing slash: the comparison form the fakes key
    /// their state by (the same form as the model's own paths).
    nonisolated var supportPath: String {
        Location.normalizedPath(standardizedFileURL.path(percentEncoded: false))
    }
}
