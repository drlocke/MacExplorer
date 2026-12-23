import Darwin
import ExplorerCore
import Foundation

/// Reads the hosts of `~/.ssh/config` and the files it includes (SRV-009). It only reads, and
/// only when the user opens the import.
public struct SSHConfigReader: Sendable {
    /// Larger files are no configuration.
    static let maximumFileSize = 1_000_000
    /// The most included files read.
    static let maximumFiles = 200

    private let homeDirectory: URL
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.sshconfig")

    /// - Parameter homeDirectory: the folder with `.ssh` (tests use a temporary one).
    public init(homeDirectory: URL) {
        self.homeDirectory = homeDirectory
    }

    /// The configuration file.
    public var configURL: URL { homeDirectory.appending(components: ".ssh", "config", directoryHint: .notDirectory) } // posix-name: fixed names

    /// The hosts in the order of the file; none without a file. Throws when the file exists but
    /// cannot be read.
    public func hosts() async throws -> [SSHConfigHost] {
        let config = configURL.path(percentEncoded: false)
        let home = homeDirectory.path(percentEncoded: false)
        return try await queue.run {
            guard FileManager.default.fileExists(atPath: config) else { return [] }
            guard let text = Self.text(at: config) else { throw ExplorerError(.accessDenied, url: URL(filePath: config)) }
            var remaining = Self.maximumFiles
            return SSHConfigParser.hosts(in: .init(id: config, text: text)) { argument in
                Self.paths(matching: argument, home: home).compactMap { path in
                    guard remaining > 0, let text = Self.text(at: path) else { return nil }
                    remaining -= 1
                    return SSHConfigParser.File(id: path, text: text)
                }
            }
        }
    }

    private static func text(at path: String) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: (path as NSString).resolvingSymlinksInPath),
              attributes[.type] as? FileAttributeType == .typeRegular, (attributes[.size] as? Int) ?? 0 <= maximumFileSize,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// The files of an `Include` argument: relative to `~/.ssh`, with `~` and wildcards.
    private static func paths(matching argument: String, home: String) -> [String] {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        var pattern = argument
        if pattern.hasPrefix("~/") { pattern = home + pattern.dropFirst(1) } else if !pattern.hasPrefix("/") { pattern = home + "/.ssh/" + pattern }
        guard !pattern.contains("\0") else { return [] }
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(pattern, 0, nil, &result) == 0, let paths = result.gl_pathv else { return [] }
        return (0 ..< Int(result.gl_pathc)).compactMap { index in paths[index].map { String(cString: $0) } }
    }
}
