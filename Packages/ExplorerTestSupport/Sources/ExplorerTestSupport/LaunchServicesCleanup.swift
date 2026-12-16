import Foundation

/// Removes the Launch Services registrations of application bundles that tests created.
///
/// macOS registers an application bundle in the user's Launch Services database as soon as
/// something reads its resource values, draws its icon or asks Launch Services about it, and
/// deleting the bundle leaves the registration behind (stale "Open With" entries and app
/// lookups). ``TemporaryDirectory`` therefore unregisters every `.app` bundle below its folder
/// before it deletes the folder; fixtures that build bundles somewhere else call
/// ``unregisterApplications(in:)`` themselves before deleting them.
///
/// Only the given bundles are unregistered (`lsregister -u <bundle>…`); no other registration
/// is read or changed.
public enum LaunchServicesCleanup {
    /// The Launch Services registration tool.
    static let lsregister = URL(
        fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    )

    /// The bundles per `lsregister` call (keeps the argument list far below `ARG_MAX`).
    static let batchSize = 200

    /// How long one `lsregister` call may take before the cleanup gives up on it.
    static let timeout: DispatchTimeInterval = .seconds(30)

    /// Whether `url` names an application bundle.
    static func isApplicationBundle(_ url: URL) -> Bool {
        url.pathExtension.caseInsensitiveCompare("app") == .orderedSame
    }

    /// Every application bundle in `folder` (the folder itself included when it is one),
    /// nested ones too (helpers and login items inside an app).
    public static func applicationBundles(in folder: URL) -> [URL] {
        var bundles: [URL] = isApplicationBundle(folder) ? [folder] : []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return bundles }
        for case let item as URL in enumerator where isApplicationBundle(item) {
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true, values?.isSymbolicLink != true { bundles.append(item) }
        }
        return bundles
    }

    /// Unregisters every application bundle in `folder` (see ``applicationBundles(in:)``).
    /// Call it before the folder is deleted: Launch Services needs the bundles to exist.
    public static func unregisterApplications(in folder: URL) {
        unregister(applicationBundles(in: folder))
    }

    /// Unregisters the given bundles with one `lsregister -u` call per ``batchSize`` bundles.
    /// Blocks until each call ends (at most ``timeout`` each); failures are ignored, because a
    /// bundle that was never registered has nothing to remove.
    public static func unregister(_ bundles: [URL]) {
        guard !bundles.isEmpty, FileManager.default.isExecutableFile(atPath: lsregister.path) else { return }
        var start = 0
        while start < bundles.count {
            let batch = bundles[start..<min(start + batchSize, bundles.count)]
            run(["-u"] + batch.map(\.path))
            start += batchSize
        }
    }

    /// Runs `lsregister` with `arguments` and waits for it to end.
    private static func run(_ arguments: [String]) {
        let process = Process()
        process.executableURL = lsregister
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { @Sendable _ in finished.signal() }
        do {
            try process.run()
        } catch {
            return
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut { process.terminate() }
    }
}
