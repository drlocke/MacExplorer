import CryptoKit
import ExplorerCore
import Foundation
import Security

// MARK: - Values

/// A release newer than the running copy (MAC-G070).
public struct AvailableUpdate: Hashable, Sendable {
    /// The version (from the release tag `v1.0.3`).
    public var version: AppVersion
    /// The release notes (Markdown, as written on GitHub).
    public var releaseNotes: String
    /// The release page.
    public var releasePage: URL
    /// The disk image `MacExplorer-<version>.dmg`.
    public var diskImage: URL
    /// The checksum file `MacExplorer-<version>.dmg.sha256`.
    public var checksum: URL

    public init(version: AppVersion, releaseNotes: String, releasePage: URL, diskImage: URL, checksum: URL) {
        self.version = version
        self.releaseNotes = releaseNotes
        self.releasePage = releasePage
        self.diskImage = diskImage
        self.checksum = checksum
    }
}

/// How the running copy was installed, which decides how it updates itself.
public enum UpdateInstallation: Hashable, Sendable {
    /// With Homebrew (`brew install --cask macexplorer`): Homebrew replaces the app.
    case homebrew(brew: URL)
    /// From the disk image: MacExplorer replaces its own bundle.
    case diskImage
}

/// An update downloaded and checked, ready to replace the app once it quits.
public enum PreparedUpdate: Hashable, Sendable {
    /// Replace `target` with `newApp` (a verified copy in `staging`, on the target's volume).
    case replace(newApp: URL, target: URL, staging: URL)
    /// Run `brew upgrade --cask macexplorer`, then open `app`.
    case homebrew(brew: URL, app: URL)
}

/// Why checking or installing an update failed.
public struct UpdateFailure: Error, Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// GitHub could not be reached or answered with an error.
        case network
        /// The latest release has no version tag or no disk image.
        case noRelease
        /// This copy cannot verify an update (a build without a signing certificate, or no version).
        case unsupportedBuild
        /// The downloaded disk image does not match its checksum.
        case checksumMismatch
        /// The app in the disk image is not signed with this copy's certificate.
        case signatureMismatch
        /// MacExplorer may not replace itself in this folder.
        case notWritable(URL)
        /// Mounting, copying or starting the installer failed.
        case installerFailed
    }

    public var reason: Reason
    /// Technical detail for the log.
    public var detail: String?

    public init(_ reason: Reason, detail: String? = nil) {
        self.reason = reason
        self.detail = detail
    }
}

// MARK: - Injectable parts

/// Fetches the release feed and downloads files.
public protocol UpdateTransport: Sendable {
    func data(from url: URL) async throws -> Data
    func download(_ url: URL, to destination: URL) async throws
}

/// The production transport: an ephemeral `URLSession` (no cookies, no cache).
public struct URLSessionUpdateTransport: UpdateTransport {
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["User-Agent": "MacExplorer", "Accept": "application/vnd.github+json"]
        session = URLSession(configuration: configuration)
    }

    public func data(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        try Self.check(response)
        return data
    }

    public func download(_ url: URL, to destination: URL) async throws {
        let (file, response) = try await session.download(from: url)
        try Self.check(response)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private static func check(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
    }
}

/// Verifies that an app is signed like the running copy.
public protocol UpdateSignatureChecking: Sendable {
    /// Whether the running copy is signed with a certificate (ad-hoc builds cannot verify).
    var canVerify: Bool { get }
    /// Whether the app at `url` satisfies the running copy's designated requirement.
    func verify(_ url: URL) -> Bool
}

/// The production check with the Security framework: the new app must satisfy the running
/// copy's designated requirement (bundle identifier and signing certificate).
public struct CodeSignatureChecker: UpdateSignatureChecking {
    public init() {}

    public var canVerify: Bool { Self.runningRequirement() != nil }

    public func verify(_ url: URL) -> Bool {
        guard let requirement = Self.runningRequirement() else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// The designated requirement of the running copy, `nil` unless it is signed with a certificate.
    private static func runningRequirement() -> SecRequirement? {
        var running: SecCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running else { return nil }
        var code: SecStaticCode?
        guard SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let certificates = (information as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              !certificates.isEmpty else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }
}

/// Starts the installer helper that outlives the app.
public protocol DetachedLaunching: Sendable {
    func launch(_ executable: URL, arguments: [String], environment: [String: String]) throws
}

/// The production launcher: a `Process` that is not waited for (it keeps running after
/// MacExplorer quits).
public struct DetachedProcessLauncher: DetachedLaunching {
    public init() {}

    public func launch(_ executable: URL, arguments: [String], environment: [String: String]) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

// MARK: - The service

/// Checks GitHub for a newer release and installs it (MAC-G070): from the disk image it
/// downloads the new disk image, checks its checksum and signature and replaces the app after it
/// quits; a Homebrew installation runs `brew upgrade --cask macexplorer` after it quits. Nothing
/// is contacted unless the user allowed automatic checks or chose Check for Updates….
public final class UpdateService: Sendable {
    /// The release feed of the project.
    public static let releaseFeed = URL(string: "https://api.github.com/repos/drlocke/MacExplorer/releases/latest")!
    /// The Homebrew prefixes (Apple silicon, Intel).
    public static let homebrewPrefixes = [URL(fileURLWithPath: "/opt/homebrew"), URL(fileURLWithPath: "/usr/local")]
    /// The cask token.
    public static let caskName = "macexplorer"

    private let bundleURL: URL
    private let bundleIdentifier: String
    private let currentVersion: AppVersion?
    private let feed: URL
    private let transport: any UpdateTransport
    private let runner: any ProcessRunning
    private let launcher: any DetachedLaunching
    private let signature: any UpdateSignatureChecking
    private let prefixes: [URL]
    private let temporaryDirectory: URL
    private let logDirectory: URL
    private let queue = IntegrationSupport.makeQueue("updates", qos: .utility)

    /// A service (the running copy and the live parts by default).
    public init(bundleURL: URL = Bundle.main.bundleURL,
                bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "de.macexplorer.MacExplorer",
                currentVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                feed: URL = UpdateService.releaseFeed,
                transport: any UpdateTransport = URLSessionUpdateTransport(),
                runner: any ProcessRunning = ProcessRunner(),
                launcher: any DetachedLaunching = DetachedProcessLauncher(),
                signature: any UpdateSignatureChecking = CodeSignatureChecker(),
                homebrewPrefixes: [URL] = UpdateService.homebrewPrefixes,
                temporaryDirectory: URL = URL.temporaryDirectory,
                logDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appending(components: "Library", "Logs", "MacExplorer", directoryHint: .isDirectory)) {
        self.bundleURL = bundleURL
        self.bundleIdentifier = bundleIdentifier
        self.currentVersion = currentVersion.flatMap(AppVersion.init)
        self.feed = feed
        self.transport = transport
        self.runner = runner
        self.launcher = launcher
        self.signature = signature
        prefixes = homebrewPrefixes
        self.temporaryDirectory = temporaryDirectory
        self.logDirectory = logDirectory
    }

    /// The running version.
    public var version: AppVersion? { currentVersion }

    /// Whether this copy can update itself: it knows its version and is signed with a certificate
    /// (a local ad-hoc build cannot verify a download and never checks).
    public var supportsUpdates: Bool { currentVersion != nil && signature.canVerify }

    // MARK: Checking

    /// The latest release on GitHub.
    public func latestRelease() async throws(UpdateFailure) -> AvailableUpdate {
        let data: Data
        do {
            data = try await transport.data(from: feed)
        } catch {
            throw UpdateFailure(.network, detail: ExplorerError.logDescription(of: error))
        }
        return try Self.parseRelease(data)
    }

    /// The latest release if it is newer than the running copy, otherwise `nil`.
    public func availableUpdate() async throws(UpdateFailure) -> AvailableUpdate? {
        guard let currentVersion else { throw UpdateFailure(.unsupportedBuild, detail: "no version") }
        let latest = try await latestRelease()
        return latest.version > currentVersion ? latest : nil
    }

    /// Reads GitHub's `releases/latest` answer.
    static func parseRelease(_ data: Data) throws(UpdateFailure) -> AvailableUpdate {
        struct Release: Decodable {
            struct Asset: Decodable {
                let name: String
                let downloadURL: URL
                enum CodingKeys: String, CodingKey { case name, downloadURL = "browser_download_url" }
            }
            let tag: String
            let page: URL
            let body: String?
            let assets: [Asset]
            enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url", body, assets }
        }
        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: data)
        } catch {
            throw UpdateFailure(.noRelease, detail: ExplorerError.logDescription(of: error))
        }
        guard let version = AppVersion(release.tag) else { throw UpdateFailure(.noRelease, detail: "tag \(release.tag)") }
        let imageName = "MacExplorer-\(version).dmg"
        guard let image = release.assets.first(where: { $0.name == imageName }),
              let checksum = release.assets.first(where: { $0.name == imageName + ".sha256" }) else {
            throw UpdateFailure(.noRelease, detail: "no \(imageName) with checksum")
        }
        return AvailableUpdate(version: version, releaseNotes: release.body ?? "", releasePage: release.page,
                               diskImage: image.downloadURL, checksum: checksum.downloadURL)
    }

    // MARK: Installing

    /// Homebrew when the cask `macexplorer` is installed and `brew` exists, otherwise the disk image.
    public func installation() async -> UpdateInstallation {
        let prefixes = prefixes
        return await IntegrationSupport.run(on: queue) {
            let manager = FileManager.default
            for prefix in prefixes {
                let brew = prefix.appending(components: "bin", "brew")
                let caskroom = prefix.appending(components: "Caskroom", Self.caskName, directoryHint: .isDirectory) // posix-name: the fixed name of the cask
                if manager.isExecutableFile(atPath: brew.path), manager.fileExists(atPath: caskroom.path) { return .homebrew(brew: brew) }
            }
            return .diskImage
        }
    }

    /// Prepares an update: nothing for Homebrew; for the disk image it downloads and checks the
    /// new copy and stages it next to the app. The app keeps running.
    public func prepare(_ update: AvailableUpdate) async throws(UpdateFailure) -> PreparedUpdate {
        switch await installation() {
        case .homebrew(let brew):
            return .homebrew(brew: brew, app: bundleURL)
        case .diskImage:
            return try await prepareDiskImage(update)
        }
    }

    private func prepareDiskImage(_ update: AvailableUpdate) async throws(UpdateFailure) -> PreparedUpdate {
        guard supportsUpdates else { throw UpdateFailure(.unsupportedBuild) }
        let target = bundleURL, parent = bundleURL.deletingLastPathComponent()
        let writable = await IntegrationSupport.run(on: queue) {
            FileManager.default.isWritableFile(atPath: parent.path) && FileManager.default.isWritableFile(atPath: target.path)
        }
        guard writable else { throw UpdateFailure(.notWritable(parent)) }

        let work = temporaryDirectory.appending(components: "MacExplorer", "Update", UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
        do {
            let prepared = try await stage(update, in: work, target: target, parent: parent)
            await remove(work)
            return prepared
        } catch {
            await remove(work)
            throw error
        }
    }

    /// Downloads and checks the disk image in `work`, then copies its app next to `target`.
    private func stage(_ update: AvailableUpdate, in work: URL, target: URL, parent: URL) async throws(UpdateFailure) -> PreparedUpdate {
        let image = work.appending(component: "MacExplorer-\(update.version).dmg") // posix-name: a version of digits and dots
        let mount = work.appending(component: "mount", directoryHint: .isDirectory)
        try await createDirectory(work)
        do {
            try await transport.download(update.diskImage, to: image)
        } catch {
            throw UpdateFailure(.network, detail: ExplorerError.logDescription(of: error))
        }
        try await verifyChecksum(of: image, against: update.checksum)

        try await run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, image.path], timeout: .seconds(300))
        let staging = parent.appending(component: ".MacExplorer-update-\(UUID().uuidString)", directoryHint: .isDirectory) // posix-name: a generated UUID folder
        let staged = staging.appending(component: target.lastPathComponent, directoryHint: .isDirectory) // posix-name: the bundle's own on-disk name
        do {
            let mounted = mount.appending(component: "MacExplorer.app", directoryHint: .isDirectory)
            try await checkApp(mounted, version: update.version)
            try await createDirectory(staging)
            try await run("/usr/bin/ditto", [mounted.path, staged.path], timeout: .seconds(300))
            try await checkApp(staged, version: update.version)
        } catch {
            await remove(staging)
            await detach(mount)
            throw error
        }
        await detach(mount)
        return .replace(newApp: staged, target: target, staging: staging)
    }

    /// Starts the helper that waits until the process `processID` (MacExplorer) has quit, then
    /// replaces the app or runs Homebrew, and opens the app again. Its output goes to
    /// `~/Library/Logs/MacExplorer/update.log`.
    public func launchInstaller(_ prepared: PreparedUpdate, waitingFor processID: Int32) throws(UpdateFailure) {
        try? FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        let log = logDirectory.appending(component: "update.log").path
        var environment = ProcessRunner.minimalEnvironment
        let arguments: [String]
        switch prepared {
        case .replace(let newApp, let target, let staging):
            arguments = ["-c", Self.replaceScript, "macexplorer-update", String(processID), newApp.path, target.path, staging.path, log]
        case .homebrew(let brew, let app):
            environment["PATH"] = brew.deletingLastPathComponent().path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
            environment["HOMEBREW_NO_ENV_HINTS"] = "1"
            arguments = ["-c", Self.homebrewScript, "macexplorer-update", String(processID), brew.path, app.path, log]
        }
        do {
            try launcher.launch(URL(fileURLWithPath: "/bin/sh"), arguments: arguments, environment: environment)
        } catch {
            throw UpdateFailure(.installerFailed, detail: ExplorerError.logDescription(of: error))
        }
    }

    /// Waits for MacExplorer to quit (at most two minutes), swaps the bundles with two renames on
    /// the same volume (the previous copy comes back if the second fails) and opens the app.
    static let replaceScript = """
    pid="$1"; new="$2"; target="$3"; staging="$4"; log="$5"
    exec >>"$log" 2>&1
    echo "$(date): replacing $target"
    i=0
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1)); if [ "$i" -gt 600 ]; then echo "MacExplorer did not quit"; rm -rf "$staging"; exit 1; fi
      sleep 0.2
    done
    previous="$staging/previous.app"
    if mv "$target" "$previous" && mv "$new" "$target"; then
      rm -rf "$staging"; echo "updated"
    else
      echo "replacing failed"
      if [ -d "$previous" ] && [ ! -e "$target" ]; then mv "$previous" "$target"; fi
    fi
    open "$target"
    """

    /// Waits for MacExplorer to quit, updates Homebrew's taps, upgrades the cask and opens the app.
    static let homebrewScript = """
    pid="$1"; brew="$2"; app="$3"; log="$4"
    exec >>"$log" 2>&1
    echo "$(date): updating with Homebrew"
    i=0
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1)); if [ "$i" -gt 600 ]; then echo "MacExplorer did not quit"; exit 1; fi
      sleep 0.2
    done
    "$brew" update --quiet || echo "brew update failed"
    "$brew" upgrade --cask macexplorer || echo "brew upgrade failed"
    open "$app"
    """

    // MARK: Steps

    private func createDirectory(_ url: URL) async throws(UpdateFailure) {
        do {
            try await IntegrationSupport.run(on: queue) { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        } catch {
            throw UpdateFailure(.installerFailed, detail: ExplorerError.logDescription(of: error))
        }
    }

    private func verifyChecksum(of image: URL, against checksumURL: URL) async throws(UpdateFailure) {
        let text: String
        do {
            text = String(decoding: try await transport.data(from: checksumURL), as: UTF8.self)
        } catch {
            throw UpdateFailure(.network, detail: ExplorerError.logDescription(of: error))
        }
        let expected = text.split(whereSeparator: \.isWhitespace).first.map { $0.lowercased() } ?? ""
        let actual: String?
        do {
            actual = try await IntegrationSupport.run(on: queue) { try Self.sha256(of: image) }
        } catch {
            throw UpdateFailure(.installerFailed, detail: ExplorerError.logDescription(of: error))
        }
        guard expected.count == 64, actual == expected else {
            throw UpdateFailure(.checksumMismatch, detail: "expected \(expected), got \(actual ?? "nothing")")
        }
    }

    /// The SHA-256 of a file in lowercase hex, read in 1 MB chunks.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        let digits = Array("0123456789abcdef")
        return String(hasher.finalize().flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0x0F)]] })
    }

    /// The app must be signed like the running copy, carry its bundle identifier and the
    /// release's version.
    private func checkApp(_ app: URL, version: AppVersion) async throws(UpdateFailure) {
        let signature = signature, bundleIdentifier = bundleIdentifier
        let problem: String? = await IntegrationSupport.run(on: queue) {
            guard let info = NSDictionary(contentsOf: app.appending(components: "Contents", "Info.plist")) as? [String: Any] else { return "no Info.plist" }
            guard info["CFBundleIdentifier"] as? String == bundleIdentifier else { return "bundle identifier \(info["CFBundleIdentifier"] ?? "-")" }
            guard (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == version else { return "version \(info["CFBundleShortVersionString"] ?? "-")" }
            return signature.verify(app) ? nil : "signature"
        }
        guard let problem else { return }
        throw UpdateFailure(problem == "signature" ? .signatureMismatch : .installerFailed, detail: "\(app.path): \(problem)")
    }

    private func run(_ tool: String, _ arguments: [String], timeout: Duration) async throws(UpdateFailure) {
        let result: ProcessResult
        do {
            result = try await runner.run(ProcessRequest(executable: URL(fileURLWithPath: tool), arguments: arguments, timeout: timeout))
        } catch {
            throw UpdateFailure(.installerFailed, detail: ExplorerError.logDescription(of: error))
        }
        guard result.exitStatus == 0 else {
            throw UpdateFailure(.installerFailed, detail: "\(tool) \(result.exitStatus): \(String(decoding: result.standardError, as: UTF8.self))")
        }
    }

    private func remove(_ url: URL) async {
        await IntegrationSupport.run(on: queue) { try? FileManager.default.removeItem(at: url) }
    }

    private func detach(_ mount: URL) async {
        _ = try? await runner.run(ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: ["detach", mount.path, "-force"], timeout: .seconds(60)))
    }
}
